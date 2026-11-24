import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../models/expense.dart';
import '../models/invoice.dart';
import '../services/supabase_service.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  List<Expense> _expenses = [];
  List<Invoice> _invoices = [];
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
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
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

  double get _totalRevenue => _invoices.where((i) => i.isPaid).fold(0.0, (acc, i) => acc + i.totalAmount);
  double get _totalExpenses => _expenses.fold(0.0, (acc, e) => acc + e.amount);
  double get _netProfit => _totalRevenue - _totalExpenses;

  List<Expense> get _filteredExpenses {
    if (_selectedCategory == 'all') return _expenses;
    return _expenses.where((e) => e.category.toLowerCase() == _selectedCategory).toList();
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
                const SizedBox(height: 10),
                Text('Amount (₦) *', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppConstants.slate700)),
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
                const SizedBox(height: 10),
                Text('Description / Purpose *', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppConstants.slate700)),
                const SizedBox(height: 4),
                TextField(
                  controller: descCtrl,
                  style: GoogleFonts.plusJakartaSans(fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'e.g. Fuel for generator, Office internet',
                    isDense: true,
                    filled: true,
                    fillColor: AppConstants.slate50,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppConstants.slate200)),
                  ),
                ),
                const SizedBox(height: 10),
                Text('Vendor / Payee Name', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppConstants.slate700)),
                const SizedBox(height: 4),
                TextField(
                  controller: vendorCtrl,
                  style: GoogleFonts.plusJakartaSans(fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'e.g. TotalEnergies, MTN Nigeria',
                    isDense: true,
                    filled: true,
                    fillColor: AppConstants.slate50,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppConstants.slate200)),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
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
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text('Save Expense', style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(height: 24),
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
          'Expenses & Cashflow',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w800,
            fontSize: 18,
            color: AppConstants.slate900,
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppConstants.primary))
          : RefreshIndicator(
              onRefresh: _loadData,
              color: AppConstants.primary,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Profit & Loss Overview Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppConstants.slate200),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 10,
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
                              'NET PROFIT (CASHFLOW)',
                              style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: AppConstants.slate500),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: _netProfit >= 0 ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                _netProfit >= 0 ? 'Profitable' : 'Deficit',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: _netProfit >= 0 ? AppConstants.primaryDark : Colors.red,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          AppConstants.formatNaira(_netProfit),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: _netProfit >= 0 ? AppConstants.primaryDark : Colors.red,
                          ),
                        ),
                        const Divider(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Paid Revenue', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500)),
                                  const SizedBox(height: 2),
                                  Text(AppConstants.formatNaira(_totalRevenue),
                                      style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.bold, color: AppConstants.slate800)),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text('Total Expenses', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500)),
                                  const SizedBox(height: 2),
                                  Text(AppConstants.formatNaira(_totalExpenses),
                                      style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.red)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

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
                            fontSize: 12,
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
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

                  const SizedBox(height: 20),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Expense Records',
                        style: GoogleFonts.plusJakartaSans(fontSize: 16, fontWeight: FontWeight.w800, color: AppConstants.slate900),
                      ),
                      Text(
                        '${_filteredExpenses.length} entries',
                        style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500),
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  if (_filteredExpenses.isEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppConstants.slate200),
                      ),
                      child: Column(
                        children: [
                          Icon(Icons.receipt_long_outlined, size: 48, color: AppConstants.slate500.withValues(alpha: 0.5)),
                          const SizedBox(height: 12),
                          Text(
                            _expenses.isEmpty ? 'No expenses recorded yet' : 'No expenses in this category',
                            style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.bold, color: AppConstants.slate800),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Track operating expenses, office supplies, rent, and utility bills to keep an accurate P&L.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    ..._filteredExpenses.map((e) => _buildExpenseCard(e)),
                  ],

                  const SizedBox(height: 80),
                ],
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddExpenseDialog,
        backgroundColor: AppConstants.primary,
        icon: const Icon(Icons.add, color: Colors.white),
        label: Text(
          'Record Expense',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: Colors.white),
        ),
      ),
    );
  }

  Widget _buildExpenseCard(Expense e) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppConstants.slate200),
      ),
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    Expense.getCategoryLabel(e.category),
                    style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: AppConstants.slate500),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    e.description,
                    style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.w800, color: AppConstants.slate900),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${AppConstants.formatDate(e.expenseDate)}${e.vendorName != null && e.vendorName!.isNotEmpty ? " • ${e.vendorName}" : ""}',
                    style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '-${AppConstants.formatNaira(e.amount)}',
                  style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.w900, color: Colors.red),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 18, color: AppConstants.slate500),
                  onPressed: () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Delete Expense'),
                        content: const Text('Are you sure you want to delete this expense record?'),
                        actions: [
                          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: const Text('Delete', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true) {
                      await SupabaseService.deleteExpense(e.id);
                      _loadData();
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
