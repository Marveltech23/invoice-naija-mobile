import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/invoice.dart';
import '../models/quotation.dart';
import '../models/user_profile.dart';
import 'local_cache_service.dart';
import 'reconciliation_service.dart';

class TestNotificationResult {
  final bool sent;
  final bool permissionDenied;
  final String? errorMessage;

  const TestNotificationResult({
    required this.sent,
    this.permissionDenied = false,
    this.errorMessage,
  });
}

enum ScheduledAlertChannel {
  dueAndOverdue,
  weeklyAndSummary,
  quotationExpiry,
  subscriptionRenewal,
}

class ScheduledAlertSpec {
  final int id;
  final String title;
  final String body;
  final DateTime scheduledAt;
  final String payload;
  final ScheduledAlertChannel channel;
  final bool repeatWeekly;
  final bool repeatMonthly;

  const ScheduledAlertSpec({
    required this.id,
    required this.title,
    required this.body,
    required this.scheduledAt,
    required this.payload,
    required this.channel,
    this.repeatWeekly = false,
    this.repeatMonthly = false,
  });
}

/// Manages native local notifications for:
/// 1. Due-date check-ins (9:00 AM on due date) and Day +3 / Day +7 overdue follow-ups.
/// 2. Expiring quotation reminders (2 days before valid-until date).
/// 3. Monday 8:30 AM weekly cashflow briefing & 1st-of-month business summary.
/// 4. Subscription expiry countdown (3d, 2d, 1d, expiry day) + ongoing post-expiry reminders.
/// 5. High-priority Admin broadcast & direct alert notifications.
class InvoiceNotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static bool _initialized = false;
  static String _activeAndroidIcon = '@drawable/ic_stat_invoice';

  /// Emits payload strings when a user taps a notification (foreground, background, or cold start).
  static final ValueNotifier<String?> tappedPayload = ValueNotifier<String?>(null);

  static const String _dueChannelId = 'invoice_due_alerts_v2';
  static const String _dueChannelName = 'Due & Overdue Invoices';
  static const String _dueChannelDesc =
      'Check-ins when pending invoices are due and overdue follow-up reminders.';

  static const String _weeklyChannelId = 'weekly_record_audit';
  static const String _weeklyChannelName = 'Cashflow Briefings & Summaries';
  static const String _weeklyChannelDesc =
      'Monday morning cashflow briefings and monthly business summaries.';

  static const String _quoteChannelId = 'quotation_expiry_alerts';
  static const String _quoteChannelName = 'Expiring Quotations';
  static const String _quoteChannelDesc =
      'Reminders before open quotations expire so you can follow up or convert them.';

  static const String _subscriptionChannelId = 'subscription_renewal_alerts';
  static const String _subscriptionChannelName = 'Subscription & Renewal Alerts';
  static const String _subscriptionChannelDesc =
      'Countdown reminders before your Pro or Business plan expires and renewal alerts.';

  static const String _adminChannelId = 'admin_alert_notifications';
  static const String _adminChannelName = 'Admin Alert Notifications';
  static const String _adminChannelDesc =
      'High-priority alert notifications, updates, and direct messages from InvoiceNaija.';

  static const String pushChannelId = 'invoicenaija_push_alerts';
  static const String pushChannelName = 'Remote Push Alerts';
  static const String pushChannelDesc =
      'Real-time invoice alerts, plan updates, and announcements delivered even when the app is closed.';

  static const String adminMessagePayloadPrefix = 'admin_message:';
  static const String adminMessagesInboxPayload = 'admin_messages';
  static const String dueInvoicePayloadPrefix = 'due_invoice:';
  static const String overdueInvoicePayloadPrefix = 'overdue_invoice:';
  static const String expiringQuotePayloadPrefix = 'expiring_quote:';
  static const String subscriptionRenewalPayload = 'subscription_renewal';
  static const String monthlySummaryPayload = 'monthly_summary';

  static const int _immediateDueNotifId = 1001;
  static const int _weeklyAuditNotifId = 1002;
  static const int _testNotifId = 1003;
  static const int _monthlySummaryNotifId = 1004;

  static const int _scheduledDueBaseId = 2000;
  static const int _maxScheduledInvoiceAlerts = 20;

  static const int _overdueDay3BaseId = 2100;
  static const int _overdueDay7BaseId = 2200;
  static const int _maxOverdueFollowups = 15;

  static const int _expiringQuoteBaseId = 2300;
  static const int _maxQuotationAlerts = 15;

  static const int _subscriptionBaseId = 2400;
  static const int _subscriptionAlertSlots = 7;

  static const int _adminMessageBaseId = 3000;

  /// Extracts the admin message UUID when a notification payload belongs to an admin message.
  static String? parseAdminMessagePayload(String? payload) {
    if (payload == null || !payload.startsWith(adminMessagePayloadPrefix)) {
      return null;
    }
    final id = payload.substring(adminMessagePayloadPrefix.length).trim();
    return id.isEmpty ? null : id;
  }

  /// Extracts the invoice ID for due-date, overdue, or generic invoice notification payloads.
  static String? parseInvoicePayload(String? payload) {
    if (payload == null) return null;
    for (final prefix in [
      dueInvoicePayloadPrefix,
      overdueInvoicePayloadPrefix,
      'invoice:',
    ]) {
      if (payload.startsWith(prefix)) {
        final id = payload.substring(prefix.length).trim();
        return id.isEmpty ? null : id;
      }
    }
    return null;
  }

  /// Extracts the quotation ID for expiring-quote notification payloads.
  static String? parseQuotationPayload(String? payload) {
    if (payload == null || !payload.startsWith(expiringQuotePayloadPrefix)) {
      return null;
    }
    final id = payload.substring(expiringQuotePayloadPrefix.length).trim();
    return id.isEmpty ? null : id;
  }

  static bool isSubscriptionPayload(String? payload) =>
      payload == subscriptionRenewalPayload;

  static bool isMonthlySummaryPayload(String? payload) =>
      payload == monthlySummaryPayload;

  static Future<bool> _initializeWithAndroidIcon(String iconName) async {
    final androidSettings = AndroidInitializationSettings(iconName);
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      defaultPresentAlert: true,
      defaultPresentBanner: true,
      defaultPresentList: true,
      defaultPresentBadge: true,
      defaultPresentSound: true,
    );

    final initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
    );

    final ok = await _plugin.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        if (response.payload != null && response.payload!.isNotEmpty) {
          tappedPayload.value = response.payload;
        } else {
          tappedPayload.value = 'weekly_audit';
        }
      },
    );
    return ok != false;
  }

  static Future<void> init() async {
    if (_initialized) return;

    try {
      tz_data.initializeTimeZones();
      _configureLocalTimezone();
    } catch (_) {}

    try {
      bool ok = false;
      try {
        ok = await _initializeWithAndroidIcon('@drawable/ic_stat_invoice');
        if (ok) _activeAndroidIcon = '@drawable/ic_stat_invoice';
      } catch (primaryErr) {
        debugPrint(
          'InvoiceNotificationService primary icon failed ($primaryErr), falling back to @mipmap/ic_launcher',
        );
        ok = await _initializeWithAndroidIcon('@mipmap/ic_launcher');
        if (ok) _activeAndroidIcon = '@mipmap/ic_launcher';
      }

      if (!ok) {
        ok = await _initializeWithAndroidIcon('@mipmap/ic_launcher');
        if (ok) _activeAndroidIcon = '@mipmap/ic_launcher';
      }

      // Register all Android notification channels upfront
      try {
        final android = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        if (android != null) {
          await android.createNotificationChannel(
            const AndroidNotificationChannel(
              _dueChannelId,
              _dueChannelName,
              description: _dueChannelDesc,
              importance: Importance.max,
              playSound: true,
              enableVibration: true,
              enableLights: true,
              ledColor: AppColors.primary,
              showBadge: true,
            ),
          );
          await android.createNotificationChannel(
            const AndroidNotificationChannel(
              _weeklyChannelId,
              _weeklyChannelName,
              description: _weeklyChannelDesc,
              importance: Importance.high,
              playSound: true,
              enableVibration: true,
              showBadge: true,
            ),
          );
          await android.createNotificationChannel(
            const AndroidNotificationChannel(
              _quoteChannelId,
              _quoteChannelName,
              description: _quoteChannelDesc,
              importance: Importance.high,
              playSound: true,
              enableVibration: true,
              showBadge: true,
            ),
          );
          await android.createNotificationChannel(
            const AndroidNotificationChannel(
              _subscriptionChannelId,
              _subscriptionChannelName,
              description: _subscriptionChannelDesc,
              importance: Importance.max,
              playSound: true,
              enableVibration: true,
              enableLights: true,
              ledColor: AppColors.warning,
              showBadge: true,
            ),
          );
          await android.createNotificationChannel(
            const AndroidNotificationChannel(
              _adminChannelId,
              _adminChannelName,
              description: _adminChannelDesc,
              importance: Importance.max,
              playSound: true,
              enableVibration: true,
              enableLights: true,
              ledColor: AppColors.primary,
              showBadge: true,
            ),
          );
          await android.createNotificationChannel(
            const AndroidNotificationChannel(
              pushChannelId,
              pushChannelName,
              description: pushChannelDesc,
              importance: Importance.max,
              playSound: true,
              enableVibration: true,
              enableLights: true,
              ledColor: AppColors.primary,
              showBadge: true,
            ),
          );
        }
      } catch (_) {}

      // Check if the app was launched cold by tapping a notification
      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails != null && launchDetails.didNotificationLaunchApp) {
        final payload = launchDetails.notificationResponse?.payload;
        tappedPayload.value =
            (payload != null && payload.isNotEmpty) ? payload : 'weekly_audit';
      }

      _initialized = true;
    } catch (e) {
      debugPrint('InvoiceNotificationService.init skipped: $e');
    }
  }

  /// Resolves a timezone location matching the device's local UTC offset safely
  /// without requiring an extra native timezone channel plugin.
  static void _configureLocalTimezone() {
    final now = DateTime.now();
    final offset = now.timeZoneOffset;

    // Fast path for Nigeria / West Africa Time (UTC+1)
    if (offset.inHours == 1 && offset.inMinutes == 60) {
      try {
        tz.setLocalLocation(tz.getLocation('Africa/Lagos'));
        return;
      } catch (_) {}
    }

    for (final location in tz.timeZoneDatabase.locations.values) {
      if (location.currentTimeZone.offset == offset) {
        tz.setLocalLocation(location);
        return;
      }
    }
    tz.setLocalLocation(tz.UTC);
  }

  /// Requests Android 13+ / iOS notification permissions cleanly.
  static Future<bool> requestPermissions() async {
    if (!_initialized) await init();
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final android = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        final granted = await android?.requestNotificationsPermission();
        return granted ?? true;
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        final ios = _plugin.resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();
        final granted = await ios?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? true;
      }
    } catch (e) {
      debugPrint('Permission request error: $e');
    }
    return false;
  }

  static NotificationDetails _dueNotificationDetails({
    String? bigText,
    String? title,
    String? iconOverride,
  }) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _dueChannelId,
        _dueChannelName,
        channelDescription: _dueChannelDesc,
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        enableVibration: true,
        enableLights: true,
        ledColor: AppColors.primary,
        ledOnMs: 700,
        ledOffMs: 500,
        autoCancel: true,
        channelShowBadge: true,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.reminder,
        ticker: title ?? AppConstants.appName,
        icon: iconOverride ?? _activeAndroidIcon,
        color: AppColors.primary,
        styleInformation: bigText != null
            ? BigTextStyleInformation(
                bigText,
                contentTitle: title,
                summaryText: AppConstants.appName,
              )
            : null,
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBanner: true,
        presentList: true,
        presentBadge: true,
        presentSound: true,
      ),
    );
  }

  static NotificationDetails _weeklyNotificationDetails({
    String? bigText,
    String? title,
    String? iconOverride,
  }) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _weeklyChannelId,
        _weeklyChannelName,
        channelDescription: _weeklyChannelDesc,
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        autoCancel: true,
        channelShowBadge: true,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.reminder,
        ticker: title ?? AppConstants.appName,
        icon: iconOverride ?? _activeAndroidIcon,
        color: AppColors.primary,
        styleInformation: bigText != null
            ? BigTextStyleInformation(
                bigText,
                contentTitle: title,
                summaryText: AppConstants.appName,
              )
            : null,
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBanner: true,
        presentList: true,
        presentBadge: true,
        presentSound: true,
      ),
    );
  }

  static NotificationDetails _quoteNotificationDetails({
    String? bigText,
    String? title,
    String? iconOverride,
  }) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _quoteChannelId,
        _quoteChannelName,
        channelDescription: _quoteChannelDesc,
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        autoCancel: true,
        channelShowBadge: true,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.reminder,
        ticker: title ?? AppConstants.appName,
        icon: iconOverride ?? _activeAndroidIcon,
        color: AppColors.primary,
        styleInformation: bigText != null
            ? BigTextStyleInformation(
                bigText,
                contentTitle: title,
                summaryText: AppConstants.appName,
              )
            : null,
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBanner: true,
        presentList: true,
        presentBadge: true,
        presentSound: true,
      ),
    );
  }

  static NotificationDetails _subscriptionNotificationDetails({
    String? bigText,
    String? title,
    String? iconOverride,
  }) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _subscriptionChannelId,
        _subscriptionChannelName,
        channelDescription: _subscriptionChannelDesc,
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        enableVibration: true,
        enableLights: true,
        ledColor: AppColors.warning,
        ledOnMs: 700,
        ledOffMs: 500,
        autoCancel: true,
        channelShowBadge: true,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.reminder,
        ticker: title ?? AppConstants.appName,
        icon: iconOverride ?? _activeAndroidIcon,
        color: AppColors.warning,
        styleInformation: bigText != null
            ? BigTextStyleInformation(
                bigText,
                contentTitle: title,
                summaryText: AppConstants.appName,
              )
            : null,
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBanner: true,
        presentList: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.timeSensitive,
      ),
    );
  }

  static NotificationDetails _detailsForChannel(
    ScheduledAlertChannel channel, {
    required String title,
    required String body,
  }) {
    switch (channel) {
      case ScheduledAlertChannel.dueAndOverdue:
        return _dueNotificationDetails(bigText: body, title: title);
      case ScheduledAlertChannel.weeklyAndSummary:
        return _weeklyNotificationDetails(bigText: body, title: title);
      case ScheduledAlertChannel.quotationExpiry:
        return _quoteNotificationDetails(bigText: body, title: title);
      case ScheduledAlertChannel.subscriptionRenewal:
        return _subscriptionNotificationDetails(bigText: body, title: title);
    }
  }

  static NotificationDetails _adminMessageNotificationDetails({
    required String bigText,
    String? title,
    String? categoryLabel,
    bool isUrgent = false,
    String? iconOverride,
  }) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _adminChannelId,
        _adminChannelName,
        channelDescription: _adminChannelDesc,
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        enableVibration: true,
        enableLights: true,
        ledColor: isUrgent ? AppColors.danger : AppColors.primary,
        ledOnMs: 700,
        ledOffMs: 500,
        autoCancel: true,
        channelShowBadge: true,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.message,
        ticker: title ?? AppConstants.appName,
        subText: categoryLabel ?? 'Alert',
        icon: iconOverride ?? _activeAndroidIcon,
        color: isUrgent ? AppColors.danger : AppColors.primary,
        styleInformation: BigTextStyleInformation(
          bigText,
          contentTitle: title,
          summaryText: AppConstants.appName,
        ),
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBanner: true,
        presentList: true,
        presentBadge: true,
        presentSound: true,
        subtitle: categoryLabel,
        interruptionLevel: isUrgent
            ? InterruptionLevel.timeSensitive
            : InterruptionLevel.active,
      ),
    );
  }

  /// Displays a tappable native Android/iOS heads-up alert notification for an admin
  /// broadcast or direct message.
  static Future<bool> showAdminMessageNotification({
    required String messageId,
    required String title,
    required String body,
    String? categoryLabel,
    String? category,
  }) async {
    if (messageId.trim().isEmpty) return false;
    if (!LocalCacheService.getNotificationsEnabled()) return false;
    if (!_initialized) await init();
    if (!_initialized) return false;

    final notifId = _adminMessageBaseId + (messageId.hashCode.abs() % 5000);
    final isUrgent = (category ?? '').toLowerCase() == 'urgent';
    final displayTitle = (categoryLabel != null &&
            categoryLabel.isNotEmpty &&
            categoryLabel != 'Announcement')
        ? '$categoryLabel: $title'
        : title;

    try {
      await _plugin.show(
        id: notifId,
        title: displayTitle,
        body: body,
        notificationDetails: _adminMessageNotificationDetails(
          bigText: body,
          title: displayTitle,
          categoryLabel: categoryLabel,
          isUrgent: isUrgent,
        ),
        payload: '$adminMessagePayloadPrefix$messageId',
      );
      return true;
    } catch (e) {
      debugPrint('Failed showing admin message notification ($e), retrying with launcher icon');
      try {
        _activeAndroidIcon = '@mipmap/ic_launcher';
        await _plugin.show(
          id: notifId,
          title: displayTitle,
          body: body,
          notificationDetails: _adminMessageNotificationDetails(
            bigText: body,
            title: displayTitle,
            categoryLabel: categoryLabel,
            isUrgent: isUrgent,
            iconOverride: '@mipmap/ic_launcher',
          ),
          payload: '$adminMessagePayloadPrefix$messageId',
        );
        return true;
      } catch (retryErr) {
        debugPrint('Admin message notification retry failed: $retryErr');
        return false;
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Pure, deterministic schedule planners (unit-tested for accuracy)
  // ---------------------------------------------------------------------------

  /// Returns the next Monday at 8:30 AM local time strictly after [now].
  static DateTime nextMondayBriefingTime(DateTime now) {
    final daysUntilMonday = (DateTime.monday - now.weekday + 7) % 7;
    var candidate = DateTime(now.year, now.month, now.day + daysUntilMonday, 8, 30);
    if (!candidate.isAfter(now)) {
      candidate = candidate.add(const Duration(days: 7));
    }
    return candidate;
  }

  /// Returns the 1st of the next month at 9:00 AM local time strictly after [now].
  static DateTime nextMonthSummaryTime(DateTime now) {
    final candidateThisMonth = DateTime(now.year, now.month, 1, 9, 0);
    if (candidateThisMonth.isAfter(now)) {
      return candidateThisMonth;
    }
    final nextMonth = now.month == 12 ? 1 : now.month + 1;
    final nextYear = now.month == 12 ? now.year + 1 : now.year;
    return DateTime(nextYear, nextMonth, 1, 9, 0);
  }

  /// Builds scheduled due-date check-in alerts (9:00 AM on due date) plus
  /// Day +3 and Day +7 overdue follow-up alerts for open unpaid invoices.
  static List<ScheduledAlertSpec> buildDueAndOverduePlan({
    required List<Invoice> invoices,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final openUnpaid = invoices
        .where((i) => !i.isPaid && !i.isCancelled && !i.isWrittenOff)
        .toList()
      ..sort((a, b) => WeeklyReconciliationService.effectiveDueDate(a)
          .compareTo(WeeklyReconciliationService.effectiveDueDate(b)));

    final specs = <ScheduledAlertSpec>[];
    int dueIdx = 0;
    int day3Idx = 0;
    int day7Idx = 0;

    for (final inv in openUnpaid) {
      final due = WeeklyReconciliationService.effectiveDueDate(inv);
      final dueAmt = inv.balanceDue > 0 ? inv.balanceDue : inv.totalAmount;
      final amtText = inv.formatAmount(dueAmt);

      // 1. Due-date check-in at 9:00 AM on the due date
      final dueAt = DateTime(due.year, due.month, due.day, 9, 0);
      if (dueAt.isAfter(current) && dueIdx < _maxScheduledInvoiceAlerts) {
        specs.add(
          ScheduledAlertSpec(
            id: _scheduledDueBaseId + dueIdx,
            title: 'Invoice Due Today: ${inv.invoiceNumber}',
            body:
                '${inv.customerName} ($amtText) is due today. Has the bank transfer arrived? Tap to mark Paid & send receipt.',
            scheduledAt: dueAt,
            payload: '$dueInvoicePayloadPrefix${inv.id}',
            channel: ScheduledAlertChannel.dueAndOverdue,
          ),
        );
        dueIdx++;
      }

      // 2. Day +3 overdue follow-up at 9:00 AM
      final day3At = DateTime(due.year, due.month, due.day + 3, 9, 0);
      if (day3At.isAfter(current) && day3Idx < _maxOverdueFollowups) {
        specs.add(
          ScheduledAlertSpec(
            id: _overdueDay3BaseId + day3Idx,
            title: '3 Days Overdue: ${inv.invoiceNumber} ($amtText)',
            body:
                '${inv.customerName} is 3 days past due ($amtText). Tap to follow up or resend your bank details on WhatsApp.',
            scheduledAt: day3At,
            payload: '$overdueInvoicePayloadPrefix${inv.id}',
            channel: ScheduledAlertChannel.dueAndOverdue,
          ),
        );
        day3Idx++;
      }

      // 3. Day +7 overdue follow-up at 9:00 AM
      final day7At = DateTime(due.year, due.month, due.day + 7, 9, 0);
      if (day7At.isAfter(current) && day7Idx < _maxOverdueFollowups) {
        specs.add(
          ScheduledAlertSpec(
            id: _overdueDay7BaseId + day7Idx,
            title: '7 Days Overdue: ${inv.invoiceNumber} ($amtText)',
            body:
                '${inv.customerName} is 7 days overdue ($amtText). Tap to chase payment on WhatsApp or update status.',
            scheduledAt: day7At,
            payload: '$overdueInvoicePayloadPrefix${inv.id}',
            channel: ScheduledAlertChannel.dueAndOverdue,
          ),
        );
        day7Idx++;
      }
    }

    return specs;
  }

  /// Builds local reminders 2 days before open quotations expire (or 1 day before
  /// if already within 2 days), so business owners can follow up or convert them.
  static List<ScheduledAlertSpec> buildExpiringQuotationPlan({
    required List<Quotation> quotations,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final openQuotes = quotations
        .where(
          (q) =>
              !q.isConverted &&
              !q.isAccepted &&
              !q.isRejected &&
              q.status.toLowerCase() != 'expired' &&
              q.validUntil != null,
        )
        .toList()
      ..sort((a, b) => a.validUntil!.compareTo(b.validUntil!));

    final specs = <ScheduledAlertSpec>[];
    int idx = 0;

    for (final q in openQuotes) {
      if (idx >= _maxQuotationAlerts) break;
      final expiry = q.validUntil!;
      final twoDaysBefore = DateTime(expiry.year, expiry.month, expiry.day - 2, 9, 0);
      final oneDayBefore = DateTime(expiry.year, expiry.month, expiry.day - 1, 9, 0);

      DateTime? fireAt;
      String whenText;
      if (twoDaysBefore.isAfter(current)) {
        fireAt = twoDaysBefore;
        whenText = 'in 2 days';
      } else if (oneDayBefore.isAfter(current)) {
        fireAt = oneDayBefore;
        whenText = 'tomorrow';
      } else {
        continue;
      }

      final amtText = q.formatAmount(q.totalAmount);
      specs.add(
        ScheduledAlertSpec(
          id: _expiringQuoteBaseId + idx,
          title: 'Quote Expiring Soon: ${q.quotationNumber}',
          body:
              '${q.customerName} ($amtText) expires $whenText. Tap to follow up or convert to an invoice.',
          scheduledAt: fireAt,
          payload: '$expiringQuotePayloadPrefix${q.id}',
          channel: ScheduledAlertChannel.quotationExpiry,
        ),
      );
      idx++;
    }

    return specs;
  }

  /// Builds the subscription expiry countdown (3d, 2d, 1d, expiry day) plus
  /// ongoing post-expiry renewal reminders (Day +1, Day +3, and weekly recurring)
  /// so the OS keeps reminding even when the app is completely closed.
  static List<ScheduledAlertSpec> buildSubscriptionReminderPlan({
    required UserProfile? profile,
    DateTime? now,
  }) {
    if (profile == null) return const [];
    // Skip admins and invited team staff (only paying owners renew subscriptions)
    if (profile.isAdmin || profile.isInvitedTeamMember) return const [];

    final endsAt = profile.effectivePlanEndsAt;
    if (endsAt == null) return const [];

    final current = now ?? DateTime.now();
    final isBusiness = profile.hasActiveBusinessWorkspace ||
        (profile.activePlanId?.toLowerCase().contains('business') ?? false);
    final planName = isBusiness ? 'Business Workspace plan' : 'Pro plan';
    final dateStr = AppConstants.formatDate(endsAt);

    final expiryDay = DateTime(endsAt.year, endsAt.month, endsAt.day);
    final specs = <ScheduledAlertSpec>[];

    void addIfFuture({
      required int slotOffset,
      required DateTime fireAt,
      required String title,
      required String body,
      bool repeatWeekly = false,
    }) {
      if (!fireAt.isAfter(current)) return;
      specs.add(
        ScheduledAlertSpec(
          id: _subscriptionBaseId + slotOffset,
          title: title,
          body: body,
          scheduledAt: fireAt,
          payload: subscriptionRenewalPayload,
          channel: ScheduledAlertChannel.subscriptionRenewal,
          repeatWeekly: repeatWeekly,
        ),
      );
    }

    final isDirect = AppConstants.allowsDirectPaystack;

    // 3 days before expiry (9:00 AM)
    addIfFuture(
      slotOffset: 0,
      fireAt: DateTime(expiryDay.year, expiryDay.month, expiryDay.day - 3, 9, 0),
      title: 'Your $planName expires in 3 days',
      body: isDirect
          ? 'Renew on invoicenaijaapp.com before $dateStr to keep unlimited invoices and watermark-free PDFs.'
          : 'Your $planName is scheduled to end on $dateStr.',
    );

    // 2 days before expiry (9:00 AM)
    addIfFuture(
      slotOffset: 1,
      fireAt: DateTime(expiryDay.year, expiryDay.month, expiryDay.day - 2, 9, 0),
      title: 'Your $planName expires in 2 days',
      body: isDirect
          ? 'Renew on invoicenaijaapp.com before $dateStr so your invoicing stays uninterrupted.'
          : 'Your $planName expires on $dateStr. Check Settings & Profile for current account status.',
    );

    // 1 day before expiry (9:00 AM)
    addIfFuture(
      slotOffset: 2,
      fireAt: DateTime(expiryDay.year, expiryDay.month, expiryDay.day - 1, 9, 0),
      title: 'Your $planName expires tomorrow',
      body: isDirect
          ? 'Renew today on invoicenaijaapp.com to keep unlimited invoices, quotes, and reports.'
          : 'Your $planName expires tomorrow ($dateStr).',
    );

    // Expiry day (9:00 AM)
    addIfFuture(
      slotOffset: 3,
      fireAt: DateTime(expiryDay.year, expiryDay.month, expiryDay.day, 9, 0),
      title: 'Your $planName expires today',
      body: isDirect
          ? 'Renew now on invoicenaijaapp.com to avoid losing unlimited invoicing and watermark-free PDFs.'
          : 'Your $planName reaches the end of its current period today ($dateStr).',
    );

    // Day +1 after expiry (9:00 AM)
    addIfFuture(
      slotOffset: 4,
      fireAt: DateTime(expiryDay.year, expiryDay.month, expiryDay.day + 1, 9, 0),
      title: 'Your $planName has expired',
      body: isDirect
          ? 'Renew on invoicenaijaapp.com to restore unlimited invoices and remove document watermarks.'
          : 'Your $planName period has ended. Open Settings & Profile to check your account tier.',
    );

    // Day +3 after expiry (9:00 AM)
    addIfFuture(
      slotOffset: 5,
      fireAt: DateTime(expiryDay.year, expiryDay.month, expiryDay.day + 3, 9, 0),
      title: isDirect ? 'Renewal Reminder: $planName Expired' : '$planName Status Update',
      body: isDirect
          ? 'Your $planName ended on $dateStr. Renew anytime on invoicenaijaapp.com to restore full access.'
          : 'Your $planName ended on $dateStr. Your account is currently on the starter allowance.',
    );

    // Continuous weekly post-expiry reminder (starts Day +7 or next morning if already >7d expired)
    final day7At = DateTime(expiryDay.year, expiryDay.month, expiryDay.day + 7, 9, 0);
    DateTime recurringStart = day7At;
    if (!recurringStart.isAfter(current)) {
      var tomorrowMorning = DateTime(current.year, current.month, current.day, 9, 0);
      if (!tomorrowMorning.isAfter(current)) {
        tomorrowMorning = tomorrowMorning.add(const Duration(days: 1));
      }
      recurringStart = tomorrowMorning;
    }
    addIfFuture(
      slotOffset: 6,
      fireAt: recurringStart,
      title: isDirect ? 'Renew Your InvoiceNaija $planName' : 'InvoiceNaija $planName Ended',
      body: isDirect
          ? 'Your $planName expired on $dateStr. Tap to view your plan and restore unlimited invoicing.'
          : 'Your $planName ended on $dateStr. Tap to view your account status.',
      repeatWeekly: true,
    );

    return specs;
  }

  /// Formats a human-readable unpaid cashflow summary across currencies for Monday briefings.
  static String formatUnpaidSummary(List<Invoice> openUnpaid) {
    final totalsByCurrency = <String, double>{};
    for (final inv in openUnpaid) {
      final curr = inv.currency.trim().toUpperCase();
      final dueAmt = inv.balanceDue > 0 ? inv.balanceDue : inv.totalAmount;
      totalsByCurrency[curr] = (totalsByCurrency[curr] ?? 0.0) + dueAmt;
    }
    final currencies = totalsByCurrency.keys.toList()
      ..sort((a, b) {
        if (a == 'NGN') return -1;
        if (b == 'NGN') return 1;
        return a.compareTo(b);
      });
    if (currencies.isEmpty) return AppConstants.formatCurrency(0);
    if (currencies.length == 1) {
      final c = currencies.first;
      return AppConstants.formatCurrency(totalsByCurrency[c] ?? 0, currency: c);
    }
    return currencies
        .take(2)
        .map((c) => AppConstants.formatCurrency(totalsByCurrency[c] ?? 0, currency: c))
        .join(' + ');
  }

  static tz.TZDateTime _toTzDateTime(DateTime dt) {
    return tz.TZDateTime(
      tz.local,
      dt.year,
      dt.month,
      dt.day,
      dt.hour,
      dt.minute,
    );
  }

  static Future<void> _scheduleSpec(ScheduledAlertSpec spec) async {
    try {
      DateTimeComponents? match;
      if (spec.repeatWeekly) {
        match = DateTimeComponents.dayOfWeekAndTime;
      } else if (spec.repeatMonthly) {
        match = DateTimeComponents.dayOfMonthAndTime;
      }
      await _plugin.zonedSchedule(
        id: spec.id,
        title: spec.title,
        body: spec.body,
        scheduledDate: _toTzDateTime(spec.scheduledAt),
        notificationDetails: _detailsForChannel(
          spec.channel,
          title: spec.title,
          body: spec.body,
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: match,
        payload: spec.payload,
      );
    } catch (e) {
      debugPrint('Failed scheduling alert #${spec.id} (${spec.title}): $e');
    }
  }

  /// Synchronizes all local smart alerts:
  /// - Immediate due-date check-in (if invoices are due/overdue today)
  /// - Scheduled 9:00 AM due-date check-ins + Day +3 & Day +7 overdue follow-ups
  /// - Expiring quotation reminders (2 days before valid-until)
  /// - Monday 8:30 AM weekly cashflow briefing
  /// - 1st-of-month business summary
  /// - Subscription expiry countdown (3d, 2d, 1d, expiry day) + ongoing post-expiry reminders
  static Future<void> syncInvoiceNotifications({
    required List<Invoice> invoices,
    required String userId,
    List<Quotation>? quotations,
    UserProfile? profile,
    bool forceImmediateDueAlert = false,
  }) async {
    if (!_initialized) await init();
    if (!_initialized) return;

    if (!LocalCacheService.getNotificationsEnabled()) {
      await cancelAllScheduled();
      return;
    }

    final now = DateTime.now();
    final effectiveProfile =
        profile ?? LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    final effectiveQuotations = quotations ?? LocalCacheService.getCachedQuotations();

    final result = WeeklyReconciliationService.evaluateForUser(
      userId: userId,
      invoices: invoices,
      now: now,
    );

    // 1. Clear old scheduled notifications cleanly before rescheduling fresh ones
    await cancelAllScheduled();

    final openUnpaid = invoices
        .where((i) => !i.isPaid && !i.isCancelled && !i.isWrittenOff)
        .toList();

    // 2. Immediate due-date check-in if any pending invoice has reached its due date
    if (openUnpaid.isEmpty) {
      await _plugin.cancel(id: _immediateDueNotifId);
    } else if (result.dueOrOverdueInvoices.isNotEmpty) {
      final todayKey =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final dueIds = result.dueOrOverdueInvoices.map((i) => i.id).toList()..sort();
      final signature = '$todayKey:${dueIds.join(",")}';
      final lastSig = LocalCacheService.getLastDueNotifiedSignature(userId);

      if (forceImmediateDueAlert || lastSig != signature) {
        final first = result.dueOrOverdueInvoices.first;
        final dueCount = result.dueOrOverdueInvoices.length;
        final firstAmt = first.formatAmount(
          first.balanceDue > 0 ? first.balanceDue : first.totalAmount,
        );
        final totalAmt = formatUnpaidSummary(result.dueOrOverdueInvoices);

        final title = dueCount == 1
            ? 'Due Today: ${first.invoiceNumber} ($firstAmt)'
            : '$dueCount Pending Invoices Need Confirmation';

        final body = dueCount == 1
            ? '${first.customerName} ($firstAmt) is due. Has the bank transfer arrived? Tap to mark Paid & send receipt.'
            : '${first.invoiceNumber} (${first.customerName}) and ${dueCount - 1} more totaling $totalAmt are due. Confirm which bank transfers have arrived.';

        final payload = dueCount == 1
            ? '$dueInvoicePayloadPrefix${first.id}'
            : 'due_invoices';

        try {
          await _plugin.show(
            id: _immediateDueNotifId,
            title: title,
            body: body,
            notificationDetails: _dueNotificationDetails(
              bigText: body,
              title: title,
            ),
            payload: payload,
          );
          await LocalCacheService.setLastDueNotifiedSignature(userId, signature);
        } catch (e) {
          debugPrint('Failed showing due notification: $e');
        }
      }
    }

    // 3. Schedule 9:00 AM due-date check-ins + Day +3 & Day +7 overdue follow-ups
    final dueAndOverdueSpecs = buildDueAndOverduePlan(
      invoices: openUnpaid,
      now: now,
    );
    for (final spec in dueAndOverdueSpecs) {
      await _scheduleSpec(spec);
    }

    // 4. Schedule expiring quotation reminders (2 days before validUntil)
    final quoteSpecs = buildExpiringQuotationPlan(
      quotations: effectiveQuotations,
      now: now,
    );
    for (final spec in quoteSpecs) {
      await _scheduleSpec(spec);
    }

    // 5. Schedule Monday 8:30 AM weekly cashflow briefing (when unpaid invoices exist)
    if (openUnpaid.isNotEmpty) {
      final mondayTime = nextMondayBriefingTime(now);
      final unpaidTotal = formatUnpaidSummary(openUnpaid);
      final mondayBody =
          '$unpaidTotal across ${openUnpaid.length} unpaid invoice${openUnpaid.length == 1 ? '' : 's'} — tap to confirm which bank transfers have landed.';
      await _scheduleSpec(
        ScheduledAlertSpec(
          id: _weeklyAuditNotifId,
          title: 'Monday Cashflow Briefing',
          body: mondayBody,
          scheduledAt: mondayTime,
          payload: 'weekly_audit',
          channel: ScheduledAlertChannel.weeklyAndSummary,
          repeatWeekly: true,
        ),
      );
    }

    // 6. Schedule 1st-of-month business summary (9:00 AM, repeating monthly)
    final monthSummaryTime = nextMonthSummaryTime(now);
    await _scheduleSpec(
      ScheduledAlertSpec(
        id: _monthlySummaryNotifId,
        title: 'Monthly Business Summary Ready',
        body:
            'A new month has started. Tap to review last month\'s collections, expenses, and net profit in InvoiceNaija.',
        scheduledAt: monthSummaryTime,
        payload: monthlySummaryPayload,
        channel: ScheduledAlertChannel.weeklyAndSummary,
        repeatMonthly: true,
      ),
    );

    // 7. Schedule subscription expiry countdown (3d, 2d, 1d, expiry day) + ongoing renewal reminders
    final subscriptionSpecs = buildSubscriptionReminderPlan(
      profile: effectiveProfile,
      now: now,
    );
    for (final spec in subscriptionSpecs) {
      await _scheduleSpec(spec);
    }
  }

  static NotificationDetails _pushNotificationDetails({
    String? bigText,
    String? title,
    String? iconOverride,
  }) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        pushChannelId,
        pushChannelName,
        channelDescription: pushChannelDesc,
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        enableVibration: true,
        enableLights: true,
        ledColor: AppColors.primary,
        ledOnMs: 700,
        ledOffMs: 500,
        autoCancel: true,
        channelShowBadge: true,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.message,
        ticker: title ?? AppConstants.appName,
        icon: iconOverride ?? _activeAndroidIcon,
        color: AppColors.primary,
        styleInformation: bigText != null
            ? BigTextStyleInformation(
                bigText,
                contentTitle: title,
                summaryText: AppConstants.appName,
              )
            : null,
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBanner: true,
        presentList: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.timeSensitive,
      ),
    );
  }

  /// Displays a remote push notification immediately (used on foreground or data-only terminated/background wake).
  static Future<void> showRemoteNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!_initialized) await init();
    if (!_initialized) return;

    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: _pushNotificationDetails(
          bigText: body,
          title: title,
        ),
        payload: payload,
      );
    } catch (e) {
      debugPrint('Remote push primary icon error: $e — retrying launcher icon');
      try {
        _activeAndroidIcon = '@mipmap/ic_launcher';
        await _plugin.show(
          id: id,
          title: title,
          body: body,
          notificationDetails: _pushNotificationDetails(
            bigText: body,
            title: title,
            iconOverride: '@mipmap/ic_launcher',
          ),
          payload: payload,
        );
      } catch (retryErr) {
        debugPrint('Remote push notification display failed: $retryErr');
      }
    }
  }

  /// Sends an immediate confirmation alert when verifying device notification readiness.
  static Future<TestNotificationResult> sendTestNotification({
    required int dueCount,
    required int totalPendingCount,
  }) async {
    if (!_initialized) await init();
    if (!_initialized) {
      return const TestNotificationResult(
        sent: false,
        errorMessage: 'Could not initialize phone notification service on this device.',
      );
    }

    final permitted = await requestPermissions();

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final android = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        final osEnabled = await android?.areNotificationsEnabled();
        if (osEnabled == false || !permitted) {
          return const TestNotificationResult(
            sent: false,
            permissionDenied: true,
          );
        }
      } catch (_) {}
    } else if (!permitted) {
      return const TestNotificationResult(
        sent: false,
        permissionDenied: true,
      );
    }

    final title = dueCount > 0
        ? '$dueCount Pending Invoice${dueCount == 1 ? '' : 's'} Due'
        : 'InvoiceNaija Alerts Active';

    final body = dueCount > 0
        ? 'You have $dueCount invoice${dueCount == 1 ? '' : 's'} at or past due date ($totalPendingCount total pending). Tap to review and confirm payment status.'
        : totalPendingCount > 0
            ? 'Weekly record check: Review your $totalPendingCount pending invoice${totalPendingCount == 1 ? '' : 's'} to keep your books up to date.'
            : 'Phone alerts are active. You will receive timely notifications for due invoices, expiring quotes, weekly briefings, and plan renewals.';

    try {
      await _plugin.show(
        id: _testNotifId,
        title: title,
        body: body,
        notificationDetails: _dueNotificationDetails(
          bigText: body,
          title: title,
        ),
        payload: 'weekly_audit',
      );
      return const TestNotificationResult(sent: true);
    } catch (e) {
      debugPrint('Notification primary icon error: $e — retrying with launcher icon');
      try {
        _activeAndroidIcon = '@mipmap/ic_launcher';
        await _plugin.show(
          id: _testNotifId,
          title: title,
          body: body,
          notificationDetails: _dueNotificationDetails(
            bigText: body,
            title: title,
            iconOverride: '@mipmap/ic_launcher',
          ),
          payload: 'weekly_audit',
        );
        return const TestNotificationResult(sent: true);
      } catch (retryErr) {
        debugPrint('Notification retry error: $retryErr');
        return TestNotificationResult(
          sent: false,
          errorMessage: 'Notification failed: $retryErr',
        );
      }
    }
  }

  static Future<void> cancelAllScheduled() async {
    if (!_initialized) return;
    try {
      await _plugin.cancel(id: _weeklyAuditNotifId);
      await _plugin.cancel(id: _monthlySummaryNotifId);
      for (var i = 0; i < _maxScheduledInvoiceAlerts; i++) {
        await _plugin.cancel(id: _scheduledDueBaseId + i);
      }
      for (var i = 0; i < _maxOverdueFollowups; i++) {
        await _plugin.cancel(id: _overdueDay3BaseId + i);
        await _plugin.cancel(id: _overdueDay7BaseId + i);
      }
      for (var i = 0; i < _maxQuotationAlerts; i++) {
        await _plugin.cancel(id: _expiringQuoteBaseId + i);
      }
      for (var i = 0; i < _subscriptionAlertSlots; i++) {
        await _plugin.cancel(id: _subscriptionBaseId + i);
      }
    } catch (_) {}
  }
}
