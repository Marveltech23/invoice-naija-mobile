import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:invoicenaija_mobile/models/admin_message.dart';
import 'package:invoicenaija_mobile/models/customer.dart';
import 'package:invoicenaija_mobile/models/expense.dart';
import 'package:invoicenaija_mobile/models/invoice.dart';
import 'package:invoicenaija_mobile/models/quotation.dart';
import 'package:invoicenaija_mobile/models/receipt.dart';
import 'package:invoicenaija_mobile/models/user_profile.dart';
import 'package:invoicenaija_mobile/screens/create_invoice_screen.dart';
import 'package:invoicenaija_mobile/screens/create_quotation_screen.dart';
import 'package:invoicenaija_mobile/screens/customer_detail_screen.dart';
import 'package:invoicenaija_mobile/screens/customers_screen.dart';
import 'package:invoicenaija_mobile/screens/dashboard_screen.dart';
import 'package:invoicenaija_mobile/screens/expenses_screen.dart';
import 'package:invoicenaija_mobile/screens/invoice_detail_screen.dart';
import 'package:invoicenaija_mobile/screens/invoices_screen.dart';
import 'package:invoicenaija_mobile/screens/login_screen.dart';
import 'package:invoicenaija_mobile/screens/main_navigation_screen.dart';
import 'package:invoicenaija_mobile/screens/messages_screen.dart';
import 'package:invoicenaija_mobile/screens/pending_reconciliation_screen.dart';
import 'package:invoicenaija_mobile/screens/pricing_screen.dart';
import 'package:invoicenaija_mobile/screens/profile_screen.dart';
import 'package:invoicenaija_mobile/screens/quotation_detail_screen.dart';
import 'package:invoicenaija_mobile/screens/quotations_screen.dart';
import 'package:invoicenaija_mobile/screens/receipt_detail_screen.dart';
import 'package:invoicenaija_mobile/screens/receipts_screen.dart';
import 'package:invoicenaija_mobile/screens/signup_screen.dart';
import 'package:invoicenaija_mobile/screens/team_workspace_screen.dart';
import 'package:invoicenaija_mobile/services/local_cache_service.dart';
import 'package:invoicenaija_mobile/widgets/admin_alert_banner_overlay.dart';
import 'package:invoicenaija_mobile/widgets/plan_upgrade_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Stress-test viewport sizes from tiny 320px phones (very common budget Androids) up to Tablet
  const viewports = <String, Size>{
    'xs_phone_320x568': Size(320, 568),
    'budget_android_360x640': Size(360, 640),
    'iphone_375x812': Size(375, 812),
    'modern_android_412x915': Size(412, 915),
    'tablet_768x1024': Size(768, 1024),
  };

  late UserProfile stressProfile;
  late Invoice stressOverdueInvoice;
  late Invoice stressPaidInvoice;
  late Invoice stressCancelledInvoice;
  late Quotation stressQuotation;
  late Customer stressCustomer;
  late Expense stressExpense;
  late Receipt stressReceipt;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    try {
      await Supabase.initialize(
        url: 'https://placeholder.supabase.co',
        publishableKey: 'placeholder-anon-key-for-layout-tests',
      );
    } catch (_) {}

    await LocalCacheService.init();

    stressProfile = UserProfile(
      id: 'user-stress-1',
      email: 'chief.executive.officer@lagossolarengineering.com.ng',
      role: 'user_free',
      paymentUnits: 2,
      unitsPurchasedTotal: 0,
      activeBusinessProfileId: 'biz-stress-1',
      businessName: 'Chukwuma & Sons International Solar Engineering Ltd',
      businessPhone: '+234 809 876 5432',
      businessEmail: 'billing@lagossolarengineering.com.ng',
      businessAddress: 'Plot 42 Admiralty Way, Lekki Phase 1, Lagos State, Nigeria',
      taxId: 'TIN-10948273-0001',
      bankName: 'Guaranty Trust Bank (GTBank) Plc',
      accountName: 'Chukwuma & Sons International Solar Engineering Ltd',
      accountNumber: '0123456789',
      currency: 'NGN',
    );

    final sampleItems = [
      InvoiceItem(
        description: '10kVA Hybrid Solar Inverter System with Lithium LiFePO4 Battery Bank & Installation',
        quantity: 2,
        unitPrice: 4850000,
        costPrice: 3900000,
      ),
      InvoiceItem(
        description: 'Monocrystalline 550W Solar Panels (Tier-1 Grade A)',
        quantity: 12,
        unitPrice: 185000,
        costPrice: 145000,
      ),
    ];

    stressOverdueInvoice = Invoice(
      id: 'inv-stress-1',
      invoiceNumber: 'INV-2026-00984',
      customerName: 'Alhaji Ibrahim Danjuma Enterprise Holdings Ltd',
      customerId: 'cust-stress-1',
      customerPhone: '+234 803 111 2233',
      customerAddress: '14 Broad Street, Marina, Lagos Island, Lagos',
      items: sampleItems,
      subTotal: 11920000,
      vatEnabled: true,
      vatAmount: 894000,
      totalAmount: 12814000,
      amountPaid: 2500000,
      balanceDue: 10314000,
      currency: 'NGN',
      status: 'pending',
      dueDate: DateTime.now().subtract(const Duration(days: 12)),
      createdAt: DateTime.now().subtract(const Duration(days: 26)),
      bankName: 'Guaranty Trust Bank (GTBank) Plc',
      accountNumber: '0123456789',
      accountName: 'Chukwuma & Sons International Solar Engineering Ltd',
      businessNameSnapshot: stressProfile.businessName,
      notes: 'Balance payable upon commissioning and final inspection.',
      userId: stressProfile.id,
      businessProfileId: stressProfile.activeBusinessProfileId,
    );

    stressPaidInvoice = Invoice(
      id: 'inv-stress-2',
      invoiceNumber: 'INV-2026-00985',
      customerName: 'Victoria Island Hospitality & Suites Group',
      customerId: 'cust-stress-1',
      items: sampleItems,
      subTotal: 11920000,
      vatEnabled: true,
      vatAmount: 894000,
      totalAmount: 12814000,
      amountPaid: 12814000,
      balanceDue: 0,
      currency: 'NGN',
      status: 'paid',
      dueDate: DateTime.now().add(const Duration(days: 5)),
      createdAt: DateTime.now().subtract(const Duration(days: 3)),
      userId: stressProfile.id,
      businessProfileId: stressProfile.activeBusinessProfileId,
    );

    stressCancelledInvoice = Invoice(
      id: 'inv-stress-3',
      invoiceNumber: 'INV-2026-00986',
      customerName: 'Unresponsive Prospect Trading Company',
      customerId: 'cust-stress-1',
      items: [InvoiceItem(description: 'Site Survey & Engineering Audit', quantity: 1, unitPrice: 150000)],
      subTotal: 150000,
      vatEnabled: false,
      vatAmount: 0,
      totalAmount: 150000,
      amountPaid: 0,
      balanceDue: 0,
      currency: 'NGN',
      status: 'written_off',
      dueDate: DateTime.now().subtract(const Duration(days: 45)),
      createdAt: DateTime.now().subtract(const Duration(days: 60)),
      userId: stressProfile.id,
      businessProfileId: stressProfile.activeBusinessProfileId,
    );

    stressQuotation = Quotation(
      id: 'qt-stress-1',
      quotationNumber: 'QT-2026-00412',
      customerName: 'Alhaji Ibrahim Danjuma Enterprise Holdings Ltd',
      customerId: 'cust-stress-1',
      customerPhone: '+234 803 111 2233',
      customerAddress: '14 Broad Street, Marina, Lagos Island, Lagos',
      items: sampleItems,
      subTotal: 11920000,
      vatEnabled: true,
      vatAmount: 894000,
      totalAmount: 12814000,
      currency: 'NGN',
      validUntil: DateTime.now().add(const Duration(days: 14)),
      notes: 'Quotation valid for 14 days from issue date.',
      status: 'sent',
      createdAt: DateTime.now().subtract(const Duration(days: 2)),
      userId: stressProfile.id,
      businessProfileId: stressProfile.activeBusinessProfileId,
    );

    stressCustomer = Customer(
      id: 'cust-stress-1',
      businessProfileId: stressProfile.activeBusinessProfileId,
      userId: stressProfile.id,
      name: 'Alhaji Ibrahim Danjuma Enterprise Holdings Ltd',
      phone: '+234 803 111 2233',
      email: 'procurement.department@danjumaholdings.com.ng',
      address: '14 Broad Street, Marina, Lagos Island, Lagos',
      companyName: 'Danjuma Enterprise Holdings Nigeria Limited',
      createdAt: DateTime.now().subtract(const Duration(days: 40)),
    );

    stressExpense = Expense(
      id: 'exp-stress-1',
      businessProfileId: stressProfile.activeBusinessProfileId,
      category: 'logistics',
      description: 'Interstate Truck Charter & Crane Offloading for Lekki Solar Installation',
      amount: 485000,
      expenseDate: DateTime.now().subtract(const Duration(days: 1)),
      paymentMethod: 'bank_transfer',
      vendorName: 'GIG Logistics Heavy Haulage Division',
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
    );

    stressReceipt = Receipt(
      id: 'rec-stress-1',
      receiptNumber: 'REC-2026-00985',
      invoiceId: stressPaidInvoice.id,
      invoiceNumber: stressPaidInvoice.invoiceNumber,
      customerName: stressPaidInvoice.customerName,
      customerPhone: '+234 803 111 2233',
      customerAddress: '14 Broad Street, Marina, Lagos',
      items: sampleItems,
      amount: 12814000,
      currency: 'NGN',
      paymentMethod: 'bank_transfer',
      paymentDate: DateTime.now(),
      status: 'valid',
      businessNameSnapshot: stressProfile.businessName,
      createdAt: DateTime.now(),
      userId: stressProfile.id,
      businessProfileId: stressProfile.activeBusinessProfileId,
    );

    final usdInvoice = Invoice(
      id: 'inv-stress-usd',
      invoiceNumber: 'INV-2026-00989',
      customerName: 'Global Diaspora Partners LLC (New York)',
      items: [
        InvoiceItem(description: 'International Cloud Architecture Consulting', quantity: 1, unitPrice: 4250, costPrice: 1200),
      ],
      subTotal: 4250,
      vatEnabled: false,
      vatAmount: 0,
      totalAmount: 4250,
      amountPaid: 4250,
      balanceDue: 0,
      currency: 'USD',
      status: 'paid',
      createdAt: DateTime.now().subtract(const Duration(days: 2)),
      userId: stressProfile.id,
      businessProfileId: stressProfile.activeBusinessProfileId,
    );

    final gbpQuotation = Quotation(
      id: 'qt-stress-gbp',
      quotationNumber: 'QT-2026-00215',
      customerName: 'London Tech Ventures Ltd',
      items: [
        InvoiceItem(description: 'Mobile Product Retainer', quantity: 1, unitPrice: 2800),
      ],
      subTotal: 2800,
      vatEnabled: false,
      vatAmount: 0,
      totalAmount: 2800,
      currency: 'GBP',
      status: 'sent',
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
      userId: stressProfile.id,
      businessProfileId: stressProfile.activeBusinessProfileId,
    );

    final usdReceipt = Receipt(
      id: 'rec-stress-usd',
      receiptNumber: 'REC-2026-00989',
      invoiceId: usdInvoice.id,
      invoiceNumber: usdInvoice.invoiceNumber,
      customerName: usdInvoice.customerName,
      items: usdInvoice.items,
      amount: 4250,
      currency: 'USD',
      paymentMethod: 'bank_transfer',
      paymentDate: DateTime.now().subtract(const Duration(days: 1)),
      status: 'valid',
      businessNameSnapshot: stressProfile.businessName,
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
      userId: stressProfile.id,
      businessProfileId: stressProfile.activeBusinessProfileId,
    );

    await LocalCacheService.saveUserProfile(stressProfile);
    await LocalCacheService.saveInvoices([
      stressOverdueInvoice,
      stressPaidInvoice,
      stressCancelledInvoice,
      usdInvoice,
    ]);
    await LocalCacheService.saveQuotations([stressQuotation, gbpQuotation]);
    await LocalCacheService.saveReceipts([stressReceipt, usdReceipt]);
    await LocalCacheService.saveCustomers([stressCustomer]);
    await LocalCacheService.saveExpenses([stressExpense]);
    await LocalCacheService.saveAdminMessages([
      AdminMessage(
        id: 'msg-stress-1',
        title: 'Multi-Currency Invoices, Quotations & Receipts Now Live Across Mobile & Web!',
        body: 'Track NGN, USD, GBP, EUR, and more without mixing totals. Open Invoices, Quotations, or Receipts to filter by currency.',
        category: 'feature',
        targetPlatform: 'all',
        targetAudience: 'all',
        ctaLabel: 'Explore Plans & Team Seats',
        ctaUrl: '/pricing',
        createdAt: DateTime.now().subtract(const Duration(minutes: 15)),
        isRead: false,
      ),
      AdminMessage(
        id: 'msg-stress-2',
        title: 'Scheduled Maintenance Window — Sunday 2:00 AM WAT',
        body: 'Brief 5-minute database upgrade. All offline invoices remain safely cached.',
        category: 'maintenance',
        targetPlatform: 'mobile',
        targetAudience: 'user',
        targetUserId: stressProfile.id,
        createdAt: DateTime.now().subtract(const Duration(hours: 6)),
        isRead: true,
      ),
    ]);
  });

  Future<List<String>> checkScreenForOverflows(
    WidgetTester tester,
    Widget screen,
    Size size, {
    double textScale = 1.0,
  }) async {
    final overflows = <String>[];
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      final msg = details.toString();
      if (msg.contains('overflowed') || msg.contains('RenderFlex')) {
        final lines = msg.split('\n').where((l) =>
            l.contains('overflowed') ||
            l.contains('lib/') ||
            l.contains('creator:')).take(5).join(' | ');
        overflows.add(lines);
      }
    };

    try {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: screen,
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));
    } finally {
      FlutterError.onError = previousOnError;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    }

    return overflows;
  }

  testWidgets('Full-app layout overflow audit across all screens & screen sizes', (tester) async {
    final screenFactories = <String, Widget Function()>{
      'LoginScreen': () => const LoginScreen(),
      'SignupScreen': () => const SignupScreen(),
      'MainNavigationScreen': () => const MainNavigationScreen(),
      'DashboardScreen': () => const DashboardScreen(),
      'InvoicesScreen': () => const InvoicesScreen(),
      'InvoiceDetailScreen': () => InvoiceDetailScreen(invoice: stressOverdueInvoice),
      'CreateInvoiceScreen': () => const CreateInvoiceScreen(),
      'QuotationsScreen': () => const QuotationsScreen(),
      'ReceiptsScreen': () => const ReceiptsScreen(),
      'QuotationDetailScreen': () => QuotationDetailScreen(quotation: stressQuotation),
      'CreateQuotationScreen': () => const CreateQuotationScreen(),
      'ReceiptDetailScreen': () => ReceiptDetailScreen(
            receipt: stressReceipt,
            invoice: stressPaidInvoice,
          ),
      'CustomersScreen': () => const CustomersScreen(),
      'CustomerDetailScreen': () => CustomerDetailScreen(customer: stressCustomer),
      'ExpensesScreen': () => const ExpensesScreen(),
      'ProfileScreen': () => const ProfileScreen(),
      'PricingScreen': () => PricingScreen(initialProfile: stressProfile),
      'TeamWorkspaceScreen': () => const TeamWorkspaceScreen(),
      'MessagesScreen': () => MessagesScreen(profile: stressProfile),
      'AdminAlertBannerOverlay': () => Scaffold(
            body: Stack(
              children: [
                const SizedBox.expand(),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: AdminAlertBannerOverlay(
                    message: AdminMessage(
                      id: 'msg-banner-stress',
                      title: 'Urgent Platform Alert: Multi-Currency Receipts Now Live!',
                      body: 'Open your app to check USD, GBP, and NGN totals cleanly across all records.',
                      category: 'urgent',
                      createdAt: DateTime.now(),
                    ),
                    onTapRead: (_) {},
                    onDismiss: () {},
                  ),
                ),
              ],
            ),
          ),
      'PendingReconciliationScreen': () => PendingReconciliationScreen(
            invoicesToReview: [stressOverdueInvoice],
            isForced: false,
            isWeeklyAudit: true,
            headline: 'Weekly Record Check',
            reason: 'Confirm whether each pending invoice has been paid.',
            profile: stressProfile,
          ),
      'PlanUpgradeDialog': () => const Scaffold(body: Center(child: PlanUpgradeDialog())),
    };

    final allFailures = <String>[];

    for (final entry in screenFactories.entries) {
      for (final vp in viewports.entries) {
        final issues = await checkScreenForOverflows(tester, entry.value(), vp.value);
        for (final issue in issues) {
          allFailures.add('[${entry.key} @ ${vp.key} (1.0x)] $issue');
        }
      }
      // Also test 1.25x accessibility font scale on 360px phone
      final scaledIssues = await checkScreenForOverflows(
        tester,
        entry.value(),
        const Size(360, 640),
        textScale: 1.25,
      );
      for (final issue in scaledIssues) {
        allFailures.add('[${entry.key} @ 360x640 (1.25x text)] $issue');
      }
    }

    if (allFailures.isNotEmpty) {
      fail('Detected ${allFailures.length} layout overflow(s):\n${allFailures.join('\n')}');
    }
  });
}
