// lib/features/spare_parts/models/supplier_transaction_model.dart

/// Tedarikçi Cari Hesap Hareketi (Tediye / Mal Alımı / İade)
class SupplierTransactionHistory {
  final int? id;
  final String type; // 'TRANSACTION'
  final String transactionType; // 'ODEME', 'MAL_ALIMI', 'IADE', 'DEVIR'
  final double amount;
  final String? paymentMethod; // 'Nakit', 'Havale/EFT', 'Kredi Kartı', 'Çek/Senet'
  final String? documentNo; // Fatura No / İrsaliye No / Dekont No
  final String? description;
  final DateTime date;

  SupplierTransactionHistory({
    this.id,
    this.type = 'TRANSACTION',
    required this.transactionType,
    required this.amount,
    this.paymentMethod,
    this.documentNo,
    this.description,
    required this.date,
  });

  factory SupplierTransactionHistory.fromJson(Map<String, dynamic> json) {
    DateTime parsedDate;
    final rawDate = json['date'] ?? json['created_at'];
    if (rawDate is DateTime) {
      parsedDate = rawDate;
    } else if (rawDate != null) {
      parsedDate = DateTime.tryParse(rawDate.toString()) ?? DateTime.now();
    } else {
      parsedDate = DateTime.now();
    }

    final rawAmount = json['amount'] ?? 0.0;
    final double amount = (rawAmount is num)
        ? rawAmount.toDouble()
        : (double.tryParse(rawAmount.toString()) ?? 0.0);

    return SupplierTransactionHistory(
      id: json['id'] is int ? json['id'] : int.tryParse(json['id']?.toString() ?? ''),
      type: json['type']?.toString() ?? 'TRANSACTION',
      transactionType: json['transaction_type']?.toString() ?? 'ODEME',
      amount: amount,
      paymentMethod: json['payment_method']?.toString(),
      documentNo: json['document_no']?.toString(),
      description: json['description']?.toString(),
      date: parsedDate,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (id != null) 'id': id,
      'type': type,
      'transaction_type': transactionType,
      'amount': amount,
      if (paymentMethod != null) 'payment_method': paymentMethod,
      if (documentNo != null) 'document_no': documentNo,
      if (description != null) 'description': description,
      'date': date.toIso8601String(),
    };
  }
}

/// Tedarikçi Cari Ekstre ve Finansal Hesap Özeti
class SupplierHistorySummary {
  final int? supplierId;
  final String supplierName;
  final double currentBalance;
  final String? iban;
  final String? bankName;
  final String? phone;
  final List<SupplierTransactionHistory> history;

  SupplierHistorySummary({
    this.supplierId,
    required this.supplierName,
    required this.currentBalance,
    this.iban,
    this.bankName,
    this.phone,
    required this.history,
  });

  factory SupplierHistorySummary.fromJson(Map<String, dynamic> json) {
    final rawHistory = json['history'] as List<dynamic>? ?? [];
    final list = rawHistory
        .map((e) => SupplierTransactionHistory.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final rawBalance = json['current_balance'] ?? json['balance'] ?? 0.0;
    final double balance = (rawBalance is num)
        ? rawBalance.toDouble()
        : (double.tryParse(rawBalance.toString()) ?? 0.0);

    return SupplierHistorySummary(
      supplierId: json['supplier_id'] is int
          ? json['supplier_id']
          : int.tryParse(json['supplier_id']?.toString() ?? ''),
      supplierName: json['supplier_name']?.toString() ?? 'Bilinmeyen Tedarikçi',
      currentBalance: balance,
      iban: json['iban']?.toString(),
      bankName: json['bank_name']?.toString(),
      phone: json['phone']?.toString(),
      history: list,
    );
  }
}
