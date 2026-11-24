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

  bool get isUnlimited => role == 'user_pro' || role == 'admin' || paymentUnits == -1;
  bool get isPro => role == 'user_pro';
  bool get isStarter => role == 'user_free' && !isUnlimited && unitsPurchasedTotal == 0;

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
}
