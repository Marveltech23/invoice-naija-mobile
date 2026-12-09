import 'dart:convert';
import '../core/constants.dart';

class InvoiceItem {
  String? id;
  String description;
  int quantity;
  double unitPrice;
  double? costPrice; // Owner's internal expense / cost per unit (hidden from customer)

  InvoiceItem({
    this.id,
    required this.description,
    required this.quantity,
    required this.unitPrice,
    this.costPrice,
  });

  double get total => quantity * unitPrice;
  double get unitCost => costPrice ?? 0.0;
  double get totalCost => quantity * unitCost;
  double get profit => total - totalCost;
  double get profitMarginPercent => total > 0 ? (profit / total) * 100 : 0.0;

  /// Full serialization (used for local cache & internal models).
  Map<String, dynamic> toMap() {
    return {
      if (id != null && id!.isNotEmpty) 'id': id,
      'description': description,
      'quantity': quantity,
      'unit_price': unitPrice,
      'total': total,
      if (costPrice != null && costPrice! > 0) 'cost_price': costPrice,
    };
  }

  /// Client-safe serialization for public `invoices.items` JSON (never exposes private unit cost).
  Map<String, dynamic> toPublicMap() {
    return {
      if (id != null && id!.isNotEmpty) 'id': id,
      'description': description,
      'quantity': quantity,
      'unit_price': unitPrice,
      'total': total,
    };
  }

  static double? _parseNullableDouble(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw.toString());
  }

  factory InvoiceItem.fromMap(Map<String, dynamic> map) {
    final rawQty = map['quantity'];
    final qty = rawQty is num
        ? rawQty.toInt()
        : (int.tryParse(rawQty?.toString() ?? '') ?? 1);
    final rawPrice = map['unit_price'] ?? map['unitPrice'] ?? map['price'] ?? 0.0;
    final price = rawPrice is num
        ? rawPrice.toDouble()
        : (double.tryParse(rawPrice.toString()) ?? 0.0);
    final parsedCost = _parseNullableDouble(
      map['cost_price'] ??
          map['unit_cost'] ??
          map['unitCost'] ??
          map['costPrice'] ??
          map['cost'],
    );
    return InvoiceItem(
      id: (map['id'] ?? map['item_id'] ?? map['itemId'])?.toString(),
      description: map['description'] ?? map['name'] ?? '',
      quantity: qty > 0 ? qty : 1,
      unitPrice: price,
      costPrice: (parsedCost != null && parsedCost > 0) ? parsedCost : null,
    );
  }
}

class Invoice {
  final String id;
  final String invoiceNumber;
  final String customerName;
  final String? customerId;
  final String? customerPhone;
  final String? customerAddress;
  final List<InvoiceItem> items;
  final double subTotal;
  final bool vatEnabled;
  final double vatAmount;
  final double totalAmount;
  final double amountPaid;
  final double balanceDue;
  final String currency;
  final String status;
  final DateTime? dueDate;
  final DateTime createdAt;
  final String? bankName;
  final String? accountNumber;
  final String? accountName;
  final String? businessNameSnapshot;
  final String? businessLogoUrl;
  final String? businessSignatureUrl;
  final String? brandColorSnapshot;
  final String? paymentInstructionsSnapshot;
  final bool? showBankAccount;
  final bool? enableSignatureSnapshot;
  final String? notes;
  final int editCount;
  final String? userId;
  final String? createdBy;
  final String? createdByNameSnapshot;
  final String? businessProfileId;

  Invoice({
    required this.id,
    required this.invoiceNumber,
    required this.customerName,
    this.customerId,
    this.customerPhone,
    this.customerAddress,
    required this.items,
    required this.subTotal,
    required this.vatEnabled,
    required this.vatAmount,
    required this.totalAmount,
    this.amountPaid = 0.0,
    this.balanceDue = 0.0,
    this.currency = 'NGN',
    required this.status,
    this.dueDate,
    required this.createdAt,
    this.bankName,
    this.accountNumber,
    this.accountName,
    this.businessNameSnapshot,
    this.businessLogoUrl,
    this.businessSignatureUrl,
    this.brandColorSnapshot,
    this.paymentInstructionsSnapshot,
    this.showBankAccount,
    this.enableSignatureSnapshot,
    this.notes,
    this.editCount = 0,
    this.userId,
    this.createdBy,
    this.createdByNameSnapshot,
    this.businessProfileId,
  });

  bool get isPaid => status.toLowerCase() == 'paid';
  bool get isCancelled => status.toLowerCase() == 'cancelled';
  bool get isWrittenOff => status.toLowerCase() == 'written_off';
  bool get isClosedUnpaid => isCancelled || isWrittenOff;
  bool get isPending => status.toLowerCase() == 'pending';
  bool get isOpenUnpaid => !isPaid && !isClosedUnpaid && status.toLowerCase() != 'draft';
  bool get isOverdue =>
      isOpenUnpaid &&
      (status.toLowerCase() == 'overdue' ||
          (dueDate != null && dueDate!.isBefore(DateTime.now())));

  // Financial analysis helpers
  String get currencySymbol => AppConstants.getCurrencySymbol(currency);
  String formatAmount(num amount) => AppConstants.formatCurrency(amount, currency: currency);

