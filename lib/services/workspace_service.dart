import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../core/sha256_util.dart';
import '../models/workspace_team.dart';
import 'local_cache_service.dart';
import 'supabase_service.dart';

/// Intentional user-actionable validation exception for team workspace actions.
class WorkspaceValidationException implements Exception {
  final String message;
  const WorkspaceValidationException(this.message);

  @override
  String toString() => message;
}

/// Multi-user Team Workspace service matching Web `src/services/workspace.service.js`.
class WorkspaceService {
  static SupabaseClient get _client => SupabaseService.client;

  /// Broadcast notifier incremented whenever the user switches workspaces,
  /// accepts a team invitation, or updates workspace details so all live
  /// bottom-navigation tabs refresh immediately.
  static final ValueNotifier<int> workspaceVersion = ValueNotifier<int>(0);

  /// Shared Owner Oversight scope across Dashboard, Invoices, Quotations,
  /// Expenses, and Team Workspace. Always defaults to consolidated `All Team`.
  static final ValueNotifier<OversightScope> oversightScopeNotifier =
      ValueNotifier<OversightScope>(const OversightScope.consolidated());

  static DateTime? _lastConsolidatedAt;
  static DateTime? get lastConsolidatedAt => _lastConsolidatedAt;

  // In-flight deduplication + 2-minute memory cache + epoch guard to prevent
  // stale in-flight fetches from overwriting a newly switched workspace or account.
  static const Duration _workspaceCacheTtl = Duration(minutes: 2);
  static int _cacheEpoch = 0;
  static WorkspaceSummary? _cachedActiveWorkspace;
  static String? _cachedActiveUserId;
  static DateTime? _cachedActiveAt;
  static String? _inFlightActiveUserId;
  static Future<WorkspaceSummary?>? _inFlightActiveWorkspace;
  static final Map<String, ({int epoch, DateTime fetchedAt, List<WorkspaceMember> members})>
      _filterableMembersCache = {};
  static final Map<String, Future<List<WorkspaceMember>>> _inFlightFilterableMembers = {};

  /// Monotonically increasing epoch incremented on every workspace switch,
  /// cache clear, sign-in, sign-up, or sign-out. Async fetches check this
  /// before committing responses to memory or disk caches.
  static int get cacheEpoch => _cacheEpoch;

  static int bumpCacheEpoch() => ++_cacheEpoch;

  /// Returns the active oversight scope ONLY if it applies to [workspaceId];
  /// otherwise returns consolidated `All Team` so stale filters never leak
  /// across workspaces.
  static OversightScope getOversightScope(String? workspaceId) {
    final current = oversightScopeNotifier.value;
    if (workspaceId != null &&
        workspaceId.trim().isNotEmpty &&
        current.appliesToWorkspace(workspaceId)) {
      return current;
    }
    return const OversightScope.consolidated();
  }

  static void setOversightScope(OversightScope scope) {
    if (oversightScopeNotifier.value != scope) {
      oversightScopeNotifier.value = scope;
    }
  }

  static void resetOversightScope() {
    const consolidated = OversightScope.consolidated();
    if (oversightScopeNotifier.value != consolidated) {
      oversightScopeNotifier.value = consolidated;
    }
  }

  static void _clearMemoryCachesInternal({bool resetScope = true}) {
    _cacheEpoch++;
    _cachedActiveWorkspace = null;
    _cachedActiveUserId = null;
    _cachedActiveAt = null;
    _inFlightActiveUserId = null;
    _inFlightActiveWorkspace = null;
    _filterableMembersCache.clear();
    _inFlightFilterableMembers.clear();
    if (resetScope) {
      resetOversightScope();
    }
  }

  static void clearMemoryCache() {
    _clearMemoryCachesInternal(resetScope: true);
  }

  /// Synchronously returns the cached active workspace for the current user
  /// (memory cache first, then SharedPreferences), so screens can initialize
  /// permission state on the very first frame without restricted UI flashing.
  static WorkspaceSummary? getCachedActiveWorkspace() {
    String? userId;
    try {
      userId = _client.auth.currentUser?.id;
    } catch (_) {
      userId = null;
    }
    if (userId != null &&
        userId.isNotEmpty &&
        _cachedActiveWorkspace != null &&
        _cachedActiveUserId == userId) {
      return _cachedActiveWorkspace;
    }
    return LocalCacheService.getActiveWorkspace(expectedUserId: userId);
  }

  static void notifyWorkspaceChanged() {
    clearMemoryCache();
    SupabaseService.clearMemoryCache();
    workspaceVersion.value++;
  }

  /// Clears disk & memory caches BEFORE fetching fresh profile/workspace state,
  /// then notifies live listeners once the new workspace is hydrated.
  static Future<void> _resetCachesAndRefreshWorkspace() async {
    await LocalCacheService.clearAll();
    clearMemoryCache();
    SupabaseService.clearMemoryCache();
    try {
      await Future.wait<dynamic>([
        getActiveWorkspace(forceRefresh: true),
        SupabaseService.getUserProfile(forceRefresh: true),
      ]);
    } catch (_) {
      // Listeners will still trigger their own refresh cleanly.
    } finally {
      workspaceVersion.value++;
    }
  }

  /// Strictly determines workspace ownership by `business_profiles.user_id == userId`.
  /// Never trusts matching `business_profiles.email` to prevent email-based owner spoofing.
  static bool isWorkspaceOwner(
    Map<String, dynamic>? businessProfile,
    String? userId,
  ) {
    if (businessProfile == null || userId == null || userId.trim().isEmpty) {
      return false;
    }
    final bpOwnerId = businessProfile['user_id']?.toString().trim();
    return bpOwnerId != null && bpOwnerId.isNotEmpty && bpOwnerId == userId.trim();
  }

