import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/quotation.dart';
import '../models/user_profile.dart';
import '../models/workspace_team.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/local_cache_service.dart';
import '../services/app_refresh_service.dart';
import '../services/notification_service.dart';
import '../widgets/owner_oversight_filter_bar.dart';
import 'create_quotation_screen.dart';
import 'quotation_detail_screen.dart';

class QuotationsScreen extends StatefulWidget {
  final String? initialCurrency;

  const QuotationsScreen({super.key, this.initialCurrency});

  @override
  State<QuotationsScreen> createState() => _QuotationsScreenState();
}

class _QuotationsScreenState extends State<QuotationsScreen> {
  UserProfile? _profile;
  WorkspaceSummary? _activeWorkspace;
  List<Quotation> _quotations = [];
  List<WorkspaceMember> _teamMembers = const [];
  OversightScope _oversightScope = const OversightScope.consolidated();
  bool _isLoading = true;
  bool _isScopeLoading = false;
  bool _isConsolidating = false;
  int _loadSeq = 0;
  String _currencyFilter = 'ALL';

  OversightScope get _currentScope {
    final ws = _activeWorkspace;
    if (ws == null || !ws.isOwner || ws.id.isEmpty) {
      return const OversightScope.consolidated();
    }
    return WorkspaceService.getOversightScope(ws.id);
  }

