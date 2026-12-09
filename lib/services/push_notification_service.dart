import 'dart:async';
import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/constants.dart';
import 'local_cache_service.dart';
import 'notification_service.dart';
import 'supabase_service.dart';

class PushMessageContent {
  final String title;
  final String body;
  final String payload;

  const PushMessageContent({
    required this.title,
    required this.body,
    required this.payload,
  });
}

/// Top-level background & terminated (`on_termination`) FCM isolate entry point.
///
/// Must remain a top-level function annotated with `@pragma('vm:entry-point')` so
/// Android AOT builds retain it when the app is killed or not opened for days.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
  } catch (e) {
    debugPrint('FCM background Firebase init skipped: $e');
    return;
  }

  // If the FCM payload includes a `notification` block, Android/iOS OS already
  // renders the notification tray banner while backgrounded/terminated.
  // For data-only messages (`notification == null`), render it via local notifications
  // so `on_termination` delivery works reliably even without an OS notification block.
  if (message.notification != null) return;

  final content = PushNotificationService.extractNotificationContent(
    message.data,
    messageId: message.messageId,
  );
  if (content == null) return;

  try {
    await InvoiceNotificationService.init();
    final notifId = PushNotificationService.stableNotificationId(
      message.messageId ?? content.payload,
    );
    await InvoiceNotificationService.showRemoteNotification(
      id: notifId,
      title: content.title,
      body: content.body,
      payload: content.payload,
    );
  } catch (e) {
    debugPrint('FCM background local display failed: $e');
  }
}

/// Manages Firebase Cloud Messaging (FCM) initialization, token registration
/// in Supabase (`user_push_tokens`), foreground presentation, and notification
/// tap routing across foreground, background, and terminated (`on_termination`) states.
class PushNotificationService {
  static bool _initialized = false;
  static bool _firebaseReady = false;
  static String? _lastSyncedToken;
  static StreamSubscription<String>? _tokenRefreshSub;
  static StreamSubscription<AuthState>? _authSub;
  static StreamSubscription<RemoteMessage>? _onMessageSub;
  static StreamSubscription<RemoteMessage>? _onOpenedSub;

