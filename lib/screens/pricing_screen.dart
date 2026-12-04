import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/user_profile.dart';
import '../models/workspace_team.dart';
import '../services/local_cache_service.dart';
import '../services/paystack_service.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../widgets/network_error_dialog.dart';
import 'paystack_checkout_screen.dart';

enum PricingFocus { general, units, pro, business }

class PricingScreen extends StatefulWidget {
  final PricingFocus initialFocus;
  final UserProfile? initialProfile;

  const PricingScreen({
    super.key,
    this.initialFocus = PricingFocus.general,
    this.initialProfile,
  });

  @override
  State<PricingScreen> createState() => _PricingScreenState();
}

class _PricingScreenState extends State<PricingScreen> {
  PlatformPricing _pricing = PlatformPricing.defaults;
  UserProfile? _profile;
  WorkspaceSummary? _activeWorkspace;

  bool _isYearly = false;
  int _selectedUnitPackCount = 50;
  bool _loading = true;
  bool _processingCheckout = false;
  bool _syncingPayments = false;
  bool _madeSuccessfulPurchase = false;

  @override
  void initState() {
    super.initState();
    final uid = SupabaseService.currentUser?.id;
    _profile = widget.initialProfile ??
        LocalCacheService.getCachedUserProfile(expectedUserId: uid);
    _activeWorkspace = WorkspaceService.getCachedActiveWorkspace();
    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    try {
      final results = await Future.wait<dynamic>([
        PaystackService.fetchPlatformPricing().catchError((_) => PlatformPricing.defaults),
        SupabaseService.getUserProfile().catchError((_) => _profile),
        WorkspaceService.getActiveWorkspace().catchError((_) => _activeWorkspace),
      ]);

      if (!mounted) return;
      final fetchedProfile = results[1] as UserProfile?;
      final fetchedWorkspace = results[2] as WorkspaceSummary?;
      final activePlan = (fetchedProfile?.activePlanId ?? '').toLowerCase();

      setState(() {
        _pricing = results[0] as PlatformPricing;
        if (fetchedProfile != null) _profile = fetchedProfile;
        if (fetchedWorkspace != null) _activeWorkspace = fetchedWorkspace;
        if (activePlan.contains('year') || activePlan.contains('annual')) {
          _isYearly = true;
        }
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _startPaystackPayment(PaystackPurchaseOption option) async {
    if (_processingCheckout) return;

    setState(() => _processingCheckout = true);
    try {
      final initSession = await PaystackService.initializeCheckout(option: option);
      if (!mounted) return;
      setState(() => _processingCheckout = false);

      final outcome = await Navigator.of(context).push<PaystackCheckoutOutcome>(
        MaterialPageRoute(
          builder: (_) => PaystackCheckoutScreen(
            option: option,
            initSession: initSession,
          ),
        ),
      );

      if (!mounted || outcome == null) return;

      if (outcome.completed) {
        _madeSuccessfulPurchase = true;
        await _loadInitialData();
        if (!mounted) return;
        await _showActivationSuccessDialog(option);
      } else if (outcome.pendingReconciliation) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(outcome.message ?? 'Payment received and activating shortly.'),
            backgroundColor: AppColors.primaryDeep,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _processingCheckout = false);
      final msg = NetworkErrorHelper.isNetworkError(e)
          ? 'No internet connection. Please connect and try again.'
          : NetworkErrorHelper.getFriendlyMessage(
              e,
              context: 'mobile_paystack_init',
              fallbackMessage: e.toString().replaceFirst('Exception: ', ''),
            );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Future<void> _handleSyncPendingPayments() async {
    if (_syncingPayments) return;
    setState(() => _syncingPayments = true);
    try {
      final res = await PaystackService.autoReconcilePendingPayments();
      if (!mounted) return;
      if (res.reconciledCount > 0) {
        _madeSuccessfulPurchase = true;
        await _loadInitialData();
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.message ??
                (res.reconciledCount > 0
                    ? 'Payment restored successfully!'
                    : 'No pending uncredited payments found.'),
          ),
          backgroundColor:
              res.reconciledCount > 0 ? AppColors.primary : AppColors.ink,
        ),
      );
    } finally {
      if (mounted) setState(() => _syncingPayments = false);
    }
  }

  Future<void> _showActivationSuccessDialog(PaystackPurchaseOption option) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.cardRadius),
          side: const BorderSide(color: AppColors.border),
        ),
        backgroundColor: AppColors.surface,
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: AppColors.primaryTint,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.primaryTintBorder),
                ),
                child: const Icon(
                  Icons.check_circle_rounded,
                  color: AppColors.primary,
                  size: 32,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Payment Confirmed!',
                textAlign: TextAlign.center,
                style: GoogleFonts.figtree(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${option.title} (${AppConstants.formatNaira(option.amountNaira)}) is now active on your account.',
                textAlign: TextAlign.center,
                style: GoogleFonts.figtree(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.muted,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: AppTheme.buttonHeight,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    Navigator.of(context).pop(true);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                    ),
                  ),
                  child: Text(
                    'Continue',
                    style: GoogleFonts.figtree(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool get _isProCurrentCycle {
    final p = _profile;
    if (p == null) return false;
    if (p.hasActiveBusinessWorkspace || !p.isProActive) return false;
    final activeId = (p.activePlanId ?? '').toLowerCase();
    if (activeId.contains('year') || activeId.contains('annual')) return _isYearly;
    if (activeId.contains('month')) return !_isYearly;
    return p.isProActive;
  }

  bool get _isBizCurrentCycle {
    final p = _profile;
    if (p == null || !p.hasActiveBusinessWorkspace) return false;
    if (p.isInvitedTeamMember) return false;
    final activeId = (p.activePlanId ?? '').toLowerCase();
    if (activeId.contains('year') || activeId.contains('annual')) return _isYearly;
    if (activeId.contains('month')) return !_isYearly;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final email = _profile?.email ?? SupabaseService.currentUser?.email ?? '';
    final isInvitedStaff = _profile?.isInvitedTeamMember ?? false;

    final selectedPack = _pricing.unitPacks.firstWhere(
      (p) => p.units == _selectedUnitPackCount,
      orElse: () => _pricing.unitPacks[2],
    );

    final orderedSections = <Widget>[
      if (widget.initialFocus == PricingFocus.business) ...[
        _buildBusinessCard(),
        const SizedBox(height: 14),
        _buildProCard(),
        const SizedBox(height: 14),
        _buildPaygCard(selectedPack),
      ] else if (widget.initialFocus == PricingFocus.units) ...[
        _buildPaygCard(selectedPack),
        const SizedBox(height: 14),
        _buildProCard(),
        const SizedBox(height: 14),
        _buildBusinessCard(),
      ] else ...[
        _buildProCard(),
        const SizedBox(height: 14),
        _buildBusinessCard(),
        const SizedBox(height: 14),
        _buildPaygCard(selectedPack),
      ],
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_processingCheckout) {
          Navigator.of(context).pop(_madeSuccessfulPurchase);
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.ink,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: _processingCheckout
                ? null
                : () => Navigator.of(context).pop(_madeSuccessfulPurchase),
          ),
          title: Text(
            'Plans & Billing',
            style: GoogleFonts.figtree(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
              letterSpacing: -0.3,
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: AppTheme.statusChip(
                    background: AppColors.primaryTint,
                    borderColor: AppColors.primaryTintBorder,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.lock_rounded, size: 12, color: AppColors.primaryDeep),
                      const SizedBox(width: 4),
                      Text(
                        'Paystack',
                        style: GoogleFonts.figtree(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDeep,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(1),
            child: Divider(height: 1, thickness: 1, color: AppColors.border),
          ),
        ),
        body: Stack(
          children: [
            SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildCurrentPlanCard(email),
                  if (isInvitedStaff) ...[
                    const SizedBox(height: 12),
                    _buildStaffNotice(),
                  ],
                  const SizedBox(height: 16),
                  _buildBillingCycleToggle(),
                  const SizedBox(height: 16),
                  ...orderedSections,
                  const SizedBox(height: 18),
                  _buildReconcileFooter(),
                ],
              ),
            ),
            if (_processingCheckout)
              Container(
                color: Colors.black.withValues(alpha: 0.4),
                child: Center(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 32),
                    padding: const EdgeInsets.all(22),
                    decoration: AppTheme.flatCard(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(color: AppColors.primary),
                        const SizedBox(height: 14),
                        Text(
                          'Preparing secure Paystack checkout...',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.figtree(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrentPlanCard(String email) {
    final p = _profile;
    final badge = p?.planBadge ?? (_loading ? 'LOADING' : 'STARTER');
    final title = p?.planTitle ?? 'Free Starter Plan';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: AppColors.inkBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: AppTheme.statusChip(background: AppColors.primaryTint),
                child: Text(
                  badge,
                  style: GoogleFonts.figtree(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primaryDeep,
                  ),
                ),
              ),
              Text(
                title,
                style: GoogleFonts.figtree(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.white,
                ),
              ),
            ],
          ),
          if (email.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.account_circle_outlined,
                    size: 15, color: AppColors.inkMutedText),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Billing account: $email',
                    style: GoogleFonts.figtree(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.inkMutedText,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 4),
          Text(
            'Instant Naira checkout with Card, Bank Transfer, USSD & OPay using your signed-in account.',
            style: GoogleFonts.figtree(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.inkMutedText,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStaffNotice() {
    final wsName = _activeWorkspace?.businessName ?? 'your employer workspace';
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.infoTint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.infoBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, size: 18, color: AppColors.infoDark),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'You are currently signed in as team staff under $wsName. Any plan you purchase here upgrades your own personal workspace.',
              style: GoogleFonts.figtree(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.infoDark,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBillingCycleToggle() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _isYearly = false),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
                decoration: BoxDecoration(
                  color: !_isYearly ? AppColors.ink : AppColors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Monthly Billing',
                  style: GoogleFonts.figtree(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: !_isYearly ? AppColors.white : AppColors.muted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _isYearly = true),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
                decoration: BoxDecoration(
                  color: _isYearly ? AppColors.ink : AppColors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Annual · Save ${_pricing.proYearlySavingsPct}%',
                  style: GoogleFonts.figtree(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: _isYearly ? AppColors.white : AppColors.muted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProCard() {
    final price = _isYearly ? _pricing.proYearly : _pricing.proMonthly;
    final period = _isYearly ? '/year' : '/month';
    final isCurrent = _isProCurrentCycle;
    final isExpired = (_profile?.isPlanFinished ?? false) && !(_profile?.isPayAsYouGo ?? false);

    return _PlanCardContainer(
      highlighted: !(_profile?.hasActiveBusinessWorkspace ?? false),
      badge: isCurrent ? 'CURRENT PLAN' : 'MOST POPULAR',
      badgeBg: isCurrent ? AppColors.primaryTint : AppColors.primary,
      badgeFg: isCurrent ? AppColors.primaryDeep : AppColors.white,
      title: 'Pro Unlimited',
      subtitle: 'Unlimited invoices + complete solo business tools',
      priceText: AppConstants.formatNaira(price),
      periodText: period,
      savingsText: _isYearly && _pricing.proYearlySavings > 0
          ? 'Save ${AppConstants.formatNaira(_pricing.proYearlySavings)}/yr vs monthly'
          : null,
      features: const [
        'Unlimited invoices & edits (watermark-free PDFs)',
        'Quotations & 1-click convert to invoice',
        'Customer CRM directory & ledger history',
        'Operating expenses & partial payment receipts',
        'Financial analytics & multi-currency support',
      ],
      ctaLabel: isCurrent
          ? 'Current Active Plan'
          : (isExpired
              ? 'Renew Pro · ${AppConstants.formatNaira(price)}'
              : 'Pay ${AppConstants.formatNaira(price)} with Paystack'),
      onPressed: isCurrent
          ? null
          : () => _startPaystackPayment(
                PaystackPurchaseOption.pro(
                  yearly: _isYearly,
                  pricing: _pricing,
                ),
              ),
      buttonColor: AppColors.primary,
    );
  }

  Widget _buildBusinessCard() {
    final price = _isYearly ? _pricing.businessYearly : _pricing.businessMonthly;
    final period = _isYearly ? '/year' : '/month';
    final isCurrent = _isBizCurrentCycle;

    return _PlanCardContainer(
      highlighted: (_profile?.hasActiveBusinessWorkspace ?? false) ||
          widget.initialFocus == PricingFocus.business,
      badge: isCurrent ? 'ACTIVE WORKSPACE' : 'TEAM + PROFIT ENGINE',
      badgeBg: AppColors.infoTint,
      badgeFg: AppColors.infoDark,
      title: 'Business Workspace',
      subtitle: 'Multi-user team collaboration & unit profit analytics',
      priceText: AppConstants.formatNaira(price),
      periodText: period,
      savingsText: _isYearly && _pricing.businessYearlySavings > 0
          ? 'Save ${AppConstants.formatNaira(_pricing.businessYearlySavings)}/yr vs monthly'
          : null,
      features: const [
        'Everything in Pro Unlimited included',
        'Multi-user Team Workspace (up to 5 staff seats)',
        'Granular roles (Admin, Accountant, Sales, Viewer)',
        'Private line-item unit cost & gross profit margins',
        'Team activity logs, oversight filtering & consolidation',
      ],
      ctaLabel: isCurrent
          ? 'Current Active Plan'
          : ((_profile?.hasActiveBusinessWorkspace ?? false)
              ? 'Switch Billing Cycle · ${AppConstants.formatNaira(price)}'
              : 'Pay ${AppConstants.formatNaira(price)} with Paystack'),
      onPressed: isCurrent
          ? null
          : () => _startPaystackPayment(
                PaystackPurchaseOption.business(
                  yearly: _isYearly,
                  pricing: _pricing,
                ),
              ),
      buttonColor: AppColors.ink,
    );
  }

  Widget _buildPaygCard(UnitPackOption selectedPack) {
    return Container(
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: AppTheme.statusChip(
                  background: AppColors.background,
                  borderColor: AppColors.border,
                ),
                child: Text(
                  'NO SUBSCRIPTION',
                  style: GoogleFonts.figtree(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.inkSoft,
                  ),
                ),
              ),
              Text(
                'Pay-As-You-Go Units',
                style: GoogleFonts.figtree(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Buy invoice credits once. Credits never expire and immediately remove watermarks from PDFs.',
            style: GoogleFonts.figtree(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.muted,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _pricing.unitPacks.map((pack) {
              final selected = pack.units == selectedPack.units;
              return InkWell(
                onTap: () => setState(() => _selectedUnitPackCount = pack.units),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: selected ? AppColors.primaryTint : AppColors.background,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected ? AppColors.primary : AppColors.border,
                      width: selected ? 1.5 : 1,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${pack.units} Units',
                            style: GoogleFonts.figtree(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: selected ? AppColors.primaryDeep : AppColors.ink,
                            ),
                          ),
                          if (pack.popular) ...[
                            const SizedBox(width: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: AppColors.primary,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'BEST',
                                style: GoogleFonts.figtree(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.white,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        AppConstants.formatNaira(pack.priceNaira),
                        style: GoogleFonts.figtree(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: selected ? AppColors.primaryDeep : AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: AppTheme.buttonHeight,
            child: OutlinedButton(
              onPressed: () => _startPaystackPayment(
                PaystackPurchaseOption.unitPack(selectedPack),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.ink,
                side: const BorderSide(color: AppColors.inkBorder),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                ),
              ),
              child: Text(
                'Buy ${selectedPack.units} Units · ${AppConstants.formatNaira(selectedPack.priceNaira)}',
                style: GoogleFonts.figtree(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReconcileFooter() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Already paid via Paystack?',
            style: GoogleFonts.figtree(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'If you completed a transfer or closed checkout early, tap below to verify and credit your account immediately.',
            style: GoogleFonts.figtree(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.muted,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _syncingPayments ? null : _handleSyncPendingPayments,
              icon: _syncingPayments
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    )
                  : const Icon(Icons.verified_outlined, size: 17, color: AppColors.primaryDeep),
              label: Text(
                _syncingPayments ? 'Checking Paystack...' : 'Check / Sync Pending Payment',
                style: GoogleFonts.figtree(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primaryDeep,
                ),
              ),
              style: OutlinedButton.styleFrom(
                backgroundColor: AppColors.primaryTint,
                side: const BorderSide(color: AppColors.primaryTintBorder),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(vertical: 11),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanCardContainer extends StatelessWidget {
  final bool highlighted;
  final String badge;
  final Color badgeBg;
  final Color badgeFg;
  final String title;
  final String subtitle;
  final String priceText;
  final String periodText;
  final String? savingsText;
  final List<String> features;
  final String ctaLabel;
  final VoidCallback? onPressed;
  final Color buttonColor;

  const _PlanCardContainer({
    required this.highlighted,
    required this.badge,
    required this.badgeBg,
    required this.badgeFg,
    required this.title,
    required this.subtitle,
    required this.priceText,
    required this.periodText,
    this.savingsText,
    required this.features,
    required this.ctaLabel,
    required this.onPressed,
    required this.buttonColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(
          color: highlighted ? AppColors.primary : AppColors.border,
          width: highlighted ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: AppTheme.statusChip(background: badgeBg),
            child: Text(
              badge,
              style: GoogleFonts.figtree(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: badgeFg,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: GoogleFonts.figtree(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: GoogleFonts.figtree(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 4,
            children: [
              Text(
                priceText,
                style: GoogleFonts.figtree(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                  letterSpacing: -0.6,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text(
                  periodText,
                  style: GoogleFonts.figtree(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ],
          ),
          if (savingsText != null) ...[
            const SizedBox(height: 4),
            Text(
              savingsText!,
              style: GoogleFonts.figtree(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.primaryDeep,
              ),
            ),
          ],
          const SizedBox(height: 14),
          ...features.map(
            (feat) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(Icons.check_circle_rounded,
                        size: 16, color: AppColors.primary),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      feat,
                      style: GoogleFonts.figtree(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: AppTheme.buttonHeight,
            child: ElevatedButton(
              onPressed: onPressed,
              style: ElevatedButton.styleFrom(
                backgroundColor: onPressed == null ? AppColors.background : buttonColor,
                foregroundColor: onPressed == null ? AppColors.muted : AppColors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                ),
              ),
              child: Text(
                ctaLabel,
                style: GoogleFonts.figtree(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
