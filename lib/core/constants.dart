import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class AppConstants {
  static const String appName = 'InvoiceNaija';
  static const String appTagline = 'Modern Invoicing for Nigerian Businesses';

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

  // Formatters
  static String formatNaira(num amount) {
    final formatter = NumberFormat.currency(
      locale: 'en_NG',
      symbol: '₦',
      decimalDigits: amount % 1 == 0 ? 0 : 2,
    );
    return formatter.format(amount);
  }

  static String formatDate(DateTime date) {
    return DateFormat('dd MMM yyyy').format(date);
  }
}
