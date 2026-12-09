import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:invoicenaija_mobile/services/paystack_service.dart';

void main() {
  group('PlatformPricing & PaystackPurchaseOption', () {
    test('PlatformPricing parses live DB overrides and falls back cleanly', () {
      final parsed = PlatformPricing.fromConfigMap({
        'pro_monthly': 3500,
        'pro_yearly': '35000',
        'business_monthly': 6000,
        'business_yearly': 60000,
        'pack_50': 2000,
      });

      expect(parsed.proMonthly, 3500);
      expect(parsed.proYearly, 35000);
      expect(parsed.businessMonthly, 6000);
      expect(parsed.businessYearly, 60000);
      expect(parsed.pack50, 2000);
      expect(parsed.pack10, PlatformPricing.defaults.pack10); // default preserved
      expect(parsed.proYearlySavings, 3500 * 12 - 35000);
      expect(parsed.unitPacks.map((u) => u.units).toList(), [10, 25, 50, 100]);
    });

    test('PaystackPurchaseOption produces canonical plan IDs matching backend & DB FK', () {
      const pricing = PlatformPricing.defaults;

      final proM = PaystackPurchaseOption.pro(yearly: false, pricing: pricing);
      final proY = PaystackPurchaseOption.pro(yearly: true, pricing: pricing);
      final bizM = PaystackPurchaseOption.business(yearly: false, pricing: pricing);
      final bizY = PaystackPurchaseOption.business(yearly: true, pricing: pricing);
      final pack = PaystackPurchaseOption.unitPack(pricing.unitPacks[2]);

      expect(proM.apiType, 'pro_subscription');
      expect(proM.planId, 'pro_monthly');
      expect(proM.amountNaira, 3000);

      expect(proY.apiType, 'pro_subscription');
      expect(proY.planId, 'pro_yearly');
      expect(proY.amountNaira, 30000);

      expect(bizM.apiType, 'business_subscription');
      expect(bizM.planId, 'business_monthly');
      expect(bizM.amountNaira, 5000);

      expect(bizY.apiType, 'business_subscription');
      expect(bizY.planId, 'business_yearly');
      expect(bizY.amountNaira, 50000);

      expect(pack.apiType, 'unit_purchase');
      expect(pack.units, 50);
      expect(pack.amountNaira, 1800);
    });
  });

  group('Paystack Callback URI Parsing', () {
    test('extracts reference/trxref on InvoiceNaija callback URLs only', () {
      expect(
        PaystackService.extractReferenceFromCallbackUri(
          Uri.parse('https://www.invoicenaijaapp.com/paystack-callback?trxref=ref_123&reference=ref_123'),
        ),
        'ref_123',
      );
      expect(
        PaystackService.extractReferenceFromCallbackUri(
          Uri.parse('https://invoicenaijaapp.com/paystack-callback?trxref=trx_999'),
        ),
        'trx_999',
      );
      expect(
        PaystackService.extractReferenceFromCallbackUri(
          Uri.parse('https://www.invoicenaijaapp.com/paystack-callback'),
        ),
        '',
      );
      // Must NOT intercept intermediate external bank/3DS redirect URLs
      expect(
        PaystackService.extractReferenceFromCallbackUri(
          Uri.parse('https://standard.paystack.co/close?reference=abc'),
        ),
        isNull,
      );
      expect(
        PaystackService.extractReferenceFromCallbackUri(
          Uri.parse('https://acs.examplebank.ng/challenge?reference=abc'),
        ),
        isNull,
      );
    });
  });

  group('PaystackService HTTP Flows', () {
    test('initializeCheckout sends user JWT + plan payload and returns hosted Paystack URL', () async {
      late http.Request captured;
      final mockClient = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'success': true,
            'authorizationUrl': 'https://checkout.paystack.com/xyz123',
            'accessCode': 'xyz123',
            'reference': 'psk_ref_001',
            'amountNaira': 5000,
            'email': 'owner@marvabtech.com',
          }),
          200,
        );
      });

      final fakeSession = Session(
        accessToken: 'jwt-test-token-123',
        tokenType: 'bearer',
        user: User(
          id: 'user-owner-1',
          appMetadata: const {},
          userMetadata: const {},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
          email: 'owner@marvabtech.com',
        ),
      );

      final option = PaystackPurchaseOption.business(
        yearly: false,
        pricing: PlatformPricing.defaults,
      );

      final init = await PaystackService.initializeCheckout(
        option: option,
        httpClient: mockClient,
        overrideSession: fakeSession,
      );

      expect(captured.url.toString(), 'https://www.invoicenaijaapp.com/api/initialize-payment');
      expect(captured.headers['Authorization'], 'Bearer jwt-test-token-123');
      final sentBody = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(sentBody['type'], 'business_subscription');
      expect(sentBody['plan'], 'business_monthly');
      expect(sentBody['source'], 'mobile_app');
      expect(sentBody.containsKey('amount'), isFalse); // authoritative pricing resolved server-side

      expect(init.authorizationUrl, 'https://checkout.paystack.com/xyz123');
      expect(init.reference, 'psk_ref_001');
      expect(init.amountNaira, 5000);
      expect(init.email, 'owner@marvabtech.com');
    });

    test('verifyAndActivatePayment verifies transaction reference with server', () async {
      late http.Request captured;
      final mockClient = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'success': true,
            'activated': true,
            'alreadyProcessed': false,
            'amount': 1800,
          }),
          200,
        );
      });

      final fakeSession = Session(
        accessToken: 'jwt-test-verify-123',
        tokenType: 'bearer',
        user: User(
          id: 'user-123',
          appMetadata: const {},
          userMetadata: const {},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
          email: 'owner@marvabtech.com',
        ),
      );

      final option = PaystackPurchaseOption.unitPack(PlatformPricing.defaults.unitPacks[2]);
      final res = await PaystackService.verifyAndActivatePayment(
        reference: 'psk_ref_units_50',
        option: option,
        userId: 'user-123',
        httpClient: mockClient,
        overrideSession: fakeSession,
        skipCacheRefresh: true,
      );

      expect(captured.url.toString(), 'https://www.invoicenaijaapp.com/api/verify-payment');
      expect(captured.headers['Authorization'], 'Bearer jwt-test-verify-123');
      final sentBody = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(sentBody['reference'], 'psk_ref_units_50');
      expect(sentBody['userId'], 'user-123');
      expect(sentBody['type'], 'unit_purchase');
      expect(sentBody['units'], 50);

      expect(res.verified, isTrue);
      expect(res.activated, isTrue);
      expect(res.amountNaira, 1800);
    });

    test('autoReconcilePendingPayments posts user scope with Bearer token', () async {
      late http.Request captured;
      final mockClient = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({'success': true, 'reconciledCount': 1}),
          200,
        );
      });

      final fakeSession = Session(
        accessToken: 'jwt-test-token-456',
        tokenType: 'bearer',
        user: const User(
          id: 'user-123',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
          email: 'buyer@marvabtech.com',
        ),
      );

      final res = await PaystackService.autoReconcilePendingPayments(
        httpClient: mockClient,
        overrideSession: fakeSession,
        skipCacheRefresh: true,
      );

      expect(captured.url.toString(), 'https://www.invoicenaijaapp.com/api/auto-reconcile-payments');
      expect(captured.headers['Authorization'], 'Bearer jwt-test-token-456');
      expect(jsonDecode(captured.body)['scope'], 'user');
      expect(res.success, isTrue);
      expect(res.reconciledCount, 1);
    });
  });
}
