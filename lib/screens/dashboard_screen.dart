import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../models/customer.dart';
import '../models/expense.dart';
import '../models/invoice.dart';
import '../models/quotation.dart';
import '../models/receipt.dart';
import '../models/admin_message.dart';
import '../models/user_profile.dart';
import '../models/workspace_team.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/local_cache_service.dart';
import '../services/notification_service.dart';
import '../services/reconciliation_service.dart';
import '../services/admin_messages_service.dart';
import 'create_invoice_screen.dart';
import 'create_quotation_screen.dart';
import 'customers_screen.dart';
import 'expenses_screen.dart';
import 'invoice_detail_screen.dart';
import 'invoices_screen.dart';
import 'messages_screen.dart';
import 'pending_reconciliation_screen.dart';
import 'quotations_screen.dart';
import 'receipts_screen.dart';
import 'team_workspace_screen.dart';
import '../widgets/cached_business_logo.dart';
import '../widgets/plan_upgrade_dialog.dart';

class DashboardScreen extends StatefulWidget {
  final void Function(int tabIndex)? onNavigateToTab;

  const DashboardScreen({super.key, this.onNavigateToTab});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _CurrencySummary {
  final String currency;
  double billed = 0.0;
  double collected = 0.0;
  double outstanding = 0.0;
  double itemCosts = 0.0;
  double expenses = 0.0;
  double overdueAmount = 0.0;
  int invoiceCount = 0;
  int paidCount = 0;
  int awaitingCount = 0;
  int overdueCount = 0;
  int quoteCount = 0;
  int openQuoteCount = 0;
  double quoteTotal = 0.0;
  int receiptCount = 0;
  double receiptTotal = 0.0;

  _CurrencySummary(this.currency);

  double get netProfit => collected - expenses - itemCosts;
  double get collectionRate => billed > 0 ? (collected / billed).clamp(0.0, 1.0) : 0.0;
}

class _DashboardScreenState extends State<DashboardScreen> with WidgetsBindingObserver {
  UserProfile? _profile;
  WorkspaceSummary? _activeWorkspace;
  List<Invoice> _invoices = [];
  List<Quotation> _quotations = [];
  List<Receipt> _receipts = [];
  List<Customer> _customers = [];
  List<Expense> _expenses = [];
  List<AdminMessage> _adminMessages = [];
  final Set<String> _dismissedAnnouncementIds = <String>{};
  bool _isLoading = true;
  bool _isReconciliationOpen = false;
  bool _permissionsRequested = false;
  ReconciliationCheckResult? _reconciliationStatus;

  int get _unreadAdminMessageCount =>
      _adminMessages.where((m) => !m.isRead).length;

  AdminMessage? get _bannerAdminMessage {
    final unread = _adminMessages
        .where((m) => !m.isRead && !_dismissedAnnouncementIds.contains(m.id))
        .toList();
    if (unread.isEmpty) return null;
    for (final m in unread) {
      if (m.category == 'urgent' || m.category == 'maintenance') {
        return m;
      }
    }
    return unread.first;
  }

  // Multi-currency filter ('ALL' or ISO currency code like 'NGN', 'USD', 'GBP')
  String _selectedCurrency = 'ALL';
  List<String> _availableCurrencies = const ['NGN'];
  Map<String, _CurrencySummary> _currencySummaries = {};

  // Global unpaid/overdue lists (for bell badge & weekly verification across all currencies)
  List<Invoice> _overdueInvoices = const [];
  List<Invoice> _unpaidInvoices = const [];

  String get _effectiveCurrencyFilter =>
      _selectedCurrency == 'ALL' || _availableCurrencies.contains(_selectedCurrency)
          ? _selectedCurrency
          : 'ALL';

  /// Currency displayed in the 2x2 KPI cards (never mixes USD + NGN in the same number).
  String get _displayCurrency {
    if (_effectiveCurrencyFilter != 'ALL') return _effectiveCurrencyFilter;
    return _availableCurrencies.isNotEmpty ? _availableCurrencies.first : 'NGN';
  }

  _CurrencySummary get _activeSummary =>
      _currencySummaries[_displayCurrency] ?? _CurrencySummary(_displayCurrency);

  double get _totalBilled => _activeSummary.billed;
  double get _totalCollected => _activeSummary.collected;
  double get _totalOutstanding => _activeSummary.outstanding;
  double get _netProfit => _activeSummary.netProfit;
  double get _collectionRate => _activeSummary.collectionRate;

