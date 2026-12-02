import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../models/receipt.dart';
import '../services/local_cache_service.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import 'receipt_detail_screen.dart';

class ReceiptsScreen extends StatefulWidget {
  final String? initialCurrency;

  const ReceiptsScreen({super.key, this.initialCurrency});

  @override
  State<ReceiptsScreen> createState() => _ReceiptsScreenState();
}

class _ReceiptsScreenState extends State<ReceiptsScreen> {
  List<Receipt> _receipts = [];
  bool _isLoading = true;
  String _searchQuery = '';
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
    final cachedProfile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    _receipts = cachedProfile != null ? LocalCacheService.getCachedReceipts() : [];
    final hasData = _receipts.isNotEmpty;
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
    final receipts = await SupabaseService.getReceipts(forceRefresh: forceRefresh);
    if (mounted) {
      setState(() {
        _receipts = receipts;
        _isLoading = false;
      });
    }
  }

  List<String> _getAvailableCurrencies() {
    final set = <String>{};
    for (final r in _receipts) {
      set.add(r.currency.trim().toUpperCase());
    }
    final list = set.toList()
      ..sort((a, b) {
        if (a == 'NGN') return -1;
        if (b == 'NGN') return 1;
        return a.compareTo(b);
      });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final availableCurrencies = _getAvailableCurrencies();
    final effectiveCurrencyFilter =
        _currencyFilter == 'ALL' || availableCurrencies.contains(_currencyFilter)
            ? _currencyFilter
            : 'ALL';

    final q = _searchQuery.trim().toLowerCase();
    final filtered = <Receipt>[];
    final totalsByCurrency = <String, double>{};

    for (final rec in _receipts) {
      final curr = rec.currency.trim().toUpperCase();
      if (effectiveCurrencyFilter != 'ALL' && curr != effectiveCurrencyFilter) {
        continue;
      }
      if (q.isNotEmpty) {
        final matchRec = rec.receiptNumber.toLowerCase().contains(q);
        final matchInv = rec.invoiceNumber.toLowerCase().contains(q);
        final matchName = rec.customerName.toLowerCase().contains(q);
        final matchCurr = curr.toLowerCase().contains(q);
        if (!matchRec && !matchInv && !matchName && !matchCurr) continue;
      }
      filtered.add(rec);
      totalsByCurrency[curr] = (totalsByCurrency[curr] ?? 0.0) + rec.amount;
    }

    final currencyKeys = totalsByCurrency.keys.toList()
      ..sort((a, b) {
        if (a == 'NGN') return -1;
        if (b == 'NGN') return 1;
        return a.compareTo(b);
      });

    final primaryCurrency = currencyKeys.isNotEmpty ? currencyKeys.first : 'NGN';
    final primaryTotal = totalsByCurrency[primaryCurrency] ?? 0.0;

    return Scaffold(
      backgroundColor: AppConstants.slate50,
      appBar: AppBar(
        title: Text(
          'Payment Receipts',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w800,
            fontSize: 18,
            color: AppConstants.slate900,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppConstants.slate600),
            tooltip: 'Refresh Receipts',
            onPressed: () => _loadData(forceRefresh: true),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppConstants.primary))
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
                          // Summary Banner (Multi-Currency Safe)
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
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            effectiveCurrencyFilter == 'ALL' && currencyKeys.length > 1
                                                ? 'COLLECTED ($primaryCurrency)'
                                                : 'TOTAL RECEIPTED',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: AppConstants.slate500,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              AppConstants.formatCurrency(primaryTotal, currency: primaryCurrency),
                                              style: GoogleFonts.plusJakartaSans(
                                                fontSize: 20,
                                                fontWeight: FontWeight.w900,
                                                color: AppConstants.slate900,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: AppConstants.primaryLight,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Column(
                                        children: [
                                          Text(
                                            '${filtered.length}',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w900,
                                              color: AppConstants.primaryDark,
                                            ),
                                          ),
                                          Text(
                                            filtered.length == 1 ? 'Receipt' : 'Receipts',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                              color: AppConstants.primaryDark,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                if (currencyKeys.length > 1) ...[
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: currencyKeys.skip(1).map((curr) {
                                      return Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: AppConstants.slate100,
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: AppConstants.slate200),
                                        ),
                                        child: Text(
                                          '$curr: ${AppConstants.formatCurrency(totalsByCurrency[curr] ?? 0, currency: curr)}',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: AppConstants.slate800,
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          // Search Input
                          TextField(
                            controller: _searchCtrl,
                            onChanged: (val) => setState(() => _searchQuery = val),
                            decoration: InputDecoration(
                              hintText: 'Search receipt #, invoice #, client, USD...',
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
                              fillColor: Colors.white,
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
                                  _buildCurrencyChip('ALL', 'All Currencies (${_receipts.length})', effectiveCurrencyFilter),
                                  ...availableCurrencies.map((curr) {
                                    final count = _receipts.where((r) => r.currency.trim().toUpperCase() == curr).length;
                                    final sym = AppConstants.getCurrencySymbol(curr);
                                    return Padding(
                                      padding: const EdgeInsets.only(left: 8),
                                      child: _buildCurrencyChip(curr, '$curr ($sym) · $count', effectiveCurrencyFilter),
                                    );
                                  }),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  effectiveCurrencyFilter == 'ALL'
                                      ? 'All Issued Receipts'
                                      : '$effectiveCurrencyFilter Receipts',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: AppConstants.slate900,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${filtered.length} shown',
                                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                        ],
                      ),
                    ),
                  ),
                  if (filtered.isEmpty)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppConstants.slate200),
                          ),
                          child: Column(
                            children: [
                              Icon(Icons.verified_outlined, size: 48, color: AppConstants.slate500.withValues(alpha: 0.5)),
                              const SizedBox(height: 12),
                              Text(
                                _receipts.isEmpty ? 'No receipts issued yet' : 'No matching receipts',
                                style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.bold, color: AppConstants.slate800),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _receipts.isEmpty
                                    ? 'Mark an invoice as Paid or convert it to an official receipt to see it here.'
                                    : 'Try switching currencies or clearing your search query.',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500),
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
                        itemCount: filtered.length,
                        itemBuilder: (context, index) => _buildReceiptCard(filtered[index], availableCurrencies.length > 1),
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 48)),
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
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
            color: isSelected ? Colors.white : AppConstants.slate700,
          ),
        ),
      ),
    );
  }

  Widget _buildReceiptCard(Receipt rec, bool showCurrencyTag) {
    final curr = rec.currency.trim().toUpperCase();
    final isForeign = curr != 'NGN';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppConstants.slate200),
      ),
      color: Colors.white,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => ReceiptDetailScreen(receipt: rec)),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppConstants.primaryLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.verified_rounded, color: AppConstants.primary, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            rec.customerName,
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
                      '${rec.receiptNumber}${rec.invoiceNumber.isNotEmpty ? ' • ${rec.invoiceNumber}' : ''}',
                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate600, fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${rec.formattedPaymentMethod} • ${AppConstants.formatDate(rec.paymentDate)}',
                      style: GoogleFonts.plusJakartaSans(fontSize: 10, color: AppConstants.slate500),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        rec.formatAmount(rec.amount),
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w900,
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
                      color: AppConstants.primaryLight,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'PAID',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: AppConstants.primaryDark,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
