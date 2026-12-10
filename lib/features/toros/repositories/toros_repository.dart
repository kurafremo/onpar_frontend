import 'dart:typed_data';
import 'package:dio/dio.dart';
import '../../../core/network/dio_client.dart';
import '../models/service_customer_model.dart';
import '../models/vehicle_model.dart';
import '../models/work_order_model.dart';
import '../models/cross_shop_models.dart';

/// Toros Tamirhane & Bağımsız Servis CRM API Rota Sözleşmesi (Faz 5.5)
class TorosApiRoutes {
  static const String dashboard = '/api/toros/dashboard';
  static const String mechanics = '/api/toros/mechanics';

  // Bağımsız Toros Müşterileri (toros_customers)
  static const String serviceCustomers = '/api/toros/customers';
  static String serviceCustomerDetail(int id) => '/api/toros/customers/$id';
  static String serviceCustomerTransactions(int id) =>
      '/api/toros/customers/$id/transactions';

  // Toros Araçlar (toros_vehicles), Akıllı Plaka Lookup & Servis Geçmişi
  static const String vehicles = '/api/toros/vehicles';
  static String vehicleLookup(String plate) =>
      '/api/toros/vehicles/lookup/${Uri.encodeComponent(plate.trim())}';
  static String vehicleHistory(String plate) =>
      '/api/toros/vehicles/${Uri.encodeComponent(plate.trim())}/history';
  static String vehicleDetail(int id) => '/api/toros/vehicles/$id';
  static String vehicleByPlate(String plate) =>
      '/api/toros/vehicles/by-plate/${Uri.encodeComponent(plate.trim())}';

  // İş Emirleri & Tahsilat
  static const String workOrders = '/api/toros/work-orders';
  static String workOrderDetail(int id) => '/api/toros/work-orders/$id';
  static String workOrderStatus(int id) => '/api/toros/work-orders/$id/status';
  static String workOrderPayment(int id) =>
      '/api/toros/work-orders/$id/payment';
  static String workOrderItems(int workOrderId) =>
      '/api/toros/work-orders/$workOrderId/items';
  static String workOrderRemoveItem(int workOrderId, int itemId) =>
      '/api/toros/work-orders/$workOrderId/items/$itemId';
  static String workOrderInvoicePdf(int workOrderId) =>
      '/api/toros/work-orders/$workOrderId/pdf';

  // Çift Kasa & Intercompany Virman
  static const String torosKasa = '/api/toros/kasa';
  static const String crossCompanyPayment = '/api/toros/cross-company-payment';
  static const String intercompanyTransactions =
      '/api/toros/intercompany-transactions';
  static String settleIntercompany(int txId) =>
      '/api/toros/intercompany-transactions/$txId/settle';

  // OnPar <-> Toros plaka bazlı çapraz işlem
  static String activeByPlate(String plate) =>
      '/api/toros/active-by-plate/${Uri.encodeComponent(plate.trim())}';
  static const String activeWorkOrders = '/api/toros/active-work-orders';
  static String workOrderTransferParts(int workOrderId) =>
      '/api/toros/work-orders/$workOrderId/transfer-parts';
}

class TorosRepository {
  static String? _nonEmpty(String? v) {
    final t = v?.trim();
    return (t != null && t.isNotEmpty) ? t : null;
  }

  // ===========================================================================
  // 1. BAĞIMSIZ TOROS MÜŞTERİLERİ (toros_customers)
  // ===========================================================================

