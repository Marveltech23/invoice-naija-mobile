import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Brand colour tokens derived from the InvoiceNaija logo.
/// Uses a single brand accent (green), navy ink, and calm neutral surfaces.
class AppColors {
  AppColors._();

  // Brand Green (sole accent colour)
  static const Color primary = Color(0xFF23A948);
  static const Color primaryLight = Color(0xFF2FB850);
  static const Color primaryDeep = Color(0xFF088D44);
  static const Color primaryTint = Color(0xFFEAF7EE);
  static const Color primaryTintBorder = Color(0xFFCDEBD6);

  // Logo Navy Ink & Text
  static const Color ink = Color(0xFF23283D);
  static const Color inkSoft = Color(0xFF353B52);
  static const Color inkBorder = Color(0xFF3E4560);
  static const Color inkMutedText = Color(0xFFC4C9D6);
  static const Color muted = Color(0xFF6B7280);
  static const Color mutedLight = Color(0xFF9CA3AF);

  // Neutral Surfaces & Borders
  static const Color background = Color(0xFFF6F7F5);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFEEEFE9);
  static const Color border = Color(0xFFE4E6E1);
  static const Color white = Color(0xFFFFFFFF);
  static const Color transparent = Color(0x00000000);
  static const Color shadow = Color(0x0A23283D);

  // Semantic Status Colours (errors, pending, overdue, info notices only)
  static const Color danger = Color(0xFFDC2626);
  static const Color dangerDark = Color(0xFFB91C1C);
  static const Color dangerTint = Color(0xFFFEF2F2);
  static const Color dangerBorder = Color(0xFFFECACA);

  static const Color warning = Color(0xFFD97706);
  static const Color warningDark = Color(0xFFB45309);
  static const Color warningTint = Color(0xFFFFFBEB);
  static const Color warningBorder = Color(0xFFFDE68A);

  static const Color info = Color(0xFF2563EB);
  static const Color infoDark = Color(0xFF1D4ED8);
  static const Color infoTint = Color(0xFFEFF6FF);
  static const Color infoBorder = Color(0xFFBFDBFE);
}

class AppTheme {
  AppTheme._();

  // Spacing & Shape System (4/8 grid)
  static const double screenPadding = 20.0;
  static const double cardGap = 12.0;
  static const double cardPadding = 16.0;
  static const double cardRadius = 16.0;
  static const double buttonRadius = 14.0;
  static const double buttonHeight = 52.0;

  static const List<BoxShadow> softShadow = [
    BoxShadow(
      color: AppColors.shadow,
      blurRadius: 12,
      offset: Offset(0, 2),
    ),
  ];

  /// Single subtle hero gradient permitted (navy ink -> soft ink).
  static const LinearGradient heroInkGradient = LinearGradient(
    colors: [AppColors.ink, AppColors.inkSoft],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Standard flat card decoration: white, 1px border, radius 16, optional soft shadow.
  static BoxDecoration flatCard({
    Color color = AppColors.surface,
    Color borderColor = AppColors.border,
    double radius = cardRadius,
    bool withShadow = false,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor, width: 1),
      boxShadow: withShadow ? softShadow : null,
    );
  }

