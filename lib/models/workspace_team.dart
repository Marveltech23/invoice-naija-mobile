import '../core/constants.dart';
import 'user_profile.dart';

class TeamRoleInfo {
  final String key;
  final String label;
  final String description;

  const TeamRoleInfo({
    required this.key,
    required this.label,
    required this.description,
  });
}

/// Role presets & permission helper aligned 1:1 with Web `src/lib/permissions.js`
class TeamPermissions {
  static const int maxStaffSeats = 5;

  /// Non-permission metadata keys occasionally stored alongside permission JSONB.
  /// Must never be counted as permissions or surfaced in UI permission badges.
  static const Set<String> metadataKeys = {
    'raw_token',
    'role_title',
    'custom_role_title',
  };

  /// All 21 canonical permission keys aligned 1:1 with Web `src/lib/permissions.js`
  /// and Postgres `has_workspace_permission`.
  static const List<String> canonicalKeys = [
    'view_invoices',
    'manage_invoices',
    'record_payments',
    'view_quotations',
    'manage_quotations',
    'manage_customers',
    'view_expenses',
    'manage_expenses',
    'view_all_invoices',
    'manage_all_invoices',
    'view_all_quotations',
    'manage_all_quotations',
    'view_all_customers',
    'manage_all_customers',
    'view_all_expenses',
    'manage_all_expenses',
    'view_costs_and_profit',
    'view_reports',
    'manage_workspace_settings',
    'manage_team',
    'renew_subscription',
  ];

  static const List<TeamRoleInfo> assignableRoles = [
    TeamRoleInfo(
      key: 'admin',
      label: 'Administrator',
      description: 'Full access to manage team members, all documents, expenses, and settings.',
    ),
    TeamRoleInfo(
      key: 'manager',
      label: 'Manager',
      description: 'Operational manager with invoice, quotation, customer, payment, and team access.',
    ),
    TeamRoleInfo(
      key: 'accountant',
      label: 'Accountant',
      description: 'Manages invoices, payments, receipts, expenses, and financial reports.',
    ),
    TeamRoleInfo(
      key: 'sales',
      label: 'Sales Representative',
      description: 'Creates and views own invoices, quotations, and customers. No access to expenses or private margins.',
    ),
    TeamRoleInfo(
      key: 'staff',
      label: 'Staff Member',
      description: 'Creates own invoices, quotations, customers, and records payments.',
    ),
    TeamRoleInfo(
      key: 'viewer',
      label: 'Viewer',
      description: 'Read-only access to assigned invoices and quotations.',
    ),
  ];

  static const Map<String, String> roleLabels = {
    'owner': 'Owner',
    'admin': 'Administrator',
    'manager': 'Manager',
    'accountant': 'Accountant',
    'sales': 'Sales Representative',
    'staff': 'Staff Member',
    'viewer': 'Viewer',
    'custom': 'Custom Role',
  };

