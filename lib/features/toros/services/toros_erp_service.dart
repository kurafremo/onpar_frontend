import '../../../core/network/dio_client.dart';

/// Toros Tamirhane & Çift Kasa Virman ERP Servisi (Faz 3, Faz 4, Faz 5 & Faz 5.5)
class TorosErpService {
  /// 1. Yeni İş Emri Açma (Araç Kabul - Faz 5.5 Bağımsız CRM & Opsiyonel Müşteri)
  Future<Map<String, dynamic>> createWorkOrder({
    int? torosCustomerId,
    int? customerId,
    String? newCustomerName,
    String? newCustomerPhone,
    String? guestCustomerName,
    String? guestCustomerPhone,
    required String vehiclePlate,
    String? complaints,
    int? mileageIn,
    int? assignedMechanicId,
    String? serviceType,
    String priority = 'NORMAL',
    String? fuelLevel,
    String? deliveredByName,
    String? deliveredByPhone,
    DateTime? estimatedDeliveryAt,
    String? vehicleBrand,
    String? vehicleModel,
    int? vehicleYear,
    String? vehicleVin,
    String? vehicleFuelType,
  }) async {
    final estIso = estimatedDeliveryAt?.toUtc().toIso8601String();
    final response = await dioClient.post(
      '/api/toros/work-orders',
      data: {
        'plate': vehiclePlate,
        'vehicle_plate': vehiclePlate,
        'plate_number': vehiclePlate,
        'toros_customer_id': ?torosCustomerId,
        'customer_id': ?customerId,
        'new_customer_name': ?newCustomerName,
        'new_customer_phone': ?newCustomerPhone,
        'guest_customer_name': ?guestCustomerName,
        'guest_customer_phone': ?guestCustomerPhone,
        'complaints': ?complaints,
        'complaint': ?complaints,
        'mileage_in': ?mileageIn,
        'assigned_mechanic_id': ?assignedMechanicId,
        'service_type': ?serviceType,
        'priority': priority,
        'fuel_level': ?fuelLevel,
        'delivered_by_name': ?deliveredByName,
        'delivered_by_phone': ?deliveredByPhone,
        'estimated_delivery_at': ?estIso,
        'vehicle_brand': ?vehicleBrand,
        'vehicle_model': ?vehicleModel,
        'vehicle_year': ?vehicleYear,
        'vehicle_vin': ?vehicleVin,
        'vehicle_fuel_type': ?vehicleFuelType,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// 2. İş Emri Durumu Güncelleme
  Future<Map<String, dynamic>> updateWorkOrderStatus({
    required int workOrderId,
    required String status,
    String? diagnosis,
    double? discountAmount,
    String? priority,
  }) async {
    final response = await dioClient.put(
      '/api/toros/work-orders/$workOrderId/status',
      data: {
        'status': status,
        'diagnosis': ?diagnosis,
        'discount_amount': ?discountAmount,
        'priority': ?priority,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// 3. İş Emrine Parça (PART) veya İşçilik (LABOR) Ekleme
  Future<Map<String, dynamic>> addPartOrLaborToWorkOrder({
    required int workOrderId,
    required String itemType,
    int? sparePartId,
    required String description,
    required double quantity,
    required double unitPrice,
  }) async {
    final response = await dioClient.post(
      '/api/toros/work-orders/$workOrderId/items',
      data: {
        'item_type': itemType,
        'spare_part_id': ?sparePartId,
        'product_id': ?sparePartId,
        'description': description,
        'quantity': quantity,
        'unit_price': unitPrice,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  /// 4. Çapraz Tahsilat (Virman)
  Future<Map<String, dynamic>> collectCrossCompanyPayment({
    required int customerId,
    required double amount,
    String paymentMethod = 'Nakit',
    int? workOrderId,
    String? description,
  }) async {
    final response = await dioClient.post(
      '/api/toros/cross-company-payment',
      data: {
        'customer_id': customerId,
        'amount': amount,
        'payment_method': paymentMethod,
        'work_order_id': ?workOrderId,
        'description':
            description ?? 'Toros kasasından On-Par cari borç tahsilatı',
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }
}