  /// Pure evaluator for a single `business_subscriptions` row.
  static bool isBusinessSubscriptionActive(
    Map<String, dynamic> sub, {
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final status = (sub['status']?.toString() ?? '').trim().toLowerCase();
    final endAt = sub['end_at'] != null ? DateTime.tryParse(sub['end_at'].toString()) : null;
    final graceEnd = sub['grace_period_ends_at'] != null
        ? DateTime.tryParse(sub['grace_period_ends_at'].toString())
        : null;

    if (status == 'active') {
      return endAt == null || endAt.isAfter(refNow);
    }
    if (status == 'in_grace_period') {
      if (graceEnd != null) return graceEnd.isAfter(refNow);
      return endAt != null && endAt.isAfter(refNow);
    }
    return false;
  }

  /// Pure evaluator for a list of `business_subscriptions` rows scoped strictly
  /// to a single `businessProfileId` (prevents cross-workspace bleed and expired plan bypass).
  static ({
    bool hasActive,
    bool hasExpired,
    String? activePlanId,
    DateTime? planEndsAt,
  }) evaluateBusinessSubscriptions(
    List<dynamic> rows, {
    required String? businessProfileId,
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final targetBizId = businessProfileId?.trim();
    if (targetBizId == null || targetBizId.isEmpty) {
      return (hasActive: false, hasExpired: false, activePlanId: null, planEndsAt: null);
    }

    bool hasActive = false;
    bool hasExpired = false;
    String? activePlanId;
    DateTime? planEndsAt;

    for (final raw in rows) {
      if (raw is! Map) continue;
      final sub = Map<String, dynamic>.from(raw);
      final rowBizId = sub['business_profile_id']?.toString().trim();
      if (rowBizId != targetBizId) continue;

      final status = (sub['status']?.toString() ?? '').trim().toLowerCase();
      final endAt = sub['end_at'] != null ? DateTime.tryParse(sub['end_at'].toString()) : null;

      if (isBusinessSubscriptionActive(sub, now: refNow)) {
        hasActive = true;
        activePlanId ??= sub['plan_id']?.toString() ?? 'business_workspace';
        if (endAt != null && (planEndsAt == null || endAt.isAfter(planEndsAt))) {
          planEndsAt = endAt;
        }
        break;
      } else if (status == 'expired' ||
          status == 'cancelled' ||
          status == 'canceled' ||
          (endAt != null && !endAt.isAfter(refNow))) {
        hasExpired = true;
      }
    }

    return (
      hasActive: hasActive,
      hasExpired: hasExpired,
      activePlanId: activePlanId,
      planEndsAt: planEndsAt,
    );
  }

  static bool _isMissingRpcError(Object error) {
    if (error is PostgrestException) {
      final code = (error.code ?? '').toUpperCase();
      final msg = error.message.toLowerCase();
      if (code == '42883' || code == 'PGRST202') return true;
      if (msg.contains('could not find the function') ||
          (msg.contains('function') && msg.contains('does not exist'))) {
        return true;
      }
    }
    return false;
  }

  static const List<String> _knownDbRoles = [
    'admin',
    'manager',
    'accountant',
    'sales',
    'staff',
    'viewer',
  ];

  static const List<String> _knownMemberRoles = [
    'owner',
    'admin',
    'manager',
    'accountant',
    'sales',
    'staff',
    'viewer',
    'custom',
  ];

  static Map<String, dynamic>? _unwrapMap(dynamic value) {
    if (value == null) return null;
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is List && value.isNotEmpty && value.first is Map) {
      return Map<String, dynamic>.from(value.first as Map);
    }
    return null;
  }

  /// Automatically accepts any pending team invitations addressed to the current user's email.
  static Future<bool> autoAcceptPendingInvites() async {
    final user = _client.auth.currentUser;
    final email = user?.email?.trim().toLowerCase();
    if (user == null || email == null || email.isEmpty) return false;

    // 1. Try atomic Postgres RPC first (matches web)
    try {
      final res = await _client.rpc('accept_pending_invitation_for_current_user');
      if (res is Map && res['success'] == true && ((res['accepted_count'] as num?) ?? 0) > 0) {
        await _resetCachesAndRefreshWorkspace();
        return true;
      }
      if (res is Map && res['success'] == true) {
        return false;
      }
    } catch (e) {
      if (!_isMissingRpcError(e)) {
        return false;
      }
      // Fallback below only if RPC is unavailable
    }

    // 2. Fallback: find pending invitation matching email and upsert membership
    try {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final invite = await _client
          .from('business_invitations')
          .select('*')
          .ilike('email', email)
          .eq('status', 'pending')
          .gt('expires_at', nowIso)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();

      if (invite == null) return false;

      final bizId = invite['business_profile_id']?.toString();
      if (bizId == null || bizId.isEmpty) return false;

      final rawRole = (invite['role']?.toString() ?? 'sales').trim().toLowerCase();
      final dbRole = _knownMemberRoles.contains(rawRole) ? rawRole : 'custom';
      final rawPerms = invite['permissions'] is Map
          ? Map<String, dynamic>.from(invite['permissions'] as Map)
          : <String, dynamic>{};
      final perms = TeamPermissions.stripSecretKeys(rawPerms);

      await _client.from('business_members').upsert(
        {
          'business_profile_id': bizId,
          'user_id': user.id,
          'role': dbRole,
          'custom_permissions': perms,
          'invited_email': email,
          'status': 'active',
        },
        onConflict: 'business_profile_id,user_id',
      );

      await _client
          .from('business_invitations')
          .update({'status': 'accepted'})
          .eq('id', invite['id']);

      await _client
          .from('users')
          .update({'active_business_profile_id': bizId})
          .eq('id', user.id);

      await _resetCachesAndRefreshWorkspace();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Extracts a raw invite token from either a full web invite URL
  /// (e.g. `https://www.invoicenaijaapp.com/invite/<token>`) or a bare token string.
  static String extractRawInviteToken(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return '';

    final inviteMatch = RegExp(r'/invite/([^/?#\s]+)', caseSensitive: false).firstMatch(trimmed);
    if (inviteMatch != null && inviteMatch.group(1) != null) {
      return Uri.decodeComponent(inviteMatch.group(1)!.trim());
    }

    // If user pasted a full WhatsApp message containing the link, pull the URL token cleanly
    final urlMatch = RegExp(r'https?://[^\s]+/invite/([^/?#\s]+)', caseSensitive: false).firstMatch(trimmed);
    if (urlMatch != null && urlMatch.group(1) != null) {
      return Uri.decodeComponent(urlMatch.group(1)!.trim());
    }

    return trimmed;
  }

  /// Accepts a team workspace invitation directly inside the Mobile App using
  /// either the shared invite URL or raw invite token (1:1 parity with Web AcceptInvitation.jsx).
  static Future<String> acceptInvitationByLinkOrToken(String linkOrToken) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw const WorkspaceValidationException('Please log in first to accept this team invitation.');
    }

    final rawToken = extractRawInviteToken(linkOrToken);
    if (rawToken.isEmpty || rawToken.length < 8) {
      throw const WorkspaceValidationException(
        'Please paste a valid InvoiceNaija team invite link or code.',
      );
    }

    // 1. Try atomic Postgres RPC `accept_business_invitation` (matches Web 1:1)
    try {
      final res = await _client.rpc(
        'accept_business_invitation',
        params: {'p_raw_token': rawToken},
      );
      if (res is Map) {
        if (res['success'] == true) {
          await _resetCachesAndRefreshWorkspace();
          final wsName = res['business_name']?.toString();
          return (wsName != null && wsName.isNotEmpty)
              ? 'Joined $wsName team workspace!'
              : 'Successfully joined the team workspace!';
        }
        final rpcError = (res['error'] ?? res['message'])?.toString().trim();
        throw WorkspaceValidationException(
          (rpcError != null && rpcError.isNotEmpty)
              ? rpcError
              : 'Unable to accept this invitation. It may be invalid, expired, or for a different email.',
        );
      }
    } on WorkspaceValidationException {
      rethrow;
    } on PostgrestException catch (pe) {
      if (!_isMissingRpcError(pe)) {
        final msg = pe.message.trim();
        throw WorkspaceValidationException(
          msg.isNotEmpty
              ? msg
              : 'Unable to accept this team invitation right now.',
        );
      }
      // Fall through only when the RPC function itself does not exist yet
    } catch (_) {
      // Fall through to resilient SHA-256 token lookup only on unexpected RPC transport mismatch
    }

    // 2. Fallback: SHA-256 hash lookup on `business_invitations`
    final tokenHash = Sha256Util.hexDigest(rawToken);
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final invite = await _client
        .from('business_invitations')
        .select('*')
        .or('token_hash.eq.$tokenHash,token_hash.eq.$rawToken')
        .eq('status', 'pending')
        .gt('expires_at', nowIso)
        .maybeSingle();

    if (invite == null) {
      // Check if an email-matched pending invite exists for this signed-in user
      final autoAccepted = await autoAcceptPendingInvites();
      if (autoAccepted) {
        return 'Successfully joined your pending team workspace!';
      }
      throw const WorkspaceValidationException(
        'This invitation link is invalid, expired, or has already been used.',
      );
    }

    final invitedEmail = invite['email']?.toString().trim().toLowerCase() ?? '';
    final currentEmail = user.email?.trim().toLowerCase() ?? '';
    if (invitedEmail.isNotEmpty && currentEmail.isNotEmpty && invitedEmail != currentEmail) {
      throw WorkspaceValidationException(
        'This invitation was sent to $invitedEmail. Please log in with that email address to accept it.',
      );
    }

    final bizId = invite['business_profile_id']?.toString();
    if (bizId == null || bizId.isEmpty) {
      throw const WorkspaceValidationException('Invitation is missing workspace information.');
    }

    final rawRole = (invite['role']?.toString() ?? 'sales').trim().toLowerCase();
    final dbRole = _knownMemberRoles.contains(rawRole) ? rawRole : 'custom';
    final rawPerms = invite['permissions'] is Map
        ? Map<String, dynamic>.from(invite['permissions'] as Map)
        : <String, dynamic>{};
    final perms = TeamPermissions.stripSecretKeys(rawPerms);

    await _client.from('business_members').upsert(
      {
        'business_profile_id': bizId,
        'user_id': user.id,
        'role': dbRole,
        'custom_permissions': perms,
        'invited_email': currentEmail.isNotEmpty ? currentEmail : invitedEmail,
        'status': 'active',
      },
      onConflict: 'business_profile_id,user_id',
    );

    await _client
        .from('business_invitations')
        .update({'status': 'accepted'})
        .eq('id', invite['id']);

    await _client
        .from('users')
        .update({'active_business_profile_id': bizId})
        .eq('id', user.id);

    await _resetCachesAndRefreshWorkspace();
    return 'Successfully joined the team workspace!';
  }

  /// Resolves the current user's active workspace and role/permissions.
  /// Deduplicates concurrent calls, persists to LocalCacheService, and guards
  /// cache writes with `cacheEpoch` so stale in-flight fetches never overwrite
  /// a newly switched workspace or account.
  static Future<WorkspaceSummary?> getActiveWorkspace({bool forceRefresh = false}) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      clearMemoryCache();
      return null;
    }

