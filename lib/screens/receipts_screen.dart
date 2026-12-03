import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/receipt.dart';
import '../services/local_cache_service.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/app_refresh_service.dart';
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
    AppRefreshService.tabRefreshTick.addListener(_onTabRefreshTick);
    AppRefreshService.dataVersion.addListener(_onDataVersionChanged);
    final userId = SupabaseService.currentUser?.id ?? '';
    final cachedProfile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    _receipts = cachedProfile != null ? LocalCacheService.getCachedReceipts() : [];
    final hasData = _receipts.isNotEmpty;
    _isLoading = !hasData;
    _loadData(silent: hasData);
  }

  void _onTabRefreshTick() {
    if (!mounted || AppRefreshService.lastTargetTabIndex != -1) return;
    _loadData(silent: true, forceRefresh: true);
  }

  void _onDataVersionChanged() {
    if (!mounted) return;
    _loadData(silent: true);
  }

  void _onWorkspaceChanged() {
    if (!mounted) return;
    _loadData(silent: false, forceRefresh: true);
  }

  @override
  void dispose() {
    WorkspaceService.workspaceVersion.removeListener(_onWorkspaceChanged);
    AppRefreshService.tabRefreshTick.removeListener(_onTabRefreshTick);
    AppRefreshService.dataVersion.removeListener(_onDataVersionChanged);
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
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: AppColors.transparent,
        title: Text(
          'Receipts',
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
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: AppTheme.flatCard(withShadow: true),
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
                                                ? 'Collected ($primaryCurrency)'
                                                : 'Total receipted',
                                            style: GoogleFonts.figtree(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                              color: AppColors.muted,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              AppConstants.formatCurrency(primaryTotal, currency: primaryCurrency),
                                              style: GoogleFonts.figtree(
                                                fontSize: 22,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: -0.5,
                                                color: AppColors.ink,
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
                                        color: AppColors.primaryTint,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: AppColors.primaryTintBorder),
                                      ),
                                      child: Column(
                                        children: [
                                          Text(
                                            '${filtered.length}',
                                            style: GoogleFonts.figtree(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.primaryDeep,
                                            ),
                                          ),
                                          Text(
                                            filtered.length == 1 ? 'Receipt' : 'Receipts',
                                            style: GoogleFonts.figtree(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.primaryDeep,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                if (currencyKeys.length > 1) ...[
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: currencyKeys.skip(1).map((curr) {
                                      return Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                        decoration: BoxDecoration(
                                          color: AppColors.background,
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: AppColors.border),
                                        ),
                                        child: Text(
                                          '$curr: ${AppConstants.formatCurrency(totalsByCurrency[curr] ?? 0, currency: curr)}',
                                          style: GoogleFonts.figtree(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.ink,
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _searchCtrl,
                            onChanged: (val) => setState(() => _searchQuery = val),
                            style: GoogleFonts.figtree(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.ink),
                            decoration: InputDecoration(
                              hintText: 'Search receipt #, invoice #, client, USD...',
                              hintStyle: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.mutedLight),
                              prefixIcon: const Icon(Icons.search_rounded, color: AppColors.muted, size: 20),
                              suffixIcon: _searchQuery.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.muted),
                                      onPressed: () {
                                        _searchCtrl.clear();
                                        setState(() => _searchQuery = '');
                                      },
                                    )
                                  : null,
                              filled: true,
                              fillColor: AppColors.surface,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(color: AppColors.border),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(color: AppColors.border),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
                              ),
                            ),
                          ),
                          if (availableCurrencies.length > 1) ...[
                            const SizedBox(height: 12),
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
                          const SizedBox(height: 20),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  effectiveCurrencyFilter == 'ALL'
                                      ? 'Issued receipts'
                                      : '$effectiveCurrencyFilter receipts',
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
                                '${filtered.length} shown',
                                style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
                  ),
                  if (filtered.isEmpty)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      sliver: SliverToBoxAdapter(
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                          decoration: AppTheme.flatCard(),
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: AppColors.primaryTint,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Icon(Icons.verified_rounded, size: 32, color: AppColors.primary),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _receipts.isEmpty ? 'No receipts yet' : 'No matching receipts',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.figtree(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _receipts.isEmpty
                                    ? 'Mark an invoice as paid to issue your first receipt.'
                                    : 'Try switching currencies or clearing your search.',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.muted),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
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

  Widget _buildReceiptCard(Receipt rec, bool showCurrencyTag) {
    final curr = rec.currency.trim().toUpperCase();
    final isForeign = curr != 'NGN';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: AppTheme.flatCard(),
      child: Material(
        color: AppColors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => ReceiptDetailScreen(receipt: rec)),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.primaryTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.verified_rounded, color: AppColors.primary, size: 20),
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
                              style: GoogleFonts.figtree(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: AppColors.ink,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isForeign || showCurrencyTag) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: AppTheme.statusChip(background: AppColors.surfaceMuted),
                              child: Text(
                                curr,
                                style: GoogleFonts.figtree(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.inkSoft,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${rec.receiptNumber}${rec.invoiceNumber.isNotEmpty ? ' · ${rec.invoiceNumber}' : ''}',
                        style: GoogleFonts.figtree(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w500),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${rec.formattedPaymentMethod} · ${AppConstants.formatDate(rec.paymentDate)}',
                        style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted),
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
                          style: GoogleFonts.figtree(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            letterSpacing: -0.3,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: AppTheme.statusChip(background: AppColors.primaryTint),
                      child: Text(
                        'PAID',
                        style: GoogleFonts.figtree(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDeep,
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
