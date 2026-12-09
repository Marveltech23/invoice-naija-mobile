import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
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
import 'notification_service.dart';
import 'push_notification_service.dart';

class AccountDeletionException implements Exception {
  final String message;
  final String? code;
  final bool isActiveStaffBlocked;

  const AccountDeletionException(
    this.message, {
    this.code,
    this.isActiveStaffBlocked = false,
  });

  @override
  String toString() => message;
}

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
      'notes,edit_count,user_id,created_by,created_by_name_snapshot,business_profile_id';

  static const String _quotationSelectColumns =
      'id,quotation_number,customer_name,customer_id,customer_phone,customer_address,'
      'items,sub_total,vat_enabled,vat_amount,total,currency,valid_until,notes,'
      'status,converted_invoice_id,created_at,user_id,created_by,created_by_name_snapshot,business_profile_id';

  static const String _customerSelectColumns =
      'id,business_profile_id,user_id,created_by,name,phone,email,address,company_name,notes,created_at';

  static const String _expenseSelectColumns =
      'id,business_profile_id,created_by,category,description,amount,currency,expense_date,'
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
    WorkspaceService.bumpCacheEpoch();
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

  static Future<WorkspaceSummary?> _getActiveWorkspaceForGuard() async {
    try {
      return await WorkspaceService.getActiveWorkspace();
    } catch (_) {
      return WorkspaceService.getCachedActiveWorkspace();
    }
  }

  static String _resolveCreatorNameSnapshot(User user) {
    final meta = user.userMetadata;
    final fullName = (meta?['full_name'] ?? meta?['name'] ?? '').toString().trim();
    if (fullName.isNotEmpty) return fullName;
    final email = user.email?.trim() ?? '';
    if (email.isNotEmpty) return TeamPermissions.formatNameFromEmail(email);
    return 'Team Member';
  }

  static bool _isMissingColumnError(Object error, String columnName) {
    if (error is PostgrestException) {
      final code = (error.code ?? '').toUpperCase();
      final msg = '${error.message} ${error.details ?? ''}'.toLowerCase();
      if ((code == '42703' || code == 'PGRST204') && msg.contains(columnName.toLowerCase())) {
        return true;
      }
    }
    return false;
  }

  static const String _sourcePlatform = 'mobile';

  /// Inserts a row while safely stripping optional schema-upgrade columns
  /// (`source_platform`, `created_by_name_snapshot`) if a migration is pending.
  static Future<void> _insertWithOptionalColumns(
    String table,
    Map<String, dynamic> payload,
  ) async {
    const optionalCols = [
      'source_platform',
      'created_by_name_snapshot',
      'business_phone_snapshot',
      'business_email_snapshot',
      'business_address_snapshot',
      'business_signature_url_snapshot',
      'brand_color_snapshot',
      'payment_instructions_snapshot',
      'show_bank_account',
      'enable_signature_snapshot',
    ];
    final attempt = Map<String, dynamic>.from(payload);
    for (var i = 0; i < 6; i++) {
      try {
        await client.from(table).insert(attempt);
        return;
      } catch (e) {
        var stripped = false;
        for (final col in optionalCols) {
          if (attempt.containsKey(col) && _isMissingColumnError(e, col)) {
            attempt.remove(col);
            stripped = true;
          }
        }
        if (!stripped) rethrow;
      }
    }
  }

  /// Sanitizes quotation item maps for storage or display based on whether
  /// the caller is allowed to view private costs and profit margins.
  static List<Map<String, dynamic>> sanitizeQuotationItemsForRole(
    List<dynamic> rawItems, {
    required bool canViewCostsAndProfit,
  }) {
    final sanitized = <Map<String, dynamic>>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final copy = Map<String, dynamic>.from(raw);
      if (!canViewCostsAndProfit) {
        copy.remove('cost_price');
        copy.remove('costPrice');
        copy.remove('unit_cost');
        copy.remove('unitCost');
        copy.remove('cost');
      }
      sanitized.add(copy);
    }
    return sanitized;
  }

  /// Strips private `costPrice` values from in-memory quotations for restricted staff roles.
  static void stripPrivateCostsFromQuotations(List<Quotation> quotations) {
    for (final q in quotations) {
      for (final item in q.items) {
        item.costPrice = null;
      }
    }
  }

  /// Deterministic Owner Oversight row matcher shared by Invoices, Quotations, and Expenses.
  /// Guarantees staff RPC records (`user_id = owner, created_by = staff`) match
  /// `member(staff)` and `all`, and NEVER match `mine(owner)`.
  static bool matchesOversightScope({
    required OversightScope scope,
    required String ownerUserId,
    required String? createdBy,
    String? recordUserId,
  }) {
    if (scope.mode == OversightScopeMode.all) return true;

    final normalizedCreatedBy = createdBy?.trim();
    final normalizedRecordUserId = recordUserId?.trim();
    final normalizedOwnerId = ownerUserId.trim();

    if (scope.mode == OversightScopeMode.member) {
      final targetId = scope.memberId?.trim();
      if (targetId == null || targetId.isEmpty) return true;
      if (normalizedCreatedBy != null && normalizedCreatedBy.isNotEmpty) {
        return normalizedCreatedBy == targetId;
      }
      return normalizedRecordUserId == targetId;
    }

    // OversightScopeMode.mine
    if (normalizedCreatedBy != null && normalizedCreatedBy.isNotEmpty) {
      return normalizedCreatedBy == normalizedOwnerId;
    }
    return normalizedRecordUserId == normalizedOwnerId;
  }

  /// Formats a clean receipt number (`REC-YYYY-NNNN`) from an invoice number
  /// without duplicating the year segment (e.g. `INV-2026-0001` -> `REC-2026-0001`).
  static String formatReceiptNumber(String invoiceNumber, {int? year}) {
    final targetYear = year ?? DateTime.now().year;
    final trimmed = invoiceNumber.trim();

    String seqDigits = '';
    final hyphenParts = trimmed
        .split('-')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (hyphenParts.length >= 2) {
      seqDigits = hyphenParts.last.replaceAll(RegExp(r'[^0-9]'), '');
    } else {
      seqDigits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
      final yearStr = targetYear.toString();
      if (seqDigits.startsWith(yearStr) && seqDigits.length > yearStr.length) {
        seqDigits = seqDigits.substring(yearStr.length);
      }
    }

    if (seqDigits.isEmpty) {
      seqDigits = '0001';
    } else {
      final parsed = int.tryParse(seqDigits);
      if (parsed != null) {
        seqDigits = parsed.toString().padLeft(4, '0');
      } else {
        seqDigits = seqDigits.padLeft(4, '0');
      }
    }

    return 'REC-$targetYear-$seqDigits';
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

  static Future<void> _ensurePublicUserRow(User? user) async {
    if (user == null) return;
    try {
      await client.from('users').upsert({
        'id': user.id,
        'email': user.email,
        'role': 'user_free',
        'payment_units': 3,
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });
    } catch (_) {
      // May already exist via Postgres trigger or email confirmation pending
    }
  }

  static Future<AuthResponse> signUp({
    required String email,
    required String password,
  }) async {
    clearMemoryCache();
    WorkspaceService.clearMemoryCache();
    AdminMessagesService.clearMemoryCache();
    await LocalCacheService.clearAll();
    final res = await client.auth.signUp(
      email: email,
      password: password,
    );

    if (res.session != null) {
      await _ensurePublicUserRow(res.user);
    }
    return res;
  }

  static Future<void> sendPasswordResetOtp({required String email}) async {
    await client.auth.resetPasswordForEmail(email.trim());
  }

  static Future<void> verifyRecoveryOtpAndSetPassword({
    required String email,
    required String token,
    required String newPassword,
  }) async {
    await client.auth.verifyOTP(
      type: OtpType.recovery,
      email: email.trim(),
      token: token.trim(),
    );
    await client.auth.updateUser(UserAttributes(password: newPassword));
    await signOut();
  }

  static Future<void> resendSignupOtp({required String email}) async {
    await client.auth.resend(
      type: OtpType.signup,
      email: email.trim(),
    );
  }

  static Future<AuthResponse> verifySignupOtp({
    required String email,
    required String token,
  }) async {
    final res = await client.auth.verifyOTP(
      type: OtpType.signup,
      email: email.trim(),
      token: token.trim(),
    );
    await _ensurePublicUserRow(res.user ?? currentUser);
    return res;
  }

  static Future<void> signOut() async {
    await PushNotificationService.unregisterCurrentToken().catchError((_) {});
    clearMemoryCache();
    WorkspaceService.clearMemoryCache();
    AdminMessagesService.clearMemoryCache();
    await LocalCacheService.clearAll();
    await client.auth.signOut();
    WorkspaceService.notifyWorkspaceChanged();
  }

  /// Re-authenticates the signed-in user with [password], deletes their
  /// account via the server-side `/api/delete-account` endpoint, cancels
  /// local notifications, clears local caches, and signs out cleanly.
  static Future<void> deleteOwnAccount({
    required String password,
    http.Client? httpClient,
    Session? overrideSession,
    bool skipReauthForTest = false,
  }) async {
    final activeEmail = overrideSession?.user.email ?? currentUser?.email;
    if (activeEmail == null || activeEmail.trim().isEmpty) {
      throw const AccountDeletionException('You must be signed in to delete your account.');
    }
    if (password.isEmpty) {
      throw const AccountDeletionException('Please enter your current password.');
    }

    String accessToken;
    if (skipReauthForTest && overrideSession != null) {
      accessToken = overrideSession.accessToken;
    } else {
      try {
        final authRes = await client.auth.signInWithPassword(
          email: activeEmail.trim(),
          password: password,
        );
        final token = authRes.session?.accessToken ?? client.auth.currentSession?.accessToken;
        if (token == null || token.isEmpty) {
          throw const AccountDeletionException('Unable to verify your session. Please try again.');
        }
        accessToken = token;
      } on AuthException catch (ae) {
        throw AccountDeletionException(
          ae.message.toLowerCase().contains('invalid login')
              ? 'Incorrect password. Please re-enter your current password.'
              : ae.message,
        );
      }
    }

    final httpClientInstance = httpClient ?? http.Client();
    final shouldClose = httpClient == null;
    try {
      final response = await httpClientInstance
          .post(
            Uri.parse('${AppConstants.webBaseUrl}/api/delete-account'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $accessToken',
            },
            body: jsonEncode({'source': 'mobile'}),
          )
          .timeout(const Duration(seconds: 35));

      Map<String, dynamic> decoded = {};
      try {
        final raw = jsonDecode(response.body);
        if (raw is Map<String, dynamic>) decoded = raw;
      } catch (_) {}

      final code = decoded['code']?.toString();
      if (response.statusCode == 409 && code == 'ACTIVE_STAFF_MEMBERS') {
        throw AccountDeletionException(
          decoded['error']?.toString() ??
              'Remove or offboard active team members before deleting your account.',
          code: code,
          isActiveStaffBlocked: true,
        );
      }

      if (response.statusCode < 200 || response.statusCode >= 300 || decoded['success'] != true) {
        throw AccountDeletionException(
          decoded['error']?.toString() ?? 'Unable to delete your account right now.',
          code: code,
        );
      }
    } finally {
      if (shouldClose) httpClientInstance.close();
    }

    if (!skipReauthForTest) {
      try {
        await InvoiceNotificationService.cancelAllScheduled();
      } catch (_) {}
      try {
        await signOut();
      } catch (_) {
        clearMemoryCache();
        WorkspaceService.clearMemoryCache();
        AdminMessagesService.clearMemoryCache();
        await LocalCacheService.clearAll();
      }
    }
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

    final epoch = WorkspaceService.cacheEpoch;
    final future = _fetchUserProfileFromNetwork(user, epoch: epoch);
    _inFlightProfile = future;
    try {
      final profile = await future;
      if (epoch == WorkspaceService.cacheEpoch &&
          currentUser?.id == user.id &&
          profile != null) {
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

  static Future<UserProfile?> _fetchUserProfileFromNetwork(
    User user, {
    required int epoch,
  }) async {
    try {
      final userRes = await client
          .from('users')
          .select('*')
          .eq('id', user.id)
          .maybeSingle();

      if (userRes == null) return null;

      final now = DateTime.now();

      // Resolve active business profile via unified 4-step deterministic resolver
      // (strictly checking user_id ownership / active membership — zero email spoofing).
      final resolved = await WorkspaceService.resolveActiveBusinessProfileRecord(
        user,
        hasExplicitActiveId: true,
        explicitActiveBusinessProfileId: userRes['active_business_profile_id']?.toString(),
      );
      final Map<String, dynamic>? bizRes = resolved?.bp;

      final normalizedUserRes = Map<String, dynamic>.from(userRes);
      if (bizRes != null && normalizedUserRes['active_business_profile_id'] != bizRes['id']) {
        normalizedUserRes['active_business_profile_id'] = bizRes['id'];
      } else if (bizRes == null) {
        normalizedUserRes['active_business_profile_id'] = null;
      }

      final effectiveBizId = normalizedUserRes['active_business_profile_id']?.toString();

      // Owner determination strictly by business_profiles.user_id == user.id
      final bool isOwnerOfBiz = resolved?.isOwner ?? WorkspaceService.isWorkspaceOwner(bizRes, user.id);

      bool hasActiveBizWorkspace = false;
      bool hasActiveProSubscription = false;
      bool hasExpiredPaidPlan = false;
      String? activePlanId;
      DateTime? planEndsAt;
      String? workspaceRole = isOwnerOfBiz ? 'owner' : resolved?.userRole;
      int activeTeamMemberCount = 0;

      // Run membership, business_subscriptions (strictly scoped to effectiveBizId),
      // and personal subscriptions IN PARALLEL.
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
        (effectiveBizId != null && effectiveBizId.isNotEmpty)
            ? client
                .from('business_subscriptions')
                .select('id, status, plan_id, end_at, grace_period_ends_at, business_profile_id, owner_user_id')
                .eq('business_profile_id', effectiveBizId)
                .order('end_at', ascending: false)
                .limit(5)
                .then<List<dynamic>>((rows) => rows as List<dynamic>)
                .catchError((_) => <dynamic>[])
            : Future.value(<dynamic>[]),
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
        final mRole = (m['role']?.toString() ?? 'staff').trim().toLowerCase();
        if (mRole != 'owner') {
          activeTeamMemberCount++;
        }
        if (uid == user.id) {
          workspaceRole = isOwnerOfBiz ? 'owner' : (mRole == 'owner' ? 'admin' : mRole);
        }
      }

      // Strictly evaluate business_subscriptions for this exact workspace —
      // never grant unconditional active Business Plan to non-owners when expired!
      final bizSubEval = WorkspaceService.evaluateBusinessSubscriptions(
        bizSubs,
        businessProfileId: effectiveBizId,
        now: now,
      );
      if (bizSubEval.hasActive) {
        hasActiveBizWorkspace = true;
        activePlanId ??= bizSubEval.activePlanId;
        if (bizSubEval.planEndsAt != null) {
          planEndsAt = bizSubEval.planEndsAt;
        }
      } else if (bizSubEval.hasExpired) {
        hasExpiredPaidPlan = true;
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
      if (epoch == WorkspaceService.cacheEpoch && currentUser?.id == user.id) {
        await LocalCacheService.saveUserProfile(profile);
      }
      return profile;
    } catch (e) {
      return LocalCacheService.getCachedUserProfile(expectedUserId: user.id);
    }
  }

  static const String _assetsBucket = 'invoice-assets';

  static String _mimeTypeForExt(String ext) {
    switch (ext.toLowerCase()) {
      case 'png':
        return 'image/png';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'webp':
        return 'image/webp';
      case 'gif':
        return 'image/gif';
      case 'svg':
        return 'image/svg+xml';
      case 'bmp':
        return 'image/bmp';
      default:
        return 'application/octet-stream';
    }
  }

  static String? _extractStorageObjectPath(String? filePathOrUrl) {
    final raw = (filePathOrUrl ?? '').trim();
    if (raw.isEmpty) return null;
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      const marker = '/object/public/$_assetsBucket/';
      final idx = raw.indexOf(marker);
      if (idx == -1) return null;
      var path = raw.substring(idx + marker.length);
      final qIdx = path.indexOf('?');
      if (qIdx != -1) path = path.substring(0, qIdx);
      return path.trim().isEmpty ? null : path.trim();
    }
    return raw;
  }

  /// Uploads a business logo or signature image to Supabase Storage (`invoice-assets`),
  /// returning the relative storage path (e.g. `logos/1234_uuid.png`) matching Web.
  static Future<String> uploadBusinessAsset(
    Uint8List bytes, {
    required String fileName,
    String folder = 'logos',
  }) async {
    if (bytes.isEmpty) {
      throw Exception('Selected image is empty. Please choose another image.');
    }
    const maxBytes = 5 * 1024 * 1024;
    if (bytes.length > maxBytes) {
      throw Exception('Image exceeds the 5MB limit. Please choose a smaller image.');
    }

    final parts = fileName.trim().split('.');
    var ext = parts.length > 1 ? parts.last.toLowerCase() : 'png';
    const allowed = {'png', 'jpg', 'jpeg', 'webp', 'gif', 'svg', 'bmp'};
    if (!allowed.contains(ext)) {
      ext = 'png';
    }

    final objectPath = '$folder/${DateTime.now().millisecondsSinceEpoch}_${const Uuid().v4()}.$ext';
    await client.storage.from(_assetsBucket).uploadBinary(
      objectPath,
      bytes,
      fileOptions: FileOptions(
        contentType: _mimeTypeForExt(ext),
        upsert: true,
        cacheControl: '31536000',
      ),
    );
    return objectPath;
  }

  /// Deletes a business asset from Storage only if it is not referenced in any
  /// historical invoice or quotation snapshot (matches Web deleteFile safety).
  static Future<void> deleteBusinessAssetIfUnreferenced(String? filePathOrUrl) async {
    final storagePath = _extractStorageObjectPath(filePathOrUrl);
    if (storagePath == null) return;

    final raw = (filePathOrUrl ?? '').trim();
    final publicUrl = UserProfile.resolveLogoUrl(storagePath) ?? raw;
    try {
      final invRefs = await client
          .from('invoices')
          .select('id')
          .or(
            'business_logo_url_snapshot.eq.$raw,'
            'business_logo_url_snapshot.eq.$storagePath,'
            'business_logo_url_snapshot.eq.$publicUrl,'
            'business_signature_url_snapshot.eq.$raw,'
            'business_signature_url_snapshot.eq.$storagePath,'
            'business_signature_url_snapshot.eq.$publicUrl',
          )
          .limit(1);
      if (invRefs.isNotEmpty) return;

      final quoteRefs = await client
          .from('quotations')
          .select('id')
          .or(
            'business_logo_url_snapshot.eq.$raw,'
            'business_logo_url_snapshot.eq.$storagePath,'
            'business_logo_url_snapshot.eq.$publicUrl,'
            'business_signature_url_snapshot.eq.$raw,'
            'business_signature_url_snapshot.eq.$storagePath,'
            'business_signature_url_snapshot.eq.$publicUrl',
          )
          .limit(1);
      if (quoteRefs.isNotEmpty) return;
    } catch (_) {
      // Non-fatal reference check: skip deletion if unable to verify safety.
      return;
    }

    try {
      await client.storage.from(_assetsBucket).remove([storagePath]);
    } catch (_) {}
  }

  static Future<void> updateBusinessProfile({
    required String businessName,
    String? phone,
    String? email,
    String? address,
    String? logoUrl,
    bool clearLogo = false,
    String? signatureUrl,
    bool clearSignature = false,
    String? brandColor,
    bool? enableSignature,
    bool? enableBankDetails,
    bool? showPaymentInstructions,
    String? paymentInstructions,
    String? taxId,
    String? currency,
    String? bankName,
    String? accountName,
    String? accountNumber,
  }) async {
    final user = currentUser;
    if (user == null) throw Exception('Not authenticated');

    final profile = await getUserProfile();
    final bizId = profile?.activeBusinessProfileId;

    if (bizId != null && bizId.isNotEmpty) {
      final ws = await _getActiveWorkspaceForGuard();
      if (ws != null && !ws.canManageSettings) {
        throw WorkspaceValidationException(
          'Your workspace role (${ws.displayRole}) does not have permission to update business settings.',
        );
      }
    }

    final bankEnabled = enableBankDetails ?? profile?.enableBankDetails ?? true;
    final sigEnabled = enableSignature ?? profile?.enableSignature ?? false;
    final payInstEnabled = showPaymentInstructions ?? profile?.showPaymentInstructions ?? true;

    final data = <String, dynamic>{
      'business_name': businessName,
      'phone': phone,
      'email': email,
      'address': address,
      'tax_id': taxId,
      if (currency != null && currency.trim().isNotEmpty) 'currency': currency.trim().toUpperCase(),
      if (brandColor != null && brandColor.trim().isNotEmpty)
        'brand_color': UserProfile.normalizeBrandColor(brandColor),
      'enable_signature': sigEnabled,
      'enable_bank_details': bankEnabled,
      'bank_name': bankEnabled ? bankName : null,
      'account_name': bankEnabled ? accountName : null,
      'account_number': bankEnabled ? accountNumber : null,
      'show_payment_instructions': payInstEnabled,
      'payment_instructions': payInstEnabled ? paymentInstructions : null,
      'updated_at': DateTime.now().toIso8601String(),
    };

    if (clearLogo) {
      data['logo_url'] = null;
    } else if (logoUrl != null && logoUrl.trim().isNotEmpty) {
      data['logo_url'] = logoUrl.trim();
    }

    if (clearSignature || !sigEnabled) {
      data['signature_url'] = null;
    } else if (signatureUrl != null && signatureUrl.trim().isNotEmpty) {
      data['signature_url'] = signatureUrl.trim();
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
    _invalidateProfileCache();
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

  static Future<List<Invoice>> getInvoices({
    bool forceRefresh = false,
    OversightScope? oversightScope,
  }) async {
    final bool isScopedRequest =
        oversightScope != null && !oversightScope.isConsolidated;
    final user = currentUser;
    if (user == null) {
      return isScopedRequest
          ? const <Invoice>[]
          : LocalCacheService.getCachedInvoices();
    }

    _ensureMemoryCacheOwner(user.id);
    if (isScopedRequest) {
      final epoch = WorkspaceService.cacheEpoch;
      return _fetchInvoicesFromNetwork(
        user,
        forceRefresh: forceRefresh,
        epoch: epoch,
        oversightScope: oversightScope,
      );
    }

    if (!forceRefresh && _memInvoices != null && _isFresh(_memInvoicesAt)) {
      return _memInvoices!;
    }
    if (!forceRefresh && _inFlightInvoices != null) {
      return _inFlightInvoices!;
    }

    final epoch = WorkspaceService.cacheEpoch;
    final future = _fetchInvoicesFromNetwork(
      user,
      forceRefresh: forceRefresh,
      epoch: epoch,
    );
    _inFlightInvoices = future;
    try {
      final result = await future;
      if (epoch == WorkspaceService.cacheEpoch && currentUser?.id == user.id) {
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
    required int epoch,
    OversightScope? oversightScope,
  }) async {
    final bool isScopedRequest =
        oversightScope != null && !oversightScope.isConsolidated;
    try {
      final ws = await WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh);

      if (ws != null && ws.id.isNotEmpty && !ws.canViewInvoices && !ws.canViewAllInvoices) {
        if (!isScopedRequest &&
            epoch == WorkspaceService.cacheEpoch &&
            currentUser?.id == user.id) {
          await LocalCacheService.saveInvoices(const []);
        }
        return const <Invoice>[];
      }

      final bool applyOwnerOversight = ws != null &&
          ws.id.isNotEmpty &&
          ws.isOwner &&
          isScopedRequest &&
          oversightScope.appliesToWorkspace(ws.id);
      final String ownerUid = (ws?.ownerUserId != null && ws!.ownerUserId!.trim().isNotEmpty)
          ? ws.ownerUserId!.trim()
          : user.id;

      Future<dynamic> runQuery(String columns) {
        var query = client
            .from('invoices')
            .select(columns)
            .isFilter('deleted_at', null);

        if (ws != null && ws.id.isNotEmpty) {
          query = query.eq('business_profile_id', ws.id);
          if (applyOwnerOversight) {
            if (oversightScope.isMember) {
              final targetId = oversightScope.memberId!.trim();
              query = query.or(
                'created_by.eq.$targetId,and(created_by.is.null,user_id.eq.$targetId)',
              );
            } else {
              query = query.or(
                'created_by.eq.$ownerUid,and(created_by.is.null,user_id.eq.$ownerUid)',
              );
            }
          } else if (!ws.canViewAllInvoices) {
            query = query.eq('created_by', user.id);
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

      var invoices = (res as List)
          .whereType<Map>()
          .map((row) => Invoice.fromMap(Map<String, dynamic>.from(row)))
          .toList();
      if (applyOwnerOversight) {
        invoices = invoices
            .where((inv) => matchesOversightScope(
                  scope: oversightScope,
                  ownerUserId: ownerUid,
                  createdBy: inv.createdBy,
                  recordUserId: inv.userId,
                ))
            .toList();
      }
      await _hydrateInvoicesPrivateCosts(invoices, ws);
      if (!applyOwnerOversight &&
          !isScopedRequest &&
          epoch == WorkspaceService.cacheEpoch &&
          currentUser?.id == user.id) {
        await LocalCacheService.saveInvoices(invoices);
      }
      return invoices;
    } catch (e) {
      final cached = LocalCacheService.getCachedInvoices();
      if (isScopedRequest) {
        return cached
            .where((inv) => matchesOversightScope(
                  scope: oversightScope,
                  ownerUserId: user.id,
                  createdBy: inv.createdBy,
                  recordUserId: inv.userId,
                ))
            .toList();
      }
      return cached;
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
      createdBy: invoice.createdBy,
      createdByNameSnapshot: invoice.createdByNameSnapshot,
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

    final ws = await _getActiveWorkspaceForGuard();
    if (ws != null && !ws.canManageInvoices && !ws.canManageAllInvoices) {
      throw WorkspaceValidationException(
        'Your workspace role (${ws.displayRole}) does not have permission to create invoices.',
      );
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

    final creatorSnapshot = _resolveCreatorNameSnapshot(user);

    final includeBank = bankName != null || accountNumber != null || profile.enableBankDetails;
    final signatureSnapshot = profile.enableSignature
        ? (profile.rawSignatureUrl ?? profile.signatureUrl)
        : null;
    final instructionsSnapshot = profile.showPaymentInstructions ? profile.paymentInstructions : null;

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
      bankName: includeBank ? (bankName ?? profile.bankName) : null,
      accountNumber: includeBank ? (accountNumber ?? profile.accountNumber) : null,
      accountName: includeBank ? (accountName ?? profile.accountName) : null,
      businessNameSnapshot: profile.businessName,
      businessLogoUrl: profile.rawLogoUrl ?? profile.logoUrl,
      businessSignatureUrl: signatureSnapshot,
      brandColorSnapshot: profile.brandColor,
      paymentInstructionsSnapshot: instructionsSnapshot,
      showBankAccount: includeBank,
      enableSignatureSnapshot: profile.enableSignature,
      notes: notes,
      userId: user.id,
      createdBy: user.id,
      createdByNameSnapshot: creatorSnapshot,
      businessProfileId: profile.activeBusinessProfileId,
    );

    final map = invoice.toMap();
    // Strip private unit costs from the public `invoices.items` JSON column (matches Web security)
    map['items'] = normalizedItems.map((i) => i.toPublicMap()).toList();
    map['created_by'] = user.id;
    map['created_by_name_snapshot'] = creatorSnapshot;
    map['source_platform'] = _sourcePlatform;
    if (profile.businessPhone != null && profile.businessPhone!.isNotEmpty) {
      map['business_phone_snapshot'] = profile.businessPhone;
    }
    if (profile.businessEmail != null && profile.businessEmail!.isNotEmpty) {
      map['business_email_snapshot'] = profile.businessEmail;
    }
    if (profile.businessAddress != null && profile.businessAddress!.isNotEmpty) {
      map['business_address_snapshot'] = profile.businessAddress;
    }
    if (quotationId != null) {
      map['quotation_id'] = quotationId;
    }

    await _insertWithOptionalColumns('invoices', map);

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
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');

    final normalized = newStatus.trim().toLowerCase();
    final ws = await _getActiveWorkspaceForGuard();
    if (ws != null) {
      Map<String, dynamic>? existing;
      try {
        existing = await client
            .from('invoices')
            .select('created_by, user_id, status')
            .eq('id', invoiceId)
            .maybeSingle();
      } catch (_) {}
      final existingStatus = (existing?['status']?.toString() ?? '').trim().toLowerCase();
      final creatorId = (existing?['created_by'] ?? existing?['user_id'])?.toString();
      final isReopen = normalized == 'pending' &&
          (existingStatus == 'paid' ||
              existingStatus == 'partial' ||
              existingStatus == 'cancelled' ||
              existingStatus == 'written_off');
      final isPaymentTransition = normalized == 'paid' || normalized == 'partial' || isReopen;

      if (isPaymentTransition) {
        if (!ws.canRecordPayments) {
          throw WorkspaceValidationException(
            'Your workspace role (${ws.displayRole}) does not have permission to record payments or reopen invoice payment status.',
          );
        }
      } else if (!ws.canEditInvoice(creatorId, user.id)) {
        throw WorkspaceValidationException(
          'Your workspace role (${ws.displayRole}) does not have permission to update this invoice.',
        );
      }
    }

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
        createdBy: old.createdBy,
        createdByNameSnapshot: old.createdByNameSnapshot,
        businessProfileId: old.businessProfileId,
      );
      await LocalCacheService.saveInvoices(cachedInvs);
    }
    _invalidateInvoicesCache();
    _invalidateReceiptsCache();
  }

  static Future<void> extendInvoiceDueDate(String invoiceId, DateTime newDueDate) async {
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');

    final ws = await _getActiveWorkspaceForGuard();
    if (ws != null) {
      Map<String, dynamic>? existing;
      try {
        existing = await client
            .from('invoices')
            .select('created_by, user_id')
            .eq('id', invoiceId)
            .maybeSingle();
      } catch (_) {}
      final creatorId = (existing?['created_by'] ?? existing?['user_id'])?.toString();
      if (!ws.canEditInvoice(creatorId, user.id)) {
        throw WorkspaceValidationException(
          'Your workspace role (${ws.displayRole}) does not have permission to edit this invoice.',
        );
      }
    }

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
        createdBy: old.createdBy,
        createdByNameSnapshot: old.createdByNameSnapshot,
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
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');

    final subTotal = items.fold(0.0, (acc, item) => acc + item.total);
    final vatAmount = vatEnabled ? (subTotal * AppConstants.vatRate) : 0.0;
    final totalAmount = subTotal + vatAmount;

    final ws = await _getActiveWorkspaceForGuard();
    Map<String, dynamic>? existingRow;
    try {
      existingRow = await client
          .from('invoices')
          .select('created_by, user_id, amount_paid, status')
          .eq('id', invoiceId)
          .maybeSingle();
    } catch (_) {}

    if (ws != null) {
      final creatorId = (existingRow?['created_by'] ?? existingRow?['user_id'])?.toString();
      if (!ws.canEditInvoice(creatorId, user.id)) {
        throw WorkspaceValidationException(
          'Your workspace role (${ws.displayRole}) does not have permission to edit this invoice.',
        );
      }
    }

    // Preserve existing amount_paid when recomputing balance_due!
    final existingPaid = (existingRow?['amount_paid'] is num)
        ? (existingRow!['amount_paid'] as num).toDouble()
        : 0.0;
    final existingStatus = (existingRow?['status']?.toString() ?? '').trim().toLowerCase();
    final isClosedUnpaid = existingStatus == 'cancelled' || existingStatus == 'written_off';
    final computedBalanceDue = isClosedUnpaid
        ? 0.0
        : ((totalAmount - existingPaid) > 0 ? (totalAmount - existingPaid) : 0.0);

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
      'amount_paid': existingPaid,
      'balance_due': computedBalanceDue,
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
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');

    final ws = await _getActiveWorkspaceForGuard();
    if (ws != null) {
      Map<String, dynamic>? existing;
      try {
        existing = await client
            .from('invoices')
            .select('created_by, user_id')
            .eq('id', invoiceId)
            .maybeSingle();
      } catch (_) {}
      final creatorId = (existing?['created_by'] ?? existing?['user_id'])?.toString();
      if (!ws.canEditInvoice(creatorId, user.id)) {
        throw WorkspaceValidationException(
          'Your workspace role (${ws.displayRole}) does not have permission to delete this invoice.',
        );
      }
    }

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

  static Future<List<Quotation>> getQuotations({
    bool forceRefresh = false,
    OversightScope? oversightScope,
  }) async {
    final bool isScopedRequest =
        oversightScope != null && !oversightScope.isConsolidated;
    final user = currentUser;
    if (user == null) {
      return isScopedRequest
          ? const <Quotation>[]
          : LocalCacheService.getCachedQuotations();
    }

    _ensureMemoryCacheOwner(user.id);
    if (isScopedRequest) {
      final epoch = WorkspaceService.cacheEpoch;
      return _fetchQuotationsFromNetwork(
        user,
        forceRefresh: forceRefresh,
        epoch: epoch,
        oversightScope: oversightScope,
      );
    }

    if (!forceRefresh && _memQuotations != null && _isFresh(_memQuotationsAt)) {
      return _memQuotations!;
    }
    if (!forceRefresh && _inFlightQuotations != null) {
      return _inFlightQuotations!;
    }

    final epoch = WorkspaceService.cacheEpoch;
    final future = _fetchQuotationsFromNetwork(
      user,
      forceRefresh: forceRefresh,
      epoch: epoch,
    );
    _inFlightQuotations = future;
    try {
      final result = await future;
      if (epoch == WorkspaceService.cacheEpoch && currentUser?.id == user.id) {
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
    required int epoch,
    OversightScope? oversightScope,
  }) async {
    final bool isScopedRequest =
        oversightScope != null && !oversightScope.isConsolidated;
    try {
      final ws = await WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh);

      if (ws != null && ws.id.isNotEmpty && !ws.canViewQuotations && !ws.canViewAllQuotations) {
        if (!isScopedRequest &&
            epoch == WorkspaceService.cacheEpoch &&
            currentUser?.id == user.id) {
          await LocalCacheService.saveQuotations(const []);
        }
        return const <Quotation>[];
      }

      final bool applyOwnerOversight = ws != null &&
          ws.id.isNotEmpty &&
          ws.isOwner &&
          isScopedRequest &&
          oversightScope.appliesToWorkspace(ws.id);
      final String ownerUid = (ws?.ownerUserId != null && ws!.ownerUserId!.trim().isNotEmpty)
          ? ws.ownerUserId!.trim()
          : user.id;

      Future<dynamic> runQuery(String columns) {
        var query = client
            .from('quotations')
            .select(columns)
            .isFilter('deleted_at', null);

        if (ws != null && ws.id.isNotEmpty) {
          query = query.eq('business_profile_id', ws.id);
          if (applyOwnerOversight) {
            if (oversightScope.isMember) {
              final targetId = oversightScope.memberId!.trim();
              query = query.or(
                'created_by.eq.$targetId,and(created_by.is.null,user_id.eq.$targetId)',
              );
            } else {
              query = query.or(
                'created_by.eq.$ownerUid,and(created_by.is.null,user_id.eq.$ownerUid)',
              );
            }
          } else if (!ws.canViewAllQuotations) {
            query = query.eq('created_by', user.id);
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

      final canViewCosts = ws == null || ws.canViewCostsAndProfit;
      var quotes = (res as List).whereType<Map>().map((rawRow) {
        final row = Map<String, dynamic>.from(rawRow);
        if (!canViewCosts && row['items'] is List) {
          row['items'] = sanitizeQuotationItemsForRole(
            row['items'] as List,
            canViewCostsAndProfit: false,
          );
        }
        return Quotation.fromMap(row);
      }).toList();

      if (applyOwnerOversight) {
        quotes = quotes
            .where((q) => matchesOversightScope(
                  scope: oversightScope,
                  ownerUserId: ownerUid,
                  createdBy: q.createdBy,
                  recordUserId: q.userId,
                ))
            .toList();
      }

      if (!canViewCosts) {
        stripPrivateCostsFromQuotations(quotes);
      }
      if (!applyOwnerOversight &&
          !isScopedRequest &&
          epoch == WorkspaceService.cacheEpoch &&
          currentUser?.id == user.id) {
        await LocalCacheService.saveQuotations(quotes);
      }
      return quotes;
    } catch (e) {
      final cached = LocalCacheService.getCachedQuotations();
      if (isScopedRequest) {
        return cached
            .where((q) => matchesOversightScope(
                  scope: oversightScope,
                  ownerUserId: user.id,
                  createdBy: q.createdBy,
                  recordUserId: q.userId,
                ))
            .toList();
      }
      return cached;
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

    final ws = await _getActiveWorkspaceForGuard();
    if (ws != null && !ws.canManageQuotations && !ws.canManageAllQuotations) {
      throw WorkspaceValidationException(
        'Your workspace role (${ws.displayRole}) does not have permission to create quotations.',
      );
    }

    final profile = await getUserProfile();
    final canSaveCosts = ws == null || ws.canViewCostsAndProfit;
    final sanitizedItems = items
        .map((i) => InvoiceItem(
              id: i.id,
              description: i.description,
              quantity: i.quantity,
              unitPrice: i.unitPrice,
              costPrice: canSaveCosts && (i.costPrice ?? 0) > 0 ? i.costPrice : null,
            ))
        .toList();

    final subTotal = sanitizedItems.fold<double>(0.0, (acc, item) => acc + item.total);
    final vatAmount = vatEnabled ? (subTotal * 0.075) : 0.0;
    final totalAmount = subTotal + vatAmount;

    final quotationNumber = await getNextQuotationNumber(profile?.activeBusinessProfileId);
    final id = const Uuid().v4();
    final creatorSnapshot = _resolveCreatorNameSnapshot(user);

    final quotation = Quotation(
      id: id,
      quotationNumber: quotationNumber,
      customerName: customerName,
      customerId: customerId,
      customerPhone: customerPhone,
      customerAddress: customerAddress,
      items: sanitizedItems,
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
      createdBy: user.id,
      createdByNameSnapshot: creatorSnapshot,
      businessProfileId: profile?.activeBusinessProfileId,
    );

    final qMap = quotation.toMap();
    qMap['items'] = sanitizedItems
        .map((item) => canSaveCosts ? item.toMap() : item.toPublicMap())
        .toList();
    qMap['created_by'] = user.id;
    qMap['created_by_name_snapshot'] = creatorSnapshot;
    qMap['source_platform'] = _sourcePlatform;

    await _insertWithOptionalColumns('quotations', qMap);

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

    final ws = await _getActiveWorkspaceForGuard();
    if (ws != null && !ws.canManageInvoices && !ws.canManageAllInvoices) {
      throw WorkspaceValidationException(
        'Your workspace role (${ws.displayRole}) does not have permission to convert quotations to invoices.',
      );
    }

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
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');

    final ws = await _getActiveWorkspaceForGuard();
    if (ws != null) {
      Map<String, dynamic>? existing;
      try {
        existing = await client
            .from('quotations')
            .select('created_by, user_id')
            .eq('id', quotationId)
            .maybeSingle();
      } catch (_) {}
      final creatorId = (existing?['created_by'] ?? existing?['user_id'])?.toString();
      if (!ws.canEditQuotation(creatorId, user.id)) {
        throw WorkspaceValidationException(
          'Your workspace role (${ws.displayRole}) does not have permission to edit this quotation.',
        );
      }
    }

    final canSaveCosts = ws == null || ws.canViewCostsAndProfit;
    final sanitizedItems = items
        .map((i) => InvoiceItem(
              id: i.id,
              description: i.description,
              quantity: i.quantity,
              unitPrice: i.unitPrice,
              costPrice: canSaveCosts && (i.costPrice ?? 0) > 0 ? i.costPrice : null,
            ))
        .toList();

    final subTotal = sanitizedItems.fold(0.0, (acc, item) => acc + item.total);
    final vatAmount = vatEnabled ? (subTotal * AppConstants.vatRate) : 0.0;
    final totalAmount = subTotal + vatAmount;

    final updateData = <String, dynamic>{
      'customer_name': customerName,
      'customer_id': ?customerId,
      'customer_phone': customerPhone,
      'customer_address': customerAddress,
      'items': sanitizedItems
          .map((i) => canSaveCosts ? i.toMap() : i.toPublicMap())
          .toList(),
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
    if (!canSaveCosts) {
      stripPrivateCostsFromQuotations([updatedQuotation]);
    }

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
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');

    final ws = await _getActiveWorkspaceForGuard();
    if (ws != null) {
      Map<String, dynamic>? existing;
      try {
        existing = await client
            .from('quotations')
            .select('created_by, user_id')
            .eq('id', quotationId)
            .maybeSingle();
      } catch (_) {}
      final creatorId = (existing?['created_by'] ?? existing?['user_id'])?.toString();
      if (!ws.canEditQuotation(creatorId, user.id)) {
        throw WorkspaceValidationException(
          'Your workspace role (${ws.displayRole}) does not have permission to update this quotation.',
        );
      }
    }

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
        createdBy: old.createdBy,
        createdByNameSnapshot: old.createdByNameSnapshot,
        businessProfileId: old.businessProfileId,
      );
      await LocalCacheService.saveQuotations(cached);
    }
    _invalidateQuotationsCache();
  }

  static Future<void> deleteQuotation(String quotationId) async {
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');

    final ws = await _getActiveWorkspaceForGuard();
    if (ws != null) {
      Map<String, dynamic>? existing;
      try {
        existing = await client
            .from('quotations')
            .select('created_by, user_id')
            .eq('id', quotationId)
            .maybeSingle();
      } catch (_) {}
      final creatorId = (existing?['created_by'] ?? existing?['user_id'])?.toString();
      if (!ws.canEditQuotation(creatorId, user.id)) {
        throw WorkspaceValidationException(
          'Your workspace role (${ws.displayRole}) does not have permission to delete this quotation.',
        );
      }
    }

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

    final epoch = WorkspaceService.cacheEpoch;
    final future = _fetchCustomersFromNetwork(
      user,
      forceRefresh: forceRefresh,
      epoch: epoch,
    );
    _inFlightCustomers = future;
    try {
      final result = await future;
      if (epoch == WorkspaceService.cacheEpoch && currentUser?.id == user.id) {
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
    required int epoch,
  }) async {
    try {
      final ws = await WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh);

      Future<dynamic> runQuery(String columns) {
        var query = client
            .from('customers')
            .select(columns)
            .isFilter('deleted_at', null);

        if (ws != null && ws.id.isNotEmpty) {
          query = query.eq('business_profile_id', ws.id);
          if (!ws.canViewAllCustomers) {
            query = query.eq('created_by', user.id);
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
      if (epoch == WorkspaceService.cacheEpoch && currentUser?.id == user.id) {
        await LocalCacheService.saveCustomers(custs);
      }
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

    final ws = await _getActiveWorkspaceForGuard();
    if (ws != null && !ws.canManageCustomers && !ws.canManageAllCustomers) {
      throw WorkspaceValidationException(
        'Your workspace role (${ws.displayRole}) does not have permission to add clients.',
      );
    }

    final profile = await getUserProfile();
    final id = const Uuid().v4();

    final customer = Customer(
      id: id,
      businessProfileId: profile?.activeBusinessProfileId,
      userId: user.id,
      createdBy: user.id,
      name: name,
      phone: phone,
      email: email,
      address: address,
      companyName: companyName,
      notes: notes,
      createdAt: DateTime.now(),
    );

    final payload = customer.toMap();
    payload['created_by'] = user.id;
    try {
      await client.from('customers').insert(payload);
    } catch (e) {
      if (_isMissingColumnError(e, 'created_by')) {
        payload.remove('created_by');
        await client.from('customers').insert(payload);
      } else {
        rethrow;
      }
    }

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
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');

    final ws = await _getActiveWorkspaceForGuard();
    if (ws != null) {
      Map<String, dynamic>? existing;
      try {
        existing = await client
            .from('customers')
            .select('created_by, user_id')
            .eq('id', customer.id)
            .maybeSingle();
      } catch (_) {}
      final creatorId = (existing?['created_by'] ?? existing?['user_id'] ?? customer.createdBy ?? customer.userId)?.toString();
      if (!ws.canEditCustomer(creatorId, user.id)) {
        throw WorkspaceValidationException(
          'Your workspace role (${ws.displayRole}) does not have permission to edit this client.',
        );
      }
    }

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
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');

    final ws = await _getActiveWorkspaceForGuard();
    if (ws != null) {
      Map<String, dynamic>? existing;
      try {
        existing = await client
            .from('customers')
            .select('created_by, user_id')
            .eq('id', customerId)
            .maybeSingle();
      } catch (_) {}
      final creatorId = (existing?['created_by'] ?? existing?['user_id'])?.toString();
      if (!ws.canEditCustomer(creatorId, user.id)) {
        throw WorkspaceValidationException(
          'Your workspace role (${ws.displayRole}) does not have permission to delete this client.',
        );
      }
    }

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

  static Future<List<Expense>> getExpenses({
    bool forceRefresh = false,
    OversightScope? oversightScope,
  }) async {
    final bool isScopedRequest =
        oversightScope != null && !oversightScope.isConsolidated;
    final user = currentUser;
    if (user == null) {
      return isScopedRequest
          ? const <Expense>[]
          : LocalCacheService.getCachedExpenses();
    }

    _ensureMemoryCacheOwner(user.id);
    if (isScopedRequest) {
      final epoch = WorkspaceService.cacheEpoch;
      return _fetchExpensesFromNetwork(
        user,
        forceRefresh: forceRefresh,
        epoch: epoch,
        oversightScope: oversightScope,
      );
    }

    if (!forceRefresh && _memExpenses != null && _isFresh(_memExpensesAt)) {
      return _memExpenses!;
    }
    if (!forceRefresh && _inFlightExpenses != null) {
      return _inFlightExpenses!;
    }

    final epoch = WorkspaceService.cacheEpoch;
    final future = _fetchExpensesFromNetwork(
      user,
      forceRefresh: forceRefresh,
      epoch: epoch,
    );
    _inFlightExpenses = future;
    try {
      final result = await future;
      if (epoch == WorkspaceService.cacheEpoch && currentUser?.id == user.id) {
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
    required int epoch,
    OversightScope? oversightScope,
  }) async {
    final bool isScopedRequest =
        oversightScope != null && !oversightScope.isConsolidated;
    try {
      final ws = await WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh);

      if (ws != null && ws.id.isNotEmpty && !ws.canViewExpenses && !ws.canViewAllExpenses) {
        if (!isScopedRequest &&
            epoch == WorkspaceService.cacheEpoch &&
            currentUser?.id == user.id) {
          await LocalCacheService.saveExpenses(const []);
        }
        return const <Expense>[];
      }

      final bool applyOwnerOversight = ws != null &&
          ws.id.isNotEmpty &&
          ws.isOwner &&
          isScopedRequest &&
          oversightScope.appliesToWorkspace(ws.id);
      final String ownerUid = (ws?.ownerUserId != null && ws!.ownerUserId!.trim().isNotEmpty)
          ? ws.ownerUserId!.trim()
          : user.id;

      Future<dynamic> runQuery(String columns) {
        var query = client
            .from('expenses')
            .select(columns)
            .isFilter('deleted_at', null);

        if (ws != null && ws.id.isNotEmpty) {
          query = query.eq('business_profile_id', ws.id);
          if (applyOwnerOversight) {
            if (oversightScope.isMember) {
              query = query.eq('created_by', oversightScope.memberId!.trim());
            } else {
              query = query.eq('created_by', ownerUid);
            }
          } else if (!ws.canViewAllExpenses) {
            query = query.eq('created_by', user.id);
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

      var exps = (res as List)
          .whereType<Map>()
          .map((row) => Expense.fromMap(Map<String, dynamic>.from(row)))
          .toList();
      if (applyOwnerOversight) {
        exps = exps
            .where((exp) => matchesOversightScope(
                  scope: oversightScope,
                  ownerUserId: ownerUid,
                  createdBy: exp.createdBy,
                  recordUserId: null,
                ))
            .toList();
      }
      if (!applyOwnerOversight &&
          !isScopedRequest &&
          epoch == WorkspaceService.cacheEpoch &&
          currentUser?.id == user.id) {
        await LocalCacheService.saveExpenses(exps);
      }
      return exps;
    } catch (e) {
      final cached = LocalCacheService.getCachedExpenses();
      if (isScopedRequest) {
        return cached
            .where((exp) => matchesOversightScope(
                  scope: oversightScope,
                  ownerUserId: user.id,
                  createdBy: exp.createdBy,
                  recordUserId: null,
                ))
            .toList();
      }
      return cached;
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

    final ws = await _getActiveWorkspaceForGuard();
    if (ws != null && !ws.canManageExpenses && !ws.canManageAllExpenses) {
      throw WorkspaceValidationException(
        'Your workspace role (${ws.displayRole}) does not have permission to record expenses.',
      );
    }

    final profile = await getUserProfile();
    final id = const Uuid().v4();

    final expense = Expense(
      id: id,
      businessProfileId: profile?.activeBusinessProfileId,
      createdBy: user.id,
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
    map['source_platform'] = _sourcePlatform;

    await _insertWithOptionalColumns('expenses', map);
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
    final user = currentUser;
    if (user == null) throw Exception('User not authenticated');

    final ws = await _getActiveWorkspaceForGuard();
    if (ws != null) {
      Map<String, dynamic>? existing;
      try {
        existing = await client
            .from('expenses')
            .select('created_by')
            .eq('id', expenseId)
            .maybeSingle();
      } catch (_) {}
      final creatorId = existing?['created_by']?.toString();
      if (!ws.canEditExpense(creatorId, user.id)) {
        throw WorkspaceValidationException(
          'Your workspace role (${ws.displayRole}) does not have permission to delete this expense.',
        );
      }
    }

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

    final epoch = WorkspaceService.cacheEpoch;
    final future = _fetchReceiptsFromNetwork(
      user,
      forceRefresh: forceRefresh,
      epoch: epoch,
    );
    _inFlightReceipts = future;
    try {
      final result = await future;
      if (epoch == WorkspaceService.cacheEpoch && currentUser?.id == user.id) {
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
    required int epoch,
  }) async {
    try {
      final results = await Future.wait<dynamic>([
        WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh).catchError((_) => null),
        getInvoices(forceRefresh: forceRefresh),
      ]);
      final ws = results[0] as WorkspaceSummary?;
      final invoices = results[1] as List<Invoice>;

      if (ws != null && ws.id.isNotEmpty && !ws.canViewInvoices && !ws.canViewAllInvoices) {
        if (epoch == WorkspaceService.cacheEpoch && currentUser?.id == user.id) {
          await LocalCacheService.saveReceipts(const []);
        }
        return const <Receipt>[];
      }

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
            query = query.eq('business_profile_id', ws.id);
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
        final recNum = formatReceiptNumber(inv.invoiceNumber, year: inv.createdAt.year);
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
      if (epoch == WorkspaceService.cacheEpoch && currentUser?.id == user.id) {
        await LocalCacheService.saveReceipts(receipts);
      }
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

    final ws = await _getActiveWorkspaceForGuard();
    if (ws != null && !ws.canRecordPayments) {
      throw WorkspaceValidationException(
        'Your workspace role (${ws.displayRole}) does not have permission to record payments or issue receipts.',
      );
    }

    final profile = await getUserProfile();
    final effectiveBizId =
        invoice.businessProfileId ?? ws?.id ?? profile?.activeBusinessProfileId;

    // 1. Mark invoice as paid
    await client.from('invoices').update({
      'status': 'paid',
      'amount_paid': invoice.totalAmount,
      'balance_due': 0.0,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', invoice.id);

    // 2. Compute clean receipt number (never duplicates year prefix)
    final receiptNumber = formatReceiptNumber(
      invoice.invoiceNumber,
      year: DateTime.now().year,
    );

    final receiptId = const Uuid().v4();
    final paymentId = const Uuid().v4();

    // 3. Attempt insert into invoice_payments
    try {
      await client.from('invoice_payments').insert({
        'id': paymentId,
        if (effectiveBizId != null && effectiveBizId.isNotEmpty)
          'business_profile_id': effectiveBizId,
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
      if (effectiveBizId != null && effectiveBizId.isNotEmpty)
        'business_profile_id': effectiveBizId,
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
      'source_platform': _sourcePlatform,
    };

    try {
      await _insertWithOptionalColumns('receipts', receiptData);
    } catch (_) {}

    WorkspaceService.logWorkspaceActivity(
      businessProfileId: effectiveBizId,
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
      businessProfileId: effectiveBizId,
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
        createdBy: invoice.createdBy,
        createdByNameSnapshot: invoice.createdByNameSnapshot,
        businessProfileId: effectiveBizId,
      );
      cached[idx] = updated;
      LocalCacheService.saveInvoices(cached);
    }
    _invalidateInvoicesCache();
    _invalidateReceiptsCache();

    return receipt;
  }
}
