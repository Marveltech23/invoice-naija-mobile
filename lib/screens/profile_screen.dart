import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/invoice.dart';
import '../models/user_profile.dart';
import '../models/workspace_team.dart';
import '../services/app_refresh_service.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/local_cache_service.dart';
import '../services/notification_service.dart';
import '../services/reconciliation_service.dart';
import '../widgets/cached_business_logo.dart';
import '../widgets/legal_links_row.dart';
import '../widgets/network_error_dialog.dart';
import 'login_screen.dart';
import 'pending_reconciliation_screen.dart';
import 'pricing_screen.dart';
import 'team_workspace_screen.dart';
import 'whatsapp_assistant_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  UserProfile? _profile;
  WorkspaceSummary? _activeWorkspace;
  List<Invoice> _invoices = [];
  bool _loading = true;
  bool _saving = false;
  bool _notificationsEnabled = true;

  final _formKey = GlobalKey<FormState>();
  final _businessNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _addressController = TextEditingController();
  final _logoUrlController = TextEditingController();
  final _taxIdController = TextEditingController();
  final _bankNameController = TextEditingController();
  final _accountNameController = TextEditingController();
  final _accountNumberController = TextEditingController();

  bool get _isRestrictedPendingWorkspace =>
      _activeWorkspace == null && (_profile?.isInvitedTeamMember == true);

  bool get _canManageSettings => _activeWorkspace != null
      ? _activeWorkspace!.canManageSettings
      : !_isRestrictedPendingWorkspace;

  bool get _canRecordPayments => _activeWorkspace != null
      ? _activeWorkspace!.canRecordPayments
      : !_isRestrictedPendingWorkspace;

  @override
  void initState() {
    super.initState();
    WeeklyReconciliationService.auditVersion.addListener(_onAuditVersionChanged);
    WorkspaceService.workspaceVersion.addListener(_onWorkspaceChanged);
    AppRefreshService.tabRefreshTick.addListener(_onTabRefreshTick);
    AppRefreshService.dataVersion.addListener(_onDataVersionChanged);
    _notificationsEnabled = LocalCacheService.getNotificationsEnabled();
    final userId = SupabaseService.currentUser?.id ?? '';
    final cached = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    _activeWorkspace = WorkspaceService.getCachedActiveWorkspace();
    if (cached != null) {
      _profile = cached;
      _invoices = LocalCacheService.getCachedInvoices();
      _loading = false;
      _populateFields(cached);
    }
    _loadProfile(silent: cached != null);
  }

  void _onTabRefreshTick() {
    if (!mounted || !AppRefreshService.matchesTab(4)) return;
    _loadProfile(silent: true, forceRefresh: true);
  }

  void _onDataVersionChanged() {
    if (!mounted) return;
    _loadProfile(silent: true);
  }

  void _onWorkspaceChanged() {
    if (!mounted) return;
    _activeWorkspace = WorkspaceService.getCachedActiveWorkspace();
    _loadProfile(silent: false, forceRefresh: true);
  }

  void _onAuditVersionChanged() {
    if (!mounted) return;
    setState(() {
      _invoices = LocalCacheService.getCachedInvoices();
    });
  }

  @override
  void dispose() {
    WeeklyReconciliationService.auditVersion.removeListener(_onAuditVersionChanged);
    WorkspaceService.workspaceVersion.removeListener(_onWorkspaceChanged);
    AppRefreshService.tabRefreshTick.removeListener(_onTabRefreshTick);
    AppRefreshService.dataVersion.removeListener(_onDataVersionChanged);
    _businessNameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _addressController.dispose();
    _logoUrlController.dispose();
    _taxIdController.dispose();
    _bankNameController.dispose();
    _accountNameController.dispose();
    _accountNumberController.dispose();
    super.dispose();
  }

  void _populateFields(UserProfile profile) {
    _businessNameController.text = profile.businessName ?? '';
    _phoneController.text = profile.businessPhone ?? '';
    _emailController.text = profile.businessEmail ?? profile.email;
    _addressController.text = profile.businessAddress ?? '';
    _logoUrlController.text = profile.logoUrl ?? '';
    _taxIdController.text = profile.taxId ?? '';
    _bankNameController.text = profile.bankName ?? '';
    _accountNameController.text = profile.accountName ?? '';
    _accountNumberController.text = profile.accountNumber ?? '';
  }

  Future<void> _loadProfile({bool silent = false, bool forceRefresh = false}) async {
    if (!silent) setState(() => _loading = true);
    final results = await Future.wait([
      SupabaseService.getUserProfile(forceRefresh: forceRefresh),
      SupabaseService.getInvoices(forceRefresh: forceRefresh),
      WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh).catchError((_) => null),
    ]);
    if (mounted) {
      final profile = results[0] as UserProfile?;
      final invoices = results[1] as List<Invoice>;
      final workspace = results[2] as WorkspaceSummary?;
      setState(() {
        _profile = profile;
        _invoices = invoices;
        _activeWorkspace = workspace;
        _notificationsEnabled = LocalCacheService.getNotificationsEnabled();
        _loading = false;
        if (profile != null) {
          _populateFields(profile);
        }
      });
      final userId = SupabaseService.currentUser?.id ?? '';
      if (userId.isNotEmpty) {
        InvoiceNotificationService.syncInvoiceNotifications(
          invoices: invoices,
          profile: profile,
          userId: userId,
        ).catchError((_) {});
      }
    }
  }

  Future<void> _openTeamWorkspace() async {
    final switched = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const TeamWorkspaceScreen()),
    );
    if (mounted) {
      _loadProfile(silent: switched != true);
    }
  }

  Future<void> _toggleNotifications(bool enabled) async {
    setState(() => _notificationsEnabled = enabled);
    await LocalCacheService.setNotificationsEnabled(enabled);
    final userId = SupabaseService.currentUser?.id ?? '';
    if (enabled) {
      final permitted = await InvoiceNotificationService.requestPermissions();
      if (!permitted && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Enable notifications in your phone settings for InvoiceNaija to receive due-date alerts.',
            ),
            backgroundColor: AppColors.warning,
            duration: Duration(seconds: 5),
          ),
        );
      }
      if (userId.isNotEmpty) {
        await InvoiceNotificationService.syncInvoiceNotifications(
          invoices: _invoices,
          profile: _profile,
          userId: userId,
        );
      }
    } else {
      await InvoiceNotificationService.cancelAllScheduled();
    }
  }

  Future<void> _runPendingCheckNow() async {
    if (!_canRecordPayments) return;
    final userId = SupabaseService.currentUser?.id ?? '';
    final eval = WeeklyReconciliationService.evaluateForUser(
      userId: userId,
      invoices: _invoices,
    );
    final pendingList = <Invoice>[
      ...eval.dueOrOverdueInvoices,
      ...eval.otherPendingInvoices,
    ];

    if (pendingList.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('All invoices are paid. Nothing pending to check.'),
            backgroundColor: AppColors.primary,
          ),
        );
      }
      return;
    }

    final updated = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PendingReconciliationScreen(
          invoicesToReview: pendingList,
          isForced: false,
          isWeeklyAudit: true,
          headline: 'Weekly Record Check',
          reason:
              'Review your pending invoices and confirm which ones have been paid to keep your records up to date.',
          profile: _profile,
        ),
      ),
    );
    if (updated == true && mounted) {
      _loadProfile(silent: true);
    }
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _saving = true);
    try {
      await SupabaseService.updateBusinessProfile(
        businessName: _businessNameController.text.trim(),
        phone: _phoneController.text.trim().isEmpty ? null : _phoneController.text.trim(),
        email: _emailController.text.trim().isEmpty ? null : _emailController.text.trim(),
        address: _addressController.text.trim().isEmpty ? null : _addressController.text.trim(),
        logoUrl: _logoUrlController.text.trim().isEmpty ? null : _logoUrlController.text.trim(),
        taxId: _taxIdController.text.trim().isEmpty ? null : _taxIdController.text.trim(),
        bankName: _bankNameController.text.trim().isEmpty ? null : _bankNameController.text.trim(),
        accountName: _accountNameController.text.trim().isEmpty ? null : _accountNameController.text.trim(),
        accountNumber: _accountNumberController.text.trim().isEmpty ? null : _accountNumberController.text.trim(),
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Business profile updated.'),
            backgroundColor: AppColors.primary,
          ),
        );
        _loadProfile();
      }
    } catch (e, st) {
      if (mounted) {
        if (NetworkErrorHelper.isNetworkError(e)) {
          NetworkErrorHelper.showOfflineModal(context, onRetry: _saveProfile);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(NetworkErrorHelper.getFriendlyMessage(
                e,
                stackTrace: st,
                context: 'update_business_profile',
                fallbackMessage: 'Unable to update your profile right now. Please try again.',
              )),
              backgroundColor: AppColors.danger,
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _handleSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Log Out',
          style: GoogleFonts.figtree(fontWeight: FontWeight.w700, color: AppColors.ink),
        ),
        content: Text(
          'Are you sure you want to log out of InvoiceNaija?',
          style: GoogleFonts.figtree(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Cancel',
              style: GoogleFonts.figtree(color: AppColors.muted, fontWeight: FontWeight.w600),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: AppColors.white,
              minimumSize: const Size(0, 44),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Log Out',
              style: GoogleFonts.figtree(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await SupabaseService.signOut();
      if (mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
      }
    }
  }

  void _openTeamWorkspaceScreen() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const TeamWorkspaceScreen()),
    );
  }

  Future<void> _showActiveStaffBlockedDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Remove Active Staff First',
          style: GoogleFonts.figtree(fontWeight: FontWeight.w700, color: AppColors.ink),
        ),
        content: Text(
          'You own a Business Workspace with active team members. Remove or offboard all staff members in Team Workspace before deleting your account.',
          style: GoogleFonts.figtree(fontSize: 14, color: AppColors.inkSoft, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Close',
              style: GoogleFonts.figtree(color: AppColors.muted, fontWeight: FontWeight.w600),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _openTeamWorkspaceScreen();
            },
            child: Text(
              'Open Team Workspace',
              style: GoogleFonts.figtree(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleDeleteAccount() async {
    final isStaff = _profile?.isInvitedTeamMember == true;
    final activeStaffCount = _profile?.activeTeamMemberCount ?? 0;

    if (!isStaff && activeStaffCount > 0) {
      await _showActiveStaffBlockedDialog();
      return;
    }

    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _DeleteAccountDialog(
        isStaff: isStaff,
        workspaceName: _activeWorkspace?.businessName,
        hasActivePaidPlan: (_profile?.isUnlimited ?? false) && !isStaff,
      ),
    );

    if (!mounted) return;
    if (result == 'staff_blocked') {
      await _showActiveStaffBlockedDialog();
      return;
    }
    if (result == 'deleted') {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Your InvoiceNaija account has been permanently deleted.'),
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Text(
          'Settings & Profile',
          style: GoogleFonts.figtree(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: AppColors.ink,
          ),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.border),
        ),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : RefreshIndicator(
              color: AppColors.primary,
              onRefresh: () => _loadProfile(silent: true, forceRefresh: true),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(AppTheme.screenPadding),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSubscriptionCard(),
                    const SizedBox(height: AppTheme.cardGap),
                    _buildTeamWorkspaceCard(),
                    const SizedBox(height: AppTheme.cardGap),
                    _buildWhatsAppAssistantCard(),
                    const SizedBox(height: AppTheme.cardGap),
                    _buildWeeklyAuditAndAlertsCard(),
                    const SizedBox(height: AppTheme.cardGap),
                    _buildBusinessInfoSection(),
                    const SizedBox(height: AppTheme.cardGap),
                    _buildBankingSection(),
                    const SizedBox(height: 20),
                    _buildSaveButton(),
                    const SizedBox(height: 16),
                    _buildLegalCard(),
                    const SizedBox(height: 16),
                    _buildLogOutButton(),
                    const SizedBox(height: 12),
                    _buildDeleteAccountButton(),
                    const SizedBox(height: 28),
                  ],
                ),
              ),
            ),
          ),
    );
  }

  Widget _buildSubscriptionCard() {
    final profile = _profile;
    final isAdmin = profile?.isAdmin ?? false;
    final isBusiness = profile?.hasActiveBusinessWorkspace ?? false;
    final isInvitedStaff = profile?.isInvitedTeamMember ?? false;
    final isPro = profile?.isProActive ?? false;
    final isPayg = profile?.isPayAsYouGo ?? false;
    final isPlanFinished = profile?.isPlanFinished ?? false;
    final isUnlimited = profile?.isUnlimited ?? false;
    final units = profile?.paymentUnits ?? 0;
    final planEndsAt = profile?.effectivePlanEndsAt;

    final Color badgeBg;
    final Color badgeFg;
    if (isPlanFinished || (isPayg && units <= 0)) {
      badgeBg = AppColors.warningTint;
      badgeFg = AppColors.warningDark;
    } else if (isAdmin || isBusiness || isPro || (isPayg && units > 0)) {
      badgeBg = AppColors.primaryTint;
      badgeFg = AppColors.primaryDeep;
    } else {
      badgeBg = AppColors.inkSoft;
      badgeFg = AppColors.white;
    }

    final String badgeText = profile?.planBadge ?? 'STARTER PLAN';
    final String headlineText;
    final String detailText;
    if (isAdmin) {
      headlineText = 'Platform Admin Access';
      detailText = 'Full administrative platform control with unlimited invoicing and team seats.';
    } else if (isBusiness && isInvitedStaff) {
      headlineText = 'Team Workspace Member';
      detailText = 'Your invoicing and watermark-free exports are covered by ${_activeWorkspace?.businessName ?? "your workspace owner"}\'s Business Plan.';
    } else if (isBusiness) {
      final staffCount = profile?.activeTeamMemberCount ?? 0;
      final expiryNote = planEndsAt != null ? ' · Active until ${AppConstants.formatDate(planEndsAt)}' : '';
      headlineText = 'Business Workspace Active';
      detailText = 'Unlimited invoicing, white-label branding, and $staffCount/${TeamPermissions.maxStaffSeats} staff seats used$expiryNote.';
    } else if (isPro) {
      final expiryNote = planEndsAt != null ? ' · Active until ${AppConstants.formatDate(planEndsAt)}' : '';
      headlineText = 'Unlimited Invoicing';
      detailText = 'Watermark-free access to invoices, quotations, and receipts$expiryNote.';
    } else if (isPayg && units > 0) {
      headlineText = '$units Paid Units Remaining';
      detailText = 'Pay-as-you-go units never expire and include watermark-free documents.';
    } else if (isPayg && units <= 0) {
      headlineText = '0 Paid Units Remaining';
      detailText = AppConstants.allowsDirectPaystack
          ? 'Your pay-as-you-go units have finished. Top up now with Paystack to continue creating invoices.'
          : 'Your pay-as-you-go invoice units have been used.';
    } else if (isPlanFinished) {
      headlineText = 'Subscription Expired';
      detailText = AppConstants.allowsDirectPaystack
          ? 'Your previous paid plan has ended. Renew now with Paystack to restore unlimited access.'
          : 'Your previous paid plan period has ended.';
    } else {
      headlineText = '${units.clamp(0, 3)} of 3 Starter Invoices Left';
      detailText = AppConstants.allowsDirectPaystack
          ? 'Free Starter includes 3 lifetime invoices. Upgrade anytime with Paystack.'
          : 'Free Starter includes 3 lifetime invoices. Plans active on your account sync automatically.';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: AppColors.inkBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: AppTheme.statusChip(background: badgeBg),
                child: Text(
                  badgeText,
                  style: GoogleFonts.figtree(
                    color: badgeFg,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  _profile?.email ?? '',
                  style: GoogleFonts.figtree(
                    color: AppColors.inkMutedText,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            headlineText,
            style: GoogleFonts.figtree(
              color: AppColors.white,
              fontSize: 21,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            detailText,
            style: GoogleFonts.figtree(
              color: AppColors.inkMutedText,
              fontSize: 13,
              fontWeight: FontWeight.w500,
              height: 1.4,
            ),
          ),
          if (profile?.isStarter == true) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (units / 3).clamp(0.0, 1.0),
                backgroundColor: AppColors.inkSoft,
                valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primaryLight),
                minHeight: 6,
              ),
            ),
          ],
          if (!isInvitedStaff) ...[
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: OutlinedButton.icon(
                onPressed: () async {
                  if (AppConstants.allowsDirectPaystack) {
                    final upgraded = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => PricingScreen(initialProfile: _profile),
                      ),
                    );
                    if (upgraded == true && mounted) {
                      _loadProfile(silent: false, forceRefresh: true);
                    }
                  } else {
                    await _loadProfile(silent: false, forceRefresh: true);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Account plan status refreshed.'),
                          backgroundColor: AppColors.primary,
                        ),
                      );
                    }
                  }
                },
                icon: Icon(
                  AppConstants.allowsDirectPaystack
                      ? Icons.credit_card_rounded
                      : Icons.sync_rounded,
                  size: 16,
                  color: AppColors.white,
                ),
                label: Text(
                  AppConstants.allowsDirectPaystack
                      ? (isUnlimited
                          ? 'Manage Plan & Billing'
                          : (isPayg && units > 0
                              ? 'Buy More Units or Upgrade'
                              : (isPlanFinished ? 'Renew Plan Now' : 'Upgrade Plan or Buy Units')))
                      : 'Refresh Account Plan',
                  style: GoogleFonts.figtree(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: AppColors.white,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppColors.inkSoft,
                  foregroundColor: AppColors.white,
                  side: const BorderSide(color: AppColors.inkBorder),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTeamWorkspaceCard() {
    final wsName = _activeWorkspace?.businessName ?? _profile?.businessName ?? 'Your Business Workspace';
    final roleLabel = _activeWorkspace?.displayRole ?? 'Owner';
    final staffCount = _profile?.activeTeamMemberCount ?? 0;
    final hasBizSub = _profile?.hasActiveBusinessWorkspace ?? false;

    return Container(
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.primaryTint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.groups_rounded, color: AppColors.primary, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Team Workspace & Staff',
                  style: GoogleFonts.figtree(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: AppTheme.statusChip(
                  background: AppColors.primaryTint,
                  borderColor: AppColors.primaryTintBorder,
                ),
                child: Text(
                  roleLabel.toUpperCase(),
                  style: GoogleFonts.figtree(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryDeep,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            hasBizSub
                ? 'Active Business Workspace: $wsName ($staffCount/${TeamPermissions.maxStaffSeats} staff seats active). Manage staff, roles, or switch workspaces.'
                : 'Active workspace: $wsName. Invite staff, manage roles, or switch between company workspaces.',
            style: GoogleFonts.figtree(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.muted,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton.icon(
              onPressed: _openTeamWorkspace,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.ink,
                backgroundColor: AppColors.surface,
                side: const BorderSide(color: AppColors.border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                ),
              ),
              icon: const Icon(Icons.manage_accounts_rounded, size: 18, color: AppColors.ink),
              label: Text(
                'Manage Team & Workspaces',
                style: GoogleFonts.figtree(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeeklyAuditAndAlertsCard() {
    final userId = SupabaseService.currentUser?.id ?? '';
    final eval = WeeklyReconciliationService.evaluateForUser(
      userId: userId,
      invoices: _invoices,
    );
    final lastAuditText = eval.lastAuditAt != null
        ? AppConstants.formatDate(eval.lastAuditAt!)
        : 'Not completed yet';
    final nextCheckText = AppConstants.formatDate(eval.nextAuditDueAt);

    return Container(
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.primaryTint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.notifications_active_rounded,
                  color: AppColors.primary,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Weekly Record Check & Alerts',
                  style: GoogleFonts.figtree(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: AppTheme.statusChip(
                  background: eval.isRequired ? AppColors.dangerTint : AppColors.primaryTint,
                  borderColor: eval.isRequired ? AppColors.dangerBorder : AppColors.primaryTintBorder,
                ),
                child: Text(
                  eval.isRequired ? 'ACTION NEEDED' : 'VERIFIED',
                  style: GoogleFonts.figtree(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: eval.isRequired ? AppColors.dangerDark : AppColors.primaryDeep,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Get notified when pending invoices reach their due date and run a weekly paid/pending record audit.',
            style: GoogleFonts.figtree(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.muted,
              height: 1.4,
            ),
          ),
          const Divider(height: 24, color: AppColors.border),
          Row(
            children: [
              Expanded(
                child: _buildAuditMiniMetric(
                  'Due / Overdue',
                  '${eval.dueCount}',
                  eval.dueCount > 0 ? AppColors.danger : AppColors.ink,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildAuditMiniMetric(
                  'Total Pending',
                  '${eval.totalUnpaidCount}',
                  AppColors.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                'Last check: $lastAuditText',
                style: GoogleFonts.figtree(
                  fontSize: 12,
                  color: AppColors.muted,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Text(
                'Next check: $nextCheckText',
                style: GoogleFonts.figtree(
                  fontSize: 12,
                  color: AppColors.primaryDeep,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: AppColors.white,
              activeTrackColor: AppColors.primary,
              inactiveThumbColor: AppColors.muted,
              inactiveTrackColor: AppColors.surfaceMuted,
              title: Text(
                'Smart Phone Alerts',
                style: GoogleFonts.figtree(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              subtitle: Text(
                'Due invoices, overdue follow-ups, expiring quotes, weekly briefings & plan renewals',
                style: GoogleFonts.figtree(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.muted,
                ),
              ),
              value: _notificationsEnabled,
              onChanged: _toggleNotifications,
            ),
          ),
          if (_canRecordPayments) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: OutlinedButton.icon(
                onPressed: _runPendingCheckNow,
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppColors.primaryTint,
                  foregroundColor: AppColors.primaryDeep,
                  side: const BorderSide(color: AppColors.primaryTintBorder),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                  ),
                ),
                icon: const Icon(Icons.fact_check_rounded, size: 17),
                label: Text(
                  'Check Pending Invoices',
                  style: GoogleFonts.figtree(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAuditMiniMetric(String label, String value, Color valueColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.figtree(
              fontSize: 12,
              color: AppColors.muted,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: GoogleFonts.figtree(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBusinessInfoSection() {
    return Container(
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.primaryTint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.business_center_rounded, color: AppColors.primary, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Business Profile',
                  style: GoogleFonts.figtree(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Shown on invoices and quotations sent to your clients.',
            style: GoogleFonts.figtree(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.muted,
            ),
          ),
          const Divider(height: 24, color: AppColors.border),

          // Business Logo Avatar & Preview
          Row(
            children: [
              _profile?.logoUrl != null && _profile!.logoUrl!.isNotEmpty
                  ? CachedBusinessLogo(
                      url: _profile!.logoUrl!,
                      width: 56,
                      height: 56,
                      borderRadius: BorderRadius.circular(12),
                      fallback: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: AppColors.primaryTint,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.business_rounded, color: AppColors.primary, size: 26),
                      ),
                    )
                  : Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: AppColors.primaryTint,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.primaryTintBorder),
                      ),
                      child: const Icon(Icons.add_photo_alternate_rounded, color: AppColors.primary, size: 26),
                    ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Official Business Logo',
                      style: GoogleFonts.figtree(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Appears at the top of generated invoices and estimates.',
                      style: GoogleFonts.figtree(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildTextField(
            controller: _logoUrlController,
            label: 'Logo Image URL or Cloud Storage Path',
            hint: 'e.g. https://.../logo.png or logos/company.jpg',
          ),
          const SizedBox(height: 12),
          _buildTextField(
            controller: _businessNameController,
            label: 'Business / Company Name *',
            hint: 'e.g. Acme Tech Solutions Ltd',
            validator: (v) => (v == null || v.trim().isEmpty) ? 'Business name is required' : null,
          ),
          const SizedBox(height: 12),
          _buildTextField(
            controller: _phoneController,
            label: 'Official Phone Number',
            hint: 'e.g. 08012345678',
            keyboardType: TextInputType.phone,
          ),
          const SizedBox(height: 12),
          _buildTextField(
            controller: _emailController,
            label: 'Official Business Email',
            hint: 'e.g. billing@acme.ng',
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 12),
          _buildTextField(
            controller: _addressController,
            label: 'Physical Address',
            hint: 'e.g. 12 Marina Street, Lagos Island, Lagos',
            maxLines: 2,
          ),
          const SizedBox(height: 12),
          _buildTextField(
            controller: _taxIdController,
            label: 'RC / BN / Tax ID (TIN)',
            hint: 'e.g. RC 1234567 or TIN 10023456-0001',
          ),
        ],
      ),
    );
  }

  Widget _buildBankingSection() {
    return Container(
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.primaryTint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.account_balance_rounded, color: AppColors.primary, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Bank Account Details',
                  style: GoogleFonts.figtree(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Displayed on invoices for bank transfer payments.',
            style: GoogleFonts.figtree(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.muted,
            ),
          ),
          const Divider(height: 24, color: AppColors.border),
          _buildTextField(
            controller: _bankNameController,
            label: 'Bank Name',
            hint: 'e.g. Zenith Bank, Access Bank, GTBank',
          ),
          const SizedBox(height: 12),
          _buildTextField(
            controller: _accountNumberController,
            label: '10-Digit NUBAN Account Number',
            hint: 'e.g. 0123456789',
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 12),
          _buildTextField(
            controller: _accountNameController,
            label: 'Account Name',
            hint: 'e.g. Acme Tech Solutions Limited',
          ),
        ],
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required String hint,
    String? Function(String?)? validator,
    TextInputType? keyboardType,
    int maxLines = 1,
  }) {
    final isReadOnly = !_canManageSettings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.figtree(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          readOnly: isReadOnly,
          validator: isReadOnly ? null : validator,
          keyboardType: keyboardType,
          maxLines: maxLines,
          style: GoogleFonts.figtree(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: isReadOnly ? AppColors.muted : AppColors.ink,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: GoogleFonts.figtree(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: AppColors.mutedLight,
            ),
            filled: true,
            fillColor: isReadOnly ? AppColors.surfaceMuted : AppColors.background,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color: isReadOnly ? AppColors.border : AppColors.primary,
                width: isReadOnly ? 1 : 1.5,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSaveButton() {
    if (!_canManageSettings) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            const Icon(Icons.lock_outline_rounded, size: 18, color: AppColors.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Company branding and bank settings can only be updated by the workspace Owner or Administrator.',
                style: GoogleFonts.figtree(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.muted,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      height: AppTheme.buttonHeight,
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
          ),
          elevation: 0,
        ),
        onPressed: _saving ? null : _saveProfile,
        icon: _saving
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(color: AppColors.white, strokeWidth: 2),
              )
            : const Icon(Icons.check_circle_outline_rounded, size: 20),
        label: Text(
          _saving ? 'Saving Changes...' : 'Save Business Details',
          style: GoogleFonts.figtree(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildWhatsAppAssistantCard() {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppTheme.cardRadius),
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => WhatsAppAssistantScreen(
                initialPhone: _phoneController.text.trim(),
                businessProfileId: _activeWorkspace?.id ?? _profile?.activeBusinessProfileId,
              ),
            ),
          );
        },
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppTheme.cardPadding),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.cardRadius),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.primaryTint,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.primaryTintBorder),
                ),
                child: const Icon(
                  Icons.chat_rounded,
                  color: AppColors.primaryDeep,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'WhatsApp Invoice Assistant',
                      style: GoogleFonts.figtree(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Link WhatsApp to create invoices by text or voice note',
                      style: GoogleFonts.figtree(
                        fontSize: 12.5,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLegalCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.verified_user_outlined, size: 18, color: AppColors.primaryDeep),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Legal & Privacy',
                  style: GoogleFonts.figtree(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Review our Privacy Policy, Terms & Conditions, or web account deletion guide.',
            style: GoogleFonts.figtree(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 10),
          const LegalLinksRow(alignment: MainAxisAlignment.start),
        ],
      ),
    );
  }

  Widget _buildLogOutButton() {
    return SizedBox(
      width: double.infinity,
      height: AppTheme.buttonHeight,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.dangerDark,
          side: const BorderSide(color: AppColors.dangerBorder),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
          ),
          backgroundColor: AppColors.dangerTint,
        ),
        onPressed: _handleSignOut,
        icon: const Icon(Icons.logout_rounded, size: 18),
        label: Text(
          'Log Out of Account',
          style: GoogleFonts.figtree(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildDeleteAccountButton() {
    return SizedBox(
      width: double.infinity,
      height: AppTheme.buttonHeight,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.dangerDark,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
            side: BorderSide(color: AppColors.dangerBorder.withValues(alpha: 0.7)),
          ),
        ),
        onPressed: _handleDeleteAccount,
        icon: const Icon(Icons.delete_forever_outlined, size: 19),
        label: Text(
          'Delete Account',
          style: GoogleFonts.figtree(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  final bool isStaff;
  final String? workspaceName;
  final bool hasActivePaidPlan;

  const _DeleteAccountDialog({
    required this.isStaff,
    required this.workspaceName,
    required this.hasActivePaidPlan,
  });

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _confirmController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _submitting = false;
  String? _errorText;

  @override
  void dispose() {
    _confirmController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_confirmController.text.trim().toUpperCase() != 'DELETE') {
      setState(() => _errorText = 'Type DELETE in all caps to confirm.');
      return;
    }
    final password = _passwordController.text;
    if (password.isEmpty) {
      setState(() => _errorText = 'Enter your current password to verify your identity.');
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      await SupabaseService.deleteOwnAccount(password: password);
      if (mounted) {
        Navigator.pop(context, 'deleted');
      }
    } on AccountDeletionException catch (e) {
      if (!mounted) return;
      if (e.isActiveStaffBlocked) {
        Navigator.pop(context, 'staff_blocked');
        return;
      }
      setState(() {
        _submitting = false;
        _errorText = e.message;
      });
    } catch (e, st) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorText = NetworkErrorHelper.getFriendlyMessage(
          e,
          stackTrace: st,
          context: 'delete_own_account',
          fallbackMessage: 'Unable to delete your account right now. Please try again.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final summaryText = widget.isStaff
        ? 'You will permanently leave ${widget.workspaceName ?? 'this Business Workspace'} and delete your personal login, error logs, and cached device data.'
        : 'This permanently deletes your account, business profile, uploaded branding, invoices, quotations, receipts, customers, expenses, and error logs.';

    return AlertDialog(
      title: Text(
        'Delete Account Permanently',
        style: GoogleFonts.figtree(fontWeight: FontWeight.w800, color: AppColors.dangerDark),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              summaryText,
              style: GoogleFonts.figtree(fontSize: 13.5, color: AppColors.inkSoft, height: 1.45),
            ),
            const SizedBox(height: 10),
            Text(
              'Retained for legal compliance: Only decoupled payment records made to InvoiceNaija are retained for 6 years for tax and accounting law. Encrypted backups are overwritten within 30 days.',
              style: GoogleFonts.figtree(fontSize: 12.5, color: AppColors.muted, height: 1.4),
            ),
            if (widget.hasActivePaidPlan) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.warningTint,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.warningBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'If you subscribed via Google Play, deleting your account does not cancel automatic Play renewals. Cancel your subscription separately in Google Play.',
                      style: GoogleFonts.figtree(
                        fontSize: 12.5,
                        color: AppColors.warningDark,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: () => AppConstants.launchExternalUrl(AppConstants.playSubscriptionsUrl),
                      child: Text(
                        'Manage Google Play Subscriptions →',
                        style: GoogleFonts.figtree(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDeep,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            if (_errorText != null) ...[
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.dangerTint,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.dangerBorder),
                ),
                child: Text(
                  _errorText!,
                  style: GoogleFonts.figtree(
                    fontSize: 12.5,
                    color: AppColors.dangerDark,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            Text(
              'Type DELETE to confirm',
              style: GoogleFonts.figtree(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.ink),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _confirmController,
              enabled: !_submitting,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                hintText: 'DELETE',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Current Password',
              style: GoogleFonts.figtree(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.ink),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _passwordController,
              enabled: !_submitting,
              obscureText: _obscurePassword,
              decoration: InputDecoration(
                hintText: 'Enter your password',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                    size: 18,
                  ),
                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: GoogleFonts.figtree(color: AppColors.muted, fontWeight: FontWeight.w600),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.danger,
            foregroundColor: AppColors.white,
          ),
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(color: AppColors.white, strokeWidth: 2),
                )
              : Text(
                  'Delete Forever',
                  style: GoogleFonts.figtree(fontWeight: FontWeight.w700),
                ),
        ),
      ],
    );
  }
}
