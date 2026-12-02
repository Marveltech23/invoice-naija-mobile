import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/admin_message.dart';
import '../models/user_profile.dart';
import 'local_cache_service.dart';
import 'notification_service.dart';

/// Fetches, caches, notifies, and marks read platform announcements & direct
/// admin messages for mobile users while strictly protecting Supabase egress.
class AdminMessagesService {
  static SupabaseClient get _client => Supabase.instance.client;

  static const Duration _memoryCacheTtl = Duration(minutes: 2);
  static const int _queryLimit = 20;
  static const int _maxImmediateNotificationsPerSync = 3;

  static const String _selectColumns =
      'id,title,body,category,target_platform,target_audience,target_user_id,'
      'cta_label,cta_url,is_active,expires_at,created_at';

  static String? _cacheOwnerUserId;
  static List<AdminMessage>? _memMessages;
  static DateTime? _memFetchedAt;
  static Future<List<AdminMessage>>? _inFlight;

  /// Emits the newest unseen unread admin message so the app can drop down a
  /// native-style heads-up alert notification banner across any active tab.
  static final ValueNotifier<AdminMessage?> latestAlertBanner =
      ValueNotifier<AdminMessage?>(null);

  /// Live unread count synced across Dashboard AppBar badge & Messages Inbox.
  static final ValueNotifier<int> unreadCountNotifier = ValueNotifier<int>(0);

  static void _publishUnreadCount(List<AdminMessage> messages) {
    unreadCountNotifier.value = messages.where((m) => !m.isRead).length;
  }

  static void dismissAlertBanner() {
    latestAlertBanner.value = null;
  }

  static void clearMemoryCache() {
    _cacheOwnerUserId = null;
    _memMessages = null;
    _memFetchedAt = null;
    _inFlight = null;
    latestAlertBanner.value = null;
    unreadCountNotifier.value = 0;
  }

  static bool _isFresh(DateTime? ts) =>
      ts != null && DateTime.now().difference(ts) < _memoryCacheTtl;

  /// Pure audience/platform/expiry filter used both in production and unit tests.
  static bool matchesMobileAudience({
    required AdminMessage message,
    required String userId,
    required bool isPaidUser,
    DateTime? now,
  }) {
    final referenceTime = now ?? DateTime.now();
    if (!message.isActive) return false;
    if (message.isExpiredAt(referenceTime)) return false;

    final platform = message.targetPlatform.toLowerCase();
    if (platform != 'all' && platform != 'mobile') return false;

    final audience = message.targetAudience.toLowerCase();
    if (audience == 'user') {
      return message.targetUserId != null &&
          message.targetUserId!.isNotEmpty &&
          message.targetUserId == userId;
    }

    if (message.targetUserId != null &&
        message.targetUserId!.isNotEmpty &&
        message.targetUserId != userId) {
      return false;
    }

    if (audience == 'free') return !isPaidUser;
    if (audience == 'paid') return isPaidUser;
    return true;
  }

  static Future<List<AdminMessage>> getMessages({
    bool forceRefresh = false,
    UserProfile? profile,
  }) async {
    User? user;
    try {
      user = _client.auth.currentUser;
    } catch (_) {
      return LocalCacheService.getCachedAdminMessages();
    }
    if (user == null) return [];

    if (_cacheOwnerUserId != user.id) {
      clearMemoryCache();
      _cacheOwnerUserId = user.id;
    }

    if (!forceRefresh && _memMessages != null && _isFresh(_memFetchedAt)) {
      return _memMessages!;
    }
    if (!forceRefresh && _inFlight != null) {
      return _inFlight!;
    }

    final userId = user.id;
    final isPaidUser = profile?.hasActivePaidPlan ?? false;

    final future = () async {
      try {
        final msgFuture = _client
            .from('admin_messages')
            .select(_selectColumns)
            .eq('is_active', true)
            .inFilter('target_platform', ['all', 'mobile'])
            .or('target_user_id.is.null,target_user_id.eq.$userId')
            .order('created_at', ascending: false)
            .limit(_queryLimit);

        final readsFuture = _client
            .from('admin_message_reads')
            .select('message_id')
            .eq('user_id', userId)
            .limit(100);

        final responses = await Future.wait<dynamic>([msgFuture, readsFuture]);
        final rawMessages = (responses[0] as List?) ?? const [];
        final rawReads = (responses[1] as List?) ?? const [];

        final readIds = rawReads
            .map((row) => (row as Map)['message_id']?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toSet();

        final now = DateTime.now();
        final list = <AdminMessage>[];
        for (final item in rawMessages) {
          final map = Map<String, dynamic>.from(item as Map);
          final parsed = AdminMessage.fromMap(
            map,
            isReadOverride: readIds.contains(map['id']?.toString() ?? ''),
          );
          if (matchesMobileAudience(
            message: parsed,
            userId: userId,
            isPaidUser: isPaidUser,
            now: now,
          )) {
            list.add(parsed);
          }
        }

        _memMessages = list;
        _memFetchedAt = DateTime.now();
        _publishUnreadCount(list);
        await LocalCacheService.saveAdminMessages(list);
        return list;
      } catch (e) {
        debugPrint('AdminMessagesService.getMessages skipped: $e');
        if (_memMessages != null) return _memMessages!;
        return LocalCacheService.getCachedAdminMessages();
      }
    }();

    _inFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    }
  }

