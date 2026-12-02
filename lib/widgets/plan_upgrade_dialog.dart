import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';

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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Crown / Star Badge
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF10B981), Color(0xFF059669)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: AppConstants.primary.withValues(alpha: 0.3),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: const Icon(
                Icons.stars_rounded,
                color: Colors.white,
                size: 32,
              ),
            ),
            const SizedBox(height: 18),

            // Title
            Text(
              title,
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w800,
                fontSize: 20,
                color: AppConstants.slate900,
              ),
            ),
            const SizedBox(height: 8),

            // Message
            Text(
              message,
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                color: AppConstants.slate600,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),

            // Benefit Bullets
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppConstants.slate50,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppConstants.slate200),
              ),
              child: Column(
                children: [
                  _buildBenefitRow('Unlimited invoices & quotations'),
                  const SizedBox(height: 8),
                  _buildBenefitRow('Remove InvoiceNaija watermark'),
                  const SizedBox(height: 8),
                  _buildBenefitRow('Multi-currency billing (NGN, USD, GBP, EUR)'),
                  const SizedBox(height: 8),
                  _buildBenefitRow('Secure online payment checkout via Paystack'),
                ],
              ),
            ),
            const SizedBox(height: 22),

            // Primary CTA: Upgrade on Web App
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: () async {
                  Navigator.of(context).pop();
                  await AppConstants.launchWebPricing();
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 18, color: Colors.white),
                label: Text(
                  'Upgrade on Web App',
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: Colors.white,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.primary,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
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
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: AppConstants.slate400,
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
        const Icon(Icons.check_circle_rounded, color: AppConstants.primary, size: 16),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppConstants.slate800,
            ),
          ),
        ),
      ],
    );
  }
}
