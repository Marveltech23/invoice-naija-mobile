import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/constants.dart';
import '../models/user_profile.dart';
import 'app_refresh_service.dart';
import 'local_cache_service.dart';
import 'notification_service.dart';
import 'supabase_service.dart';
import 'workspace_service.dart';

class UnitPackOption {
  final int units;
  final int priceNaira;
  final bool popular;

  const UnitPackOption({
    required this.units,
    required this.priceNaira,
    this.popular = false,
  });

  Map<String, dynamic> toMap() => {
        'units': units,
        'price': priceNaira,
        'popular': popular,
      };
}

class PlatformPricing {
  final int proMonthly;
  final int proYearly;
  final int businessMonthly;
  final int businessYearly;
  final int pack10;
  final int pack25;
  final int pack50;
  final int pack100;

  const PlatformPricing({
    this.proMonthly = 3000,
    this.proYearly = 30000,
    this.businessMonthly = 5000,
    this.businessYearly = 50000,
    this.pack10 = 500,
    this.pack25 = 1000,
    this.pack50 = 1800,
    this.pack100 = 3000,
  });

  static const PlatformPricing defaults = PlatformPricing();

  factory PlatformPricing.fromConfigMap(Map<String, dynamic>? raw) {
    if (raw == null) return defaults;
    int parseInt(dynamic v, int fallback) {
      if (v is num && v > 0) return v.round();
      if (v is String) {
        final parsed = num.tryParse(v.trim());
        if (parsed != null && parsed > 0) return parsed.round();
      }
      return fallback;
    }

    return PlatformPricing(
      proMonthly: parseInt(raw['pro_monthly'], defaults.proMonthly),
      proYearly: parseInt(raw['pro_yearly'], defaults.proYearly),
      businessMonthly: parseInt(raw['business_monthly'], defaults.businessMonthly),
      businessYearly: parseInt(raw['business_yearly'], defaults.businessYearly),
      pack10: parseInt(raw['pack_10'], defaults.pack10),
      pack25: parseInt(raw['pack_25'], defaults.pack25),
      pack50: parseInt(raw['pack_50'], defaults.pack50),
      pack100: parseInt(raw['pack_100'], defaults.pack100),
    );
  }

  List<UnitPackOption> get unitPacks => [
        UnitPackOption(units: 10, priceNaira: pack10),
        UnitPackOption(units: 25, priceNaira: pack25),
        UnitPackOption(units: 50, priceNaira: pack50, popular: true),
        UnitPackOption(units: 100, priceNaira: pack100),
      ];

  int get proYearlySavings => (proMonthly * 12 - proYearly).clamp(0, 10000000);
  int get proYearlySavingsPct => proMonthly <= 0
      ? 0
      : ((proYearlySavings / (proMonthly * 12)) * 100).round();

  int get businessYearlySavings =>
      (businessMonthly * 12 - businessYearly).clamp(0, 10000000);
  int get businessYearlySavingsPct => businessMonthly <= 0
      ? 0
      : ((businessYearlySavings / (businessMonthly * 12)) * 100).round();
}

enum PaystackPurchaseType {
  unitPurchase,
  proSubscription,
  businessSubscription,
}

class PaystackPurchaseOption {
  final PaystackPurchaseType type;
  final String title;
  final String subtitle;
  final int amountNaira;
  final String? planId;
  final int? units;
  final UnitPackOption? unitPack;

  const PaystackPurchaseOption._({
    required this.type,
    required this.title,
    required this.subtitle,
    required this.amountNaira,
    this.planId,
    this.units,
    this.unitPack,
  });

  factory PaystackPurchaseOption.unitPack(UnitPackOption pack) {
    return PaystackPurchaseOption._(
      type: PaystackPurchaseType.unitPurchase,
      title: '${pack.units} Invoice Units',
      subtitle: 'Pay-As-You-Go · Never expires · No watermark',
      amountNaira: pack.priceNaira,
      units: pack.units,
      unitPack: pack,
    );
  }

