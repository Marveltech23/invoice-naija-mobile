import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'theme.dart';

class AppConstants {
  static const String appName = 'InvoiceNaija';
  static const String appTagline = 'Modern Invoicing for Nigerian Businesses';

  /// Test-only override for verifying `play` vs `direct` distribution behaviour.
  @visibleForTesting
  static bool? debugAllowDirectPaystackOverride;

  /// True ONLY in the non-Play `direct` Android build flavour (`appFlavor == 'direct'`)
  /// or when built with `--dart-define=ENABLE_PAYSTACK=true`.
  /// Google Play builds (`play`) must not expose Paystack checkout or external billing links.
  static bool get allowsDirectPaystack {
    if (debugAllowDirectPaystackOverride != null) {
      return debugAllowDirectPaystackOverride!;
    }
    if (const bool.fromEnvironment('ENABLE_PAYSTACK')) return true;
    return appFlavor == 'direct';
  }

  // Web & Legal URLs
  static const String webBaseUrl = 'https://www.invoicenaijaapp.com';
  static const String webPricingUrl = 'https://www.invoicenaijaapp.com/pricing';
  static const String privacyPolicyUrl = 'https://www.invoicenaijaapp.com/privacy';
  static const String termsUrl = 'https://www.invoicenaijaapp.com/terms';
  static const String deleteAccountUrl = 'https://www.invoicenaijaapp.com/delete-account';
  static const String playSubscriptionsUrl =
      'https://play.google.com/store/account/subscriptions';

  /// Launch an external HTTPS URL safely in the system browser
  static Future<bool> launchExternalUrl(String url) async {
    final uri = Uri.parse(url);
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  // Supabase Configuration (Connecting to existing InvoiceNaija database)
  static const String supabaseUrl = 'https://ulzrmihrbavxupqpxgch.supabase.co';
  static const String supabaseAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InVsenJtaWhyYmF2eHVwcXB4Z2NoIiwicm9sZSI6ImFub24iLCJpYXQiOjE3Njk1MTA1OTksImV4cCI6MjA4NTA4NjU5OX0.zxrZEaABcqa5FpwqvZvQl-n8S53XDu4t4cDZPND8wIk';

  // Brand Palette (aliased to AppColors from theme.dart)
  static const Color primary = AppColors.primary;
  static const Color primaryDark = AppColors.primaryDeep;
  static const Color primaryLight = AppColors.primaryTint;
  static const Color slate900 = AppColors.ink;
  static const Color slate800 = AppColors.inkSoft;
  static const Color slate700 = AppColors.inkSoft;
  static const Color slate600 = AppColors.muted;
  static const Color slate500 = AppColors.muted;
  static const Color slate400 = AppColors.mutedLight;
  static const Color slate300 = AppColors.border;
  static const Color slate200 = AppColors.border;
  static const Color slate100 = AppColors.surfaceMuted;
  static const Color slate50 = AppColors.background;
  static const Color errorRed = AppColors.danger;

  // Business Rules
  static const int freeStarterLimit = 3;
  static const double vatRate = 0.075; // 7.5% Nigerian VAT

  // Currency Support
  static const Map<String, String> currencySymbols = {
    'NGN': '₦',
    'USD': '\$',
    'GBP': '£',
    'EUR': '€',
    'CAD': 'CA\$',
    'AUD': 'AU\$',
    'KES': 'KSh',
    'GHS': 'GH₵',
    'XOF': 'CFA',
  };

  static const List<Map<String, String>> supportedCurrencies = [
    {'code': 'NGN', 'symbol': '₦', 'name': 'Nigerian Naira (₦)'},
    {'code': 'USD', 'symbol': '\$', 'name': 'US Dollar (\$)'},
    {'code': 'GBP', 'symbol': '£', 'name': 'British Pound (£)'},
    {'code': 'EUR', 'symbol': '€', 'name': 'Euro (€)'},
    {'code': 'CAD', 'symbol': 'CA\$', 'name': 'Canadian Dollar (CA\$)'},
    {'code': 'AUD', 'symbol': 'AU\$', 'name': 'Australian Dollar (AU\$)'},
    {'code': 'KES', 'symbol': 'KSh', 'name': 'Kenyan Shilling (KSh)'},
    {'code': 'GHS', 'symbol': 'GH₵', 'name': 'Ghanaian Cedi (GH₵)'},
    {'code': 'XOF', 'symbol': 'CFA', 'name': 'West African CFA (CFA)'},
  ];

  static String getCurrencySymbol(String? code) {
    if (code == null || code.isEmpty) return '₦';
    return currencySymbols[code.toUpperCase()] ?? code;
  }

  static final Map<String, NumberFormat> _currencyFormatters = {};
  static final DateFormat _dateFormatter = DateFormat('dd MMM yyyy');

  static NumberFormat _getCurrencyFormatter(String symbol, int decimalDigits) {
    final key = '$symbol|$decimalDigits';
    return _currencyFormatters.putIfAbsent(
      key,
      () => NumberFormat.currency(
        symbol: symbol,
        decimalDigits: decimalDigits,
      ),
    );
  }

  static String formatCurrency(num amount, {String currency = 'NGN'}) {
    final symbol = getCurrencySymbol(currency);
    final decimalDigits = amount % 1 == 0 ? 0 : 2;
    return _getCurrencyFormatter(symbol, decimalDigits).format(amount);
  }

  /// Safe currency formatter for PDF / Image generation with Type-1 fonts
  static String formatDocCurrency(num amount, {String currency = 'NGN'}) {
    final code = currency.toUpperCase();
    final symbol = code == 'NGN' ? 'NGN ' : getCurrencySymbol(currency);
    final decimalDigits = amount % 1 == 0 ? 0 : 2;
    return _getCurrencyFormatter(symbol, decimalDigits).format(amount);
  }

  // Formatters
  static String formatNaira(num amount) {
    return formatCurrency(amount, currency: 'NGN');
  }

  static String formatDate(DateTime date) {
    return _dateFormatter.format(date);
  }
}
