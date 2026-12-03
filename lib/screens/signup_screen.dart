import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/theme.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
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
  bool _isLoading = false;
  bool _showInviteField = false;
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    _inviteLinkController.dispose();
    super.dispose();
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

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final res = await SupabaseService.signUp(email: email, password: password);
      if (res.session != null) {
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
          // Automatically join any pending team invitation addressed to this email
          try {
            final accepted = await WorkspaceService.autoAcceptPendingInvites();
            if (accepted) joinedNotice = 'Welcome! Your team workspace invitation was accepted automatically.';
          } on WorkspaceValidationException catch (ve) {
            joinedNotice = ve.message;
            joinedHasError = true;
          } catch (_) {}
        }
        if (mounted) {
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
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Account created. Confirm your email or log in to continue.'),
            backgroundColor: AppColors.primary,
          ),
        );
        Navigator.of(context).pop();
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
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: GoogleFonts.figtree(
        fontSize: 15,
        fontWeight: FontWeight.w500,
        color: AppColors.mutedLight,
      ),
      prefixIcon: Icon(prefixIcon, size: 20, color: AppColors.muted),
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
                  'Create Account',
                  style: GoogleFonts.figtree(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Start with 3 free invoices. No card required.',
                  style: GoogleFonts.figtree(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 16),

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
                  child: Column(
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
                        obscureText: true,
                        style: GoogleFonts.figtree(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: AppColors.ink,
                        ),
                        decoration: _inputDecoration(
                          hint: 'Minimum 6 characters',
                          prefixIcon: Icons.lock_outline_rounded,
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
                        obscureText: true,
                        style: GoogleFonts.figtree(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: AppColors.ink,
                        ),
                        decoration: _inputDecoration(
                          hint: 'Repeat password',
                          prefixIcon: Icons.lock_outline_rounded,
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
                      const SizedBox(height: 20),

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
