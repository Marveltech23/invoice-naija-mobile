import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/constants.dart';
import 'supabase_service.dart';

class WhatsAppLinkData {
  final String phoneE164;
  final String phoneDisplay;
  final String? businessProfileId;
  final bool isActive;
  final bool isVerified;
  final String preferredFormat;
  final String? pendingCode;
  final String? verifyExpiresAt;

  const WhatsAppLinkData({
    required this.phoneE164,
    required this.phoneDisplay,
    this.businessProfileId,
    required this.isActive,
    required this.isVerified,
    this.preferredFormat = 'ask',
    this.pendingCode,
    this.verifyExpiresAt,
  });

  factory WhatsAppLinkData.fromJson(Map<String, dynamic> json) {
    final phoneE164 = (json['phoneE164'] ?? '').toString();
    final phoneDisplay = (json['phoneDisplay'] ?? (phoneE164.isNotEmpty ? '+$phoneE164' : '')).toString();
    final fmt = (json['preferredFormat'] ?? 'ask').toString().toLowerCase();
    return WhatsAppLinkData(
      phoneE164: phoneE164,
      phoneDisplay: phoneDisplay,
      businessProfileId: json['businessProfileId']?.toString(),
      isActive: json['isActive'] == true,
      isVerified: json['isVerified'] == true,
      preferredFormat: (fmt == 'pdf' || fmt == 'image' || fmt == 'ask') ? fmt : 'ask',
      pendingCode: json['pendingCode']?.toString(),
      verifyExpiresAt: json['verifyExpiresAt']?.toString(),
    );
  }
}

class WhatsAppLinkState {
  final bool migrationReady;
  final bool botConfigured;
  final String? botPhone;
  final String? botPhoneDisplay;
  final String? waMeUrl;
  final WhatsAppLinkData? link;

  const WhatsAppLinkState({
    this.migrationReady = true,
    this.botConfigured = false,
    this.botPhone,
    this.botPhoneDisplay,
    this.waMeUrl,
    this.link,
  });

  factory WhatsAppLinkState.fromJson(Map<String, dynamic> json) {
    final rawLink = json['link'];
    return WhatsAppLinkState(
      migrationReady: json['migrationReady'] != false,
      botConfigured: json['botConfigured'] == true,
      botPhone: json['botPhone']?.toString(),
      botPhoneDisplay: json['botPhoneDisplay']?.toString(),
      waMeUrl: json['waMeUrl']?.toString(),
      link: rawLink is Map<String, dynamic> ? WhatsAppLinkData.fromJson(rawLink) : null,
    );
  }
}

class WhatsAppService {
  static Uri get _endpoint => Uri.parse('${AppConstants.webBaseUrl}/api/whatsapp-link');

  static String? _getAccessToken() {
    try {
      return SupabaseService.client.auth.currentSession?.accessToken;
    } catch (_) {
      return null;
    }
  }

  static Map<String, String> _headers(String token) => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

  static Future<WhatsAppLinkState?> getLinkStatus() async {
    final token = _getAccessToken();
    if (token == null || token.isEmpty) return null;

    final res = await http.get(_endpoint, headers: _headers(token)).timeout(const Duration(seconds: 12));
    final body = jsonDecode(res.body.isNotEmpty ? res.body : '{}') as Map<String, dynamic>;
    if (res.statusCode >= 400) {
      throw Exception(body['error'] ?? 'Could not load WhatsApp link status.');
    }
    return WhatsAppLinkState.fromJson(body);
  }

  static Future<WhatsAppLinkState> requestLinkCode({
    required String phone,
    String? businessProfileId,
    String preferredFormat = 'ask',
  }) async {
    final token = _getAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('Please sign in again to manage your WhatsApp link.');
    }

    final res = await http
        .post(
          _endpoint,
          headers: _headers(token),
          body: jsonEncode({
            'phone': phone,
            if (businessProfileId != null && businessProfileId.isNotEmpty)
              'businessProfileId': businessProfileId,
            'preferredFormat': preferredFormat,
          }),
        )
        .timeout(const Duration(seconds: 15));

    final body = jsonDecode(res.body.isNotEmpty ? res.body : '{}') as Map<String, dynamic>;
    if (res.statusCode >= 400) {
      throw Exception(body['error'] ?? 'Could not generate WhatsApp link code.');
    }
    return WhatsAppLinkState.fromJson(body);
  }

  static Future<void> updatePreferredFormat(String preferredFormat) async {
    final token = _getAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('Please sign in again to update your WhatsApp preferences.');
    }

    final res = await http
        .patch(
          _endpoint,
          headers: _headers(token),
          body: jsonEncode({'preferredFormat': preferredFormat}),
        )
        .timeout(const Duration(seconds: 12));

    final body = jsonDecode(res.body.isNotEmpty ? res.body : '{}') as Map<String, dynamic>;
    if (res.statusCode >= 400) {
      throw Exception(body['error'] ?? 'Could not update default format.');
    }
  }

  static Future<void> unlinkAccount() async {
    final token = _getAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('Please sign in again to unlink WhatsApp.');
    }

    final res = await http.delete(_endpoint, headers: _headers(token)).timeout(const Duration(seconds: 12));
    final body = jsonDecode(res.body.isNotEmpty ? res.body : '{}') as Map<String, dynamic>;
    if (res.statusCode >= 400) {
      throw Exception(body['error'] ?? 'Could not unlink WhatsApp.');
    }
  }
}
