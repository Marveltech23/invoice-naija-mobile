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

  // In-flight deduplication + 2-minute memory cache to eliminate redundant
  // active-workspace HTTP waterfalls and conserve Supabase egress.
  static const Duration _workspaceCacheTtl = Duration(minutes: 2);
  static WorkspaceSummary? _cachedActiveWorkspace;
  static String? _cachedActiveUserId;
  static DateTime? _cachedActiveAt;
  static String? _inFlightActiveUserId;
  static Future<WorkspaceSummary?>? _inFlightActiveWorkspace;

  static void clearMemoryCache() {
    _cachedActiveWorkspace = null;
    _cachedActiveUserId = null;
    _cachedActiveAt = null;
    _inFlightActiveUserId = null;
    _inFlightActiveWorkspace = null;
  }

  static void notifyWorkspaceChanged() {
    clearMemoryCache();
    SupabaseService.clearMemoryCache();
    workspaceVersion.value++;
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
        notifyWorkspaceChanged();
        return true;
      }
    } catch (_) {
      // Fallback below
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
      final perms = invite['permissions'] is Map
          ? Map<String, dynamic>.from(invite['permissions'] as Map)
          : <String, dynamic>{};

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

      await LocalCacheService.clearAll();
      await SupabaseService.getUserProfile();
      notifyWorkspaceChanged();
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
      if (res is Map && res['success'] == true) {
        await LocalCacheService.clearAll();
        await SupabaseService.getUserProfile();
        notifyWorkspaceChanged();
        final wsName = res['business_name']?.toString();
        return (wsName != null && wsName.isNotEmpty)
            ? 'Joined $wsName team workspace!'
            : 'Successfully joined the team workspace!';
      }
    } catch (_) {
      // Fall through to resilient SHA-256 token lookup below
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

    final bizId = invite['business_profile_id']?.toString();
    if (bizId == null || bizId.isEmpty) {
      throw const WorkspaceValidationException('Invitation is missing workspace information.');
    }

    final rawRole = (invite['role']?.toString() ?? 'sales').trim().toLowerCase();
    final dbRole = _knownMemberRoles.contains(rawRole) ? rawRole : 'custom';
    final perms = invite['permissions'] is Map
        ? Map<String, dynamic>.from(invite['permissions'] as Map)
        : <String, dynamic>{};

    await _client.from('business_members').upsert(
      {
        'business_profile_id': bizId,
        'user_id': user.id,
        'role': dbRole,
        'custom_permissions': perms,
        'invited_email': user.email?.trim().toLowerCase() ?? invite['email'],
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

    await LocalCacheService.clearAll();
    await SupabaseService.getUserProfile();
    notifyWorkspaceChanged();
    return 'Successfully joined the team workspace!';
  }

  /// Resolves the current user's active workspace and role/permissions.
  /// Deduplicates concurrent calls and caches the result in memory for 20s.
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

    if (_inFlightActiveWorkspace != null && _inFlightActiveUserId == user.id) {
      return _inFlightActiveWorkspace!;
    }

    final future = _fetchActiveWorkspaceFromNetwork(user);
    _inFlightActiveUserId = user.id;
    _inFlightActiveWorkspace = future;
    try {
      final result = await future;
      if (_client.auth.currentUser?.id == user.id) {
        _cachedActiveWorkspace = result;
        _cachedActiveUserId = user.id;
        _cachedActiveAt = DateTime.now();
      }
      return result;
    } finally {
      if (identical(_inFlightActiveWorkspace, future)) {
        _inFlightActiveWorkspace = null;
        _inFlightActiveUserId = null;
      }
    }
  }

  static Future<WorkspaceSummary?> _fetchActiveWorkspaceFromNetwork(User user) async {
    final userEmail = user.email?.trim().toLowerCase();

    // 1. Check explicitly selected active_business_profile_id
    try {
      final userRow = await _client
          .from('users')
          .select('active_business_profile_id')
          .eq('id', user.id)
          .maybeSingle();

      final activeId = userRow?['active_business_profile_id']?.toString();
      if (activeId != null && activeId.isNotEmpty) {
        final bp = await _client
            .from('business_profiles')
            .select('*')
            .eq('id', activeId)
            .isFilter('deleted_at', null)
            .maybeSingle();

        if (bp != null) {
          final bpOwnerId = bp['user_id']?.toString();
          final bpEmail = bp['email']?.toString().trim().toLowerCase();
          if (bpOwnerId == user.id || (userEmail != null && bpEmail == userEmail)) {
            return WorkspaceSummary.fromBusinessProfile(
              bp,
              userRole: 'owner',
              isOwner: true,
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
            final perms = membership['custom_permissions'] is Map
                ? Map<String, dynamic>.from(membership['custom_permissions'] as Map)
                : <String, dynamic>{};
            return WorkspaceSummary.fromBusinessProfile(
              bp,
              userRole: membership['role']?.toString() ?? 'staff',
              isOwner: false,
              customPermissions: perms,
            );
          }
        }
      }
    } catch (_) {}

    // 2. Check active team membership
    try {
      final membership = await _client
          .from('business_members')
          .select('role, custom_permissions, business_profile_id, business_profiles(*)')
          .eq('user_id', user.id)
          .eq('status', 'active')
          .limit(1)
          .maybeSingle();

      if (membership != null) {
        var bp = _unwrapMap(membership['business_profiles']);
        final bpId = membership['business_profile_id']?.toString();
        if (bp == null && bpId != null) {
          bp = await _client
              .from('business_profiles')
              .select('*')
              .eq('id', bpId)
              .isFilter('deleted_at', null)
              .maybeSingle();
        }
        if (bp != null) {
          final memberRole = (membership['role']?.toString() ?? 'staff').toLowerCase();
          final bpOwnerId = bp['user_id']?.toString();
          final bpEmail = bp['email']?.toString().trim().toLowerCase();
          final isOwner = memberRole == 'owner' ||
              bpOwnerId == user.id ||
              (userEmail != null && bpEmail == userEmail);
          final perms = membership['custom_permissions'] is Map
              ? Map<String, dynamic>.from(membership['custom_permissions'] as Map)
              : <String, dynamic>{};
          return WorkspaceSummary.fromBusinessProfile(
            bp,
            userRole: isOwner ? 'owner' : memberRole,
            isOwner: isOwner,
            customPermissions: isOwner ? const {} : perms,
          );
        }
      }
    } catch (_) {}

    // 3. Check if owner has an active subscribed Business Workspace profile
    try {
      final subRow = await _client
          .from('business_subscriptions')
          .select('business_profile_id, end_at')
          .eq('owner_user_id', user.id)
          .inFilter('status', ['active', 'in_grace_period'])
          .order('end_at', ascending: false)
          .limit(1)
          .maybeSingle();

      final subBizId = subRow?['business_profile_id']?.toString();
      if (subBizId != null && subBizId.isNotEmpty) {
        final bp = await _client
            .from('business_profiles')
            .select('*')
            .eq('id', subBizId)
            .isFilter('deleted_at', null)
            .maybeSingle();
        if (bp != null) {
          return WorkspaceSummary.fromBusinessProfile(
            bp,
            userRole: 'owner',
            isOwner: true,
          );
        }
      }
    } catch (_) {}

    // 4. Fallback to owned business profile
    try {
      final owned = await _client
          .from('business_profiles')
          .select('*')
          .eq('user_id', user.id)
          .isFilter('deleted_at', null)
          .order('created_at', ascending: false)
          .limit(1);

      if (owned.isNotEmpty) {
        final bp = owned.first;
        return WorkspaceSummary.fromBusinessProfile(
          bp,
          userRole: 'owner',
          isOwner: true,
        );
      }
    } catch (_) {}

    return null;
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
        if (bp != null && id.isNotEmpty && seenIds.add(id)) {
          final memberRole = (m['role']?.toString() ?? 'staff').toLowerCase();
          final isOwner = memberRole == 'owner' || bp['user_id']?.toString() == user.id;
          final perms = m['custom_permissions'] is Map
              ? Map<String, dynamic>.from(m['custom_permissions'] as Map)
              : <String, dynamic>{};
          workspaces.add(
            WorkspaceSummary.fromBusinessProfile(
              bp,
              userRole: isOwner ? 'owner' : memberRole,
              isOwner: isOwner,
              customPermissions: isOwner ? const {} : perms,
            ),
          );
        }
      }
    } catch (_) {}

    return workspaces;
  }

  /// Switches the user's active workspace and refreshes local caches.
  static Future<void> switchWorkspace(String businessProfileId) async {
    final user = _client.auth.currentUser;
    if (user == null) throw Exception('Not authenticated');

    await _client.from('users').update({
      'active_business_profile_id': businessProfileId,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', user.id);

    await LocalCacheService.clearAll();
    await SupabaseService.getUserProfile();
    notifyWorkspaceChanged();
  }

  /// Fetches active team members for a workspace (excluding duplicate owner if separate).
  static Future<List<WorkspaceMember>> getWorkspaceMembers(String businessProfileId) async {
    if (businessProfileId.isEmpty) return [];

    final membersRaw = await _client
        .from('business_members')
        .select('id, user_id, business_profile_id, role, custom_permissions, status, invited_email, created_at')
        .eq('business_profile_id', businessProfileId)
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

  /// Lists pending invitations for a workspace.
  static Future<List<WorkspaceInvitation>> getWorkspaceInvitations(String businessProfileId) async {
    if (businessProfileId.isEmpty) return [];

    final rows = await _client
        .from('business_invitations')
        .select('*')
        .eq('business_profile_id', businessProfileId)
        .eq('status', 'pending')
        .order('created_at', ascending: false);

    return (rows as List)
        .map((r) => WorkspaceInvitation.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  /// Checks whether this workspace has an active Business Workspace subscription (5 staff seats)
  /// or belongs to a platform admin.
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

    try {
      // Match Web workspace.service.js: check BOTH business_profile_id AND owner_user_id
      final now = DateTime.now();
      var query = _client
          .from('business_subscriptions')
          .select('id, status, plan_id, end_at, grace_period_ends_at, business_profile_id, owner_user_id')
          .inFilter('status', ['active', 'in_grace_period']);

      if (user != null) {
        query = query.or('business_profile_id.eq.$businessProfileId,owner_user_id.eq.${user.id}');
      } else {
        query = query.eq('business_profile_id', businessProfileId);
      }

      final rows = await query.order('end_at', ascending: false).limit(5);
      for (final sub in rows) {
        final endAt = sub['end_at'] != null ? DateTime.tryParse(sub['end_at'].toString()) : null;
        final graceEnd = sub['grace_period_ends_at'] != null
            ? DateTime.tryParse(sub['grace_period_ends_at'].toString())
            : null;
        final isStillActive = endAt == null ||
            endAt.isAfter(now) ||
            (sub['status'] == 'in_grace_period' && graceEnd != null && graceEnd.isAfter(now));
        if (isStillActive) {
          final pid = (sub['plan_id']?.toString() ?? '').toLowerCase();
          final label = (pid.contains('year') || pid.contains('annual'))
              ? 'Business Workspace (Annual)'
              : (pid.contains('month') ? 'Business Workspace (Monthly)' : 'Business Workspace Plan');
          return WorkspaceSubscriptionInfo(
            hasBusinessPlan: true,
            isExemptAdmin: isExemptAdmin,
            planName: label,
            endAt: endAt,
            seatLimit: TeamPermissions.maxStaffSeats,
          );
        }
      }
    } catch (_) {}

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
  }

  /// Removes a team member and transfers their business records to the owner via atomic RPC
  /// (falling back cleanly to deleting membership if RPC is unavailable).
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
      if (res is Map && res['success'] == true) return;
    } catch (_) {
      // Fallback below
    }

    await _client.from('business_members').delete().eq('id', member.id);

    if (member.userId != null && member.userId!.isNotEmpty) {
      try {
        await _client
            .from('users')
            .update({'active_business_profile_id': null})
            .eq('id', member.userId!)
            .eq('active_business_profile_id', businessProfileId);
      } catch (_) {}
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
  static Future<Map<String, StaffPerformanceStat>> getStaffPerformanceStats(
    String businessProfileId,
  ) async {
    if (businessProfileId.isEmpty) return {};

    try {
      final rows = await _client
          .from('invoices')
          .select('user_id, created_by, total, amount_paid, status')
          .eq('business_profile_id', businessProfileId)
          .isFilter('deleted_at', null);

      final counts = <String, int>{};
      final billed = <String, double>{};
      final collected = <String, double>{};

      for (final r in (rows as List)) {
        final status = (r['status']?.toString() ?? '').toLowerCase();
        if (status == 'cancelled' || status == 'draft') continue;
        final actorId = (r['created_by'] ?? r['user_id'])?.toString();
        if (actorId == null || actorId.isEmpty) continue;

        final total = (r['total'] is num) ? (r['total'] as num).toDouble() : 0.0;
        final paid = status == 'paid'
            ? total
            : ((r['amount_paid'] is num) ? (r['amount_paid'] as num).toDouble() : 0.0);

        counts[actorId] = (counts[actorId] ?? 0) + 1;
        billed[actorId] = (billed[actorId] ?? 0.0) + total;
        collected[actorId] = (collected[actorId] ?? 0.0) + paid;
      }

      final result = <String, StaffPerformanceStat>{};
      for (final uid in counts.keys) {
        result[uid] = StaffPerformanceStat(
          userId: uid,
          invoiceCount: counts[uid] ?? 0,
          totalBilled: billed[uid] ?? 0.0,
          totalCollected: collected[uid] ?? 0.0,
        );
      }
      return result;
    } catch (_) {
      return {};
    }
  }
}
