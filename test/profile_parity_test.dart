import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:invoicenaija_mobile/models/invoice.dart';
import 'package:invoicenaija_mobile/models/quotation.dart';
import 'package:invoicenaija_mobile/models/user_profile.dart';
import 'package:invoicenaija_mobile/screens/profile_screen.dart';
import 'package:invoicenaija_mobile/services/local_cache_service.dart';
import 'package:invoicenaija_mobile/services/pdf_generator_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    try {
      await Supabase.initialize(
        url: 'https://placeholder.supabase.co',
        publishableKey: 'placeholder-anon-key-for-profile-tests',
      );
    } catch (_) {}
    await LocalCacheService.init();
  });

  group('Profile Web Parity Models & PDFs', () {
    test('UserProfile parses branding, signature, currency, and instructions with cache round-trip', () {
      final profile = UserProfile.fromMap(
        {
          'id': 'user-1',
          'email': 'owner@acme.ng',
          'role': 'user_pro',
          'payment_units': -1,
          'units_purchased_total': 0,
          'active_business_profile_id': 'biz-1',
        },
        {
          'id': 'biz-1',
          'user_id': 'user-1',
          'business_name': 'Acme Tech Ltd',
          'phone': '+2348012345678',
          'email': 'billing@acme.ng',
          'address': '12 Marina, Lagos',
          'logo_url': 'logos/acme_logo.png',
          'signature_url': 'signatures/acme_sig.png',
          'brand_color': '#2563EB',
          'enable_signature': true,
          'enable_bank_details': true,
          'bank_name': 'GTBank',
          'account_name': 'Acme Tech Ltd',
          'account_number': '0123456789',
          'tax_id': 'RC-123456',
          'currency': 'USD',
          'show_payment_instructions': true,
          'payment_instructions': 'Use invoice number as transfer narration.',
        },
      );

      expect(profile.rawLogoUrl, 'logos/acme_logo.png');
      expect(profile.logoUrl, contains('logos/acme_logo.png'));
      expect(profile.rawSignatureUrl, 'signatures/acme_sig.png');
      expect(profile.signatureUrl, contains('signatures/acme_sig.png'));
      expect(profile.brandColor, '#2563eb');
      expect(profile.brandColorHex, '2563EB');
      expect(profile.enableSignature, isTrue);
      expect(profile.enableBankDetails, isTrue);
      expect(profile.showPaymentInstructions, isTrue);
      expect(profile.paymentInstructions, 'Use invoice number as transfer narration.');
      expect(profile.currency, 'USD');

      final cached = UserProfile.fromCacheMap(profile.toMap());
      expect(cached.brandColorHex, '2563EB');
      expect(cached.rawLogoUrl, 'logos/acme_logo.png');
      expect(cached.rawSignatureUrl, 'signatures/acme_sig.png');
      expect(cached.enableSignature, isTrue);
      expect(cached.enableBankDetails, isTrue);
      expect(cached.showPaymentInstructions, isTrue);
      expect(cached.paymentInstructions, 'Use invoice number as transfer narration.');
      expect(cached.currency, 'USD');
    });

    test('UserProfile.normalizeBrandColor sanitizes invalid colors safely', () {
      expect(UserProfile.normalizeBrandColor('4f46e5'), '#4f46e5');
      expect(UserProfile.normalizeBrandColor('invalid'), '#16a34a');
      expect(UserProfile.normalizeBrandColor(null), '#16a34a');
    });

    test('PdfGeneratorService generates branded invoice and quotation PDFs with profile settings', () async {
      final profile = UserProfile(
        id: 'u1',
        email: 'owner@acme.ng',
        role: 'user_pro',
        paymentUnits: -1,
        unitsPurchasedTotal: 0,
        businessName: 'Acme Tech Ltd',
        businessPhone: '+2348012345678',
        taxId: 'RC 998877',
        brandColor: '#2563eb',
        enableSignature: false,
        enableBankDetails: true,
        bankName: 'Access Bank',
        accountNumber: '0123456789',
        accountName: 'Acme Tech Ltd',
        showPaymentInstructions: true,
        paymentInstructions: 'Pay within 7 business days.',
        currency: 'USD',
      );

      final invoice = Invoice(
        id: 'inv-1',
        invoiceNumber: 'INV-2026-0001',
        customerName: 'Adaeze Obi',
        items: [InvoiceItem(description: 'Web Portal', quantity: 1, unitPrice: 1200)],
        subTotal: 1200,
        vatEnabled: true,
        vatAmount: 90,
        totalAmount: 1290,
        currency: 'USD',
        status: 'pending',
        createdAt: DateTime(2026, 12, 9),
        brandColorSnapshot: '#2563eb',
        paymentInstructionsSnapshot: 'Pay within 7 business days.',
        showBankAccount: true,
        bankName: 'Access Bank',
        accountNumber: '0123456789',
        accountName: 'Acme Tech Ltd',
      );

      final invPdf = await PdfGeneratorService.generateInvoicePdf(invoice: invoice, profile: profile);
      expect(invPdf.length, greaterThan(500));

      final quote = Quotation(
        id: 'q-1',
        quotationNumber: 'QTN-2026-0001',
        customerName: 'Adaeze Obi',
        items: [InvoiceItem(description: 'Consulting', quantity: 2, unitPrice: 500)],
        subTotal: 1000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 1000,
        currency: 'USD',
        status: 'sent',
        createdAt: DateTime(2026, 12, 9),
      );
      final qPdf = await PdfGeneratorService.generateQuotationPdf(quotation: quote, profile: profile);
      expect(qPdf.length, greaterThan(500));
    });

    testWidgets('ProfileScreen exposes all Web profile sections without overflow at 320px',
        (WidgetTester tester) async {
      final cachedProfile = UserProfile(
        id: '',
        email: 'owner@acme.ng',
        role: 'user_pro',
        paymentUnits: -1,
        unitsPurchasedTotal: 0,
        businessName: 'Acme Tech Ltd',
        currency: 'USD',
        brandColor: '#2563eb',
        enableSignature: true,
        enableBankDetails: true,
        showPaymentInstructions: true,
      );
      await LocalCacheService.saveUserProfile(cachedProfile);

      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: ProfileScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Basic Information'), findsOneWidget);
      expect(find.text('Default Workspace Currency'), findsOneWidget);
      expect(find.text('Branding'), findsOneWidget);
      expect(find.text('Digital Signature (Optional)'), findsOneWidget);
      expect(find.text('Bank Account Details (Optional)'), findsOneWidget);
      expect(find.text('Payment Instructions & Terms'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