  /// Syncs mobile admin messages and fires a native Android/iOS tray notification
  /// once for each newly arrived unread message so the user can tap to read it.
  static Future<List<AdminMessage>> syncAndNotifyNewMessages({
    UserProfile? profile,
    bool forceRefresh = false,
  }) async {
    User? user;
    try {
      user = _client.auth.currentUser;
    } catch (_) {
      return LocalCacheService.getCachedAdminMessages();
    }
    if (user == null) return [];

    final messages = await getMessages(
      forceRefresh: forceRefresh,
      profile: profile,
    );

    final notifiedIds = LocalCacheService.getNotifiedAdminMessageIds(user.id);
    final newUnread = messages
        .where((m) => !m.isRead && !notifiedIds.contains(m.id))
        .toList();

    if (newUnread.isNotEmpty) {
      final toNotify = newUnread.take(_maxImmediateNotificationsPerSync).toList();
      for (final msg in toNotify) {
        await InvoiceNotificationService.showAdminMessageNotification(
          messageId: msg.id,
          title: msg.title,
          body: msg.body,
          categoryLabel: msg.categoryLabel,
          category: msg.category,
        );
      }

      // Drop down an immediate heads-up in-app alert banner for the newest alert
      latestAlertBanner.value = newUnread.first;

      // Mark all currently visible unseen messages as notified so older items
      // don't flood the notification tray on subsequent syncs (they remain unread in Inbox).
      await LocalCacheService.markAdminMessagesNotified(
        user.id,
        newUnread.map((m) => m.id),
      );
    }

    return messages;
  }

  static Future<AdminMessage?> findMessageById(
    String messageId, {
    UserProfile? profile,
  }) async {
    if (messageId.trim().isEmpty) return null;

    if (_memMessages != null) {
      for (final m in _memMessages!) {
        if (m.id == messageId) return m;
      }
    }

    final cached = LocalCacheService.getCachedAdminMessages();
    for (final m in cached) {
      if (m.id == messageId) return m;
    }

    final fresh = await getMessages(forceRefresh: true, profile: profile);
    for (final m in fresh) {
      if (m.id == messageId) return m;
    }
    return null;
  }

  static Future<void> markAsRead(String messageId) async {
    if (messageId.trim().isEmpty) return;

    // Optimistic local & memory update
    if (_memMessages != null) {
      _memMessages = _memMessages!
          .map((m) => m.id == messageId ? m.copyWith(isRead: true) : m)
          .toList();
      _publishUnreadCount(_memMessages!);
      await LocalCacheService.saveAdminMessages(_memMessages!);
    } else {
      final cached = LocalCacheService.getCachedAdminMessages();
      if (cached.isNotEmpty) {
        final updated = cached
            .map((m) => m.id == messageId ? m.copyWith(isRead: true) : m)
            .toList();
        _publishUnreadCount(updated);
        await LocalCacheService.saveAdminMessages(updated);
      }
    }
    if (latestAlertBanner.value?.id == messageId) {
      latestAlertBanner.value = null;
    }

    try {
      final user = _client.auth.currentUser;
      if (user == null) return;
      await _client.from('admin_message_reads').upsert(
        {
          'message_id': messageId,
          'user_id': user.id,
          'read_at': DateTime.now().toIso8601String(),
        },
        onConflict: 'message_id,user_id',
      );
    } catch (e) {
      debugPrint('AdminMessagesService.markAsRead error: $e');
    }
  }

  static Future<void> markAllAsRead(Iterable<String> messageIds) async {
    final ids = messageIds.where((id) => id.trim().isNotEmpty).toSet();
    if (ids.isEmpty) return;

    if (_memMessages != null) {
      _memMessages = _memMessages!
          .map((m) => ids.contains(m.id) ? m.copyWith(isRead: true) : m)
          .toList();
      _publishUnreadCount(_memMessages!);
      await LocalCacheService.saveAdminMessages(_memMessages!);
    } else {
      final cached = LocalCacheService.getCachedAdminMessages();
      if (cached.isNotEmpty) {
        final updated = cached
            .map((m) => ids.contains(m.id) ? m.copyWith(isRead: true) : m)
            .toList();
        _publishUnreadCount(updated);
        await LocalCacheService.saveAdminMessages(updated);
      }
    }
    if (latestAlertBanner.value != null &&
        ids.contains(latestAlertBanner.value!.id)) {
      latestAlertBanner.value = null;
    }

    try {
      final user = _client.auth.currentUser;
      if (user == null) return;
      final nowIso = DateTime.now().toIso8601String();
      final rows = ids
          .map((id) => {
                'message_id': id,
                'user_id': user.id,
                'read_at': nowIso,
              })
          .toList();
      await _client
          .from('admin_message_reads')
          .upsert(rows, onConflict: 'message_id,user_id');
    } catch (e) {
      debugPrint('AdminMessagesService.markAllAsRead error: $e');
    }
  }
}
