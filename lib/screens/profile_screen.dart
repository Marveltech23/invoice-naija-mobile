import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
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
  bool _uploading = false;
  bool _notificationsEnabled = true;

  static const List<Map<String, String>> _brandColorPalette = [
    {'name': 'Green', 'value': '#16a34a'},
    {'name': 'Blue', 'value': '#2563eb'},
    {'name': 'Purple', 'value': '#9333ea'},
    {'name': 'Red', 'value': '#dc2626'},
    {'name': 'Orange', 'value': '#ea580c'},
    {'name': 'Pink', 'value': '#db2777'},
    {'name': 'Teal', 'value': '#0d9488'},
    {'name': 'Indigo', 'value': '#4f46e5'},
    {'name': 'Yellow', 'value': '#ca8a04'},
    {'name': 'Gray', 'value': '#64748b'},
  ];

  final ImagePicker _imagePicker = ImagePicker();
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
  final _brandColorController = TextEditingController(text: '#16a34a');
  final _paymentInstructionsController = TextEditingController();

  String _selectedCurrency = 'NGN';
  String _brandColor = '#16a34a';
  Uint8List? _pendingLogoBytes;
  String? _pendingLogoFileName;
  bool _logoRemoved = false;
  String _savedRawLogoPath = '';

  bool _enableSignature = false;
  Uint8List? _pendingSignatureBytes;
  String? _pendingSignatureFileName;
  bool _signatureRemoved = false;
  String _savedRawSignaturePath = '';
  String _signatureUrl = '';

  bool _enableBankDetails = false;
  bool _showPaymentInstructions = true;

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
    _brandColorController.dispose();
    _paymentInstructionsController.dispose();
    super.dispose();
  }

  void _populateFields(UserProfile profile) {
    _businessNameController.text = profile.businessName ?? '';
    _phoneController.text = profile.businessPhone ?? '';
    _emailController.text = profile.businessEmail ?? profile.email;
    _addressController.text = profile.businessAddress ?? '';
    _savedRawLogoPath = (profile.rawLogoUrl ?? profile.logoUrl ?? '').trim();
    _logoUrlController.text = _savedRawLogoPath;
    _pendingLogoBytes = null;
    _pendingLogoFileName = null;
    _logoRemoved = false;

    _taxIdController.text = profile.taxId ?? '';
    final curr = profile.currency.toUpperCase();
    final supportedCodes = AppConstants.supportedCurrencies.map((c) => c['code']!).toSet();
    _selectedCurrency = supportedCodes.contains(curr) ? curr : 'NGN';

    _brandColor = UserProfile.normalizeBrandColor(profile.brandColor);
    _brandColorController.text = _brandColor;

    _enableSignature = profile.enableSignature;
    _savedRawSignaturePath = (profile.rawSignatureUrl ?? profile.signatureUrl ?? '').trim();
    _signatureUrl = (profile.signatureUrl ?? '').trim();
    _pendingSignatureBytes = null;
    _pendingSignatureFileName = null;
    _signatureRemoved = false;

    _enableBankDetails = profile.enableBankDetails;
    _bankNameController.text = profile.bankName ?? '';
    _accountNameController.text = profile.accountName ?? '';
    _accountNumberController.text = profile.accountNumber ?? '';

    _showPaymentInstructions = profile.showPaymentInstructions;
    _paymentInstructionsController.text = profile.paymentInstructions ?? '';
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

  Future<void> _showAssetSourceSheet({required bool isSignature}) async {
    if (!_canManageSettings) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                isSignature ? 'Upload Digital Signature' : 'Upload Business Logo',
                style: GoogleFonts.figtree(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                isSignature
                    ? 'Choose a clear image of your signature (PNG/JPG up to 5MB).'
                    : 'Choose your company logo (PNG/JPG up to 5MB).',
                style: GoogleFonts.figtree(
                  fontSize: 12.5,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.primaryTint,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.photo_library_rounded, color: AppColors.primary, size: 20),
                ),
                title: Text(
                  'Choose from Photo Gallery',
                  style: GoogleFonts.figtree(fontWeight: FontWeight.w600, fontSize: 14),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickImageFromSource(ImageSource.gallery, isSignature: isSignature);
                },
              ),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.camera_alt_rounded, color: AppColors.inkSoft, size: 20),
                ),
                title: Text(
                  'Take a Photo',
                  style: GoogleFonts.figtree(fontWeight: FontWeight.w600, fontSize: 14),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickImageFromSource(ImageSource.camera, isSignature: isSignature);
                },
              ),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.link_rounded, color: AppColors.inkSoft, size: 20),
                ),
                title: Text(
                  'Paste Image URL',
                  style: GoogleFonts.figtree(fontWeight: FontWeight.w600, fontSize: 14),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _promptManualAssetUrl(isSignature: isSignature);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickImageFromSource(
    ImageSource source, {
    required bool isSignature,
  }) async {
    try {
      final XFile? picked = await _imagePicker.pickImage(source: source);
      if (picked == null) return;
      final Uint8List bytes = await picked.readAsBytes();
      const maxBytes = 5 * 1024 * 1024;
      if (bytes.length > maxBytes) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Image exceeds 5MB limit. Please select a smaller image.'),
              backgroundColor: AppColors.danger,
            ),
          );
        }
        return;
      }
      if (!mounted) return;
      setState(() {
        if (isSignature) {
          _pendingSignatureBytes = bytes;
          _pendingSignatureFileName = picked.name;
          _signatureRemoved = false;
        } else {
          _pendingLogoBytes = bytes;
          _pendingLogoFileName = picked.name;
          _logoRemoved = false;
        }
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to open image picker. Please check app permissions or paste a URL.'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  Future<void> _promptManualAssetUrl({required bool isSignature}) async {
    final controller = TextEditingController(
      text: isSignature ? _savedRawSignaturePath : _logoUrlController.text.trim(),
    );
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          isSignature ? 'Signature Image URL' : 'Business Logo URL',
          style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 17),
        ),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            hintText: 'https://.../image.png',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          keyboardType: TextInputType.url,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.white,
            ),
            child: const Text('Use URL'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (url == null || url.isEmpty || !mounted) return;
    setState(() {
      if (isSignature) {
        _pendingSignatureBytes = null;
        _pendingSignatureFileName = null;
        _savedRawSignaturePath = url;
        _signatureUrl = UserProfile.resolveLogoUrl(url) ?? url;
        _signatureRemoved = false;
      } else {
        _pendingLogoBytes = null;
        _pendingLogoFileName = null;
        _logoUrlController.text = url;
        _savedRawLogoPath = url;
        _logoRemoved = false;
      }
    });
  }

  void _removeLogo() {
    if (!_canManageSettings) return;
    setState(() {
      _pendingLogoBytes = null;
      _pendingLogoFileName = null;
      _logoUrlController.clear();
      _logoRemoved = true;
    });
  }

  void _removeSignature() {
    if (!_canManageSettings) return;
    setState(() {
      _pendingSignatureBytes = null;
      _pendingSignatureFileName = null;
      _signatureUrl = '';
      _signatureRemoved = true;
    });
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _saving = true;
      _uploading = false;
    });
    try {
      String? nextLogoPath = _logoRemoved ? null : _logoUrlController.text.trim();
      if (nextLogoPath != null && nextLogoPath.isEmpty) nextLogoPath = null;
      final previousLogoPath = _savedRawLogoPath;

      String? nextSignaturePath = _signatureRemoved ? null : _savedRawSignaturePath;
      if (nextSignaturePath != null && nextSignaturePath.isEmpty) nextSignaturePath = null;
      final previousSignaturePath = _savedRawSignaturePath;

      if (_pendingLogoBytes != null) {
        setState(() => _uploading = true);
        nextLogoPath = await SupabaseService.uploadBusinessAsset(
          _pendingLogoBytes!,
          fileName: _pendingLogoFileName ?? 'logo.png',
          folder: 'logos',
        );
      }

      if (_enableSignature && _pendingSignatureBytes != null) {
        setState(() => _uploading = true);
        nextSignaturePath = await SupabaseService.uploadBusinessAsset(
          _pendingSignatureBytes!,
          fileName: _pendingSignatureFileName ?? 'signature.png',
          folder: 'signatures',
        );
      }

      if (mounted) setState(() => _uploading = false);

      final normalizedColor = UserProfile.normalizeBrandColor(_brandColorController.text.trim().isNotEmpty
          ? _brandColorController.text.trim()
          : _brandColor);

      await SupabaseService.updateBusinessProfile(
        businessName: _businessNameController.text.trim(),
        phone: _phoneController.text.trim().isEmpty ? null : _phoneController.text.trim(),
        email: _emailController.text.trim().isEmpty ? null : _emailController.text.trim(),
        address: _addressController.text.trim().isEmpty ? null : _addressController.text.trim(),
        logoUrl: nextLogoPath,
        clearLogo: _logoRemoved && _pendingLogoBytes == null,
        signatureUrl: _enableSignature ? nextSignaturePath : null,
        clearSignature: _signatureRemoved || !_enableSignature,
        brandColor: normalizedColor,
        enableSignature: _enableSignature,
        enableBankDetails: _enableBankDetails,
        showPaymentInstructions: _showPaymentInstructions,
        paymentInstructions: _showPaymentInstructions && _paymentInstructionsController.text.trim().isNotEmpty
            ? _paymentInstructionsController.text.trim()
            : null,
        taxId: _taxIdController.text.trim().isEmpty ? null : _taxIdController.text.trim(),
        currency: _selectedCurrency,
        bankName: _enableBankDetails && _bankNameController.text.trim().isNotEmpty
            ? _bankNameController.text.trim()
            : null,
        accountName: _enableBankDetails && _accountNameController.text.trim().isNotEmpty
            ? _accountNameController.text.trim()
            : null,
        accountNumber: _enableBankDetails && _accountNumberController.text.trim().isNotEmpty
            ? _accountNumberController.text.trim()
            : null,
      );

      // Clean up replaced/removed storage assets safely (only if unreferenced in historical invoices)
      if (previousLogoPath.isNotEmpty &&
          ((_logoRemoved && _pendingLogoBytes == null) ||
              (_pendingLogoBytes != null && nextLogoPath != previousLogoPath))) {
        SupabaseService.deleteBusinessAssetIfUnreferenced(previousLogoPath).catchError((_) {});
      }
      if (previousSignaturePath.isNotEmpty &&
          ((_signatureRemoved || !_enableSignature) ||
              (_pendingSignatureBytes != null && nextSignaturePath != previousSignaturePath))) {
        SupabaseService.deleteBusinessAssetIfUnreferenced(previousSignaturePath).catchError((_) {});
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Business profile updated.'),
            backgroundColor: AppColors.primary,
          ),
        );
        _loadProfile(forceRefresh: true);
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
      if (mounted) {
        setState(() {
          _saving = false;
          _uploading = false;
        });
      }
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
                    _buildBrandingSection(),
                    const SizedBox(height: AppTheme.cardGap),
                    _buildSignatureSection(),
                    const SizedBox(height: AppTheme.cardGap),
                    _buildBankingSection(),
                    const SizedBox(height: AppTheme.cardGap),
                    _buildPaymentInstructionsSection(),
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
          Material(
            color: AppColors.background,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: AppColors.border),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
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

  Widget _buildSectionHeader({
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? trailing,
  }) {
    return Column(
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
              child: Icon(icon, color: AppColors.primary, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: GoogleFonts.figtree(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              trailing,
            ],
          ],
        ),
        if (subtitle != null && subtitle.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: GoogleFonts.figtree(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.muted,
            ),
          ),
        ],
        const Divider(height: 24, color: AppColors.border),
      ],
    );
  }

  Widget _buildBusinessInfoSection() {
    return Container(
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            icon: Icons.business_center_rounded,
            title: 'Basic Information',
            subtitle: 'Shown on invoices, quotations, and receipts sent to your clients.',
          ),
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
            hint: 'e.g. +234 800 000 0000',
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
            label: 'Business Address (Optional)',
            hint: 'e.g. 12 Marina Street, Lagos Island, Lagos',
            maxLines: 2,
          ),
          const SizedBox(height: 12),
          _buildTextField(
            controller: _taxIdController,
            label: 'Tax ID / CAC RC Number (Optional)',
            hint: 'e.g. RC 1234567 or TIN 10023456-0001',
          ),
          const SizedBox(height: 12),
          _buildCurrencyDropdown(),
        ],
      ),
    );
  }

  Widget _buildCurrencyDropdown() {
    final isReadOnly = !_canManageSettings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Default Workspace Currency',
          style: GoogleFonts.figtree(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          initialValue: _selectedCurrency,
          isExpanded: true,
          onChanged: isReadOnly
              ? null
              : (val) {
                  if (val != null) setState(() => _selectedCurrency = val);
                },
          style: GoogleFonts.figtree(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: isReadOnly ? AppColors.muted : AppColors.ink,
          ),
          decoration: InputDecoration(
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
              borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
            ),
          ),
          items: AppConstants.supportedCurrencies.map((c) {
            final code = c['code']!;
            final name = c['name']!;
            return DropdownMenuItem<String>(
              value: code,
              child: Text(
                '$code - $name',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w500),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 4),
        Text(
          'Default currency for new invoices and quotations.',
          style: GoogleFonts.figtree(fontSize: 12, color: AppColors.muted),
        ),
      ],
    );
  }

  Widget _buildAssetUploader({
    required String label,
    required String emptyTitle,
    required String emptySubtitle,
    required Uint8List? pendingBytes,
    required String? savedUrl,
    required bool removed,
    required double previewWidth,
    required double previewHeight,
    required bool isSignature,
    required VoidCallback onUploadTap,
    required VoidCallback onRemoveTap,
  }) {
    final hasRemote = !removed && savedUrl != null && savedUrl.trim().isNotEmpty;
    final hasAsset = pendingBytes != null || hasRemote;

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
        const SizedBox(height: 8),
        if (hasAsset) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                Container(
                  width: previewWidth,
                  height: previewHeight,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: pendingBytes != null
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(
                            pendingBytes,
                            fit: BoxFit.contain,
                          ),
                        )
                      : CachedBusinessLogo(
                          url: savedUrl!,
                          width: previewWidth - 12,
                          height: previewHeight - 12,
                          fit: BoxFit.contain,
                          borderRadius: BorderRadius.circular(8),
                          fallback: Icon(
                            isSignature ? Icons.draw_rounded : Icons.business_rounded,
                            color: AppColors.primary,
                            size: 28,
                          ),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (_canManageSettings) ...[
                        OutlinedButton.icon(
                          onPressed: onUploadTap,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.ink,
                            side: const BorderSide(color: AppColors.border),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          ),
                          icon: const Icon(Icons.upload_rounded, size: 16),
                          label: Text(
                            'Change',
                            style: GoogleFonts.figtree(fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: onRemoveTap,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.danger,
                            side: const BorderSide(color: Color(0xFFFECACA)),
                            backgroundColor: const Color(0xFFFEF2F2),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          ),
                          icon: const Icon(Icons.close_rounded, size: 16),
                          label: Text(
                            'Remove',
                            style: GoogleFonts.figtree(fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          InkWell(
            onTap: _canManageSettings ? onUploadTap : null,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
              decoration: BoxDecoration(
                color: _canManageSettings ? AppColors.background : AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.border,
                  width: 1.2,
                ),
              ),
              child: Column(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.primaryTint,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      isSignature ? Icons.upload_rounded : Icons.add_photo_alternate_rounded,
                      color: AppColors.primary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _canManageSettings ? emptyTitle : 'No ${isSignature ? 'signature' : 'logo'} uploaded',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.figtree(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    emptySubtitle,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.figtree(
                      fontSize: 12,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBrandingSection() {
    final activeColorValue = int.parse(
      'FF${UserProfile.normalizeBrandColor(_brandColor).substring(1).toUpperCase()}',
      radix: 16,
    );
    final activeFlutterColor = Color(activeColorValue);
    final currSymbol = AppConstants.getCurrencySymbol(_selectedCurrency);

    return Container(
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            icon: Icons.palette_rounded,
            title: 'Branding',
            subtitle: 'Upload your business logo and customize the accent color on your invoices.',
          ),
          _buildAssetUploader(
            label: 'Business Logo',
            emptyTitle: 'Tap to upload business logo',
            emptySubtitle: 'PNG or JPG up to 5MB (Gallery, Camera, or URL)',
            pendingBytes: _pendingLogoBytes,
            savedUrl: _profile?.logoUrl ?? _logoUrlController.text.trim(),
            removed: _logoRemoved,
            previewWidth: 78,
            previewHeight: 78,
            isSignature: false,
            onUploadTap: () => _showAssetSourceSheet(isSignature: false),
            onRemoveTap: _removeLogo,
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Brand Color',
                  style: GoogleFonts.figtree(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Choose from popular colors or enter a hex code:',
                  style: GoogleFonts.figtree(fontSize: 12.5, color: AppColors.muted),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: _brandColorPalette.map((item) {
                    final hex = item['value']!;
                    final color = Color(int.parse('FF${hex.substring(1)}', radix: 16));
                    final isSelected =
                        UserProfile.normalizeBrandColor(_brandColor) == hex.toLowerCase();
                    return InkWell(
                      onTap: _canManageSettings
                          ? () {
                              setState(() {
                                _brandColor = hex;
                                _brandColorController.text = hex;
                              });
                            }
                          : null,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected ? AppColors.ink : AppColors.border,
                            width: isSelected ? 2.5 : 1,
                          ),
                        ),
                        child: isSelected
                            ? const Icon(Icons.check_rounded, color: AppColors.white, size: 18)
                            : null,
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: activeFlutterColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _brandColorController,
                        readOnly: !_canManageSettings,
                        onChanged: (val) {
                          if (RegExp(r'^#?[0-9a-fA-F]{6}$').hasMatch(val.trim())) {
                            setState(() {
                              _brandColor = UserProfile.normalizeBrandColor(val.trim());
                            });
                          }
                        },
                        decoration: InputDecoration(
                          hintText: '#16a34a',
                          isDense: true,
                          filled: true,
                          fillColor: _canManageSettings ? AppColors.white : AppColors.surfaceMuted,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: AppColors.border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: AppColors.border),
                          ),
                        ),
                        style: GoogleFonts.figtree(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: activeFlutterColor,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'INVOICE',
                        style: GoogleFonts.figtree(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Preview on Invoice:',
                        style: GoogleFonts.figtree(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: activeFlutterColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Header badges & accents',
                              style: GoogleFonts.figtree(fontSize: 12, color: AppColors.inkSoft),
                            ),
                          ),
                          Text(
                            '${currSymbol}150,000',
                            style: GoogleFonts.figtree(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: activeFlutterColor,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSignatureSection() {
    return Container(
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            icon: Icons.draw_rounded,
            title: 'Digital Signature (Optional)',
            subtitle: 'Enable to display an authorized signature image on generated invoices and quotes.',
            trailing: Switch(
              value: _enableSignature,
              activeThumbColor: AppColors.white,
              activeTrackColor: AppColors.primary,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: _canManageSettings
                  ? (val) => setState(() => _enableSignature = val)
                  : null,
            ),
          ),
          if (_enableSignature)
            _buildAssetUploader(
              label: 'Signature Image',
              emptyTitle: 'Tap to upload signature',
              emptySubtitle: 'PNG with transparent background recommended',
              pendingBytes: _pendingSignatureBytes,
              savedUrl: _signatureUrl.isNotEmpty ? _signatureUrl : _savedRawSignaturePath,
              removed: _signatureRemoved,
              previewWidth: 120,
              previewHeight: 68,
              isSignature: true,
              onUploadTap: () => _showAssetSourceSheet(isSignature: true),
              onRemoveTap: _removeSignature,
            )
          else
            Text(
              'Turn on the toggle above to attach a digital signature to documents.',
              style: GoogleFonts.figtree(fontSize: 12.5, color: AppColors.muted),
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
          _buildSectionHeader(
            icon: Icons.account_balance_rounded,
            title: 'Bank Account Details (Optional)',
            subtitle: 'Show your bank account details on invoices for transfer payments.',
            trailing: Switch(
              value: _enableBankDetails,
              activeThumbColor: AppColors.white,
              activeTrackColor: AppColors.primary,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: _canManageSettings
                  ? (val) => setState(() => _enableBankDetails = val)
                  : null,
            ),
          ),
          if (_enableBankDetails) ...[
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
              maxLength: 10,
            ),
            const SizedBox(height: 12),
            _buildTextField(
              controller: _accountNameController,
              label: 'Account Name',
              hint: 'e.g. Acme Tech Solutions Limited',
            ),
          ] else ...[
            Text(
              'Bank account details are hidden on newly created invoices unless turned on above.',
              style: GoogleFonts.figtree(fontSize: 12.5, color: AppColors.muted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPaymentInstructionsSection() {
    return Container(
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            icon: Icons.description_outlined,
            title: 'Payment Instructions & Terms',
            subtitle: 'Custom payment memo printed at the bottom of customer invoices and quotations.',
            trailing: Switch(
              value: _showPaymentInstructions,
              activeThumbColor: AppColors.white,
              activeTrackColor: AppColors.primary,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: _canManageSettings
                  ? (val) => setState(() => _showPaymentInstructions = val)
                  : null,
            ),
          ),
          if (_showPaymentInstructions)
            _buildTextField(
              controller: _paymentInstructionsController,
              label: 'Custom Instructions',
              hint: 'e.g. Please use your invoice number as the payment narration.',
              maxLines: 3,
            )
          else
            Text(
              'Turn on the toggle above to display custom payment terms on your documents.',
              style: GoogleFonts.figtree(fontSize: 12.5, color: AppColors.muted),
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
    int? maxLength,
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
          maxLength: maxLength,
          style: GoogleFonts.figtree(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: isReadOnly ? AppColors.muted : AppColors.ink,
          ),
          decoration: InputDecoration(
            hintText: hint,
            counterText: maxLength != null ? '' : null,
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
        onPressed: (_saving || _uploading) ? null : _saveProfile,
        icon: (_saving || _uploading)
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(color: AppColors.white, strokeWidth: 2),
              )
            : const Icon(Icons.check_circle_outline_rounded, size: 20),
        label: Text(
          _uploading
              ? 'Uploading Images...'
              : _saving
                  ? 'Saving Changes...'
                  : 'Save Business Details',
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
