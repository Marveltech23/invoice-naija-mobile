import 'dart:convert';

class InvoiceItem {
  String description;
  int quantity;
  double unitPrice;

  InvoiceItem({
    required this.description,
    required this.quantity,
    required this.unitPrice,
  });

  double get total => quantity * unitPrice;

  Map<String, dynamic> toMap() {
    return {
      'description': description,
      'quantity': quantity,
      'unit_price': unitPrice,
      'total': total,
    };
  }

  factory InvoiceItem.fromMap(Map<String, dynamic> map) {
    return InvoiceItem(
      description: map['description'] ?? map['name'] ?? '',
      quantity: (map['quantity'] is num) ? (map['quantity'] as num).toInt() : 1,
      unitPrice: (map['unit_price'] ?? map['unitPrice'] ?? map['price'] ?? 0.0).toDouble(),
    );
  }
}

class Invoice {
  final String id;
  final String invoiceNumber;
  final String customerName;
  final String? customerPhone;
  final String? customerAddress;
  final List<InvoiceItem> items;
  final double subTotal;
  final bool vatEnabled;
  final double vatAmount;
  final double totalAmount;
  final String status;
  final DateTime? dueDate;
  final DateTime createdAt;
  final String? bankName;
  final String? accountNumber;
  final String? accountName;
  final String? notes;
  final int editCount;
  final String? userId;
  final String? businessProfileId;

  Invoice({
    required this.id,
    required this.invoiceNumber,
    required this.customerName,
    this.customerPhone,
    this.customerAddress,
    required this.items,
    required this.subTotal,
    required this.vatEnabled,
    required this.vatAmount,
    required this.totalAmount,
    required this.status,
    this.dueDate,
    required this.createdAt,
    this.bankName,
    this.accountNumber,
    this.accountName,
    this.notes,
    this.editCount = 0,
    this.userId,
    this.businessProfileId,
  });

  bool get isPaid => status.toLowerCase() == 'paid';
  bool get isPending => status.toLowerCase() == 'pending';
  bool get isOverdue => status.toLowerCase() == 'overdue' || (dueDate != null && dueDate!.isBefore(DateTime.now()) && !isPaid);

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

    return Invoice(
      id: map['id']?.toString() ?? '',
      invoiceNumber: map['invoice_number'] ?? 'INV-001',
      customerName: map['customer_name'] ?? 'Customer',
      customerPhone: map['customer_phone'],
      customerAddress: map['customer_address'],
      items: parsedItems,
      subTotal: sub,
      vatEnabled: vatOn,
      vatAmount: vatAmt,
      totalAmount: total,
      status: map['status'] ?? 'pending',
      dueDate: due,
      createdAt: created,
      bankName: map['bank_name'],
      accountNumber: map['account_number'],
      accountName: map['account_name'],
      notes: map['notes'],
      editCount: (map['edit_count'] is num) ? (map['edit_count'] as num).toInt() : 0,
      userId: map['user_id'],
      businessProfileId: map['business_profile_id'],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'invoice_number': invoiceNumber,
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'customer_address': customerAddress,
      'items': jsonEncode(items.map((i) => i.toMap()).toList()),
      'sub_total': subTotal,
      'vat_enabled': vatEnabled,
      'total': totalAmount,
      'status': status,
      'due_date': dueDate?.toIso8601String(),
      'created_at': createdAt.toIso8601String(),
      'bank_name': bankName,
      'account_number': accountNumber,
      'account_name': accountName,
      'notes': notes,
      'edit_count': editCount,
      if (userId != null) 'user_id': userId,
      if (businessProfileId != null) 'business_profile_id': businessProfileId,
    };
  }
}
