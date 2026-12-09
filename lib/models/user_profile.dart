import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/constants.dart';

class UserProfile {
  final String id;
  final String email;
  final String role; // 'user_free', 'user_pro', 'admin'
  final int paymentUnits; // -1 for unlimited, or >= 0
  final int unitsPurchasedTotal;
  final String? activeBusinessProfileId;
  final String? businessName;
  final String? businessPhone;
  final String? businessAddress;
  final String? businessEmail;
  final String? logoUrl;
  final String? rawLogoUrl;
  final String? signatureUrl;
  final String? rawSignatureUrl;
  final String brandColor;
  final bool enableSignature;
  final bool enableBankDetails;
  final bool showPaymentInstructions;
  final String? paymentInstructions;
  final String? taxId;
  final String? bankName;
  final String? accountName;
  final String? accountNumber;
  final String currency;
  final DateTime? proEndsAt;
  final bool hasActiveBusinessWorkspace;
  final bool hasActiveProSubscription;
  final bool hasExpiredPaidPlan;
  final String? activePlanId;
  final DateTime? planEndsAt;
  final String? workspaceRole;
  final int activeTeamMemberCount;

  UserProfile({
    required this.id,
    required this.email,
    required this.role,
    required this.paymentUnits,
    required this.unitsPurchasedTotal,
    this.activeBusinessProfileId,
    this.businessName,
    this.businessPhone,
    this.businessAddress,
    this.businessEmail,
    this.logoUrl,
    this.rawLogoUrl,
    this.signatureUrl,
    this.rawSignatureUrl,
    this.brandColor = '#16a34a',
    this.enableSignature = false,
    this.enableBankDetails = false,
    this.showPaymentInstructions = true,
    this.paymentInstructions,
    this.taxId,
    this.bankName,
    this.accountName,
    this.accountNumber,
    this.currency = 'NGN',
    this.proEndsAt,
    this.hasActiveBusinessWorkspace = false,
    this.hasActiveProSubscription = false,
    this.hasExpiredPaidPlan = false,
    this.activePlanId,
    this.planEndsAt,
    this.workspaceRole,
    this.activeTeamMemberCount = 0,
  });

  bool get isAdmin => role == 'admin';

  bool get isInvitedTeamMember =>
      workspaceRole != null &&
      workspaceRole!.isNotEmpty &&
      workspaceRole!.toLowerCase() != 'owner';

  bool get isProActive {
    if (isAdmin || paymentUnits == -1 || hasActiveProSubscription) return true;
    if (role == 'user_pro') {
      if (proEndsAt == null) return true;
      return proEndsAt!.isAfter(DateTime.now());
    }
    return false;
  }

  bool get isBusinessWorkspace => hasActiveBusinessWorkspace;
  bool get isUnlimited => isProActive || hasActiveBusinessWorkspace;
  bool get isPro => isProActive;
  bool get isPayAsYouGo => !isUnlimited && unitsPurchasedTotal > 0;
  bool get isStarter =>
      !isUnlimited && !hasActiveBusinessWorkspace && unitsPurchasedTotal == 0;

  /// True while the user is on ANY active paid plan (Admin, Business Workspace,
  /// active Solo Pro, or Pay-As-You-Go with paid units still remaining).
  bool get hasActivePaidPlan {
    if (isAdmin || hasActiveBusinessWorkspace || isProActive) return true;
    if (isPayAsYouGo && paymentUnits > 0) return true;
    return false;
  }

  /// True when a previously paid user's subscription expired or PAYG units hit 0.
  bool get isPlanFinished {
    if (hasActivePaidPlan) return false;
    if (isPayAsYouGo && paymentUnits <= 0) return true;
    if (hasExpiredPaidPlan) return true;
    if (role == 'user_pro' && proEndsAt != null && !proEndsAt!.isAfter(DateTime.now())) {
      return true;
    }
    return false;
  }

  /// Controls whether the Dashboard upgrade/plan banner should appear.
  /// Hidden for ALL active paid users (Pro, Business Workspace, PAYG with units > 0, Admin).
  /// Shown ONLY for Free Starter users or once a paid user's plan/units have finished.
  bool get shouldShowUpgradeBanner => !hasActivePaidPlan;

  DateTime? get effectivePlanEndsAt => planEndsAt ?? proEndsAt;

  String get planTitle {
    if (isAdmin) return 'Platform Admin';
    if (hasActiveBusinessWorkspace) {
      return isInvitedTeamMember ? 'Business Team Workspace' : 'Business Workspace Plan';
    }
    if (isProActive) {
      final p = (activePlanId ?? '').toLowerCase();
      if (p.contains('year') || p.contains('annual')) return 'Solo Pro Yearly';
      if (p.contains('month')) return 'Solo Pro Monthly';
      return 'Pro Unlimited';
    }
    if (isPayAsYouGo) {
      return paymentUnits > 0 ? 'Pay-As-You-Go' : 'Pay-As-You-Go Units Finished';
    }
    if (isPlanFinished) return 'Paid Plan Expired';
    return 'Free Starter Plan';
  }