  /// Ensures Firebase Core and the `on_termination` background handler are registered.
  /// Returns `false` cleanly on flavours without `google-services.json` (e.g. `direct`).
  static Future<bool> ensureFirebaseInitialized() async {
    if (_firebaseReady) return true;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      _firebaseReady = true;
      return true;
    } catch (e) {
      debugPrint('Firebase messaging unavailable on this build: $e');
      return false;
    }
  }

  /// Initializes foreground/background/terminated FCM listeners and keeps the
  /// device's FCM token synced with Supabase while signed in.
  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    final ready = await ensureFirebaseInitialized();
    if (!ready) return;

    try {
      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );
    } catch (_) {}

    // Foreground push messages do not display automatically on Android -> show locally.
    _onMessageSub ??=
        FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
      final content = extractNotificationContent(
        message.data,
        notificationTitle: message.notification?.title,
        notificationBody: message.notification?.body,
        messageId: message.messageId,
      );
      if (content == null) return;
      await InvoiceNotificationService.showRemoteNotification(
        id: stableNotificationId(message.messageId ?? content.payload),
        title: content.title,
        body: content.body,
        payload: content.payload,
      );
    });

    // User tapped notification while app was in background.
    _onOpenedSub ??=
        FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      _handleOpenedMessage(message);
    });

    // User tapped notification that launched app from terminated (`on_termination`) state.
    try {
      final initialMessage =
          await FirebaseMessaging.instance.getInitialMessage();
      if (initialMessage != null) {
        _handleOpenedMessage(initialMessage);
      }
    } catch (e) {
      debugPrint('FCM getInitialMessage skipped: $e');
    }

    // Keep token refreshed in Supabase whenever Firebase rotates it.
    _tokenRefreshSub ??=
        // ignore: deprecated_member_use
        FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
      syncTokenForCurrentUser(overrideToken: newToken);
    });

    // Sync token automatically on sign-in, OTP completion, or cold-launch session restore.
    try {
      _authSub ??=
          SupabaseService.client.auth.onAuthStateChange.listen((authState) {
        if (authState.session?.user != null) {
          syncTokenForCurrentUser();
        }
      });
    } catch (_) {}

    await syncTokenForCurrentUser();
  }

  static void _handleOpenedMessage(RemoteMessage message) {
    final payload = extractNotificationPayload(message.data);
    InvoiceNotificationService.tappedPayload.value = payload;
  }

  /// Registers or updates the current device's FCM token in `user_push_tokens`.
  static Future<void> syncTokenForCurrentUser({String? overrideToken}) async {
    if (!_firebaseReady) {
      final ready = await ensureFirebaseInitialized();
      if (!ready) return;
    }

    final userId = SupabaseService.currentUser?.id;
    if (userId == null || userId.isEmpty) return;

    try {
      final token =
          // ignore: deprecated_member_use
          (overrideToken ?? await FirebaseMessaging.instance.getToken())?.trim();
      if (token == null || token.isEmpty) return;

      final platformName = _currentPlatformName();
      final flavorName =
          (appFlavor != null && appFlavor!.trim().isNotEmpty)
              ? appFlavor!.trim()
              : 'play';

      await SupabaseService.client.from('user_push_tokens').upsert(
        {
          'user_id': userId,
          'token': token,
          'platform': platformName,
          'app_flavor': flavorName,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        onConflict: 'token',
      );
      _lastSyncedToken = token;
    } catch (e) {
      debugPrint('FCM token sync skipped: $e');
    }
  }

  /// Automatically sends a one-time welcome push notification right after a
  /// user signs up for the first time (using remote FCM when available, with a
  /// local fallback when Firebase isn't configured such as on `direct` builds).
  static Future<void> sendWelcomePushForNewSignup() async {
    final userId = SupabaseService.currentUser?.id;
    if (userId == null || userId.isEmpty) return;

    final alreadySent = await LocalCacheService.hasSentWelcomePush(userId);
    if (alreadySent) return;

    await syncTokenForCurrentUser();
    await LocalCacheService.markWelcomePushSent(userId);

    const welcomeTitle = 'Welcome to InvoiceNaija 🎉';
    const welcomeBody =
        'Your account is ready! Create your first invoice or quotation in seconds and track every payment.';

    final accessToken = SupabaseService.client.auth.currentSession?.accessToken;
    var deliveredRemotely = false;
    if (_firebaseReady && accessToken != null && accessToken.isNotEmpty) {
      try {
        final response = await http
            .post(
              Uri.parse('${AppConstants.webBaseUrl}/api/send-push-notifications'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $accessToken',
              },
              body: jsonEncode({
                'mode': 'welcome',
                'token': _lastSyncedToken,
              }),
            )
            .timeout(const Duration(seconds: 12));

        if (response.statusCode >= 200 && response.statusCode < 300) {
          final parsed = jsonDecode(response.body);
          if (parsed is Map && (parsed['sent'] ?? 0) > 0) {
            deliveredRemotely = true;
          }
        }
      } catch (e) {
        debugPrint('Remote welcome push request skipped: $e');
      }
    }

    if (!deliveredRemotely) {
      await InvoiceNotificationService.showRemoteNotification(
        id: stableNotificationId('welcome_$userId'),
        title: welcomeTitle,
        body: welcomeBody,
        payload: 'weekly_audit',
      );
    }
  }

  /// Removes this device's push token from Supabase before signing out so logged-out
  /// devices stop receiving account-specific push notifications.
  static Future<void> unregisterCurrentToken() async {
    final userId = SupabaseService.currentUser?.id;
    if (userId == null || userId.isEmpty) return;

    String? token = _lastSyncedToken;
    if ((token == null || token.isEmpty) && _firebaseReady) {
      try {
        // ignore: deprecated_member_use
        token = await FirebaseMessaging.instance.getToken();
      } catch (_) {}
    }
    if (token == null || token.trim().isEmpty) return;

    try {
      await SupabaseService.client
          .from('user_push_tokens')
          .delete()
          .eq('user_id', userId)
          .eq('token', token.trim());
      _lastSyncedToken = null;
    } catch (e) {
      debugPrint('FCM token unregister skipped: $e');
    }
  }

  /// Derives a safe positive 31-bit Android notification ID from a message key.
  static int stableNotificationId(String key) {
    final hash = key.codeUnits.fold<int>(0x811c9dc5, (acc, c) {
      final next = (acc ^ c) * 0x01000193;
      return next & 0x7fffffff;
    });
    return 4000 + (hash % 900000);
  }

  /// Maps an FCM `data` payload into an `InvoiceNotificationService.tappedPayload` route.
  static String extractNotificationPayload(Map<String, dynamic> data) {
    final directPayload = data['payload']?.toString().trim();
    if (directPayload != null && directPayload.isNotEmpty) {
      return directPayload;
    }

    final type = data['type']?.toString().trim().toLowerCase() ?? '';
    final id = (data['id'] ?? data['entity_id'] ?? data['target_id'])
        ?.toString()
        .trim();

    switch (type) {
      case 'due_invoice':
        return (id != null && id.isNotEmpty)
            ? '${InvoiceNotificationService.dueInvoicePayloadPrefix}$id'
            : 'weekly_audit';
      case 'overdue_invoice':
        return (id != null && id.isNotEmpty)
            ? '${InvoiceNotificationService.overdueInvoicePayloadPrefix}$id'
            : 'weekly_audit';
      case 'invoice':
        return (id != null && id.isNotEmpty)
            ? '${InvoiceNotificationService.dueInvoicePayloadPrefix}$id'
            : 'weekly_audit';
      case 'expiring_quote':
      case 'quotation':
        return (id != null && id.isNotEmpty)
            ? '${InvoiceNotificationService.expiringQuotePayloadPrefix}$id'
            : 'weekly_audit';
      case 'subscription_renewal':
      case 'subscription':
        return InvoiceNotificationService.subscriptionRenewalPayload;
      case 'monthly_summary':
        return InvoiceNotificationService.monthlySummaryPayload;
      case 'admin_message':
        return (id != null && id.isNotEmpty)
            ? '${InvoiceNotificationService.adminMessagePayloadPrefix}$id'
            : InvoiceNotificationService.adminMessagesInboxPayload;
      case 'admin_messages':
        return InvoiceNotificationService.adminMessagesInboxPayload;
      default:
        return 'weekly_audit';
    }
  }

  /// Builds displayable notification content from either an FCM `notification` block
  /// or a data-only `on_termination` payload. Returns `null` when nothing is displayable.
  static PushMessageContent? extractNotificationContent(
    Map<String, dynamic> data, {
    String? notificationTitle,
    String? notificationBody,
    String? messageId,
  }) {
    final title = (notificationTitle ?? data['title']?.toString() ?? '').trim();
    final body = (notificationBody ?? data['body']?.toString() ?? '').trim();

    if (title.isEmpty && body.isEmpty) return null;

    return PushMessageContent(
      title: title.isNotEmpty ? title : 'InvoiceNaija',
      body: body.isNotEmpty ? body : 'Open InvoiceNaija to view this update.',
      payload: extractNotificationPayload(data),
    );
  }

  static String _currentPlatformName() {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.macOS:
        return 'macos';
      default:
        return defaultTargetPlatform.name;
    }
  }

  @visibleForTesting
  static Future<void> resetForTest() async {
    await _tokenRefreshSub?.cancel();
    await _authSub?.cancel();
    await _onMessageSub?.cancel();
    await _onOpenedSub?.cancel();
    _tokenRefreshSub = null;
    _authSub = null;
    _onMessageSub = null;
    _onOpenedSub = null;
    _lastSyncedToken = null;
    _firebaseReady = false;
    _initialized = false;
  }
}
