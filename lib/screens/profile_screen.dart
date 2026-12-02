import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../models/invoice.dart';
import '../models/user_profile.dart';
import '../models/workspace_team.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/local_cache_service.dart';
import '../services/notification_service.dart';
import '../services/reconciliation_service.dart';
import '../widgets/cached_business_logo.dart';
import '../widgets/network_error_dialog.dart';
import 'login_screen.dart';
import 'pending_reconciliation_screen.dart';
import 'team_workspace_screen.dart';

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
  bool _sendingTestAlert = false;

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

  @override
  void initState() {
    super.initState();
    WeeklyReconciliationService.auditVersion.addListener(_onAuditVersionChanged);
    WorkspaceService.workspaceVersion.addListener(_onWorkspaceChanged);
    _notificationsEnabled = LocalCacheService.getNotificationsEnabled();
    final userId = SupabaseService.currentUser?.id ?? '';
    final cached = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    if (cached != null) {
      _profile = cached;
      _invoices = LocalCacheService.getCachedInvoices();
      _loading = false;
      _populateFields(cached);
    }
    _loadProfile(silent: cached != null);
  }

  void _onWorkspaceChanged() {
    if (!mounted) return;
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
      await InvoiceNotificationService.requestPermissions();
      if (userId.isNotEmpty) {
        await InvoiceNotificationService.syncInvoiceNotifications(
          invoices: _invoices,
          userId: userId,
        );
      }
    } else {
      await InvoiceNotificationService.cancelAllScheduled();
    }
  }

  Future<void> _runPendingCheckNow() async {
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
            content: Text('✅ All invoices are paid! Nothing pending to check.'),
            backgroundColor: AppConstants.primary,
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

  Future<void> _sendTestAlert() async {
    setState(() => _sendingTestAlert = true);
    try {
      final userId = SupabaseService.currentUser?.id ?? '';
      final eval = WeeklyReconciliationService.evaluateForUser(
        userId: userId,
        invoices: _invoices,
      );
      await InvoiceNotificationService.sendTestNotification(
        dueCount: eval.dueCount,
        totalPendingCount: eval.totalUnpaidCount,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('🔔 Notification sent! Check your phone notification tray.'),
            backgroundColor: AppConstants.primary,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sendingTestAlert = false);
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
            content: Text('Business profile updated successfully!'),
            backgroundColor: AppConstants.primary,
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
              backgroundColor: Colors.red,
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
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold),
        ),
        content: Text(
          'Are you sure you want to log out of Invoice Naija?',
          style: GoogleFonts.plusJakartaSans(color: AppConstants.slate600),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Cancel',
              style: GoogleFonts.plusJakartaSans(color: AppConstants.slate600),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Log Out',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.slate50,
      appBar: AppBar(
        title: Text(
          'Settings & Profile',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.bold,
            color: AppConstants.slate900,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppConstants.slate600),
            tooltip: 'Refresh',
            onPressed: () => _loadProfile(forceRefresh: true),
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: AppConstants.primary),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSubscriptionCard(),
                    const SizedBox(height: 20),
                    _buildTeamWorkspaceCard(),
                    const SizedBox(height: 20),
                    _buildWeeklyAuditAndAlertsCard(),
                    const SizedBox(height: 20),
                    _buildBusinessInfoSection(),
                    const SizedBox(height: 20),
                    _buildBankingSection(),
                    const SizedBox(height: 24),
                    _buildSaveButton(),
                    const SizedBox(height: 24),
                    _buildLogOutButton(),
                    const SizedBox(height: 32),
                  ],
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

    final List<Color> gradientColors;
    if (isAdmin || isBusiness || isPro) {
      gradientColors = isBusiness
          ? [const Color(0xFF064E3B), const Color(0xFF0F172A)]
          : [const Color(0xFF1E293B), const Color(0xFF0F172A)];
    } else if (isPayg && units > 0) {
      gradientColors = [const Color(0xFF0369A1), const Color(0xFF0F172A)];
    } else if (isPlanFinished) {
      gradientColors = [const Color(0xFFB45309), const Color(0xFF78350F)];
    } else {
      gradientColors = [AppConstants.primary, const Color(0xFF15803D)];
    }

    final String badgeText = profile?.planBadge ?? 'STARTER PLAN';
    final String headlineText;
    final String detailText;
    if (isAdmin) {
      headlineText = 'Platform Admin Access';
      detailText = 'Full administrative platform control with unlimited invoicing & team seats.';
    } else if (isBusiness && isInvitedStaff) {
      headlineText = 'Team Workspace Member';
      detailText = 'Your invoicing & watermark-free exports are covered by ${_activeWorkspace?.businessName ?? "your workspace owner"}\'s Business Plan.';
    } else if (isBusiness) {
      final staffCount = profile?.activeTeamMemberCount ?? 0;
      final expiryNote = planEndsAt != null ? ' · Active until ${AppConstants.formatDate(planEndsAt)}' : '';
      headlineText = 'Business Workspace Active';
      detailText = 'Unlimited invoicing, white-label branding & $staffCount/${TeamPermissions.maxStaffSeats} staff seats used$expiryNote.';
    } else if (isPro) {
      final expiryNote = planEndsAt != null ? ' · Active until ${AppConstants.formatDate(planEndsAt)}' : '';
      headlineText = 'Unlimited Invoicing';
      detailText = 'Full watermark-free access to invoices, quotations & receipts$expiryNote.';
    } else if (isPayg && units > 0) {
      headlineText = '$units Paid Units Remaining';
      detailText = 'Pay-As-You-Go units never expire and include watermark-free documents.';
    } else if (isPayg && units <= 0) {
      headlineText = '0 Paid Units Remaining';
      detailText = 'Your Pay-As-You-Go units have finished. Top up on web to continue creating invoices.';
    } else if (isPlanFinished) {
      headlineText = 'Subscription Expired';
      detailText = 'Your previous paid plan has ended. Renew on web to restore unlimited access.';
    } else {
      headlineText = '${units.clamp(0, 3)} of 3 Starter Invoices Left';
      detailText = 'Free Starter includes 3 lifetime invoices. Upgrade anytime on web.';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: gradientColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: (isUnlimited ? Colors.black : AppConstants.primary).withValues(alpha: 0.2),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badgeText,
                  style: GoogleFonts.plusJakartaSans(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  _profile?.email ?? '',
                  style: GoogleFonts.plusJakartaSans(
                    color: Colors.white70,
                    fontSize: 12,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            headlineText,
            style: GoogleFonts.plusJakartaSans(
              color: Colors.white,
              fontSize: 21,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            detailText,
            style: GoogleFonts.plusJakartaSans(
              color: Colors.white.withValues(alpha: 0.88),
              fontSize: 13,
            ),
          ),
          if (profile?.isStarter == true) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (units / 3).clamp(0.0, 1.0),
                backgroundColor: Colors.white.withValues(alpha: 0.25),
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                minHeight: 6,
              ),
            ),
          ],
          if (!isInvitedStaff) ...[
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: ElevatedButton.icon(
                onPressed: () => AppConstants.launchWebPricing(),
                icon: const Icon(Icons.open_in_new_rounded, size: 16, color: Colors.white),
                label: Text(
                  (isUnlimited)
                      ? 'Manage Subscription on Web'
                      : (isPayg && units > 0
                          ? 'Buy More Units / Upgrade ↗'
                          : (isPlanFinished ? 'Renew Plan on Web ↗' : 'Upgrade Plan / Buy Units ↗')),
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: Colors.white,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: isUnlimited ? const Color(0xFF334155) : const Color(0xFF0F172A),
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: hasBizSub ? AppConstants.primary.withValues(alpha: 0.35) : AppConstants.slate200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.groups_rounded, color: AppConstants.primary, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Team Workspace & Staff',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppConstants.slate900,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppConstants.primaryLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  roleLabel.toUpperCase(),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: AppConstants.primaryDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            hasBizSub
                ? 'Active Business Workspace: $wsName ($staffCount/${TeamPermissions.maxStaffSeats} staff seats active). Manage staff, roles, or switch workspaces.'
                : 'Active workspace: $wsName. Invite staff, manage roles, or switch between company workspaces.',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: AppConstants.slate500,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              onPressed: _openTeamWorkspace,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.slate900,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: const Icon(Icons.manage_accounts_rounded, size: 18),
              label: Text(
                'Manage Team & Workspaces',
                style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.w800),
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
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppConstants.slate200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.notifications_active_rounded,
                  color: AppConstants.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Weekly Record Check & Alerts',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppConstants.slate900,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: eval.isRequired
                      ? const Color(0xFFFEF2F2)
                      : const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  eval.isRequired ? 'ACTION NEEDED' : 'VERIFIED',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: eval.isRequired
                        ? const Color(0xFFDC2626)
                        : AppConstants.primaryDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Get notified when pending invoices reach their due date and enforce a weekly Paid/Pending record audit.',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: AppConstants.slate500,
            ),
          ),
          const Divider(height: 22, color: AppConstants.slate200),
          Row(
            children: [
              Expanded(
                child: _buildAuditMiniMetric(
                  'Due / Overdue',
                  '${eval.dueCount}',
                  eval.dueCount > 0 ? const Color(0xFFDC2626) : AppConstants.slate900,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildAuditMiniMetric(
                  'Total Pending',
                  '${eval.totalUnpaidCount}',
                  AppConstants.slate900,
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
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  color: AppConstants.slate600,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                'Next check: $nextCheckText',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  color: AppConstants.primaryDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: AppConstants.slate50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppConstants.slate200),
            ),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: AppConstants.primary,
              title: Text(
                'Due-Date & Weekly Phone Alerts',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.slate900,
                ),
              ),
              subtitle: Text(
                'Notify when invoice due dates arrive & every week',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  color: AppConstants.slate500,
                ),
              ),
              value: _notificationsEnabled,
              onChanged: _toggleNotifications,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton.icon(
                    onPressed: _runPendingCheckNow,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppConstants.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.fact_check_rounded, size: 17),
                    label: Text(
                      'Check Now',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton.icon(
                    onPressed: _sendingTestAlert ? null : _sendTestAlert,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppConstants.slate800,
                      side: const BorderSide(color: AppConstants.slate300),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: _sendingTestAlert
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.notifications_none_rounded, size: 17),
                    label: Text(
                      'Test Alert',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAuditMiniMetric(String label, String value, Color valueColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppConstants.slate50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppConstants.slate200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              color: AppConstants.slate500,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBusinessInfoSection() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppConstants.slate200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.business_center, color: AppConstants.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Business Profile',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppConstants.slate900,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'This appears on all invoices and quotations sent to your clients.',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: AppConstants.slate500,
            ),
          ),
          const Divider(height: 24, color: AppConstants.slate200),

          // Business Logo Avatar & Preview
          Row(
            children: [
              _profile?.logoUrl != null && _profile!.logoUrl!.isNotEmpty
                  ? CachedBusinessLogo(
                      url: _profile!.logoUrl!,
                      width: 60,
                      height: 60,
                      borderRadius: BorderRadius.circular(12),
                      fallback: Container(
                        width: 60,
                        height: 60,
                        color: AppConstants.primaryLight,
                        child: const Icon(Icons.business, color: AppConstants.primary, size: 30),
                      ),
                    )
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: 60,
                        height: 60,
                        color: AppConstants.primaryLight,
                        child: const Icon(Icons.add_photo_alternate_outlined, color: AppConstants.primary, size: 28),
                      ),
                    ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Official Business Logo',
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13, color: AppConstants.slate900),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Shown at the top of all generated invoices & estimates.',
                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildTextField(
            controller: _logoUrlController,
            label: 'Logo Image URL or Cloud Storage Path',
            hint: 'e.g. https://.../logo.png or logos/company.jpg',
          ),
          const SizedBox(height: 14),
          _buildTextField(
            controller: _businessNameController,
            label: 'Business / Company Name *',
            hint: 'e.g. Acme Tech Solutions Ltd',
            validator: (v) => (v == null || v.trim().isEmpty) ? 'Business name is required' : null,
          ),
          const SizedBox(height: 14),
          _buildTextField(
            controller: _phoneController,
            label: 'Official Phone Number',
            hint: 'e.g. 08012345678',
            keyboardType: TextInputType.phone,
          ),
          const SizedBox(height: 14),
          _buildTextField(
            controller: _emailController,
            label: 'Official Business Email',
            hint: 'e.g. billing@acme.ng',
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 14),
          _buildTextField(
            controller: _addressController,
            label: 'Physical Address',
            hint: 'e.g. 12 Marina Street, Lagos Island, Lagos',
            maxLines: 2,
          ),
          const SizedBox(height: 14),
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
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppConstants.slate200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.account_balance, color: AppConstants.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Nigerian Bank Account Details',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppConstants.slate900,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Rendered at the bottom of invoices for bank transfer payments.',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: AppConstants.slate500,
            ),
          ),
          const Divider(height: 24, color: AppConstants.slate200),
          _buildTextField(
            controller: _bankNameController,
            label: 'Bank Name',
            hint: 'e.g. Zenith Bank, Access Bank, GTBank',
          ),
          const SizedBox(height: 14),
          _buildTextField(
            controller: _accountNumberController,
            label: '10-Digit NUBAN Account Number',
            hint: 'e.g. 0123456789',
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 14),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppConstants.slate700,
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          validator: validator,
          keyboardType: keyboardType,
          maxLines: maxLines,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 14,
            color: AppConstants.slate900,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              color: AppConstants.slate400,
            ),
            filled: true,
            fillColor: AppConstants.slate50,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: AppConstants.slate200),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: AppConstants.slate200),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: AppConstants.primary, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSaveButton() {
    final canEdit = _activeWorkspace == null || _activeWorkspace!.canManageSettings;
    if (!canEdit) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppConstants.slate100,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppConstants.slate200),
        ),
        child: Row(
          children: [
            const Icon(Icons.lock_outline_rounded, size: 18, color: AppConstants.slate500),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Company branding & bank settings can only be updated by the workspace Owner or Administrator.',
                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate600),
              ),
            ),
          ],
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      height: 50,
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppConstants.primary,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          elevation: 0,
        ),
        onPressed: _saving ? null : _saveProfile,
        icon: _saving
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
              )
            : const Icon(Icons.check_circle_outline, size: 20),
        label: Text(
          _saving ? 'Saving Changes...' : 'Save Business Details',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 15,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _buildLogOutButton() {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.red.shade600,
          side: BorderSide(color: Colors.red.shade200),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          backgroundColor: Colors.red.shade50.withValues(alpha: 0.4),
        ),
        onPressed: _handleSignOut,
        icon: const Icon(Icons.logout, size: 18),
        label: Text(
          'Log Out of Account',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