  /// Small pill-shaped status chip decoration.
  static BoxDecoration statusChip({
    required Color background,
    Color? borderColor,
  }) {
    return BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
      border: borderColor != null ? Border.all(color: borderColor, width: 1) : null,
    );
  }

  /// Applies GoogleFonts.figtree across every Material 3 TextTheme slot while
  /// preserving Flutter's `TextTheme` type (google_fonts 9.x `figtreeTextTheme`
  /// targets `package:material_ui`, whereas the app uses `package:flutter/material.dart`).
  static TextTheme _figtreeTextTheme(TextTheme base) {
    return TextTheme(
      displayLarge: GoogleFonts.figtree(textStyle: base.displayLarge, color: AppColors.ink),
      displayMedium: GoogleFonts.figtree(textStyle: base.displayMedium, color: AppColors.ink),
      displaySmall: GoogleFonts.figtree(textStyle: base.displaySmall, color: AppColors.ink),
      headlineLarge: GoogleFonts.figtree(
        textStyle: base.headlineLarge,
        fontSize: 28,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
        color: AppColors.ink,
      ),
      headlineMedium: GoogleFonts.figtree(
        textStyle: base.headlineMedium,
        fontSize: 26,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
        color: AppColors.ink,
      ),
      headlineSmall: GoogleFonts.figtree(
        textStyle: base.headlineSmall,
        fontWeight: FontWeight.w700,
        color: AppColors.ink,
      ),
      titleLarge: GoogleFonts.figtree(
        textStyle: base.titleLarge,
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: AppColors.ink,
      ),
      titleMedium: GoogleFonts.figtree(
        textStyle: base.titleMedium,
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: AppColors.ink,
      ),
      titleSmall: GoogleFonts.figtree(
        textStyle: base.titleSmall,
        fontWeight: FontWeight.w700,
        color: AppColors.ink,
      ),
      bodyLarge: GoogleFonts.figtree(
        textStyle: base.bodyLarge,
        fontSize: 15,
        fontWeight: FontWeight.w500,
        color: AppColors.ink,
      ),
      bodyMedium: GoogleFonts.figtree(
        textStyle: base.bodyMedium,
        fontSize: 15,
        fontWeight: FontWeight.w500,
        color: AppColors.ink,
      ),
      bodySmall: GoogleFonts.figtree(
        textStyle: base.bodySmall,
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: AppColors.muted,
      ),
      labelLarge: GoogleFonts.figtree(
        textStyle: base.labelLarge,
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: AppColors.ink,
      ),
      labelMedium: GoogleFonts.figtree(
        textStyle: base.labelMedium,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: AppColors.muted,
      ),
      labelSmall: GoogleFonts.figtree(
        textStyle: base.labelSmall,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: AppColors.muted,
      ),
    );
  }

  static ThemeData get light {
    final baseTheme = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
    );

    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: Brightness.light,
    ).copyWith(
      primary: AppColors.primary,
      onPrimary: AppColors.white,
      primaryContainer: AppColors.primaryTint,
      onPrimaryContainer: AppColors.primaryDeep,
      secondary: AppColors.ink,
      onSecondary: AppColors.white,
      secondaryContainer: AppColors.surfaceMuted,
      onSecondaryContainer: AppColors.ink,
      surface: AppColors.surface,
      onSurface: AppColors.ink,
      surfaceContainerLowest: AppColors.surface,
      surfaceContainerLow: AppColors.background,
      surfaceContainer: AppColors.surfaceMuted,
      onSurfaceVariant: AppColors.muted,
      outline: AppColors.border,
      outlineVariant: AppColors.border,
      error: AppColors.danger,
      onError: AppColors.white,
      errorContainer: AppColors.dangerTint,
      onErrorContainer: AppColors.dangerDark,
    );

    final textTheme = _figtreeTextTheme(baseTheme.textTheme);

    return baseTheme.copyWith(
      colorScheme: colorScheme,
      primaryColor: AppColors.primary,
      scaffoldBackgroundColor: AppColors.background,
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: AppColors.transparent,
        centerTitle: false,
        iconTheme: const IconThemeData(color: AppColors.ink),
        titleTextStyle: GoogleFonts.figtree(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
          color: AppColors.ink,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        surfaceTintColor: AppColors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: const BorderSide(color: AppColors.border, width: 1),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.border,
        thickness: 1,
        space: 1,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.white,
          disabledBackgroundColor: AppColors.surfaceMuted,
          disabledForegroundColor: AppColors.muted,
          elevation: 0,
          shadowColor: AppColors.transparent,
          minimumSize: const Size(0, buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(buttonRadius),
          ),
          textStyle: GoogleFonts.figtree(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.white,
          elevation: 0,
          minimumSize: const Size(0, buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(buttonRadius),
          ),
          textStyle: GoogleFonts.figtree(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.ink,
          backgroundColor: AppColors.surface,
          side: const BorderSide(color: AppColors.border, width: 1),
          elevation: 0,
          minimumSize: const Size(0, buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(buttonRadius),
          ),
          textStyle: GoogleFonts.figtree(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.primaryDeep,
          textStyle: GoogleFonts.figtree(
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.white,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        hintStyle: GoogleFonts.figtree(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: AppColors.mutedLight,
        ),
        labelStyle: GoogleFonts.figtree(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: AppColors.muted,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
          borderSide: const BorderSide(color: AppColors.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
          borderSide: const BorderSide(color: AppColors.danger, width: 1.5),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: AppColors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: const BorderSide(color: AppColors.border),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: AppColors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.ink,
        contentTextStyle: GoogleFonts.figtree(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: AppColors.white,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: AppColors.transparent,
        indicatorColor: AppColors.primaryTint,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return GoogleFonts.figtree(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? AppColors.primaryDeep : AppColors.muted,
          );
        }),
      ),
    );
  }
}
