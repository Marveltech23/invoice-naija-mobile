import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../screens/pricing_screen.dart';

class PlanUpgradeDialog extends StatelessWidget {
  final String title;
  final String message;
  final PricingFocus initialFocus;

  const PlanUpgradeDialog({
    super.key,
    this.title = 'Upgrade Your Plan',
    this.message =
        'You have reached your free starter limit. Upgrade to Pro for unlimited invoices or buy pay-as-you-go unit bundles right inside the app.',
    this.initialFocus = PricingFocus.general,
  });

  static Future<bool?> show(
    BuildContext context, {
    String? title,
    String? message,
    PricingFocus initialFocus = PricingFocus.general,
  }) {
    final defaultTitle = AppConstants.allowsDirectPaystack ? 'Upgrade Your Plan' : 'Plan Limit Reached';
    final defaultMessage = AppConstants.allowsDirectPaystack
        ? 'You have reached your free starter limit. Upgrade to Pro for unlimited invoices or buy pay-as-you-go unit bundles right inside the app.'
        : 'You have reached the free starter limit of 3 invoices on this account. Accounts with an active Pro, Business, or unit pack automatically unlock unlimited access when synced.';

    return showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => PlanUpgradeDialog(
        title: title ?? defaultTitle,
        message: message ?? defaultMessage,
        initialFocus: initialFocus,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        side: const BorderSide(color: AppColors.border),
      ),
      backgroundColor: AppColors.surface,
      surfaceTintColor: AppColors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Flat Brand Badge (no gradient, no heavy drop shadow)
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.primaryTint,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.primaryTintBorder),
              ),
              child: const Icon(
                Icons.workspace_premium_rounded,
                color: AppColors.primary,
                size: 28,
              ),
            ),
            const SizedBox(height: 16),

            // Title
            Text(
              title,
              textAlign: TextAlign.center,
              style: GoogleFonts.figtree(
                fontWeight: FontWeight.w800,
                fontSize: 20,
                letterSpacing: -0.3,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 8),

            // Message
            Text(
              message,
              textAlign: TextAlign.center,
              style: GoogleFonts.figtree(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppColors.muted,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 16),

            // Benefit Bullets
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  _buildBenefitRow('Unlimited invoices & quotations'),
                  const SizedBox(height: 8),
                  _buildBenefitRow('Remove InvoiceNaija watermark'),
                  const SizedBox(height: 8),
                  _buildBenefitRow('Multi-currency billing (NGN, USD, GBP, EUR)'),
                  const SizedBox(height: 8),
                  _buildBenefitRow('Stamped official receipts & custom bank details'),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Primary CTA: Direct Paystack In-App Checkout (direct APK flavour only)
            if (AppConstants.allowsDirectPaystack) ...[
              SizedBox(
                width: double.infinity,
                height: AppTheme.buttonHeight,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    final navigator = Navigator.of(context);
                    final upgraded = await navigator.push<bool>(
                      MaterialPageRoute(
                        builder: (_) => PricingScreen(initialFocus: initialFocus),
                      ),
                    );
                    if (navigator.canPop()) {
                      navigator.pop(upgraded == true);
                    }
                  },
                  icon: const Icon(Icons.credit_card_rounded, size: 18, color: AppColors.white),
                  label: Text(
                    'Choose Plan & Pay Now',
                    style: GoogleFonts.figtree(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: AppColors.white,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Maybe Later',
                  style: GoogleFonts.figtree(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ] else ...[
              SizedBox(
                width: double.infinity,
                height: AppTheme.buttonHeight,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                    ),
                  ),
                  child: Text(
                    'OK',
                    style: GoogleFonts.figtree(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: AppColors.white,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBenefitRow(String text) {
    return Row(
      children: [
        const Icon(Icons.check_circle_rounded, color: AppColors.primary, size: 16),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: GoogleFonts.figtree(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
        ),
      ],
    );
  }
}