  factory PaystackPurchaseOption.pro({
    required bool yearly,
    required PlatformPricing pricing,
  }) {
    return PaystackPurchaseOption._(
      type: PaystackPurchaseType.proSubscription,
      title: yearly ? 'Pro Unlimited (Yearly)' : 'Pro Unlimited (Monthly)',
      subtitle: yearly
          ? '365 days · Unlimited invoices, quotes, CRM & receipts'
          : '30 days · Unlimited invoices, quotes, CRM & receipts',
      amountNaira: yearly ? pricing.proYearly : pricing.proMonthly,
      planId: yearly ? 'pro_yearly' : 'pro_monthly',
    );
  }

  factory PaystackPurchaseOption.business({
    required bool yearly,
    required PlatformPricing pricing,
  }) {
    return PaystackPurchaseOption._(
      type: PaystackPurchaseType.businessSubscription,
      title: yearly ? 'Business Workspace (Yearly)' : 'Business Workspace (Monthly)',
      subtitle: yearly
          ? '365 days · Up to 5 team staff seats & profit analytics'
          : '30 days · Up to 5 team staff seats & profit analytics',
      amountNaira: yearly ? pricing.businessYearly : pricing.businessMonthly,
      planId: yearly ? 'business_yearly' : 'business_monthly',
    );
  }

  String get apiType {
    switch (type) {
      case PaystackPurchaseType.unitPurchase:
        return 'unit_purchase';
      case PaystackPurchaseType.proSubscription:
        return 'pro_subscription';
      case PaystackPurchaseType.businessSubscription:
        return 'business_subscription';
    }
  }
}

class PaystackInitSession {
  final String authorizationUrl;
  final String accessCode;
  final String reference;
  final int amountNaira;
  final String email;

  const PaystackInitSession({
    required this.authorizationUrl,
    required this.accessCode,
    required this.reference,
    required this.amountNaira,
    required this.email,
  });
}

class PaystackVerifyResult {
  final bool verified;
  final bool activated;
  final bool alreadyProcessed;
  final int? amountNaira;
  final String? message;

  const PaystackVerifyResult({
    required this.verified,
    required this.activated,
    this.alreadyProcessed = false,
    this.amountNaira,
    this.message,
  });
}

class AutoReconcileResult {
  final bool success;
  final int reconciledCount;
  final String? message;

  const AutoReconcileResult({
    required this.success,
    this.reconciledCount = 0,
    this.message,
  });
}

class PaystackService {
  PaystackService._();

  static const String paystackCallbackUrl =
      '${AppConstants.webBaseUrl}/paystack-callback';

  static SupabaseClient get _client => Supabase.instance.client;

  /// Checks whether Paystack redirected the WebView to our callback URL
  /// and extracts the transaction reference (`reference` or `trxref`).
  static String? extractReferenceFromCallbackUri(Uri uri) {
    final host = uri.host.toLowerCase();
    final isOurHost =
        host == 'www.invoicenaijaapp.com' ||
        host == 'invoicenaijaapp.com' ||
        host.endsWith('.vercel.app');
    if (!isOurHost) return null;

    final isCallbackPath = uri.path.toLowerCase().contains('paystack-callback');
    final ref =
        (uri.queryParameters['reference'] ?? uri.queryParameters['trxref'])?.trim();

    if (ref != null && ref.isNotEmpty) {
      return ref;
    }
    if (isCallbackPath) {
      return '';
    }
    return null;
  }

