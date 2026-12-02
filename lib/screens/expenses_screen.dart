import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../models/expense.dart';
import '../models/invoice.dart';
import '../services/supabase_service.dart';
import '../services/local_cache_service.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  List<Expense> _expenses = [];
  List<Invoice> _invoices = [];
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
    // Instant cache hydration: 0ms delay on opening Expenses tab
    _expenses = LocalCacheService.getCachedExpenses();
    _invoices = LocalCacheService.getCachedInvoices();
    final hasData = _expenses.isNotEmpty || _invoices.isNotEmpty;
    _isLoading = !hasData;
    _loadData(silent: hasData);
  }

  Future<void> _loadData({bool silent = false}) async {
    if (!silent) setState(() => _isLoading = true);
    final expenses = await SupabaseService.getExpenses();
    final invoices = await SupabaseService.getInvoices();
    if (mounted) {
      setState(() {
        _expenses = expenses;
        _invoices = invoices;
        _isLoading = false;
      });
    }
  }

  bool _matchesTimeframe(DateTime date) {
    final now = DateTime.now();
    switch (_timeframe) {
      case 'day':
        return date.year == now.year && date.month == now.month && date.day == now.day;
      case 'week':
        final startOfWeek = now.subtract(Duration(days: now.weekday - 1));
        final startZero = DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day);
        return date.isAfter(startZero.subtract(const Duration(seconds: 1)));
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

  List<Invoice> get _periodInvoices => _invoices.where((i) => _matchesTimeframe(i.createdAt)).toList();
  List<Expense> get _periodExpenses => _expenses.where((e) => _matchesTimeframe(e.expenseDate)).toList();

  double get _periodRevenueBilled => _periodInvoices.fold(0.0, (acc, i) => acc + i.totalAmount);
  double get _periodRevenuePaid => _periodInvoices.where((i) => i.isPaid).fold(0.0, (acc, i) => acc + i.totalAmount);
  double get _periodItemCost => _periodInvoices.fold(0.0, (acc, i) => acc + i.totalCost);
  double get _periodOperatingExpenses => _periodExpenses.fold(0.0, (acc, e) => acc + e.amount);
  double get _periodTotalExpenses => _periodItemCost + _periodOperatingExpenses;
  double get _periodNetProfit => _periodRevenuePaid - _periodTotalExpenses;
  double get _periodProfitMargin => _periodRevenuePaid > 0 ? (_periodNetProfit / _periodRevenuePaid) * 100 : 0.0;

  List<Expense> get _filteredExpenses {
    final list = _periodExpenses;
    if (_selectedCategory == 'all') return list;
    return list.where((e) => e.category.toLowerCase() == _selectedCategory).toList();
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

    if (result == true) {
      _loadData();
    }
  }

  @override
  Widget build(BuildContext context) {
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
            onPressed: _loadData,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppConstants.primary))
          : RefreshIndicator(
              onRefresh: _loadData,
              color: AppConstants.primary,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // 1. Timeframe Filter Selector (Daily, Weekly, Monthly, All)
                  _buildTimeframeSelector(),

                  const SizedBox(height: 14),

                  // 2. Net Profit Hero Banner for selected timeframe
                  _buildNetProfitHeroBanner(),

                  const SizedBox(height: 16),

                  // 3. Tab Navigation (Summary, Invoices & Margins, Expenses)
                  _buildSegmentedTabSelector(),

                  const SizedBox(height: 16),

                  // 4. Tab Body Content
                  if (_currentTab == 0) _buildOverviewTab(),
                  if (_currentTab == 1) _buildInvoiceProfitsTab(),
                  if (_currentTab == 2) _buildExpensesLogTab(),

                  const SizedBox(height: 60),
                ],
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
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

  Widget _buildNetProfitHeroBanner() {
    final isPositive = _periodNetProfit >= 0;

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
              Container(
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
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isPositive ? const Color(0xFF22C55E).withValues(alpha: 0.25) : Colors.red.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  isPositive ? 'PROFIT: ${_periodProfitMargin.toStringAsFixed(1)}%' : 'DEFICIT',
                  style: GoogleFonts.plusJakartaSans(
                    color: isPositive ? const Color(0xFF4ADE80) : Colors.red.shade200,
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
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
              AppConstants.formatNaira(_periodNetProfit),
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
              _buildHeroSubStat('Revenue Paid', AppConstants.formatNaira(_periodRevenuePaid), Colors.white),
              const SizedBox(width: 8),
              _buildHeroSubStat('Item Costs', AppConstants.formatNaira(_periodItemCost), Colors.orangeAccent),
              const SizedBox(width: 8),
              _buildHeroSubStat('Operating Exp', AppConstants.formatNaira(_periodOperatingExpenses), Colors.amberAccent),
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

  Widget _buildSegmentedTabSelector() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppConstants.slate200),
      ),
      child: Row(
        children: [
          _buildTabItem(0, 'Overview', Icons.analytics_outlined),
          _buildTabItem(1, 'Invoice Profits (${_periodInvoices.length})', Icons.receipt_long_outlined),
          _buildTabItem(2, 'Expenses (${_periodExpenses.length})', Icons.account_balance_wallet_outlined),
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

  Widget _buildOverviewTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Breakdown Cards
        Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                title: 'TOTAL INVOICED',
                value: AppConstants.formatNaira(_periodRevenueBilled),
                subtitle: '${_periodInvoices.length} invoices generated',
                icon: Icons.receipt,
                color: AppConstants.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMetricCard(
                title: 'TOTAL EXPENSES',
                value: AppConstants.formatNaira(_periodTotalExpenses),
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
              _buildCalcRow('Total Billed Revenue', AppConstants.formatNaira(_periodRevenueBilled)),
              _buildCalcRow('Paid Collected Revenue', AppConstants.formatNaira(_periodRevenuePaid), isPositive: true),
              _buildCalcRow('Direct Product/Service Costs', '- ${AppConstants.formatNaira(_periodItemCost)}', isNegative: true),
              _buildCalcRow('Operating Overhead Expenses', '- ${AppConstants.formatNaira(_periodOperatingExpenses)}', isNegative: true),
              const Divider(height: 18, color: AppConstants.slate200),
              _buildCalcRow(
                'Calculated Net Profit',
                AppConstants.formatNaira(_periodNetProfit),
                isBold: true,
                isPositive: _periodNetProfit >= 0,
                isNegative: _periodNetProfit < 0,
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
          Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: isBold ? FontWeight.bold : FontWeight.w500, color: AppConstants.slate600)),
          Text(value, style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: isBold ? FontWeight.w900 : FontWeight.bold, color: color)),
        ],
      ),
    );
  }

  Widget _buildInvoiceProfitsTab() {
    if (_periodInvoices.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(32),
        alignment: Alignment.center,
        child: Column(
          children: [
            const Icon(Icons.receipt_long, size: 48, color: AppConstants.slate400),
            const SizedBox(height: 8),
            Text('No invoices in $_timeframeLabel', style: GoogleFonts.plusJakartaSans(color: AppConstants.slate600, fontSize: 14)),
          ],
        ),
      );
    }

    return Column(
      children: _periodInvoices.map((inv) {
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
      }).toList(),
    );
  }

  Widget _buildExpensesLogTab() {
    final list = _filteredExpenses;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Category Filter Chips
        SizedBox(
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
        ),

        const SizedBox(height: 14),

        if (list.isEmpty)
          Container(
            padding: const EdgeInsets.all(32),
            alignment: Alignment.center,
            child: Column(
              children: [
                const Icon(Icons.receipt_outlined, size: 48, color: AppConstants.slate400),
                const SizedBox(height: 8),
                Text('No expenses recorded for $_timeframeLabel', style: GoogleFonts.plusJakartaSans(color: AppConstants.slate600, fontSize: 13)),
              ],
            ),
          )
        else
          ...list.map((expense) {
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
                      _loadData();
                    },
                  ),
                ],
              ),
            );
          }),
      ],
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
              Text(title, style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppConstants.slate500)),
              Icon(icon, size: 16, color: color),
            ],
          ),
          const SizedBox(height: 6),
          Text(value, style: GoogleFonts.plusJakartaSans(fontSize: 16, fontWeight: FontWeight.w900, color: AppConstants.slate900)),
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
