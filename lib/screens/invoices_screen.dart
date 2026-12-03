import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/invoice.dart';
import '../models/user_profile.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/local_cache_service.dart';
import '../services/app_refresh_service.dart';
import '../services/notification_service.dart';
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
    AppRefreshService.tabRefreshTick.addListener(_onTabRefreshTick);
    AppRefreshService.dataVersion.addListener(_onDataVersionChanged);
    final userId = SupabaseService.currentUser?.id ?? '';
    _profile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    _invoices = _profile != null ? LocalCacheService.getCachedInvoices() : [];
    final hasData = _invoices.isNotEmpty;
    _isLoading = !hasData;
    _loadData(silent: hasData);
  }

  void _onTabRefreshTick() {
    if (!mounted || !AppRefreshService.matchesTab(1)) return;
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
    final userId = SupabaseService.currentUser?.id ?? '';
    if (userId.isNotEmpty) {
      InvoiceNotificationService.syncInvoiceNotifications(
        invoices: invoices,
        profile: profile,
        userId: userId,
      ).catchError((_) {});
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
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: AppColors.transparent,
        title: Text(
          'Invoices',
          style: GoogleFonts.figtree(
            fontWeight: FontWeight.w800,
            fontSize: 22,
            letterSpacing: -0.4,
            color: AppColors.ink,
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final res = await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const CreateInvoiceScreen()),
          );
          if (res == true) _loadData(forceRefresh: true);
        },
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.white,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        icon: const Icon(Icons.add_rounded, color: AppColors.white),
        label: Text(
          'New Invoice',
          style: GoogleFonts.figtree(
            fontWeight: FontWeight.w700,
            fontSize: 15,
            color: AppColors.white,
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : RefreshIndicator(
              onRefresh: () => _loadData(forceRefresh: true),
              color: AppColors.primary,
              child: Column(
                children: [
                  Container(
                    color: AppColors.surface,
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: Column(
                      children: [
                        TextField(
                          controller: _searchCtrl,
                          onChanged: (val) => setState(() => _searchQuery = val),
                          style: GoogleFonts.figtree(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.ink),
                          decoration: InputDecoration(
                            hintText: 'Search client, INV-#, phone, USD...',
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
                            fillColor: AppColors.background,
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
                  const Divider(height: 1, color: AppColors.border),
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
                                    padding: const EdgeInsets.all(18),
                                    decoration: BoxDecoration(
                                      color: AppColors.primaryTint,
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: const Icon(Icons.receipt_long_rounded, size: 36, color: AppColors.primary),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    _searchQuery.isNotEmpty || _statusFilter != 'all'
                                        ? 'No matching invoices'
                                        : 'No invoices yet',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.figtree(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 17,
                                      color: AppColors.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _searchQuery.isNotEmpty
                                        ? 'Try another search term or clear your filters.'
                                        : 'No invoices yet. Create your first one.',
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
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(20, 16, 20, 88),
                            itemCount: filtered.length,
                            separatorBuilder: (context, index) => const SizedBox(height: 12),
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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.ink : AppColors.background,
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

  Widget _buildFilterChip(String value, String label) {
    final isSelected = _statusFilter == value;
    return GestureDetector(
      onTap: () => setState(() => _statusFilter = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: isSelected ? AppColors.primary : AppColors.border,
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

  Widget _buildInvoiceCard(Invoice inv, {bool showCurrencyTag = false}) {
    final curr = inv.currency.trim().toUpperCase();
    final isForeign = curr != 'NGN';
    Color statusColor;
    Color statusBg;
    String statusLabel = inv.status.toUpperCase();
    IconData statusIcon = Icons.schedule_rounded;

    if (inv.isPaid) {
      statusColor = AppColors.primaryDeep;
      statusBg = AppColors.primaryTint;
      statusLabel = 'PAID';
      statusIcon = Icons.check_circle_rounded;
    } else if (inv.isCancelled) {
      statusColor = AppColors.muted;
      statusBg = AppColors.surfaceMuted;
      statusLabel = 'CANCELLED';
      statusIcon = Icons.block_rounded;
    } else if (inv.isWrittenOff) {
      statusColor = AppColors.dangerDark;
      statusBg = AppColors.dangerTint;
      statusLabel = 'BAD DEBT';
      statusIcon = Icons.warning_amber_rounded;
    } else if (inv.isOverdue) {
      statusColor = AppColors.dangerDark;
      statusBg = AppColors.dangerTint;
      statusLabel = 'OVERDUE';
    } else {
      statusColor = AppColors.warningDark;
      statusBg = AppColors.warningTint;
      statusLabel = 'PENDING';
    }

    return Container(
      decoration: AppTheme.flatCard(),
      child: Material(
        color: AppColors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => InvoiceDetailScreen(invoice: inv, profile: _profile),
              ),
            );
            _loadData();
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    statusIcon,
                    color: statusColor,
                    size: 20,
                  ),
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
                              inv.customerName,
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
                      const SizedBox(height: 4),
                      Text(
                        '${inv.invoiceNumber} · ${AppConstants.formatDate(inv.createdAt)}',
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
                const SizedBox(width: 10),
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
                      decoration: AppTheme.statusChip(background: statusBg),
                      child: Text(
                        statusLabel,
                        style: GoogleFonts.figtree(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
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