  static Future<PlatformPricing> fetchPlatformPricing() async {
    try {
      final settingsRow = await _client
          .from('app_settings')
          .select('pricing_config')
          .limit(1)
          .maybeSingle();

      final cfg = settingsRow?['pricing_config'];
      if (cfg is Map && cfg.isNotEmpty) {
        return PlatformPricing.fromConfigMap(Map<String, dynamic>.from(cfg));
      }

      final results = await Future.wait<List<dynamic>>([
        _client.from('subscription_plans').select('plan_id, price_ngn'),
        _client.from('unit_packages').select('package_id, price_ngn'),
      ]);

      final merged = <String, dynamic>{};
      for (final row in results[0]) {
        if (row is Map && row['plan_id'] != null && row['price_ngn'] != null) {
          merged[row['plan_id'].toString()] = row['price_ngn'];
        }
      }
      for (final row in results[1]) {
        if (row is Map && row['package_id'] != null && row['price_ngn'] != null) {
          merged[row['package_id'].toString()] = row['price_ngn'];
        }
      }
      if (merged.isNotEmpty) {
        return PlatformPricing.fromConfigMap(merged);
      }
    } catch (_) {}
    return PlatformPricing.defaults;
  }

  static Future<Session> _requireSession() async {
    final session = _client.auth.currentSession;
    if (session != null && session.accessToken.isNotEmpty) {
      return session;
    }
    try {
      final refreshed = await _client.auth.refreshSession();
      if (refreshed.session != null && refreshed.session!.accessToken.isNotEmpty) {
        return refreshed.session!;
      }
    } catch (_) {}
    throw Exception('Please sign in again before completing payment.');
  }

