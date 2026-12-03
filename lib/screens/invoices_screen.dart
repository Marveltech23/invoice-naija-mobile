import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/invoice.dart';
import '../models/user_profile.dart';
import '../models/workspace_team.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/local_cache_service.dart';
import '../services/app_refresh_service.dart';
import '../services/notification_service.dart';
import '../widgets/owner_oversight_filter_bar.dart';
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
  WorkspaceSummary? _activeWorkspace;
  List<Invoice> _invoices = [];
  List<WorkspaceMember> _teamMembers = const [];
  OversightScope _oversightScope = const OversightScope.consolidated();
  bool _isLoading = true;
  bool _isScopeLoading = false;
  bool _isConsolidating = false;
  int _loadSeq = 0;
  String _searchQuery = '';
  String _statusFilter = 'all'; // all, paid, pending, overdue
  String _currencyFilter = 'ALL';
  final _searchCtrl = TextEditingController();

  OversightScope get _currentScope {
    final ws = _activeWorkspace;
    if (ws == null || !ws.isOwner || ws.id.isEmpty) {
      return const OversightScope.consolidated();
    }
    return WorkspaceService.getOversightScope(ws.id);
  }

  bool get _canCreateInvoice {
    if (_activeWorkspace != null) {
      return _activeWorkspace!.canManageInvoices || _activeWorkspace!.canManageAllInvoices;
    }
    return _profile?.isInvitedTeamMember != true;
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialCurrency != null && widget.initialCurrency!.isNotEmpty) {
      _currencyFilter = widget.initialCurrency!.toUpperCase();
    }
    WorkspaceService.workspaceVersion.addListener(_onWorkspaceChanged);
    WorkspaceService.oversightScopeNotifier.addListener(_onOversightScopeChanged);
    AppRefreshService.tabRefreshTick.addListener(_onTabRefreshTick);
    AppRefreshService.dataVersion.addListener(_onDataVersionChanged);
    final userId = SupabaseService.currentUser?.id ?? '';
    _profile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    _activeWorkspace = WorkspaceService.getCachedActiveWorkspace();
    _oversightScope = _currentScope;
    _invoices = (_profile != null && _oversightScope.isConsolidated)
        ? LocalCacheService.getCachedInvoices()
        : [];
    final hasData = _oversightScope.isConsolidated && _invoices.isNotEmpty;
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
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData({bool silent = false, bool forceRefresh = false}) async {
    final seq = ++_loadSeq;
    if (!silent && mounted) setState(() => _isLoading = true);
    try {
      final ws = await WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh)
          .catchError((_) => _activeWorkspace);
      if (!mounted || seq != _loadSeq) return;

      final bool isOwnerWorkspace = ws != null && ws.isOwner && ws.id.isNotEmpty;
      final OversightScope activeScope = isOwnerWorkspace
          ? WorkspaceService.getOversightScope(ws.id)
          : const OversightScope.consolidated();

      final results = await Future.wait<dynamic>([
        SupabaseService.getUserProfile(forceRefresh: forceRefresh),
        SupabaseService.getInvoices(
          forceRefresh: forceRefresh,
          oversightScope: activeScope,
        ),
        isOwnerWorkspace
            ? WorkspaceService.getActiveFilterableMembers(
                ws.id,
                forceRefresh: forceRefresh,
              ).catchError((_) => _teamMembers)
            : Future.value(const <WorkspaceMember>[]),
      ]);
      if (!mounted || seq != _loadSeq) return;

      final profile = results[0] as UserProfile?;
      final invoices = results[1] as List<Invoice>;
      final members = results[2] as List<WorkspaceMember>;
      setState(() {
        _profile = profile;
        _invoices = invoices;
        _activeWorkspace = ws;
        _teamMembers = members;
        _oversightScope = activeScope;
        _isLoading = false;
        _isScopeLoading = false;
      });
      final userId = SupabaseService.currentUser?.id ?? '';
      if (userId.isNotEmpty && activeScope.isConsolidated) {
        InvoiceNotificationService.syncInvoiceNotifications(
          invoices: invoices,
          profile: profile,
          userId: userId,
        ).catchError((_) {});
      }
    } catch (_) {
      if (mounted && seq == _loadSeq) {
        setState(() {
          _isLoading = false;
          _isScopeLoading = false;
        });
      }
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
      floatingActionButton: _canCreateInvoice
          ? FloatingActionButton.extended(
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
            )
          : null,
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
                        if (_activeWorkspace?.isOwner == true && _teamMembers.isNotEmpty) ...[
                          OwnerOversightFilterBar(
                            workspace: _activeWorkspace,
                            scope: _oversightScope,
                            members: _teamMembers,
                            isLoading: _isScopeLoading,
                            isConsolidating: _isConsolidating,
                            onScopeChanged: _onSelectOversightScope,
                            onConsolidate: _handleConsolidate,
                            resourceLabel: 'invoices',
                          ),
                          const SizedBox(height: 10),
                        ],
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
                                        : (!_oversightScope.isConsolidated
                                            ? 'No invoices for ${_oversightScope.isMember ? _oversightScope.memberName : 'your account'}'
                                            : 'No invoices yet'),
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
                                        : (!_oversightScope.isConsolidated
                                            ? 'Switch back to All Team to view all workspace invoices.'
                                            : 'No invoices yet. Create your first one.'),
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.figtree(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.muted,
                                    ),
                                  ),
                                  if (!_oversightScope.isConsolidated) ...[
                                    const SizedBox(height: 14),
                                    OutlinedButton(
                                      onPressed: () => _onSelectOversightScope(
                                        OversightScope.consolidated(
                                          workspaceId: _activeWorkspace?.id,
                                        ),
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 42),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 18,
                                          vertical: 10,
                                        ),
                                      ),
                                      child: const Text('Show All Team'),
                                    ),
                                  ],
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
