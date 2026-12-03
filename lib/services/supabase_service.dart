import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../core/constants.dart';
import '../models/invoice.dart';
import '../models/user_profile.dart';
import '../models/quotation.dart';
import '../models/customer.dart';
import '../models/expense.dart';
import '../models/receipt.dart';
import '../models/workspace_team.dart';
import 'local_cache_service.dart';
import 'workspace_service.dart';
import 'admin_messages_service.dart';
import 'app_refresh_service.dart';

class SupabaseService {
  static final SupabaseClient client = Supabase.instance.client;

  // In-flight deduplication & 2-minute memory cache to protect Supabase egress
  // while staying instantly consistent (all writes invalidate cache immediately,
  // and pull-to-refresh passes forceRefresh: true).
  static const Duration _memoryCacheTtl = Duration(minutes: 2);

  // Explicit column projections & bounded row limits to prevent unbounded
  // Supabase egress growth as business accounts accumulate historical records.
  static const int _invoicesQueryLimit = 250;
  static const int _quotationsQueryLimit = 250;
  static const int _customersQueryLimit = 500;
  static const int _expensesQueryLimit = 300;
  static const int _receiptsQueryLimit = 250;

  static const String _invoiceSelectColumns =
      'id,invoice_number,customer_name,customer_id,customer_phone,customer_address,'
      'items,sub_total,vat_enabled,vat_amount,total,amount_paid,balance_due,'
      'currency,status,due_date,created_at,bank_name_snapshot,account_number_snapshot,'
      'account_name_snapshot,business_name_snapshot,business_logo_url_snapshot,'
      'notes,edit_count,user_id,business_profile_id';

  static const String _quotationSelectColumns =
      'id,quotation_number,customer_name,customer_id,customer_phone,customer_address,'
      'items,sub_total,vat_enabled,vat_amount,total,currency,valid_until,notes,'
      'status,converted_invoice_id,created_at,user_id,business_profile_id';

  static const String _customerSelectColumns =
      'id,business_profile_id,user_id,name,phone,email,address,company_name,notes,created_at';

  static const String _expenseSelectColumns =
      'id,business_profile_id,category,description,amount,currency,expense_date,'
      'payment_method,vendor_name,created_at';

  static const String _receiptSelectColumns =
      'id,business_profile_id,payment_id,invoice_id,customer_id,receipt_number,'
      'amount,currency,payment_method,payment_date,status,issued_by,created_at';
  static String? _cacheOwnerUserId;

  static UserProfile? _memProfile;
  static DateTime? _memProfileAt;
  static Future<UserProfile?>? _inFlightProfile;

  static List<Invoice>? _memInvoices;
  static DateTime? _memInvoicesAt;
  static Future<List<Invoice>>? _inFlightInvoices;

  static List<Quotation>? _memQuotations;
  static DateTime? _memQuotationsAt;
  static Future<List<Quotation>>? _inFlightQuotations;

  static List<Customer>? _memCustomers;
  static DateTime? _memCustomersAt;
  static Future<List<Customer>>? _inFlightCustomers;

  static List<Expense>? _memExpenses;
  static DateTime? _memExpensesAt;
  static Future<List<Expense>>? _inFlightExpenses;

  static List<Receipt>? _memReceipts;
  static DateTime? _memReceiptsAt;
  static Future<List<Receipt>>? _inFlightReceipts;

  static void clearMemoryCache() {
    _cacheOwnerUserId = null;
    _memProfile = null;
    _memProfileAt = null;
    _inFlightProfile = null;
    _memInvoices = null;
    _memInvoicesAt = null;
    _inFlightInvoices = null;
    _memQuotations = null;
    _memQuotationsAt = null;
    _inFlightQuotations = null;
    _memCustomers = null;
    _memCustomersAt = null;
    _inFlightCustomers = null;
    _memExpenses = null;
    _memExpensesAt = null;
    _inFlightExpenses = null;
    _memReceipts = null;
    _memReceiptsAt = null;
    _inFlightReceipts = null;
  }

  static void _invalidateProfileCache() {
    _memProfile = null;
    _memProfileAt = null;
    _inFlightProfile = null;
    AppRefreshService.notifyDataChanged();
  }

  static void _invalidateInvoicesCache() {
    _memInvoices = null;
    _memInvoicesAt = null;
    _inFlightInvoices = null;
    AppRefreshService.notifyDataChanged();
  }

  static void _invalidateQuotationsCache() {
    _memQuotations = null;
    _memQuotationsAt = null;
    _inFlightQuotations = null;
    AppRefreshService.notifyDataChanged();
  }

  static void _invalidateCustomersCache() {
    _memCustomers = null;
    _memCustomersAt = null;
    _inFlightCustomers = null;
    AppRefreshService.notifyDataChanged();
  }

  static void _invalidateExpensesCache() {
    _memExpenses = null;
    _memExpensesAt = null;
    _inFlightExpenses = null;
    AppRefreshService.notifyDataChanged();
  }

  static void _invalidateReceiptsCache() {
    _memReceipts = null;
    _memReceiptsAt = null;
    _inFlightReceipts = null;
    AppRefreshService.notifyDataChanged();
  }

  static void _ensureMemoryCacheOwner(String userId) {
    if (_cacheOwnerUserId != userId) {
      clearMemoryCache();
      _cacheOwnerUserId = userId;
    }
  }

  static bool _isFresh(DateTime? ts) =>
      ts != null && DateTime.now().difference(ts) < _memoryCacheTtl;

  // -------------------------------------------------------------
  // AUTHENTICATION
  // -------------------------------------------------------------

  static User? get currentUser => client.auth.currentUser;
  static bool get isAuthenticated => currentUser != null;

