import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../models/expense.dart';
import '../models/invoice.dart';
import '../models/workspace_team.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/local_cache_service.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  List<Expense> _expenses = [];
  List<Invoice> _invoices = [];
  WorkspaceSummary? _activeWorkspace;
  String _timeframe = 'month'; // 'day', 'week', 'month', 'all'
  int _currentTab = 0; // 0: Overview & Profit, 1: Invoices Profit, 2: Expense Log
  String _selectedCategory = 'all';
  bool _isLoading = true;

  final List<Map<String, String>> _categories = [
    {'id': 'all', 'label': 'All Expenses'},
    {'id': 'rent', 'label': '🏢 Rent'},
    {'id': 'utilities', 'label': '💡 Utilities'},
    {'id': 'supplies', 'label': '📦 Supplies'},
    {'id': 'salaries', 'label': '👥 Salaries'},
    {'id': 'logistics', 'label': '🚚 Logistics'},
    {'id': 'marketing', 'label': '📣 Marketing'},
    {'id': 'direct_cogs', 'label': '🛒 COGS'},
    {'id': 'software', 'label': '💻 Software'},
    {'id': 'maintenance', 'label': '🔧 Repairs'},
    {'id': 'tax', 'label': '🏛️ Taxes'},
    {'id': 'other', 'label': '💼 Other'},
  ];

  @override
  void initState() {
    super.initState();
    WorkspaceService.workspaceVersion.addListener(_onWorkspaceChanged);
    final userId = SupabaseService.currentUser?.id ?? '';
    final cachedProfile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    _expenses = cachedProfile != null ? LocalCacheService.getCachedExpenses() : [];
    _invoices = cachedProfile != null ? LocalCacheService.getCachedInvoices() : [];
    final hasData = _expenses.isNotEmpty || _invoices.isNotEmpty;
    _isLoading = !hasData;
    _loadData(silent: hasData);
  }

  void _onWorkspaceChanged() {
    if (!mounted) return;
    _loadData(silent: false, forceRefresh: true);
  }

  @override
  void dispose() {
    WorkspaceService.workspaceVersion.removeListener(_onWorkspaceChanged);
    super.dispose();
  }

  Future<void> _loadData({bool silent = false, bool forceRefresh = false}) async {
    if (!silent) setState(() => _isLoading = true);
    final results = await Future.wait([
      SupabaseService.getExpenses(forceRefresh: forceRefresh),
      SupabaseService.getInvoices(forceRefresh: forceRefresh),
      WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh).catchError((_) => null),
    ]);
    if (mounted) {
      setState(() {
        _expenses = results[0] as List<Expense>;
        _invoices = results[1] as List<Invoice>;
        _activeWorkspace = results[2] as WorkspaceSummary?;
        _isLoading = false;
      });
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
      backgroundColor: Colors.white,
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
                      'Record Business Expense',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppConstants.slate900,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('Expense Category', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppConstants.slate700)),
                const SizedBox(height: 4),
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
                    fillColor: AppConstants.slate50,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppConstants.slate200)),
                  ),
                ),
                const SizedBox(height: 12),
                Text('Amount Spent (₦) *', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppConstants.slate700)),
                const SizedBox(height: 4),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: GoogleFonts.plusJakartaSans(fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'e.g. 25000',
                    isDense: true,
                    filled: true,
                    fillColor: AppConstants.slate50,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppConstants.slate200)),
                  ),
                ),
                const SizedBox(height: 12),
                Text('Description / Note *', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppConstants.slate700)),
                const SizedBox(height: 4),
                TextField(
                  controller: descCtrl,
                  style: GoogleFonts.plusJakartaSans(fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'e.g. Office electricity token, Generator fuel',
                    isDense: true,
                    filled: true,
                    fillColor: AppConstants.slate50,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppConstants.slate200)),
                  ),
                ),
                const SizedBox(height: 12),
                Text('Vendor / Payee (Optional)', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppConstants.slate700)),
                const SizedBox(height: 4),
                TextField(
                  controller: vendorCtrl,
                  style: GoogleFonts.plusJakartaSans(fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'e.g. IKEDC, Mobil Filling Station',
                    isDense: true,
                    filled: true,
                    fillColor: AppConstants.slate50,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppConstants.slate200)),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton(
                    onPressed: () async {
                      final desc = descCtrl.text.trim();
                      final amount = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                      if (desc.isEmpty || amount <= 0) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Please enter valid description and amount')),
                        );
                        return;
                      }

                      await SupabaseService.createExpense(
                        category: selectedCat,
                        description: desc,
                        amount: amount,
                        expenseDate: selectedDate,
                        vendorName: vendorCtrl.text.trim().isEmpty ? null : vendorCtrl.text.trim(),
                      );

                      if (ctx.mounted) Navigator.of(ctx).pop(true);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppConstants.primary,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: Text('Save Expense', style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white)),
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
      backgroundColor: AppConstants.slate50,
      appBar: AppBar(
        title: Text(
          'Profit & Expense Calculator',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 18, color: AppConstants.slate900),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppConstants.slate600),
            onPressed: () => _loadData(forceRefresh: true),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppConstants.primary))
          : (_activeWorkspace != null && !_activeWorkspace!.canViewExpenses)
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: const BoxDecoration(
                            color: AppConstants.slate100,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.lock_outline_rounded, size: 32, color: AppConstants.slate500),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Restricted to Owner & Finance Roles',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppConstants.slate900,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Your workspace role (${_activeWorkspace!.displayRole}) does not include permission to view business expenses or internal profit margins.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            color: AppConstants.slate600,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () => _loadData(forceRefresh: true),
                  color: AppConstants.primary,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // 1. Timeframe Filter Selector (Daily, Weekly, Monthly, All)
                              _buildTimeframeSelector(),
                              const SizedBox(height: 14),
                              // 2. Net Profit Hero Banner for selected timeframe
                              _buildNetProfitHeroBanner(
                                netProfit: netProfit,
                                profitMargin: profitMargin,
                                revenuePaid: revenuePaid,
                                itemCost: itemCost,
                                operatingExpenses: operatingExpenses,
                              ),
                              const SizedBox(height: 16),
                              // 3. Tab Navigation (Summary, Invoices & Margins, Expenses)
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
                          padding: const EdgeInsets.symmetric(horizontal: 16),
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
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            sliver: SliverToBoxAdapter(
                              child: Container(
                                padding: const EdgeInsets.all(32),
                                alignment: Alignment.center,
                                child: Column(
                                  children: [
                                    const Icon(Icons.receipt_long, size: 48, color: AppConstants.slate400),
                                    const SizedBox(height: 8),
                                    Text(
                                      'No invoices in $_timeframeLabel',
                                      style: GoogleFonts.plusJakartaSans(color: AppConstants.slate600, fontSize: 14),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        else
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            sliver: SliverList.builder(
                              itemCount: periodInvoices.length,
                              itemBuilder: (context, index) => _buildInvoiceProfitCard(periodInvoices[index]),
                            ),
                          ),
                      ] else ...[
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                          sliver: SliverToBoxAdapter(
                            child: _buildCategoryFilterChips(),
                          ),
                        ),
                        if (filteredExpenses.isEmpty)
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            sliver: SliverToBoxAdapter(
                              child: Container(
                                padding: const EdgeInsets.all(32),
                                alignment: Alignment.center,
                                child: Column(
                                  children: [
                                    const Icon(Icons.receipt_outlined, size: 48, color: AppConstants.slate400),
                                    const SizedBox(height: 8),
                                    Text(
                                      'No expenses recorded for $_timeframeLabel',
                                      style: GoogleFonts.plusJakartaSans(color: AppConstants.slate600, fontSize: 13),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        else
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            sliver: SliverList.builder(
                              itemCount: filteredExpenses.length,
                              itemBuilder: (context, index) => _buildExpenseCard(filteredExpenses[index]),
                            ),
                          ),
                      ],
                      const SliverToBoxAdapter(child: SizedBox(height: 80)),
                    ],
                  ),
                ),
      floatingActionButton: (_activeWorkspace != null && !_activeWorkspace!.canViewExpenses)
          ? null
          : FloatingActionButton.extended(
              onPressed: _showAddExpenseDialog,
              backgroundColor: AppConstants.primary,
              icon: const Icon(Icons.add, color: Colors.white),
              label: Text('Add Expense', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: Colors.white)),
            ),
    );
  }

  Widget _buildTimeframeSelector() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppConstants.slate200),
      ),
      child: Row(
        children: [
          _buildTimeframeButton('Daily', 'day'),
          _buildTimeframeButton('Weekly', 'week'),
          _buildTimeframeButton('Monthly', 'month'),
          _buildTimeframeButton('All Time', 'all'),
        ],
      ),
    );
  }

  Widget _buildTimeframeButton(String label, String value) {
    final isSelected = _timeframe == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _timeframe = value),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppConstants.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
              color: isSelected ? Colors.white : AppConstants.slate600,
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
        gradient: LinearGradient(
          colors: isPositive
              ? [const Color(0xFF0F172A), const Color(0xFF1E293B)]
              : [const Color(0xFF7F1D1D), const Color(0xFF991B1B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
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
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _timeframeLabel.toUpperCase(),
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                      letterSpacing: 0.5,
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
                  decoration: BoxDecoration(
                    color: isPositive ? const Color(0xFF22C55E).withValues(alpha: 0.25) : Colors.red.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    isPositive ? 'PROFIT: ${profitMargin.toStringAsFixed(1)}%' : 'DEFICIT',
                    style: GoogleFonts.plusJakartaSans(
                      color: isPositive ? const Color(0xFF4ADE80) : Colors.red.shade200,
                      fontWeight: FontWeight.w800,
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
            'Net Calculated Profit',
            style: GoogleFonts.plusJakartaSans(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              AppConstants.formatNaira(netProfit),
              style: GoogleFonts.plusJakartaSans(
                color: isPositive ? const Color(0xFF4ADE80) : Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Divider(color: Colors.white24, height: 1),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildHeroSubStat('Revenue Paid', AppConstants.formatNaira(revenuePaid), Colors.white),
              const SizedBox(width: 8),
              _buildHeroSubStat('Item Costs', AppConstants.formatNaira(itemCost), Colors.orangeAccent),
              const SizedBox(width: 8),
              _buildHeroSubStat('Operating Exp', AppConstants.formatNaira(operatingExpenses), Colors.amberAccent),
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
          Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 10, color: Colors.white60), maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold, color: color)),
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
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppConstants.slate200),
      ),
      child: Row(
        children: [
          _buildTabItem(0, 'Overview', Icons.analytics_outlined),
          _buildTabItem(1, 'Invoice Profits ($invoiceCount)', Icons.receipt_long_outlined),
          _buildTabItem(2, 'Expenses ($expenseCount)', Icons.account_balance_wallet_outlined),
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
                color: isSelected ? AppConstants.primary : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Column(
            children: [
              Icon(icon, size: 18, color: isSelected ? AppConstants.primary : AppConstants.slate500),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                  color: isSelected ? AppConstants.primary : AppConstants.slate600,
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
        // Breakdown Cards
        Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                title: 'TOTAL INVOICED',
                value: AppConstants.formatNaira(revenueBilled),
                subtitle: '$invoiceCount invoices generated',
                icon: Icons.receipt,
                color: AppConstants.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMetricCard(
                title: 'TOTAL EXPENSES',
                value: AppConstants.formatNaira(totalExpenses),
                subtitle: 'COGS + operating costs',
                icon: Icons.trending_down,
                color: Colors.orange.shade700,
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),

        // Financial Efficiency Formula Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppConstants.slate200),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Financial Performance Calculation',
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14, color: AppConstants.slate900),
              ),
              const SizedBox(height: 12),
              _buildCalcRow('Total Billed Revenue', AppConstants.formatNaira(revenueBilled)),
              _buildCalcRow('Paid Collected Revenue', AppConstants.formatNaira(revenuePaid), isPositive: true),
              _buildCalcRow('Direct Product/Service Costs', '- ${AppConstants.formatNaira(itemCost)}', isNegative: true),
              _buildCalcRow('Operating Overhead Expenses', '- ${AppConstants.formatNaira(operatingExpenses)}', isNegative: true),
              const Divider(height: 18, color: AppConstants.slate200),
              _buildCalcRow(
                'Calculated Net Profit',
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
    Color color = AppConstants.slate700;
    if (isPositive) color = AppConstants.primaryDark;
    if (isNegative) color = Colors.red.shade700;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: isBold ? FontWeight.bold : FontWeight.w500, color: AppConstants.slate600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(value, style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: isBold ? FontWeight.w900 : FontWeight.bold, color: color)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInvoiceProfitCard(Invoice inv) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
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
              Text(inv.invoiceNumber, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14, color: AppConstants.slate900)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: inv.isPaid ? AppConstants.primaryLight : const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  inv.status.toUpperCase(),
                  style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: inv.isPaid ? AppConstants.primaryDark : const Color(0xFFB45309)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(inv.customerName, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate600)),
          const Divider(height: 16, color: AppConstants.slate100),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Billed', style: GoogleFonts.plusJakartaSans(fontSize: 10, color: AppConstants.slate500)),
                  Text(inv.formatAmount(inv.totalAmount), style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold, color: AppConstants.slate800)),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Item Cost', style: GoogleFonts.plusJakartaSans(fontSize: 10, color: AppConstants.slate500)),
                  Text(inv.formatAmount(inv.totalCost), style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.orange.shade800)),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Est. Profit', style: GoogleFonts.plusJakartaSans(fontSize: 10, color: AppConstants.slate500)),
                  Text(
                    inv.formatAmount(inv.totalProfit),
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      color: inv.totalProfit >= 0 ? AppConstants.primaryDark : Colors.red,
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
            backgroundColor: Colors.white,
            selectedColor: AppConstants.primaryLight,
            labelStyle: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              color: isSelected ? AppConstants.primaryDark : AppConstants.slate700,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: isSelected ? AppConstants.primary : AppConstants.slate200),
            ),
          );
        },
      ),
    );
  }

  Widget _buildExpenseCard(Expense expense) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppConstants.slate200),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppConstants.slate100,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              _getCategoryEmoji(expense.category),
              style: const TextStyle(fontSize: 18),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  expense.description,
                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13, color: AppConstants.slate900),
                ),
                Text(
                  [
                    _getCategoryLabel(expense.category),
                    if (expense.vendorName != null) expense.vendorName,
                    AppConstants.formatDate(expense.expenseDate),
                  ].join(' • '),
                  style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500),
                ),
              ],
            ),
          ),
          Text(
            AppConstants.formatNaira(expense.amount),
            style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.red.shade700),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, size: 18, color: AppConstants.slate400),
            onPressed: () async {
              await SupabaseService.deleteExpense(expense.id);
              _loadData(forceRefresh: true);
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
    required Color color,
  }) {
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
                child: Text(title, style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppConstants.slate500), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(width: 4),
              Icon(icon, size: 16, color: color),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: GoogleFonts.plusJakartaSans(fontSize: 16, fontWeight: FontWeight.w900, color: AppConstants.slate900)),
          ),
          const SizedBox(height: 2),
          Text(subtitle, style: GoogleFonts.plusJakartaSans(fontSize: 10, color: AppConstants.slate500)),
        ],
      ),
    );
  }

  String _getCategoryEmoji(String cat) {
    switch (cat.toLowerCase()) {
      case 'rent':
        return '🏢';
      case 'utilities':
        return '💡';
      case 'supplies':
        return '📦';
      case 'salaries':
        return '👥';
      case 'logistics':
        return '🚚';
      case 'marketing':
        return '📣';
      case 'direct_cogs':
        return '🛒';
      case 'software':
        return '💻';
      case 'maintenance':
        return '🔧';
      case 'tax':
        return '🏛️';
      default:
        return '💼';
    }
  }

  String _getCategoryLabel(String cat) {
    final found = _categories.firstWhere((c) => c['id'] == cat.toLowerCase(), orElse: () => {'label': cat});
    return found['label'] ?? cat;
  }
}