  String get planBadge {
    if (isAdmin) return 'ADMIN';
    if (hasActiveBusinessWorkspace) return 'BUSINESS PLAN';
    if (isProActive) return 'PRO ACTIVE';
    if (isPayAsYouGo) return paymentUnits > 0 ? '$paymentUnits UNITS' : '0 UNITS';
    if (isPlanFinished) return 'EXPIRED';
    return 'STARTER';
  }

  String get planDescription {
    if (isAdmin) return 'Full administrative platform control';
    if (hasActiveBusinessWorkspace) {
      return isInvitedTeamMember
          ? 'Shared team workspace powered by your business owner'
          : 'Unlimited invoicing & up to 5 team seats';
    }
    if (isProActive) return 'Unlimited invoices, quotes & WhatsApp sharing';
    if (isPayAsYouGo) {
      return paymentUnits > 0
          ? '$paymentUnits paid invoice units available'
          : (AppConstants.allowsDirectPaystack
              ? 'Your paid invoice units have finished. Top up anytime with Paystack.'
              : 'Your paid invoice units have finished.');
    }
    if (isPlanFinished) {
      return AppConstants.allowsDirectPaystack
          ? 'Your previous subscription has expired. Renew now to restore full access.'
          : 'Your previous paid plan has ended.';
    }
    return 'Free tier · 3 lifetime starter invoices';
  }

  static String normalizeBrandColor(String? raw) {
    final value = (raw ?? '').trim();
    final match = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(value);
    if (match == null) return '#16a34a';
    return '#${match.group(1)!.toLowerCase()}';
  }

  /// 6-char uppercase hex color (e.g. `16A34A`) for PDF rendering.
  String get brandColorHex => normalizeBrandColor(brandColor).substring(1).toUpperCase();

  /// ARGB color value for Flutter `Color(profile.brandColorValue)`.
  int get brandColorValue => int.parse('FF$brandColorHex', radix: 16);

  static String? resolveLogoUrl(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    try {
      final res = Supabase.instance.client.storage.from('invoice-assets').getPublicUrl(trimmed);
      return res;
    } catch (_) {
      return null;
    }
  }

  factory UserProfile.fromMap(
    Map<String, dynamic> userMap, [
    Map<String, dynamic>? bizMap,
    bool hasActiveBusinessWorkspace = false,
    bool hasActiveProSubscription = false,
    bool hasExpiredPaidPlan = false,
    String? activePlanId,
    DateTime? planEndsAt,
    String? workspaceRole,
    int activeTeamMemberCount = 0,
  ]) {
    DateTime? proEnd;
    if (userMap['pro_ends_at'] != null) {
      proEnd = DateTime.tryParse(userMap['pro_ends_at'].toString());
    }

    final rawLogo = (bizMap?['logo_url'] ?? bizMap?['logo'])?.toString().trim();
    final resolvedLogo = resolveLogoUrl(rawLogo);
    final rawSig = (bizMap?['signature_url'] ?? bizMap?['signature'])?.toString().trim();
    final resolvedSig = resolveLogoUrl(rawSig);
    final hasBankData = (bizMap?['bank_name']?.toString().trim().isNotEmpty == true) ||
        (bizMap?['account_number']?.toString().trim().isNotEmpty == true);
    final enableBank = bizMap?['enable_bank_details'] != null
        ? (bizMap!['enable_bank_details'] == true)
        : hasBankData;
    final enableSig = bizMap?['enable_signature'] == true;
    final showPayInst = bizMap?['show_payment_instructions'] != null
        ? (bizMap!['show_payment_instructions'] == true)
        : true;
    final payInst = bizMap?['payment_instructions']?.toString();
    final brandCol = normalizeBrandColor(bizMap?['brand_color']?.toString());

    return UserProfile(
      id: userMap['id'] ?? '',
      email: userMap['email'] ?? '',
      role: userMap['role'] ?? 'user_free',
      paymentUnits: (userMap['payment_units'] is num) ? (userMap['payment_units'] as num).toInt() : 3,
      unitsPurchasedTotal: (userMap['units_purchased_total'] is num) ? (userMap['units_purchased_total'] as num).toInt() : 0,
      activeBusinessProfileId: userMap['active_business_profile_id'],
      businessName: bizMap?['business_name'] ?? bizMap?['name'],
      businessPhone: bizMap?['phone'],
      businessAddress: bizMap?['address'],
      businessEmail: bizMap?['email'],
      logoUrl: resolvedLogo,
      rawLogoUrl: (rawLogo != null && rawLogo.isNotEmpty) ? rawLogo : null,
      signatureUrl: resolvedSig,
      rawSignatureUrl: (rawSig != null && rawSig.isNotEmpty) ? rawSig : null,
      brandColor: brandCol,
      enableSignature: enableSig,
      enableBankDetails: enableBank,
      showPaymentInstructions: showPayInst,
      paymentInstructions: (payInst != null && payInst.trim().isNotEmpty) ? payInst : null,
      taxId: bizMap?['tax_id'],
      bankName: bizMap?['bank_name'],
      accountName: bizMap?['account_name'],
      accountNumber: bizMap?['account_number'],
      currency: bizMap?['currency'] ?? 'NGN',
      proEndsAt: proEnd,
      hasActiveBusinessWorkspace: hasActiveBusinessWorkspace,
      hasActiveProSubscription: hasActiveProSubscription,
      hasExpiredPaidPlan: hasExpiredPaidPlan,
      activePlanId: activePlanId,
      planEndsAt: planEndsAt ?? proEnd,
      workspaceRole: workspaceRole,
      activeTeamMemberCount: activeTeamMemberCount,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'email': email,
      'role': role,
      'payment_units': paymentUnits,
      'units_purchased_total': unitsPurchasedTotal,
      'active_business_profile_id': activeBusinessProfileId,
      'business_name': businessName,
      'phone': businessPhone,
      'address': businessAddress,
      'email_biz': businessEmail,
      'logo_url': logoUrl,
      'raw_logo_url': rawLogoUrl,
      'signature_url': signatureUrl,
      'raw_signature_url': rawSignatureUrl,
      'brand_color': brandColor,
      'enable_signature': enableSignature,
      'enable_bank_details': enableBankDetails,
      'show_payment_instructions': showPaymentInstructions,
      'payment_instructions': paymentInstructions,
      'tax_id': taxId,
      'bank_name': bankName,
      'account_name': accountName,
      'account_number': accountNumber,
      'currency': currency,
      'has_active_business_workspace': hasActiveBusinessWorkspace,
      'has_active_pro_subscription': hasActiveProSubscription,
      'has_expired_paid_plan': hasExpiredPaidPlan,
      'active_plan_id': activePlanId,
      'workspace_role': workspaceRole,
      'active_team_member_count': activeTeamMemberCount,
      if (proEndsAt != null) 'pro_ends_at': proEndsAt!.toIso8601String(),
      if (planEndsAt != null) 'plan_ends_at': planEndsAt!.toIso8601String(),
    };
  }

