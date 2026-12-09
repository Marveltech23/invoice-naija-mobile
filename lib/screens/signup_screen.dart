import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/theme.dart';
import '../services/supabase_service.dart';
import '../services/push_notification_service.dart';
import '../services/workspace_service.dart';
import '../widgets/legal_links_row.dart';
import '../widgets/network_error_dialog.dart';
import 'main_navigation_screen.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  final _inviteLinkController = TextEditingController();
  final _otpController = TextEditingController();
  bool _isLoading = false;
  bool _showInviteField = false;
  bool _acceptedTerms = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _awaitingOtp = false;
  bool _resendingOtp = false;
  int _resendCooldown = 0;
  Timer? _cooldownTimer;
  String? _errorMessage;
  String? _statusMessage;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    _inviteLinkController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    setState(() => _resendCooldown = 60);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendCooldown <= 1) {
        timer.cancel();
        setState(() => _resendCooldown = 0);
      } else {
        setState(() => _resendCooldown -= 1);
      }
    });
  }

  Future<void> _completePostSignupNavigation(String inviteLink) async {
    unawaited(PushNotificationService.sendWelcomePushForNewSignup().catchError((_) {}));
    String? joinedNotice;
    bool joinedHasError = false;
    if (inviteLink.isNotEmpty) {
      try {
        joinedNotice = await WorkspaceService.acceptInvitationByLinkOrToken(inviteLink);
      } on WorkspaceValidationException catch (ve) {
        joinedNotice = ve.message;
        joinedHasError = true;
      } catch (e, st) {
        joinedNotice = NetworkErrorHelper.getFriendlyMessage(
          e,
          stackTrace: st,
          context: 'signup_accept_invite',
          fallbackMessage: 'Unable to accept the team invite link right now. You can retry from Team Workspace.',
        );
        joinedHasError = true;
      }
    } else {
      try {
        final accepted = await WorkspaceService.autoAcceptPendingInvites();
        if (accepted) joinedNotice = 'Welcome! Your team workspace invitation was accepted automatically.';
      } on WorkspaceValidationException catch (ve) {
        joinedNotice = ve.message;
        joinedHasError = true;
      } catch (_) {}
    }

    if (!mounted) return;
    if (joinedNotice != null && joinedNotice.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(joinedNotice),
          backgroundColor: joinedHasError ? AppColors.danger : AppColors.primary,
        ),
      );
    }
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const MainNavigationScreen()),
      (route) => false,
    );
  }

  Future<void> _handleVerifySignupOtp() async {
    final email = _emailController.text.trim();
    final token = _otpController.text.trim();
    if (token.length < 6) {
      setState(() => _errorMessage = 'Enter the 6-digit verification code from your email.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _statusMessage = null;
    });

    try {
      final res = await SupabaseService.verifySignupOtp(email: email, token: token);
      if (res.session != null || SupabaseService.isAuthenticated) {
        await _completePostSignupNavigation(_inviteLinkController.text.trim());
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Email verified! You can log in now.'),
            backgroundColor: AppColors.primary,
          ),
        );
        Navigator.of(context).pop();
      }
    } catch (e, st) {
      if (!mounted) return;
      if (NetworkErrorHelper.isNetworkError(e)) {
        NetworkErrorHelper.showOfflineModal(context, onRetry: _handleVerifySignupOtp);
      } else {
        setState(() {
          _errorMessage = NetworkErrorHelper.getFriendlyMessage(
            e,
            stackTrace: st,
            context: 'signup_verify_otp',
            fallbackMessage: 'Invalid or expired verification code. Please check or resend.',
          );
        });
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleResendSignupOtp() async {
    final email = _emailController.text.trim();
    if (email.isEmpty || _resendCooldown > 0 || _resendingOtp || _isLoading) return;

    setState(() {
      _resendingOtp = true;
      _errorMessage = null;
      _statusMessage = null;
    });

    try {
      await SupabaseService.resendSignupOtp(email: email);
      if (!mounted) return;
      setState(() {
        _statusMessage = 'A new 6-digit verification code was sent to $email.';
      });
      _startCooldown();
    } catch (e, st) {
      if (!mounted) return;
      setState(() {
        _errorMessage = NetworkErrorHelper.getFriendlyMessage(
          e,
          stackTrace: st,
          context: 'signup_resend_otp',
          fallbackMessage: 'Unable to resend code right now. Please try again.',
        );
      });
    } finally {
      if (mounted) setState(() => _resendingOtp = false);
    }
  }

  Future<void> _handleSignup() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirm = _confirmController.text;
    final inviteLink = _inviteLinkController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      setState(() => _errorMessage = 'Please fill in all fields');
      return;
    }

    if (password.length < 6) {
      setState(() => _errorMessage = 'Password must be at least 6 characters');
      return;
    }

    if (password != confirm) {
      setState(() => _errorMessage = 'Passwords do not match');
      return;
    }

    if (!_acceptedTerms) {
      setState(() => _errorMessage =
          'Please accept the Terms & Conditions and Privacy Policy to continue.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _statusMessage = null;
    });

    try {
      final res = await SupabaseService.signUp(email: email, password: password);
      if (res.session != null) {
        await _completePostSignupNavigation(inviteLink);
      } else if (mounted) {
        setState(() {
          _awaitingOtp = true;
          _statusMessage = 'We sent a 6-digit verification code to $email.';
        });
        _startCooldown();
      }
    } catch (e, st) {
      if (NetworkErrorHelper.isNetworkError(e)) {
        if (mounted) {
          NetworkErrorHelper.showOfflineModal(context, onRetry: _handleSignup);
        }
      } else {
        setState(() => _errorMessage = NetworkErrorHelper.getFriendlyMessage(
              e,
              stackTrace: st,
              context: 'signup',
              fallbackMessage: 'Unable to create your account right now. Please try again.',
            ));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData prefixIcon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: GoogleFonts.figtree(
        fontSize: 15,
        fontWeight: FontWeight.w500,
        color: AppColors.mutedLight,
      ),
      prefixIcon: Icon(prefixIcon, size: 20, color: AppColors.muted),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: AppColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.ink),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: AppTheme.screenPadding, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _awaitingOtp ? 'Verify Your Email' : 'Create Account',
                  style: GoogleFonts.figtree(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _awaitingOtp
                      ? 'Enter the 6-digit verification code sent to your email.'
                      : 'Start with 3 free invoices. No card required.',
                  style: GoogleFonts.figtree(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 16),

                if (_statusMessage != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.primaryTint,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.primaryTintBorder),
                    ),
                    child: Text(
                      _statusMessage!,
                      style: GoogleFonts.figtree(
                        color: AppColors.primaryDeep,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Included features summary
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.primaryTint,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.primaryTintBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_rounded, color: AppColors.primary, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '3 free invoices • 7.5% VAT calculation • WhatsApp PDF sharing',
                          style: GoogleFonts.figtree(
                            color: AppColors.primaryDeep,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                if (_errorMessage != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.dangerTint,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.dangerBorder),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: GoogleFonts.figtree(
                              color: AppColors.dangerDark,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                Container(
                  padding: const EdgeInsets.all(AppTheme.cardPadding),
                  decoration: AppTheme.flatCard(),
                  child: _awaitingOtp
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '6-Digit Verification Code',
                              style: GoogleFonts.figtree(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _otpController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(6),
                              ],
                              style: GoogleFonts.figtree(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 4,
                                color: AppColors.ink,
                              ),
                              decoration: _inputDecoration(
                                hint: '123456',
                                prefixIcon: Icons.pin_outlined,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: (_resendCooldown > 0 || _resendingOtp || _isLoading)
                                    ? null
                                    : _handleResendSignupOtp,
                                child: Text(
                                  _resendCooldown > 0
                                      ? 'Resend code in ${_resendCooldown}s'
                                      : (_resendingOtp ? 'Sending...' : 'Resend code'),
                                  style: GoogleFonts.figtree(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: _resendCooldown > 0
                                        ? AppColors.muted
                                        : AppColors.primaryDeep,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              height: AppTheme.buttonHeight,
                              child: ElevatedButton(
                                onPressed: _isLoading ? null : _handleVerifySignupOtp,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: AppColors.white,
                                  disabledBackgroundColor: AppColors.primary.withValues(alpha: 0.5),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                                  ),
                                  elevation: 0,
                                ),
                                child: _isLoading
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          color: AppColors.white,
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : Text(
                                        'Verify Email & Continue',
                                        style: GoogleFonts.figtree(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.white,
                                        ),
                                      ),
                              ),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Email Address',
                              style: GoogleFonts.figtree(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              style: GoogleFonts.figtree(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                color: AppColors.ink,
                              ),
                              decoration: _inputDecoration(
                                hint: 'name@business.ng',
                                prefixIcon: Icons.mail_outline_rounded,
                              ),
                            ),
                            const SizedBox(height: 16),

                            Text(
                              'Password',
                              style: GoogleFonts.figtree(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              style: GoogleFonts.figtree(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                color: AppColors.ink,
                              ),
                              decoration: _inputDecoration(
                                hint: 'Minimum 6 characters',
                                prefixIcon: Icons.lock_outline_rounded,
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_off_rounded
                                        : Icons.visibility_rounded,
                                    color: AppColors.muted,
                                    size: 20,
                                  ),
                                  onPressed: () =>
                                      setState(() => _obscurePassword = !_obscurePassword),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),

                            Text(
                              'Confirm Password',
                              style: GoogleFonts.figtree(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _confirmController,
                              obscureText: _obscureConfirm,
                              style: GoogleFonts.figtree(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                color: AppColors.ink,
                              ),
                              decoration: _inputDecoration(
                                hint: 'Repeat password',
                                prefixIcon: Icons.lock_outline_rounded,
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscureConfirm
                                        ? Icons.visibility_off_rounded
                                        : Icons.visibility_rounded,
                                    color: AppColors.muted,
                                    size: 20,
                                  ),
                                  onPressed: () =>
                                      setState(() => _obscureConfirm = !_obscureConfirm),
                                ),
                              ),
                            ),
                      const SizedBox(height: 12),

                      InkWell(
                        onTap: () => setState(() => _showInviteField = !_showInviteField),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Icon(
                                _showInviteField ? Icons.expand_less_rounded : Icons.groups_rounded,
                                size: 17,
                                color: AppColors.primaryDeep,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  _showInviteField
                                      ? 'Hide team invite link'
                                      : 'Joining a company team? Paste invite link',
                                  style: GoogleFonts.figtree(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.primaryDeep,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_showInviteField) ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: _inviteLinkController,
                          style: GoogleFonts.figtree(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: AppColors.ink,
                          ),
                          decoration: _inputDecoration(
                            hint: 'invoicenaijaapp.com/invite/...',
                            prefixIcon: Icons.link_rounded,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),

                      InkWell(
                        onTap: () => setState(() => _acceptedTerms = !_acceptedTerms),
                        borderRadius: BorderRadius.circular(10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 24,
                              height: 24,
                              child: Checkbox(
                                value: _acceptedTerms,
                                activeColor: AppColors.primary,
                                onChanged: (val) =>
                                    setState(() => _acceptedTerms = val ?? false),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'I agree to the InvoiceNaija Terms & Conditions and Privacy Policy (18+).',
                                    style: GoogleFonts.figtree(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.inkSoft,
                                      height: 1.35,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  const LegalLinksRow(
                                    alignment: MainAxisAlignment.start,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      SizedBox(
                        height: AppTheme.buttonHeight,
                        child: ElevatedButton(
                          onPressed: _isLoading ? null : _handleSignup,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: AppColors.white,
                            disabledBackgroundColor: AppColors.primary.withValues(alpha: 0.5),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                            ),
                            elevation: 0,
                          ),
                          child: _isLoading
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(color: AppColors.white, strokeWidth: 2),
                                )
                              : Text(
                                  'Create Account',
                                  style: GoogleFonts.figtree(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.white,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
