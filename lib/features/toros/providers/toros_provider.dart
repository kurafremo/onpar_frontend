import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/service_customer_model.dart';
import '../models/vehicle_model.dart';
import '../models/work_order_model.dart';
import '../repositories/toros_repository.dart';

final torosRepositoryProvider = Provider<TorosRepository>((ref) {
  return TorosRepository();
});

final torosMetricsProvider =
    FutureProvider.autoDispose<TorosDashboardMetrics>((ref) async {
  final repo = ref.watch(torosRepositoryProvider);
  return repo.getDashboardMetrics();
});

final torosMechanicsProvider =
    FutureProvider.autoDispose<List<TorosMechanic>>((ref) async {
  final repo = ref.watch(torosRepositoryProvider);
  return repo.getMechanics();
});

// =============================================================================
// BAĞIMSIZ TOROS MÜŞTERİLERİ (toros_customers) PROVIDERS
// =============================================================================

class ServiceCustomerFilter {
  final String query;
  final String customerType; // ALL, INDIVIDUAL, COMPANY
  final bool onlyWithDebt;

  const ServiceCustomerFilter({
    this.query = '',
    this.customerType = 'ALL',
    this.onlyWithDebt = false,
  });

  ServiceCustomerFilter copyWith({
    String? query,
    String? customerType,
    bool? onlyWithDebt,
  }) {
    return ServiceCustomerFilter(
      query: query ?? this.query,
      customerType: customerType ?? this.customerType,
      onlyWithDebt: onlyWithDebt ?? this.onlyWithDebt,
    );
  }
}

class ServiceCustomerFilterNotifier extends Notifier<ServiceCustomerFilter> {
  @override
  ServiceCustomerFilter build() => const ServiceCustomerFilter();

  void update(ServiceCustomerFilter Function(ServiceCustomerFilter) cb) {
    state = cb(state);
  }
}

final serviceCustomerFilterProvider =
    NotifierProvider<ServiceCustomerFilterNotifier, ServiceCustomerFilter>(
  ServiceCustomerFilterNotifier.new,
);

final serviceCustomersProvider =
    FutureProvider.autoDispose<List<ServiceCustomer>>((ref) async {
  final filter = ref.watch(serviceCustomerFilterProvider);
  final repo = ref.watch(torosRepositoryProvider);
  return repo.getServiceCustomers(
    query: filter.query,
    customerType: filter.customerType,
    onlyWithDebt: filter.onlyWithDebt,
  );
});

final serviceCustomerDetailProvider =
    FutureProvider.autoDispose.family<ServiceCustomerDetail, int>((ref, id) async {
  final repo = ref.watch(torosRepositoryProvider);
  return repo.getServiceCustomerDetail(id);
});

// =============================================================================
// TOROS ARAÇLAR & PLAKA SERVİS GEÇMİŞİ PROVIDERS
// =============================================================================

final torosVehiclesProvider =
    FutureProvider.autoDispose.family<List<Vehicle>, String?>((ref, query) async {
  final repo = ref.watch(torosRepositoryProvider);
  return repo.getVehicles(query: query);
});

final torosVehicleDetailProvider =
    FutureProvider.autoDispose.family<VehicleDetail, int>((ref, vehicleId) async {
  final repo = ref.watch(torosRepositoryProvider);
  return repo.getVehicleDetail(vehicleId);
});

final torosVehicleHistoryByPlateProvider =
    FutureProvider.autoDispose.family<VehicleDetail, String>((ref, plate) async {
  final repo = ref.watch(torosRepositoryProvider);
  return repo.getVehicleHistoryByPlate(plate);
});

// =============================================================================
// İŞ EMİRLERİ (WORK ORDERS) PROVIDERS
// =============================================================================

class WorkOrderFilter {
  final String status;
  final String search;
  final int? mechanicId;

  const WorkOrderFilter({
    this.status = 'ALL',
    this.search = '',
    this.mechanicId,
  });

  WorkOrderFilter copyWith({
    String? status,
    String? search,
    int? mechanicId,
  }) {
    return WorkOrderFilter(
      status: status ?? this.status,
      search: search ?? this.search,
      mechanicId: mechanicId ?? this.mechanicId,
    );
  }
}

class WorkOrderFilterNotifier extends Notifier<WorkOrderFilter> {
  @override
  WorkOrderFilter build() => const WorkOrderFilter();

  void update(WorkOrderFilter Function(WorkOrderFilter) cb) {
    state = cb(state);
  }

  void setFilter(WorkOrderFilter filter) {
    state = filter;
  }
}

final workOrderFilterProvider =
    NotifierProvider<WorkOrderFilterNotifier, WorkOrderFilter>(
  WorkOrderFilterNotifier.new,
);

class WorkOrdersNotifier extends AsyncNotifier<List<WorkOrder>> {
  @override
  Future<List<WorkOrder>> build() async {
    final filter = ref.watch(workOrderFilterProvider);
    return _fetch(filter);
  }

  Future<List<WorkOrder>> _fetch(WorkOrderFilter filter) async {
    final repo = ref.read(torosRepositoryProvider);
    return repo.getWorkOrders(
      status: filter.status,
      search: filter.search,
      mechanicId: filter.mechanicId,
    );
  }

  Future<void> refresh() async {
    final filter = ref.read(workOrderFilterProvider);
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _fetch(filter));
    ref.invalidate(torosMetricsProvider);
  }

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
    final repo = ref.read(torosRepositoryProvider);
    final order = await repo.createWorkOrder(
      nextServiceKm: nextServiceKm,
      plateNumber: plateNumber,
      serviceCustomerId: serviceCustomerId,
      customerId: customerId,
      newCustomerName: newCustomerName,
      newCustomerPhone: newCustomerPhone,
      newCustomerType: newCustomerType,
      saveAsCustomer: saveAsCustomer,
      guestCustomerName: guestCustomerName,
      guestCustomerPhone: guestCustomerPhone,
      assignedMechanicId: assignedMechanicId,
      complaint: complaint,
      mileageIn: mileageIn,
      serviceType: serviceType,
      priority: priority,
      fuelLevel: fuelLevel,
      deliveredBy: deliveredBy,
      deliveredByPhone: deliveredByPhone,
      estimatedDeliveryDate: estimatedDeliveryDate,
      estimatedCost: estimatedCost,
      intakeNotes: intakeNotes,
      vehicleBrand: vehicleBrand,
      vehicleModel: vehicleModel,
      vehicleYear: vehicleYear,
      vehicleVin: vehicleVin,
      vehicleEngineCode: vehicleEngineCode,
      vehicleFuelType: vehicleFuelType,
      vehicleColor: vehicleColor,
    );
    ref.invalidate(serviceCustomersProvider);
    await refresh();
    return order;
  }
}

final workOrdersProvider =
    AsyncNotifierProvider<WorkOrdersNotifier, List<WorkOrder>>(
  WorkOrdersNotifier.new,
);

final workOrderDetailProvider =
    FutureProvider.autoDispose.family<WorkOrder, int>((ref, id) async {
  final repo = ref.watch(torosRepositoryProvider);
  return repo.getWorkOrderDetail(id);
});