  /// Calls `/api/initialize-payment` using the signed-in user's session so
  /// email, userId, and authoritative NGN price are bound securely server-side.
  static Future<PaystackInitSession> initializeCheckout({
    required PaystackPurchaseOption option,
    http.Client? httpClient,
    Session? overrideSession,
  }) async {
    final session = overrideSession ?? await _requireSession();
    final client = httpClient ?? http.Client();
    final shouldClose = httpClient == null;

    try {
      final res = await client
          .post(
            Uri.parse('${AppConstants.webBaseUrl}/api/initialize-payment'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
            body: jsonEncode({
              'type': option.apiType,
              if (option.planId != null) 'plan': option.planId,
              if (option.units != null) 'units': option.units,
              'callbackUrl': paystackCallbackUrl,
              'source': 'mobile_app',
            }),
          )
          .timeout(const Duration(seconds: 25));

      final data = _decodeJsonMap(res.body);
      if (res.statusCode < 200 ||
          res.statusCode >= 300 ||
          data['success'] != true ||
          (data['authorizationUrl']?.toString().isEmpty ?? true)) {
        throw Exception(
          data['error']?.toString() ??
              data['message']?.toString() ??
              'Unable to start Paystack checkout. Please try again.',
        );
      }

      return PaystackInitSession(
        authorizationUrl: data['authorizationUrl'].toString(),
        accessCode: data['accessCode']?.toString() ?? '',
        reference: data['reference'].toString(),
        amountNaira: (data['amountNaira'] is num)
            ? (data['amountNaira'] as num).round()
            : option.amountNaira,
        email: data['email']?.toString() ?? session.user.email ?? '',
      );
    } finally {
      if (shouldClose) client.close();
    }
  }

  /// Verifies a Paystack transaction reference with `/api/verify-payment`
  /// and activates the purchased units or subscription atomically server-side.
  static Future<PaystackVerifyResult> verifyAndActivatePayment({
    required String reference,
    required PaystackPurchaseOption option,
    String? userId,
    http.Client? httpClient,
    Session? overrideSession,
    bool skipCacheRefresh = false,
  }) async {
    final cleanRef = reference.trim();
    if (cleanRef.isEmpty) {
      return const PaystackVerifyResult(
        verified: false,
        activated: false,
        message: 'Missing payment reference.',
      );
    }

    final session = overrideSession ?? await _requireSession();
    final resolvedUserId = userId ?? session.user.id;
    final client = httpClient ?? http.Client();
    final shouldClose = httpClient == null;

    try {
      final verifyBody = <String, dynamic>{
        'reference': cleanRef,
        'type': option.apiType,
        'userId': resolvedUserId,
      };
      if (option.planId != null) verifyBody['plan'] = option.planId;
      if (option.units != null) verifyBody['units'] = option.units;
      if (option.unitPack != null) verifyBody['unitPack'] = option.unitPack!.toMap();

      final res = await client
          .post(
            Uri.parse('${AppConstants.webBaseUrl}/api/verify-payment'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
            body: jsonEncode(verifyBody),
          )
          .timeout(const Duration(seconds: 25));

      final data = _decodeJsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
        return PaystackVerifyResult(
          verified: false,
          activated: false,
          message: data['message']?.toString() ??
              data['error']?.toString() ??
              'Payment has not been confirmed yet.',
        );
      }

      final activated = data['activated'] == true;
      if (activated && !skipCacheRefresh) {
        await refreshEntitlementCachesAfterPayment();
      }

      return PaystackVerifyResult(
        verified: true,
        activated: activated,
        alreadyProcessed: data['alreadyProcessed'] == true,
        amountNaira: (data['amount'] is num) ? (data['amount'] as num).round() : null,
        message: activated
            ? null
            : (data['activationError']?.toString() ??
                'Payment confirmed, activating your plan...'),
      );
    } finally {
      if (shouldClose) client.close();
    }
  }

  /// Checks Paystack + pending transaction logs for any successful payment
  /// belonging to the signed-in user that hasn't been credited yet.
  static Future<AutoReconcileResult> autoReconcilePendingPayments({
    http.Client? httpClient,
    Session? overrideSession,
    bool skipCacheRefresh = false,
  }) async {
    final Session session;
    try {
      session = overrideSession ?? await _requireSession();
    } catch (e) {
      return AutoReconcileResult(success: false, message: e.toString());
    }

    final client = httpClient ?? http.Client();
    final shouldClose = httpClient == null;

    try {
      final res = await client
          .post(
            Uri.parse('${AppConstants.webBaseUrl}/api/auto-reconcile-payments'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
            body: jsonEncode({'scope': 'user'}),
          )
          .timeout(const Duration(seconds: 25));

      final data = _decodeJsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
        return AutoReconcileResult(
          success: false,
          message: data['error']?.toString() ??
              data['message']?.toString() ??
              'Unable to check pending payments right now.',
        );
      }

      final count = (data['reconciledCount'] is num)
          ? (data['reconciledCount'] as num).toInt()
          : 0;

      if (count > 0 && !skipCacheRefresh) {
        await refreshEntitlementCachesAfterPayment();
      }

      return AutoReconcileResult(
        success: true,
        reconciledCount: count,
        message: count > 0
            ? 'Found and activated $count confirmed Paystack payment${count == 1 ? '' : 's'}!'
            : 'No pending uncredited Paystack payments found for ${session.user.email ?? 'your account'}.',
      );
    } catch (_) {
      return const AutoReconcileResult(
        success: false,
        message: 'Network error checking pending payments. Please try again.',
      );
    } finally {
      if (shouldClose) client.close();
    }
  }

  /// Clears plan/workspace caches, reloads fresh entitlement state,
  /// reschedules local subscription reminders, and notifies all mounted screens.
  static Future<UserProfile?> refreshEntitlementCachesAfterPayment() async {
    WorkspaceService.bumpCacheEpoch();
    await LocalCacheService.clearAll();
    SupabaseService.clearMemoryCache();
    WorkspaceService.clearMemoryCache();

    UserProfile? freshProfile;
    try {
      freshProfile = await SupabaseService.getUserProfile(forceRefresh: true);
    } catch (_) {}
    try {
      await WorkspaceService.getActiveWorkspace(forceRefresh: true);
    } catch (_) {}

    final uid = freshProfile?.id ?? _client.auth.currentUser?.id ?? '';
    if (uid.isNotEmpty) {
      try {
        await InvoiceNotificationService.syncInvoiceNotifications(
          invoices: LocalCacheService.getCachedInvoices(),
          userId: uid,
          profile: freshProfile,
        );
      } catch (_) {}
    }

    WorkspaceService.notifyWorkspaceChanged();
    AppRefreshService.notifyDataChanged();
    return freshProfile;
  }

  static Map<String, dynamic> _decodeJsonMap(String body) {
    if (body.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return {};
  }
}
