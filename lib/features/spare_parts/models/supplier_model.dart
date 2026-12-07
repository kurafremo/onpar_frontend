class Supplier {
  final String? id;
  final String name;
  final String? contactInfo;
  final String? b2bWebsite;
  final String? contactPerson;
  final String? phone;
  final String? email;
  final String? address;
  final String? taxNumber;
  final String? taxOffice;
  final String? iban;
  final String? bankName;
  final double balance; // Tedarikçiye olan toplam borcumuz (Cari Bakiye)
  final String? notes;
  final bool isDeleted;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  Supplier({
    this.id,
    required this.name,
    this.contactInfo,
    this.b2bWebsite,
    this.contactPerson,
    this.phone,
    this.email,
    this.address,
    this.taxNumber,
    this.taxOffice,
    this.iban,
    this.bankName,
    this.balance = 0.0,
    this.notes,
    this.isDeleted = false,
    this.createdAt,
    this.updatedAt,
  });

  factory Supplier.fromJson(Map<String, dynamic> json) {
    final rawName = (json['name'] ?? json['company_name'] ?? json['supplier_name'])?.toString().trim();
    final rawDeleted = json['is_deleted'] ?? json['deleted'];
    final rawBalance = json['balance'] ?? json['current_balance'] ?? 0.0;

    final rawPerson = (json['contact_person'] ?? json['contactPerson'])?.toString().trim();
    final rawPhone = (json['phone'] ?? json['phone_number'])?.toString().trim();
    final rawContactInfo = (json['contact_info'] ?? json['contactInfo'])?.toString().trim() ??
        ((rawPerson != null || rawPhone != null) ? [rawPerson, rawPhone].where((e) => e != null && e.isNotEmpty).join(' - ') : null);

    return Supplier(
      id: json['id']?.toString(),
      name: (rawName != null && rawName.isNotEmpty) ? rawName : 'Belirtilmemiş Tedarikçi',
      contactInfo: rawContactInfo,
      b2bWebsite: (json['b2b_website'] ?? json['b2bWebsite'] ?? json['website'])?.toString().trim(),
      contactPerson: rawPerson,
      phone: rawPhone,
      email: (json['email'] ?? json['mail'])?.toString().trim(),
      address: (json['address'] ?? json['location'])?.toString().trim(),
      taxNumber: (json['tax_number'] ?? json['taxNumber'] ?? json['vkn'])?.toString().trim(),
      taxOffice: (json['tax_office'] ?? json['taxOffice'])?.toString().trim(),
      iban: (json['iban'] ?? json['iban_no'])?.toString().trim(),
      bankName: (json['bank_name'] ?? json['bankName'])?.toString().trim(),
      balance: (rawBalance is num) ? rawBalance.toDouble() : (double.tryParse(rawBalance.toString()) ?? 0.0),
      notes: (json['note'] ?? json['notes'] ?? json['description'])?.toString().trim(),
      isDeleted: rawDeleted == true || rawDeleted == 1 || rawDeleted == 'true' || rawDeleted == '1',
      createdAt: _parseDate(json['created_at'] ?? json['createdAt']),
      updatedAt: _parseDate(json['updated_at'] ?? json['updatedAt']),
    );
  }

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is int) {
      if (value > 100000000000) {
        return DateTime.fromMillisecondsSinceEpoch(value);
      }
      return DateTime.fromMillisecondsSinceEpoch(value * 1000);
    }
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  Map<String, dynamic> toJson() {
    return {
      if (id != null) 'id': int.tryParse(id!) ?? id,
      'name': name,
      if (contactInfo != null && contactInfo!.isNotEmpty) 'contact_info': contactInfo,
      if (b2bWebsite != null && b2bWebsite!.isNotEmpty) 'b2b_website': b2bWebsite,
      if (contactPerson != null && contactPerson!.isNotEmpty) 'contact_person': contactPerson,
      if (phone != null && phone!.isNotEmpty) 'phone': phone,
      if (email != null && email!.isNotEmpty) 'email': email,
      if (address != null && address!.isNotEmpty) 'address': address,
      if (taxNumber != null && taxNumber!.isNotEmpty) 'tax_number': taxNumber,
      if (taxOffice != null && taxOffice!.isNotEmpty) 'tax_office': taxOffice,
      if (iban != null && iban!.isNotEmpty) 'iban': iban,
      if (bankName != null && bankName!.isNotEmpty) 'bank_name': bankName,
      'balance': balance,
      if (notes != null && notes!.isNotEmpty) 'notes': notes,
      if (notes != null && notes!.isNotEmpty) 'note': notes,
      'is_deleted': isDeleted,
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
      if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
    };
  }

  Supplier copyWith({
    String? id,
    String? name,
    String? contactInfo,
    String? b2bWebsite,
    String? contactPerson,
    String? phone,
    String? email,
    String? address,
    String? taxNumber,
    String? taxOffice,
    String? iban,
    String? bankName,
    double? balance,
    String? notes,
    bool? isDeleted,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Supplier(
      id: id ?? this.id,
      name: name ?? this.name,
      contactInfo: contactInfo ?? this.contactInfo,
      b2bWebsite: b2bWebsite ?? this.b2bWebsite,
      contactPerson: contactPerson ?? this.contactPerson,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      address: address ?? this.address,
      taxNumber: taxNumber ?? this.taxNumber,
      taxOffice: taxOffice ?? this.taxOffice,
      iban: iban ?? this.iban,
      bankName: bankName ?? this.bankName,
      balance: balance ?? this.balance,
      notes: notes ?? this.notes,
      isDeleted: isDeleted ?? this.isDeleted,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
