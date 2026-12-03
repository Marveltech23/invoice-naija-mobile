import 'dart:convert';
import '../core/constants.dart';
import 'invoice.dart';

class Quotation {
  final String id;
  final String quotationNumber;
  final String customerName;
  final String? customerId;
  final String? customerPhone;
  final String? customerAddress;
  final List<InvoiceItem> items;
  final double subTotal;
  final bool vatEnabled;
  final double vatAmount;
  final double totalAmount;
  final String currency;
  final DateTime? validUntil;
  final String? notes;
  final String status; // 'draft', 'sent', 'accepted', 'declined', 'converted'
  final String? convertedInvoiceId;
  final DateTime createdAt;
  final String? userId;
  final String? createdBy;
  final String? createdByNameSnapshot;
  final String? businessProfileId;

  Quotation({
    required this.id,
    required this.quotationNumber,
    required this.customerName,
    this.customerId,
    this.customerPhone,
    this.customerAddress,
    required this.items,
    required this.subTotal,
    required this.vatEnabled,
    required this.vatAmount,
    required this.totalAmount,
    this.currency = 'NGN',
    this.validUntil,
    this.notes,
    this.status = 'sent',
    this.convertedInvoiceId,
    required this.createdAt,
    this.userId,
    this.createdBy,
    this.createdByNameSnapshot,
    this.businessProfileId,
  });

  bool get isConverted => status.toLowerCase() == 'converted' || convertedInvoiceId != null;
  bool get isSent => status.toLowerCase() == 'sent';
  bool get isAccepted => status.toLowerCase() == 'accepted';
  bool get isRejected => status.toLowerCase() == 'rejected' || status.toLowerCase() == 'declined';
  bool get isExpired {
    if (isConverted || isAccepted || isRejected) return false;
    if (status.toLowerCase() == 'expired') return true;
    if (validUntil == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final expiry = DateTime(validUntil!.year, validUntil!.month, validUntil!.day);
    return expiry.isBefore(today);
  }

  String get effectiveStatus {
    if (isConverted) return 'converted';
    if (isRejected) return 'rejected';
    if (isAccepted) return 'accepted';
    if (isExpired) return 'expired';
    return status.toLowerCase();
  }

  // Cost and profit analysis
  String get currencySymbol => AppConstants.getCurrencySymbol(currency);
  String formatAmount(num amount) => AppConstants.formatCurrency(amount, currency: currency);

  double get totalCost => items.fold(0.0, (acc, item) => acc + item.totalCost);
  double get totalProfit =>
      (totalAmount - (vatEnabled ? vatAmount : 0.0)) - totalCost;
  bool get hasCostData => items.any((item) => (item.costPrice ?? 0) > 0);

  static double _parseDouble(dynamic raw, [double fallback = 0.0]) {
    if (raw == null) return fallback;
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw.toString()) ?? fallback;
  }

  factory Quotation.fromMap(Map<String, dynamic> map) {
    List<InvoiceItem> parsedItems = [];
    if (map['items'] != null) {
      if (map['items'] is String) {
        try {
          final decoded = jsonDecode(map['items'] as String);
          if (decoded is List) {
            parsedItems = decoded
                .whereType<Map>()
                .map((item) => InvoiceItem.fromMap(Map<String, dynamic>.from(item)))
                .toList();
          }
        } catch (_) {}
      } else if (map['items'] is List) {
        parsedItems = (map['items'] as List)
            .whereType<Map>()
            .map((item) => InvoiceItem.fromMap(Map<String, dynamic>.from(item)))
            .toList();
      }
    }

    final rawCurrency = (map['currency']?.toString() ?? 'NGN').trim().toUpperCase();

    return Quotation(
      id: map['id']?.toString() ?? '',
      quotationNumber: map['quotation_number']?.toString() ?? 'QT-DRAFT',
      customerName: map['customer_name']?.toString() ?? 'Customer',
      customerId: map['customer_id']?.toString(),
      customerPhone: map['customer_phone']?.toString(),
      customerAddress: map['customer_address']?.toString(),
      items: parsedItems,
      subTotal: _parseDouble(map['sub_total'] ?? map['subtotal']),
      vatEnabled: map['vat_enabled'] == true || map['vat_enabled'] == 1,
      vatAmount: _parseDouble(map['vat_amount']),
      totalAmount: _parseDouble(map['total'] ?? map['total_amount']),
      currency: rawCurrency.isEmpty ? 'NGN' : rawCurrency,
      validUntil: map['valid_until'] != null ? DateTime.tryParse(map['valid_until'].toString()) : null,
      notes: map['notes']?.toString(),
      status: map['status']?.toString() ?? 'sent',
      convertedInvoiceId: map['converted_invoice_id']?.toString(),
      createdAt: map['created_at'] != null
          ? DateTime.tryParse(map['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      userId: map['user_id']?.toString(),
      createdBy: map['created_by']?.toString(),
      createdByNameSnapshot: map['created_by_name_snapshot']?.toString(),
      businessProfileId: map['business_profile_id']?.toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'quotation_number': quotationNumber,
      'customer_name': customerName,
      if (customerId != null) 'customer_id': customerId,
      'customer_phone': customerPhone,
      'customer_address': customerAddress,
      'items': items.map((item) => item.toMap()).toList(),
      'sub_total': subTotal,
      'vat_enabled': vatEnabled,
      'vat_amount': vatAmount,
      'total': totalAmount,
      'currency': currency,
      'valid_until': validUntil?.toIso8601String().split('T').first,
      'notes': notes,
      'status': status,
      'converted_invoice_id': convertedInvoiceId,
      'created_at': createdAt.toIso8601String(),
      'user_id': userId,
      if (createdBy != null) 'created_by': createdBy,
      if (createdByNameSnapshot != null) 'created_by_name_snapshot': createdByNameSnapshot,
      'business_profile_id': businessProfileId,
    };
  }
}
