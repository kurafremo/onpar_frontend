import '../../../core/utils/turkish_text.dart';
import 'service_customer_model.dart';
import 'work_order_model.dart';

class VehicleWorkOrderBrief {
  final int id;
  final String orderNumber;
  final String status;
  final String priority;
  final String? serviceType;
  final String? complaints;
  final String? diagnosis;
  final int? mileageIn;
  final double grandTotal;
  final String paymentStatus;
  final DateTime? createdAt;
  final DateTime? closedAt;

  VehicleWorkOrderBrief({
    required this.id,
    required this.orderNumber,
    required this.status,
    this.priority = 'NORMAL',
    this.serviceType,
    this.complaints,
    this.diagnosis,
    this.mileageIn,
    this.grandTotal = 0.0,
    this.paymentStatus = 'UNPAID',
    this.createdAt,
    this.closedAt,
  });

  factory VehicleWorkOrderBrief.fromJson(Map<String, dynamic> json) {
    return VehicleWorkOrderBrief(
      id: json['id'] as int? ?? 0,
      orderNumber: json['order_number']?.toString() ?? '',
      status: json['status']?.toString() ?? 'CREATED',
      priority: json['priority']?.toString() ?? 'NORMAL',
      serviceType: json['service_type']?.toString(),
      complaints: json['complaints']?.toString(),
      diagnosis: json['diagnosis']?.toString(),
      mileageIn: json['mileage_in'] as int?,
      grandTotal: (json['grand_total'] as num?)?.toDouble() ?? 0.0,
      paymentStatus: json['payment_status']?.toString() ?? 'UNPAID',
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      closedAt: json['closed_at'] != null
          ? DateTime.tryParse(json['closed_at'].toString())
          : null,
    );
  }
}

/// Faz 5.5: Toros Bağımsız Araç Modeli (toros_vehicles)
class Vehicle {
  final int id;
  final String plateNumber;
  final String brand;
  final String model;
  final int? modelYear;
  final String? vinNumber;
  final String? engineCode;
  final String? fuelType;
  final String? color;
  final int mileage;
  final int? serviceCustomerId;
  final String? serviceCustomerName;
  final String? serviceCustomerPhone;
  final String? notes;
  final int workOrderCount;
  final DateTime? lastServiceDate;
  final List<VehicleWorkOrderBrief> recentWorkOrders;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  Vehicle({
    required this.id,
    required this.plateNumber,
    required this.brand,
    required this.model,
    this.modelYear,
    this.vinNumber,
    this.engineCode,
    this.fuelType,
    this.color,
    required this.mileage,
    this.serviceCustomerId,
    this.serviceCustomerName,
    this.serviceCustomerPhone,
    this.notes,
    this.workOrderCount = 0,
    this.lastServiceDate,
    this.recentWorkOrders = const [],
    this.createdAt,
    this.updatedAt,
  });

  String get plate => plateNumber;
  int? get year => modelYear;
  String? get vin => vinNumber;
  int get lastKm => mileage;
  int? get torosCustomerId => serviceCustomerId;

  String get ownerDisplayName => serviceCustomerName ?? 'Sahip Kaydı Yok';

  String get fullTitle =>
      '$brand $model${modelYear != null ? " ($modelYear)" : ""}';