    if (!forceRefresh &&
        _cachedActiveUserId == user.id &&
        _cachedActiveAt != null &&
        DateTime.now().difference(_cachedActiveAt!) < _workspaceCacheTtl) {
      return _cachedActiveWorkspace;
    }

    if (!forceRefresh && _inFlightActiveWorkspace != null && _inFlightActiveUserId == user.id) {
      return _inFlightActiveWorkspace!;
    }

    final epoch = _cacheEpoch;
    final future = _fetchActiveWorkspaceFromNetwork(user);
    _inFlightActiveUserId = user.id;
    _inFlightActiveWorkspace = future;
    try {
      final result = await future;
      if (epoch == _cacheEpoch && _client.auth.currentUser?.id == user.id) {
        _cachedActiveWorkspace = result;
        _cachedActiveUserId = user.id;
        _cachedActiveAt = DateTime.now();
        await LocalCacheService.saveActiveWorkspace(result, userId: user.id);
      }
      return result;
    } finally {
      if (identical(_inFlightActiveWorkspace, future)) {
        _inFlightActiveWorkspace = null;
        _inFlightActiveUserId = null;
      }
    }
  }

  /// Unified deterministic 4-step workspace resolver shared by both
  /// `WorkspaceService.getActiveWorkspace` and `SupabaseService.getUserProfile`:
  ///   1. Verified `users.active_business_profile_id` (non-deleted AND owned by `user_id` or active `business_members` row)
  ///   2. Active `business_members` row joining a non-deleted `business_profiles` row
  ///   3. Owned non-deleted `business_profiles` row with an active `business_subscriptions` row
  ///   4. Best owned non-deleted `business_profiles` row (`user_id == user.id`)
  static Future<
      ({
        Map<String, dynamic> bp,
        String userRole,
        bool isOwner,
        Map<String, dynamic> customPermissions,
      })?> resolveActiveBusinessProfileRecord(
    User user, {
    bool hasExplicitActiveId = false,
    String? explicitActiveBusinessProfileId,
  }) async {
    // 1. Check explicitly selected active_business_profile_id
    try {
      String? activeId;
      if (hasExplicitActiveId) {
        activeId = explicitActiveBusinessProfileId;
      } else {
        final userRow = await _client
            .from('users')
            .select('active_business_profile_id')
            .eq('id', user.id)
            .maybeSingle();
        activeId = userRow?['active_business_profile_id']?.toString();
      }

      if (activeId != null && activeId.isNotEmpty) {
        final bp = await _client
            .from('business_profiles')
            .select('*')
            .eq('id', activeId)
            .isFilter('deleted_at', null)
            .maybeSingle();

        if (bp != null) {
          if (isWorkspaceOwner(bp, user.id)) {
            return (
              bp: Map<String, dynamic>.from(bp),
              userRole: 'owner',
              isOwner: true,
              customPermissions: const <String, dynamic>{},
            );
          }

          final membership = await _client
              .from('business_members')
              .select('role, custom_permissions')
              .eq('business_profile_id', activeId)
              .eq('user_id', user.id)
              .eq('status', 'active')
              .maybeSingle();

          if (membership != null) {
            final rawPerms = membership['custom_permissions'] is Map
                ? Map<String, dynamic>.from(membership['custom_permissions'] as Map)
                : <String, dynamic>{};
            final perms = TeamPermissions.stripSecretKeys(rawPerms);
            final memberRole = (membership['role']?.toString() ?? 'staff').trim().toLowerCase();
            return (
              bp: Map<String, dynamic>.from(bp),
              userRole: memberRole == 'owner' ? 'admin' : memberRole,
              isOwner: false,
              customPermissions: perms,
            );
          }
        }
      }
    } catch (_) {}

    // 2. Check active team membership (joining non-deleted business_profiles)
    try {
      final memberships = await _client
          .from('business_members')
          .select('role, custom_permissions, business_profile_id, business_profiles(*)')
          .eq('user_id', user.id)
          .eq('status', 'active')
          .limit(10);

      for (final raw in (memberships as List)) {
        if (raw is! Map) continue;
        final membership = Map<String, dynamic>.from(raw);
        var bp = _unwrapMap(membership['business_profiles']);
        final bpId = membership['business_profile_id']?.toString();
        if (bp == null && bpId != null && bpId.isNotEmpty) {
          bp = await _client
              .from('business_profiles')
              .select('*')
              .eq('id', bpId)
              .isFilter('deleted_at', null)
              .maybeSingle();
        }
        if (bp == null || bp['deleted_at'] != null) continue;

        final isOwner = isWorkspaceOwner(bp, user.id);
        final memberRole = (membership['role']?.toString() ?? 'staff').trim().toLowerCase();
        final rawPerms = membership['custom_permissions'] is Map
            ? Map<String, dynamic>.from(membership['custom_permissions'] as Map)
            : <String, dynamic>{};
        final perms = isOwner ? const <String, dynamic>{} : TeamPermissions.stripSecretKeys(rawPerms);
        return (
          bp: Map<String, dynamic>.from(bp),
          userRole: isOwner ? 'owner' : (memberRole == 'owner' ? 'admin' : memberRole),
          isOwner: isOwner,
          customPermissions: perms,
        );
      }
    } catch (_) {}

    // 3. Check if owner has an active subscribed Business Workspace profile
    try {
      final now = DateTime.now();
      final subRows = await _client
          .from('business_subscriptions')
          .select('business_profile_id, status, end_at, grace_period_ends_at')
          .eq('owner_user_id', user.id)
          .inFilter('status', ['active', 'in_grace_period'])
          .order('end_at', ascending: false)
          .limit(5);

      for (final rawSub in (subRows as List)) {
        if (rawSub is! Map) continue;
        final sub = Map<String, dynamic>.from(rawSub);
        if (!isBusinessSubscriptionActive(sub, now: now)) continue;
        final subBizId = sub['business_profile_id']?.toString();
        if (subBizId == null || subBizId.isEmpty) continue;

        final bp = await _client
            .from('business_profiles')
            .select('*')
            .eq('id', subBizId)
            .eq('user_id', user.id)
            .isFilter('deleted_at', null)
            .maybeSingle();
        if (bp != null) {
          return (
            bp: Map<String, dynamic>.from(bp),
            userRole: 'owner',
            isOwner: true,
            customPermissions: const <String, dynamic>{},
          );
        }
      }
    } catch (_) {}

    // 4. Fallback to best owned business profile
    try {
      final owned = await _client
          .from('business_profiles')
          .select('*')
          .eq('user_id', user.id)
          .isFilter('deleted_at', null)
          .order('created_at', ascending: false)
          .limit(1);

      if (owned.isNotEmpty) {
        return (
          bp: Map<String, dynamic>.from(owned.first),
          userRole: 'owner',
          isOwner: true,
          customPermissions: const <String, dynamic>{},
        );
      }
    } catch (_) {}

    return null;
  }

  static Future<WorkspaceSummary?> _fetchActiveWorkspaceFromNetwork(User user) async {
    final resolved = await resolveActiveBusinessProfileRecord(user);
    if (resolved == null) return null;
    return WorkspaceSummary.fromBusinessProfile(
      resolved.bp,
      userRole: resolved.userRole,
      isOwner: resolved.isOwner,
      customPermissions: resolved.customPermissions,
    );
  }

  /// Lists all workspaces accessible by the current user (owned + active memberships).
  static Future<List<WorkspaceSummary>> getUserWorkspaces() async {
    final user = _client.auth.currentUser;
    if (user == null) return [];

    final workspaces = <WorkspaceSummary>[];
    final seenIds = <String>{};

    // Owned profiles
    try {
      final owned = await _client
          .from('business_profiles')
          .select('*')
          .eq('user_id', user.id)
          .isFilter('deleted_at', null)
          .order('created_at', ascending: false);

      for (final bp in owned) {
        final id = bp['id']?.toString() ?? '';
        if (id.isNotEmpty && seenIds.add(id)) {
          workspaces.add(
            WorkspaceSummary.fromBusinessProfile(
              bp,
              userRole: 'owner',
              isOwner: true,
            ),
          );
        }
      }
    } catch (_) {}

    // Team memberships
    try {
      final memberships = await _client
          .from('business_members')
          .select('role, custom_permissions, business_profile_id, business_profiles(*)')
          .eq('user_id', user.id)
          .eq('status', 'active');

      for (final m in memberships) {
        var bp = _unwrapMap(m['business_profiles']);
        final bpId = m['business_profile_id']?.toString();
        if (bp == null && bpId != null) {
          bp = await _client
              .from('business_profiles')
              .select('*')
              .eq('id', bpId)
              .isFilter('deleted_at', null)
              .maybeSingle();
        }
        final id = bp?['id']?.toString() ?? '';
        if (bp != null && bp['deleted_at'] == null && id.isNotEmpty && seenIds.add(id)) {
          final memberRole = (m['role']?.toString() ?? 'staff').trim().toLowerCase();
          final isOwner = isWorkspaceOwner(bp, user.id);
          final rawPerms = m['custom_permissions'] is Map
              ? Map<String, dynamic>.from(m['custom_permissions'] as Map)
              : <String, dynamic>{};
          final perms = TeamPermissions.stripSecretKeys(rawPerms);
          workspaces.add(
            WorkspaceSummary.fromBusinessProfile(
              bp,
              userRole: isOwner ? 'owner' : (memberRole == 'owner' ? 'admin' : memberRole),
              isOwner: isOwner,
              customPermissions: isOwner ? const {} : perms,
            ),
          );
        }
      }
    } catch (_) {}

    return workspaces;
  }

  /// Switches the user's active workspace and refreshes local caches cleanly.
  static Future<void> switchWorkspace(String businessProfileId) async {
    final user = _client.auth.currentUser;
    if (user == null) throw Exception('Not authenticated');

    await _client.from('users').update({
      'active_business_profile_id': businessProfileId,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', user.id);

    await _resetCachesAndRefreshWorkspace();
  }

  /// Fetches active team members for a workspace (excluding inactive/removed rows).
  static Future<List<WorkspaceMember>> getWorkspaceMembers(String businessProfileId) async {
    if (businessProfileId.isEmpty) return [];

    final membersRaw = await _client
        .from('business_members')
        .select('id, user_id, business_profile_id, role, custom_permissions, status, invited_email, created_at')
        .eq('business_profile_id', businessProfileId)
        .eq('status', 'active')
        .order('created_at', ascending: true);

    final userIds = (membersRaw as List)
        .map((m) => m['user_id']?.toString())
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    final emailByUserId = <String, String>{};
    if (userIds.isNotEmpty) {
      try {
        final usersRows = await _client
            .from('users')
            .select('id, email')
            .inFilter('id', userIds);
        for (final u in usersRows) {
          final uid = u['id']?.toString();
          final email = u['email']?.toString();
          if (uid != null && email != null) {
            emailByUserId[uid] = email;
          }
        }
      } catch (_) {}
    }

    return membersRaw.map((row) {
      final map = Map<String, dynamic>.from(row as Map);
      final uid = map['user_id']?.toString();
      return WorkspaceMember.fromMap(
        map,
        resolvedEmail: uid != null ? emailByUserId[uid] : null,
      );
    }).toList();
  }

  /// Pure filter for active, non-owner team members deduplicated by `userId`.
  static List<WorkspaceMember> filterActiveNonOwnerMembers(
    List<WorkspaceMember> members, {
    String? ownerUserId,
  }) {
    final seenUserIds = <String>{};
    final ownerUid = ownerUserId?.trim();
    final filtered = <WorkspaceMember>[];
    for (final m in members) {
      final status = m.status.trim().toLowerCase();
      final role = m.role.trim().toLowerCase();
      final uid = m.userId?.trim() ?? '';
      if (status != 'active') continue;
      if (role == 'owner' || m.isOwner) continue;
      if (uid.isEmpty) continue;
      if (ownerUid != null && ownerUid.isNotEmpty && uid == ownerUid) continue;
      if (!seenUserIds.add(uid)) continue;
      filtered.add(m);
    }
    return List<WorkspaceMember>.unmodifiable(filtered);
  }

  /// Returns active, non-owner team members eligible for Owner Oversight filtering.
  /// Cached in memory by `(businessProfileId, cacheEpoch)` so switching tabs is instant
  /// and strictly epoch-safe across workspace switches and sign-outs.
  static Future<List<WorkspaceMember>> getActiveFilterableMembers(
    String businessProfileId, {
    bool forceRefresh = false,
  }) async {
    final bizId = businessProfileId.trim();
    if (bizId.isEmpty) return const <WorkspaceMember>[];

    final epoch = _cacheEpoch;
    final cached = _filterableMembersCache[bizId];
    if (!forceRefresh &&
        cached != null &&
        cached.epoch == epoch &&
        DateTime.now().difference(cached.fetchedAt) < _workspaceCacheTtl) {
      return cached.members;
    }

    final flightKey = '$bizId@$epoch';
    if (!forceRefresh && _inFlightFilterableMembers.containsKey(flightKey)) {
      return _inFlightFilterableMembers[flightKey]!;
    }

    final future = () async {
      try {
        final rawMembers = await getWorkspaceMembers(bizId);
        String? ownerUid;
        if (_cachedActiveWorkspace != null && _cachedActiveWorkspace!.id == bizId) {
          ownerUid = _cachedActiveWorkspace!.ownerUserId;
        }
        if (ownerUid == null || ownerUid.isEmpty) {
          try {
            ownerUid = _client.auth.currentUser?.id;
          } catch (_) {}
        }

        final filtered = filterActiveNonOwnerMembers(
          rawMembers,
          ownerUserId: ownerUid,
        );
        if (epoch == _cacheEpoch) {
          _filterableMembersCache[bizId] = (
            epoch: epoch,
            fetchedAt: DateTime.now(),
            members: filtered,
          );
        }
        return filtered;
      } catch (_) {
        if (cached != null && cached.epoch == _cacheEpoch) {
          return cached.members;
        }
        return const <WorkspaceMember>[];
      }
    }();

    _inFlightFilterableMembers[flightKey] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightFilterableMembers[flightKey], future)) {
        _inFlightFilterableMembers.remove(flightKey);
      }
    }
  }

  /// Consolidates all team records for [businessProfileId]:
  /// logs an audit entry (non-fatal), wipes disk & memory caches, bumps cacheEpoch,
  /// resets oversight scope to consolidated `All Team`, and notifies mounted screens.
  static Future<void> consolidateWorkspace(String businessProfileId) async {
    final bizId = businessProfileId.trim();
    if (bizId.isEmpty) return;

    try {
      await logWorkspaceActivity(
        businessProfileId: bizId,
        action: 'consolidate_team_data',
        entityType: 'workspace',
        entityId: bizId,
        details: {
          'summary': 'Consolidated team workspace records',
          'consolidated_at': DateTime.now().toUtc().toIso8601String(),
        },
      );
    } catch (_) {
      // Non-fatal: consolidation proceeds even if audit logging fails or is offline
    }

    _lastConsolidatedAt = DateTime.now();
    await LocalCacheService.clearAll();
    SupabaseService.clearMemoryCache();
    _clearMemoryCachesInternal(resetScope: false);
    oversightScopeNotifier.value = OversightScope.consolidated(
      workspaceId: bizId,
    );
    workspaceVersion.value++;
  }

  /// Lists active (non-expired) pending invitations for a workspace.
  static Future<List<WorkspaceInvitation>> getWorkspaceInvitations(String businessProfileId) async {
    if (businessProfileId.isEmpty) return [];

    final nowIso = DateTime.now().toUtc().toIso8601String();
    final rows = await _client
        .from('business_invitations')
        .select('*')
        .eq('business_profile_id', businessProfileId)
        .eq('status', 'pending')
        .gt('expires_at', nowIso)
        .order('created_at', ascending: false);

    return (rows as List)
        .map((r) => WorkspaceInvitation.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  /// Checks whether this workspace has an active Business Workspace subscription (5 staff seats)
  /// or belongs to a platform admin. Scoped strictly to `businessProfileId` (no cross-workspace bleed).
  static Future<WorkspaceSubscriptionInfo> getWorkspaceSubscriptionInfo(String businessProfileId) async {
    final user = _client.auth.currentUser;
    bool isExemptAdmin = false;

    if (user != null) {
      try {
        final uDoc = await _client
            .from('users')
            .select('role')
            .eq('id', user.id)
            .maybeSingle();
        if (uDoc?['role']?.toString() == 'admin') {
          isExemptAdmin = true;
        }
      } catch (_) {}
    }

    if (businessProfileId.isNotEmpty) {
      try {
        final now = DateTime.now();
        final rows = await _client
            .from('business_subscriptions')
            .select('id, status, plan_id, end_at, grace_period_ends_at, business_profile_id, owner_user_id')
            .eq('business_profile_id', businessProfileId)
            .inFilter('status', ['active', 'in_grace_period'])
            .order('end_at', ascending: false)
            .limit(5);

        final eval = evaluateBusinessSubscriptions(
          rows as List<dynamic>,
          businessProfileId: businessProfileId,
          now: now,
        );
        if (eval.hasActive) {
          final pid = (eval.activePlanId ?? '').toLowerCase();
          final label = (pid.contains('year') || pid.contains('annual'))
              ? 'Business Workspace (Annual)'
              : (pid.contains('month') ? 'Business Workspace (Monthly)' : 'Business Workspace Plan');
          return WorkspaceSubscriptionInfo(
            hasBusinessPlan: true,
            isExemptAdmin: isExemptAdmin,
            planName: label,
            endAt: eval.planEndsAt,
            seatLimit: TeamPermissions.maxStaffSeats,
          );
        }
      } catch (_) {}
    }

    return WorkspaceSubscriptionInfo(
      hasBusinessPlan: false,
      isExemptAdmin: isExemptAdmin,
      planName: isExemptAdmin ? 'Admin Unlimited Access' : 'Solo Plan (0 Staff Seats)',
      seatLimit: isExemptAdmin ? TeamPermissions.maxStaffSeats : 0,
    );
  }

  /// Creates a team invitation adhering to Web DB constraints, Business Plan check, and 5-seat limit.
  static Future<WorkspaceInvitation> createInvitation({
    required String businessProfileId,
    required String email,
    required String role,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) throw Exception('Not authenticated');

    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      throw const WorkspaceValidationException('Please enter a valid staff email address.');
    }

    // 1. Verify active Business Workspace subscription (or admin exemption)
    final subInfo = await getWorkspaceSubscriptionInfo(businessProfileId);
    if (!subInfo.canInviteStaff) {
      throw const WorkspaceValidationException(
        'An active Business Workspace subscription (₦5,000/mo or ₦50,000/yr) is required to invite team members. Upgrade on web to unlock up to 5 staff seats.',
      );
    }

    // 2. Enforce 5-staff seat limit
    final results = await Future.wait([
      getWorkspaceMembers(businessProfileId),
      getWorkspaceInvitations(businessProfileId),
    ]);
    final currentMembers = results[0] as List<WorkspaceMember>;
    final currentInvites = results[1] as List<WorkspaceInvitation>;

    final activeStaffCount = currentMembers
        .where((m) => m.role != 'owner' && m.status == 'active')
        .length;
    final pendingCount = currentInvites.where((i) => i.status == 'pending').length;

    if ((activeStaffCount + pendingCount) >= TeamPermissions.maxStaffSeats) {
      throw WorkspaceValidationException(
        'Workspace seat limit reached. The Business Workspace plan includes up to ${TeamPermissions.maxStaffSeats} staff members.',
      );
    }

    if (currentMembers.any((m) => m.email.toLowerCase() == cleanEmail)) {
      throw WorkspaceValidationException('$cleanEmail is already a member of this workspace.');
    }
    if (currentInvites.any((i) => i.email.toLowerCase() == cleanEmail)) {
      throw WorkspaceValidationException('$cleanEmail already has a pending invitation.');
    }

    // 3. Generate raw 64-hex token + SHA-256 hash (100% compatible with web accept link!)
    const uuid = Uuid();
    final rawToken = uuid.v4().replaceAll('-', '') + uuid.v4().replaceAll('-', '');
    final tokenHash = Sha256Util.hexDigest(rawToken);

    final normalizedRole = role.trim().toLowerCase();
    final dbRole = _knownDbRoles.contains(normalizedRole) ? normalizedRole : 'custom';
    final roleTitle = TeamPermissions.getDisplayRole(normalizedRole);

    final permissions = <String, dynamic>{
      ...TeamPermissions.getDefaultPermissionsForRole(normalizedRole),
      'role_title': roleTitle,
      'custom_role_title': roleTitle,
      'raw_token': rawToken,
    };

    final inserted = await _client
        .from('business_invitations')
        .insert({
          'business_profile_id': businessProfileId,
          'email': cleanEmail,
          'role': dbRole,
          'permissions': permissions,
          'token_hash': tokenHash,
          'invited_by': user.id,
          'status': 'pending',
        })
        .select()
        .single();

    return WorkspaceInvitation.fromMap(inserted, overrideRawToken: rawToken);
  }

  /// Revokes a pending invitation via RPC (with direct fallback).
  static Future<void> cancelInvitation(String invitationId) async {
    if (invitationId.isEmpty) return;

    try {
      final res = await _client.rpc(
        'revoke_business_invitation',
        params: {'p_invitation_id': invitationId},
      );
      if (res is Map && res['success'] == true) return;
    } catch (_) {
      // Fallback below
    }

    await _client
        .from('business_invitations')
        .update({'status': 'revoked'})
        .eq('id', invitationId);
  }

  /// Updates an active team member's role and preset permissions.
  static Future<void> updateMemberRole(String memberId, String newRole) async {
    final normalized = newRole.trim().toLowerCase();
    final dbRole = _knownMemberRoles.contains(normalized) ? normalized : 'custom';
    final roleTitle = TeamPermissions.getDisplayRole(normalized);

    final permissions = <String, dynamic>{
      ...TeamPermissions.getDefaultPermissionsForRole(normalized),
      'role_title': roleTitle,
      'custom_role_title': roleTitle,
    };

    await _client.from('business_members').update({
      'role': dbRole,
      'custom_permissions': permissions,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', memberId);
    _filterableMembersCache.clear();
    _inFlightFilterableMembers.clear();
  }

  /// Removes a team member and transfers their business records to the owner via atomic RPC.
  /// Never deletes the membership row if record transfer fails, preventing orphaned records.
  static Future<void> removeMember({
    required String businessProfileId,
    required WorkspaceMember member,
    required String ownerId,
  }) async {
    try {
      final res = await _client.rpc(
        'transfer_member_records_and_remove',
        params: {
          'p_business_profile_id': businessProfileId,
          'p_member_user_id': member.userId,
          'p_member_id': member.id,
          'p_owner_id': ownerId,
          'p_member_email': member.email,
        },
      );
      if (res is Map && res['success'] == true) {
        _filterableMembersCache.clear();
        _inFlightFilterableMembers.clear();
        if (member.userId != null &&
            oversightScopeNotifier.value.memberId == member.userId) {
          resetOversightScope();
        }
        return;
      }
      final rpcError = res is Map ? (res['error'] ?? res['message'])?.toString().trim() : null;
      throw WorkspaceValidationException(
        (rpcError != null && rpcError.isNotEmpty)
            ? rpcError
            : 'Unable to transfer this member\'s records and remove them right now. Please try again.',
      );
    } on WorkspaceValidationException {
      rethrow;
    } on PostgrestException catch (pe) {
      final msg = pe.message.trim();
      throw WorkspaceValidationException(
        msg.isNotEmpty && !_isMissingRpcError(pe)
            ? msg
            : 'Unable to safely transfer this member\'s records right now. Please try again or offboard them from the web portal.',
      );
    } catch (_) {
      throw const WorkspaceValidationException(
        'Unable to safely transfer this member\'s records right now. No member data was deleted.',
      );
    }
  }

  // -------------------------------------------------------------
  // STAFF ACTIVITY MONITORING & PERFORMANCE STATS (1:1 WITH WEB)
  // -------------------------------------------------------------

  /// Non-blocking audit log writer to `public.business_activity_logs`.
  /// Matches Web `src/services/activity.service.js` so Mobile & Web share one unified feed.
  static Future<void> logWorkspaceActivity({
    required String? businessProfileId,
    required String action,
    required String entityType,
    required String entityId,
    Map<String, dynamic> details = const {},
  }) async {
    if (businessProfileId == null || businessProfileId.isEmpty) return;
    final user = _client.auth.currentUser;
    if (user == null) return;

    try {
      final email = (details['member_email']?.toString().trim().isNotEmpty == true)
          ? details['member_email'].toString().trim()
          : (user.email ?? '');
      final memberName = (details['member_name']?.toString().trim().isNotEmpty == true)
          ? details['member_name'].toString().trim()
          : (email.isNotEmpty ? TeamPermissions.formatNameFromEmail(email) : 'Team Member');

      final enrichedDetails = <String, dynamic>{
        ...details,
        'member_name': memberName,
        if (email.isNotEmpty) 'member_email': email,
        'source': 'mobile',
      };

      await _client.from('business_activity_logs').insert({
        'business_profile_id': businessProfileId,
        'user_id': user.id,
        'action': action,
        'entity_type': entityType,
        'entity_id': entityId,
        'details': enrichedDetails,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (_) {
      // Non-blocking: never break primary business actions if activity logging fails
    }
  }

  /// Fetches recent workspace activity logs enriched with member names & roles.
  static Future<List<WorkspaceActivity>> getWorkspaceActivities(
    String businessProfileId, {
    int limit = 60,
    String? memberId,
    String? entityType,
  }) async {
    if (businessProfileId.isEmpty) return [];

    try {
      var query = _client
          .from('business_activity_logs')
          .select('*')
          .eq('business_profile_id', businessProfileId);

      if (memberId != null && memberId.isNotEmpty && memberId != 'all') {
        query = query.eq('user_id', memberId);
      }
      if (entityType != null && entityType.isNotEmpty && entityType != 'all') {
        query = query.eq('entity_type', entityType);
      }

      final rawLogs = await query.order('created_at', ascending: false).limit(limit);
      final logs = (rawLogs as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      if (logs.isEmpty) return [];

      // Enrich member names/roles from business_members & users
      final userIds = logs
          .map((l) => l['user_id']?.toString())
          .whereType<String>()
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();

      final nameByUid = <String, String>{};
      final emailByUid = <String, String>{};
      final roleByUid = <String, String>{};

      try {
        final members = await getWorkspaceMembers(businessProfileId);
        for (final m in members) {
          if (m.userId != null && m.userId!.isNotEmpty) {
            nameByUid[m.userId!] = m.name;
            emailByUid[m.userId!] = m.email;
            roleByUid[m.userId!] = m.displayRole;
          }
        }
      } catch (_) {}

      if (userIds.isNotEmpty) {
        try {
          final usersRows = await _client
              .from('users')
              .select('id, email')
              .inFilter('id', userIds);
          for (final u in usersRows) {
            final uid = u['id']?.toString();
            final email = u['email']?.toString();
            if (uid != null && email != null && email.isNotEmpty) {
              emailByUid.putIfAbsent(uid, () => email);
              nameByUid.putIfAbsent(uid, () => TeamPermissions.formatNameFromEmail(email));
            }
          }
        } catch (_) {}
      }

      return logs.map((row) {
        final uid = row['user_id']?.toString();
        return WorkspaceActivity.fromMap(
          row,
          resolvedName: uid != null ? nameByUid[uid] : null,
          resolvedEmail: uid != null ? emailByUid[uid] : null,
          resolvedRole: uid != null ? roleByUid[uid] : null,
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  /// Aggregates per-staff invoice count, billed revenue, and cash collected for owners/managers.
  /// Excludes `cancelled`, `written_off`, and `draft` invoices, and tracks totals per currency
  /// so multi-currency invoices are never blindly summed together.
  static Future<Map<String, StaffPerformanceStat>> getStaffPerformanceStats(
    String businessProfileId,
  ) async {
    if (businessProfileId.isEmpty) return {};

    try {
      final rows = await _client
          .from('invoices')
          .select('user_id, created_by, total, amount_paid, status, currency')
          .eq('business_profile_id', businessProfileId)
          .isFilter('deleted_at', null);

      final counts = <String, int>{};
      final billedByUserCurrency = <String, Map<String, double>>{};
      final collectedByUserCurrency = <String, Map<String, double>>{};

      for (final r in (rows as List)) {
        final status = (r['status']?.toString() ?? '').trim().toLowerCase();
        if (status == 'cancelled' || status == 'written_off' || status == 'draft') continue;
        final actorId = (r['created_by'] ?? r['user_id'])?.toString();
        if (actorId == null || actorId.isEmpty) continue;

        final currencyRaw = (r['currency']?.toString() ?? 'NGN').trim().toUpperCase();
        final currency = currencyRaw.isEmpty ? 'NGN' : currencyRaw;

        final total = (r['total'] is num) ? (r['total'] as num).toDouble() : 0.0;
        final paid = status == 'paid'
            ? total
            : ((r['amount_paid'] is num) ? (r['amount_paid'] as num).toDouble() : 0.0);

        counts[actorId] = (counts[actorId] ?? 0) + 1;
        final userBilled = billedByUserCurrency.putIfAbsent(actorId, () => <String, double>{});
        final userCollected = collectedByUserCurrency.putIfAbsent(actorId, () => <String, double>{});
        userBilled[currency] = (userBilled[currency] ?? 0.0) + total;
        userCollected[currency] = (userCollected[currency] ?? 0.0) + paid;
      }

      final result = <String, StaffPerformanceStat>{};
      for (final uid in counts.keys) {
        final bMap = billedByUserCurrency[uid] ?? const <String, double>{};
        final cMap = collectedByUserCurrency[uid] ?? const <String, double>{};
        String primaryCurr = 'NGN';
        if (bMap.isNotEmpty && !bMap.containsKey('NGN')) {
          primaryCurr = bMap.entries
              .reduce((a, b) => a.value >= b.value ? a : b)
              .key;
        }
        result[uid] = StaffPerformanceStat(
          userId: uid,
          invoiceCount: counts[uid] ?? 0,
          totalBilled: bMap[primaryCurr] ?? 0.0,
          totalCollected: cMap[primaryCurr] ?? 0.0,
          primaryCurrency: primaryCurr,
          billedByCurrency: Map<String, double>.unmodifiable(bMap),
          collectedByCurrency: Map<String, double>.unmodifiable(cMap),
        );
      }
      return result;
    } catch (_) {
      return {};
    }
  }
}
