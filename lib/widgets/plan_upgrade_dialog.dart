import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../core/theme.dart';

class PlanUpgradeDialog extends StatelessWidget {
  final String title;
  final String message;

  const PlanUpgradeDialog({
    super.key,
    this.title = 'Upgrade Your Plan',
    this.message =
        'You have reached your free starter limit. Upgrade to Pro for unlimited invoices or purchase unit bundles on our web portal.',
  });

  static Future<void> show(
    BuildContext context, {
    String? title,
    String? message,
  }) {
    return showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => PlanUpgradeDialog(
        title: title ?? 'Upgrade Your Plan',
        message: message ??
            'You have reached your free starter limit. Upgrade to Pro for unlimited invoices or purchase unit bundles on our web portal.',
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

            // Primary CTA: Upgrade on Web App
            SizedBox(
              width: double.infinity,
              height: AppTheme.buttonHeight,
              child: ElevatedButton.icon(
                onPressed: () async {
                  Navigator.of(context).pop();
                  await AppConstants.launchWebPricing();
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 18, color: AppColors.white),
                label: Text(
                  'Upgrade on Web App',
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

            // Maybe Later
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
