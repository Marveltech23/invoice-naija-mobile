import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

class AppConstants {
  static const String appName = 'InvoiceNaija';
  static const String appTagline = 'Modern Invoicing for Nigerian Businesses';

  // Web App & Pricing URLs
  static const String webBaseUrl = 'https://www.invoicenaijaapp.com';
  static const String webPricingUrl = 'https://www.invoicenaijaapp.com/pricing';

  /// Redirect user to the web application pricing / billing page
  static Future<bool> launchWebPricing() async {
    final uri = Uri.parse(webPricingUrl);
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

  // Brand Palette
  static const Color primary = Color(0xFF16A34A); // Emerald 600
  static const Color primaryDark = Color(0xFF15803D); // Emerald 700
  static const Color primaryLight = Color(0xFFDCFCE7); // Emerald 100
  static const Color slate900 = Color(0xFF0F172A);
  static const Color slate800 = Color(0xFF1E293B);
  static const Color slate700 = Color(0xFF334155);
  static const Color slate600 = Color(0xFF475569);
  static const Color slate500 = Color(0xFF64748B);
  static const Color slate400 = Color(0xFF94A3B8);
  static const Color slate300 = Color(0xFFCBD5E1);
  static const Color slate200 = Color(0xFFE2E8F0);
  static const Color slate100 = Color(0xFFF1F5F9);
  static const Color slate50 = Color(0xFFF8FAFC);
  static const Color errorRed = Color(0xFFDC2626);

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
