import 'vehicle_model.dart';
import 'work_order_model.dart';

/// Faz 5.5: OnPar'dan Tamamen Bağımsız Toros Müşterisi (toros_customers)
class ServiceCustomer {
  final int id;
  final String fullName;
  final String? phone;
  final String? secondaryPhone;
  final String? email;
  final String customerType; // 'INDIVIDUAL' | 'COMPANY'
  final String? companyName;
  final String? taxNumber;
  final String? taxOffice;
  final String? address;
  final double balance;
  final String? notes;
  final int? linkedOnparCustomerId;
  final String? linkedOnparCustomerName;
  final double linkedOnparBalance;
  final int vehicleCount;
  final int workOrderCount;
  final List<String> plates;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  ServiceCustomer({
    required this.id,
    required this.fullName,
    this.phone,
    this.secondaryPhone,
    this.email,
    this.customerType = 'INDIVIDUAL',
    this.companyName,
    this.taxNumber,
    this.taxOffice,
    this.address,
    this.balance = 0.0,
    this.notes,
    this.linkedOnparCustomerId,
    this.linkedOnparCustomerName,
    this.linkedOnparBalance = 0.0,
    this.vehicleCount = 0,
    this.workOrderCount = 0,
    this.plates = const [],
    this.createdAt,
    this.updatedAt,
  });

  bool get isCorporate {
    final t = customerType.toUpperCase();
    return t == 'COMPANY' || t == 'CORPORATE';
  }

  String get displayTitle =>
      companyName != null && companyName!.isNotEmpty && companyName != fullName
          ? '$fullName ($companyName)'
          : fullName;

  factory ServiceCustomer.fromJson(Map<String, dynamic> json) {
    final rawPlates = json['plates'] as List<dynamic>? ?? [];
    return ServiceCustomer(
      id: json['id'] as int? ?? 0,
      fullName: json['full_name']?.toString() ?? '',
      phone: json['phone']?.toString(),
      secondaryPhone: json['secondary_phone']?.toString(),
      email: json['email']?.toString(),
      customerType: json['customer_type']?.toString() ?? 'INDIVIDUAL',
      companyName: json['company_name']?.toString(),
      taxNumber: json['tax_number']?.toString(),
      taxOffice: json['tax_office']?.toString(),
      address: json['address']?.toString(),
      balance: (json['balance'] as num?)?.toDouble() ?? 0.0,
      notes: json['notes']?.toString(),
      linkedOnparCustomerId: json['linked_onpar_customer_id'] as int?,
      linkedOnparCustomerName: json['linked_onpar_customer_name']?.toString(),
      linkedOnparBalance:
          (json['linked_onpar_balance'] as num?)?.toDouble() ?? 0.0,
      vehicleCount: json['vehicle_count'] as int? ?? 0,
      workOrderCount: json['work_order_count'] as int? ?? 0,
      plates: rawPlates.map((e) => e.toString()).toList(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
    );
  }
}

class ServiceCustomerTransaction {
  final int id;
  final int serviceCustomerId;
  final int? workOrderId;
  final String? workOrderNumber;
  final String transactionType; // TAHSILAT, BORCLANDIRMA, IADE
  final double amount;
  final String paymentMethod;
  final String targetRegister;
  final String? description;
  final DateTime? createdAt;

  ServiceCustomerTransaction({
    required this.id,
    required this.serviceCustomerId,
    this.workOrderId,
    this.workOrderNumber,
    required this.transactionType,
    required this.amount,
    this.paymentMethod = 'Nakit',
    this.targetRegister = 'TOROS_KASA',
    this.description,
    this.createdAt,
  });

  bool get isOnparKasa => targetRegister.toUpperCase() == 'ONPAR_KASA';

  factory ServiceCustomerTransaction.fromJson(Map<String, dynamic> json) {
    return ServiceCustomerTransaction(
      id: json['id'] as int? ?? 0,
      serviceCustomerId: (json['toros_customer_id'] as int?) ??
          (json['service_customer_id'] as int?) ??
          0,
      workOrderId: json['work_order_id'] as int?,
      workOrderNumber: json['work_order_number']?.toString(),
      transactionType: json['transaction_type']?.toString() ?? 'TAHSILAT',
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
      paymentMethod: json['payment_method']?.toString() ?? 'Nakit',
      targetRegister: json['target_register']?.toString() ?? 'TOROS_KASA',
      description: json['description']?.toString(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
    );
  }
}

class ServiceCustomerDetail {
  final ServiceCustomer customer;
  final List<Vehicle> vehicles;
  final List<WorkOrder> workOrders;
  final List<ServiceCustomerTransaction> transactions;

  ServiceCustomerDetail({
    required this.customer,
    this.vehicles = const [],
    this.workOrders = const [],
    this.transactions = const [],
  });

  factory ServiceCustomerDetail.fromJson(Map<String, dynamic> json) {
    final rawVehicles = json['vehicles'] as List<dynamic>? ?? [];
    final rawOrders = json['work_orders'] as List<dynamic>? ?? [];
    final rawTxs = json['transactions'] as List<dynamic>? ?? [];
    return ServiceCustomerDetail(
      customer: ServiceCustomer.fromJson(json),
      vehicles: rawVehicles
          .map((e) => Vehicle.fromJson(e as Map<String, dynamic>))
          .toList(),
      workOrders: rawOrders
          .map((e) => WorkOrder.fromJson(e as Map<String, dynamic>))
          .toList(),
      transactions: rawTxs
          .map((e) =>
              ServiceCustomerTransaction.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class TorosMechanic {
  final int id;
  final String username;
  final String role;

  TorosMechanic({
    required this.id,
    required this.username,
    required this.role,
  });

  factory TorosMechanic.fromJson(Map<String, dynamic> json) {
    return TorosMechanic(
      id: json['id'] as int? ?? 0,
      username: json['username']?.toString() ?? '',
      role: json['role']?.toString() ?? 'mechanic',
    );
  }
}
