import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../models/customer.dart';
import '../models/expense.dart';
import '../models/invoice.dart';
import '../models/quotation.dart';
import '../models/user_profile.dart';
import '../services/supabase_service.dart';
import '../services/local_cache_service.dart';
import '../services/notification_service.dart';
import '../services/reconciliation_service.dart';
import 'create_invoice_screen.dart';
import 'create_quotation_screen.dart';
import 'customers_screen.dart';
import 'expenses_screen.dart';
import 'invoice_detail_screen.dart';
import 'invoices_screen.dart';
import 'pending_reconciliation_screen.dart';
import 'quotations_screen.dart';
import '../widgets/plan_upgrade_dialog.dart';

class DashboardScreen extends StatefulWidget {
  final void Function(int tabIndex)? onNavigateToTab;

  const DashboardScreen({super.key, this.onNavigateToTab});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> with WidgetsBindingObserver {
  UserProfile? _profile;
  List<Invoice> _invoices = [];
  List<Quotation> _quotations = [];
  List<Customer> _customers = [];
  List<Expense> _expenses = [];
  bool _isLoading = true;
  bool _isReconciliationOpen = false;
  bool _permissionsRequested = false;
  ReconciliationCheckResult? _reconciliationStatus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    InvoiceNotificationService.tappedPayload.addListener(_onNotificationTapped);

    // Instant cache hydration: display real business metrics with 0ms flicker on app start
    _profile = LocalCacheService.getCachedUserProfile();
    _invoices = LocalCacheService.getCachedInvoices();
    _quotations = LocalCacheService.getCachedQuotations();
    _customers = LocalCacheService.getCachedCustomers();
    _expenses = LocalCacheService.getCachedExpenses();
    final hasCachedData = _profile != null || _invoices.isNotEmpty;
    _isLoading = !hasCachedData;

    final userId = SupabaseService.currentUser?.id ?? '';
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

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    InvoiceNotificationService.tappedPayload.removeListener(_onNotificationTapped);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _loadAllDashboardData(silent: true);
    }
  }

  void _onNotificationTapped() {
    final payload = InvoiceNotificationService.tappedPayload.value;
    if (payload == null) return;
    InvoiceNotificationService.tappedPayload.value = null;
    if (!mounted) return;
    _openReconciliationFlow(forceOverride: false);
  }

  Future<void> _loadAllDashboardData({bool silent = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() => _isLoading = true);
    }

    try {
      final results = await Future.wait([
        SupabaseService.getUserProfile(),
        SupabaseService.getInvoices(),
        SupabaseService.getQuotations(),
        SupabaseService.getCustomers(),
        SupabaseService.getExpenses(),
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
          _reconciliationStatus = evalResult;
          _isLoading = false;
        });

        if (userId.isNotEmpty) {
          _syncNotificationsAndEnforceWeeklyCheck(
            userId: userId,
            invoices: loadedInvoices,
            evalResult: evalResult!,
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
  }) async {
    if (!_permissionsRequested) {
      _permissionsRequested = true;
      await InvoiceNotificationService.requestPermissions();
    }

    await InvoiceNotificationService.syncInvoiceNotifications(
      invoices: invoices,
      userId: userId,
    );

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

  // --- Financial Computations ---
  double get _totalBilled => _invoices
      .where((inv) => !inv.isCancelled)
      .fold(0.0, (acc, inv) => acc + inv.totalAmount);

  double get _totalCollected => _invoices.fold(0.0, (acc, inv) {
        if (inv.isPaid) return acc + inv.totalAmount;
        return acc + inv.amountPaid;
      });

  double get _totalOutstanding => _invoices.fold(0.0, (acc, inv) {
        if (!inv.isOpenUnpaid) return acc;
        return acc + inv.balanceDue;
      });

  double get _totalExpenses => _expenses.fold(0.0, (acc, exp) => acc + exp.amount);

  double get _itemCosts => _invoices.fold(0.0, (acc, inv) => acc + inv.totalCost);

  double get _netProfit => _totalCollected - _totalExpenses - _itemCosts;

  double get _collectionRate => _totalBilled > 0 ? (_totalCollected / _totalBilled).clamp(0.0, 1.0) : 0.0;

  List<Invoice> get _overdueInvoices =>
      _invoices.where((inv) => WeeklyReconciliationService.isDueOrOverdue(inv)).toList();

  List<Invoice> get _unpaidInvoices => _invoices.where((inv) => !inv.isPaid).toList();

  double get _overdueAmount => _overdueInvoices.fold(
      0.0, (acc, inv) => acc + (inv.balanceDue > 0 ? inv.balanceDue : inv.totalAmount));

  void _navigateToInvoices() {
    if (widget.onNavigateToTab != null) {
      widget.onNavigateToTab!(1);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const InvoicesScreen()),
      ).then((_) => _loadAllDashboardData());
    }
  }

  void _navigateToQuotes() {
    if (widget.onNavigateToTab != null) {
      widget.onNavigateToTab!(2);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const QuotationsScreen()),
      ).then((_) => _loadAllDashboardData());
    }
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
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  profile.logoUrl!,
                  width: 36,
                  height: 36,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => _buildLogoFallback(profile),
                ),
              )
            else
              _buildLogoFallback(profile),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    profile?.businessName ?? 'Executive Dashboard',
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: AppConstants.slate900,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Financial Overview & Operations',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      color: AppConstants.slate500,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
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
                  right: 6,
                  top: 6,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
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
            icon: _isLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppConstants.primary),
                  )
                : const Icon(Icons.refresh_rounded, color: AppConstants.slate700),
            tooltip: 'Refresh Dashboard',
            onPressed: _isLoading ? null : _loadAllDashboardData,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadAllDashboardData,
        color: AppConstants.primary,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Subscription & Business Status Banner
              _buildTierBanner(profile),
              const SizedBox(height: 16),

              // 2. Quick Action Shortcut Pills
              _buildQuickActions(),
              const SizedBox(height: 20),

              // 3. Financial KPI Overview Section Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'FINANCIAL OVERVIEW',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: AppConstants.slate500,
                    ),
                  ),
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
              const SizedBox(height: 10),

              // 4. 2x2 Financial KPI Grid
              _buildFinancialGrid(),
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
                  Text(
                    'RECENT INVOICES',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: AppConstants.slate500,
                    ),
                  ),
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
                          'View All (${_invoices.length})',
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

  Widget _buildTierBanner(UserProfile? profile) {
    final isUnlimited = profile?.isUnlimited ?? false;
    final isPayAsYouGo = profile?.isPayAsYouGo ?? false;
    final int remaining = isUnlimited
        ? 999
        : (isPayAsYouGo
            ? (profile?.paymentUnits ?? 0)
            : (3 - _invoices.length).clamp(0, 3));

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          if (!isUnlimited) {
            PlanUpgradeDialog.show(context);
          } else {
            AppConstants.launchWebPricing();
          }
        },
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isUnlimited
                  ? [const Color(0xFF0F172A), const Color(0xFF1E293B)]
                  : [const Color(0xFFECFDF5), const Color(0xFFD1FAE5)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isUnlimited
                  ? const Color(0xFF334155)
                  : AppConstants.primary.withValues(alpha: 0.2),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: isUnlimited
                      ? AppConstants.primary.withValues(alpha: 0.2)
                      : AppConstants.primary,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isUnlimited ? Icons.stars_rounded : Icons.bolt_rounded,
                  color: isUnlimited ? AppConstants.primaryLight : Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile?.planTitle ?? (isUnlimited ? 'Pro Unlimited Plan' : 'Free Starter Plan'),
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: isUnlimited ? Colors.white : AppConstants.slate900,
                      ),
                    ),
                    Text(
                      isUnlimited
                          ? 'Unlimited invoices, quotes & WhatsApp delivery'
                          : (isPayAsYouGo
                              ? '$remaining paid units remaining · Top up anytime'
                              : '$remaining of 3 starter invoices remaining'),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        color: isUnlimited ? AppConstants.slate300 : AppConstants.slate600,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isUnlimited)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppConstants.primary,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: AppConstants.primary.withValues(alpha: 0.3),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Upgrade ↗',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w800,
                          fontSize: 11,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppConstants.primary,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'ACTIVE',
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w800,
                      fontSize: 10,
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
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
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
          _buildActionButton(
            label: 'Clients CRM',
            icon: Icons.people_alt_outlined,
            color: const Color(0xFF7C3AED),
            onTap: _navigateToCustomers,
          ),
          const SizedBox(width: 10),
          _buildActionButton(
            label: 'Log Expense',
            icon: Icons.account_balance_wallet_outlined,
            color: const Color(0xFFEA580C),
            onTap: _navigateToExpenses,
          ),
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

  Widget _buildFinancialGrid() {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                title: 'Total Invoiced',
                amount: _totalBilled,
                subtitle: '${_invoices.length} invoices generated',
                icon: Icons.receipt_long_rounded,
                color: const Color(0xFF0284C7),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMetricCard(
                title: 'Cash Collected',
                amount: _totalCollected,
                subtitle: '${_invoices.where((i) => i.isPaid).length} paid in full',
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
                subtitle: '${_invoices.where((i) => i.isPending || i.isOverdue).length} awaiting payment',
                icon: Icons.pending_actions_rounded,
                color: const Color(0xFFD97706),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMetricCard(
                title: 'Realized Profit',
                amount: _netProfit,
                subtitle: 'After costs & expenses',
                icon: Icons.trending_up_rounded,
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
              Text(
                title,
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w600,
                  fontSize: 11,
                  color: AppConstants.slate500,
                ),
              ),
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
              AppConstants.formatCurrency(amount),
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
              Text(
                'Collection Rate & Cashflow Health',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                  color: AppConstants.slate800,
                ),
              ),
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
                    'Collected: ${AppConstants.formatCurrency(_totalCollected)}',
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
                    'Due: ${AppConstants.formatCurrency(_totalOutstanding)}',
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
                      '${_overdueInvoices.length} Due / Overdue (${AppConstants.formatCurrency(_overdueAmount)})',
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
    final pendingQuotes = _quotations.where((q) => q.status.toLowerCase() != 'converted').length;

    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: _navigateToQuotes,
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
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.request_quote_rounded, color: Color(0xFF2563EB), size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Quotations',
                          style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                            color: AppConstants.slate900,
                          ),
                        ),
                        Text(
                          '$pendingQuotes active quotes',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10,
                            color: AppConstants.slate500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, size: 16, color: AppConstants.slate400),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: InkWell(
            onTap: _navigateToCustomers,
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
                      color: const Color(0xFFF5F3FF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.people_alt_rounded, color: Color(0xFF7C3AED), size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Client CRM',
                          style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                            color: AppConstants.slate900,
                          ),
                        ),
                        Text(
                          '${_customers.length} total clients',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10,
                            color: AppConstants.slate500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, size: 16, color: AppConstants.slate400),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRecentInvoicesList() {
    if (_invoices.isEmpty) {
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
              'No Invoices Yet',
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: AppConstants.slate700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Tap "+ New Invoice" to issue your first professional invoice.',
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

    final recent = _invoices.take(4).toList();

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
            const SizedBox(width: 8),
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
              Text(
                invoice.invoiceNumber,
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w600,
                  fontSize: 11,
                  color: AppConstants.slate500,
                ),
              ),
              Text(
                invoice.formatAmount(invoice.totalAmount),
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                  color: AppConstants.slate900,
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
