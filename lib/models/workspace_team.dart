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

  static bool hasPermission(
    String? userRole,
    String action, [
    Map<String, dynamic>? customPermissions,
  ]) {
    if (userRole == null || userRole.trim().isEmpty) return false;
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

  bool get canManageTeam =>
      isOwner || TeamPermissions.hasPermission(userRole, 'manage_team', customPermissions);

  bool get canViewAllInvoices =>
      isOwner || TeamPermissions.hasPermission(userRole, 'view_all_invoices', customPermissions);

  bool get canViewAllQuotations =>
      isOwner || TeamPermissions.hasPermission(userRole, 'view_all_quotations', customPermissions);

  factory WorkspaceSummary.fromBusinessProfile(
    Map<String, dynamic> bp, {
    required String userRole,
    required bool isOwner,
    Map<String, dynamic>? customPermissions,
  }) {
    final perms = customPermissions ?? <String, dynamic>{};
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

  factory WorkspaceMember.fromMap(
    Map<String, dynamic> map, {
    String? resolvedEmail,
  }) {
    final perms = map['custom_permissions'] is Map
        ? Map<String, dynamic>.from(map['custom_permissions'] as Map)
        : <String, dynamic>{};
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
