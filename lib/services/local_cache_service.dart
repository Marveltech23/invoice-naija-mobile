import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user_profile.dart';
import '../models/invoice.dart';
import '../models/quotation.dart';
import '../models/customer.dart';
import '../models/expense.dart';

class LocalCacheService {
  static SharedPreferences? _prefs;

  static const String _keyProfile = 'cache_user_profile';
  static const String _keyInvoices = 'cache_invoices';
  static const String _keyQuotations = 'cache_quotations';
  static const String _keyCustomers = 'cache_customers';
  static const String _keyExpenses = 'cache_expenses';
  static const String _keyNotificationsEnabled = 'pref_notifications_enabled';
  static const String _keyLastWeeklyAuditPrefix = 'reconcile_last_weekly_audit_';
  static const String _keyConfirmedPendingPrefix = 'reconcile_confirmed_pending_';
  static const String _keyLastDueNotifiedPrefix = 'reconcile_last_due_notified_';

  static Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
  }

  static SharedPreferences get prefs {
    if (_prefs == null) {
      throw StateError('LocalCacheService.init() must be called before accessing cache');
    }
    return _prefs!;
  }

  // --- USER PROFILE ---
  static Future<void> saveUserProfile(UserProfile profile) async {
    await init();
    final jsonStr = jsonEncode(profile.toMap());
    await prefs.setString(_keyProfile, jsonStr);
  }

  static UserProfile? getCachedUserProfile({String? expectedUserId}) {
    if (_prefs == null) return null;
    final jsonStr = prefs.getString(_keyProfile);
    if (jsonStr == null || jsonStr.isEmpty) return null;
    try {
      final map = jsonDecode(jsonStr) as Map<String, dynamic>;
      final profile = UserProfile.fromCacheMap(map);
      if (expectedUserId != null &&
          expectedUserId.isNotEmpty &&
          profile.id.isNotEmpty &&
          profile.id != expectedUserId) {
        return null;
      }
      return profile;
    } catch (_) {
      return null;
    }
  }

  // --- INVOICES ---
  static Future<void> saveInvoices(List<Invoice> invoices) async {
    await init();
    final list = invoices.map((i) => i.toMap()).toList();
    await prefs.setString(_keyInvoices, jsonEncode(list));
  }

  static List<Invoice> getCachedInvoices() {
    if (_prefs == null) return [];
    final jsonStr = prefs.getString(_keyInvoices);
    if (jsonStr == null || jsonStr.isEmpty) return [];
    try {
      final list = jsonDecode(jsonStr) as List;
      return list.map((i) => Invoice.fromMap(Map<String, dynamic>.from(i))).toList();
    } catch (_) {
      return [];
    }
  }

  // --- QUOTATIONS ---
  static Future<void> saveQuotations(List<Quotation> quotations) async {
    await init();
    final list = quotations.map((q) => q.toMap()).toList();
    await prefs.setString(_keyQuotations, jsonEncode(list));
  }

  static List<Quotation> getCachedQuotations() {
    if (_prefs == null) return [];
    final jsonStr = prefs.getString(_keyQuotations);
    if (jsonStr == null || jsonStr.isEmpty) return [];
    try {
      final list = jsonDecode(jsonStr) as List;
      return list.map((q) => Quotation.fromMap(Map<String, dynamic>.from(q))).toList();
    } catch (_) {
      return [];
    }
  }

  // --- CUSTOMERS ---
  static Future<void> saveCustomers(List<Customer> customers) async {
    await init();
    final list = customers.map((c) => c.toMap()).toList();
    await prefs.setString(_keyCustomers, jsonEncode(list));
  }

  static List<Customer> getCachedCustomers() {
    if (_prefs == null) return [];
    final jsonStr = prefs.getString(_keyCustomers);
    if (jsonStr == null || jsonStr.isEmpty) return [];
    try {
      final list = jsonDecode(jsonStr) as List;
      return list.map((c) => Customer.fromMap(Map<String, dynamic>.from(c))).toList();
    } catch (_) {
      return [];
    }
  }

  // --- EXPENSES ---
  static Future<void> saveExpenses(List<Expense> expenses) async {
    await init();
    final list = expenses.map((e) => e.toMap()).toList();
    await prefs.setString(_keyExpenses, jsonEncode(list));
  }

  static List<Expense> getCachedExpenses() {
    if (_prefs == null) return [];
    final jsonStr = prefs.getString(_keyExpenses);
    if (jsonStr == null || jsonStr.isEmpty) return [];
    try {
      final list = jsonDecode(jsonStr) as List;
      return list.map((e) => Expense.fromMap(Map<String, dynamic>.from(e))).toList();
    } catch (_) {
      return [];
    }
  }

  // --- WEEKLY RECONCILIATION & NOTIFICATIONS ---
  static bool getNotificationsEnabled() {
    if (_prefs == null) return true;
    return prefs.getBool(_keyNotificationsEnabled) ?? true;
  }

  static Future<void> setNotificationsEnabled(bool enabled) async {
    await init();
    await prefs.setBool(_keyNotificationsEnabled, enabled);
  }

  static DateTime? getLastWeeklyAuditAt(String userId) {
    if (_prefs == null || userId.isEmpty) return null;
    final raw = prefs.getString('$_keyLastWeeklyAuditPrefix$userId');
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  static Future<void> setLastWeeklyAuditAt(String userId, DateTime timestamp) async {
    if (userId.isEmpty) return;
    await init();
    await prefs.setString('$_keyLastWeeklyAuditPrefix$userId', timestamp.toIso8601String());
  }

  static Map<String, DateTime> getConfirmedPendingMap(String userId) {
    if (_prefs == null || userId.isEmpty) return {};
    final raw = prefs.getString('$_keyConfirmedPendingPrefix$userId');
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final result = <String, DateTime>{};
      decoded.forEach((key, value) {
        final dt = DateTime.tryParse(value.toString());
        if (dt != null) result[key] = dt;
      });
      return result;
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveConfirmedPendingMap(String userId, Map<String, DateTime> map) async {
    if (userId.isEmpty) return;
    await init();
    final encoded = map.map((k, v) => MapEntry(k, v.toIso8601String()));
    await prefs.setString('$_keyConfirmedPendingPrefix$userId', jsonEncode(encoded));
  }

  static String? getLastDueNotifiedSignature(String userId) {
    if (_prefs == null || userId.isEmpty) return null;
    return prefs.getString('$_keyLastDueNotifiedPrefix$userId');
  }

  static Future<void> setLastDueNotifiedSignature(String userId, String signature) async {
    if (userId.isEmpty) return;
    await init();
    await prefs.setString('$_keyLastDueNotifiedPrefix$userId', signature);
  }

  // --- CLEAR ON LOGOUT ---
  static Future<void> clearAll() async {
    await init();
    await prefs.remove(_keyProfile);
    await prefs.remove(_keyInvoices);
    await prefs.remove(_keyQuotations);
    await prefs.remove(_keyCustomers);
    await prefs.remove(_keyExpenses);
  }
}
