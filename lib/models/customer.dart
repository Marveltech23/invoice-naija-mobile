class Customer {
  final String id;
  final String? businessProfileId;
  final String? userId;
  final String? createdBy;
  final String name;
  final String? phone;
  final String? email;
  final String? address;
  final String? companyName;
  final String? notes;
  final DateTime createdAt;

  Customer({
    required this.id,
    this.businessProfileId,
    this.userId,
    this.createdBy,
    required this.name,
    this.phone,
    this.email,
    this.address,
    this.companyName,
    this.notes,
    required this.createdAt,
  });

  factory Customer.fromMap(Map<String, dynamic> map) {
    return Customer(
      id: map['id']?.toString() ?? '',
      businessProfileId: map['business_profile_id']?.toString(),
      userId: map['user_id']?.toString(),
      createdBy: map['created_by']?.toString(),
      name: map['name']?.toString() ?? 'Unnamed Customer',
      phone: map['phone']?.toString(),
      email: map['email']?.toString(),
      address: map['address']?.toString(),
      companyName: map['company_name']?.toString(),
      notes: map['notes']?.toString(),
      createdAt: map['created_at'] != null
          ? DateTime.tryParse(map['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'business_profile_id': businessProfileId,
      'user_id': userId,
      if (createdBy != null) 'created_by': createdBy,
      'name': name,
      'phone': phone,
      'email': email,
      'address': address,
      'company_name': companyName,
      'notes': notes,
      'created_at': createdAt.toIso8601String(),
    };
  }
}
