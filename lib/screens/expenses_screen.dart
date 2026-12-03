import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/expense.dart';
import '../models/invoice.dart';
import '../models/user_profile.dart';
import '../models/workspace_team.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/local_cache_service.dart';
import '../services/app_refresh_service.dart';
import '../widgets/network_error_dialog.dart';
import '../widgets/owner_oversight_filter_bar.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  UserProfile? _profile;
  List<Expense> _expenses = [];
  List<Invoice> _invoices = [];
  WorkspaceSummary? _activeWorkspace;
  List<WorkspaceMember> _teamMembers = const [];
  OversightScope _oversightScope = const OversightScope.consolidated();
  String _timeframe = 'month'; // 'day', 'week', 'month', 'all'
  int _currentTab = 0; // 0: Overview & Profit, 1: Invoices Profit, 2: Expense Log
  String _selectedCategory = 'all';
  bool _isLoading = true;
  bool _isScopeLoading = false;
  bool _isConsolidating = false;
  int _loadSeq = 0;

  OversightScope get _currentScope {
    final ws = _activeWorkspace;
    if (ws == null || !ws.isOwner || ws.id.isEmpty) {
      return const OversightScope.consolidated();
    }
    return WorkspaceService.getOversightScope(ws.id);
  }

  bool get _isRestrictedPendingWorkspace =>
      _activeWorkspace == null && (_profile?.isInvitedTeamMember == true);

  bool get _canViewExpenses => _activeWorkspace != null
      ? (_activeWorkspace!.canViewExpenses || _activeWorkspace!.canViewAllExpenses)
      : !_isRestrictedPendingWorkspace;

  bool get _canManageExpenses => _activeWorkspace != null
      ? (_activeWorkspace!.canManageExpenses || _activeWorkspace!.canManageAllExpenses)
      : !_isRestrictedPendingWorkspace;

  bool _canDeleteExpense(Expense expense) => _activeWorkspace != null
      ? _activeWorkspace!.canEditExpense(expense.createdBy, SupabaseService.currentUser?.id)
      : !_isRestrictedPendingWorkspace;

  final List<Map<String, String>> _categories = [
    {'id': 'all', 'label': 'All expenses'},
    {'id': 'rent', 'label': 'Rent'},
    {'id': 'utilities', 'label': 'Utilities'},
    {'id': 'supplies', 'label': 'Supplies'},
    {'id': 'salaries', 'label': 'Salaries'},
    {'id': 'logistics', 'label': 'Logistics'},
    {'id': 'marketing', 'label': 'Marketing'},
    {'id': 'direct_cogs', 'label': 'COGS'},
    {'id': 'software', 'label': 'Software'},
    {'id': 'maintenance', 'label': 'Repairs'},
    {'id': 'tax', 'label': 'Taxes'},
    {'id': 'other', 'label': 'Other'},
  ];

  @override
  void initState() {
    super.initState();
    WorkspaceService.workspaceVersion.addListener(_onWorkspaceChanged);
    WorkspaceService.oversightScopeNotifier.addListener(_onOversightScopeChanged);
    AppRefreshService.tabRefreshTick.addListener(_onTabRefreshTick);
    AppRefreshService.dataVersion.addListener(_onDataVersionChanged);
    final userId = SupabaseService.currentUser?.id ?? '';
    _profile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    _activeWorkspace = WorkspaceService.getCachedActiveWorkspace();
    _oversightScope = _currentScope;
    _expenses = (_profile != null && _canViewExpenses && _oversightScope.isConsolidated)
        ? LocalCacheService.getCachedExpenses()
        : [];
    _invoices = (_profile != null && _canViewExpenses && _oversightScope.isConsolidated)
        ? LocalCacheService.getCachedInvoices()
        : [];
    final hasData = !_canViewExpenses ||
        (_oversightScope.isConsolidated && (_expenses.isNotEmpty || _invoices.isNotEmpty));
    _isLoading = !hasData;
    _loadData(silent: hasData);
  }

  void _onTabRefreshTick() {
    if (!mounted || !AppRefreshService.matchesTab(3)) return;
    _loadData(silent: true, forceRefresh: true);
  }

  void _onDataVersionChanged() {
    if (!mounted) return;
    _loadData(silent: true);
  }

  void _onWorkspaceChanged() {
    if (!mounted || _isConsolidating) return;
    _activeWorkspace = WorkspaceService.getCachedActiveWorkspace();
    _oversightScope = _currentScope;
    _teamMembers = const [];
    _loadData(silent: false, forceRefresh: true);
  }

  void _onOversightScopeChanged() {
    if (!mounted) return;
    final next = _currentScope;
    if (next == _oversightScope) return;
    setState(() {
      _oversightScope = next;
      _isScopeLoading = true;
    });
    _loadData(silent: true);
  }

  void _onSelectOversightScope(OversightScope next) {
    WorkspaceService.setOversightScope(next);
    if (_oversightScope != next && mounted) {
      setState(() {
        _oversightScope = next;
        _isScopeLoading = true;
      });
      _loadData(silent: true);
    }
  }

  Future<void> _handleConsolidate() async {
    final ws = _activeWorkspace;
    if (ws == null || ws.id.isEmpty || _isConsolidating) return;
    setState(() => _isConsolidating = true);
    try {
      await WorkspaceService.consolidateWorkspace(ws.id);
      if (!mounted) return;
      await _loadData(silent: true, forceRefresh: true);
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
    WorkspaceService.workspaceVersion.removeListener(_onWorkspaceChanged);
    WorkspaceService.oversightScopeNotifier.removeListener(_onOversightScopeChanged);
    AppRefreshService.tabRefreshTick.removeListener(_onTabRefreshTick);
    AppRefreshService.dataVersion.removeListener(_onDataVersionChanged);
    super.dispose();
  }

  Future<void> _loadData({bool silent = false, bool forceRefresh = false}) async {
    final seq = ++_loadSeq;
    if (!silent && mounted) setState(() => _isLoading = true);
    try {
      final ws = await WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh)
          .catchError((_) => _activeWorkspace);
      if (!mounted || seq != _loadSeq) return;

      final allowExpenses = ws == null || ws.canViewExpenses || ws.canViewAllExpenses;
      final bool isOwnerWorkspace = ws != null && ws.isOwner && ws.id.isNotEmpty;
      final OversightScope activeScope = isOwnerWorkspace
          ? WorkspaceService.getOversightScope(ws.id)
          : const OversightScope.consolidated();

      final results = await Future.wait<dynamic>([
        allowExpenses
            ? SupabaseService.getExpenses(
                forceRefresh: forceRefresh,
                oversightScope: activeScope,
              )
            : Future.value(<Expense>[]),
        allowExpenses
            ? SupabaseService.getInvoices(
                forceRefresh: forceRefresh,
                oversightScope: activeScope,
              )
            : Future.value(<Invoice>[]),
        SupabaseService.getUserProfile(forceRefresh: forceRefresh),
        isOwnerWorkspace
            ? WorkspaceService.getActiveFilterableMembers(
                ws.id,
                forceRefresh: forceRefresh,
              ).catchError((_) => _teamMembers)
            : Future.value(const <WorkspaceMember>[]),
      ]);
      if (!mounted || seq != _loadSeq) return;

      setState(() {
        _expenses = results[0] as List<Expense>;
        _invoices = results[1] as List<Invoice>;
        _profile = results[2] as UserProfile?;
        _activeWorkspace = ws;
        _teamMembers = results[3] as List<WorkspaceMember>;
        _oversightScope = activeScope;
        _isLoading = false;
        _isScopeLoading = false;
      });
    } catch (_) {
      if (mounted && seq == _loadSeq) {
        setState(() {
          _isLoading = false;
          _isScopeLoading = false;
        });
      }
    }
  }

  bool _matchesTimeframe(DateTime date, DateTime now, DateTime startOfWeekZero) {
    switch (_timeframe) {
      case 'day':
        return date.year == now.year && date.month == now.month && date.day == now.day;
      case 'week':
        return date.isAfter(startOfWeekZero.subtract(const Duration(seconds: 1)));
      case 'month':
        return date.year == now.year && date.month == now.month;
      case 'all':
      default:
        return true;
    }
  }

  String get _timeframeLabel {
    switch (_timeframe) {
      case 'day':
        return 'Today (Daily)';
      case 'week':
        return 'This Week (Weekly)';
      case 'month':
        return 'This Month (Monthly)';
      case 'all':
      default:
        return 'All Time';
    }
  }

  Future<void> _showAddExpenseDialog() async {
    final descCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final vendorCtrl = TextEditingController();
    String selectedCat = 'supplies';
    DateTime selectedDate = DateTime.now();

    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
            left: 20,
            right: 20,
            top: 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Record expense',
                      style: GoogleFonts.figtree(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('Category', style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink)),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  initialValue: selectedCat,
                  items: _categories.where((c) => c['id'] != 'all').map((c) {
                    return DropdownMenuItem(value: c['id'], child: Text(c['label']!));
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) setModalState(() => selectedCat = val);
                  },
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: AppColors.background,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                  ),
                ),
                const SizedBox(height: 12),
                Text('Amount spent (₦) *', style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink)),
                const SizedBox(height: 6),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: GoogleFonts.figtree(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.ink),
                  decoration: InputDecoration(
                    hintText: 'e.g. 25000',
                    isDense: true,
                    filled: true,
                    fillColor: AppColors.background,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                  ),
                ),
                const SizedBox(height: 12),
                Text('Description *', style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink)),
                const SizedBox(height: 6),
                TextField(
                  controller: descCtrl,
                  style: GoogleFonts.figtree(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.ink),
                  decoration: InputDecoration(
                    hintText: 'e.g. Office electricity token, fuel',
                    isDense: true,
                    filled: true,
                    fillColor: AppColors.background,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                  ),
                ),
                const SizedBox(height: 12),
                Text('Vendor (optional)', style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink)),
                const SizedBox(height: 6),
                TextField(
                  controller: vendorCtrl,
                  style: GoogleFonts.figtree(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.ink),
                  decoration: InputDecoration(
                    hintText: 'e.g. IKEDC, Mobil station',
                    isDense: true,
                    filled: true,
                    fillColor: AppColors.background,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: () async {
                      final desc = descCtrl.text.trim();
                      final amount = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                      if (desc.isEmpty || amount <= 0) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Please enter a valid description and amount')),
                        );
                        return;
                      }

                      try {
                        await SupabaseService.createExpense(
                          category: selectedCat,
                          description: desc,
                          amount: amount,
                          expenseDate: selectedDate,
                          vendorName: vendorCtrl.text.trim().isEmpty ? null : vendorCtrl.text.trim(),
                        );

                        if (ctx.mounted) Navigator.of(ctx).pop(true);
                      } catch (e, st) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(NetworkErrorHelper.getFriendlyMessage(
                                e,
                                stackTrace: st,
                                context: 'create_expense',
                                fallbackMessage: 'Unable to save expense right now.',
                              )),
                              backgroundColor: AppColors.danger,
                            ),
                          );
                        }
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: Text('Save expense', style: GoogleFonts.figtree(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.white)),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );

    descCtrl.dispose();
    amountCtrl.dispose();
    vendorCtrl.dispose();

    if (result == true) {
      _loadData(forceRefresh: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Compute timeframe slices & financial totals in a single pass per build
    final now = DateTime.now();
    final startOfWeek = now.subtract(Duration(days: now.weekday - 1));
    final startOfWeekZero = DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day);

    final periodInvoices = <Invoice>[];
    double revenueBilled = 0.0;
    double revenuePaid = 0.0;
    double itemCost = 0.0;
    for (final inv in _invoices) {
      if (_matchesTimeframe(inv.createdAt, now, startOfWeekZero)) {
        periodInvoices.add(inv);
        revenueBilled += inv.totalAmount;
        if (inv.isPaid) revenuePaid += inv.totalAmount;
        itemCost += inv.totalCost;
      }
    }

    final periodExpenses = <Expense>[];
    final filteredExpenses = <Expense>[];
    double operatingExpenses = 0.0;
    for (final exp in _expenses) {
      if (_matchesTimeframe(exp.expenseDate, now, startOfWeekZero)) {
        periodExpenses.add(exp);
        operatingExpenses += exp.amount;
        if (_selectedCategory == 'all' || exp.category.toLowerCase() == _selectedCategory) {
          filteredExpenses.add(exp);
        }
      }
    }

    final totalExpenses = itemCost + operatingExpenses;
    final netProfit = revenuePaid - totalExpenses;
    final profitMargin = revenuePaid > 0 ? (netProfit / revenuePaid) * 100 : 0.0;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: AppColors.transparent,
        title: Text(
          'Expenses & Profit',
          style: GoogleFonts.figtree(
            fontWeight: FontWeight.w800,
            fontSize: 22,
            letterSpacing: -0.4,
            color: AppColors.ink,
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : !_canViewExpenses
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceMuted,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(Icons.lock_rounded, size: 32, color: AppColors.muted),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Restricted to owner and finance roles',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.figtree(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Your workspace role (${_activeWorkspace?.displayRole ?? _profile?.workspaceRole ?? 'Team Member'}) does not include permission to view expenses or internal profit margins.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.figtree(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () => _loadData(forceRefresh: true),
                  color: AppColors.primary,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_activeWorkspace?.isOwner == true && _teamMembers.isNotEmpty) ...[
                                OwnerOversightFilterBar(
                                  workspace: _activeWorkspace,
                                  scope: _oversightScope,
                                  members: _teamMembers,
                                  isLoading: _isScopeLoading,
                                  isConsolidating: _isConsolidating,
                                  onScopeChanged: _onSelectOversightScope,
                                  onConsolidate: _handleConsolidate,
                                  resourceLabel: 'expenses',
                                ),
                                const SizedBox(height: 12),
                              ],
                              _buildTimeframeSelector(),
                              const SizedBox(height: 12),
                              _buildNetProfitHeroBanner(
                                netProfit: netProfit,
                                profitMargin: profitMargin,
                                revenuePaid: revenuePaid,
                                itemCost: itemCost,
                                operatingExpenses: operatingExpenses,
                              ),
                              const SizedBox(height: 12),
                              _buildSegmentedTabSelector(
                                invoiceCount: periodInvoices.length,
                                expenseCount: periodExpenses.length,
                              ),
                              const SizedBox(height: 16),
                            ],
                          ),
                        ),
                      ),
                      if (_currentTab == 0)
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          sliver: SliverToBoxAdapter(
                            child: _buildOverviewTab(
                              invoiceCount: periodInvoices.length,
                              revenueBilled: revenueBilled,
                              revenuePaid: revenuePaid,
                              itemCost: itemCost,
                              operatingExpenses: operatingExpenses,
                              totalExpenses: totalExpenses,
                              netProfit: netProfit,
                            ),
                          ),
                        )
                      else if (_currentTab == 1) ...[
                        if (periodInvoices.isEmpty)
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            sliver: SliverToBoxAdapter(
                              child: Container(
                                padding: const EdgeInsets.all(32),
                                alignment: Alignment.center,
                                decoration: AppTheme.flatCard(),
                                child: Column(
                                  children: [
                                    const Icon(Icons.receipt_long_rounded, size: 36, color: AppColors.mutedLight),
                                    const SizedBox(height: 8),
                                    Text(
                                      !_oversightScope.isConsolidated
                                          ? 'No invoices for ${_oversightScope.isMember ? _oversightScope.memberName : 'your account'} in $_timeframeLabel'
                                          : 'No invoices in $_timeframeLabel',
                                      textAlign: TextAlign.center,
                                      style: GoogleFonts.figtree(color: AppColors.muted, fontSize: 14, fontWeight: FontWeight.w500),
                                    ),
                                    if (!_oversightScope.isConsolidated) ...[
                                      const SizedBox(height: 10),
                                      TextButton(
                                        onPressed: () => _onSelectOversightScope(
                                          OversightScope.consolidated(
                                            workspaceId: _activeWorkspace?.id,
                                          ),
                                        ),
                                        child: const Text('Show All Team'),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          )
                        else
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            sliver: SliverList.builder(
                              itemCount: periodInvoices.length,
                              itemBuilder: (context, index) => _buildInvoiceProfitCard(periodInvoices[index]),
                            ),
                          ),
                      ] else ...[
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                          sliver: SliverToBoxAdapter(
                            child: _buildCategoryFilterChips(),
                          ),
                        ),
                        if (filteredExpenses.isEmpty)
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            sliver: SliverToBoxAdapter(
                              child: Container(
                                padding: const EdgeInsets.all(32),
                                alignment: Alignment.center,
                                decoration: AppTheme.flatCard(),
                                child: Column(
                                  children: [
                                    const Icon(Icons.account_balance_wallet_rounded, size: 36, color: AppColors.mutedLight),
                                    const SizedBox(height: 8),
                                    Text(
                                      !_oversightScope.isConsolidated
                                          ? 'No expenses recorded for ${_oversightScope.isMember ? _oversightScope.memberName : 'your account'} in $_timeframeLabel'
                                          : 'No expenses recorded for $_timeframeLabel',
                                      textAlign: TextAlign.center,
                                      style: GoogleFonts.figtree(color: AppColors.muted, fontSize: 14, fontWeight: FontWeight.w500),
                                    ),
                                    if (!_oversightScope.isConsolidated) ...[
                                      const SizedBox(height: 10),
                                      TextButton(
                                        onPressed: () => _onSelectOversightScope(
                                          OversightScope.consolidated(
                                            workspaceId: _activeWorkspace?.id,
                                          ),
                                        ),
                                        child: const Text('Show All Team'),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          )
                        else
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            sliver: SliverList.builder(
                              itemCount: filteredExpenses.length,
                              itemBuilder: (context, index) => _buildExpenseCard(filteredExpenses[index]),
                            ),
                          ),
                      ],
                      const SliverToBoxAdapter(child: SizedBox(height: 88)),
                    ],
                  ),
                ),
      floatingActionButton: (!_canViewExpenses || !_canManageExpenses)
          ? null
          : FloatingActionButton.extended(
              onPressed: _showAddExpenseDialog,
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.white,
              elevation: 2,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              icon: const Icon(Icons.add_rounded, color: AppColors.white),
              label: Text('Add Expense', style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.white)),
            ),
    );
  }

  Widget _buildTimeframeSelector() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: AppTheme.flatCard(radius: 14),
      child: Row(
        children: [
          _buildTimeframeButton('Daily', 'day'),
          _buildTimeframeButton('Weekly', 'week'),
          _buildTimeframeButton('Monthly', 'month'),
          _buildTimeframeButton('All', 'all'),
        ],
      ),
    );
  }

  Widget _buildTimeframeButton(String label, String value) {
    final isSelected = _timeframe == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _timeframe = value),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primary : AppColors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: GoogleFonts.figtree(
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
              color: isSelected ? AppColors.white : AppColors.muted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNetProfitHeroBanner({
    required double netProfit,
    required double profitMargin,
    required double revenuePaid,
    required double itemCost,
    required double operatingExpenses,
  }) {
    final isPositive = netProfit >= 0;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isPositive ? null : AppColors.dangerDark,
        gradient: isPositive ? AppTheme.heroInkGradient : null,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isPositive ? AppColors.inkBorder : AppColors.danger),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: AppTheme.statusChip(
                    background: isPositive ? AppColors.inkSoft : AppColors.danger,
                  ),
                  child: Text(
                    _timeframeLabel,
                    style: GoogleFonts.figtree(
                      color: AppColors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: AppTheme.statusChip(
                    background: isPositive ? AppColors.inkSoft : AppColors.danger,
                  ),
                  child: Text(
                    isPositive ? 'Margin ${profitMargin.toStringAsFixed(1)}%' : 'Deficit',
                    style: GoogleFonts.figtree(
                      color: isPositive ? AppColors.primaryLight : AppColors.dangerTint,
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Net profit',
            style: GoogleFonts.figtree(color: AppColors.inkMutedText, fontSize: 13, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              AppConstants.formatNaira(netProfit),
              style: GoogleFonts.figtree(
                color: isPositive ? AppColors.primaryLight : AppColors.white,
                fontSize: 28,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Divider(color: isPositive ? AppColors.inkBorder : AppColors.dangerBorder, height: 1),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildHeroSubStat('Revenue paid', AppConstants.formatNaira(revenuePaid), AppColors.white),
              const SizedBox(width: 8),
              _buildHeroSubStat('Item costs', AppConstants.formatNaira(itemCost), AppColors.warningBorder),
              const SizedBox(width: 8),
              _buildHeroSubStat('Operating exp', AppConstants.formatNaira(operatingExpenses), AppColors.inkMutedText),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroSubStat(String label, String value, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: GoogleFonts.figtree(fontSize: 11, fontWeight: FontWeight.w500, color: AppColors.inkMutedText), maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w700, color: color)),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentedTabSelector({
    required int invoiceCount,
    required int expenseCount,
  }) {
    return Container(
      decoration: AppTheme.flatCard(radius: 14),
      child: Row(
        children: [
          _buildTabItem(0, 'Overview', Icons.analytics_rounded),
          _buildTabItem(1, 'Invoices ($invoiceCount)', Icons.receipt_long_rounded),
          _buildTabItem(2, 'Expenses ($expenseCount)', Icons.account_balance_wallet_rounded),
        ],
      ),
    );
  }

  Widget _buildTabItem(int index, String label, IconData icon) {
    final isSelected = _currentTab == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _currentTab = index),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isSelected ? AppColors.primary : AppColors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Column(
            children: [
              Icon(icon, size: 18, color: isSelected ? AppColors.primary : AppColors.muted),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                style: GoogleFonts.figtree(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? AppColors.primaryDeep : AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOverviewTab({
    required int invoiceCount,
    required double revenueBilled,
    required double revenuePaid,
    required double itemCost,
    required double operatingExpenses,
    required double totalExpenses,
    required double netProfit,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                title: 'Total invoiced',
                value: AppConstants.formatNaira(revenueBilled),
                subtitle: '$invoiceCount invoices',
                icon: Icons.receipt_long_rounded,
                iconBg: AppColors.primaryTint,
                iconColor: AppColors.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMetricCard(
                title: 'Total expenses',
                value: AppConstants.formatNaira(totalExpenses),
                subtitle: 'COGS + operating',
                icon: Icons.trending_down_rounded,
                iconBg: AppColors.warningTint,
                iconColor: AppColors.warning,
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        Container(
          padding: const EdgeInsets.all(16),
          decoration: AppTheme.flatCard(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Profit breakdown',
                style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 16, color: AppColors.ink),
              ),
              const SizedBox(height: 12),
              _buildCalcRow('Total billed revenue', AppConstants.formatNaira(revenueBilled)),
              _buildCalcRow('Collected revenue', AppConstants.formatNaira(revenuePaid), isPositive: true),
              _buildCalcRow('Direct item costs', '- ${AppConstants.formatNaira(itemCost)}', isNegative: true),
              _buildCalcRow('Operating expenses', '- ${AppConstants.formatNaira(operatingExpenses)}', isNegative: true),
              const Divider(height: 20, color: AppColors.border),
              _buildCalcRow(
                'Net profit',
                AppConstants.formatNaira(netProfit),
                isBold: true,
                isPositive: netProfit >= 0,
                isNegative: netProfit < 0,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCalcRow(String label, String value, {bool isPositive = false, bool isNegative = false, bool isBold = false}) {
    Color color = AppColors.ink;
    if (isPositive) color = AppColors.primaryDeep;
    if (isNegative) color = AppColors.dangerDark;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.figtree(fontSize: 13, fontWeight: isBold ? FontWeight.w700 : FontWeight.w500, color: isBold ? AppColors.ink : AppColors.muted),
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
                value,
                style: GoogleFonts.figtree(
                  fontSize: isBold ? 15 : 14,
                  fontWeight: isBold ? FontWeight.w800 : FontWeight.w700,
                  letterSpacing: isBold ? -0.3 : 0,
                  color: color,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInvoiceProfitCard(Invoice inv) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(inv.invoiceNumber, style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.ink)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: AppTheme.statusChip(
                  background: inv.isPaid ? AppColors.primaryTint : AppColors.warningTint,
                ),
                child: Text(
                  inv.status.toUpperCase(),
                  style: GoogleFonts.figtree(fontSize: 10, fontWeight: FontWeight.w700, color: inv.isPaid ? AppColors.primaryDeep : AppColors.warningDark),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(inv.customerName, style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.muted)),
          const Divider(height: 16, color: AppColors.border),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Billed', style: GoogleFonts.figtree(fontSize: 11, fontWeight: FontWeight.w500, color: AppColors.muted)),
                  Text(inv.formatAmount(inv.totalAmount), style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink)),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Item cost', style: GoogleFonts.figtree(fontSize: 11, fontWeight: FontWeight.w500, color: AppColors.muted)),
                  Text(inv.formatAmount(inv.totalCost), style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.warningDark)),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Est. profit', style: GoogleFonts.figtree(fontSize: 11, fontWeight: FontWeight.w500, color: AppColors.muted)),
                  Text(
                    inv.formatAmount(inv.totalProfit),
                    style: GoogleFonts.figtree(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: inv.totalProfit >= 0 ? AppColors.primaryDeep : AppColors.danger,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryFilterChips() {
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _categories.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (ctx, i) {
          final cat = _categories[i];
          final isSelected = _selectedCategory == cat['id'];
          return FilterChip(
            label: Text(cat['label']!),
            selected: isSelected,
            onSelected: (_) {
              setState(() => _selectedCategory = cat['id']!);
            },
            backgroundColor: AppColors.surface,
            selectedColor: AppColors.primaryTint,
            checkmarkColor: AppColors.primaryDeep,
            labelStyle: GoogleFonts.figtree(
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              color: isSelected ? AppColors.primaryDeep : AppColors.inkSoft,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999),
              side: BorderSide(color: isSelected ? AppColors.primaryTintBorder : AppColors.border),
            ),
          );
        },
      ),
    );
  }

  Widget _buildExpenseCard(Expense expense) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.flatCard(),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(
              _getCategoryIcon(expense.category),
              size: 20,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  expense.description,
                  style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    _getCategoryLabel(expense.category),
                    if (expense.vendorName != null) expense.vendorName,
                    AppConstants.formatDate(expense.expenseDate),
                  ].join(' · '),
                  style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            AppConstants.formatNaira(expense.amount),
            style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.dangerDark),
          ),
          if (_canDeleteExpense(expense))
            IconButton(
              icon: const Icon(Icons.delete_rounded, size: 18, color: AppColors.mutedLight),
              onPressed: () async {
                try {
                  await SupabaseService.deleteExpense(expense.id);
                  _loadData(forceRefresh: true);
                } catch (e, st) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(NetworkErrorHelper.getFriendlyMessage(
                          e,
                          stackTrace: st,
                          context: 'delete_expense',
                          fallbackMessage: 'Unable to delete expense right now.',
                        )),
                        backgroundColor: AppColors.danger,
                      ),
                    );
                  }
                }
              },
            ),
        ],
      ),
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
  }) {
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
                child: Text(title, style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(8)),
                child: Icon(icon, size: 16, color: iconColor),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: GoogleFonts.figtree(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: AppColors.ink)),
          ),
          const SizedBox(height: 2),
          Text(subtitle, style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
        ],
      ),
    );
  }

  IconData _getCategoryIcon(String cat) {
    switch (cat.toLowerCase()) {
      case 'rent':
        return Icons.apartment_rounded;
      case 'utilities':
        return Icons.bolt_rounded;
      case 'supplies':
        return Icons.inventory_2_rounded;
      case 'salaries':
        return Icons.groups_rounded;
      case 'logistics':
        return Icons.local_shipping_rounded;
      case 'marketing':
        return Icons.campaign_rounded;
      case 'direct_cogs':
        return Icons.shopping_cart_rounded;
      case 'software':
        return Icons.laptop_rounded;
      case 'maintenance':
        return Icons.build_rounded;
      case 'tax':
        return Icons.account_balance_rounded;
      default:
        return Icons.work_rounded;
    }
  }

  String _getCategoryLabel(String cat) {
    final found = _categories.firstWhere((c) => c['id'] == cat.toLowerCase(), orElse: () => {'label': cat});
    return found['label'] ?? cat;
  }
}
