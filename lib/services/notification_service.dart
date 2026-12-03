import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/invoice.dart';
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

/// Manages native local notifications for:
/// 1. Pending invoices whose due date has arrived or passed.
/// 2. Scheduled due-date alerts (9:00 AM on each invoice's due date).
/// 3. Weekly mandatory record-check reminders to keep bookkeeping accurate.
/// 4. High-priority Admin broadcast & direct alert notifications.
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
      'Alerts when pending invoices reach their payment due date.';

  static const String _weeklyChannelId = 'weekly_record_audit';
  static const String _weeklyChannelName = 'Weekly Record Check';
  static const String _weeklyChannelDesc =
      'Weekly reminders to verify pending invoices and confirm paid vs unpaid records.';

  static const String _adminChannelId = 'admin_alert_notifications';
  static const String _adminChannelName = 'Admin Alert Notifications';
  static const String _adminChannelDesc =
      'High-priority alert notifications, updates, and direct messages from InvoiceNaija.';

  static const String adminMessagePayloadPrefix = 'admin_message:';

  static const int _immediateDueNotifId = 1001;
  static const int _weeklyAuditNotifId = 1002;
  static const int _testNotifId = 1003;
  static const int _scheduledDueBaseId = 2000;
  static const int _adminMessageBaseId = 3000;
  static const int _maxScheduledInvoiceAlerts = 20;

  /// Extracts the admin message UUID when a notification payload belongs to an admin message.
  static String? parseAdminMessagePayload(String? payload) {
    if (payload == null || !payload.startsWith(adminMessagePayloadPrefix)) {
      return null;
    }
    final id = payload.substring(adminMessagePayloadPrefix.length).trim();
    return id.isEmpty ? null : id;
  }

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

      // Ensure all high-priority Android notification channels are registered upfront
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
        styleInformation:
            bigText != null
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
        styleInformation:
            bigText != null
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
  /// broadcast or direct message. Tapping it sets `tappedPayload` to
  /// `admin_message:<messageId>`, opening the full message immediately.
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

  /// Synchronizes immediate due-date alerts, upcoming due-date schedules,
  /// and the weekly mandatory bookkeeping check notification.
  static Future<void> syncInvoiceNotifications({
    required List<Invoice> invoices,
    required String userId,
    bool forceImmediateDueAlert = false,
  }) async {
    if (!_initialized) await init();
    if (!_initialized) return;

    if (!LocalCacheService.getNotificationsEnabled()) {
      await cancelAllScheduled();
      return;
    }

    final now = DateTime.now();
    final result = WeeklyReconciliationService.evaluateForUser(
      userId: userId,
      invoices: invoices,
      now: now,
    );

    // 1. Clear old scheduled per-invoice & weekly notifications before rescheduling
    await cancelAllScheduled();

    final unpaid = invoices.where((i) => !i.isPaid).toList();
    if (unpaid.isEmpty) {
      await _plugin.cancel(id: _immediateDueNotifId);
      return;
    }

    // 2. Immediate system notification if any pending invoice has reached its due date
    if (result.dueOrOverdueInvoices.isNotEmpty) {
      final todayKey =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final dueIds = result.dueOrOverdueInvoices.map((i) => i.id).toList()..sort();
      final signature = '$todayKey:${dueIds.join(",")}';
      final lastSig = LocalCacheService.getLastDueNotifiedSignature(userId);

      if (forceImmediateDueAlert || lastSig != signature) {
        final first = result.dueOrOverdueInvoices.first;
        final dueCount = result.dueOrOverdueInvoices.length;
        final totalAmt = AppConstants.formatCurrency(
          result.dueTotalAmount,
          currency: first.currency,
        );

        final title = dueCount == 1
            ? 'Pending Invoice Due: ${first.invoiceNumber}'
            : '$dueCount Pending Invoices Reached Due Date';

        final body = dueCount == 1
            ? '${first.customerName} (${first.formatAmount(first.balanceDue > 0 ? first.balanceDue : first.totalAmount)}) is due. Tap to confirm Paid or Still Pending.'
            : '${first.invoiceNumber} (${first.customerName}) and ${dueCount - 1} other${dueCount - 1 == 1 ? '' : 's'} totaling $totalAmt need status confirmation.';

        try {
          await _plugin.show(
            id: _immediateDueNotifId,
            title: title,
            body: body,
            notificationDetails: _dueNotificationDetails(bigText: body),
            payload: 'due_invoices',
          );
          await LocalCacheService.setLastDueNotifiedSignature(userId, signature);
        } catch (e) {
          debugPrint('Failed showing due notification: $e');
        }
      }
    }

    // 3. Schedule 9:00 AM due-date alerts for upcoming pending invoices
    final upcoming = result.otherPendingInvoices
        .take(_maxScheduledInvoiceAlerts)
        .toList();

    for (var i = 0; i < upcoming.length; i++) {
      final inv = upcoming[i];
      final due = WeeklyReconciliationService.effectiveDueDate(inv);
      final scheduled = tz.TZDateTime(
        tz.local,
        due.year,
        due.month,
        due.day,
        9,
        0,
      );
      if (!scheduled.isAfter(tz.TZDateTime.now(tz.local))) continue;

      final body =
          '${inv.customerName} (${inv.formatAmount(inv.balanceDue > 0 ? inv.balanceDue : inv.totalAmount)}) is due today. Confirm if Paid or Still Pending.';

      try {
        await _plugin.zonedSchedule(
          id: _scheduledDueBaseId + i,
          title: 'Invoice Due Today: ${inv.invoiceNumber}',
          body: body,
          scheduledDate: scheduled,
          notificationDetails: _dueNotificationDetails(bigText: body),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: 'due_invoice:${inv.id}',
        );
      } catch (e) {
        debugPrint('Failed scheduling due alert for ${inv.invoiceNumber}: $e');
      }
    }

    // 4. Schedule mandatory weekly record-check reminder (7 days from last audit, repeating weekly)
    final nextCheckBase = result.nextAuditDueAt.isAfter(now)
        ? result.nextAuditDueAt
        : now.add(const Duration(days: 7));

    var weeklyTime = tz.TZDateTime(
      tz.local,
      nextCheckBase.year,
      nextCheckBase.month,
      nextCheckBase.day,
      9,
      0,
    );
    if (!weeklyTime.isAfter(tz.TZDateTime.now(tz.local))) {
      weeklyTime = tz.TZDateTime.now(tz.local).add(const Duration(days: 7));
    }

    final weeklyBody =
        'Weekly record check: You have ${unpaid.length} pending invoice${unpaid.length == 1 ? '' : 's'} to confirm as paid or still pending.';

    try {
      await _plugin.zonedSchedule(
        id: _weeklyAuditNotifId,
        title: 'Weekly Invoice Record Check',
        body: weeklyBody,
        scheduledDate: weeklyTime,
        notificationDetails: _weeklyNotificationDetails(bigText: weeklyBody),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        payload: 'weekly_audit',
      );
    } catch (e) {
      debugPrint('Failed scheduling weekly notification: $e');
    }
  }

  /// Sends an immediate confirmation alert when a user enables notifications
  /// or checks alert readiness on their device.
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

    // Double-check Android OS-level notification toggle (e.g., if user denied earlier on Android 13+)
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
            : 'Phone alerts are active. You will receive timely notifications for due invoices, weekly record checks, and important account updates.';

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
      debugPrint('Test notification primary icon error: $e — retrying with launcher icon');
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
        debugPrint('Test notification error: $retryErr');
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
      for (var i = 0; i < _maxScheduledInvoiceAlerts; i++) {
        await _plugin.cancel(id: _scheduledDueBaseId + i);
      }
    } catch (_) {}
  }

  static Future<void> cancelAll() async {
    if (!_initialized) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }
}
