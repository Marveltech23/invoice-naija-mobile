import 'package:flutter_test/flutter_test.dart';
import 'package:invoicenaija_mobile/core/constants.dart';
import 'package:invoicenaija_mobile/models/customer.dart';
import 'package:invoicenaija_mobile/models/expense.dart';
import 'package:invoicenaija_mobile/models/invoice.dart';
import 'package:invoicenaija_mobile/models/quotation.dart';
import 'package:invoicenaija_mobile/models/user_profile.dart';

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
}
