import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../models/invoice.dart';
import '../models/user_profile.dart';
import '../models/quotation.dart';
import '../models/customer.dart';
import '../models/expense.dart';

class SupabaseService {
  static final SupabaseClient client = Supabase.instance.client;

  // -------------------------------------------------------------
  // AUTHENTICATION
  // -------------------------------------------------------------

  static User? get currentUser => client.auth.currentUser;
  static bool get isAuthenticated => currentUser != null;

  static Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    return await client.auth.signInWithPassword(
      email: email,
      password: password,
    );
  }

  static Future<AuthResponse> signUp({
    required String email,
    required String password,
  }) async {
    final res = await client.auth.signUp(
      email: email,
      password: password,
    );

    // Ensure public.users row is created with exactly 3 units
    if (res.user != null) {
      try {
        await client.from('users').upsert({
          'id': res.user!.id,
          'email': res.user!.email,
          'role': 'user_free',
          'payment_units': 3,
          'created_at': DateTime.now().toIso8601String(),
          'updated_at': DateTime.now().toIso8601String(),
        });
      } catch (err) {
        // May already exist via Postgres trigger
      }
    }
    return res;
  }

  static Future<void> signOut() async {
    await client.auth.signOut();
  }

  // -------------------------------------------------------------
  // USER PROFILE & BUSINESS RESOLUTION
  // -------------------------------------------------------------

  static Future<UserProfile?> getUserProfile() async {
    final user = currentUser;
    if (user == null) return null;

    try {
      final userRes = await client
          .from('users')
          .select('*')
          .eq('id', user.id)
          .maybeSingle();

      if (userRes == null) return null;

      Map<String, dynamic>? bizRes;
      final bizId = userRes['active_business_profile_id'];
      if (bizId != null) {
        bizRes = await client
            .from('business_profiles')
            .select('*')
            .eq('id', bizId)
            .maybeSingle();
      } else {
        // Fallback to first owned profile
        final owned = await client
            .from('business_profiles')
            .select('*')
            .eq('user_id', user.id)
            .isFilter('deleted_at', null)
            .limit(1);
        if (owned.isNotEmpty) {
          bizRes = owned.first;
        }
      }

      return UserProfile.fromMap(userRes, bizRes);
    } catch (e) {
      return null;
    }
  }

  static Future<void> updateBusinessProfile({
    required String businessName,
    String? phone,
    String? email,
    String? address,
    String? logoUrl,
    String? taxId,
    String? bankName,
    String? accountName,
    String? accountNumber,
  }) async {
    final user = currentUser;
    if (user == null) throw Exception('Not authenticated');

    final profile = await getUserProfile();
    final bizId = profile?.activeBusinessProfileId;

    final data = <String, dynamic>{
      'business_name': businessName,
      'phone': phone,
      'email': email,
      'address': address,
      'tax_id': taxId,
      'bank_name': bankName,
      'account_name': accountName,
      'account_number': accountNumber,
      'user_id': user.id,
      'updated_at': DateTime.now().toIso8601String(),
    };

    if (logoUrl != null && logoUrl.trim().isNotEmpty) {
      data['logo_url'] = logoUrl.trim();
    }

    if (bizId != null) {
      await client.from('business_profiles').update(data).eq('id', bizId);
    } else {
      data['id'] = const Uuid().v4();
      data['created_at'] = DateTime.now().toIso8601String();
      final newBiz = await client.from('business_profiles').insert(data).select().single();
      await client.from('users').update({
        'active_business_profile_id': newBiz['id'],
      }).eq('id', user.id);
    }
  }

  // -------------------------------------------------------------
  // INVOICE NUMBER GENERATION
  // -------------------------------------------------------------

  static Future<String> getNextInvoiceNumber(String? businessProfileId) async {
    final currentYear = DateTime.now().year;
    final prefix = 'INV-$currentYear-';

    try {
      var query = client.from('invoices').select('invoice_number').isFilter('deleted_at', null);

      if (businessProfileId != null) {
        query = query.eq('business_profile_id', businessProfileId);
      } else if (currentUser != null) {
        query = query.eq('user_id', currentUser!.id);
      }

      final res = await query;
      int maxSeq = 0;

      for (var row in res) {
        final invNum = row['invoice_number']?.toString().trim();
        if (invNum == null) continue;

        if (invNum.startsWith(prefix)) {
          final seqStr = invNum.substring(prefix.length);
          final parsed = int.tryParse(seqStr);
          if (parsed != null && parsed > maxSeq) {
            maxSeq = parsed;
          }
        }
      }

      final nextSeq = (maxSeq + 1).toString().padLeft(4, '0');
      return '$prefix$nextSeq';
    } catch (_) {
      return '$prefix${DateTime.now().millisecondsSinceEpoch % 10000}';
    }
  }

  // -------------------------------------------------------------
  // INVOICES CRUD & UNIT ENFORCEMENT
  // -------------------------------------------------------------

  static Future<List<Invoice>> getInvoices() async {
    final user = currentUser;
    if (user == null) return [];

    try {
      final res = await client
          .from('invoices')
          .select('*')
          .eq('user_id', user.id)
          .isFilter('deleted_at', null)
          .order('created_at', ascending: false);

      return (res as List).map((row) => Invoice.fromMap(row)).toList();
    } catch (e) {
      return [];
    }
  }

  static Future<Invoice> createInvoice({
    required String customerName,
    String? customerId,
    String? customerPhone,
    String? customerAddress,
    required List<InvoiceItem> items,
    required bool vatEnabled,
    String currency = 'NGN',
    DateTime? dueDate,
    String? bankName,
    String? accountNumber,
    String? accountName,
    String? notes,
    String? quotationId,
  }) async {
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');

    final profile = await getUserProfile();
    if (profile == null) throw Exception('Profile not found');

    // 1. Check allowances:
    if (!profile.isUnlimited) {
      if (profile.unitsPurchasedTotal > 0 && profile.paymentUnits <= 0) {
        throw Exception('You are out of invoice units. Please purchase units or upgrade to Pro.');
      } else if (profile.unitsPurchasedTotal == 0) {
        // Pure Free Starter tier: Check count against 3-limit
        final countRes = await client
            .from('invoices')
            .select('id')
            .eq('user_id', user.id)
            .isFilter('deleted_at', null);

        if (countRes.length >= 3) {
          throw Exception('You have used your 3 free starter invoices. Upgrade to Pro for unlimited invoices.');
        }
      }
    }

    final subTotal = items.fold<double>(0.0, (acc, item) => acc + item.total);
    final vatAmount = vatEnabled ? (subTotal * 0.075) : 0.0;
    final totalAmount = subTotal + vatAmount;

    final invoiceNumber = await getNextInvoiceNumber(profile.activeBusinessProfileId);
    final invoiceId = const Uuid().v4();

    final invoice = Invoice(
      id: invoiceId,
      invoiceNumber: invoiceNumber,
      customerName: customerName,
      customerId: customerId,
      customerPhone: customerPhone,
      customerAddress: customerAddress,
      items: items,
      subTotal: subTotal,
      vatEnabled: vatEnabled,
      vatAmount: vatAmount,
      totalAmount: totalAmount,
      amountPaid: 0.0,
      balanceDue: totalAmount,
      currency: currency,
      status: 'pending',
      dueDate: dueDate ?? DateTime.now().add(const Duration(days: 14)),
      createdAt: DateTime.now(),
      bankName: bankName ?? profile.bankName,
      accountNumber: accountNumber ?? profile.accountNumber,
      accountName: accountName ?? profile.accountName,
      businessNameSnapshot: profile.businessName,
      businessLogoUrl: profile.logoUrl,
      notes: notes,
      userId: user.id,
      businessProfileId: profile.activeBusinessProfileId,
    );

    final map = invoice.toMap();
    if (quotationId != null) {
      map['quotation_id'] = quotationId;
    }

    await client.from('invoices').insert(map);

    // Consume paid unit if user has purchased units
    if (profile.unitsPurchasedTotal > 0 && profile.paymentUnits > 0 && !profile.isUnlimited) {
      try {
        await client.rpc('decrement_payment_units', params: {'user_id_param': user.id});
      } catch (_) {
        await client.from('users').update({
          'payment_units': profile.paymentUnits - 1,
        }).eq('id', user.id);
      }
    }

    return invoice;
  }

  static Future<void> updateInvoiceStatus(String invoiceId, String newStatus) async {
    await client
        .from('invoices')
        .update({'status': newStatus, 'updated_at': DateTime.now().toIso8601String()})
        .eq('id', invoiceId);
  }

  static Future<void> deleteInvoice(String invoiceId) async {
    await client
        .from('invoices')
        .update({'deleted_at': DateTime.now().toIso8601String()})
        .eq('id', invoiceId);
  }

  // -------------------------------------------------------------
  // QUOTATIONS / ESTIMATES CRUD
  // -------------------------------------------------------------

  static Future<String> getNextQuotationNumber(String? businessProfileId) async {
    final currentYear = DateTime.now().year;
    final prefix = 'QT-$currentYear-';

    try {
      var query = client.from('quotations').select('quotation_number').isFilter('deleted_at', null);

      if (businessProfileId != null) {
        query = query.eq('business_profile_id', businessProfileId);
      } else if (currentUser != null) {
        query = query.eq('user_id', currentUser!.id);
      }

      final res = await query;
      int maxSeq = 0;

      for (var row in res) {
        final num = row['quotation_number']?.toString().trim();
        if (num == null) continue;

        if (num.startsWith(prefix)) {
          final seqStr = num.substring(prefix.length);
          final parsed = int.tryParse(seqStr);
          if (parsed != null && parsed > maxSeq) {
            maxSeq = parsed;
          }
        }
      }

      final nextSeq = (maxSeq + 1).toString().padLeft(4, '0');
      return '$prefix$nextSeq';
    } catch (_) {
      return '$prefix${DateTime.now().millisecondsSinceEpoch % 10000}';
    }
  }

  static Future<List<Quotation>> getQuotations() async {
    final user = currentUser;
    if (user == null) return [];

    try {
      final res = await client
          .from('quotations')
          .select('*')
          .eq('user_id', user.id)
          .isFilter('deleted_at', null)
          .order('created_at', ascending: false);

      return (res as List).map((row) => Quotation.fromMap(row)).toList();
    } catch (e) {
      return [];
    }
  }

  static Future<Quotation> createQuotation({
    required String customerName,
    String? customerId,
    String? customerPhone,
    String? customerAddress,
    required List<InvoiceItem> items,
    required bool vatEnabled,
    String currency = 'NGN',
    DateTime? validUntil,
    String? notes,
  }) async {
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');

    final profile = await getUserProfile();
    final subTotal = items.fold<double>(0.0, (acc, item) => acc + item.total);
    final vatAmount = vatEnabled ? (subTotal * 0.075) : 0.0;
    final totalAmount = subTotal + vatAmount;

    final quotationNumber = await getNextQuotationNumber(profile?.activeBusinessProfileId);
    final id = const Uuid().v4();

    final quotation = Quotation(
      id: id,
      quotationNumber: quotationNumber,
      customerName: customerName,
      customerId: customerId,
      customerPhone: customerPhone,
      customerAddress: customerAddress,
      items: items,
      subTotal: subTotal,
      vatEnabled: vatEnabled,
      vatAmount: vatAmount,
      totalAmount: totalAmount,
      currency: currency,
      validUntil: validUntil ?? DateTime.now().add(const Duration(days: 30)),
      notes: notes,
      status: 'sent',
      createdAt: DateTime.now(),
      userId: user.id,
      businessProfileId: profile?.activeBusinessProfileId,
    );

    await client.from('quotations').insert(quotation.toMap());
    return quotation;
  }

  static Future<Invoice> convertQuotationToInvoice(Quotation quotation) async {
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');
    final profile = await getUserProfile();

    // 1. Create the new invoice
    final invoice = await createInvoice(
      customerName: quotation.customerName,
      customerId: quotation.customerId,
      customerPhone: quotation.customerPhone,
      customerAddress: quotation.customerAddress,
      items: quotation.items,
      vatEnabled: quotation.vatEnabled,
      currency: quotation.currency,
      bankName: profile?.bankName,
      accountNumber: profile?.accountNumber,
      accountName: profile?.accountName,
      notes: quotation.notes,
      quotationId: quotation.id,
    );

    // 2. Mark quotation as converted
    await client.from('quotations').update({
      'status': 'converted',
      'converted_invoice_id': invoice.id,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', quotation.id);

    return invoice;
  }

  static Future<void> deleteQuotation(String quotationId) async {
    await client
        .from('quotations')
        .update({'deleted_at': DateTime.now().toIso8601String()})
        .eq('id', quotationId);
  }

  // -------------------------------------------------------------
  // CUSTOMERS CRM CRUD
  // -------------------------------------------------------------

  static Future<List<Customer>> getCustomers() async {
    final user = currentUser;
    if (user == null) return [];

    try {
      final profile = await getUserProfile();
      var query = client.from('customers').select('*').isFilter('deleted_at', null);

      if (profile?.activeBusinessProfileId != null) {
        query = query.eq('business_profile_id', profile!.activeBusinessProfileId!);
      } else {
        query = query.eq('user_id', user.id);
      }

      final res = await query.order('name', ascending: true);
      return (res as List).map((row) => Customer.fromMap(row)).toList();
    } catch (e) {
      return [];
    }
  }

  static Future<Customer> createCustomer({
    required String name,
    String? phone,
    String? email,
    String? address,
    String? companyName,
    String? notes,
  }) async {
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');

    final profile = await getUserProfile();
    final id = const Uuid().v4();

    final customer = Customer(
      id: id,
      businessProfileId: profile?.activeBusinessProfileId,
      userId: user.id,
      name: name,
      phone: phone,
      email: email,
      address: address,
      companyName: companyName,
      notes: notes,
      createdAt: DateTime.now(),
    );

    await client.from('customers').insert(customer.toMap());
    return customer;
  }

  static Future<void> updateCustomer(Customer customer) async {
    await client.from('customers').update({
      'name': customer.name,
      'phone': customer.phone,
      'email': customer.email,
      'address': customer.address,
      'company_name': customer.companyName,
      'notes': customer.notes,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', customer.id);
  }

  static Future<void> deleteCustomer(String customerId) async {
    await client
        .from('customers')
        .update({'deleted_at': DateTime.now().toIso8601String()})
        .eq('id', customerId);
  }

  // -------------------------------------------------------------
  // EXPENSES CRUD
  // -------------------------------------------------------------

  static Future<List<Expense>> getExpenses() async {
    final user = currentUser;
    if (user == null) return [];

    try {
      final profile = await getUserProfile();
      var query = client.from('expenses').select('*').isFilter('deleted_at', null);

      if (profile?.activeBusinessProfileId != null) {
        query = query.eq('business_profile_id', profile!.activeBusinessProfileId!);
      } else {
        query = query.eq('created_by', user.id);
      }

      final res = await query.order('expense_date', ascending: false);
      return (res as List).map((row) => Expense.fromMap(row)).toList();
    } catch (e) {
      return [];
    }
  }

  static Future<Expense> createExpense({
    required String category,
    required String description,
    required double amount,
    DateTime? expenseDate,
    String paymentMethod = 'bank_transfer',
    String? vendorName,
  }) async {
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');

    final profile = await getUserProfile();
    final id = const Uuid().v4();

    final expense = Expense(
      id: id,
      businessProfileId: profile?.activeBusinessProfileId,
      category: category,
      description: description,
      amount: amount,
      expenseDate: expenseDate ?? DateTime.now(),
      paymentMethod: paymentMethod,
      vendorName: vendorName,
      createdAt: DateTime.now(),
    );

    final map = expense.toMap();
    map['created_by'] = user.id;

    await client.from('expenses').insert(map);
    return expense;
  }

  static Future<void> deleteExpense(String expenseId) async {
    await client
        .from('expenses')
        .update({'deleted_at': DateTime.now().toIso8601String()})
        .eq('id', expenseId);
  }
}