  static const Map<String, Map<String, bool>> rolePresets = {
    'owner': {
      'view_invoices': true,
      'manage_invoices': true,
      'record_payments': true,
      'view_quotations': true,
      'manage_quotations': true,
      'manage_customers': true,
      'view_expenses': true,
      'manage_expenses': true,
      'view_all_invoices': true,
      'manage_all_invoices': true,
      'view_all_quotations': true,
      'manage_all_quotations': true,
      'view_all_customers': true,
      'manage_all_customers': true,
      'view_all_expenses': true,
      'manage_all_expenses': true,
      'view_costs_and_profit': true,
      'view_reports': true,
      'manage_workspace_settings': true,
      'manage_team': true,
      'renew_subscription': true,
    },
    'admin': {
      'view_invoices': true,
      'manage_invoices': true,
      'record_payments': true,
      'view_quotations': true,
      'manage_quotations': true,
      'manage_customers': true,
      'view_expenses': true,
      'manage_expenses': true,
      'view_all_invoices': true,
      'manage_all_invoices': true,
      'view_all_quotations': true,
      'manage_all_quotations': true,
      'view_all_customers': true,
      'manage_all_customers': true,
      'view_all_expenses': true,
      'manage_all_expenses': true,
      'view_costs_and_profit': true,
      'view_reports': true,
      'manage_workspace_settings': true,
      'manage_team': true,
      'renew_subscription': true,
    },
    'manager': {
      'view_invoices': true,
      'manage_invoices': true,
      'record_payments': true,
      'view_quotations': true,
      'manage_quotations': true,
      'manage_customers': true,
      'view_expenses': true,
      'manage_expenses': true,
      'view_all_invoices': true,
      'manage_all_invoices': true,
      'view_all_quotations': true,
      'manage_all_quotations': true,
      'view_all_customers': true,
      'manage_all_customers': true,
      'view_all_expenses': true,
      'manage_all_expenses': true,
      'view_costs_and_profit': true,
      'view_reports': true,
      'manage_workspace_settings': false,
      'manage_team': true,
      'renew_subscription': false,
    },
    'accountant': {
      'view_invoices': true,
      'manage_invoices': true,
      'record_payments': true,
      'view_quotations': true,
      'manage_quotations': true,
      'manage_customers': true,
      'view_expenses': true,
      'manage_expenses': true,
      'view_all_invoices': true,
      'manage_all_invoices': false,
      'view_all_quotations': true,
      'manage_all_quotations': false,
      'view_all_customers': true,
      'manage_all_customers': false,
      'view_all_expenses': true,
      'manage_all_expenses': true,
      'view_costs_and_profit': true,
      'view_reports': true,
      'manage_workspace_settings': false,
      'manage_team': false,
      'renew_subscription': false,
    },
    'sales': {
      'view_invoices': true,
      'manage_invoices': true,
      'record_payments': false,
      'view_quotations': true,
      'manage_quotations': true,
      'manage_customers': true,
      'view_expenses': false,
      'manage_expenses': false,
      'view_all_invoices': false,
      'manage_all_invoices': false,
      'view_all_quotations': false,
      'manage_all_quotations': false,
      'view_all_customers': false,
      'manage_all_customers': false,
      'view_all_expenses': false,
      'manage_all_expenses': false,
      'view_costs_and_profit': false,
      'view_reports': false,
      'manage_workspace_settings': false,
      'manage_team': false,
      'renew_subscription': false,
    },
    'staff': {
      'view_invoices': true,
      'manage_invoices': true,
      'record_payments': true,
      'view_quotations': true,
      'manage_quotations': true,
      'manage_customers': true,
      'view_expenses': false,
      'manage_expenses': false,
      'view_all_invoices': false,
      'manage_all_invoices': false,
      'view_all_quotations': false,
      'manage_all_quotations': false,
      'view_all_customers': false,
      'manage_all_customers': false,
      'view_all_expenses': false,
      'manage_all_expenses': false,
      'view_costs_and_profit': false,
      'view_reports': false,
      'manage_workspace_settings': false,
      'manage_team': false,
      'renew_subscription': false,
    },
    'viewer': {
      'view_invoices': true,
      'manage_invoices': false,
      'record_payments': false,
      'view_quotations': true,
      'manage_quotations': false,
      'manage_customers': false,
      'view_expenses': false,
      'manage_expenses': false,
      'view_all_invoices': false,
      'manage_all_invoices': false,
      'view_all_quotations': false,
      'manage_all_quotations': false,
      'view_all_customers': false,
      'manage_all_customers': false,
      'view_all_expenses': false,
      'manage_all_expenses': false,
      'view_costs_and_profit': false,
      'view_reports': false,
      'manage_workspace_settings': false,
      'manage_team': false,
      'renew_subscription': false,
    },
  };

  static Map<String, dynamic> getDefaultPermissionsForRole(String roleKey) {
    final normalized = roleKey.trim().toLowerCase();
    final preset = rolePresets[normalized] ?? rolePresets['staff']!;
    return Map<String, dynamic>.from(preset);
  }

  static String getDisplayRole(String? role, [Map<String, dynamic>? permissions]) {
    final roleTitle = permissions?['role_title']?.toString().trim();
    if (roleTitle != null && roleTitle.isNotEmpty) {
      return roleLabels[roleTitle.toLowerCase()] ?? roleTitle;
    }
    final customTitle = permissions?['custom_role_title']?.toString().trim();
    if (customTitle != null && customTitle.isNotEmpty) {
      return roleLabels[customTitle.toLowerCase()] ?? customTitle;
    }
    if (role == null || role.trim().isEmpty) return 'Team Member';
    final normalized = role.trim().toLowerCase();
    return roleLabels[normalized] ?? role;
  }

  /// Removes secret keys (e.g. `raw_token`) before storing or caching permissions.
  static Map<String, dynamic> stripSecretKeys(Map<String, dynamic>? raw) {
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    final copy = Map<String, dynamic>.from(raw);
    copy.remove('raw_token');
    return copy;
  }

