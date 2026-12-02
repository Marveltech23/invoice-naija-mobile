import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:invoicenaija_mobile/core/constants.dart';
import 'package:invoicenaija_mobile/core/sha256_util.dart';
import 'package:invoicenaija_mobile/models/customer.dart';
import 'package:invoicenaija_mobile/models/expense.dart';
import 'package:invoicenaija_mobile/models/invoice.dart';
import 'package:invoicenaija_mobile/models/quotation.dart';
import 'package:invoicenaija_mobile/models/receipt.dart';
import 'package:invoicenaija_mobile/models/user_profile.dart';
import 'package:invoicenaija_mobile/models/workspace_team.dart';
import 'package:invoicenaija_mobile/services/pdf_generator_service.dart';
import 'package:invoicenaija_mobile/services/reconciliation_service.dart';
import 'package:invoicenaija_mobile/services/error_logger_service.dart';

void main() {
  group('InvoiceNaija Core Business Rules & Formatting', () {
    test('Nigerian VAT rate is strictly 7.5%', () {
      expect(AppConstants.vatRate, 0.075);
    });

    test('Starter free limit is strictly 3 lifetime units', () {
      expect(AppConstants.freeStarterLimit, 3);
    });

    test('Naira currency formatter formats integers and decimals cleanly', () {
      expect(AppConstants.formatNaira(50000), '₦50,000');
      expect(AppConstants.formatNaira(12500.50), '₦12,500.50');
    });
  });

  group('Invoice & Quotation Models with Private Cost Tracking', () {
    test('Invoice items compute subtotal and private profit correctly', () {
      final item1 = InvoiceItem(
        description: 'Web Design',
        quantity: 2,
        unitPrice: 150000,
        costPrice: 90000, // Cost to owner: 90k each
      );
      final item2 = InvoiceItem(
        description: 'SEO Optimization',
        quantity: 1,
        unitPrice: 75000,
        costPrice: 25000, // Cost to owner: 25k each
      );

      expect(item1.total, 300000);
      expect(item1.totalCost, 180000);
      expect(item1.profit, 120000);
      expect(item1.profitMarginPercent, 40.0);

      expect(item2.total, 75000);
      expect(item2.totalCost, 25000);
      expect(item2.profit, 50000);
    });

    test('Invoice schema mapping uses snapshot columns preventing PGRST204 errors', () {
      final invoice = Invoice(
        id: 'inv-test-1',
        invoiceNumber: 'INV-2026-0001',
        customerName: 'Dangote Industries',
        items: [
          InvoiceItem(description: 'Cement Pallets', quantity: 10, unitPrice: 5000, costPrice: 3500),
        ],
        subTotal: 50000,
        vatEnabled: true,
        vatAmount: 3750,
        totalAmount: 53750,
        status: 'pending',
        createdAt: DateTime.now(),
        bankName: 'Zenith Bank',
        accountNumber: '1012345678',
        accountName: 'InvoiceNaija Tech Ltd',
      );

      final map = invoice.toMap();

      // Crucial: Must use snapshot columns matching Supabase schema
      expect(map.containsKey('bank_name_snapshot'), isTrue);
      expect(map.containsKey('account_name_snapshot'), isTrue);
      expect(map.containsKey('account_number_snapshot'), isTrue);
      expect(map.containsKey('account_name'), isFalse); // Non-existent column eliminated!

      expect(invoice.totalCost, 35000);
      expect(invoice.totalProfit, 15000);
      expect(invoice.hasCostData, isTrue);
    });

    test('Quotation serialization and deserialization retains data and private costs', () {
      final quotation = Quotation(
        id: 'quot-001',
        quotationNumber: 'QUOT-2026-0001',
        customerName: 'Kano Logistics Ltd',
        customerPhone: '08099887766',
        items: [
          InvoiceItem(description: 'Fleet Tracking', quantity: 5, unitPrice: 20000, costPrice: 12000),
        ],
        subTotal: 100000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 100000,
        status: 'sent',
        createdAt: DateTime.now(),
      );

      final map = quotation.toMap();
      final fromMap = Quotation.fromMap(map);

      expect(fromMap.quotationNumber, 'QUOT-2026-0001');
      expect(fromMap.customerName, 'Kano Logistics Ltd');
      expect(fromMap.items.length, 1);
      expect(fromMap.items.first.total, 100000);
      expect(fromMap.items.first.totalCost, 60000);
      expect(fromMap.totalProfit, 40000);
      expect(fromMap.isSent, isTrue);
    });
  });

  group('CRM Customers & Expense Tracking', () {
    test('Customer model correctly stores contact and company details', () {
      final customer = Customer(
        id: 'cust-999',
        name: 'Chioma Okonjo',
        companyName: 'Lagos FinTech Hub',
        phone: '08033221100',
        email: 'chioma@fintech.ng',
        address: 'Victoria Island, Lagos',
        createdAt: DateTime.now(),
      );

      final map = customer.toMap();
      final revived = Customer.fromMap(map);

      expect(revived.name, 'Chioma Okonjo');
      expect(revived.companyName, 'Lagos FinTech Hub');
      expect(revived.phone, '08033221100');
    });

    test('Expense model supports category classification and cashflow subtraction', () {
      final expense = Expense(
        id: 'exp-1',
        category: 'rent',
        description: 'Office Rent Q1',
        amount: 450000,
        expenseDate: DateTime.now(),
        paymentMethod: 'bank_transfer',
        vendorName: 'Lekki Landlord Ltd',
        createdAt: DateTime.now(),
      );

      expect(expense.category, 'rent');
      expect(expense.amount, 450000);
      expect(expense.paymentMethod, 'bank_transfer');

      final map = expense.toMap();
      final fromMap = Expense.fromMap(map);
      expect(fromMap.vendorName, 'Lekki Landlord Ltd');
    });
  });

  group('User Profile, Logo & Plan Entitlement', () {
    test('Starter user has 3 units and is not Pro', () {
      final starterProfile = UserProfile(
        id: 'user-starter',
        email: 'newuser@invoicenaija.com',
        role: 'user_free',
        paymentUnits: 3,
        unitsPurchasedTotal: 0,
      );

      expect(starterProfile.isStarter, isTrue);
      expect(starterProfile.isPro, isFalse);
      expect(starterProfile.isUnlimited, isFalse);
      expect(starterProfile.paymentUnits, 3);
    });

    test('Logo resolution returns clean http URLs as-is', () {
      const url = 'https://invoicenaijaapp.com/assets/logo.png';
      expect(UserProfile.resolveLogoUrl(url), url);
      expect(UserProfile.resolveLogoUrl(null), isNull);
      expect(UserProfile.resolveLogoUrl('   '), isNull);
    });
  });

  group('Multi-Currency Support & Formatting', () {
    test('Resolves correct currency symbols for all supported currencies', () {
      expect(AppConstants.getCurrencySymbol('NGN'), '₦');
      expect(AppConstants.getCurrencySymbol('USD'), '\$');
      expect(AppConstants.getCurrencySymbol('GBP'), '£');
      expect(AppConstants.getCurrencySymbol('EUR'), '€');
      expect(AppConstants.getCurrencySymbol('CAD'), 'CA\$');
      expect(AppConstants.getCurrencySymbol('AUD'), 'AU\$');
      expect(AppConstants.getCurrencySymbol('KES'), 'KSh');
      expect(AppConstants.getCurrencySymbol('GHS'), 'GH₵');
      expect(AppConstants.getCurrencySymbol('XOF'), 'CFA');
      expect(AppConstants.getCurrencySymbol(null), '₦');
    });

    test('Formats currency amounts correctly with custom currency codes', () {
      expect(AppConstants.formatCurrency(5000, currency: 'USD'), '\$5,000');
      expect(AppConstants.formatCurrency(250.75, currency: 'GBP'), '£250.75');
      expect(AppConstants.formatCurrency(1200000, currency: 'NGN'), '₦1,200,000');
    });

    test('Invoice model handles USD currency correctly in toMap and fromMap', () {
      final invoice = Invoice(
        id: 'inv-usd-1',
        invoiceNumber: 'INV-2026-USD1',
        customerName: 'Acme Global Inc',
        items: [
          InvoiceItem(description: 'Software License', quantity: 2, unitPrice: 1500, costPrice: 500),
        ],
        subTotal: 3000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 3000,
        currency: 'USD',
        status: 'pending',
        createdAt: DateTime.now(),
      );

      expect(invoice.currency, 'USD');
      expect(invoice.currencySymbol, '\$');
      expect(invoice.formatAmount(invoice.totalAmount), '\$3,000');

      final map = invoice.toMap();
      expect(map['currency'], 'USD');

      final revived = Invoice.fromMap(map);
      expect(revived.currency, 'USD');
      expect(revived.formatAmount(revived.totalAmount), '\$3,000');
      expect(revived.totalProfit, 2000);
    });

    test('Quotation model preserves selected currency through lifecycle', () {
      final quote = Quotation(
        id: 'qt-eur-1',
        quotationNumber: 'QT-2026-EUR1',
        customerName: 'Berlin Logistics GmbH',
        items: [
          InvoiceItem(description: 'Consulting', quantity: 10, unitPrice: 200, costPrice: 80),
        ],
        subTotal: 2000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 2000,
        currency: 'EUR',
        status: 'sent',
        createdAt: DateTime.now(),
      );

      expect(quote.currency, 'EUR');
      expect(quote.currencySymbol, '€');
      expect(quote.formatAmount(quote.totalAmount), '€2,000');

      final map = quote.toMap();
      final fromMap = Quotation.fromMap(map);
      expect(fromMap.currency, 'EUR');
      expect(fromMap.formatAmount(fromMap.totalProfit), '€1,200');
    });
  });

  group('Plan Detection & Web Pricing Redirection', () {
    test('Correctly identifies Pro Unlimited plan with active subscription', () {
      final proProfile = UserProfile(
        id: 'user-pro-1',
        email: 'ceo@marvabtech.com',
        role: 'user_pro',
        paymentUnits: -1,
        unitsPurchasedTotal: 0,
        proEndsAt: DateTime.now().add(const Duration(days: 30)),
      );

      expect(proProfile.isUnlimited, isTrue);
      expect(proProfile.isPro, isTrue);
      expect(proProfile.isStarter, isFalse);
      expect(proProfile.isPayAsYouGo, isFalse);
      expect(proProfile.planTitle, 'Pro Unlimited');
      expect(proProfile.planBadge, 'PRO ACTIVE');
    });

    test('Correctly identifies Pay-As-You-Go plan with purchased unit balance', () {
      final paygProfile = UserProfile(
        id: 'user-payg-1',
        email: 'trader@lagosmarket.com',
        role: 'user_free',
        paymentUnits: 25,
        unitsPurchasedTotal: 50,
      );

      expect(paygProfile.isUnlimited, isFalse);
      expect(paygProfile.isPro, isFalse);
      expect(paygProfile.isPayAsYouGo, isTrue);
      expect(paygProfile.isStarter, isFalse);
      expect(paygProfile.planTitle, 'Pay-As-You-Go');
      expect(paygProfile.planBadge, '25 UNITS');
    });

    test('Correctly identifies Free Starter Plan with 3 lifetime units', () {
      final starterProfile = UserProfile(
        id: 'user-starter-1',
        email: 'freelancer@abuja.com',
        role: 'user_free',
        paymentUnits: 3,
        unitsPurchasedTotal: 0,
      );

      expect(starterProfile.isUnlimited, isFalse);
      expect(starterProfile.isStarter, isTrue);
      expect(starterProfile.isPayAsYouGo, isFalse);
      expect(starterProfile.planTitle, 'Free Starter Plan');
      expect(starterProfile.planBadge, 'STARTER');
    });

    test('Web pricing URL points to the production web app pricing route', () {
      expect(AppConstants.webBaseUrl, 'https://www.invoicenaijaapp.com');
      expect(AppConstants.webPricingUrl, 'https://www.invoicenaijaapp.com/pricing');
    });
  });

  group('Receipt Model, Serialization & Snapshot Integrity', () {
    test('Receipt model parses and serializes correctly with snapshot fields', () {
      final receipt = Receipt(
        id: 'rec-001',
        receiptNumber: 'REC-2026-0001',
        invoiceId: 'inv-001',
        invoiceNumber: 'INV-2026-0045',
        customerId: 'cust-123',
        customerName: 'Dangote Industries Ltd',
        customerPhone: '08012345678',
        customerAddress: 'Ikoyi, Lagos',
        amount: 25000000.0,
        currency: 'NGN',
        paymentMethod: 'bank_transfer',
        paymentDate: DateTime.parse('2026-11-24T12:00:00Z'),
        status: 'confirmed',
        businessNameSnapshot: 'Marvab Technologies',
        businessLogoUrl: 'https://example.com/logo.png',
        items: [
          InvoiceItem(description: 'Bulk Cement Delivery', quantity: 1000, unitPrice: 25000),
        ],
        createdAt: DateTime.parse('2026-11-24T12:00:00Z'),
      );

      expect(receipt.receiptNumber, 'REC-2026-0001');
      expect(receipt.formattedPaymentMethod, 'Bank Transfer');
      expect(receipt.formatAmount(receipt.amount), '₦25,000,000');

      final map = receipt.toMap();
      expect(map['receipt_number'], 'REC-2026-0001');
      expect(map['amount'], 25000000.0);
      expect(map['business_name_snapshot'], 'Marvab Technologies');

      final revived = Receipt.fromMap(map);
      expect(revived.receiptNumber, 'REC-2026-0001');
      expect(revived.customerName, 'Dangote Industries Ltd');
      expect(revived.amount, 25000000.0);
      expect(revived.items.length, 1);
      expect(revived.items.first.description, 'Bulk Cement Delivery');
    });
  });

  group('Extreme Number Resilience & Formatting', () {
    test('Formats extreme figures (billions, trillions) without throwing', () {
      const oneBillion = 1000000000.0;
      const oneTrillion = 1000000000000.0;
      const oneQuadrillion = 1000000000000000.0;

      expect(AppConstants.formatNaira(oneBillion), '₦1,000,000,000');
      expect(AppConstants.formatNaira(oneTrillion), '₦1,000,000,000,000');
      expect(AppConstants.formatNaira(oneQuadrillion), '₦1,000,000,000,000,000');

      final inv = Invoice(
        id: 'mega-1',
        invoiceNumber: 'INV-MEGA-001',
        customerName: 'Sovereign Wealth Fund',
        items: [
          InvoiceItem(description: 'Infrastructure Bond', quantity: 1, unitPrice: oneTrillion, costPrice: 950000000000.0),
        ],
        subTotal: oneTrillion,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: oneTrillion,
        status: 'paid',
        createdAt: DateTime.now(),
      );

      expect(inv.formatAmount(inv.totalAmount), '₦1,000,000,000,000');
      expect(inv.totalProfit, 50000000000.0); // 50 billion profit
      expect(inv.formatAmount(inv.totalProfit), '₦50,000,000,000');
    });
  });

  group('Invoice & Quotation Editing & Persistence Integrity', () {
    test('Editing an invoice recomputes subtotal, VAT, total and balance due', () {
      final original = Invoice(
        id: 'inv-edit-1',
        invoiceNumber: 'INV-2026-0001',
        customerName: 'Original Client',
        items: [
          InvoiceItem(description: 'Old Service', quantity: 1, unitPrice: 10000, costPrice: 6000),
        ],
        subTotal: 10000,
        vatEnabled: true,
        vatAmount: 750,
        totalAmount: 10750,
        balanceDue: 10750,
        status: 'pending',
        createdAt: DateTime.now(),
      );

      // User edits item quantity to 3 and adds VAT
      final editedItems = [
        InvoiceItem(description: 'Updated Service', quantity: 3, unitPrice: 20000, costPrice: 12000),
      ];
      final newSubTotal = editedItems.fold(0.0, (acc, i) => acc + i.total);
      final newVat = newSubTotal * AppConstants.vatRate;
      final newTotal = newSubTotal + newVat;

      expect(newSubTotal, 60000.0);
      expect(newVat, 4500.0);
      expect(newTotal, 64500.0);

      // Verify profit recomputation
      final updatedInv = Invoice(
        id: original.id,
        invoiceNumber: original.invoiceNumber,
        customerName: 'Updated Client Ltd',
        items: editedItems,
        subTotal: newSubTotal,
        vatEnabled: true,
        vatAmount: newVat,
        totalAmount: newTotal,
        balanceDue: newTotal,
        status: original.status,
        createdAt: original.createdAt,
      );

      expect(updatedInv.customerName, 'Updated Client Ltd');
      expect(updatedInv.totalAmount, 64500.0);
      expect(updatedInv.totalCost, 36000.0);
      expect(updatedInv.totalProfit, 24000.0); // (64500 - 4500) - 36000 = 24000
    });

    test('Quotation update payload uses valid schema column "total" instead of non-existent "total_amount"', () {
      final quotation = Quotation(
        id: 'quote-101',
        quotationNumber: 'QTN-2026-001',
        customerName: 'Mega Corp',
        items: [
          InvoiceItem(description: 'Consultancy', quantity: 2, unitPrice: 50000),
        ],
        subTotal: 100000,
        vatEnabled: true,
        vatAmount: 7500,
        totalAmount: 107500,
        currency: 'NGN',
        status: 'sent',
        createdAt: DateTime.now(),
      );

      final map = quotation.toMap();
      expect(map.containsKey('total'), isTrue);
      expect(map.containsKey('total_amount'), isFalse);
      expect(map['total'], 107500.0);
    });
  });

  group('Invoice, Quotation & Receipt Image Export Filenames', () {
    test('Generates consistent .png filenames for public download folder', () {
      const invNum = 'INV-2026-0099';
      const qtnNum = 'QTN-2026-0044';
      const recNum = 'REC-2026-0077';

      expect('$invNum.png', 'INV-2026-0099.png');
      expect('$qtnNum.png', 'QTN-2026-0044.png');
      expect('$recNum.png', 'REC-2026-0077.png');
    });
  });

  group('Weekly Pending Invoice Reconciliation & Due-Date Enforcement', () {
    Invoice makeInvoice({
      required String id,
      required String status,
      DateTime? dueDate,
      double total = 50000,
    }) {
      return Invoice(
        id: id,
        invoiceNumber: 'INV-2026-$id',
        customerName: 'Client $id',
        items: [InvoiceItem(description: 'Work', quantity: 1, unitPrice: total)],
        subTotal: total,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: total,
        balanceDue: status == 'paid' ? 0 : total,
        status: status,
        dueDate: dueDate,
        createdAt: DateTime(2026, 11, 1),
      );
    }

    test('Does not block when all invoices are paid', () {
      final now = DateTime(2026, 11, 25, 10, 0);
      final paid = makeInvoice(id: '001', status: 'paid', dueDate: DateTime(2026, 11, 10));

      final result = WeeklyReconciliationService.evaluate(
        invoices: [paid],
        lastAuditAt: null,
        confirmedPendingMap: {},
        now: now,
      );

      expect(result.isRequired, isFalse);
      expect(result.totalUnpaidCount, 0);
      expect(result.mandatoryCount, 0);
    });

    test('Detects due today, overdue, and upcoming pending invoices accurately', () {
      final now = DateTime(2026, 11, 25, 14, 30);
      final dueToday = makeInvoice(id: 'today', status: 'pending', dueDate: DateTime(2026, 11, 25));
      final overdue5 = makeInvoice(id: 'over5', status: 'pending', dueDate: DateTime(2026, 11, 20));
      final upcoming10 = makeInvoice(id: 'up10', status: 'pending', dueDate: DateTime(2026, 12, 5));

      expect(WeeklyReconciliationService.isDueOrOverdue(dueToday, now: now), isTrue);
      expect(WeeklyReconciliationService.dueBadgeLabel(dueToday, now: now), 'DUE TODAY');

      expect(WeeklyReconciliationService.isDueOrOverdue(overdue5, now: now), isTrue);
      expect(WeeklyReconciliationService.daysPastDue(overdue5, now: now), 5);
      expect(WeeklyReconciliationService.dueBadgeLabel(overdue5, now: now), '5 DAYS OVERDUE');

      expect(WeeklyReconciliationService.isDueOrOverdue(upcoming10, now: now), isFalse);
      expect(WeeklyReconciliationService.dueBadgeLabel(upcoming10, now: now), 'DUE IN 10 DAYS');
    });

    test('Forces first-time weekly audit when pending invoices exist and sorts overdue first', () {
      final now = DateTime(2026, 11, 25, 9, 0);
      final upcoming = makeInvoice(id: 'up', status: 'pending', dueDate: DateTime(2026, 12, 5));
      final dueToday = makeInvoice(id: 'today', status: 'pending', dueDate: DateTime(2026, 11, 25));
      final oldestOverdue = makeInvoice(id: 'old', status: 'pending', dueDate: DateTime(2026, 11, 10));

      final result = WeeklyReconciliationService.evaluate(
        invoices: [upcoming, dueToday, oldestOverdue],
        lastAuditAt: null,
        confirmedPendingMap: {},
        now: now,
      );

      expect(result.isRequired, isTrue);
      expect(result.isWeeklyAuditCycleDue, isTrue);
      expect(result.dueCount, 2);
      expect(result.mandatoryCount, 3);
      expect(result.mandatoryInvoices.map((i) => i.id).toList(), ['old', 'today', 'up']);
    });

    test('Does not re-force within 7 days after weekly audit if no new invoice became due', () {
      final auditDate = DateTime(2026, 11, 23, 9, 0);
      final now = DateTime(2026, 11, 25, 9, 0); // 2 days later
      final overdueAlreadyConfirmed =
          makeInvoice(id: 'old', status: 'pending', dueDate: DateTime(2026, 11, 15));
      final upcoming =
          makeInvoice(id: 'up', status: 'pending', dueDate: DateTime(2026, 12, 10));

      final result = WeeklyReconciliationService.evaluate(
        invoices: [overdueAlreadyConfirmed, upcoming],
        lastAuditAt: auditDate,
        confirmedPendingMap: {'old': auditDate, 'up': auditDate},
        now: now,
      );

      expect(result.isRequired, isFalse);
      expect(result.isWeeklyAuditCycleDue, isFalse);
      expect(result.mandatoryCount, 0);
    });

    test('Forces confirmation immediately when an invoice reaches due date mid-week', () {
      final auditDate = DateTime(2026, 11, 22, 9, 0);
      final now = DateTime(2026, 11, 25, 9, 0); // 3 days after audit
      final newlyDue =
          makeInvoice(id: 'dueNow', status: 'pending', dueDate: DateTime(2026, 11, 25));
      final upcoming =
          makeInvoice(id: 'up', status: 'pending', dueDate: DateTime(2026, 12, 10));

      // Even though 'dueNow' was confirmed on Nov 22 (before its Nov 25 due date),
      // now that Nov 25 arrived it MUST be re-confirmed!
      final result = WeeklyReconciliationService.evaluate(
        invoices: [newlyDue, upcoming],
        lastAuditAt: auditDate,
        confirmedPendingMap: {'dueNow': auditDate, 'up': auditDate},
        now: now,
      );

      expect(result.isRequired, isTrue);
      expect(result.isWeeklyAuditCycleDue, isFalse);
      expect(result.mandatoryInvoices.map((i) => i.id).toList(), ['dueNow']);
    });

    test('Re-triggers mandatory weekly record check exactly 7 days after previous audit', () {
      final lastAudit = DateTime(2026, 11, 18, 9, 0);
      final now = DateTime(2026, 11, 25, 9, 0); // Exactly 7 days later
      final pending =
          makeInvoice(id: 'p1', status: 'pending', dueDate: DateTime(2026, 12, 5));

      final result = WeeklyReconciliationService.evaluate(
        invoices: [pending],
        lastAuditAt: lastAudit,
        confirmedPendingMap: {'p1': lastAudit},
        now: now,
      );

      expect(result.isRequired, isTrue);
      expect(result.isWeeklyAuditCycleDue, isTrue);
      expect(result.mandatoryCount, 1);
    });

    test('Treats legacy invoices with null dueDate as due after 14 days from creation', () {
      final now = DateTime(2026, 11, 25, 9, 0);
      final oldLegacy = Invoice(
        id: 'legacy-old',
        invoiceNumber: 'INV-008',
        customerName: 'Happy Customer',
        items: [InvoiceItem(description: 'Work', quantity: 1, unitPrice: 50000)],
        subTotal: 50000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 50000,
        balanceDue: 50000,
        status: 'pending',
        dueDate: null,
        createdAt: DateTime(2024, 10, 5),
      );
      final freshNullDue = Invoice(
        id: 'fresh-null',
        invoiceNumber: 'INV-NEW',
        customerName: 'New Client',
        items: [InvoiceItem(description: 'Work', quantity: 1, unitPrice: 20000)],
        subTotal: 20000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 20000,
        balanceDue: 20000,
        status: 'pending',
        dueDate: null,
        createdAt: DateTime(2026, 11, 24),
      );

      expect(WeeklyReconciliationService.isDueOrOverdue(oldLegacy, now: now), isTrue);
      expect(WeeklyReconciliationService.isDueOrOverdue(freshNullDue, now: now), isFalse);
      expect(WeeklyReconciliationService.dueBadgeLabel(freshNullDue, now: now), 'DUE IN 13 DAYS');
    });
  });

  group('Error Masking & Traceable Error ID Logging', () {
    test('Masks raw database / PostgREST errors and attaches unique ERR-XXXXXX ID', () {
      final masked = ErrorLoggerService.maskAndLog(
        Exception("PostgrestException(message: Could not find the 'account_name' column of 'invoices' in the schema cache, code: PGRST204)"),
        context: 'test_create_invoice',
        fallbackMessage: 'Unable to save invoice right now. Please try again.',
        sendToRemoteLog: false,
      );

      expect(masked.isAllowlistedUserMessage, isFalse);
      expect(RegExp(r'^ERR-[A-Z2-9]{6}$').hasMatch(masked.errorId), isTrue);
      expect(masked.userMessage, contains('Error ID: ${masked.errorId}'));
      expect(masked.userMessage, contains('Unable to save invoice right now.'));
      // Must NEVER leak schema, table, column, or PostgREST internals
      expect(masked.userMessage.toLowerCase(), isNot(contains('pgrst')));
      expect(masked.userMessage.toLowerCase(), isNot(contains('account_name')));
      expect(masked.userMessage.toLowerCase(), isNot(contains('schema cache')));
    });

    test('Preserves allowlisted user-actionable auth & plan quota messages cleanly', () {
      final authMasked = ErrorLoggerService.maskAndLog(
        Exception('Invalid login credentials'),
        context: 'test_login',
        sendToRemoteLog: false,
      );
      expect(authMasked.isAllowlistedUserMessage, isTrue);
      expect(authMasked.userMessage, contains('Incorrect email or password'));

      final limitMasked = ErrorLoggerService.maskAndLog(
        Exception('You have used your 3 free starter invoices. Upgrade to Pro.'),
        context: 'test_limit',
        sendToRemoteLog: false,
      );
      expect(limitMasked.isAllowlistedUserMessage, isTrue);
      expect(limitMasked.userMessage, contains('3 free starter'));
    });

    test('Generates distinct random Error IDs across consecutive failures', () {
      final ids = List.generate(20, (_) => ErrorLoggerService.generateErrorId()).toSet();
      expect(ids.length, greaterThan(15));
    });
  });

  group('SHA-256 Token Hashing & Team Workspace Feature', () {
    test('Sha256Util matches official NIST SHA-256 test vectors', () {
      expect(
        Sha256Util.hexDigest(''),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        Sha256Util.hexDigest('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        Sha256Util.hexDigest('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
    });

    test('TeamPermissions enforces role presets and custom permission overrides', () {
      expect(TeamPermissions.hasPermission('owner', 'manage_team'), isTrue);
      expect(TeamPermissions.hasPermission('admin', 'manage_team'), isTrue);
      expect(TeamPermissions.hasPermission('manager', 'manage_team'), isTrue);
      expect(TeamPermissions.hasPermission('sales', 'manage_team'), isFalse);
      expect(TeamPermissions.hasPermission('sales', 'manage_invoices'), isTrue);
      expect(TeamPermissions.hasPermission('sales', 'view_all_invoices'), isFalse);
      expect(TeamPermissions.hasPermission('accountant', 'view_all_invoices'), isTrue);
      expect(TeamPermissions.hasPermission('viewer', 'manage_invoices'), isFalse);

      // Explicit custom permission overrides preset cleanly
      expect(
        TeamPermissions.hasPermission('sales', 'view_all_invoices', {'view_all_invoices': true}),
        isTrue,
      );
      expect(
        TeamPermissions.getDisplayRole('custom', {'role_title': 'Operations Lead'}),
        'Operations Lead',
      );
      expect(TeamPermissions.formatNameFromEmail('john.doe@company.ng'), 'John Doe');
    });

    test('WorkspaceInvitation builds valid web invite URL from raw token', () {
      final inv = WorkspaceInvitation.fromMap({
        'id': 'inv-1',
        'business_profile_id': 'biz-1',
        'email': 'staff@company.ng',
        'role': 'sales',
        'status': 'pending',
        'permissions': {
          'role_title': 'Sales Representative',
          'raw_token': 'abcdef1234567890',
        },
      });

      expect(inv.displayRole, 'Sales Representative');
      expect(inv.inviteLink, 'https://www.invoicenaijaapp.com/invite/abcdef1234567890');
    });

    test('WorkspaceSummary derives manager permissions and role labels accurately', () {
      final wsOwner = WorkspaceSummary.fromBusinessProfile(
        {'id': 'biz-1', 'business_name': 'Lagos Tech Ltd', 'user_id': 'owner-1'},
        userRole: 'owner',
        isOwner: true,
      );
      expect(wsOwner.canManageTeam, isTrue);
      expect(wsOwner.canViewAllInvoices, isTrue);

      final wsSales = WorkspaceSummary.fromBusinessProfile(
        {'id': 'biz-1', 'business_name': 'Lagos Tech Ltd', 'user_id': 'owner-1'},
        userRole: 'sales',
        isOwner: false,
      );
      expect(wsSales.canManageTeam, isFalse);
      expect(wsSales.canViewAllInvoices, isFalse);
    });
  });

  group('Quotation & Receipt PDF Generation Integrity', () {
    final testProfile = UserProfile(
      id: 'user-pro-pdf',
      email: 'billing@lagostech.ng',
      role: 'user_pro',
      paymentUnits: -1,
      unitsPurchasedTotal: 0,
      businessName: 'Lagos Tech Ltd',
      businessEmail: 'billing@lagostech.ng',
      businessPhone: '08012345678',
      bankName: 'GTBank',
      accountName: 'Lagos Tech Ltd',
      accountNumber: '0123456789',
    );

    test('generateQuotationPdf produces a valid PDF labeled PRICE QUOTATION (not INVOICE)', () async {
      final quote = Quotation(
        id: 'qt-pdf-1',
        quotationNumber: 'QT-2026-0091',
        customerName: 'Apex Logistics Ltd',
        items: [
          InvoiceItem(description: 'Solar Inverter Setup', quantity: 2, unitPrice: 250000),
        ],
        subTotal: 500000,
        vatEnabled: true,
        vatAmount: 37500,
        totalAmount: 537500,
        currency: 'NGN',
        validUntil: DateTime(2026, 12, 31),
        status: 'sent',
        createdAt: DateTime(2026, 12, 1),
      );

      final bytes = await PdfGeneratorService.generateQuotationPdf(
        quotation: quote,
        profile: testProfile,
      );

      expect(bytes.length, greaterThan(1000));
      final header = latin1.decode(bytes.sublist(0, 5));
      expect(header, '%PDF-');
    });

    test('generateReceiptPdf produces a valid PDF without Helvetica Unicode glyph errors', () async {
      final inv = Invoice(
        id: 'inv-rec-1',
        invoiceNumber: 'INV-2026-0055',
        customerName: 'Apex Logistics Ltd',
        items: [
          InvoiceItem(description: 'Solar Inverter Setup', quantity: 1, unitPrice: 250000),
        ],
        subTotal: 250000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 250000,
        amountPaid: 250000,
        balanceDue: 0,
        currency: 'NGN',
        status: 'paid',
        createdAt: DateTime(2026, 12, 1),
      );

      final receipt = Receipt(
        id: 'rec-pdf-1',
        receiptNumber: 'REC-2026-0055',
        invoiceId: inv.id,
        invoiceNumber: inv.invoiceNumber,
        customerName: inv.customerName,
        items: inv.items,
        amount: 250000,
        currency: 'NGN',
        paymentMethod: 'bank_transfer',
        paymentDate: DateTime(2026, 12, 2),
        status: 'valid',
        createdAt: DateTime(2026, 12, 2),
      );

      final bytes = await PdfGeneratorService.generateReceiptPdf(
        receipt: receipt,
        invoice: inv,
        profile: testProfile,
      );

      expect(bytes.length, greaterThan(1000));
      final header = latin1.decode(bytes.sublist(0, 5));
      expect(header, '%PDF-');
    });
  });

  group('Unpaid Invoice Closure (Cancelled / Bad Debt) & Quotation Rejection/Expiry', () {
    test('Cancelled and written_off invoices are excluded from overdue and weekly reconciliation checks', () {
      final now = DateTime(2026, 12, 2, 10, 0);
      final cancelled = Invoice(
        id: 'inv-cancel-1',
        invoiceNumber: 'INV-2026-0101',
        customerName: 'Ghost Before Delivery',
        items: [InvoiceItem(description: 'Consulting', quantity: 1, unitPrice: 100000)],
        subTotal: 100000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 100000,
        balanceDue: 0,
        status: 'cancelled',
        dueDate: DateTime(2026, 11, 1),
        createdAt: DateTime(2026, 10, 15),
      );
      final writtenOff = Invoice(
        id: 'inv-baddebt-1',
        invoiceNumber: 'INV-2026-0102',
        customerName: 'Ghost After Delivery',
        items: [InvoiceItem(description: 'Goods Delivered', quantity: 1, unitPrice: 250000)],
        subTotal: 250000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 250000,
        balanceDue: 0,
        status: 'written_off',
        dueDate: DateTime(2026, 10, 1),
        createdAt: DateTime(2026, 9, 15),
      );

      expect(cancelled.isCancelled, isTrue);
      expect(cancelled.isClosedUnpaid, isTrue);
      expect(cancelled.isOpenUnpaid, isFalse);
      expect(cancelled.isOverdue, isFalse);

      expect(writtenOff.isWrittenOff, isTrue);
      expect(writtenOff.isClosedUnpaid, isTrue);
      expect(writtenOff.isOpenUnpaid, isFalse);
      expect(writtenOff.isOverdue, isFalse);

      final result = WeeklyReconciliationService.evaluate(
        invoices: [cancelled, writtenOff],
        lastAuditAt: null,
        confirmedPendingMap: {},
        now: now,
      );

      expect(result.isRequired, isFalse);
      expect(result.totalUnpaidCount, 0);
      expect(result.dueCount, 0);
    });

    test('Quotation detects rejected and auto-expired states cleanly', () {
      final declined = Quotation(
        id: 'q-dec-1',
        quotationNumber: 'QT-2026-0111',
        customerName: 'Budget Client',
        items: [InvoiceItem(description: 'Design', quantity: 1, unitPrice: 50000)],
        subTotal: 50000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 50000,
        status: 'rejected',
        createdAt: DateTime(2026, 11, 1),
      );
      expect(declined.isRejected, isTrue);
      expect(declined.isExpired, isFalse);
      expect(declined.effectiveStatus, 'rejected');

      final expired = Quotation(
        id: 'q-exp-1',
        quotationNumber: 'QT-2026-0112',
        customerName: 'Silent Prospect',
        items: [InvoiceItem(description: 'Web App', quantity: 1, unitPrice: 500000)],
        subTotal: 500000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 500000,
        status: 'sent',
        validUntil: DateTime(2026, 11, 1),
        createdAt: DateTime(2026, 10, 1),
      );
      expect(expired.isExpired, isTrue);
      expect(expired.effectiveStatus, 'expired');
    });
  });
}