  void _recomputeMetrics() {
    final map = <String, _CurrencySummary>{};
    _CurrencySummary bucket(String raw) {
      final code = raw.trim().toUpperCase().isEmpty ? 'NGN' : raw.trim().toUpperCase();
      return map.putIfAbsent(code, () => _CurrencySummary(code));
    }

    final overdue = <Invoice>[];
    final unpaid = <Invoice>[];

    for (final inv in _invoices) {
      final s = bucket(inv.currency);
      s.invoiceCount++;
      if (!inv.isCancelled) {
        s.billed += inv.totalAmount;
      }
      if (inv.isPaid) {
        s.collected += inv.totalAmount;
        s.paidCount++;
      } else {
        s.collected += inv.amountPaid;
        unpaid.add(inv);
      }
      if (inv.isPending || inv.isOverdue) {
        s.awaitingCount++;
      }
      if (inv.isOpenUnpaid) {
        s.outstanding += inv.balanceDue;
      }
      s.itemCosts += inv.totalCost;
      if (WeeklyReconciliationService.isDueOrOverdue(inv)) {
        overdue.add(inv);
        s.overdueCount++;
        s.overdueAmount += inv.balanceDue > 0 ? inv.balanceDue : inv.totalAmount;
      }
    }

    for (final q in _quotations) {
      final s = bucket(q.currency);
      s.quoteCount++;
      s.quoteTotal += q.totalAmount;
      if (!q.isConverted) {
        s.openQuoteCount++;
      }
    }

    for (final r in _receipts) {
      final s = bucket(r.currency);
      s.receiptCount++;
      s.receiptTotal += r.amount;
    }

    for (final exp in _expenses) {
      final s = bucket(exp.currency);
      s.expenses += exp.amount;
    }

    final currencies = map.keys.toList()
      ..sort((a, b) {
        if (a == 'NGN') return -1;
        if (b == 'NGN') return 1;
        return a.compareTo(b);
      });

    _currencySummaries = map;
    _availableCurrencies = currencies.isEmpty ? const ['NGN'] : currencies;
    _overdueInvoices = overdue;
    _unpaidInvoices = unpaid;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    InvoiceNotificationService.tappedPayload.addListener(_onNotificationTapped);
    WorkspaceService.workspaceVersion.addListener(_onWorkspaceChanged);

    final userId = SupabaseService.currentUser?.id ?? '';

    // Instant cache hydration (scoped strictly to current user so accounts never bleed)
    _profile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    if (_profile != null) {
      _invoices = LocalCacheService.getCachedInvoices();
      _quotations = LocalCacheService.getCachedQuotations();
      _receipts = LocalCacheService.getCachedReceipts();
      _customers = LocalCacheService.getCachedCustomers();
      _expenses = LocalCacheService.getCachedExpenses();
      _adminMessages = LocalCacheService.getCachedAdminMessages();
      _recomputeMetrics();
    }
    final hasCachedData = _profile != null || _invoices.isNotEmpty;
    _isLoading = !hasCachedData;

    if (userId.isNotEmpty && _invoices.isNotEmpty) {
      _reconciliationStatus = WeeklyReconciliationService.evaluateForUser(
        userId: userId,
        invoices: _invoices,
      );
    }

    _loadAllDashboardData(silent: hasCachedData);

    // Handle cold-start notification tap after first frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (InvoiceNotificationService.tappedPayload.value != null) {
        _onNotificationTapped();
      }
    });
  }

  void _onWorkspaceChanged() {
    if (!mounted) return;
    _loadAllDashboardData(silent: false, forceRefresh: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    InvoiceNotificationService.tappedPayload.removeListener(_onNotificationTapped);
    WorkspaceService.workspaceVersion.removeListener(_onWorkspaceChanged);
    super.dispose();
  }

  static const Duration _resumeSyncCooldown = Duration(minutes: 2);
  DateTime? _lastSyncedAt;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      final elapsed = _lastSyncedAt == null
          ? _resumeSyncCooldown
          : DateTime.now().difference(_lastSyncedAt!);
      if (elapsed >= _resumeSyncCooldown) {
        _loadAllDashboardData(silent: true);
      }
    }
  }

  void _onNotificationTapped() {
    final payload = InvoiceNotificationService.tappedPayload.value;
    if (payload == null) return;
    InvoiceNotificationService.tappedPayload.value = null;
    if (!mounted) return;

    final adminMsgId = InvoiceNotificationService.parseAdminMessagePayload(payload);
    if (adminMsgId != null) {
      _openMessagesScreen(initialMessageId: adminMsgId);
      return;
    }

    _openReconciliationFlow(forceOverride: false);
  }

  Future<void> _openMessagesScreen({String? initialMessageId}) async {
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MessagesScreen(
          initialMessageId: initialMessageId,
          profile: _profile,
        ),
      ),
    );
    if (!mounted) return;
    final updated = LocalCacheService.getCachedAdminMessages();
    setState(() => _adminMessages = updated);
  }

  Future<void> _openBannerAdminMessage(AdminMessage msg) async {
    await showAdminMessageReaderSheet(
      context,
      msg,
      onMarkedRead: () {
        if (!mounted) return;
        setState(() {
          _adminMessages = _adminMessages
              .map((m) => m.id == msg.id ? m.copyWith(isRead: true) : m)
              .toList();
        });
      },
    );
  }

  Future<void> _loadAllDashboardData({bool silent = false, bool forceRefresh = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() => _isLoading = true);
    }

    try {
      final results = await Future.wait([
        SupabaseService.getUserProfile(forceRefresh: forceRefresh),
        SupabaseService.getInvoices(forceRefresh: forceRefresh),
        SupabaseService.getQuotations(forceRefresh: forceRefresh),
        SupabaseService.getCustomers(forceRefresh: forceRefresh),
        SupabaseService.getExpenses(forceRefresh: forceRefresh),
        WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh).catchError((_) => null),
        SupabaseService.getReceipts(forceRefresh: forceRefresh),
      ]);

      if (mounted) {
        final loadedInvoices = results[1] as List<Invoice>;
        final userId = SupabaseService.currentUser?.id ?? '';
        ReconciliationCheckResult? evalResult;
        if (userId.isNotEmpty) {
          evalResult = WeeklyReconciliationService.evaluateForUser(
            userId: userId,
            invoices: loadedInvoices,
          );
        }

        setState(() {
          _profile = results[0] as UserProfile?;
          _invoices = loadedInvoices;
          _quotations = results[2] as List<Quotation>;
          _customers = results[3] as List<Customer>;
          _expenses = results[4] as List<Expense>;
          _activeWorkspace = results[5] as WorkspaceSummary?;
          _receipts = results[6] as List<Receipt>;
          _reconciliationStatus = evalResult;
          _recomputeMetrics();
          _lastSyncedAt = DateTime.now();
          _isLoading = false;
        });

        if (userId.isNotEmpty) {
          _syncNotificationsAndEnforceWeeklyCheck(
            userId: userId,
            invoices: loadedInvoices,
            evalResult: evalResult!,
            profile: results[0] as UserProfile?,
            forceRefreshMessages: forceRefresh,
          );
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _syncNotificationsAndEnforceWeeklyCheck({
    required String userId,
    required List<Invoice> invoices,
    required ReconciliationCheckResult evalResult,
    UserProfile? profile,
    bool forceRefreshMessages = false,
  }) async {
    if (!_permissionsRequested) {
      _permissionsRequested = true;
      await InvoiceNotificationService.requestPermissions();
    }

    await InvoiceNotificationService.syncInvoiceNotifications(
      invoices: invoices,
      userId: userId,
    );

    // Sync Admin Broadcast & Direct Messages and notify phone tray for any brand-new unread notice
    try {
      final msgs = await AdminMessagesService.syncAndNotifyNewMessages(
        profile: profile ?? _profile,
        forceRefresh: forceRefreshMessages,
      );
      if (mounted) {
        setState(() => _adminMessages = msgs);
      }
    } catch (_) {}

    if (!mounted) return;

    if (evalResult.isRequired && evalResult.mandatoryInvoices.isNotEmpty && !_isReconciliationOpen) {
      await _openReconciliationFlow(
        forceOverride: true,
        customResult: evalResult,
      );
    }
  }

  Future<void> _openReconciliationFlow({
    required bool forceOverride,
    ReconciliationCheckResult? customResult,
  }) async {
    if (_isReconciliationOpen || !mounted) return;

    final userId = SupabaseService.currentUser?.id ?? '';
    final eval = customResult ??
        WeeklyReconciliationService.evaluateForUser(
          userId: userId,
          invoices: _invoices,
        );

    final targetInvoices = forceOverride
        ? eval.mandatoryInvoices
        : <Invoice>[...eval.dueOrOverdueInvoices, ...eval.otherPendingInvoices];

    if (targetInvoices.isEmpty) {
      if (!forceOverride && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ All caught up! You have no pending invoices to confirm.'),
            backgroundColor: AppConstants.primary,
          ),
        );
      }
      return;
    }

    _isReconciliationOpen = true;
    try {
      final updated = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          fullscreenDialog: forceOverride,
          builder: (_) => PendingReconciliationScreen(
            invoicesToReview: targetInvoices,
            isForced: forceOverride,
            isWeeklyAudit: eval.isWeeklyAuditCycleDue || !forceOverride,
            headline: forceOverride
                ? eval.headline
                : 'Confirm Pending Invoices',
            reason: forceOverride
                ? eval.reason
                : 'Review each pending invoice below and confirm whether it has been paid or is still pending.',
            profile: _profile,
          ),
        ),
      );
      if (updated == true && mounted) {
        await _loadAllDashboardData(silent: true);
      }
    } finally {
      _isReconciliationOpen = false;
    }
  }

  void _navigateToInvoices() {
    if (_effectiveCurrencyFilter != 'ALL') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => InvoicesScreen(initialCurrency: _effectiveCurrencyFilter),
        ),
      ).then((_) => _loadAllDashboardData(silent: true));
      return;
    }
    if (widget.onNavigateToTab != null) {
      widget.onNavigateToTab!(1);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const InvoicesScreen()),
      ).then((_) => _loadAllDashboardData(silent: true));
    }
  }

  void _navigateToQuotes() {
    if (_effectiveCurrencyFilter != 'ALL') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => QuotationsScreen(initialCurrency: _effectiveCurrencyFilter),
        ),
      ).then((_) => _loadAllDashboardData(silent: true));
      return;
    }
    if (widget.onNavigateToTab != null) {
      widget.onNavigateToTab!(2);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const QuotationsScreen()),
      ).then((_) => _loadAllDashboardData(silent: true));
    }
  }

  void _navigateToReceipts() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReceiptsScreen(
          initialCurrency: _effectiveCurrencyFilter == 'ALL' ? null : _effectiveCurrencyFilter,
        ),
      ),
    ).then((_) => _loadAllDashboardData(silent: true));
  }

  void _navigateToExpenses() {
    if (widget.onNavigateToTab != null) {
      widget.onNavigateToTab!(3);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const ExpensesScreen()),
      ).then((_) => _loadAllDashboardData());
    }
  }

  void _navigateToCustomers() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const CustomersScreen()),
    ).then((_) => _loadAllDashboardData());
  }

  void _navigateToTeamWorkspace() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const TeamWorkspaceScreen()),
    ).then((_) => _loadAllDashboardData(silent: true));
  }

  String _dashboardSubtitle(UserProfile? profile) {
    final ws = _activeWorkspace;
    if (profile?.hasActiveBusinessWorkspace == true) {
      if (ws != null && !ws.isOwner) {
        return '${ws.displayRole} · Business Team Workspace';
      }
      final staffCount = profile?.activeTeamMemberCount ?? 0;
      if (staffCount > 0) {
        return 'Business Workspace · Owner · $staffCount staff';
      }
      return 'Business Workspace · Owner';
    }
    if (ws != null && !ws.isOwner) {
      return '${ws.displayRole} · Shared Workspace';
    }
    if (profile?.isProActive == true) {
      return '${profile!.planTitle} · Financial Overview';
    }
    return 'Financial Overview & Operations';
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;

    return Scaffold(
      backgroundColor: AppConstants.slate50,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Row(
          children: [
            if (profile?.logoUrl != null && profile!.logoUrl!.isNotEmpty)
              CachedBusinessLogo(
                url: profile.logoUrl!,
                width: 36,
                height: 36,
                borderRadius: BorderRadius.circular(8),
                fallback: _buildLogoFallback(profile),
              )
            else
              _buildLogoFallback(profile),
            const SizedBox(width: 12),
            Expanded(
              child: GestureDetector(
                onTap: (profile?.hasActiveBusinessWorkspace == true || _activeWorkspace != null)
                    ? _navigateToTeamWorkspace
                    : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _activeWorkspace?.businessName ?? profile?.businessName ?? 'Executive Dashboard',
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: AppConstants.slate900,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      _dashboardSubtitle(profile),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        color: profile?.hasActiveBusinessWorkspace == true
                            ? AppConstants.primaryDark
                            : AppConstants.slate500,
                        fontWeight: profile?.hasActiveBusinessWorkspace == true
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          // Admin Messages & Announcements Inbox Button
          Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                padding: EdgeInsets.zero,
                icon: Icon(
                  _unreadAdminMessageCount > 0
                      ? Icons.campaign_rounded
                      : Icons.campaign_outlined,
                  color: _unreadAdminMessageCount > 0
                      ? AppConstants.primaryDark
                      : AppConstants.slate700,
                ),
                tooltip: 'Messages & Updates',
                onPressed: () => _openMessagesScreen(),
              ),
              if (_unreadAdminMessageCount > 0)
                Positioned(
                  right: 2,
                  top: 4,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
                      decoration: BoxDecoration(
                        color: AppConstants.primary,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: Center(
                        child: Text(
                          _unreadAdminMessageCount > 99 ? '99+' : '$_unreadAdminMessageCount',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                padding: EdgeInsets.zero,
                icon: Icon(
                  _overdueInvoices.isNotEmpty
                      ? Icons.notifications_active_rounded
                      : Icons.notifications_none_rounded,
                  color: _overdueInvoices.isNotEmpty
                      ? const Color(0xFFDC2626)
                      : AppConstants.slate700,
                ),
                tooltip: 'Pending Invoice Checks',
                onPressed: () => _openReconciliationFlow(forceOverride: false),
              ),
              if (_overdueInvoices.isNotEmpty || _unpaidInvoices.isNotEmpty)
                Positioned(
                  right: 2,
                  top: 4,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
                      decoration: BoxDecoration(
                        color: _overdueInvoices.isNotEmpty
                            ? const Color(0xFFDC2626)
                            : const Color(0xFFD97706),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: Center(
                        child: Text(
                          '${_overdueInvoices.isNotEmpty ? _overdueInvoices.length : _unpaidInvoices.length}',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
            padding: EdgeInsets.zero,
            icon: _isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppConstants.primary),
                  )
                : const Icon(Icons.refresh_rounded, color: AppConstants.slate700),
            tooltip: 'Refresh Dashboard',
            onPressed: _isLoading ? null : () => _loadAllDashboardData(forceRefresh: true),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadAllDashboardData(forceRefresh: true),
        color: AppConstants.primary,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 0. Unread Admin Announcement Banner (Tap to read full message)
              if (_bannerAdminMessage != null) ...[
                _buildAdminAnnouncementBanner(_bannerAdminMessage!),
                const SizedBox(height: 14),
              ],

              // 1. Upgrade / Renewal Banner: ONLY shown for Free Starter or when a paid plan has finished/expired.
              //    Completely hidden for active paid users (Business Workspace, Solo Pro, PAYG with units > 0, Admin).
              if (profile != null && profile.shouldShowUpgradeBanner) ...[
                _buildTierBanner(profile),
                const SizedBox(height: 16),
              ],

              // 2. Quick Action Shortcut Pills
              _buildQuickActions(),
              const SizedBox(height: 20),

              // 3. Financial KPI Overview Section Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      _availableCurrencies.length > 1
                          ? 'FINANCIAL OVERVIEW ($_displayCurrency)'
                          : 'FINANCIAL OVERVIEW',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: AppConstants.slate500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Real-Time',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.primary,
                    ),
                  ),
                ],
              ),
              if (_availableCurrencies.length > 1) ...[
                const SizedBox(height: 10),
                _buildCurrencySwitcher(),
              ],
              const SizedBox(height: 10),

              // 4. 2x2 Financial KPI Grid
              _buildFinancialGrid(),
              if (_availableCurrencies.length > 1 && _effectiveCurrencyFilter == 'ALL') ...[
                const SizedBox(height: 12),
                _buildOtherCurrenciesStrip(),
              ],
              const SizedBox(height: 16),

              // 5. Cashflow Health / Collection Rate Bar
              _buildCashflowCard(),
              const SizedBox(height: 14),

              // 6. Weekly Record Verification Health Strip
              if (_unpaidInvoices.isNotEmpty || _reconciliationStatus?.lastAuditAt != null) ...[
                _buildWeeklyAuditStrip(),
                const SizedBox(height: 14),
              ],

              // 7. Due / Overdue Pending Alert (Conditional)
              if (_overdueInvoices.isNotEmpty) ...[
                _buildOverdueBanner(),
                const SizedBox(height: 16),
              ],

              // 7. Operational Snapshot (Quotes & Customers)
              _buildOperationsRow(),
              const SizedBox(height: 24),

              // 8. Recent Invoices Feed
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      _effectiveCurrencyFilter == 'ALL'
                          ? 'RECENT INVOICES'
                          : 'RECENT $_effectiveCurrencyFilter INVOICES',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: AppConstants.slate500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _navigateToInvoices,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'View All (${_effectiveCurrencyFilter == 'ALL' ? _invoices.length : _activeSummary.invoiceCount})',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppConstants.primary,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.arrow_forward_ios, size: 12, color: AppConstants.primary),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _buildRecentInvoicesList(),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLogoFallback(UserProfile? profile) {
    final bizName = profile?.businessName;
    final initial = (bizName != null && bizName.trim().isNotEmpty)
        ? bizName.trim()[0].toUpperCase()
        : 'I';

    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: AppConstants.primary,
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: GoogleFonts.plusJakartaSans(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: 18,
        ),
      ),
    );
  }

  Widget _buildAdminAnnouncementBanner(AdminMessage msg) {
    final visual = adminMessageVisualFor(msg.category);

    return Material(
      color: visual.bg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: () => _openBannerAdminMessage(msg),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 11, 8, 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: visual.border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(visual.icon, size: 18, color: visual.fg),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: visual.fg,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            msg.categoryLabel.toUpperCase(),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            formatAdminMessageTime(msg.createdAt),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: AppConstants.slate500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      msg.title,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppConstants.slate900,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      msg.body,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: AppConstants.slate600,
                        height: 1.35,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Tap to read message →',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: visual.fg,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.close_rounded, size: 18, color: AppConstants.slate500),
                tooltip: 'Dismiss',
                onPressed: () {
                  setState(() => _dismissedAnnouncementIds.add(msg.id));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTierBanner(UserProfile profile) {
    final isPaygFinished = profile.isPayAsYouGo && profile.paymentUnits <= 0;
    final isExpiredSub = profile.isPlanFinished && !isPaygFinished;
    final bool isRenewalAlert = isPaygFinished || isExpiredSub;
    final int remaining = profile.isStarter
        ? (3 - _invoices.length).clamp(0, 3)
        : profile.paymentUnits.clamp(0, 9999);

    final String titleText = isPaygFinished
        ? 'Pay-As-You-Go Units Finished'
        : (isExpiredSub ? 'Your Paid Plan Has Expired' : 'Free Starter Plan');
    final String subtitleText = isPaygFinished
        ? '0 paid units remaining · Top up on web to continue invoicing'
        : (isExpiredSub
            ? 'Renew on web to restore unlimited invoicing & team access'
            : '$remaining of 3 starter invoices remaining');
    final String ctaText = isPaygFinished
        ? 'Top Up ↗'
        : (isExpiredSub ? 'Renew ↗' : 'Upgrade ↗');

    final Color accentColor = isRenewalAlert ? const Color(0xFFD97706) : AppConstants.primary;
    final List<Color> bgGradient = isRenewalAlert
        ? [const Color(0xFFFFFBEB), const Color(0xFFFEF3C7)]
        : [const Color(0xFFECFDF5), const Color(0xFFD1FAE5)];

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => PlanUpgradeDialog.show(
          context,
          title: isRenewalAlert ? titleText : 'Upgrade Your Plan',
          message: isRenewalAlert
              ? subtitleText
              : 'Unlock unlimited invoicing, watermark-free branding, and multi-user Team Workspaces on the web portal.',
        ),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: bgGradient,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: accentColor.withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accentColor,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isRenewalAlert ? Icons.warning_amber_rounded : Icons.bolt_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titleText,
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: AppConstants.slate900,
                      ),
                    ),
                    Text(
                      subtitleText,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        color: AppConstants.slate600,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: accentColor,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: accentColor.withValues(alpha: 0.3),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Text(
                  ctaText,
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActions() {
    final ws = _activeWorkspace;
    final canCreateInvoice = ws == null || ws.canCreateInvoice;
    final canCreateQuote = ws == null || ws.canManageQuotations;
    final canViewExpenses = ws == null || ws.canViewExpenses;
    final showTeamAction = (_profile?.hasActiveBusinessWorkspace == true) ||
        (_profile?.activeTeamMemberCount ?? 0) > 0 ||
        (ws != null && !ws.isOwner);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          if (canCreateInvoice) ...[
            _buildActionButton(
              label: 'New Invoice',
              icon: Icons.add_circle_outline_rounded,
              color: AppConstants.primary,
              onTap: () async {
                final res = await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const CreateInvoiceScreen()),
                );
                if (res == true) _loadAllDashboardData();
              },
            ),
            const SizedBox(width: 10),
          ],
          if (canCreateQuote) ...[
            _buildActionButton(
              label: 'New Quote',
              icon: Icons.request_quote_outlined,
              color: const Color(0xFF2563EB),
              onTap: () async {
                final res = await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const CreateQuotationScreen()),
                );
                if (res == true) _loadAllDashboardData();
              },
            ),
            const SizedBox(width: 10),
          ],
          if (showTeamAction) ...[
            _buildActionButton(
              label: (_profile?.activeTeamMemberCount ?? 0) > 0
                  ? 'Team (${_profile!.activeTeamMemberCount})'
                  : 'Team',
              icon: Icons.groups_rounded,
              color: const Color(0xFF0F766E),
              onTap: _navigateToTeamWorkspace,
            ),
            const SizedBox(width: 10),
          ],
          _buildActionButton(
            label: 'Clients CRM',
            icon: Icons.people_alt_outlined,
            color: const Color(0xFF7C3AED),
            onTap: _navigateToCustomers,
          ),
          if (canViewExpenses) ...[
            const SizedBox(width: 10),
            _buildActionButton(
              label: 'Log Expense',
              icon: Icons.account_balance_wallet_outlined,
              color: const Color(0xFFEA580C),
              onTap: _navigateToExpenses,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActionButton({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      elevation: 0,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.2)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Text(
                label,
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                  color: AppConstants.slate900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCurrencySwitcher() {
    final active = _effectiveCurrencyFilter;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _buildCurrencyPill(
            code: 'ALL',
            label: 'All (${_availableCurrencies.length})',
            isSelected: active == 'ALL',
          ),
          ..._availableCurrencies.map((curr) {
            final sym = AppConstants.getCurrencySymbol(curr);
            final sum = _currencySummaries[curr];
            final docCount = (sum?.invoiceCount ?? 0) + (sum?.quoteCount ?? 0);
            return Padding(
              padding: const EdgeInsets.only(left: 8),
              child: _buildCurrencyPill(
                code: curr,
                label: '$curr ($sym) · $docCount',
                isSelected: active == curr,
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildCurrencyPill({
    required String code,
    required String label,
    required bool isSelected,
  }) {
    return GestureDetector(
      onTap: () => setState(() => _selectedCurrency = code),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppConstants.slate900 : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppConstants.slate900 : AppConstants.slate200,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
            color: isSelected ? Colors.white : AppConstants.slate700,
          ),
        ),
      ),
    );
  }

  Widget _buildOtherCurrenciesStrip() {
    final otherCurrencies = _availableCurrencies.where((c) => c != _displayCurrency).toList();
    if (otherCurrencies.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.currency_exchange_rounded, size: 14, color: Color(0xFF1D4ED8)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'OTHER CURRENCIES (TAP TO VIEW)',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: const Color(0xFF1D4ED8),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: otherCurrencies.map((curr) {
                final s = _currencySummaries[curr] ?? _CurrencySummary(curr);
                final primaryAmt = s.billed > 0
                    ? AppConstants.formatCurrency(s.billed, currency: curr)
                    : (s.quoteTotal > 0
                        ? AppConstants.formatCurrency(s.quoteTotal, currency: curr)
                        : AppConstants.formatCurrency(s.receiptTotal, currency: curr));
                final parts = <String>[
                  if (s.invoiceCount > 0) '${s.invoiceCount} inv',
                  if (s.quoteCount > 0) '${s.quoteCount} qt',
                  if (s.receiptCount > 0) '${s.receiptCount} rec',
                ];
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(
                    onTap: () => setState(() => _selectedCurrency = curr),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFBFDBFE)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                curr,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF1E40AF),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                primaryAmt,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                  color: AppConstants.slate900,
                                ),
                              ),
                            ],
                          ),
                          if (parts.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              parts.join(' · '),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 10,
                                color: AppConstants.slate600,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFinancialGrid() {
    final s = _activeSummary;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                title: 'Total Invoiced',
                amount: _totalBilled,
                currency: _displayCurrency,
                subtitle: '${s.invoiceCount} invoices generated',
                icon: Icons.receipt_long_rounded,
                color: const Color(0xFF0284C7),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMetricCard(
                title: 'Cash Collected',
                amount: _totalCollected,
                currency: _displayCurrency,
                subtitle: '${s.paidCount} paid in full',
                icon: Icons.check_circle_rounded,
                color: AppConstants.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                title: 'Outstanding Due',
                amount: _totalOutstanding,
                currency: _displayCurrency,
                subtitle: '${s.awaitingCount} awaiting payment',
                icon: Icons.pending_actions_rounded,
                color: const Color(0xFFD97706),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: (_activeWorkspace == null || _activeWorkspace!.canViewCostsAndProfit)
                  ? _buildMetricCard(
                      title: 'Realized Profit',
                      amount: _netProfit,
                      currency: _displayCurrency,
                      subtitle: 'After costs & expenses',
                      icon: Icons.trending_up_rounded,
                      color: const Color(0xFF7C3AED),
                    )
                  : _buildMetricCard(
                      title: 'Quotes Pipeline',
                      amount: s.quoteTotal,
                      currency: _displayCurrency,
                      subtitle: '${s.quoteCount} quotations sent',
                      icon: Icons.request_quote_rounded,
                      color: const Color(0xFF7C3AED),
                    ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMetricCard({
    required String title,
    required double amount,
    required String currency,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppConstants.slate200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                    color: AppConstants.slate500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 16, color: color),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              AppConstants.formatCurrency(amount, currency: currency),
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w800,
                fontSize: 18,
                color: AppConstants.slate900,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: AppConstants.slate400,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildCashflowCard() {
    final pct = (_collectionRate * 100).toStringAsFixed(1);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppConstants.slate200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Collection Rate & Cashflow Health',
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: AppConstants.slate800,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$pct%',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                  color: AppConstants.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: _collectionRate,
              minHeight: 8,
              backgroundColor: AppConstants.slate100,
              valueColor: const AlwaysStoppedAnimation<Color>(AppConstants.primary),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Collected: ${AppConstants.formatCurrency(_totalCollected, currency: _displayCurrency)}',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10,
                      color: AppConstants.slate500,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    'Due: ${AppConstants.formatCurrency(_totalOutstanding, currency: _displayCurrency)}',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10,
                      color: AppConstants.slate500,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWeeklyAuditStrip() {
    final status = _reconciliationStatus;
    final needsAction = status?.isRequired == true;
    final nextCheckDate = status?.nextAuditDueAt;
    final subtitle = needsAction
        ? '${status?.mandatoryCount ?? _unpaidInvoices.length} pending invoice(s) awaiting Paid / Pending confirmation'
        : nextCheckDate != null
            ? 'Next mandatory weekly check: ${AppConstants.formatDate(nextCheckDate)}'
            : 'All records verified this week';

    return InkWell(
      onTap: () => _openReconciliationFlow(forceOverride: needsAction),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: needsAction ? const Color(0xFFFFFBEB) : const Color(0xFFF0FDF4),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: needsAction ? const Color(0xFFFDE68A) : const Color(0xFFBBF7D0),
          ),
        ),
        child: Row(
          children: [
            Icon(
              needsAction
                  ? Icons.fact_check_outlined
                  : Icons.verified_rounded,
              color: needsAction ? const Color(0xFFD97706) : AppConstants.primary,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    needsAction
                        ? 'Weekly Record Check Needed'
                        : 'Weekly Records Up to Date',
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      color: needsAction
                          ? const Color(0xFF92400E)
                          : const Color(0xFF166534),
                    ),
                  ),
                  Text(
                    subtitle,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      color: needsAction
                          ? const Color(0xFFB45309)
                          : const Color(0xFF15803D),
                    ),
                  ),
                ],
              ),
            ),
            Text(
              needsAction ? 'Check Now' : 'Review',
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w800,
                fontSize: 12,
                color: needsAction ? const Color(0xFFD97706) : AppConstants.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOverdueBanner() {
    final overdueByCurrency = <String, double>{};
    for (final inv in _overdueInvoices) {
      final curr = inv.currency.trim().toUpperCase();
      overdueByCurrency[curr] = (overdueByCurrency[curr] ?? 0.0) +
          (inv.balanceDue > 0 ? inv.balanceDue : inv.totalAmount);
    }
    final formattedBreakdown = overdueByCurrency.entries
        .map((e) => AppConstants.formatCurrency(e.value, currency: e.key))
        .join(' + ');

    return InkWell(
      onTap: () => _openReconciliationFlow(forceOverride: false),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF2F2),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFFCA5A5)),
        ),
        child: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626), size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${_overdueInvoices.length} Due / Overdue ($formattedBreakdown)',
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        color: const Color(0xFF991B1B),
                      ),
                    ),
                  ),
                  Text(
                    'Due date has arrived. Tap to confirm Paid or Still Pending.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      color: const Color(0xFFB91C1C),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFDC2626),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Confirm',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOperationsRow() {
    final scopedQuotes = _effectiveCurrencyFilter == 'ALL'
        ? _quotations
        : _quotations
            .where((q) => q.currency.trim().toUpperCase() == _effectiveCurrencyFilter)
            .toList();
    final totalQuotes = scopedQuotes.length;
    final openQuotes = scopedQuotes.where((q) => !q.isConverted).length;
    final quoteSubtitle = totalQuotes == 0
        ? '0 quotes'
        : openQuotes == totalQuotes
            ? '$totalQuotes ${totalQuotes == 1 ? 'quote' : 'quotes'}'
            : openQuotes > 0
                ? '$totalQuotes total · $openQuotes open'
                : '$totalQuotes total · converted';

    final scopedReceiptsCount = _effectiveCurrencyFilter == 'ALL'
        ? _receipts.length
        : _receipts
            .where((r) => r.currency.trim().toUpperCase() == _effectiveCurrencyFilter)
            .length;
    final canSeeExpenses = _activeWorkspace == null || _activeWorkspace!.canViewExpenses;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildOperationShortcutCard(
                title: 'Quotations',
                subtitle: quoteSubtitle,
                icon: Icons.request_quote_rounded,
                iconColor: const Color(0xFF2563EB),
                iconBg: const Color(0xFFEFF6FF),
                onTap: _navigateToQuotes,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildOperationShortcutCard(
                title: 'Receipts',
                subtitle: '$scopedReceiptsCount issued',
                icon: Icons.verified_rounded,
                iconColor: AppConstants.primary,
                iconBg: AppConstants.primaryLight,
                onTap: _navigateToReceipts,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _buildOperationShortcutCard(
                title: 'Client CRM',
                subtitle: '${_customers.length} total clients',
                icon: Icons.people_alt_rounded,
                iconColor: const Color(0xFF7C3AED),
                iconBg: const Color(0xFFF5F3FF),
                onTap: _navigateToCustomers,
              ),
            ),
            if (canSeeExpenses) ...[
              const SizedBox(width: 10),
              Expanded(
                child: _buildOperationShortcutCard(
                  title: 'Expenses',
                  subtitle: '${_expenses.length} recorded',
                  icon: Icons.account_balance_wallet_rounded,
                  iconColor: const Color(0xFFD97706),
                  iconBg: const Color(0xFFFEF3C7),
                  onTap: _navigateToExpenses,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildOperationShortcutCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppConstants.slate200),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: iconColor, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: AppConstants.slate900,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    subtitle,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10,
                      color: AppConstants.slate500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 16, color: AppConstants.slate400),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentInvoicesList() {
    final scopedInvoices = _effectiveCurrencyFilter == 'ALL'
        ? _invoices
        : _invoices
            .where((inv) => inv.currency.trim().toUpperCase() == _effectiveCurrencyFilter)
            .toList();

    if (scopedInvoices.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppConstants.slate200),
        ),
        child: Column(
          children: [
            Icon(Icons.receipt_long_outlined, size: 40, color: AppConstants.slate300),
            const SizedBox(height: 10),
            Text(
              _invoices.isEmpty
                  ? 'No Invoices Yet'
                  : 'No $_effectiveCurrencyFilter Invoices Yet',
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: AppConstants.slate700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _invoices.isEmpty
                  ? 'Tap "+ New Invoice" to issue your first professional invoice.'
                  : 'Switch currency filter above or create a new $_effectiveCurrencyFilter invoice.',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                color: AppConstants.slate500,
              ),
            ),
          ],
        ),
      );
    }

    final recent = scopedInvoices.take(5).toList();

    return Column(
      children: recent.map((inv) => _buildRecentInvoiceCard(inv)).toList(),
    );
  }

  Widget _buildRecentInvoiceCard(Invoice invoice) {
    Color statusColor;
    Color statusBg;
    String statusText;

    if (invoice.isPaid) {
      statusColor = AppConstants.primaryDark;
      statusBg = const Color(0xFFD1FAE5);
      statusText = 'PAID';
    } else if (invoice.isOverdue) {
      statusColor = const Color(0xFFDC2626);
      statusBg = const Color(0xFFFEE2E2);
      statusText = 'OVERDUE';
    } else {
      statusColor = const Color(0xFFD97706);
      statusBg = const Color(0xFFFEF3C7);
      statusText = 'PENDING';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppConstants.slate200),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => InvoiceDetailScreen(invoice: invoice),
            ),
          );
          _loadAllDashboardData();
        },
        title: Row(
          children: [
            Expanded(
              child: Text(
                invoice.customerName,
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: AppConstants.slate900,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (invoice.currency.trim().toUpperCase() != 'NGN') ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  invoice.currency.trim().toUpperCase(),
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.w800,
                    fontSize: 9,
                    color: const Color(0xFF1D4ED8),
                  ),
                ),
              ),
            ],
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: statusBg,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                statusText,
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w800,
                  fontSize: 10,
                  color: statusColor,
                ),
              ),
            ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  invoice.invoiceNumber,
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                    color: AppConstants.slate500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    invoice.formatAmount(invoice.totalAmount),
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: AppConstants.slate900,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        trailing: const Icon(Icons.chevron_right, size: 18, color: AppConstants.slate400),
      ),
    );
  }
}