  double get totalCost => items.fold(0.0, (acc, item) => acc + item.totalCost);
  double get totalProfit =>
      (totalAmount - (vatEnabled ? vatAmount : 0.0)) - totalCost;
  bool get hasCostData => items.any((item) => (item.costPrice ?? 0) > 0);

  factory Invoice.fromMap(Map<String, dynamic> map) {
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
    }

    DateTime created = DateTime.now();
    if (map['created_at'] != null) {
      created = DateTime.tryParse(map['created_at'].toString()) ?? DateTime.now();
    }

    DateTime? due;
    if (map['due_date'] != null) {
      due = DateTime.tryParse(map['due_date'].toString());
    }

    final sub = (map['sub_total'] is num)
        ? (map['sub_total'] as num).toDouble()
        : (map['subtotal'] is num)
            ? (map['subtotal'] as num).toDouble()
            : 0.0;
    final vatOn = map['vat_enabled'] == true || map['vat_enabled'] == 1;
    final vatAmt = (map['vat_amount'] is num)
        ? (map['vat_amount'] as num).toDouble()
        : (vatOn ? (sub * 0.075) : 0.0);
    final total = (map['total'] is num)
        ? (map['total'] as num).toDouble()
        : (map['total_amount'] is num)
            ? (map['total_amount'] as num).toDouble()
            : (sub + vatAmt);

    final paid = (map['amount_paid'] is num) ? (map['amount_paid'] as num).toDouble() : 0.0;
    final dueBalance = (map['balance_due'] is num) ? (map['balance_due'] as num).toDouble() : (total - paid);

    return Invoice(
      id: map['id']?.toString() ?? '',
      invoiceNumber: map['invoice_number'] ?? 'INV-001',
      customerName: map['customer_name'] ?? 'Customer',
      customerId: map['customer_id']?.toString(),
      customerPhone: map['customer_phone']?.toString(),
      customerAddress: map['customer_address']?.toString(),
      items: parsedItems,
      subTotal: sub,
      vatEnabled: vatOn,
      vatAmount: vatAmt,
      totalAmount: total,
      amountPaid: paid,
      balanceDue: dueBalance,
      currency: map['currency']?.toString().toUpperCase() ?? 'NGN',
      status: map['status'] ?? 'pending',
      dueDate: due,
      createdAt: created,
      bankName: map['bank_name_snapshot'] ?? map['bank_name'],
      accountNumber: map['account_number_snapshot'] ?? map['account_number'],
      accountName: map['account_name_snapshot'] ?? map['account_name'],
      businessNameSnapshot: map['business_name_snapshot'] ?? map['business_name'],
      businessLogoUrl: map['business_logo_url_snapshot'] ?? map['logo_url'],
      businessSignatureUrl: (map['business_signature_url_snapshot'] ?? map['signature_url'])?.toString(),
      brandColorSnapshot: map['brand_color_snapshot']?.toString(),
      paymentInstructionsSnapshot: map['payment_instructions_snapshot']?.toString(),
      showBankAccount: map['show_bank_account'] != null ? (map['show_bank_account'] == true) : null,
      enableSignatureSnapshot: map['enable_signature_snapshot'] != null ? (map['enable_signature_snapshot'] == true) : null,
      notes: map['notes'],
      editCount: (map['edit_count'] is num) ? (map['edit_count'] as num).toInt() : 0,
      userId: map['user_id']?.toString(),
      createdBy: map['created_by']?.toString(),
      createdByNameSnapshot: map['created_by_name_snapshot']?.toString(),
      businessProfileId: map['business_profile_id']?.toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'invoice_number': invoiceNumber,
      'customer_name': customerName,
      if (customerId != null) 'customer_id': customerId,
      'customer_phone': customerPhone,
      'customer_address': customerAddress,
      'items': jsonEncode(items.map((i) => i.toMap()).toList()),
      'sub_total': subTotal,
      'vat_enabled': vatEnabled,
      'vat_amount': vatAmount,
      'total': totalAmount,
      'amount_paid': amountPaid,
      'balance_due': balanceDue,
      'currency': currency,
      'status': status,
      'due_date': dueDate?.toIso8601String().split('T').first,
      'created_at': createdAt.toIso8601String(),
      'bank_name_snapshot': bankName,
      'account_number_snapshot': accountNumber,
      'account_name_snapshot': accountName,
      if (businessNameSnapshot != null) 'business_name_snapshot': businessNameSnapshot,
      if (businessLogoUrl != null) 'business_logo_url_snapshot': businessLogoUrl,
      if (businessSignatureUrl != null) 'business_signature_url_snapshot': businessSignatureUrl,
      if (brandColorSnapshot != null) 'brand_color_snapshot': brandColorSnapshot,
      if (paymentInstructionsSnapshot != null) 'payment_instructions_snapshot': paymentInstructionsSnapshot,
      if (showBankAccount != null) 'show_bank_account': showBankAccount,
      if (enableSignatureSnapshot != null) 'enable_signature_snapshot': enableSignatureSnapshot,
      'notes': notes,
      'edit_count': editCount,
      if (userId != null) 'user_id': userId,
      if (createdBy != null) 'created_by': createdBy,
      if (createdByNameSnapshot != null) 'created_by_name_snapshot': createdByNameSnapshot,
      if (businessProfileId != null) 'business_profile_id': businessProfileId,
    };
  }
}