  static Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    clearMemoryCache();
    WorkspaceService.clearMemoryCache();
    AdminMessagesService.clearMemoryCache();
    await LocalCacheService.clearAll();
    return await client.auth.signInWithPassword(
      email: email,
      password: password,
    );
  }

  static Future<AuthResponse> signUp({
    required String email,
    required String password,
  }) async {
    clearMemoryCache();
    WorkspaceService.clearMemoryCache();
    AdminMessagesService.clearMemoryCache();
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
    clearMemoryCache();
    WorkspaceService.clearMemoryCache();
    AdminMessagesService.clearMemoryCache();
    await LocalCacheService.clearAll();
    await client.auth.signOut();
    WorkspaceService.notifyWorkspaceChanged();
  }

  // -------------------------------------------------------------
  // USER PROFILE & BUSINESS RESOLUTION
  // -------------------------------------------------------------

  static Future<UserProfile?> getUserProfile({bool forceRefresh = false}) async {
    final user = currentUser;
    if (user == null) {
      clearMemoryCache();
      return null;
    }

    _ensureMemoryCacheOwner(user.id);
    if (!forceRefresh && _memProfile != null && _isFresh(_memProfileAt)) {
      return _memProfile;
    }
    if (!forceRefresh && _inFlightProfile != null) {
      return _inFlightProfile!;
    }

    final future = _fetchUserProfileFromNetwork(user);
    _inFlightProfile = future;
    try {
      final profile = await future;
      if (currentUser?.id == user.id && profile != null) {
        _memProfile = profile;
        _memProfileAt = DateTime.now();
      }
      return profile;
    } finally {
      if (identical(_inFlightProfile, future)) {
        _inFlightProfile = null;
      }
    }
  }

  static Future<UserProfile?> _fetchUserProfileFromNetwork(User user) async {

    try {
      final userRes = await client
          .from('users')
          .select('*')
          .eq('id', user.id)
          .maybeSingle();

      if (userRes == null) return null;

      final now = DateTime.now();
      final userEmail = user.email?.trim().toLowerCase();

      // 1. Resolve active business profile (filtering out soft-deleted profiles)
      Map<String, dynamic>? bizRes;
      final bizId = userRes['active_business_profile_id']?.toString();
      if (bizId != null && bizId.isNotEmpty) {
        bizRes = await client
            .from('business_profiles')
            .select('*')
            .eq('id', bizId)
            .isFilter('deleted_at', null)
            .maybeSingle();
      }

      // 2. If not set, prefer any owned Business Workspace that has an active business_subscriptions row
      if (bizRes == null) {
        try {
          final ownedSub = await client
              .from('business_subscriptions')
              .select('business_profile_id, status, end_at, grace_period_ends_at')
              .eq('owner_user_id', user.id)
              .inFilter('status', ['active', 'in_grace_period'])
              .order('end_at', ascending: false)
              .limit(1)
              .maybeSingle();
          final subBizId = ownedSub?['business_profile_id']?.toString();
          if (subBizId != null && subBizId.isNotEmpty) {
            bizRes = await client
                .from('business_profiles')
                .select('*')
                .eq('id', subBizId)
                .isFilter('deleted_at', null)
                .maybeSingle();
          }
        } catch (_) {}
      }

      // 3. Fallback: active team workspace membership
      if (bizRes == null) {
        try {
          final memberRow = await client
              .from('business_members')
              .select('business_profile_id')
              .eq('user_id', user.id)
              .eq('status', 'active')
              .limit(1)
              .maybeSingle();
          final memberBizId = memberRow?['business_profile_id']?.toString();
          if (memberBizId != null && memberBizId.isNotEmpty) {
            bizRes = await client
                .from('business_profiles')
                .select('*')
                .eq('id', memberBizId)
                .isFilter('deleted_at', null)
                .maybeSingle();
          }
        } catch (_) {}
      }

      // 4. Fallback: newest owned business profile
      if (bizRes == null) {
        final owned = await client
            .from('business_profiles')
            .select('*')
            .eq('user_id', user.id)
            .isFilter('deleted_at', null)
            .order('created_at', ascending: false)
            .limit(1);
        if (owned.isNotEmpty) {
          bizRes = owned.first;
        }
      }

      final normalizedUserRes = Map<String, dynamic>.from(userRes);
      if (bizRes != null && normalizedUserRes['active_business_profile_id'] != bizRes['id']) {
        normalizedUserRes['active_business_profile_id'] = bizRes['id'];
      }

      final effectiveBizId = normalizedUserRes['active_business_profile_id']?.toString();

      // Determine owner vs invited team member accurately (matching WorkspaceService & Web)
      final bpOwnerId = bizRes?['user_id']?.toString();
      final bpEmail = bizRes?['email']?.toString().trim().toLowerCase();
      final bool isOwnerOfBiz = bizRes != null &&
          (bpOwnerId == user.id || (userEmail != null && bpEmail == userEmail));

      bool hasActiveBizWorkspace = false;
      bool hasActiveProSubscription = false;
      bool hasExpiredPaidPlan = false;
      String? activePlanId;
      DateTime? planEndsAt;
      String? workspaceRole = isOwnerOfBiz ? 'owner' : null;
      int activeTeamMemberCount = 0;

      // 5, 6 & 7. Run membership, business_subscriptions, and personal subscriptions IN PARALLEL
      // (cuts profile load latency by ~65% on mobile networks)
      final entitlementResults = await Future.wait<List<dynamic>>([
        (effectiveBizId != null && effectiveBizId.isNotEmpty)
            ? client
                .from('business_members')
                .select('user_id, role, status')
                .eq('business_profile_id', effectiveBizId)
                .eq('status', 'active')
                .then<List<dynamic>>((rows) => rows as List<dynamic>)
                .catchError((_) => <dynamic>[])
            : Future.value(<dynamic>[]),
        (() {
          var bizSubQuery = client
              .from('business_subscriptions')
              .select('id, status, plan_id, end_at, grace_period_ends_at, business_profile_id, owner_user_id');
          if (effectiveBizId != null && effectiveBizId.isNotEmpty) {
            bizSubQuery = bizSubQuery.or(
              'business_profile_id.eq.$effectiveBizId,owner_user_id.eq.${user.id}',
            );
          } else {
            bizSubQuery = bizSubQuery.eq('owner_user_id', user.id);
          }
          return bizSubQuery
              .order('end_at', ascending: false)
              .limit(5)
              .then<List<dynamic>>((rows) => rows as List<dynamic>)
              .catchError((_) => <dynamic>[]);
        })(),
        client
            .from('subscriptions')
            .select('id, plan, status, end_at')
            .eq('user_id', user.id)
            .order('end_at', ascending: false)
            .limit(5)
            .then<List<dynamic>>((rows) => rows as List<dynamic>)
            .catchError((_) => <dynamic>[]),
      ]);

      final members = entitlementResults[0];
      final bizSubs = entitlementResults[1];
      final subs = entitlementResults[2];

      for (final m in members) {
        final uid = m['user_id']?.toString();
        final mRole = (m['role']?.toString() ?? 'staff').toLowerCase();
        if (mRole != 'owner') {
          activeTeamMemberCount++;
        }
        if (uid == user.id) {
          workspaceRole = (mRole == 'owner' || isOwnerOfBiz) ? 'owner' : mRole;
        }
      }
      if (!isOwnerOfBiz && workspaceRole != null && workspaceRole != 'owner') {
        hasActiveBizWorkspace = true;
      }

      for (final sub in bizSubs) {
        final status = (sub['status']?.toString() ?? '').toLowerCase();
        final endAt = sub['end_at'] != null ? DateTime.tryParse(sub['end_at'].toString()) : null;
        final graceEnd = sub['grace_period_ends_at'] != null
            ? DateTime.tryParse(sub['grace_period_ends_at'].toString())
            : null;

        final isStatusActive = status == 'active' || status == 'in_grace_period';
        final isNotExpired = endAt == null ||
            endAt.isAfter(now) ||
            (status == 'in_grace_period' && graceEnd != null && graceEnd.isAfter(now));

        if (isStatusActive && isNotExpired) {
          hasActiveBizWorkspace = true;
          activePlanId ??= sub['plan_id']?.toString() ?? 'business_workspace';
          if (endAt != null && (planEndsAt == null || endAt.isAfter(planEndsAt))) {
            planEndsAt = endAt;
          }
          break;
        } else if (status == 'expired' || (endAt != null && !endAt.isAfter(now))) {
          hasExpiredPaidPlan = true;
        }
      }

      for (final sub in subs) {
        final status = (sub['status']?.toString() ?? '').toLowerCase();
        final endAt = sub['end_at'] != null ? DateTime.tryParse(sub['end_at'].toString()) : null;
        if (status == 'active' && (endAt == null || endAt.isAfter(now))) {
          hasActiveProSubscription = true;
          activePlanId ??= sub['plan']?.toString() ?? 'pro_monthly';
          if (endAt != null && (planEndsAt == null || endAt.isAfter(planEndsAt))) {
            planEndsAt = endAt;
          }
          break;
        } else if (status == 'expired' || (endAt != null && !endAt.isAfter(now))) {
          hasExpiredPaidPlan = true;
        }
      }

      final profile = UserProfile.fromMap(
        normalizedUserRes,
        bizRes,
        hasActiveBizWorkspace,
        hasActiveProSubscription,
        hasExpiredPaidPlan,
        activePlanId,
        planEndsAt,
        workspaceRole,
        activeTeamMemberCount,
      );
      LocalCacheService.saveUserProfile(profile);
      return profile;
    } catch (e) {
      return LocalCacheService.getCachedUserProfile(expectedUserId: user.id);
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
      'updated_at': DateTime.now().toIso8601String(),
    };

    if (logoUrl != null && logoUrl.trim().isNotEmpty) {
      data['logo_url'] = logoUrl.trim();
    }

    if (bizId != null) {
      // Never overwrite user_id on existing business profiles (preserves owner when Admin edits settings)
      await client.from('business_profiles').update(data).eq('id', bizId);
    } else {
      data['id'] = const Uuid().v4();
      data['user_id'] = user.id;
      data['created_at'] = DateTime.now().toIso8601String();
      final newBiz = await client.from('business_profiles').insert(data).select().single();
      await client.from('users').update({
        'active_business_profile_id': newBiz['id'],
      }).eq('id', user.id);
    }
    WorkspaceService.notifyWorkspaceChanged();
  }

  // -------------------------------------------------------------
  // INVOICE NUMBER GENERATION
  // -------------------------------------------------------------

  static Future<String> getNextInvoiceNumber(String? businessProfileId) async {
    final currentYear = DateTime.now().year;
    final prefix = 'INV-$currentYear-';

    try {
      var query = client
          .from('invoices')
          .select('invoice_number')
          .isFilter('deleted_at', null)
          .like('invoice_number', '$prefix%');

      if (businessProfileId != null) {
        query = query.eq('business_profile_id', businessProfileId);
      } else if (currentUser != null) {
        query = query.eq('user_id', currentUser!.id);
      }

      // Fetch only the latest 10 matching invoice numbers instead of the entire table
      final res = await query.order('created_at', ascending: false).limit(10);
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

  static Future<List<Invoice>> getInvoices({bool forceRefresh = false}) async {
    final user = currentUser;
    if (user == null) return LocalCacheService.getCachedInvoices();

    _ensureMemoryCacheOwner(user.id);
    if (!forceRefresh && _memInvoices != null && _isFresh(_memInvoicesAt)) {
      return _memInvoices!;
    }
    if (!forceRefresh && _inFlightInvoices != null) {
      return _inFlightInvoices!;
    }

    final future = _fetchInvoicesFromNetwork(user, forceRefresh: forceRefresh);
    _inFlightInvoices = future;
    try {
      final result = await future;
      if (currentUser?.id == user.id) {
        _memInvoices = result;
        _memInvoicesAt = DateTime.now();
      }
      return result;
    } finally {
      if (identical(_inFlightInvoices, future)) {
        _inFlightInvoices = null;
      }
    }
  }

  static Future<List<Invoice>> _fetchInvoicesFromNetwork(
    User user, {
    bool forceRefresh = false,
  }) async {
    try {
      final ws = await WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh);

      Future<dynamic> runQuery(String columns) {
        var query = client
            .from('invoices')
            .select(columns)
            .isFilter('deleted_at', null);

        if (ws != null && ws.id.isNotEmpty) {
          if (ws.isOwner) {
            // Match Web `invoices.service.js`: include workspace invoices OR owner-created invoices
            query = query.or('business_profile_id.eq.${ws.id},user_id.eq.${user.id}');
          } else {
            query = query.eq('business_profile_id', ws.id);
            if (!ws.canViewAllInvoices) {
              query = query.or('user_id.eq.${user.id},created_by.eq.${user.id}');
            }
          }
        } else {
          query = query.eq('user_id', user.id);
        }

        return query
            .order('created_at', ascending: false)
            .limit(_invoicesQueryLimit);
      }

      dynamic res;
      try {
        res = await runQuery(_invoiceSelectColumns);
      } catch (_) {
        // Resilient fallback if an older DB schema lacks one of the explicit columns
        res = await runQuery('*');
      }

      final invoices = (res as List)
          .whereType<Map>()
          .map((row) => Invoice.fromMap(Map<String, dynamic>.from(row)))
          .toList();
      await _hydrateInvoicesPrivateCosts(invoices, ws);
      LocalCacheService.saveInvoices(invoices);
      return invoices;
    } catch (e) {
      return LocalCacheService.getCachedInvoices();
    }
  }

  // -------------------------------------------------------------
  // PRIVATE INVOICE ITEM COSTS (SYNCED WITH WEB `invoice_item_costs`)
  // -------------------------------------------------------------

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static String _ensureUuid(String? existing) {
    if (existing != null && _uuidPattern.hasMatch(existing.trim())) {
      return existing.trim();
    }
    return const Uuid().v4();
  }

  static double? _parseCostValue(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw.toString());
  }

  /// Pure merger that attaches rows from `invoice_item_costs` onto in-memory
  /// `Invoice.items` (matching by `item_id` first, then normalized `item_description`,
  /// then positional order for Web-created invoices whose JSON items lack `id`).
  static void mergeItemCostsIntoInvoices(
    List<Invoice> invoices,
    List<Map<String, dynamic>> costRows,
  ) {
    if (invoices.isEmpty || costRows.isEmpty) return;

    final byInvoice = <String, List<Map<String, dynamic>>>{};
    for (final row in costRows) {
      final invId = row['invoice_id']?.toString();
      if (invId == null || invId.isEmpty) continue;
      byInvoice.putIfAbsent(invId, () => <Map<String, dynamic>>[]).add(row);
    }

    for (final inv in invoices) {
      final rows = byInvoice[inv.id];
      if (rows == null || rows.isEmpty) continue;

      final used = List<bool>.filled(rows.length, false);

      // 1. Match by explicit item_id first
      for (final item in inv.items) {
        final itemId = item.id;
        if (itemId == null || itemId.isEmpty) continue;
        for (int r = 0; r < rows.length; r++) {
          if (used[r]) continue;
          if (rows[r]['item_id']?.toString() == itemId) {
            final uCost = _parseCostValue(rows[r]['unit_cost']);
            if (uCost != null && uCost > 0) {
              item.costPrice = uCost;
            }
            used[r] = true;
            break;
          }
        }
      }

      // 2. Match remaining items by normalized description (Web saves costs by description/random UUID)
      for (final item in inv.items) {
        if ((item.costPrice ?? 0) > 0) continue;
        final desc = item.description.trim().toLowerCase();
        if (desc.isEmpty) continue;
        for (int r = 0; r < rows.length; r++) {
          if (used[r]) continue;
          final rowDesc = (rows[r]['item_description']?.toString() ?? '').trim().toLowerCase();
          if (rowDesc == desc) {
            final uCost = _parseCostValue(rows[r]['unit_cost']);
            if (uCost != null && uCost > 0) {
              item.costPrice = uCost;
            }
            used[r] = true;
            break;
          }
        }
      }

      // 3. Positional fallback if same line count & unmatched cost row remains
      if (rows.length == inv.items.length) {
        for (int i = 0; i < inv.items.length; i++) {
          if ((inv.items[i].costPrice ?? 0) > 0 || used[i]) continue;
          final uCost = _parseCostValue(rows[i]['unit_cost']);
          if (uCost != null && uCost > 0) {
            inv.items[i].costPrice = uCost;
          }
          used[i] = true;
        }
      }
    }
  }

  /// Strips private `costPrice` values from in-memory invoices for restricted staff roles.
  static void stripPrivateCostsFromInvoices(List<Invoice> invoices) {
    for (final inv in invoices) {
      for (final item in inv.items) {
        item.costPrice = null;
      }
    }
  }

  static Future<void> _hydrateInvoicesPrivateCosts(
    List<Invoice> invoices,
    WorkspaceSummary? ws,
  ) async {
    if (invoices.isEmpty) return;

    // Restricted team roles (Sales / Staff / Viewer) must never see private unit costs
    if (ws != null && !ws.canViewCostsAndProfit) {
      stripPrivateCostsFromInvoices(invoices);
      return;
    }

    try {
      final invIds = invoices.map((i) => i.id).toList();
      final res = await client
          .from('invoice_item_costs')
          .select('invoice_id, item_id, item_description, unit_cost, quantity')
          .inFilter('invoice_id', invIds)
          .order('created_at', ascending: true);

      final rows = (res as List)
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      mergeItemCostsIntoInvoices(invoices, rows);
    } catch (_) {
      // If table is inaccessible via RLS or offline, retain any legacy item cost_price safely
    }
  }

  /// Loads private unit costs for a single invoice from `invoice_item_costs` and merges them in.
  static Future<Invoice> hydrateSingleInvoiceCosts(Invoice invoice) async {
    final ws = await WorkspaceService.getActiveWorkspace().catchError((_) => null);
    final clonedItems = invoice.items
        .map((i) => InvoiceItem(
              id: i.id,
              description: i.description,
              quantity: i.quantity,
              unitPrice: i.unitPrice,
              costPrice: i.costPrice,
            ))
        .toList();

    final copy = Invoice(
      id: invoice.id,
      invoiceNumber: invoice.invoiceNumber,
      customerName: invoice.customerName,
      customerId: invoice.customerId,
      customerPhone: invoice.customerPhone,
      customerAddress: invoice.customerAddress,
      items: clonedItems,
      subTotal: invoice.subTotal,
      vatEnabled: invoice.vatEnabled,
      vatAmount: invoice.vatAmount,
      totalAmount: invoice.totalAmount,
      amountPaid: invoice.amountPaid,
      balanceDue: invoice.balanceDue,
      currency: invoice.currency,
      status: invoice.status,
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

    await _hydrateInvoicesPrivateCosts([copy], ws);
    return copy;
  }

  /// Persists private per-unit costs into `invoice_item_costs` (matching Web `costs.service.js`).
  /// Restricted staff roles without `canViewCostsAndProfit` are skipped so they never overwrite owner costs.
  static Future<void> saveInvoiceItemCosts({
    required String? businessProfileId,
    required String invoiceId,
    required List<InvoiceItem> items,
  }) async {
    final user = currentUser;
    if (user == null || businessProfileId == null || businessProfileId.isEmpty) return;

    final ws = await WorkspaceService.getActiveWorkspace().catchError((_) => null);
    if (ws != null && !ws.canViewCostsAndProfit) return;

    final costPayloads = <Map<String, dynamic>>[];
    for (final item in items) {
      final uCost = item.costPrice;
      if (uCost == null || uCost <= 0) continue;
      final itemUuid = _ensureUuid(item.id);
      item.id = itemUuid;
      costPayloads.add({
        'business_profile_id': businessProfileId,
        'invoice_id': invoiceId,
        'item_id': itemUuid,
        'item_description': item.description,
        'unit_cost': uCost,
        'unit_price': item.unitPrice,
        'quantity': item.quantity,
        'has_cost_provided': true,
        'created_by': user.id,
      });
    }

    try {
      // Remove prior entries for this invoice before inserting updated rows (matches Web)
      await client.from('invoice_item_costs').delete().eq('invoice_id', invoiceId);
      if (costPayloads.isNotEmpty) {
        await client.from('invoice_item_costs').insert(costPayloads);
      }
    } catch (_) {
      // Graceful fallback if RLS restricts or offline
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

    // Enforce workspace role permission for invited staff (e.g. Viewer cannot create invoices)
    if (profile.isInvitedTeamMember) {
      final ws = await WorkspaceService.getActiveWorkspace();
      if (ws != null && !ws.canCreateInvoice) {
        throw Exception('Your workspace role (${ws.displayRole}) does not have permission to create invoices.');
      }
    }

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

    // Ensure every item has a stable UUID matching `invoice_item_costs.item_id`
    final ws = await WorkspaceService.getActiveWorkspace().catchError((_) => null);
    final canSaveCosts = ws == null || ws.canViewCostsAndProfit;
    final normalizedItems = items
        .map((i) => InvoiceItem(
              id: _ensureUuid(i.id),
              description: i.description,
              quantity: i.quantity,
              unitPrice: i.unitPrice,
              costPrice: canSaveCosts && (i.costPrice ?? 0) > 0 ? i.costPrice : null,
            ))
        .toList();

    final invoice = Invoice(
      id: invoiceId,
      invoiceNumber: invoiceNumber,
      customerName: customerName,
      customerId: customerId,
      customerPhone: customerPhone,
      customerAddress: customerAddress,
      items: normalizedItems,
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
    // Strip private unit costs from the public `invoices.items` JSON column (matches Web security)
    map['items'] = normalizedItems.map((i) => i.toPublicMap()).toList();
    map['created_by'] = user.id;
    if (quotationId != null) {
      map['quotation_id'] = quotationId;
    }

    await client.from('invoices').insert(map);

    // Save private unit costs to privileged `invoice_item_costs` table (visible on both Web & Mobile)
    if (canSaveCosts && normalizedItems.any((i) => (i.costPrice ?? 0) > 0)) {
      await saveInvoiceItemCosts(
        businessProfileId: profile.activeBusinessProfileId,
        invoiceId: invoice.id,
        items: normalizedItems,
      );
    }

    // Save to local cache immediately
    final cachedInvs = LocalCacheService.getCachedInvoices();
    cachedInvs.removeWhere((i) => i.id == invoice.id);
    cachedInvs.insert(0, invoice);
    LocalCacheService.saveInvoices(cachedInvs);
    _invalidateInvoicesCache();
    _invalidateProfileCache();

    // Log workspace staff activity (non-blocking, visible on both Mobile & Web)
    WorkspaceService.logWorkspaceActivity(
      businessProfileId: profile.activeBusinessProfileId,
      action: 'create_invoice',
      entityType: 'invoice',
      entityId: invoice.id,
      details: {
        'document_number': invoice.invoiceNumber,
        'invoice_number': invoice.invoiceNumber,
        'customer_name': invoice.customerName,
        'amount': invoice.totalAmount,
        'currency': invoice.currency,
      },
    );

    // Consume paid unit ONLY if the database trigger did not already deduct it
    if (profile.unitsPurchasedTotal > 0 && profile.paymentUnits > 0 && !profile.isUnlimited) {
      try {
        final postUser = await client
            .from('users')
            .select('payment_units')
            .eq('id', user.id)
            .maybeSingle();
        final postUnits = (postUser?['payment_units'] is num)
            ? (postUser!['payment_units'] as num).toInt()
            : profile.paymentUnits;
        if (postUnits >= profile.paymentUnits) {
          try {
            await client.rpc('decrement_payment_units', params: {'user_id_param': user.id});
          } catch (_) {
            await client.from('users').update({
              'payment_units': profile.paymentUnits - 1,
            }).eq('id', user.id);
          }
        }
      } catch (_) {}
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
    _invalidateInvoicesCache();
    _invalidateReceiptsCache();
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
    _invalidateInvoicesCache();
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

    final ws = await WorkspaceService.getActiveWorkspace().catchError((_) => null);
    final canSaveCosts = ws == null || ws.canViewCostsAndProfit;
    final normalizedItems = items
        .map((i) => InvoiceItem(
              id: _ensureUuid(i.id),
              description: i.description,
              quantity: i.quantity,
              unitPrice: i.unitPrice,
              costPrice: canSaveCosts && (i.costPrice ?? 0) > 0 ? i.costPrice : null,
            ))
        .toList();

    final updateData = <String, dynamic>{
      'customer_name': customerName,
      'customer_id': ?customerId,
      'customer_phone': customerPhone,
      'customer_address': customerAddress,
      // Never write private unit costs into the public `invoices.items` JSON column
      'items': normalizedItems.map((i) => i.toPublicMap()).toList(),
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

    // Sync updated private unit costs into `invoice_item_costs` & keep in-memory copy hydrated
    final bizId = updatedInvoice.businessProfileId ?? ws?.id ?? (await getUserProfile())?.activeBusinessProfileId;
    if (canSaveCosts) {
      await saveInvoiceItemCosts(
        businessProfileId: bizId,
        invoiceId: invoiceId,
        items: normalizedItems,
      );
      for (int i = 0; i < updatedInvoice.items.length && i < normalizedItems.length; i++) {
        updatedInvoice.items[i].id = normalizedItems[i].id;
        updatedInvoice.items[i].costPrice = normalizedItems[i].costPrice;
      }
    } else {
      stripPrivateCostsFromInvoices([updatedInvoice]);
    }

    // Update local cache
    final cachedInvs = LocalCacheService.getCachedInvoices();
    final idx = cachedInvs.indexWhere((i) => i.id == invoiceId);
    if (idx != -1) {
      cachedInvs[idx] = updatedInvoice;
    } else {
      cachedInvs.insert(0, updatedInvoice);
    }
    LocalCacheService.saveInvoices(cachedInvs);
    _invalidateInvoicesCache();

    return updatedInvoice;
  }

  static Future<void> deleteInvoice(String invoiceId) async {
    await client
        .from('invoices')
        .update({'deleted_at': DateTime.now().toIso8601String()})
        .eq('id', invoiceId);

    final cachedInvs = LocalCacheService.getCachedInvoices();
    cachedInvs.removeWhere((i) => i.id == invoiceId);
    LocalCacheService.saveInvoices(cachedInvs);
    _invalidateInvoicesCache();
    _invalidateReceiptsCache();
  }

  // -------------------------------------------------------------
  // QUOTATIONS / ESTIMATES CRUD
  // -------------------------------------------------------------

  static Future<String> getNextQuotationNumber(String? businessProfileId) async {
    final currentYear = DateTime.now().year;
    final prefix = 'QT-$currentYear-';

    try {
      var query = client
          .from('quotations')
          .select('quotation_number')
          .isFilter('deleted_at', null)
          .like('quotation_number', '$prefix%');

      if (businessProfileId != null) {
        query = query.eq('business_profile_id', businessProfileId);
      } else if (currentUser != null) {
        query = query.eq('user_id', currentUser!.id);
      }

      // Fetch only the latest 10 matching quotation numbers instead of the entire table
      final res = await query.order('created_at', ascending: false).limit(10);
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

  static Future<List<Quotation>> getQuotations({bool forceRefresh = false}) async {
    final user = currentUser;
    if (user == null) return LocalCacheService.getCachedQuotations();

    _ensureMemoryCacheOwner(user.id);
    if (!forceRefresh && _memQuotations != null && _isFresh(_memQuotationsAt)) {
      return _memQuotations!;
    }
    if (!forceRefresh && _inFlightQuotations != null) {
      return _inFlightQuotations!;
    }

    final future = _fetchQuotationsFromNetwork(user, forceRefresh: forceRefresh);
    _inFlightQuotations = future;
    try {
      final result = await future;
      if (currentUser?.id == user.id) {
        _memQuotations = result;
        _memQuotationsAt = DateTime.now();
      }
      return result;
    } finally {
      if (identical(_inFlightQuotations, future)) {
        _inFlightQuotations = null;
      }
    }
  }

  static Future<List<Quotation>> _fetchQuotationsFromNetwork(
    User user, {
    bool forceRefresh = false,
  }) async {
    try {
      final ws = await WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh);

      Future<dynamic> runQuery(String columns) {
        var query = client
            .from('quotations')
            .select(columns)
            .isFilter('deleted_at', null);

        if (ws != null && ws.id.isNotEmpty) {
          if (ws.isOwner) {
            // Match Web: include workspace quotations OR owner-created quotations
            query = query.or('business_profile_id.eq.${ws.id},user_id.eq.${user.id}');
          } else {
            query = query.eq('business_profile_id', ws.id);
            if (!ws.canViewAllQuotations) {
              query = query.or('user_id.eq.${user.id},created_by.eq.${user.id}');
            }
          }
        } else {
          query = query.eq('user_id', user.id);
        }

        return query
            .order('created_at', ascending: false)
            .limit(_quotationsQueryLimit);
      }

      dynamic res;
      try {
        res = await runQuery(_quotationSelectColumns);
      } catch (_) {
        res = await runQuery('*');
      }

      final quotes = (res as List)
          .whereType<Map>()
          .map((row) => Quotation.fromMap(Map<String, dynamic>.from(row)))
          .toList();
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

    final qMap = quotation.toMap();
    qMap['created_by'] = user.id;
    await client.from('quotations').insert(qMap);

    // Save to local cache immediately
    final cachedQuotes = LocalCacheService.getCachedQuotations();
    cachedQuotes.removeWhere((q) => q.id == quotation.id);
    cachedQuotes.insert(0, quotation);
    LocalCacheService.saveQuotations(cachedQuotes);
    _invalidateQuotationsCache();

    WorkspaceService.logWorkspaceActivity(
      businessProfileId: profile?.activeBusinessProfileId,
      action: 'create_quotation',
      entityType: 'quotation',
      entityId: quotation.id,
      details: {
        'document_number': quotation.quotationNumber,
        'quotation_number': quotation.quotationNumber,
        'customer_name': quotation.customerName,
        'amount': quotation.totalAmount,
        'currency': quotation.currency,
      },
    );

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
    _invalidateQuotationsCache();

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
    _invalidateQuotationsCache();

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
    _invalidateQuotationsCache();
  }

  static Future<void> deleteQuotation(String quotationId) async {
    await client
        .from('quotations')
        .update({'deleted_at': DateTime.now().toIso8601String()})
        .eq('id', quotationId);

    final cachedQuotes = LocalCacheService.getCachedQuotations();
    cachedQuotes.removeWhere((q) => q.id == quotationId);
    LocalCacheService.saveQuotations(cachedQuotes);
    _invalidateQuotationsCache();
  }

  // -------------------------------------------------------------
  // CUSTOMERS CRM CRUD
  // -------------------------------------------------------------

  static Future<List<Customer>> getCustomers({bool forceRefresh = false}) async {
    final user = currentUser;
    if (user == null) return LocalCacheService.getCachedCustomers();

    _ensureMemoryCacheOwner(user.id);
    if (!forceRefresh && _memCustomers != null && _isFresh(_memCustomersAt)) {
      return _memCustomers!;
    }
    if (!forceRefresh && _inFlightCustomers != null) {
      return _inFlightCustomers!;
    }

    final future = _fetchCustomersFromNetwork(user, forceRefresh: forceRefresh);
    _inFlightCustomers = future;
    try {
      final result = await future;
      if (currentUser?.id == user.id) {
        _memCustomers = result;
        _memCustomersAt = DateTime.now();
      }
      return result;
    } finally {
      if (identical(_inFlightCustomers, future)) {
        _inFlightCustomers = null;
      }
    }
  }

  static Future<List<Customer>> _fetchCustomersFromNetwork(
    User user, {
    bool forceRefresh = false,
  }) async {
    try {
      final ws = await WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh);

      Future<dynamic> runQuery(String columns) {
        var query = client
            .from('customers')
            .select(columns)
            .isFilter('deleted_at', null);

        if (ws != null && ws.id.isNotEmpty) {
          if (ws.isOwner) {
            query = query.or('business_profile_id.eq.${ws.id},user_id.eq.${user.id}');
          } else {
            query = query.eq('business_profile_id', ws.id);
          }
        } else {
          query = query.eq('user_id', user.id);
        }

        return query
            .order('name', ascending: true)
            .limit(_customersQueryLimit);
      }

      dynamic res;
      try {
        res = await runQuery(_customerSelectColumns);
      } catch (_) {
        res = await runQuery('*');
      }

      final custs = (res as List)
          .whereType<Map>()
          .map((row) => Customer.fromMap(Map<String, dynamic>.from(row)))
          .toList();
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
    _invalidateCustomersCache();
    WorkspaceService.logWorkspaceActivity(
      businessProfileId: profile?.activeBusinessProfileId,
      action: 'create_customer',
      entityType: 'customer',
      entityId: customer.id,
      details: {
        'customer_name': customer.name,
        if (customer.companyName != null) 'company_name': customer.companyName,
      },
    );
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
    _invalidateCustomersCache();
  }

  static Future<void> deleteCustomer(String customerId) async {
    await client
        .from('customers')
        .update({'deleted_at': DateTime.now().toIso8601String()})
        .eq('id', customerId);
    final cached = LocalCacheService.getCachedCustomers();
    cached.removeWhere((c) => c.id == customerId);
    LocalCacheService.saveCustomers(cached);
    _invalidateCustomersCache();
  }

  // -------------------------------------------------------------
  // EXPENSES CRUD
  // -------------------------------------------------------------

  static Future<List<Expense>> getExpenses({bool forceRefresh = false}) async {
    final user = currentUser;
    if (user == null) return LocalCacheService.getCachedExpenses();

    _ensureMemoryCacheOwner(user.id);
    if (!forceRefresh && _memExpenses != null && _isFresh(_memExpensesAt)) {
      return _memExpenses!;
    }
    if (!forceRefresh && _inFlightExpenses != null) {
      return _inFlightExpenses!;
    }

    final future = _fetchExpensesFromNetwork(user, forceRefresh: forceRefresh);
    _inFlightExpenses = future;
    try {
      final result = await future;
      if (currentUser?.id == user.id) {
        _memExpenses = result;
        _memExpensesAt = DateTime.now();
      }
      return result;
    } finally {
      if (identical(_inFlightExpenses, future)) {
        _inFlightExpenses = null;
      }
    }
  }

  static Future<List<Expense>> _fetchExpensesFromNetwork(
    User user, {
    bool forceRefresh = false,
  }) async {
    try {
      final ws = await WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh);

      Future<dynamic> runQuery(String columns) {
        var query = client
            .from('expenses')
            .select(columns)
            .isFilter('deleted_at', null);

        if (ws != null && ws.id.isNotEmpty) {
          if (ws.isOwner) {
            query = query.or('business_profile_id.eq.${ws.id},created_by.eq.${user.id}');
          } else {
            query = query.eq('business_profile_id', ws.id);
          }
        } else {
          query = query.eq('created_by', user.id);
        }

        return query
            .order('expense_date', ascending: false)
            .limit(_expensesQueryLimit);
      }

      dynamic res;
      try {
        res = await runQuery(_expenseSelectColumns);
      } catch (_) {
        res = await runQuery('*');
      }

      final exps = (res as List)
          .whereType<Map>()
          .map((row) => Expense.fromMap(Map<String, dynamic>.from(row)))
          .toList();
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
    _invalidateExpensesCache();
    WorkspaceService.logWorkspaceActivity(
      businessProfileId: profile?.activeBusinessProfileId,
      action: 'create_expense',
      entityType: 'expense',
      entityId: expense.id,
      details: {
        'description': expense.description,
        'category': expense.category,
        'amount': expense.amount,
      },
    );
    return expense;
  }

  static Future<void> deleteExpense(String expenseId) async {
    await client
        .from('expenses')
        .update({'deleted_at': DateTime.now().toIso8601String()})
        .eq('id', expenseId);
    final cached = LocalCacheService.getCachedExpenses();
    cached.removeWhere((e) => e.id == expenseId);
    LocalCacheService.saveExpenses(cached);
    _invalidateExpensesCache();
  }

  // -------------------------------------------------------------
  // RECEIPTS & PAYMENT RECORDING
  // -------------------------------------------------------------

  static Future<List<Receipt>> getReceipts({bool forceRefresh = false}) async {
    final user = currentUser;
    if (user == null) return LocalCacheService.getCachedReceipts();

    _ensureMemoryCacheOwner(user.id);
    if (!forceRefresh && _memReceipts != null && _isFresh(_memReceiptsAt)) {
      return _memReceipts!;
    }
    if (!forceRefresh && _inFlightReceipts != null) {
      return _inFlightReceipts!;
    }

    final future = _fetchReceiptsFromNetwork(user, forceRefresh: forceRefresh);
    _inFlightReceipts = future;
    try {
      final result = await future;
      if (currentUser?.id == user.id) {
        _memReceipts = result;
        _memReceiptsAt = DateTime.now();
      }
      return result;
    } finally {
      if (identical(_inFlightReceipts, future)) {
        _inFlightReceipts = null;
      }
    }
  }

  static Future<List<Receipt>> _fetchReceiptsFromNetwork(
    User user, {
    bool forceRefresh = false,
  }) async {
    try {
      final results = await Future.wait<dynamic>([
        WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh).catchError((_) => null),
        getInvoices(forceRefresh: forceRefresh),
      ]);
      final ws = results[0] as WorkspaceSummary?;
      final invoices = results[1] as List<Invoice>;
      final invoiceById = <String, Invoice>{
        for (final inv in invoices) inv.id: inv,
      };

      List<Map<String, dynamic>> rawReceiptRows = [];
      try {
        Future<dynamic> runQuery(String columns) {
          var query = client
              .from('receipts')
              .select(columns)
              .eq('status', 'valid');

          if (ws != null && ws.id.isNotEmpty) {
            if (ws.isOwner) {
              query = query.or('business_profile_id.eq.${ws.id},issued_by.eq.${user.id}');
            } else {
              query = query.eq('business_profile_id', ws.id);
            }
          } else {
            query = query.eq('issued_by', user.id);
          }

          return query
              .order('created_at', ascending: false)
              .limit(_receiptsQueryLimit);
        }

        dynamic res;
        try {
          res = await runQuery(_receiptSelectColumns);
        } catch (_) {
          res = await runQuery('*');
        }
        rawReceiptRows = (res as List)
            .whereType<Map>()
            .map((r) => Map<String, dynamic>.from(r))
            .toList();
      } catch (_) {
        // Continue with paid invoices fallback if receipts table query is restricted
      }

      final receipts = <Receipt>[];
      final coveredInvoiceIds = <String>{};

      for (final row in rawReceiptRows) {
        final invId = row['invoice_id']?.toString() ?? '';
        final relatedInv = invId.isNotEmpty ? invoiceById[invId] : null;

        // Respect team member scoping: if non-owner can't view all invoices,
        // only show receipts belonging to invoices they can see (or issued by them).
        if (ws != null && !ws.isOwner && !ws.canViewAllInvoices) {
          final issuedBy = row['issued_by']?.toString();
          if (relatedInv == null && issuedBy != user.id) continue;
        }

        final rec = Receipt.fromMap(row, relatedInv);
        receipts.add(rec);
        if (invId.isNotEmpty) coveredInvoiceIds.add(invId);
      }

      // Include paid invoices that don't yet have a separate `receipts` row so every
      // paid multi-currency invoice (NGN, USD, GBP, EUR, etc.) is accessible as a receipt.
      for (final inv in invoices) {
        if (!inv.isPaid || coveredInvoiceIds.contains(inv.id)) continue;
        final year = inv.createdAt.year;
        final digits = inv.invoiceNumber.replaceAll(RegExp(r'[^0-9]'), '');
        final recNum = 'REC-$year-${digits.padLeft(4, '0')}';
        receipts.add(
          Receipt(
            id: 'inv-rec-${inv.id}',
            receiptNumber: recNum,
            invoiceId: inv.id,
            invoiceNumber: inv.invoiceNumber,
            customerName: inv.customerName,
            customerId: inv.customerId,
            customerPhone: inv.customerPhone,
            customerAddress: inv.customerAddress,
            items: inv.items,
            amount: inv.totalAmount,
            currency: inv.currency,
            paymentMethod: 'bank_transfer',
            paymentDate: inv.createdAt,
            status: 'valid',
            businessNameSnapshot: inv.businessNameSnapshot,
            businessLogoUrl: inv.businessLogoUrl,
            createdAt: inv.createdAt,
            userId: inv.userId,
            businessProfileId: inv.businessProfileId,
          ),
        );
      }

      receipts.sort((a, b) => b.paymentDate.compareTo(a.paymentDate));
      LocalCacheService.saveReceipts(receipts);
      return receipts;
    } catch (_) {
      return LocalCacheService.getCachedReceipts();
    }
  }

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

    WorkspaceService.logWorkspaceActivity(
      businessProfileId: invoice.businessProfileId ?? profile?.activeBusinessProfileId,
      action: 'record_payment',
      entityType: 'payment',
      entityId: paymentId,
      details: {
        'document_number': invoice.invoiceNumber,
        'invoice_number': invoice.invoiceNumber,
        'customer_name': invoice.customerName,
        'amount': invoice.totalAmount,
        'currency': invoice.currency,
        'payment_method': paymentMethod,
      },
    );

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
    _invalidateInvoicesCache();
    _invalidateReceiptsCache();

    return receipt;
  }
}