  factory UserProfile.fromCacheMap(Map<String, dynamic> map) {
    final proEnd = map['pro_ends_at'] != null ? DateTime.tryParse(map['pro_ends_at'].toString()) : null;
    final planEnd = map['plan_ends_at'] != null ? DateTime.tryParse(map['plan_ends_at'].toString()) : proEnd;
    return UserProfile(
      id: map['id']?.toString() ?? '',
      email: map['email']?.toString() ?? '',
      role: map['role']?.toString() ?? 'user_free',
      paymentUnits: (map['payment_units'] is num) ? (map['payment_units'] as num).toInt() : 3,
      unitsPurchasedTotal: (map['units_purchased_total'] is num) ? (map['units_purchased_total'] as num).toInt() : 0,
      activeBusinessProfileId: map['active_business_profile_id']?.toString(),
      businessName: map['business_name']?.toString(),
      businessPhone: map['phone']?.toString(),
      businessAddress: map['address']?.toString(),
      businessEmail: (map['email_biz'] ?? map['business_email'])?.toString(),
      logoUrl: map['logo_url']?.toString(),
      rawLogoUrl: map['raw_logo_url']?.toString() ?? map['logo_url']?.toString(),
      signatureUrl: map['signature_url']?.toString(),
      rawSignatureUrl: map['raw_signature_url']?.toString() ?? map['signature_url']?.toString(),
      brandColor: normalizeBrandColor(map['brand_color']?.toString()),
      enableSignature: map['enable_signature'] == true,
      enableBankDetails: map['enable_bank_details'] != null
          ? (map['enable_bank_details'] == true)
          : ((map['bank_name']?.toString().trim().isNotEmpty == true) ||
              (map['account_number']?.toString().trim().isNotEmpty == true)),
      showPaymentInstructions: map['show_payment_instructions'] != null
          ? (map['show_payment_instructions'] == true)
          : true,
      paymentInstructions: map['payment_instructions']?.toString(),
      taxId: map['tax_id']?.toString(),
      bankName: map['bank_name']?.toString(),
      accountName: map['account_name']?.toString(),
      accountNumber: map['account_number']?.toString(),
      currency: map['currency']?.toString() ?? 'NGN',
      proEndsAt: proEnd,
      hasActiveBusinessWorkspace: map['has_active_business_workspace'] == true,
      hasActiveProSubscription: map['has_active_pro_subscription'] == true,
      hasExpiredPaidPlan: map['has_expired_paid_plan'] == true,
      activePlanId: map['active_plan_id']?.toString(),
      planEndsAt: planEnd,
      workspaceRole: map['workspace_role']?.toString(),
      activeTeamMemberCount: (map['active_team_member_count'] is num)
          ? (map['active_team_member_count'] as num).toInt()
          : 0,
    );
  }
}
