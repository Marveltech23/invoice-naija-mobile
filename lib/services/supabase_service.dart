import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../core/constants.dart';
import '../models/invoice.dart';
import '../models/user_profile.dart';
import '../models/quotation.dart';
import '../models/customer.dart';
import '../models/expense.dart';
import '../models/receipt.dart';
import 'local_cache_service.dart';
import 'workspace_service.dart';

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
      }

      if (bizRes == null) {
        // Fallback 1: check active team workspace membership (invited staff)
        try {
          final memberRow = await client
              .from('business_members')
              .select('business_profile_id')
              .eq('user_id', user.id)
              .eq('status', 'active')
              .limit(1)
              .maybeSingle();
          final memberBizId = memberRow?['business_profile_id'];
          if (memberBizId != null) {
            bizRes = await client
                .from('business_profiles')
                .select('*')
                .eq('id', memberBizId)
                .isFilter('deleted_at', null)
                .maybeSingle();
          }
        } catch (_) {}
      }

      if (bizRes == null) {
        // Fallback 2: first owned business profile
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

      final normalizedUserRes = Map<String, dynamic>.from(userRes);
      if (normalizedUserRes['active_business_profile_id'] == null && bizRes != null) {
        normalizedUserRes['active_business_profile_id'] = bizRes['id'];
      }

      final profile = UserProfile.fromMap(normalizedUserRes, bizRes);
      LocalCacheService.saveUserProfile(profile);
      return profile;
    } catch (e) {
      return LocalCacheService.getCachedUserProfile();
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
    if (user == null) return LocalCacheService.getCachedInvoices();

    try {
      final ws = await WorkspaceService.getActiveWorkspace();
      var query = client
          .from('invoices')
          .select('*')
          .isFilter('deleted_at', null);

      if (ws != null && ws.id.isNotEmpty) {
        if (ws.isOwner) {
          // Include workspace invoices + any legacy owner rows missing business_profile_id
          query = query.or('business_profile_id.eq.${ws.id},and(user_id.eq.${user.id},business_profile_id.is.null)');
        } else {
          query = query.eq('business_profile_id', ws.id);
          if (!ws.canViewAllInvoices) {
            query = query.or('user_id.eq.${user.id},created_by.eq.${user.id}');
          }
        }
      } else {
        query = query.eq('user_id', user.id);
      }

      final res = await query.order('created_at', ascending: false);
      final invoices = (res as List).map((row) => Invoice.fromMap(row)).toList();
      LocalCacheService.saveInvoices(invoices);
      return invoices;
    } catch (e) {
      return LocalCacheService.getCachedInvoices();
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

    // Save to local cache immediately
    final cachedInvs = LocalCacheService.getCachedInvoices();
    cachedInvs.removeWhere((i) => i.id == invoice.id);
    cachedInvs.insert(0, invoice);
    LocalCacheService.saveInvoices(cachedInvs);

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

  static Future<void> updateInvoiceStatus(
    String invoiceId,
    String newStatus, {
    double? totalAmount,
  }) async {
    final normalized = newStatus.toLowerCase();
    final isPaid = normalized == 'paid';
    final isClosedUnpaid = normalized == 'cancelled' || normalized == 'written_off';
    final payload = <String, dynamic>{
      'status': normalized,
      'updated_at': DateTime.now().toIso8601String(),
    };

    if (isClosedUnpaid) {
      // Closed unpaid invoices (cancelled / written_off) have 0 active balance due
      payload['balance_due'] = 0.0;
    } else if (totalAmount != null) {
      payload['amount_paid'] = isPaid ? totalAmount : 0.0;
      payload['balance_due'] = isPaid ? 0.0 : totalAmount;
    } else if (isPaid) {
      payload['balance_due'] = 0.0;
    }

    await client.from('invoices').update(payload).eq('id', invoiceId);

    // Synchronize local cache immediately so dashboard & tabs stay in sync
    final cachedInvs = LocalCacheService.getCachedInvoices();
    final idx = cachedInvs.indexWhere((i) => i.id == invoiceId);
    if (idx != -1) {
      final old = cachedInvs[idx];
      final effectiveTotal = totalAmount ?? old.totalAmount;
      cachedInvs[idx] = Invoice(
        id: old.id,
        invoiceNumber: old.invoiceNumber,
        customerName: old.customerName,
        customerId: old.customerId,
        customerPhone: old.customerPhone,
        customerAddress: old.customerAddress,
        items: old.items,
        subTotal: old.subTotal,
        vatEnabled: old.vatEnabled,
        vatAmount: old.vatAmount,
        totalAmount: old.totalAmount,
        amountPaid: isClosedUnpaid ? old.amountPaid : (isPaid ? effectiveTotal : 0.0),
        balanceDue: (isPaid || isClosedUnpaid) ? 0.0 : effectiveTotal,
        currency: old.currency,
        status: normalized,
        dueDate: old.dueDate,
        createdAt: old.createdAt,
        bankName: old.bankName,
        accountNumber: old.accountNumber,
        accountName: old.accountName,
        businessNameSnapshot: old.businessNameSnapshot,
        businessLogoUrl: old.businessLogoUrl,
        notes: old.notes,
        editCount: old.editCount,
        userId: old.userId,
        businessProfileId: old.businessProfileId,
      );
      await LocalCacheService.saveInvoices(cachedInvs);
    }
  }

  static Future<void> extendInvoiceDueDate(String invoiceId, DateTime newDueDate) async {
    final dateStr = newDueDate.toIso8601String().split('T').first;
    await client.from('invoices').update({
      'due_date': dateStr,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', invoiceId);

    final cachedInvs = LocalCacheService.getCachedInvoices();
    final idx = cachedInvs.indexWhere((i) => i.id == invoiceId);
    if (idx != -1) {
      final old = cachedInvs[idx];
      cachedInvs[idx] = Invoice(
        id: old.id,
        invoiceNumber: old.invoiceNumber,
        customerName: old.customerName,
        customerId: old.customerId,
        customerPhone: old.customerPhone,
        customerAddress: old.customerAddress,
        items: old.items,
        subTotal: old.subTotal,
        vatEnabled: old.vatEnabled,
        vatAmount: old.vatAmount,
        totalAmount: old.totalAmount,
        amountPaid: old.amountPaid,
        balanceDue: old.balanceDue,
        currency: old.currency,
        status: old.status,
        dueDate: newDueDate,
        createdAt: old.createdAt,
        bankName: old.bankName,
        accountNumber: old.accountNumber,
        accountName: old.accountName,
        businessNameSnapshot: old.businessNameSnapshot,
        businessLogoUrl: old.businessLogoUrl,
        notes: old.notes,
        editCount: old.editCount,
        userId: old.userId,
        businessProfileId: old.businessProfileId,
      );
      await LocalCacheService.saveInvoices(cachedInvs);
    }
  }

  static Future<Invoice> updateInvoice({
    required String invoiceId,
    required String customerName,
    String? customerId,
    String? customerPhone,
    String? customerAddress,
    required List<InvoiceItem> items,
    required bool vatEnabled,
    String currency = 'NGN',
    DateTime? dueDate,
    String? notes,
  }) async {
    final subTotal = items.fold(0.0, (acc, item) => acc + item.total);
    final vatAmount = vatEnabled ? (subTotal * AppConstants.vatRate) : 0.0;
    final totalAmount = subTotal + vatAmount;

    final updateData = <String, dynamic>{
      'customer_name': customerName,
      'customer_id': ?customerId,
      'customer_phone': customerPhone,
      'customer_address': customerAddress,
      'items': items.map((i) => i.toMap()).toList(),
      'sub_total': subTotal,
      'vat_enabled': vatEnabled,
      'vat_amount': vatAmount,
      'total': totalAmount,
      'balance_due': totalAmount,
      'currency': currency,
      if (dueDate != null) 'due_date': dueDate.toIso8601String().split('T').first,
      'notes': notes,
      'updated_at': DateTime.now().toIso8601String(),
    };

    final updated = await client.from('invoices').update(updateData).eq('id', invoiceId).select().single();
    final updatedInvoice = Invoice.fromMap(updated);

    // Update local cache
    final cachedInvs = LocalCacheService.getCachedInvoices();
    final idx = cachedInvs.indexWhere((i) => i.id == invoiceId);
    if (idx != -1) {
      cachedInvs[idx] = updatedInvoice;
    } else {
      cachedInvs.insert(0, updatedInvoice);
    }
    LocalCacheService.saveInvoices(cachedInvs);

    return updatedInvoice;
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
    if (user == null) return LocalCacheService.getCachedQuotations();

    try {
      final ws = await WorkspaceService.getActiveWorkspace();
      var query = client
          .from('quotations')
          .select('*')
          .isFilter('deleted_at', null);

      if (ws != null && ws.id.isNotEmpty) {
        if (ws.isOwner) {
          query = query.or('business_profile_id.eq.${ws.id},and(user_id.eq.${user.id},business_profile_id.is.null)');
        } else {
          query = query.eq('business_profile_id', ws.id);
          if (!ws.canViewAllQuotations) {
            query = query.or('user_id.eq.${user.id},created_by.eq.${user.id}');
          }
        }
      } else {
        query = query.eq('user_id', user.id);
      }

      final res = await query.order('created_at', ascending: false);
      final quotes = (res as List).map((row) => Quotation.fromMap(row)).toList();
      LocalCacheService.saveQuotations(quotes);
      return quotes;
    } catch (e) {
      return LocalCacheService.getCachedQuotations();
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

    // Save to local cache immediately
    final cachedQuotes = LocalCacheService.getCachedQuotations();
    cachedQuotes.removeWhere((q) => q.id == quotation.id);
    cachedQuotes.insert(0, quotation);
    LocalCacheService.saveQuotations(cachedQuotes);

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

  static Future<Quotation> updateQuotation({
    required String quotationId,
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
    final subTotal = items.fold(0.0, (acc, item) => acc + item.total);
    final vatAmount = vatEnabled ? (subTotal * AppConstants.vatRate) : 0.0;
    final totalAmount = subTotal + vatAmount;

    final updateData = <String, dynamic>{
      'customer_name': customerName,
      'customer_id': ?customerId,
      'customer_phone': customerPhone,
      'customer_address': customerAddress,
      'items': items.map((i) => i.toMap()).toList(),
      'sub_total': subTotal,
      'vat_enabled': vatEnabled,
      'vat_amount': vatAmount,
      'total': totalAmount,
      'currency': currency,
      if (validUntil != null) 'valid_until': validUntil.toIso8601String().split('T').first,
      'notes': notes,
      'updated_at': DateTime.now().toIso8601String(),
    };

    final updated = await client.from('quotations').update(updateData).eq('id', quotationId).select().single();
    final updatedQuotation = Quotation.fromMap(updated);

    // Update local cache
    final cachedQuotes = LocalCacheService.getCachedQuotations();
    final idx = cachedQuotes.indexWhere((q) => q.id == quotationId);
    if (idx != -1) {
      cachedQuotes[idx] = updatedQuotation;
    } else {
      cachedQuotes.insert(0, updatedQuotation);
    }
    LocalCacheService.saveQuotations(cachedQuotes);

    return updatedQuotation;
  }

  static Future<void> updateQuotationStatus(String quotationId, String newStatus) async {
    final normalized = newStatus.toLowerCase();
    await client.from('quotations').update({
      'status': normalized,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', quotationId);

    final cached = LocalCacheService.getCachedQuotations();
    final idx = cached.indexWhere((q) => q.id == quotationId);
    if (idx != -1) {
      final old = cached[idx];
      cached[idx] = Quotation(
        id: old.id,
        quotationNumber: old.quotationNumber,
        customerName: old.customerName,
        customerId: old.customerId,
        customerPhone: old.customerPhone,
        customerAddress: old.customerAddress,
        items: old.items,
        subTotal: old.subTotal,
        vatEnabled: old.vatEnabled,
        vatAmount: old.vatAmount,
        totalAmount: old.totalAmount,
        currency: old.currency,
        validUntil: old.validUntil,
        notes: old.notes,
        status: normalized,
        convertedInvoiceId: old.convertedInvoiceId,
        createdAt: old.createdAt,
        userId: old.userId,
        businessProfileId: old.businessProfileId,
      );
      await LocalCacheService.saveQuotations(cached);
    }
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
    if (user == null) return LocalCacheService.getCachedCustomers();

    try {
      final profile = await getUserProfile();
      var query = client.from('customers').select('*').isFilter('deleted_at', null);

      if (profile?.activeBusinessProfileId != null) {
        query = query.eq('business_profile_id', profile!.activeBusinessProfileId!);
      } else {
        query = query.eq('user_id', user.id);
      }

      final res = await query.order('name', ascending: true);
      final custs = (res as List).map((row) => Customer.fromMap(row)).toList();
      LocalCacheService.saveCustomers(custs);
      return custs;
    } catch (e) {
      return LocalCacheService.getCachedCustomers();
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
    if (user == null) return LocalCacheService.getCachedExpenses();

    try {
      final profile = await getUserProfile();
      var query = client.from('expenses').select('*').isFilter('deleted_at', null);

      if (profile?.activeBusinessProfileId != null) {
        query = query.eq('business_profile_id', profile!.activeBusinessProfileId!);
      } else {
        query = query.eq('created_by', user.id);
      }

      final res = await query.order('expense_date', ascending: false);
      final exps = (res as List).map((row) => Expense.fromMap(row)).toList();
      LocalCacheService.saveExpenses(exps);
      return exps;
    } catch (e) {
      return LocalCacheService.getCachedExpenses();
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

  // -------------------------------------------------------------
  // RECEIPTS & PAYMENT RECORDING
  // -------------------------------------------------------------

  static Future<Receipt?> getReceiptForInvoice(String invoiceId) async {
    try {
      final res = await client
          .from('receipts')
          .select('*')
          .eq('invoice_id', invoiceId)
          .eq('status', 'valid')
          .maybeSingle();

      if (res != null) {
        return Receipt.fromMap(res);
      }
    } catch (_) {}
    return null;
  }

  static Future<Receipt> createReceiptForInvoice(
    Invoice invoice, {
    String paymentMethod = 'bank_transfer',
  }) async {
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');
    final profile = await getUserProfile();

    // 1. Mark invoice as paid
    await client.from('invoices').update({
      'status': 'paid',
      'amount_paid': invoice.totalAmount,
      'balance_due': 0.0,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', invoice.id);

    // 2. Compute receipt number
    final year = DateTime.now().year;
    final cleanInv = invoice.invoiceNumber.replaceAll(RegExp(r'[^0-9]'), '');
    final receiptNumber = 'REC-$year-${cleanInv.padLeft(4, '0')}';

    final receiptId = const Uuid().v4();
    final paymentId = const Uuid().v4();

    // 3. Attempt insert into invoice_payments
    try {
      await client.from('invoice_payments').insert({
        'id': paymentId,
        if (invoice.businessProfileId != null) 'business_profile_id': invoice.businessProfileId,
        'invoice_id': invoice.id,
        if (invoice.customerId != null) 'customer_id': invoice.customerId,
        'amount': invoice.totalAmount,
        'currency': invoice.currency,
        'payment_date': DateTime.now().toIso8601String().split('T').first,
        'payment_method': paymentMethod,
        'status': 'confirmed',
        'recorded_by': user.id,
        'confirmed_by': user.id,
        'confirmed_at': DateTime.now().toIso8601String(),
      });
    } catch (_) {}

    // 4. Insert into receipts table
    final receiptData = <String, dynamic>{
      'id': receiptId,
      if (invoice.businessProfileId != null) 'business_profile_id': invoice.businessProfileId,
      'payment_id': paymentId,
      'invoice_id': invoice.id,
      if (invoice.customerId != null) 'customer_id': invoice.customerId,
      'receipt_number': receiptNumber,
      'amount': invoice.totalAmount,
      'currency': invoice.currency,
      'payment_method': paymentMethod,
      'payment_date': DateTime.now().toIso8601String().split('T').first,
      'status': 'valid',
      'issued_by': user.id,
    };

    try {
      await client.from('receipts').insert(receiptData);
    } catch (_) {}

    final receipt = Receipt(
      id: receiptId,
      receiptNumber: receiptNumber,
      invoiceId: invoice.id,
      invoiceNumber: invoice.invoiceNumber,
      paymentId: paymentId,
      customerName: invoice.customerName,
      customerId: invoice.customerId,
      customerPhone: invoice.customerPhone,
      customerAddress: invoice.customerAddress,
      items: invoice.items,
      amount: invoice.totalAmount,
      currency: invoice.currency,
      paymentMethod: paymentMethod,
      paymentDate: DateTime.now(),
      status: 'valid',
      businessNameSnapshot: profile?.businessName ?? invoice.businessNameSnapshot,
      businessLogoUrl: profile?.logoUrl ?? invoice.businessLogoUrl,
      createdAt: DateTime.now(),
      userId: user.id,
      businessProfileId: invoice.businessProfileId,
    );

    // Update cached invoices to reflect paid state
    final cached = LocalCacheService.getCachedInvoices();
    final idx = cached.indexWhere((i) => i.id == invoice.id);
    if (idx != -1) {
      final updated = Invoice(
        id: invoice.id,
        invoiceNumber: invoice.invoiceNumber,
        customerName: invoice.customerName,
        customerId: invoice.customerId,
        customerPhone: invoice.customerPhone,
        customerAddress: invoice.customerAddress,
        items: invoice.items,
        subTotal: invoice.subTotal,
        vatEnabled: invoice.vatEnabled,
        vatAmount: invoice.vatAmount,
        totalAmount: invoice.totalAmount,
        amountPaid: invoice.totalAmount,
        balanceDue: 0.0,
        currency: invoice.currency,
        status: 'paid',
        dueDate: invoice.dueDate,
        createdAt: invoice.createdAt,
        bankName: invoice.bankName,
        accountNumber: invoice.accountNumber,
        accountName: invoice.accountName,
        businessNameSnapshot: invoice.businessNameSnapshot,
        businessLogoUrl: invoice.businessLogoUrl,
        notes: invoice.notes,
        editCount: invoice.editCount,
        userId: invoice.userId,
        businessProfileId: invoice.businessProfileId,
      );
      cached[idx] = updated;
      LocalCacheService.saveInvoices(cached);
    }

    return receipt;
  }
}