  /// Returns only boolean permission entries, excluding metadata keys
  /// (`raw_token`, `role_title`, `custom_role_title`).
  static Map<String, bool> extractPermissionFlags(Map<String, dynamic>? raw) {
    if (raw == null || raw.isEmpty) return const <String, bool>{};
    final out = <String, bool>{};
    raw.forEach((key, value) {
      if (metadataKeys.contains(key)) return;
      if (value is bool) {
        out[key] = value;
      }
    });
    return out;
  }

  static bool hasPermission(
    String? userRole,
    String action, [
    Map<String, dynamic>? customPermissions,
  ]) {
    if (userRole == null || userRole.trim().isEmpty) return false;
    if (metadataKeys.contains(action)) return false;
    final role = userRole.trim().toLowerCase();
    if (role == 'owner') return true;

    if (customPermissions != null && customPermissions.containsKey(action)) {
      return customPermissions[action] == true;
    }
    if (role == 'admin') return true;

    final preset = rolePresets[role];
    if (preset != null && preset.containsKey(action)) {
      return preset[action] == true;
    }
    return false;
  }

  /// Returns a resolved map of all 21 canonical permissions for the given role & overrides,
  /// guaranteed free of metadata keys (`raw_token`, `role_title`, `custom_role_title`).
  static Map<String, bool> resolveAllPermissions(
    String? userRole, [
    Map<String, dynamic>? customPermissions,
  ]) {
    final result = <String, bool>{};
    for (final key in canonicalKeys) {
      result[key] = hasPermission(userRole, key, customPermissions);
    }
    return result;
  }

