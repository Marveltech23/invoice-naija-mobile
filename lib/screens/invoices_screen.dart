import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../models/invoice.dart';
import '../models/user_profile.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/local_cache_service.dart';
import 'create_invoice_screen.dart';
import 'invoice_detail_screen.dart';

class InvoicesScreen extends StatefulWidget {
  final String? initialCurrency;

  const InvoicesScreen({super.key, this.initialCurrency});

  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  UserProfile? _profile;
  List<Invoice> _invoices = [];
  bool _isLoading = true;
  String _searchQuery = '';
  String _statusFilter = 'all'; // all, paid, pending, overdue
  String _currencyFilter = 'ALL';
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.initialCurrency != null && widget.initialCurrency!.isNotEmpty) {
      _currencyFilter = widget.initialCurrency!.toUpperCase();
    }
    WorkspaceService.workspaceVersion.addListener(_onWorkspaceChanged);
    final userId = SupabaseService.currentUser?.id ?? '';
    _profile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    _invoices = _profile != null ? LocalCacheService.getCachedInvoices() : [];
    final hasData = _invoices.isNotEmpty;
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
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData({bool silent = false, bool forceRefresh = false}) async {
    if (!silent) setState(() => _isLoading = true);
    final results = await Future.wait<dynamic>([
      SupabaseService.getUserProfile(forceRefresh: forceRefresh),
      SupabaseService.getInvoices(forceRefresh: forceRefresh),
    ]);
    final profile = results[0] as UserProfile?;
    final invoices = results[1] as List<Invoice>;
    if (mounted) {
      setState(() {
        _profile = profile;
        _invoices = invoices;
        _isLoading = false;
      });
    }
  }

  List<String> _getAvailableCurrencies() {
    final set = <String>{};
    for (final inv in _invoices) {
      set.add(inv.currency.trim().toUpperCase());
    }
    final list = set.toList()
      ..sort((a, b) {
        if (a == 'NGN') return -1;
        if (b == 'NGN') return 1;
        return a.compareTo(b);
      });
    return list;
  }

  List<Invoice> _computeFilteredInvoices(String effectiveCurrency) {
    final q = _searchQuery.trim().toLowerCase();
    return _invoices.where((inv) {
      if (effectiveCurrency != 'ALL' &&
          inv.currency.trim().toUpperCase() != effectiveCurrency) {
        return false;
      }

      // Status filter
      if (_statusFilter == 'paid' && !inv.isPaid) return false;
      if (_statusFilter == 'pending' && !inv.isOpenUnpaid) return false;
      if (_statusFilter == 'overdue' && !inv.isOverdue) return false;
      if (_statusFilter == 'cancelled' && !inv.isCancelled) return false;
      if (_statusFilter == 'written_off' && !inv.isWrittenOff) return false;

      // Search query
      if (q.isNotEmpty) {
        final matchNum = inv.invoiceNumber.toLowerCase().contains(q);
        final matchName = inv.customerName.toLowerCase().contains(q);
        final matchPhone = (inv.customerPhone ?? '').toLowerCase().contains(q);
        final matchCurr = inv.currency.toLowerCase().contains(q);
        if (!matchNum && !matchName && !matchPhone && !matchCurr) return false;
      }

      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final availableCurrencies = _getAvailableCurrencies();
    final effectiveCurrency =
        _currencyFilter == 'ALL' || availableCurrencies.contains(_currencyFilter)
            ? _currencyFilter
            : 'ALL';

    // Compute counts scoped to active currency and filtered slice once per build
    int currencyScopedTotal = 0;
    int paidCount = 0;
    int pendingCount = 0;
    int overdueCount = 0;
    int cancelledCount = 0;
    int writtenOffCount = 0;
    final countByCurrency = <String, int>{};
    for (final inv in _invoices) {
      final curr = inv.currency.trim().toUpperCase();
      countByCurrency[curr] = (countByCurrency[curr] ?? 0) + 1;
      if (effectiveCurrency != 'ALL' && curr != effectiveCurrency) continue;
      currencyScopedTotal++;
      if (inv.isPaid) paidCount++;
      if (inv.isOpenUnpaid) pendingCount++;
      if (inv.isOverdue) overdueCount++;
      if (inv.isCancelled) cancelledCount++;
      if (inv.isWrittenOff) writtenOffCount++;
    }
    final filtered = _computeFilteredInvoices(effectiveCurrency);

    return Scaffold(
      backgroundColor: AppConstants.slate50,
      appBar: AppBar(
        title: Text(
          'Invoices',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w800,
            fontSize: 20,
            color: AppConstants.slate900,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppConstants.slate600),
            tooltip: 'Refresh Invoices',
            onPressed: () => _loadData(forceRefresh: true),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final res = await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const CreateInvoiceScreen()),
          );
          if (res == true) _loadData(forceRefresh: true);
        },
        backgroundColor: AppConstants.primary,
        icon: const Icon(Icons.add, color: Colors.white),
        label: Text(
          'New Invoice',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppConstants.primary))
          : RefreshIndicator(
              onRefresh: () => _loadData(forceRefresh: true),
              color: AppConstants.primary,
              child: Column(
                children: [
                  // Search & Filter Header
                  Container(
                    color: Colors.white,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Column(
                      children: [
                        // Search bar
                        TextField(
                          controller: _searchCtrl,
                          onChanged: (val) => setState(() => _searchQuery = val),
                          decoration: InputDecoration(
                            hintText: 'Search customer, INV-#, phone, USD...',
                            hintStyle: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppConstants.slate400),
                            prefixIcon: const Icon(Icons.search, color: AppConstants.slate500, size: 20),
                            suffixIcon: _searchQuery.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 18, color: AppConstants.slate400),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() => _searchQuery = '');
                                    },
                                  )
                                : null,
                            filled: true,
                            fillColor: AppConstants.slate50,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(color: AppConstants.slate200),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(color: AppConstants.slate200),
                            ),
                          ),
                        ),
                        if (availableCurrencies.length > 1) ...[
                          const SizedBox(height: 10),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _buildCurrencyChip('ALL', 'All Currencies (${_invoices.length})', effectiveCurrency),
                                ...availableCurrencies.map((curr) {
                                  final sym = AppConstants.getCurrencySymbol(curr);
                                  final cnt = countByCurrency[curr] ?? 0;
                                  return Padding(
                                    padding: const EdgeInsets.only(left: 8),
                                    child: _buildCurrencyChip(curr, '$curr ($sym) · $cnt', effectiveCurrency),
                                  );
                                }),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        // Status Filter Chips
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              _buildFilterChip('all', 'All ($currencyScopedTotal)'),
                              const SizedBox(width: 8),
                              _buildFilterChip('paid', 'Paid ($paidCount)'),
                              const SizedBox(width: 8),
                              _buildFilterChip('pending', 'Pending ($pendingCount)'),
                              const SizedBox(width: 8),
                              _buildFilterChip('overdue', 'Overdue ($overdueCount)'),
                              const SizedBox(width: 8),
                              _buildFilterChip('cancelled', 'Cancelled ($cancelledCount)'),
                              const SizedBox(width: 8),
                              _buildFilterChip('written_off', 'Bad Debt ($writtenOffCount)'),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Invoices List
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: SingleChildScrollView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.all(32),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(20),
                                    decoration: const BoxDecoration(
                                      color: AppConstants.slate100,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(Icons.receipt_long_outlined, size: 48, color: AppConstants.slate400),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    _searchQuery.isNotEmpty || _statusFilter != 'all'
                                        ? 'No matching invoices'
                                        : 'No invoices created yet',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: AppConstants.slate700,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _searchQuery.isNotEmpty
                                        ? 'Try searching with another keyword or clear filters'
                                        : 'Tap "+ New Invoice" below to issue your first commercial invoice.',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 13,
                                      color: AppConstants.slate500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
                            itemCount: filtered.length,
                            separatorBuilder: (context, index) => const SizedBox(height: 10),
                            itemBuilder: (ctx, i) {
                              final inv = filtered[i];
                              return _buildInvoiceCard(inv, showCurrencyTag: availableCurrencies.length > 1);
                            },
                          ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildCurrencyChip(String value, String label, String activeValue) {
    final isSelected = activeValue == value;
    return GestureDetector(
      onTap: () => setState(() => _currencyFilter = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppConstants.slate900 : AppConstants.slate50,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppConstants.slate900 : AppConstants.slate200,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
            color: isSelected ? Colors.white : AppConstants.slate700,
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip(String value, String label) {
    final isSelected = _statusFilter == value;
    return GestureDetector(
      onTap: () => setState(() => _statusFilter = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppConstants.primary : AppConstants.slate100,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppConstants.primary : AppConstants.slate200,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected ? Colors.white : AppConstants.slate700,
          ),
        ),
      ),
    );
  }

  Widget _buildInvoiceCard(Invoice inv, {bool showCurrencyTag = false}) {
    final curr = inv.currency.trim().toUpperCase();
    final isForeign = curr != 'NGN';
    Color statusColor;
    Color statusBg;
    String statusLabel = inv.status.toUpperCase();

    IconData statusIcon = Icons.schedule_rounded;

    if (inv.isPaid) {
      statusColor = AppConstants.primary;
      statusBg = const Color(0xFFDCFCE7);
      statusLabel = 'PAID';
      statusIcon = Icons.check_circle_rounded;
    } else if (inv.isCancelled) {
      statusColor = AppConstants.slate600;
      statusBg = AppConstants.slate200;
      statusLabel = 'CANCELLED';
      statusIcon = Icons.block_rounded;
    } else if (inv.isWrittenOff) {
      statusColor = const Color(0xFFBE123C);
      statusBg = const Color(0xFFFFE4E6);
      statusLabel = 'BAD DEBT';
      statusIcon = Icons.warning_amber_rounded;
    } else if (inv.isOverdue) {
      statusColor = AppConstants.errorRed;
      statusBg = const Color(0xFFFEE2E2);
      statusLabel = 'OVERDUE';
    } else {
      statusColor = const Color(0xFFD97706);
      statusBg = const Color(0xFFFEF3C7);
      statusLabel = 'PENDING';
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppConstants.slate200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => InvoiceDetailScreen(invoice: inv, profile: _profile),
              ),
            );
            _loadData();
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                // Status icon badge
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    statusIcon,
                    color: statusColor,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),

                // Customer & Invoice Details
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              inv.customerName,
                              style: GoogleFonts.plusJakartaSans(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: AppConstants.slate900,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isForeign || showCurrencyTag) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: isForeign ? const Color(0xFFEFF6FF) : AppConstants.slate100,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                curr,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: isForeign ? const Color(0xFF1D4ED8) : AppConstants.slate600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${inv.invoiceNumber} • ${AppConstants.formatDate(inv.createdAt)}',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          color: AppConstants.slate500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 10),

                // Amount & Status Badge
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 130),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          inv.formatAmount(inv.totalAmount),
                          style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: AppConstants.slate900,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: statusBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        statusLabel,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
