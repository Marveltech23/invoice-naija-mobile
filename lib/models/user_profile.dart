import 'package:supabase_flutter/supabase_flutter.dart';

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
  final String? taxId;
  final String? bankName;
  final String? accountName;
  final String? accountNumber;
  final String currency;
  final DateTime? proEndsAt;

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
    this.taxId,
    this.bankName,
    this.accountName,
    this.accountNumber,
    this.currency = 'NGN',
    this.proEndsAt,
  });

  bool get isProActive {
    if (role == 'admin' || paymentUnits == -1) return true;
    if (role == 'user_pro') {
      if (proEndsAt == null) return true;
      return proEndsAt!.isAfter(DateTime.now());
    }
    return false;
  }

  bool get isUnlimited => isProActive;
  bool get isPro => isProActive;
  bool get isPayAsYouGo => !isUnlimited && unitsPurchasedTotal > 0;
  bool get isStarter => !isUnlimited && unitsPurchasedTotal == 0;

  String get planTitle {
    if (role == 'admin') return 'Platform Admin';
    if (isUnlimited) return 'Pro Unlimited';
    if (isPayAsYouGo) return 'Pay-As-You-Go';
    return 'Free Starter Plan';
  }

  String get planBadge {
    if (role == 'admin') return 'ADMIN';
    if (isUnlimited) return 'PRO ACTIVE';
    if (isPayAsYouGo) return '$paymentUnits UNITS';
    return 'STARTER';
  }

  String get planDescription {
    if (role == 'admin') return 'Full administrative platform control';
    if (isUnlimited) return 'Unlimited invoices, quotes & WhatsApp sharing';
    if (isPayAsYouGo) return '$paymentUnits paid invoice units available';
    return 'Free tier · 3 lifetime starter invoices';
  }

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

  factory UserProfile.fromMap(Map<String, dynamic> userMap, [Map<String, dynamic>? bizMap]) {
    DateTime? proEnd;
    if (userMap['pro_ends_at'] != null) {
      proEnd = DateTime.tryParse(userMap['pro_ends_at'].toString());
    }

    final rawLogo = bizMap?['logo_url'] ?? bizMap?['logo']?.toString();
    final resolvedLogo = resolveLogoUrl(rawLogo);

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
      taxId: bizMap?['tax_id'],
      bankName: bizMap?['bank_name'],
      accountName: bizMap?['account_name'],
      accountNumber: bizMap?['account_number'],
      currency: bizMap?['currency'] ?? 'NGN',
      proEndsAt: proEnd,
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
      'tax_id': taxId,
      'bank_name': bankName,
      'account_name': accountName,
      'account_number': accountNumber,
      'currency': currency,
      if (proEndsAt != null) 'pro_ends_at': proEndsAt!.toIso8601String(),
    };
  }

  factory UserProfile.fromCacheMap(Map<String, dynamic> map) {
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
      taxId: map['tax_id']?.toString(),
      bankName: map['bank_name']?.toString(),
      accountName: map['account_name']?.toString(),
      accountNumber: map['account_number']?.toString(),
      currency: map['currency']?.toString() ?? 'NGN',
      proEndsAt: map['pro_ends_at'] != null ? DateTime.tryParse(map['pro_ends_at'].toString()) : null,
    );
  }
}