  Future<List<ServiceCustomer>> getServiceCustomers({
    String? query,
    String? customerType,
    bool onlyWithDebt = false,
  }) async {
    final qStr = _nonEmpty(query);
    final cType =
        (customerType != null && customerType != 'ALL') ? customerType : null;
    final response = await dioClient.get(
      TorosApiRoutes.serviceCustomers,
      queryParameters: {
        'q': ?qStr,
        'customer_type': ?cType,
        if (onlyWithDebt) 'only_with_debt': true,
      },
    );
    final data = response.data as List<dynamic>? ?? [];
    return data
        .map((e) => ServiceCustomer.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<ServiceCustomerDetail> getServiceCustomerDetail(int id) async {
    final response = await dioClient.get(
      TorosApiRoutes.serviceCustomerDetail(id),
    );
    return ServiceCustomerDetail.fromJson(
      response.data as Map<String, dynamic>,
    );
  }

  Future<ServiceCustomer> createServiceCustomer({
    required String fullName,
    String? phone,
    String? secondaryPhone,
    String? email,
    String customerType = 'INDIVIDUAL',
    String? companyName,
    String? taxNumber,
    String? taxOffice,
    String? address,
    String? notes,
    int? linkedOnparCustomerId,
  }) async {
    final response = await dioClient.post(
      TorosApiRoutes.serviceCustomers,
      data: {
        'full_name': fullName.trim(),
        'phone': ?_nonEmpty(phone),
        'secondary_phone': ?_nonEmpty(secondaryPhone),
        'email': ?_nonEmpty(email),
        'customer_type': customerType,
        'company_name': ?_nonEmpty(companyName),
        'tax_number': ?_nonEmpty(taxNumber),
        'tax_office': ?_nonEmpty(taxOffice),
        'address': ?_nonEmpty(address),
        'notes': ?_nonEmpty(notes),
        'linked_onpar_customer_id': ?linkedOnparCustomerId,
      },
    );
    return ServiceCustomer.fromJson(response.data as Map<String, dynamic>);
  }

  Future<ServiceCustomer> updateServiceCustomer(
    int id, {
    String? fullName,
    String? phone,
    String? secondaryPhone,
    String? email,
    String? customerType,
    String? companyName,
    String? taxNumber,
    String? taxOffice,
    String? address,
    String? notes,
    int? linkedOnparCustomerId,
    bool unlinkOnparCustomer = false,
  }) async {
    final response = await dioClient.put(
      TorosApiRoutes.serviceCustomerDetail(id),
      data: {
        'full_name': ?fullName?.trim(),
        'phone': ?phone?.trim(),
        'secondary_phone': ?secondaryPhone?.trim(),
        'email': ?email?.trim(),
        'customer_type': ?customerType,
        'company_name': ?companyName?.trim(),
        'tax_number': ?taxNumber?.trim(),
        'tax_office': ?taxOffice?.trim(),
        'address': ?address?.trim(),
        'notes': ?notes?.trim(),
        'linked_onpar_customer_id': ?linkedOnparCustomerId,
        if (unlinkOnparCustomer) 'unlink_onpar_customer': true,
      },
    );
    return ServiceCustomer.fromJson(response.data as Map<String, dynamic>);
  }

  Future<void> deleteServiceCustomer(int id) async {
    await dioClient.delete(TorosApiRoutes.serviceCustomerDetail(id));
  }

  /// Patron: Toros müşteri bakiyesini doğrudan ayarlar (yeni bakiye veya fark, zorunlu not).
  Future<void> adjustServiceCustomerBalance(
    int id, {
    double? newBalance,
    double? delta,
    required String note,
  }) async {
    await dioClient.post(
      '/api/toros/customers/$id/balance-adjust',
      data: {
        'new_balance': ?newBalance,
        'delta': ?delta,
        'note': note,
      },
    );
  }

  Future<ServiceCustomerTransaction> addServiceCustomerTransaction(
    int serviceCustomerId, {
    required String transactionType,
    required double amount,
    String paymentMethod = 'Nakit',
    String targetRegister = 'TOROS_KASA',
    int? workOrderId,
    String? description,
    double? discountAmount,
  }) async {
    final response = await dioClient.post(
      TorosApiRoutes.serviceCustomerTransactions(serviceCustomerId),
      data: {
        'transaction_type': transactionType,
        'amount': amount,
        'payment_method': paymentMethod,
        'target_register': targetRegister,
        'work_order_id': ?workOrderId,
        'description': ?_nonEmpty(description),
        if (discountAmount != null && discountAmount > 0)
          'discount_amount': discountAmount,
      },
    );
    return ServiceCustomerTransaction.fromJson(
      response.data as Map<String, dynamic>,
    );
  }

  Future<List<TorosMechanic>> getMechanics() async {
    final response = await dioClient.get(TorosApiRoutes.mechanics);
    final data = response.data as List<dynamic>? ?? [];
    return data
        .map((e) => TorosMechanic.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  // ===========================================================================
  // 2. TOROS ARAÇLAR, AKILLI PLAKA LOOKUP & PLAKA SERVİS GEÇMİŞİ
  // ===========================================================================

  Future<List<Vehicle>> getVehicles({
    String? query,
    int? serviceCustomerId,
  }) async {
    final response = await dioClient.get(
      TorosApiRoutes.vehicles,
      queryParameters: {
        'q': ?_nonEmpty(query),
        'toros_customer_id': ?serviceCustomerId,
      },
    );
    final data = response.data as List<dynamic>? ?? [];
    return data
        .map((e) => Vehicle.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// GÖREV 2/3: GET /api/toros/vehicles/lookup/{plate}
  Future<VehicleLookupResult> lookupVehicleByPlate(String plate) async {
    final response = await dioClient.get(TorosApiRoutes.vehicleLookup(plate));
    return VehicleLookupResult.fromJson(response.data as Map<String, dynamic>);
  }

  Future<Vehicle?> getVehicleByPlate(String plate) async {
    try {
      final response =
          await dioClient.get(TorosApiRoutes.vehicleByPlate(plate));
      return Vehicle.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return null;
      }
      rethrow;
    }
  }

  /// GÖREV 2: GET /api/toros/vehicles/{plate}/history
  Future<VehicleDetail> getVehicleHistoryByPlate(String plate) async {
    final response = await dioClient.get(TorosApiRoutes.vehicleHistory(plate));
    return VehicleDetail.fromJson(response.data as Map<String, dynamic>);
  }

  Future<VehicleDetail> getVehicleDetail(int vehicleId) async {
    final response =
        await dioClient.get(TorosApiRoutes.vehicleDetail(vehicleId));
    return VehicleDetail.fromJson(response.data as Map<String, dynamic>);
  }

  Future<Vehicle> createVehicle({
    required String plateNumber,
    required String brand,
    required String model,
    int? modelYear,
    String? vinNumber,
    String? engineCode,
    String? fuelType,
    String? color,
    int mileage = 0,
    int? serviceCustomerId,
    String? notes,
  }) async {
    final response = await dioClient.post(
      TorosApiRoutes.vehicles,
      data: {
        'plate': plateNumber.trim(),
        'brand': brand.trim(),
        'model': model.trim(),
        'year': ?modelYear,
        'vin': ?_nonEmpty(vinNumber),
        'engine_code': ?_nonEmpty(engineCode),
        'fuel_type': ?_nonEmpty(fuelType),
        'color': ?_nonEmpty(color),
        'last_km': mileage,
        'toros_customer_id': ?serviceCustomerId,
        'notes': ?_nonEmpty(notes),
      },
    );
    return Vehicle.fromJson(response.data as Map<String, dynamic>);
  }

  // ===========================================================================
  // 3. İŞ EMİRLERİ (WORK ORDERS) & TAHSİLAT
  // ===========================================================================

  /// Kayıtlı aracın bilgilerini düzenler (PUT /api/toros/vehicles/{id}).
  /// [plate] verilirse plaka değişir (sunucu normalize eder); [serviceCustomerId] sahip devridir,
  /// [unlinkCustomer] araç sahibini kaldırır.
  Future<void> updateVehicle(
    int vehicleId, {
    String? plate,
    int? serviceCustomerId,
    bool unlinkCustomer = false,
    String? transferNote,
    String? brand,
    String? model,
    int? year,
    String? vin,
    String? engineCode,
    String? fuelType,
    String? color,
    int? lastKm,
    String? notes,
  }) async {
    await dioClient.put(
      TorosApiRoutes.vehicleDetail(vehicleId),
      data: {
        'plate': ?_nonEmpty(plate),
        'toros_customer_id': ?serviceCustomerId,
        if (unlinkCustomer) 'unlink_customer': true,
        'transfer_note': ?_nonEmpty(transferNote),
        'brand': ?brand,
        'model': ?model,
        'year': ?year,
        'vin': ?vin,
        'engine_code': ?engineCode,
        'fuel_type': ?fuelType,
        'color': ?color,
        'last_km': ?lastKm,
        'notes': ?notes,
      },
    );
  }

  /// Aracı arşivler (Patron). Açık iş emri varsa sunucu 409 + `work_order_id` döner.
  Future<void> deleteVehicle(int vehicleId) async {
    await dioClient.delete(TorosApiRoutes.vehicleDetail(vehicleId));
  }

  Future<List<WorkOrder>> getWorkOrders({
    String? status,
    int? mechanicId,
    int? serviceCustomerId,
    String? search,
  }) async {
    final st = (status != null && status != 'ALL') ? status : null;
    final response = await dioClient.get(
      TorosApiRoutes.workOrders,
      queryParameters: {
        'status_filter': ?st,
        'mechanic_id': ?mechanicId,
        'toros_customer_id': ?serviceCustomerId,
        'search': ?_nonEmpty(search),
      },
    );
    final data = response.data as List<dynamic>? ?? [];
    return data
        .map((e) => WorkOrder.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<WorkOrder> getWorkOrderDetail(int id) async {
    final response = await dioClient.get(TorosApiRoutes.workOrderDetail(id));
    return WorkOrder.fromJson(response.data as Map<String, dynamic>);
  }

  /// Faz 5.5: OnPar Carisinden Tamamen Bağımsız Profesyonel Araç Kabul
  Future<WorkOrder> createWorkOrder({
    required String plateNumber,
    int? serviceCustomerId,
    int? customerId,
    String? newCustomerName,
    String? newCustomerPhone,
    String? newCustomerType,
    bool saveAsCustomer = true,
    String? guestCustomerName,
    String? guestCustomerPhone,
    int? assignedMechanicId,
    String? complaint,
    int? mileageIn,
    String? serviceType,
    String priority = 'NORMAL',
    String? fuelLevel,
    String? deliveredBy,
    String? deliveredByPhone,
    DateTime? estimatedDeliveryDate,
    double? estimatedCost,
    String? intakeNotes,
    String? vehicleBrand,
    String? vehicleModel,
    int? vehicleYear,
    String? vehicleVin,
    String? vehicleEngineCode,
    String? vehicleFuelType,
    String? vehicleColor,
    int? nextServiceKm,
  }) async {
    final cleanComplaint = _nonEmpty(complaint);
    final cleanDeliveredBy = _nonEmpty(deliveredBy);
    final estIso = estimatedDeliveryDate?.toUtc().toIso8601String();

    final response = await dioClient.post(
      TorosApiRoutes.workOrders,
      data: {
        'plate': plateNumber.trim(),
        'plate_number': plateNumber.trim(),
        'vehicle_plate': plateNumber.trim(),
        'toros_customer_id': ?serviceCustomerId,
        'customer_id': ?customerId,
        'new_customer_name': ?_nonEmpty(newCustomerName),
        'new_customer_phone': ?_nonEmpty(newCustomerPhone),
        'new_customer_type': ?newCustomerType,
        'save_as_customer': saveAsCustomer,
        'guest_customer_name': ?_nonEmpty(guestCustomerName),
        'guest_customer_phone': ?_nonEmpty(guestCustomerPhone),
        'assigned_mechanic_id': ?assignedMechanicId,
        'complaint': ?cleanComplaint,
        'complaints': ?cleanComplaint,
        'mileage_in': ?mileageIn,
        'service_type': ?serviceType,
        'priority': priority,
        'fuel_level': ?fuelLevel,
        'delivered_by_name': ?cleanDeliveredBy,
        'delivered_by_phone': ?_nonEmpty(deliveredByPhone),
        'estimated_delivery_at': ?estIso,
        'estimated_cost': ?estimatedCost,
        'intake_notes': ?_nonEmpty(intakeNotes),
        'vehicle_brand': ?_nonEmpty(vehicleBrand),
        'vehicle_model': ?_nonEmpty(vehicleModel),
        'vehicle_year': ?vehicleYear,
        'vehicle_vin': ?_nonEmpty(vehicleVin),
        'vehicle_engine_code': ?_nonEmpty(vehicleEngineCode),
        'vehicle_fuel_type': ?_nonEmpty(vehicleFuelType),
        'vehicle_color': ?_nonEmpty(vehicleColor),
        'next_service_km': ?nextServiceKm,
      },
    );
    return WorkOrder.fromJson(response.data as Map<String, dynamic>);
  }

  Future<WorkOrder> updateWorkOrderStatus(
    int id, {
    required String status,
    String? diagnosis,
    double? discountAmount,
    int? assignedMechanicId,
    String? priority,
  }) async {
    final response = await dioClient.put(
      TorosApiRoutes.workOrderStatus(id),
      data: {
        'status': status,
        'diagnosis': ?diagnosis,
        'discount_amount': ?discountAmount,
        'assigned_mechanic_id': ?assignedMechanicId,
        'priority': ?priority,
      },
    );
    return WorkOrder.fromJson(response.data as Map<String, dynamic>);
  }

  /// İş emri / servis geçmişi kaydının finansal olmayan alanlarını düzenler
  /// (PUT /api/toros/work-orders/{id}). Kasa, stok ve kalemler değişmez.
  /// Yalnız gönderilen anahtarlar güncellenir; boş metin alanı temizler.
  Future<WorkOrder> updateWorkOrder(
    int id, {
    String? complaint,
    String? diagnosis,
    String? intakeNotes,
    int? mileageIn,
    String? priority,
    String? deliveredByName,
    String? deliveredByPhone,
    String? guestCustomerName,
    String? guestCustomerPhone,
    DateTime? estimatedDeliveryAt,
    bool clearEstimatedDelivery = false,
    double? estimatedCost,
    DateTime? createdAt,
    int? nextServiceKm,
    int? serviceCustomerId,
    bool clearCustomer = false,
    String? plate,
  }) async {
    final data = <String, dynamic>{
      'next_service_km': ?nextServiceKm,
      'toros_customer_id': ?serviceCustomerId,
      if (clearCustomer) 'clear_customer': true,
      'plate': ?_nonEmpty(plate),
      'complaint': ?complaint,
      'diagnosis': ?diagnosis,
      'intake_notes': ?intakeNotes,
      'mileage_in': ?mileageIn,
      'priority': ?priority,
      'delivered_by_name': ?deliveredByName,
      'delivered_by_phone': ?deliveredByPhone,
      'guest_customer_name': ?guestCustomerName,
      'guest_customer_phone': ?guestCustomerPhone,
      'estimated_cost': ?estimatedCost,
      if (estimatedDeliveryAt != null)
        'estimated_delivery_at': estimatedDeliveryAt.toUtc().toIso8601String()
      else if (clearEstimatedDelivery)
        'estimated_delivery_at': null,
      if (createdAt != null) 'created_at': createdAt.toUtc().toIso8601String(),
    };
    final response = await dioClient.put(
      TorosApiRoutes.workOrderDetail(id),
      data: data,
    );
    return WorkOrder.fromJson(response.data as Map<String, dynamic>);
  }

  /// İş emri / servis geçmişi kaydını siler (yalnız Yönetici). Tahsilatlı kayıtlar sunucuda reddedilir;
  /// stoktan düşülmüş parçalar OnPar stoğuna iade edilir.
  Future<Map<String, dynamic>> deleteWorkOrder(int id, {bool reversePayments = false}) async {
    final response = await dioClient.delete(
      TorosApiRoutes.workOrderDetail(id),
      queryParameters: reversePayments ? {'reverse_payments': true} : null,
    );
    final body = response.data;
    return body is Map ? Map<String, dynamic>.from(body) : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> recordWorkOrderPayment(
    int workOrderId, {
    double? amount,
    String paymentMethod = 'Nakit',
    String targetRegister = 'TOROS_KASA',
    bool closeOrder = true,
    String? description,
    List<Map<String, dynamic>>? payments,
    bool remainderToAccount = false,
  }) async {
    final response = await dioClient.post(
      TorosApiRoutes.workOrderPayment(workOrderId),
      data: {
        'amount': ?amount,
        'payment_method': paymentMethod,
        'target_register': targetRegister,
        'close_order': closeOrder,
        'description': ?_nonEmpty(description),
        'payments': ?payments,
        if (remainderToAccount) 'remainder_to_account': true,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<WorkOrderItem> addWorkOrderItem(
    int workOrderId, {
    required String itemType,
    int? productId,
    required String description,
    required double quantity,
    required double unitPrice,
  }) async {
    final response = await dioClient.post(
      TorosApiRoutes.workOrderItems(workOrderId),
      data: {
        'item_type': itemType,
        'product_id': ?productId,
        'spare_part_id': ?productId,
        'description': description,
        'quantity': quantity,
        'unit_price': unitPrice,
      },
    );
    return WorkOrderItem.fromJson(response.data as Map<String, dynamic>);
  }

  /// Kalem fiyat/adet/satır indirimi düzenleme (yalnız bu iş emri; katalog değişmez).
  Future<WorkOrder> updateWorkOrderItem(
    int workOrderId,
    int itemId, {
    String? description,
    double? quantity,
    double? unitPrice,
    String? discountMode,
    double? discountValue,
    bool allowBelowCost = false,
  }) async {
    final response = await dioClient.put(
      TorosApiRoutes.workOrderRemoveItem(workOrderId, itemId),
      data: {
        'description': ?_nonEmpty(description),
        'quantity': ?quantity,
        'unit_price': ?unitPrice,
        'discount_mode': ?discountMode,
        'discount_value': ?discountValue,
        if (allowBelowCost) 'allow_below_cost': true,
      },
    );
    return WorkOrder.fromJson(response.data as Map<String, dynamic>);
  }

  /// 3 modlu genel indirim / anlaşılan son tutar (PERCENT, AMOUNT, FINAL_TOTAL).
  Future<WorkOrder> updateWorkOrderPricing(
    int workOrderId, {
    required String mode,
    required double value,
    String? note,
    bool allowBelowCost = false,
  }) async {
    final response = await dioClient.put(
      '/api/toros/work-orders/$workOrderId/pricing',
      data: {
        'mode': mode,
        'value': value,
        'note': ?_nonEmpty(note),
        if (allowBelowCost) 'allow_below_cost': true,
      },
    );
    return WorkOrder.fromJson(response.data as Map<String, dynamic>);
  }

  Future<void> removeWorkOrderItem(int workOrderId, int itemId) async {
    await dioClient.delete(
      TorosApiRoutes.workOrderRemoveItem(workOrderId, itemId),
    );
  }

  Future<Uint8List> getInvoicePdfBytes(int workOrderId) async {
    final response = await dioClient.get(
      TorosApiRoutes.workOrderInvoicePdf(workOrderId),
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data);
  }

  Future<TorosDashboardMetrics> getDashboardMetrics() async {
    final response = await dioClient.get(TorosApiRoutes.dashboard);
    return TorosDashboardMetrics.fromJson(
      response.data as Map<String, dynamic>,
    );
  }

  // ===========================================================================
  // 4. ÇİFT KASA & INTERCOMPANY VİRMAN
  // ===========================================================================

  Future<Map<String, dynamic>> collectCrossCompanyPayment({
    required int customerId,
    required double amount,
    String paymentMethod = 'Nakit',
    int? workOrderId,
    String? description,
  }) async {
    final response = await dioClient.post(
      TorosApiRoutes.crossCompanyPayment,
      data: {
        'customer_id': customerId,
        'amount': amount,
        'payment_method': paymentMethod,
        'work_order_id': ?workOrderId,
        'description': ?description,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> getTorosKasaStatus() async {
    final response = await dioClient.get(TorosApiRoutes.torosKasa);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<List<Map<String, dynamic>>> getIntercompanyTransactions({
    String? statusFilter,
    int? customerId,
  }) async {
    final response = await dioClient.get(
      TorosApiRoutes.intercompanyTransactions,
      queryParameters: {
        'status_filter': ?statusFilter,
        'customer_id': ?customerId,
      },
    );
    final list = response.data as List<dynamic>? ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> settleIntercompanyTransaction(int txId) async {
    final response = await dioClient.post(
      TorosApiRoutes.settleIntercompany(txId),
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  // ===========================================================================
  // 9. ONPAR <-> TOROS PLAKA BAZLI ÇAPRAZ İŞLEM
  // ===========================================================================

  /// Plakada açık iş emri var mı? (POS rozeti). Ağ hatasında null döner.
  Future<ActiveByPlateResult?> getActiveByPlate(
    String plate, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    if (plate.trim().isEmpty) return null;
    try {
      final response = await dioClient
          .get(TorosApiRoutes.activeByPlate(plate))
          .timeout(timeout);
      return ActiveByPlateResult.fromJson(
        response.data as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  /// Atölyedeki açık iş emirleri (barkod modalı listesi).
  Future<List<WorkOrder>> getActiveWorkOrders({
    String? query,
    int limit = 50,
  }) async {
    final q = _nonEmpty(query);
    final response = await dioClient.get(
      TorosApiRoutes.activeWorkOrders,
      queryParameters: {'limit': limit, 'q': ?q},
    );
    final raw = response.data as List<dynamic>? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(WorkOrder.fromJson)
        .toList();
  }

  /// OnPar sepetini iş emrine iç transfer (stok tek sefer düşer, perakende satış oluşmaz).
  Future<PartTransferResult> transferPartsToWorkOrder(
    int workOrderId,
    List<PartTransferLine> lines, {
    String source = 'ONPAR_POS',
    String? note,
  }) async {
    final response = await dioClient.post(
      TorosApiRoutes.workOrderTransferParts(workOrderId),
      data: {
        'items': lines.map((l) => l.toJson()).toList(),
        'source': source,
        'note': ?_nonEmpty(note),
      },
    );
    return PartTransferResult.fromJson(response.data as Map<String, dynamic>);
  }
}
