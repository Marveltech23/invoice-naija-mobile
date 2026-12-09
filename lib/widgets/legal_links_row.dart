import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../core/theme.dart';

/// Compact horizontal links to the hosted Privacy Policy and Terms of Service.
class LegalLinksRow extends StatelessWidget {
  final String? prefixText;
  final MainAxisAlignment alignment;

  const LegalLinksRow({
    super.key,
    this.prefixText,
    this.alignment = MainAxisAlignment.center,
  });

  Future<void> _openUrl(BuildContext context, String url, String label) async {
    final opened = await AppConstants.launchExternalUrl(url);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not open $label right now.'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final linkStyle = GoogleFonts.figtree(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: AppColors.primaryDeep,
      decoration: TextDecoration.underline,
    );

    return Wrap(
      alignment: alignment == MainAxisAlignment.start
          ? WrapAlignment.start
          : WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 4,
      children: [
        if (prefixText != null)
          Text(
            prefixText!,
            style: GoogleFonts.figtree(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.muted,
            ),
          ),
        InkWell(
          onTap: () => _openUrl(context, AppConstants.privacyPolicyUrl, 'Privacy Policy'),
          borderRadius: BorderRadius.circular(4),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            child: Text('Privacy Policy', style: linkStyle),
          ),
        ),
        Text(
          '•',
          style: GoogleFonts.figtree(fontSize: 13, color: AppColors.muted),
        ),
        InkWell(
          onTap: () => _openUrl(context, AppConstants.termsUrl, 'Terms & Conditions'),
          borderRadius: BorderRadius.circular(4),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            child: Text('Terms & Conditions', style: linkStyle),
          ),
        ),
      ],
    );
  }
}
