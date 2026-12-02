import 'dart:convert';
import '../core/constants.dart';
import 'invoice.dart';

class Receipt {
  final String id;
  final String receiptNumber;
  final String invoiceId;
  final String invoiceNumber;
  final String? paymentId;
  final String customerName;
  final String? customerId;
  final String? customerPhone;
  final String? customerAddress;
  final List<InvoiceItem> items;
  final double amount;
  final String currency;
  final String paymentMethod;
  final DateTime paymentDate;
  final String status; // 'valid', 'voided'
  final String? businessNameSnapshot;
  final String? businessLogoUrl;
  final DateTime createdAt;
  final String? userId;
  final String? businessProfileId;

  Receipt({
    required this.id,
    required this.receiptNumber,
    required this.invoiceId,
    required this.invoiceNumber,
    this.paymentId,
    required this.customerName,
    this.customerId,
    this.customerPhone,
    this.customerAddress,
    required this.items,
    required this.amount,
    this.currency = 'NGN',
    this.paymentMethod = 'bank_transfer',
    required this.paymentDate,
    this.status = 'valid',
    this.businessNameSnapshot,
    this.businessLogoUrl,
    required this.createdAt,
    this.userId,
    this.businessProfileId,
  });

  String get currencySymbol => AppConstants.getCurrencySymbol(currency);
  String formatAmount(num value) => AppConstants.formatCurrency(value, currency: currency);

  String get formattedPaymentMethod {
    switch (paymentMethod.toLowerCase()) {
      case 'bank_transfer':
        return 'Bank Transfer';
      case 'cash':
        return 'Cash Payment';
      case 'pos':
        return 'POS Terminal';
      case 'cheque':
        return 'Bank Cheque';
      case 'paystack':
        return 'Online Card (Paystack)';
      default:
        return 'Direct Payment';
    }
  }

  factory Receipt.fromMap(Map<String, dynamic> map, [Invoice? relatedInvoice]) {
    List<InvoiceItem> parsedItems = [];
    if (map['items'] != null) {
      if (map['items'] is String) {
        try {
          final decoded = jsonDecode(map['items']);
          if (decoded is List) {
            parsedItems = decoded.map((i) => InvoiceItem.fromMap(i)).toList();
          }
        } catch (_) {}
      } else if (map['items'] is List) {
        parsedItems = (map['items'] as List)
            .map((i) => InvoiceItem.fromMap(Map<String, dynamic>.from(i)))
            .toList();
      }
    } else if (relatedInvoice != null) {
      parsedItems = relatedInvoice.items;
    }

    final pDate = map['payment_date'] != null
        ? DateTime.tryParse(map['payment_date'].toString()) ?? DateTime.now()
        : DateTime.now();

    final cDate = map['created_at'] != null
        ? DateTime.tryParse(map['created_at'].toString()) ?? DateTime.now()
        : DateTime.now();

    final rawAmount = map['amount'];
    final parsedAmount = rawAmount is num
        ? rawAmount.toDouble()
        : (double.tryParse(rawAmount?.toString() ?? '') ?? relatedInvoice?.totalAmount ?? 0.0);
    final rawCurrency =
        (map['currency']?.toString() ?? relatedInvoice?.currency ?? 'NGN').trim().toUpperCase();

    return Receipt(
      id: map['id']?.toString() ?? '',
      receiptNumber: map['receipt_number']?.toString() ?? 'REC-001',
      invoiceId: map['invoice_id']?.toString() ?? relatedInvoice?.id ?? '',
      invoiceNumber: map['invoice_number']?.toString() ?? relatedInvoice?.invoiceNumber ?? '',
      paymentId: map['payment_id']?.toString(),
      customerName: map['customer_name']?.toString() ?? relatedInvoice?.customerName ?? 'Customer',
      customerId: map['customer_id']?.toString() ?? relatedInvoice?.customerId,
      customerPhone: map['customer_phone']?.toString() ?? relatedInvoice?.customerPhone,
      customerAddress: map['customer_address']?.toString() ?? relatedInvoice?.customerAddress,
      items: parsedItems,
      amount: parsedAmount,
      currency: rawCurrency.isEmpty ? 'NGN' : rawCurrency,
      paymentMethod: map['payment_method']?.toString() ?? 'bank_transfer',
      paymentDate: pDate,
      status: map['status']?.toString() ?? 'valid',
      businessNameSnapshot: map['business_name_snapshot']?.toString() ?? relatedInvoice?.businessNameSnapshot,
      businessLogoUrl: map['business_logo_url_snapshot']?.toString() ?? relatedInvoice?.businessLogoUrl,
      createdAt: cDate,
      userId: map['user_id']?.toString() ?? relatedInvoice?.userId,
      businessProfileId: map['business_profile_id']?.toString() ?? relatedInvoice?.businessProfileId,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'receipt_number': receiptNumber,
      'invoice_id': invoiceId,
      if (invoiceNumber.isNotEmpty) 'invoice_number': invoiceNumber,
      if (paymentId != null) 'payment_id': paymentId,
      'customer_name': customerName,
      if (customerId != null) 'customer_id': customerId,
      if (customerPhone != null) 'customer_phone': customerPhone,
      if (customerAddress != null) 'customer_address': customerAddress,
      'items': jsonEncode(items.map((i) => i.toMap()).toList()),
      'amount': amount,
      'currency': currency,
      'payment_method': paymentMethod,
      'payment_date': paymentDate.toIso8601String().split('T').first,
      'status': status,
      if (businessNameSnapshot != null) 'business_name_snapshot': businessNameSnapshot,
      if (businessLogoUrl != null) 'business_logo_url_snapshot': businessLogoUrl,
      'created_at': createdAt.toIso8601String(),
      if (userId != null) 'user_id': userId,
      if (businessProfileId != null) 'business_profile_id': businessProfileId,
    };
  }
}
