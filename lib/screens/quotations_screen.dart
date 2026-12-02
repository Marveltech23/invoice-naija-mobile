import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../models/quotation.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/local_cache_service.dart';
import 'create_quotation_screen.dart';
import 'quotation_detail_screen.dart';

class QuotationsScreen extends StatefulWidget {
  final String? initialCurrency;

  const QuotationsScreen({super.key, this.initialCurrency});

  @override
  State<QuotationsScreen> createState() => _QuotationsScreenState();
}

class _QuotationsScreenState extends State<QuotationsScreen> {
  List<Quotation> _quotations = [];
  bool _isLoading = true;
  String _currencyFilter = 'ALL';

  @override
  void initState() {
    super.initState();
    if (widget.initialCurrency != null && widget.initialCurrency!.isNotEmpty) {
      _currencyFilter = widget.initialCurrency!.toUpperCase();
    }
    WorkspaceService.workspaceVersion.addListener(_onWorkspaceChanged);
    final userId = SupabaseService.currentUser?.id ?? '';
    final cachedProfile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    _quotations = cachedProfile != null ? LocalCacheService.getCachedQuotations() : [];
    final hasData = _quotations.isNotEmpty;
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
    final quotations = await SupabaseService.getQuotations(forceRefresh: forceRefresh);
    if (mounted) {
      setState(() {
        _quotations = quotations;
        _isLoading = false;
      });
    }
  }

  List<String> _getAvailableCurrencies() {
    final set = <String>{};
    for (final q in _quotations) {
      set.add(q.currency.trim().toUpperCase());
    }
    final list = set.toList()
      ..sort((a, b) {
        if (a == 'NGN') return -1;
        if (b == 'NGN') return 1;
        return a.compareTo(b);
      });
    return list;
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
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
            color: isSelected ? Colors.white : AppConstants.slate700,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final availableCurrencies = _getAvailableCurrencies();
    final effectiveCurrency =
        _currencyFilter == 'ALL' || availableCurrencies.contains(_currencyFilter)
            ? _currencyFilter
            : 'ALL';

    final filteredQuotations = <Quotation>[];
    final totalsByCurrency = <String, double>{};
    final countByCurrency = <String, int>{};
    int convertedCount = 0;

    for (final q in _quotations) {
      final curr = q.currency.trim().toUpperCase();
      countByCurrency[curr] = (countByCurrency[curr] ?? 0) + 1;
      if (effectiveCurrency != 'ALL' && curr != effectiveCurrency) continue;
      filteredQuotations.add(q);
      totalsByCurrency[curr] = (totalsByCurrency[curr] ?? 0.0) + q.totalAmount;
      if (q.isConverted) convertedCount++;
    }

    final currencyKeys = totalsByCurrency.keys.toList()
      ..sort((a, b) {
        if (a == 'NGN') return -1;
        if (b == 'NGN') return 1;
        return a.compareTo(b);
      });

    final primaryCurrency = currencyKeys.isNotEmpty
        ? currencyKeys.first
        : (effectiveCurrency != 'ALL' ? effectiveCurrency : 'NGN');
    final primaryTotal = totalsByCurrency[primaryCurrency] ?? 0.0;

    return Scaffold(
      backgroundColor: AppConstants.slate50,
      appBar: AppBar(
        title: Text(
          'Quotations & Estimates',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w800,
            fontSize: 18,
            color: AppConstants.slate900,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppConstants.slate600),
            tooltip: 'Refresh Quotations',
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
                                            effectiveCurrency == 'ALL' && currencyKeys.length > 1
                                                ? 'TOTAL ESTIMATED ($primaryCurrency)'
                                                : 'TOTAL ESTIMATED',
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
                                            '$convertedCount / ${filteredQuotations.length}',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w900,
                                              color: AppConstants.primaryDark,
                                            ),
                                          ),
                                          Text(
                                            'Converted',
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
                          if (availableCurrencies.length > 1) ...[
                            const SizedBox(height: 14),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  _buildCurrencyChip('ALL', 'All Currencies (${_quotations.length})', effectiveCurrency),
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
                          const SizedBox(height: 18),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  effectiveCurrency == 'ALL'
                                      ? 'All Quotations'
                                      : '$effectiveCurrency Quotations',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: AppConstants.slate900,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${filteredQuotations.length} total',
                                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
                  ),
                  if (filteredQuotations.isEmpty)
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
                              Icon(Icons.request_quote_outlined, size: 48, color: AppConstants.slate500.withValues(alpha: 0.5)),
                              const SizedBox(height: 12),
                              Text(
                                _quotations.isEmpty ? 'No quotations yet' : 'No quotations in $effectiveCurrency',
                                style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.bold, color: AppConstants.slate800),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _quotations.isEmpty
                                    ? 'Create professional price quotes and convert them to invoices with 1-tap.'
                                    : 'Tap "All Currencies" above to view quotations in other currencies.',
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
                        itemCount: filteredQuotations.length,
                        itemBuilder: (context, index) => _buildQuotationCard(
                          filteredQuotations[index],
                          showCurrencyTag: availableCurrencies.length > 1,
                        ),
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 96)),
                ],
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final res = await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const CreateQuotationScreen()),
          );
          if (res == true) _loadData(forceRefresh: true);
        },
        backgroundColor: AppConstants.primary,
        icon: const Icon(Icons.add, color: Colors.white),
        label: Text(
          'New Quotation',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: Colors.white),
        ),
      ),
    );
  }

  Widget _buildQuotationCard(Quotation q, {bool showCurrencyTag = false}) {
    final curr = q.currency.trim().toUpperCase();
    final isForeign = curr != 'NGN';
    Color badgeBg;
    Color badgeText;
    String statusLabel;

    if (q.isConverted) {
      badgeBg = const Color(0xFFDCFCE7);
      badgeText = const Color(0xFF15803D);
      statusLabel = 'Converted to Invoice';
    } else if (q.isRejected) {
      badgeBg = const Color(0xFFFFE4E6);
      badgeText = const Color(0xFFBE123C);
      statusLabel = 'Declined';
    } else if (q.isAccepted) {
      badgeBg = const Color(0xFFE0E7FF);
      badgeText = const Color(0xFF4338CA);
      statusLabel = 'Accepted';
    } else if (q.isExpired) {
      badgeBg = AppConstants.slate200;
      badgeText = AppConstants.slate700;
      statusLabel = 'Expired';
    } else {
      badgeBg = const Color(0xFFFEF3C7);
      badgeText = const Color(0xFFB45309);
      statusLabel = 'Sent / Open';
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppConstants.slate200),
      ),
      color: Colors.white,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          final res = await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => QuotationDetailScreen(quotation: q)),
          );
          if (res == true) _loadData();
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            q.quotationNumber,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: AppConstants.primary,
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
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        statusLabel,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: badgeText,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                q.customerName,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppConstants.slate900,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      '${q.items.length} ${q.items.length == 1 ? 'item' : 'items'} • ${AppConstants.formatDate(q.createdAt)}',
                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 130),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        q.formatAmount(q.totalAmount),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: AppConstants.slate900,
                        ),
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