  static String formatNameFromEmail(String email) {
    final trimmed = email.trim();
    if (trimmed.isEmpty) return 'Team Member';
    final local = trimmed.contains('@') ? trimmed.split('@').first : trimmed;
    final parts = local.split(RegExp(r'[._-]+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return trimmed;
    return parts.map((p) => p[0].toUpperCase() + (p.length > 1 ? p.substring(1) : '')).join(' ');
  }
}

class WorkspaceSummary {
  final String id;
  final String businessName;
  final String? ownerUserId;
  final String? email;
  final String? phone;
  final String? address;
  final String? logoUrl;
  final String currency;
  final String userRole; // 'owner', 'admin', 'manager', 'accountant', 'sales', 'staff', 'viewer', 'custom'
  final String displayRole;
  final bool isOwner;
  final Map<String, dynamic> customPermissions;

  const WorkspaceSummary({
    required this.id,
    required this.businessName,
    this.ownerUserId,
    this.email,
    this.phone,
    this.address,
    this.logoUrl,
    this.currency = 'NGN',
    required this.userRole,
    required this.displayRole,
    required this.isOwner,
    this.customPermissions = const {},
  });

  bool hasPermission(String action) =>
      isOwner || TeamPermissions.hasPermission(userRole, action, customPermissions);

  // All 21 canonical permission getters
  bool get canViewInvoices => hasPermission('view_invoices');
  bool get canManageInvoices => hasPermission('manage_invoices');
  bool get canCreateInvoice => canManageInvoices || canManageAllInvoices;
  bool get canRecordPayments => hasPermission('record_payments');
  bool get canViewQuotations => hasPermission('view_quotations');
  bool get canManageQuotations => hasPermission('manage_quotations');
  bool get canManageCustomers => hasPermission('manage_customers');
  bool get canViewExpenses => hasPermission('view_expenses');
  bool get canManageExpenses => hasPermission('manage_expenses');
  bool get canViewAllInvoices => hasPermission('view_all_invoices');
  bool get canManageAllInvoices => hasPermission('manage_all_invoices');
  bool get canViewAllQuotations => hasPermission('view_all_quotations');
  bool get canManageAllQuotations => hasPermission('manage_all_quotations');
  bool get canViewAllCustomers => hasPermission('view_all_customers');
  bool get canManageAllCustomers => hasPermission('manage_all_customers');
  bool get canViewAllExpenses => hasPermission('view_all_expenses');
  bool get canManageAllExpenses => hasPermission('manage_all_expenses');
  bool get canViewCostsAndProfit => hasPermission('view_costs_and_profit');
  bool get canViewReports => hasPermission('view_reports');
  bool get canManageSettings => hasPermission('manage_workspace_settings');
  bool get canManageTeam => hasPermission('manage_team');
  bool get canRenewSubscription => hasPermission('renew_subscription');

  // Ownership-scoped edit/delete helpers
  bool canEditInvoice(String? createdBy, String? currentUserId) {
    if (canManageAllInvoices) return true;
    if (!canManageInvoices) return false;
    return createdBy == null ||
        createdBy.isEmpty ||
        (currentUserId != null && currentUserId.isNotEmpty && createdBy == currentUserId);
  }

  bool canEditQuotation(String? createdBy, String? currentUserId) {
    if (canManageAllQuotations) return true;
    if (!canManageQuotations) return false;
    return createdBy == null ||
        createdBy.isEmpty ||
        (currentUserId != null && currentUserId.isNotEmpty && createdBy == currentUserId);
  }

  bool canEditCustomer(String? createdBy, String? currentUserId) {
    if (canManageAllCustomers) return true;
    if (!canManageCustomers) return false;
    return createdBy == null ||
        createdBy.isEmpty ||
        (currentUserId != null && currentUserId.isNotEmpty && createdBy == currentUserId);
  }

  bool canEditExpense(String? createdBy, String? currentUserId) {
    if (canManageAllExpenses) return true;
    if (!canManageExpenses) return false;
    return createdBy == null ||
        createdBy.isEmpty ||
        (currentUserId != null && currentUserId.isNotEmpty && createdBy == currentUserId);
  }

  /// Sanitized boolean-only custom permission map (excludes `raw_token`, `role_title`, `custom_role_title`).
  Map<String, bool> get cleanCustomPermissions =>
      TeamPermissions.extractPermissionFlags(customPermissions);

  /// Full resolved 21-permission map (excludes metadata keys).
  Map<String, bool> get effectivePermissions => isOwner
      ? {for (final key in TeamPermissions.canonicalKeys) key: true}
      : TeamPermissions.resolveAllPermissions(userRole, customPermissions);

  /// Count of granted canonical permissions (excludes metadata keys).
  int get grantedPermissionCount =>
      effectivePermissions.values.where((allowed) => allowed).length;

  factory WorkspaceSummary.fromBusinessProfile(
    Map<String, dynamic> bp, {
    required String userRole,
    required bool isOwner,
    Map<String, dynamic>? customPermissions,
  }) {
    final perms = TeamPermissions.stripSecretKeys(customPermissions);
    return WorkspaceSummary(
      id: bp['id']?.toString() ?? '',
      businessName: (bp['business_name'] ?? bp['name'] ?? 'Business Workspace').toString(),
      ownerUserId: bp['user_id']?.toString(),
      email: bp['email']?.toString(),
      phone: bp['phone']?.toString(),
      address: bp['address']?.toString(),
      logoUrl: UserProfile.resolveLogoUrl(bp['logo_url']?.toString()),
      currency: bp['currency']?.toString() ?? 'NGN',
      userRole: userRole,
      displayRole: TeamPermissions.getDisplayRole(userRole, perms),
      isOwner: isOwner,
      customPermissions: perms,
    );
  }

  Map<String, dynamic> toCacheMap() {
    return {
      'id': id,
      'business_name': businessName,
      'owner_user_id': ownerUserId,
      'email': email,
      'phone': phone,
      'address': address,
      'logo_url': logoUrl,
      'currency': currency,
      'user_role': userRole,
      'display_role': displayRole,
      'is_owner': isOwner,
      'custom_permissions': TeamPermissions.stripSecretKeys(customPermissions),
    };
  }

  factory WorkspaceSummary.fromCacheMap(Map<String, dynamic> map) {
    final rawPerms = map['custom_permissions'] is Map
        ? Map<String, dynamic>.from(map['custom_permissions'] as Map)
        : <String, dynamic>{};
    final perms = TeamPermissions.stripSecretKeys(rawPerms);
    final role = (map['user_role']?.toString() ?? 'staff').toLowerCase();
    final isOwner = map['is_owner'] == true;
    return WorkspaceSummary(
      id: map['id']?.toString() ?? '',
      businessName: (map['business_name'] ?? 'Business Workspace').toString(),
      ownerUserId: map['owner_user_id']?.toString(),
      email: map['email']?.toString(),
      phone: map['phone']?.toString(),
      address: map['address']?.toString(),
      logoUrl: map['logo_url']?.toString(),
      currency: map['currency']?.toString() ?? 'NGN',
      userRole: role,
      displayRole: map['display_role']?.toString() ?? TeamPermissions.getDisplayRole(role, perms),
      isOwner: isOwner,
      customPermissions: perms,
    );
  }
}

class WorkspaceMember {
  final String id;
  final String? userId;
  final String businessProfileId;
  final String role;
  final String displayRole;
  final String email;
  final String name;
  final String status; // 'active', 'invited', etc.
  final Map<String, dynamic> customPermissions;
  final DateTime? createdAt;
  final bool isOwner;

  const WorkspaceMember({
    required this.id,
    this.userId,
    required this.businessProfileId,
    required this.role,
    required this.displayRole,
    required this.email,
    required this.name,
    required this.status,
    this.customPermissions = const {},
    this.createdAt,
    this.isOwner = false,
  });

  /// Human-friendly display name for chips, oversight banners, and action sheets.
  String get displayName {
    final trimmedName = name.trim();
    if (trimmedName.isNotEmpty) return trimmedName;
    final trimmedEmail = email.trim();
    if (trimmedEmail.isNotEmpty) return trimmedEmail;
    return 'Team Member';
  }

  /// Sanitized boolean-only custom permission map (excludes `raw_token`, `role_title`, `custom_role_title`).
  Map<String, bool> get cleanCustomPermissions =>
      TeamPermissions.extractPermissionFlags(customPermissions);

  /// Full resolved 21-permission map for this member (excludes metadata keys).
  Map<String, bool> get effectivePermissions => isOwner
      ? {for (final key in TeamPermissions.canonicalKeys) key: true}
      : TeamPermissions.resolveAllPermissions(role, customPermissions);

  /// Count of granted canonical permissions (excludes metadata keys).
  int get grantedPermissionCount =>
      effectivePermissions.values.where((allowed) => allowed).length;

  factory WorkspaceMember.fromMap(
    Map<String, dynamic> map, {
    String? resolvedEmail,
  }) {
    final rawPerms = map['custom_permissions'] is Map
        ? Map<String, dynamic>.from(map['custom_permissions'] as Map)
        : <String, dynamic>{};
    final perms = TeamPermissions.stripSecretKeys(rawPerms);
    final email = (map['invited_email']?.toString().trim().isNotEmpty == true
            ? map['invited_email'].toString().trim()
            : resolvedEmail ?? '')
        .toLowerCase();
    final role = (map['role']?.toString() ?? 'staff').toLowerCase();

    return WorkspaceMember(
      id: map['id']?.toString() ?? '',
      userId: map['user_id']?.toString(),
      businessProfileId: map['business_profile_id']?.toString() ?? '',
      role: role,
      displayRole: TeamPermissions.getDisplayRole(role, perms),
      email: email.isEmpty ? 'Team Member' : email,
      name: email.isEmpty ? 'Team Member' : TeamPermissions.formatNameFromEmail(email),
      status: map['status']?.toString() ?? 'active',
      customPermissions: perms,
      createdAt: map['created_at'] != null ? DateTime.tryParse(map['created_at'].toString()) : null,
      isOwner: role == 'owner',
    );
  }
}

class WorkspaceInvitation {
  final String id;
  final String businessProfileId;
  final String email;
  final String role;
  final String displayRole;
  final String status;
  final String? rawToken;
  final Map<String, dynamic> permissions;
  final DateTime? expiresAt;
  final DateTime? createdAt;

  const WorkspaceInvitation({
    required this.id,
    required this.businessProfileId,
    required this.email,
    required this.role,
    required this.displayRole,
    required this.status,
    this.rawToken,
    this.permissions = const {},
    this.expiresAt,
    this.createdAt,
  });

  String? get inviteLink {
    if (rawToken == null || rawToken!.isEmpty) return null;
    return '${AppConstants.webBaseUrl}/invite/$rawToken';
  }

  factory WorkspaceInvitation.fromMap(Map<String, dynamic> map, {String? overrideRawToken}) {
    final perms = map['permissions'] is Map
        ? Map<String, dynamic>.from(map['permissions'] as Map)
        : <String, dynamic>{};
    final role = (map['role']?.toString() ?? 'sales').toLowerCase();
    final token = overrideRawToken ?? perms['raw_token']?.toString();

    return WorkspaceInvitation(
      id: map['id']?.toString() ?? '',
      businessProfileId: map['business_profile_id']?.toString() ?? '',
      email: map['email']?.toString() ?? '',
      role: role,
      displayRole: TeamPermissions.getDisplayRole(role, perms),
      status: map['status']?.toString() ?? 'pending',
      rawToken: token,
      permissions: perms,
      expiresAt: map['expires_at'] != null ? DateTime.tryParse(map['expires_at'].toString()) : null,
      createdAt: map['created_at'] != null ? DateTime.tryParse(map['created_at'].toString()) : null,
    );
  }
}

class WorkspaceSubscriptionInfo {
  final bool hasBusinessPlan;
  final bool isExemptAdmin;
  final String planName;
  final DateTime? endAt;
  final int seatLimit;

  const WorkspaceSubscriptionInfo({
    required this.hasBusinessPlan,
    this.isExemptAdmin = false,
    required this.planName,
    this.endAt,
    this.seatLimit = TeamPermissions.maxStaffSeats,
  });

  bool get canInviteStaff => hasBusinessPlan || isExemptAdmin;
}

class WorkspaceActivity {
  final String id;
  final String businessProfileId;
  final String? userId;
  final String userName;
  final String userEmail;
  final String userRole;
  final String action;
  final String entityType;
  final String entityId;
  final Map<String, dynamic> details;
  final String summary;
  final DateTime createdAt;

  const WorkspaceActivity({
    required this.id,
    required this.businessProfileId,
    this.userId,
    required this.userName,
    required this.userEmail,
    required this.userRole,
    required this.action,
    required this.entityType,
    required this.entityId,
    this.details = const {},
    required this.summary,
    required this.createdAt,
  });

  static String formatSummary(
    String action,
    String entityType,
    Map<String, dynamic> details,
    String memberName,
  ) {
    final docNum = (details['document_number'] ??
            details['invoice_number'] ??
            details['quotation_number'] ??
            '')
        .toString();
    final custName = (details['customer_name'] ?? details['name'] ?? '').toString();
    final amountVal = details['amount'];
    final currency = (details['currency'] ?? 'NGN').toString();
    final amountStr = (amountVal is num && amountVal > 0)
        ? AppConstants.formatCurrency(amountVal, currency: currency)
        : '';

    switch (action) {
      case 'create_invoice':
        return '$memberName generated Invoice $docNum${custName.isNotEmpty ? ' for $custName' : ''}${amountStr.isNotEmpty ? ' ($amountStr)' : ''}';
      case 'update_invoice':
        return '$memberName updated Invoice $docNum';
      case 'update_status':
        final newStatus = (details['new_status'] ?? details['status'] ?? '').toString();
        return '$memberName marked Invoice $docNum as ${newStatus.isNotEmpty ? newStatus.replaceAll('_', ' ') : 'updated'}';
      case 'record_payment':
        return '$memberName recorded payment${amountStr.isNotEmpty ? ' of $amountStr' : ''} for Invoice $docNum';
      case 'reverse_payment':
        return '$memberName reversed payment on Invoice $docNum';
      case 'delete_invoice':
      case 'void_invoice':
        return '$memberName cancelled Invoice $docNum';
      case 'write_off_invoice':
        return '$memberName wrote off Invoice $docNum as bad debt';
      case 'create_quotation':
        return '$memberName created Quotation $docNum${custName.isNotEmpty ? ' for $custName' : ''}${amountStr.isNotEmpty ? ' ($amountStr)' : ''}';
      case 'update_quotation':
        return '$memberName modified Quotation $docNum';
      case 'convert_quotation':
        return '$memberName converted Quotation $docNum into an Invoice';
      case 'create_customer':
        return '$memberName added client ${custName.isNotEmpty ? custName : (details['company_name']?.toString() ?? 'Contact')}';
      case 'update_customer':
        return '$memberName updated client $custName';
      case 'create_expense':
        final desc = (details['description'] ?? details['category'] ?? 'Operational cost').toString();
        return '$memberName logged expense "$desc"${amountStr.isNotEmpty ? ' ($amountStr)' : ''}';
      case 'invite_member':
        return '$memberName invited ${details['invited_email'] ?? 'a staff member'} as ${details['role'] ?? 'staff'}';
      case 'consolidate_team_data':
        return '$memberName consolidated team workspace records';
      default:
        return '$memberName performed ${action.replaceAll('_', ' ')} on $entityType';
    }
  }

  factory WorkspaceActivity.fromMap(
    Map<String, dynamic> map, {
    String? resolvedName,
    String? resolvedEmail,
    String? resolvedRole,
  }) {
    final details = map['details'] is Map
        ? Map<String, dynamic>.from(map['details'] as Map)
        : <String, dynamic>{};
    final email = (details['member_email']?.toString().trim().isNotEmpty == true)
        ? details['member_email'].toString().trim()
        : (resolvedEmail ?? '');
    final rawName = details['member_name']?.toString().trim();
    final name = (rawName != null &&
            rawName.isNotEmpty &&
            rawName != 'Team Member' &&
            rawName != 'Member')
        ? rawName
        : (resolvedName ?? (email.isNotEmpty ? TeamPermissions.formatNameFromEmail(email) : 'Team Member'));
    final role = (details['member_role']?.toString().trim().isNotEmpty == true &&
            details['member_role']?.toString() != 'Member')
        ? details['member_role'].toString().trim()
        : (resolvedRole ?? 'Team Member');
    final action = map['action']?.toString() ?? 'activity';
    final entityType = map['entity_type']?.toString() ?? 'workspace';
    final customSummary = details['summary']?.toString().trim();

    return WorkspaceActivity(
      id: map['id']?.toString() ?? '',
      businessProfileId: map['business_profile_id']?.toString() ?? '',
      userId: map['user_id']?.toString(),
      userName: name,
      userEmail: email,
      userRole: role,
      action: action,
      entityType: entityType,
      entityId: map['entity_id']?.toString() ?? '',
      details: details,
      summary: (customSummary != null && customSummary.isNotEmpty)
          ? customSummary
          : formatSummary(action, entityType, details, name),
      createdAt: map['created_at'] != null
          ? (DateTime.tryParse(map['created_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

class StaffPerformanceStat {
  final String userId;
  final int invoiceCount;
  final double totalBilled;
  final double totalCollected;
  final String primaryCurrency;
  final Map<String, double> billedByCurrency;
  final Map<String, double> collectedByCurrency;

  const StaffPerformanceStat({
    required this.userId,
    required this.invoiceCount,
    required this.totalBilled,
    required this.totalCollected,
    this.primaryCurrency = 'NGN',
    this.billedByCurrency = const {},
    this.collectedByCurrency = const {},
  });
}

enum OversightScopeMode { all, mine, member }

/// Immutable Owner Oversight scope shared across Dashboard, Invoices,
/// Quotations, Expenses, and Team Workspace screens.
class OversightScope {
  final OversightScopeMode mode;
  final String? workspaceId;
  final String? memberId;
  final String? memberName;

  const OversightScope.consolidated({this.workspaceId})
      : mode = OversightScopeMode.all,
        memberId = null,
        memberName = null;

  const OversightScope.ownerOnly({this.workspaceId})
      : mode = OversightScopeMode.mine,
        memberId = null,
        memberName = null;

  const OversightScope.member({
    required String this.workspaceId,
    required String this.memberId,
    required String this.memberName,
  }) : mode = OversightScopeMode.member;

  bool get isConsolidated => mode == OversightScopeMode.all;
  bool get isOwnerOnly => mode == OversightScopeMode.mine;
  bool get isMember =>
      mode == OversightScopeMode.member &&
      memberId != null &&
      memberId!.trim().isNotEmpty;

  bool appliesToWorkspace(String? wsId) {
    final normalizedTarget = wsId?.trim();
    if (normalizedTarget == null || normalizedTarget.isEmpty) return false;
    final normalizedScopeWs = workspaceId?.trim();
    if (normalizedScopeWs == null || normalizedScopeWs.isEmpty) {
      return isConsolidated || isOwnerOnly;
    }
    return normalizedScopeWs == normalizedTarget;
  }

  String get label {
    if (isConsolidated) return 'All Team';
    if (isOwnerOnly) return 'My Records';
    final name = memberName?.trim();
    return (name != null && name.isNotEmpty) ? name : 'Team Member';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is OversightScope &&
        other.mode == mode &&
        other.workspaceId == workspaceId &&
        other.memberId == memberId &&
        other.memberName == memberName;
  }

  @override
  int get hashCode => Object.hash(mode, workspaceId, memberId, memberName);

  @override
  String toString() =>
      'OversightScope(mode: $mode, workspaceId: $workspaceId, memberId: $memberId, memberName: $memberName)';
}
