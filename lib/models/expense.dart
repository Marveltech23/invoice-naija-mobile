class Expense {
  final String id;
  final String? businessProfileId;
  final String? createdBy;
  final String category;
  final String description;
  final double amount;
  final String currency;
  final DateTime expenseDate;
  final String paymentMethod;
  final String? vendorName;
  final DateTime createdAt;

  Expense({
    required this.id,
    this.businessProfileId,
    this.createdBy,
    required this.category,
    required this.description,
    required this.amount,
    this.currency = 'NGN',
    required this.expenseDate,
    required this.paymentMethod,
    this.vendorName,
    required this.createdAt,
  });

  factory Expense.fromMap(Map<String, dynamic> map) {
    return Expense(
      id: map['id']?.toString() ?? '',
      businessProfileId: map['business_profile_id']?.toString(),
      createdBy: map['created_by']?.toString(),
      category: map['category']?.toString() ?? 'other',
      description: map['description']?.toString() ?? '',
      amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      currency: map['currency']?.toString() ?? 'NGN',
      expenseDate: map['expense_date'] != null
          ? DateTime.tryParse(map['expense_date'].toString()) ?? DateTime.now()
          : DateTime.now(),
      paymentMethod: map['payment_method']?.toString() ?? 'bank_transfer',
      vendorName: map['vendor_name']?.toString(),
      createdAt: map['created_at'] != null
          ? DateTime.tryParse(map['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'business_profile_id': businessProfileId,
      if (createdBy != null) 'created_by': createdBy,
      'category': category,
      'description': description,
      'amount': amount,
      'currency': currency,
      'expense_date': expenseDate.toIso8601String().split('T').first,
      'payment_method': paymentMethod,
      'vendor_name': vendorName,
      'created_at': createdAt.toIso8601String(),
    };
  }

  static String getCategoryLabel(String cat) {
    switch (cat.toLowerCase()) {
      case 'rent':
        return 'Rent & Workspace';
      case 'utilities':
        return 'Utilities & Power';
      case 'supplies':
        return 'Office Supplies';
      case 'salaries':
        return 'Salaries & Wages';
      case 'marketing':
        return 'Marketing & Ads';
      case 'logistics':
        return 'Logistics & Delivery';
      case 'maintenance':
        return 'Repairs & Maintenance';
      case 'software':
        return 'Software & Subscriptions';
      case 'tax':
        return 'Taxes & Government Fees';
      case 'direct_cogs':
        return 'Direct Cost of Goods (COGS)';
      default:
        return 'Other Operating Expenses';
    }
  }
}
