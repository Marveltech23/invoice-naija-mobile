import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/customer.dart';
import '../models/expense.dart';
import '../models/invoice.dart';
import '../models/quotation.dart';
import '../models/receipt.dart';
import '../models/user_profile.dart';
import '../models/workspace_team.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/local_cache_service.dart';
import '../services/notification_service.dart';
import '../services/reconciliation_service.dart';
import '../services/admin_messages_service.dart';
import '../services/app_refresh_service.dart';
import 'create_invoice_screen.dart';
import 'create_quotation_screen.dart';
import 'customers_screen.dart';
import 'expenses_screen.dart';
import 'invoice_detail_screen.dart';
import 'invoices_screen.dart';
import 'messages_screen.dart';
import 'pending_reconciliation_screen.dart';
import 'pricing_screen.dart';
import 'quotations_screen.dart';
import 'receipts_screen.dart';
import 'team_workspace_screen.dart';
import 'whatsapp_assistant_screen.dart';
import '../widgets/cached_business_logo.dart';
import '../widgets/owner_oversight_filter_bar.dart';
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
  List<WorkspaceMember> _teamMembers = const [];
  OversightScope _oversightScope = const OversightScope.consolidated();
  bool _isLoading = true;
  bool _isScopeLoading = false;
  bool _isConsolidating = false;
  int _loadSeq = 0;
  bool _isReconciliationOpen = false;
  bool _permissionsRequested = false;
  ReconciliationCheckResult? _reconciliationStatus;

  OversightScope get _currentScope {
    final ws = _activeWorkspace;
    if (ws == null || !ws.isOwner || ws.id.isEmpty) {
      return const OversightScope.consolidated();
    }
    return WorkspaceService.getOversightScope(ws.id);
  }

  // Multi-currency filter ('ALL' or ISO currency code like 'NGN', 'USD', 'GBP')
  String _selectedCurrency = 'ALL';
  List<String> _availableCurrencies = const ['NGN'];
  Map<String, _CurrencySummary> _currencySummaries = {};

  // Global unpaid/overdue lists (for bell badge & weekly verification across all currencies)
  List<Invoice> _overdueInvoices = const [];
  List<Invoice> _unpaidInvoices = const [];

  bool get _isRestrictedPendingWorkspace =>
      _activeWorkspace == null && (_profile?.isInvitedTeamMember == true);

  bool get _canCreateInvoice => _activeWorkspace != null
      ? (_activeWorkspace!.canManageInvoices || _activeWorkspace!.canManageAllInvoices)
      : !_isRestrictedPendingWorkspace;

  bool get _canCreateQuote => _activeWorkspace != null
      ? (_activeWorkspace!.canManageQuotations || _activeWorkspace!.canManageAllQuotations)
      : !_isRestrictedPendingWorkspace;

  bool get _canViewExpenses => _activeWorkspace != null
      ? (_activeWorkspace!.canViewExpenses || _activeWorkspace!.canViewAllExpenses)
      : !_isRestrictedPendingWorkspace;

  bool get _canManageExpenses => _activeWorkspace != null
      ? (_activeWorkspace!.canManageExpenses || _activeWorkspace!.canManageAllExpenses)
      : !_isRestrictedPendingWorkspace;

  bool get _canViewCostsAndProfit => _activeWorkspace != null
      ? _activeWorkspace!.canViewCostsAndProfit
      : !_isRestrictedPendingWorkspace;

  bool get _canRecordPayments => _activeWorkspace != null
      ? _activeWorkspace!.canRecordPayments
      : !_isRestrictedPendingWorkspace;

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
    WorkspaceService.oversightScopeNotifier.addListener(_onOversightScopeChanged);
    AppRefreshService.tabRefreshTick.addListener(_onTabRefreshTick);
    AppRefreshService.dataVersion.addListener(_onDataVersionChanged);

    final userId = SupabaseService.currentUser?.id ?? '';

    // Instant cache hydration (scoped strictly to current user so accounts never bleed)
    _profile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    _activeWorkspace = WorkspaceService.getCachedActiveWorkspace();
    _oversightScope = _currentScope;
    if (_profile != null) {
      if (_oversightScope.isConsolidated) {
        _invoices = LocalCacheService.getCachedInvoices();
        _quotations = LocalCacheService.getCachedQuotations();
        _receipts = LocalCacheService.getCachedReceipts();
        _expenses = _canViewExpenses ? LocalCacheService.getCachedExpenses() : [];
      }
      _customers = LocalCacheService.getCachedCustomers();
      final cachedMsgs = LocalCacheService.getCachedAdminMessages();
      AdminMessagesService.unreadCountNotifier.value =
          cachedMsgs.where((m) => !m.isRead).length;
      _recomputeMetrics();
    }
    final hasCachedData =
        _oversightScope.isConsolidated && (_profile != null || _invoices.isNotEmpty);
    _isLoading = !hasCachedData;

    if (userId.isNotEmpty && _oversightScope.isConsolidated && _invoices.isNotEmpty) {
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

  void _onTabRefreshTick() {
    if (!mounted || !AppRefreshService.matchesTab(0)) return;
    _loadAllDashboardData(silent: true, forceRefresh: true);
  }

  void _onDataVersionChanged() {
    if (!mounted) return;
    _loadAllDashboardData(silent: true);
  }

  void _onWorkspaceChanged() {
    if (!mounted || _isConsolidating) return;
    _activeWorkspace = WorkspaceService.getCachedActiveWorkspace();
    _oversightScope = _currentScope;
    _teamMembers = const [];
    _loadAllDashboardData(silent: false, forceRefresh: true);
  }

  void _onOversightScopeChanged() {
    if (!mounted) return;
    final next = _currentScope;
    if (next == _oversightScope) return;
    setState(() {
      _oversightScope = next;
      _isScopeLoading = true;
    });
    _loadAllDashboardData(silent: true);
  }

  void _onSelectOversightScope(OversightScope next) {
    WorkspaceService.setOversightScope(next);
    if (_oversightScope != next && mounted) {
      setState(() {
        _oversightScope = next;
        _isScopeLoading = true;
      });
      _loadAllDashboardData(silent: true);
    }
  }

  Future<void> _handleConsolidate() async {
    final ws = _activeWorkspace;
    if (ws == null || ws.id.isEmpty || _isConsolidating) return;
    setState(() => _isConsolidating = true);
    try {
      await WorkspaceService.consolidateWorkspace(ws.id);
      if (!mounted) return;
      await _loadAllDashboardData(silent: true, forceRefresh: true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Team records consolidated'),
          backgroundColor: AppColors.primary,
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to consolidate team records right now.'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isConsolidating = false);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    InvoiceNotificationService.tappedPayload.removeListener(_onNotificationTapped);
    WorkspaceService.workspaceVersion.removeListener(_onWorkspaceChanged);
    WorkspaceService.oversightScopeNotifier.removeListener(_onOversightScopeChanged);
    AppRefreshService.tabRefreshTick.removeListener(_onTabRefreshTick);
    AppRefreshService.dataVersion.removeListener(_onDataVersionChanged);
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
    // Specific payloads (admin alerts, single invoice/quote, subscription, monthly summary)
    // are routed globally by MainNavigationScreen.
    if (InvoiceNotificationService.parseAdminMessagePayload(payload) != null ||
        InvoiceNotificationService.parseInvoicePayload(payload) != null ||
        InvoiceNotificationService.parseQuotationPayload(payload) != null ||
        InvoiceNotificationService.isSubscriptionPayload(payload) ||
        InvoiceNotificationService.isMonthlySummaryPayload(payload)) {
      return;
    }
    InvoiceNotificationService.tappedPayload.value = null;
    if (!mounted) return;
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
  }

  Future<void> _loadAllDashboardData({bool silent = false, bool forceRefresh = false}) async {
    if (!mounted) return;
    final seq = ++_loadSeq;
    if (!silent) {
      setState(() => _isLoading = true);
    }

    try {
      final ws = await WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh)
          .catchError((_) => _activeWorkspace);
      if (!mounted || seq != _loadSeq) return;

      final allowExpensesFetch =
          ws == null || ws.canViewExpenses || ws.canViewAllExpenses;
      final bool isOwnerWorkspace = ws != null && ws.isOwner && ws.id.isNotEmpty;
      final OversightScope activeScope = isOwnerWorkspace
          ? WorkspaceService.getOversightScope(ws.id)
          : const OversightScope.consolidated();

      final results = await Future.wait<dynamic>([
        SupabaseService.getUserProfile(forceRefresh: forceRefresh),
        SupabaseService.getInvoices(
          forceRefresh: forceRefresh,
          oversightScope: activeScope,
        ),
        SupabaseService.getQuotations(
          forceRefresh: forceRefresh,
          oversightScope: activeScope,
        ),
        SupabaseService.getCustomers(forceRefresh: forceRefresh),
        allowExpensesFetch
            ? SupabaseService.getExpenses(
                forceRefresh: forceRefresh,
                oversightScope: activeScope,
              )
            : Future.value(<Expense>[]),
        SupabaseService.getReceipts(forceRefresh: forceRefresh),
        isOwnerWorkspace
            ? WorkspaceService.getActiveFilterableMembers(
                ws.id,
                forceRefresh: forceRefresh,
              ).catchError((_) => _teamMembers)
            : Future.value(const <WorkspaceMember>[]),
      ]);

      if (!mounted || seq != _loadSeq) return;

      final loadedInvoices = results[1] as List<Invoice>;
      final rawReceipts = results[5] as List<Receipt>;
      final List<Receipt> scopedReceipts;
      if (activeScope.isConsolidated) {
        scopedReceipts = rawReceipts;
      } else {
        final scopedInvoiceIds = loadedInvoices.map((inv) => inv.id).toSet();
        scopedReceipts = rawReceipts
            .where((r) => scopedInvoiceIds.contains(r.invoiceId))
            .toList();
      }
      final loadedMembers = results[6] as List<WorkspaceMember>;

      final userId = SupabaseService.currentUser?.id ?? '';
      ReconciliationCheckResult? evalResult = _reconciliationStatus;
      if (userId.isNotEmpty && activeScope.isConsolidated) {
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
        _activeWorkspace = ws;
        _receipts = scopedReceipts;
        _teamMembers = loadedMembers;
        _oversightScope = activeScope;
        _reconciliationStatus = evalResult;
        _recomputeMetrics();
        _lastSyncedAt = DateTime.now();
        _isLoading = false;
        _isScopeLoading = false;
      });

      if (userId.isNotEmpty && activeScope.isConsolidated && evalResult != null) {
        _syncNotificationsAndEnforceWeeklyCheck(
          userId: userId,
          invoices: loadedInvoices,
          evalResult: evalResult,
          profile: results[0] as UserProfile?,
          forceRefreshMessages: forceRefresh,
        );
      }
    } catch (_) {
      if (mounted && seq == _loadSeq) {
        setState(() {
          _isLoading = false;
          _isScopeLoading = false;
        });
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
      quotations: _quotations,
      profile: profile ?? _profile,
      userId: userId,
    );

    // Sync Admin Broadcast & Direct Messages and notify phone tray + heads-up alert for any new unread alert
    try {
      await AdminMessagesService.syncAndNotifyNewMessages(
        profile: profile ?? _profile,
        forceRefresh: forceRefreshMessages,
      );
    } catch (_) {}

    if (!mounted) return;

    // Never force PendingReconciliationScreen on roles without record_payments permission (e.g. viewer, sales)
    if (_canRecordPayments &&
        evalResult.isRequired &&
        evalResult.mandatoryInvoices.isNotEmpty &&
        !_isReconciliationOpen) {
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
    if (_isReconciliationOpen || !mounted || !_canRecordPayments) return;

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
            content: Text('All caught up. You have no pending invoices to confirm.'),
            backgroundColor: AppColors.primary,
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
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: AppColors.transparent,
        title: Row(
          children: [
            if (profile?.logoUrl != null && profile!.logoUrl!.isNotEmpty)
              CachedBusinessLogo(
                url: profile.logoUrl!,
                width: 36,
                height: 36,
                borderRadius: BorderRadius.circular(10),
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
                      _activeWorkspace?.businessName ?? profile?.businessName ?? 'Dashboard',
                      style: GoogleFonts.figtree(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                        letterSpacing: -0.3,
                        color: AppColors.ink,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      _dashboardSubtitle(profile),
                      style: GoogleFonts.figtree(
                        fontSize: 12,
                        color: profile?.hasActiveBusinessWorkspace == true
                            ? AppColors.primaryDeep
                            : AppColors.muted,
                        fontWeight: FontWeight.w500,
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
          // Admin Alert Notifications & Messages Inbox Button
          ValueListenableBuilder<int>(
            valueListenable: AdminMessagesService.unreadCountNotifier,
            builder: (context, unreadCount, _) {
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.campaign_rounded,
                      color: unreadCount > 0
                          ? AppColors.primaryDeep
                          : AppColors.ink,
                    ),
                    tooltip: 'Alerts & Messages',
                    onPressed: () => _openMessagesScreen(),
                  ),
                  if (unreadCount > 0)
                    Positioned(
                      right: 2,
                      top: 4,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.white, width: 1.5),
                          ),
                          child: Center(
                            child: Text(
                              unreadCount > 99 ? '99+' : '$unreadCount',
                              style: GoogleFonts.figtree(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: AppColors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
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
                      : Icons.notifications_rounded,
                  color: _overdueInvoices.isNotEmpty
                      ? AppColors.danger
                      : AppColors.ink,
                ),
                tooltip: _canRecordPayments ? 'Pending Invoice Checks' : 'View Invoices',
                onPressed: _canRecordPayments
                    ? () => _openReconciliationFlow(forceOverride: false)
                    : _navigateToInvoices,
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
                            ? AppColors.danger
                            : AppColors.warning,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.white, width: 1.5),
                      ),
                      child: Center(
                        child: Text(
                          '${_overdueInvoices.isNotEmpty ? _overdueInvoices.length : _unpaidInvoices.length}',
                          style: GoogleFonts.figtree(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: AppColors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 8),
        ],
        bottom: _isLoading && _profile == null && _invoices.isEmpty
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(
                  minHeight: 2,
                  backgroundColor: AppColors.primaryTint,
                  color: AppColors.primary,
                ),
              )
            : null,
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadAllDashboardData(forceRefresh: true),
        color: AppColors.primary,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (profile != null && profile.shouldShowUpgradeBanner) ...[
                _buildTierBanner(profile),
                const SizedBox(height: 16),
              ],

              _buildQuickActions(),
              const SizedBox(height: 16),

              _buildWhatsAppBannerCard(),
              const SizedBox(height: 16),

              if (_activeWorkspace?.isOwner == true && _teamMembers.isNotEmpty) ...[
                OwnerOversightFilterBar(
                  workspace: _activeWorkspace,
                  scope: _oversightScope,
                  members: _teamMembers,
                  isLoading: _isScopeLoading,
                  isConsolidating: _isConsolidating,
                  onScopeChanged: _onSelectOversightScope,
                  onConsolidate: _handleConsolidate,
                  resourceLabel: 'financial overview',
                ),
                const SizedBox(height: 16),
              ],

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      _availableCurrencies.length > 1
                          ? 'Financial overview ($_displayCurrency)'
                          : 'Financial overview',
                      style: GoogleFonts.figtree(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Live',
                    style: GoogleFonts.figtree(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primaryDeep,
                    ),
                  ),
                ],
              ),
              if (_availableCurrencies.length > 1) ...[
                const SizedBox(height: 12),
                _buildCurrencySwitcher(),
              ],
              const SizedBox(height: 12),

              _buildFinancialGrid(),
              if (_availableCurrencies.length > 1 && _effectiveCurrencyFilter == 'ALL') ...[
                const SizedBox(height: 12),
                _buildOtherCurrenciesStrip(),
              ],
              const SizedBox(height: 12),

              _buildCashflowCard(),
              const SizedBox(height: 12),

              if (_canRecordPayments &&
                  (_unpaidInvoices.isNotEmpty || _reconciliationStatus?.lastAuditAt != null)) ...[
                _buildWeeklyAuditStrip(),
                const SizedBox(height: 12),
              ],

              if (_overdueInvoices.isNotEmpty) ...[
                _buildOverdueBanner(),
                const SizedBox(height: 12),
              ],

              _buildOperationsRow(),
              const SizedBox(height: 24),

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      _effectiveCurrencyFilter == 'ALL'
                          ? 'Recent invoices'
                          : 'Recent $_effectiveCurrencyFilter invoices',
                      style: GoogleFonts.figtree(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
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
                          'View all (${_effectiveCurrencyFilter == 'ALL' ? _invoices.length : _activeSummary.invoiceCount})',
                          style: GoogleFonts.figtree(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryDeep,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right_rounded, size: 16, color: AppColors.primaryDeep),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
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
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: GoogleFonts.figtree(
          color: AppColors.white,
          fontWeight: FontWeight.w800,
          fontSize: 17,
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
        ? 'Pay-As-You-Go units finished'
        : (isExpiredSub ? 'Your paid plan has expired' : 'Free Starter plan');
    final String subtitleText = isPaygFinished
        ? (AppConstants.allowsDirectPaystack
            ? '0 paid units remaining · Top up with Paystack to continue'
            : '0 paid units remaining on your account')
        : (isExpiredSub
            ? (AppConstants.allowsDirectPaystack
                ? 'Renew directly in app to restore invoicing and team access'
                : 'Your paid subscription period has ended')
            : '$remaining of 3 starter invoices remaining');
    final String ctaText = AppConstants.allowsDirectPaystack
        ? (isPaygFinished ? 'Top up' : (isExpiredSub ? 'Renew' : 'Upgrade'))
        : 'Plan Info';

    final Color accentColor = isRenewalAlert ? AppColors.warning : AppColors.primary;
    final Color bgTint = isRenewalAlert ? AppColors.warningTint : AppColors.primaryTint;
    final Color borderColor = isRenewalAlert ? AppColors.warningBorder : AppColors.primaryTintBorder;

    return Material(
      color: bgTint,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () async {
          final upgraded = await PlanUpgradeDialog.show(
            context,
            title: isRenewalAlert
                ? titleText
                : (AppConstants.allowsDirectPaystack ? 'Upgrade your plan' : 'Free Starter Plan'),
            message: isRenewalAlert
                ? subtitleText
                : (AppConstants.allowsDirectPaystack
                    ? 'Upgrade to Pro Unlimited, Business Workspace, or buy invoice units directly via Paystack.'
                    : 'Your Free Starter plan includes 3 lifetime invoices. Accounts with active Pro, Business, or unit packs sync automatically when signed in.'),
            initialFocus: isPaygFinished ? PricingFocus.units : PricingFocus.general,
          );
          if (upgraded == true && mounted) {
            _loadAllDashboardData(silent: false, forceRefresh: true);
          }
        },
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: Icon(
                  isRenewalAlert ? Icons.warning_amber_rounded : Icons.bolt_rounded,
                  color: accentColor,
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
                      style: GoogleFonts.figtree(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitleText,
                      style: GoogleFonts.figtree(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: accentColor,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  ctaText,
                  style: GoogleFonts.figtree(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: AppColors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _navigateToWhatsAppAssistant() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WhatsAppAssistantScreen(
          initialPhone: _profile?.businessPhone ?? '',
          businessProfileId: _activeWorkspace?.id ?? _profile?.activeBusinessProfileId,
        ),
      ),
    );
  }

  Widget _buildWhatsAppBannerCard() {
    return Material(
      color: const Color(0xFFECFDF5),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: _navigateToWhatsAppAssistant,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF25D366).withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: const Color(0xFF25D366),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.chat_rounded,
                  color: AppColors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'WhatsApp Invoice Bot',
                      style: GoogleFonts.figtree(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Chat or send a voice note to create PDF & Image invoices',
                      style: GoogleFonts.figtree(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF0F766E),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF128C7E),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Open',
                      style: GoogleFonts.figtree(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        color: AppColors.white,
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: AppColors.white,
                    ),
                  ],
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
    final canCreateInvoice = _canCreateInvoice;
    final canCreateQuote = _canCreateQuote;
    final canLogExpenses = _canViewExpenses && _canManageExpenses;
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
              icon: Icons.add_rounded,
              isPrimary: true,
              onTap: () async {
                final res = await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const CreateInvoiceScreen()),
                );
                if (res == true) _loadAllDashboardData();
              },
            ),
            const SizedBox(width: 8),
          ],
          _buildActionButton(
            label: 'WhatsApp Bot',
            icon: Icons.chat_rounded,
            onTap: _navigateToWhatsAppAssistant,
          ),
          const SizedBox(width: 8),
          if (canCreateQuote) ...[
            _buildActionButton(
              label: 'New Quote',
              icon: Icons.request_quote_rounded,
              onTap: () async {
                final res = await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const CreateQuotationScreen()),
                );
                if (res == true) _loadAllDashboardData();
              },
            ),
            const SizedBox(width: 8),
          ],
          if (showTeamAction) ...[
            _buildActionButton(
              label: (_profile?.activeTeamMemberCount ?? 0) > 0
                  ? 'Team (${_profile!.activeTeamMemberCount})'
                  : 'Team',
              icon: Icons.groups_rounded,
              onTap: _navigateToTeamWorkspace,
            ),
            const SizedBox(width: 8),
          ],
          _buildActionButton(
            label: 'Clients',
            icon: Icons.people_rounded,
            onTap: _navigateToCustomers,
          ),
          if (canLogExpenses) ...[
            const SizedBox(width: 8),
            _buildActionButton(
              label: 'Log Expense',
              icon: Icons.account_balance_wallet_rounded,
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
    required VoidCallback onTap,
    bool isPrimary = false,
  }) {
    return Material(
      color: isPrimary ? AppColors.primary : AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      elevation: 0,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: isPrimary ? null : Border.all(color: AppColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 18,
                color: isPrimary ? AppColors.white : AppColors.ink,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: GoogleFonts.figtree(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: isPrimary ? AppColors.white : AppColors.ink,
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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.ink : AppColors.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: isSelected ? AppColors.ink : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.figtree(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? AppColors.white : AppColors.inkSoft,
          ),
        ),
      ),
    );
  }

  Widget _buildOtherCurrenciesStrip() {
    final otherCurrencies = _availableCurrencies.where((c) => c != _displayCurrency).toList();
    if (otherCurrencies.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.currency_exchange_rounded, size: 16, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Other currencies',
                  style: GoogleFonts.figtree(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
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
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                curr,
                                style: GoogleFonts.figtree(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primaryDeep,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                primaryAmt,
                                style: GoogleFonts.figtree(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.3,
                                  color: AppColors.ink,
                                ),
                              ),
                            ],
                          ),
                          if (parts.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              parts.join(' · '),
                              style: GoogleFonts.figtree(
                                fontSize: 12,
                                color: AppColors.muted,
                                fontWeight: FontWeight.w500,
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
                title: 'Total invoiced',
                amount: _totalBilled,
                currency: _displayCurrency,
                subtitle: '${s.invoiceCount} invoices',
                icon: Icons.receipt_long_rounded,
                iconBg: AppColors.surfaceMuted,
                iconColor: AppColors.ink,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMetricCard(
                title: 'Cash collected',
                amount: _totalCollected,
                currency: _displayCurrency,
                subtitle: '${s.paidCount} paid in full',
                icon: Icons.check_circle_rounded,
                iconBg: AppColors.primaryTint,
                iconColor: AppColors.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                title: 'Outstanding due',
                amount: _totalOutstanding,
                currency: _displayCurrency,
                subtitle: '${s.awaitingCount} awaiting payment',
                icon: Icons.schedule_rounded,
                iconBg: _totalOutstanding > 0 ? AppColors.warningTint : AppColors.surfaceMuted,
                iconColor: _totalOutstanding > 0 ? AppColors.warning : AppColors.ink,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _canViewCostsAndProfit
                  ? _buildMetricCard(
                      title: 'Net profit',
                      amount: _netProfit,
                      currency: _displayCurrency,
                      subtitle: 'After costs & expenses',
                      icon: Icons.trending_up_rounded,
                      iconBg: AppColors.primaryTint,
                      iconColor: AppColors.primary,
                    )
                  : _buildMetricCard(
                      title: 'Quotes total',
                      amount: s.quoteTotal,
                      currency: _displayCurrency,
                      subtitle: '${s.quoteCount} quotations',
                      icon: Icons.request_quote_rounded,
                      iconBg: AppColors.surfaceMuted,
                      iconColor: AppColors.ink,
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
    required Color iconBg,
    required Color iconColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.flatCard(withShadow: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.figtree(
                    fontWeight: FontWeight.w500,
                    fontSize: 12,
                    color: AppColors.muted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 16, color: iconColor),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              AppConstants.formatCurrency(amount, currency: currency),
              style: GoogleFonts.figtree(
                fontWeight: FontWeight.w800,
                fontSize: 19,
                letterSpacing: -0.5,
                color: AppColors.ink,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: GoogleFonts.figtree(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.muted,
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
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Collection rate',
                  style: GoogleFonts.figtree(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: AppColors.ink,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$pct%',
                style: GoogleFonts.figtree(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  letterSpacing: -0.3,
                  color: AppColors.primaryDeep,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: _collectionRate,
              minHeight: 8,
              backgroundColor: AppColors.surfaceMuted,
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Collected: ${AppConstants.formatCurrency(_totalCollected, currency: _displayCurrency)}',
                    style: GoogleFonts.figtree(
                      fontSize: 12,
                      color: AppColors.muted,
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
                    style: GoogleFonts.figtree(
                      fontSize: 12,
                      color: AppColors.muted,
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
        ? '${status?.mandatoryCount ?? _unpaidInvoices.length} pending invoice(s) need confirmation'
        : nextCheckDate != null
            ? 'Next weekly check: ${AppConstants.formatDate(nextCheckDate)}'
            : 'All records verified this week';

    return InkWell(
      onTap: () => _openReconciliationFlow(forceOverride: needsAction),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: needsAction ? AppColors.warningTint : AppColors.primaryTint,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: needsAction ? AppColors.warningBorder : AppColors.primaryTintBorder,
          ),
        ),
        child: Row(
          children: [
            Icon(
              needsAction ? Icons.fact_check_rounded : Icons.verified_rounded,
              color: needsAction ? AppColors.warning : AppColors.primary,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    needsAction
                        ? 'Weekly record check due'
                        : 'Weekly records up to date',
                    style: GoogleFonts.figtree(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: needsAction ? AppColors.warningDark : AppColors.primaryDeep,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: GoogleFonts.figtree(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: needsAction ? AppColors.warningDark : AppColors.primaryDeep,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              needsAction ? 'Check' : 'Review',
              style: GoogleFonts.figtree(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: needsAction ? AppColors.warningDark : AppColors.primaryDeep,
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
      onTap: _canRecordPayments
          ? () => _openReconciliationFlow(forceOverride: false)
          : _navigateToInvoices,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.dangerTint,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.dangerBorder),
        ),
        child: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: AppColors.danger, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${_overdueInvoices.length} overdue ($formattedBreakdown)',
                      style: GoogleFonts.figtree(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: AppColors.dangerDark,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _canRecordPayments
                        ? 'Tap to confirm Paid or Still Pending.'
                        : 'Tap to review overdue invoices.',
                    style: GoogleFonts.figtree(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.dangerDark,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.danger,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                _canRecordPayments ? 'Confirm' : 'View',
                style: GoogleFonts.figtree(
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                  color: AppColors.white,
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
    final canSeeExpenses = _canViewExpenses;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildOperationShortcutCard(
                title: 'Quotations',
                subtitle: quoteSubtitle,
                icon: Icons.request_quote_rounded,
                iconColor: AppColors.ink,
                iconBg: AppColors.surfaceMuted,
                onTap: _navigateToQuotes,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildOperationShortcutCard(
                title: 'Receipts',
                subtitle: '$scopedReceiptsCount issued',
                icon: Icons.verified_rounded,
                iconColor: AppColors.primary,
                iconBg: AppColors.primaryTint,
                onTap: _navigateToReceipts,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildOperationShortcutCard(
                title: 'Clients',
                subtitle: '${_customers.length} saved',
                icon: Icons.people_rounded,
                iconColor: AppColors.ink,
                iconBg: AppColors.surfaceMuted,
                onTap: _navigateToCustomers,
              ),
            ),
            if (canSeeExpenses) ...[
              const SizedBox(width: 12),
              Expanded(
                child: _buildOperationShortcutCard(
                  title: 'Expenses',
                  subtitle: '${_expenses.length} logged',
                  icon: Icons.account_balance_wallet_rounded,
                  iconColor: AppColors.ink,
                  iconBg: AppColors.surfaceMuted,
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
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: AppTheme.flatCard(),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(10),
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
                    style: GoogleFonts.figtree(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppColors.ink,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    subtitle,
                    style: GoogleFonts.figtree(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.muted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.mutedLight),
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
      final bool isScopedEmpty = _invoices.isEmpty && !_oversightScope.isConsolidated;
      final String scopeOwnerLabel = _oversightScope.isMember
          ? (_oversightScope.memberName ?? 'this member')
          : 'your account';
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
        alignment: Alignment.center,
        decoration: AppTheme.flatCard(),
        child: Column(
          children: [
            const Icon(Icons.receipt_long_rounded, size: 36, color: AppColors.mutedLight),
            const SizedBox(height: 12),
            Text(
              isScopedEmpty
                  ? 'No invoices for $scopeOwnerLabel'
                  : (_invoices.isEmpty
                      ? 'No invoices yet'
                      : 'No $_effectiveCurrencyFilter invoices yet'),
              textAlign: TextAlign.center,
              style: GoogleFonts.figtree(
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              isScopedEmpty
                  ? 'Switch back to All Team to view consolidated workspace invoices.'
                  : (_invoices.isEmpty
                      ? 'No invoices yet. Create your first one.'
                      : 'Switch currency filter above or create a $_effectiveCurrencyFilter invoice.'),
              textAlign: TextAlign.center,
              style: GoogleFonts.figtree(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppColors.muted,
              ),
            ),
            if (isScopedEmpty) ...[
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => _onSelectOversightScope(
                  OversightScope.consolidated(workspaceId: _activeWorkspace?.id),
                ),
                child: const Text('Show All Team'),
              ),
            ],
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
      statusColor = AppColors.primaryDeep;
      statusBg = AppColors.primaryTint;
      statusText = 'PAID';
    } else if (invoice.isOverdue) {
      statusColor = AppColors.dangerDark;
      statusBg = AppColors.dangerTint;
      statusText = 'OVERDUE';
    } else {
      statusColor = AppColors.warningDark;
      statusBg = AppColors.warningTint;
      statusText = 'PENDING';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: AppTheme.flatCard(),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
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
                style: GoogleFonts.figtree(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: AppColors.ink,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (invoice.currency.trim().toUpperCase() != 'NGN') ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: AppTheme.statusChip(background: AppColors.surfaceMuted),
                child: Text(
                  invoice.currency.trim().toUpperCase(),
                  style: GoogleFonts.figtree(
                    fontWeight: FontWeight.w700,
                    fontSize: 10,
                    color: AppColors.inkSoft,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: AppTheme.statusChip(background: statusBg),
              child: Text(
                statusText,
                style: GoogleFonts.figtree(
                  fontWeight: FontWeight.w700,
                  fontSize: 10,
                  color: statusColor,
                ),
              ),
            ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  invoice.invoiceNumber,
                  style: GoogleFonts.figtree(
                    fontWeight: FontWeight.w500,
                    fontSize: 12,
                    color: AppColors.muted,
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
                    style: GoogleFonts.figtree(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      letterSpacing: -0.3,
                      color: AppColors.ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        trailing: const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.mutedLight),
      ),
    );
  }
}