  bool get _canCreateQuotation {
    if (_activeWorkspace != null) {
      return _activeWorkspace!.canManageQuotations || _activeWorkspace!.canManageAllQuotations;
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
    _quotations = (_profile != null && _oversightScope.isConsolidated)
        ? LocalCacheService.getCachedQuotations()
        : [];
    final hasData = _oversightScope.isConsolidated && _quotations.isNotEmpty;
    _isLoading = !hasData;
    _loadData(silent: hasData);
  }

  void _onTabRefreshTick() {
    if (!mounted || !AppRefreshService.matchesTab(2)) return;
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

      final bool isOwnerWorkspace = ws != null && ws.isOwner && ws.id.isNotEmpty;
      final OversightScope activeScope = isOwnerWorkspace
          ? WorkspaceService.getOversightScope(ws.id)
          : const OversightScope.consolidated();

      final results = await Future.wait<dynamic>([
        SupabaseService.getQuotations(
          forceRefresh: forceRefresh,
          oversightScope: activeScope,
        ),
        SupabaseService.getUserProfile(forceRefresh: forceRefresh),
        isOwnerWorkspace
            ? WorkspaceService.getActiveFilterableMembers(
                ws.id,
                forceRefresh: forceRefresh,
              ).catchError((_) => _teamMembers)
            : Future.value(const <WorkspaceMember>[]),
      ]);
      if (!mounted || seq != _loadSeq) return;

      final quotations = results[0] as List<Quotation>;
      final profile = results[1] as UserProfile?;
      final members = results[2] as List<WorkspaceMember>;
      setState(() {
        _quotations = quotations;
        _activeWorkspace = ws;
        _profile = profile;
        _teamMembers = members;
        _oversightScope = activeScope;
        _isLoading = false;
        _isScopeLoading = false;
      });
      final userId = SupabaseService.currentUser?.id ?? '';
      if (userId.isNotEmpty && activeScope.isConsolidated) {
        InvoiceNotificationService.syncInvoiceNotifications(
          invoices: LocalCacheService.getCachedInvoices(),
          quotations: quotations,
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
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: AppColors.transparent,
        title: Text(
          'Quotations',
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
                          if (_activeWorkspace?.isOwner == true && _teamMembers.isNotEmpty) ...[
                            OwnerOversightFilterBar(
                              workspace: _activeWorkspace,
                              scope: _oversightScope,
                              members: _teamMembers,
                              isLoading: _isScopeLoading,
                              isConsolidating: _isConsolidating,
                              onScopeChanged: _onSelectOversightScope,
                              onConsolidate: _handleConsolidate,
                              resourceLabel: 'quotations',
                            ),
                            const SizedBox(height: 12),
                          ],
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
                                            effectiveCurrency == 'ALL' && currencyKeys.length > 1
                                                ? 'Total estimated ($primaryCurrency)'
                                                : 'Total estimated',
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
                                            '$convertedCount / ${filteredQuotations.length}',
                                            style: GoogleFonts.figtree(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.primaryDeep,
                                            ),
                                          ),
                                          Text(
                                            'Converted',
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
                          if (availableCurrencies.length > 1) ...[
                            const SizedBox(height: 12),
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
                          const SizedBox(height: 20),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  effectiveCurrency == 'ALL'
                                      ? 'All quotations'
                                      : '$effectiveCurrency quotations',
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
                                '${filteredQuotations.length} total',
                                style: GoogleFonts.figtree(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.muted,
                                ),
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
                                child: const Icon(Icons.request_quote_rounded, size: 32, color: AppColors.primary),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _quotations.isEmpty
                                    ? (!_oversightScope.isConsolidated
                                        ? 'No quotations for ${_oversightScope.isMember ? _oversightScope.memberName : 'your account'}'
                                        : 'No quotations yet')
                                    : 'No quotations in $effectiveCurrency',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.figtree(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _quotations.isEmpty
                                    ? (!_oversightScope.isConsolidated
                                        ? 'Switch back to All Team to view all workspace quotations.'
                                        : 'No quotations yet. Create your first one.')
                                    : 'Switch to All Currencies to view quotations in other currencies.',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.muted),
                              ),
                              if (_quotations.isEmpty && !_oversightScope.isConsolidated) ...[
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  onPressed: () => _onSelectOversightScope(
                                    OversightScope.consolidated(
                                      workspaceId: _activeWorkspace?.id,
                                    ),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 40),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 8,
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
      floatingActionButton: _canCreateQuotation
          ? FloatingActionButton.extended(
              onPressed: () async {
                final res = await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const CreateQuotationScreen()),
                );
                if (res == true) _loadData(forceRefresh: true);
              },
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.white,
              elevation: 2,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              icon: const Icon(Icons.add_rounded, color: AppColors.white),
              label: Text(
                'New Quotation',
                style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.white),
              ),
            )
          : null,
    );
  }

  Widget _buildQuotationCard(Quotation q, {bool showCurrencyTag = false}) {
    final curr = q.currency.trim().toUpperCase();
    final isForeign = curr != 'NGN';
    Color badgeBg;
    Color badgeText;
    String statusLabel;

    if (q.isConverted) {
      badgeBg = AppColors.primaryTint;
      badgeText = AppColors.primaryDeep;
      statusLabel = 'Converted';
    } else if (q.isRejected) {
      badgeBg = AppColors.dangerTint;
      badgeText = AppColors.dangerDark;
      statusLabel = 'Declined';
    } else if (q.isAccepted) {
      badgeBg = AppColors.primaryTint;
      badgeText = AppColors.primaryDeep;
      statusLabel = 'Accepted';
    } else if (q.isExpired) {
      badgeBg = AppColors.surfaceMuted;
      badgeText = AppColors.muted;
      statusLabel = 'Expired';
    } else {
      badgeBg = AppColors.warningTint;
      badgeText = AppColors.warningDark;
      statusLabel = 'Open';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: AppTheme.flatCard(),
      child: Material(
        color: AppColors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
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
                              style: GoogleFonts.figtree(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primaryDeep,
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
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: AppTheme.statusChip(background: badgeBg),
                        child: Text(
                          statusLabel,
                          style: GoogleFonts.figtree(
                            fontSize: 11,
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
                  style: GoogleFonts.figtree(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        '${q.items.length} ${q.items.length == 1 ? 'item' : 'items'} · ${AppConstants.formatDate(q.createdAt)}',
                        style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted),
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
                          style: GoogleFonts.figtree(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: AppColors.ink,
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
      ),
    );
  }
}