  factory Vehicle.fromJson(Map<String, dynamic> json) {
    final rawRecent = json['recent_work_orders'] as List<dynamic>? ?? [];
    return Vehicle(
      id: json['id'] as int? ?? 0,
      plateNumber:
          (json['plate'] as String?) ?? (json['plate_number'] as String?) ?? '',
      brand: TurkishText.vehicleTitle(json['brand'] as String?),
      model: TurkishText.vehicleTitle(json['model'] as String?),
      modelYear: (json['year'] as int?) ?? (json['model_year'] as int?),
      vinNumber: (json['vin'] as String?) ?? (json['vin_number'] as String?),
      engineCode: json['engine_code'] as String?,
      fuelType: json['fuel_type'] as String?,
      color: json['color'] as String?,
      mileage: (json['last_km'] as int?) ?? (json['mileage'] as int?) ?? 0,
      serviceCustomerId: (json['toros_customer_id'] as int?) ??
          (json['service_customer_id'] as int?),
      serviceCustomerName: (json['toros_customer_name'] as String?) ??
          (json['service_customer_name'] as String?),
      serviceCustomerPhone: (json['toros_customer_phone'] as String?) ??
          (json['service_customer_phone'] as String?),
      notes: json['notes'] as String?,
      workOrderCount: json['work_order_count'] as int? ?? 0,
      lastServiceDate: json['last_service_date'] != null
          ? DateTime.tryParse(json['last_service_date'].toString())
          : null,
      recentWorkOrders: rawRecent
          .map((e) => VehicleWorkOrderBrief.fromJson(e as Map<String, dynamic>))
          .toList(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'plate': plateNumber,
      'brand': brand,
      'model': model,
      'year': ?modelYear,
      'vin': ?vinNumber,
      'engine_code': ?engineCode,
      'fuel_type': ?fuelType,
      'color': ?color,
      'last_km': mileage,
      'toros_customer_id': ?serviceCustomerId,
      'notes': ?notes,
    };
  }
}

/// GET /api/toros/vehicles/lookup/{plate} yanıt modeli
class VehicleLookupResult {
  final bool found;
  final String plate;
  final Vehicle? vehicle;
  final ServiceCustomer? torosCustomer;
  final VehicleWorkOrderBrief? lastWorkOrder;
  final int totalVisits;
  final int? lastKm;
  final DateTime? lastVisitAt;

  VehicleLookupResult({
    required this.found,
    required this.plate,
    this.vehicle,
    this.torosCustomer,
    this.lastWorkOrder,
    this.totalVisits = 0,
    this.lastKm,
    this.lastVisitAt,
  });

  factory VehicleLookupResult.fromJson(Map<String, dynamic> json) {
    return VehicleLookupResult(
      found: json['found'] as bool? ?? false,
      plate: json['plate']?.toString() ?? '',
      vehicle: json['vehicle'] is Map<String, dynamic>
          ? Vehicle.fromJson(json['vehicle'] as Map<String, dynamic>)
          : null,
      torosCustomer: json['toros_customer'] is Map<String, dynamic>
          ? ServiceCustomer.fromJson(
              json['toros_customer'] as Map<String, dynamic>,
            )
          : null,
      lastWorkOrder: json['last_work_order'] is Map<String, dynamic>
          ? VehicleWorkOrderBrief.fromJson(
              json['last_work_order'] as Map<String, dynamic>,
            )
          : null,
      totalVisits: json['total_visits'] as int? ?? 0,
      lastKm: json['last_km'] as int?,
      lastVisitAt: json['last_visit_at'] != null
          ? DateTime.tryParse(json['last_visit_at'].toString())
          : null,
    );
  }
}

/// Araç Plaka Servis Geçmişi / Karnesi (GET /api/toros/vehicles/{plate}/history)
class VehicleDetail {
  final Vehicle vehicle;
  final ServiceCustomer? serviceCustomer;
  final int totalVisits;
  final double totalSpent;
  final List<WorkOrder> workOrders;

  VehicleDetail({
    required this.vehicle,
    this.serviceCustomer,
    this.totalVisits = 0,
    this.totalSpent = 0.0,
    this.workOrders = const [],
  });

  factory VehicleDetail.fromJson(Map<String, dynamic> json) {
    final rawOrders = json['work_orders'] as List<dynamic>? ?? [];
    final vehicleJson = json['vehicle'] is Map<String, dynamic>
        ? json['vehicle'] as Map<String, dynamic>
        : json;
    final customerJson = (json['toros_customer'] as Map<String, dynamic>?) ??
        (json['service_customer'] as Map<String, dynamic>?);

    return VehicleDetail(
      vehicle: Vehicle.fromJson(vehicleJson),
      serviceCustomer:
          customerJson != null ? ServiceCustomer.fromJson(customerJson) : null,
      totalVisits: json['total_visits'] as int? ?? rawOrders.length,
      totalSpent: (json['total_spent'] as num?)?.toDouble() ?? 0.0,
      workOrders: rawOrders
          .map((e) => WorkOrder.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
