import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/constants.dart';
import '../../../core/utils/turkish_text.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_date_picker.dart';
import '../../../core/network/dio_error_handler.dart';
import '../models/cross_shop_models.dart';
import '../models/service_customer_model.dart';
import '../models/vehicle_model.dart';
import '../providers/toros_provider.dart';
import 'toros_vehicle_detail_page.dart';
import 'work_order_detail_page.dart';

/// GÖREV 3: OnPar'dan Tamamen Bağımsız Profesyonel 'Yeni Araç Kabul & İş Emri' Ekranı
/// 1) Plakadan Otomatik Doldurma (/api/toros/vehicles/lookup/{plate}) + "Kayıtlı Araç — Son Geliş: X km (Geçmişi Gör)"
/// 2) Bağımsız & Opsiyonel Müşteri Seçimi (searchable Toros CRM) + Satır İçi "+ Yeni Müşteri" Hızlı Kayıt Modalı
/// 3) Detaylı Araç & Kabul Bilgileri (Marka, Model, Yıl, Giriş KM + Daraltılabilir VIN, Yakıt Tipi, Teslim Eden, Öncelik Normal/Acil)
class NewWorkOrderPage extends ConsumerStatefulWidget {
  final String? initialPlate;
  final ServiceCustomer? initialServiceCustomer;

  /// Barkod modalı "[1] Yeni İş Emri Aç & Parçayı Ekle": iş emri açılır açılmaz
  /// bu parçalar OnPar stoğundan iç transferle (tek transaction) eklenir.
  final List<PartTransferLine> initialParts;

  /// Kayıtsız barkod modalı "[2] Toros Parça Talebi": şikayet/talep alanı önceden dolar.
  final String? initialComplaint;

  const NewWorkOrderPage({
    super.key,
    this.initialPlate,
    this.initialServiceCustomer,
    this.initialParts = const [],
    this.initialComplaint,
  });

  @override
  ConsumerState<NewWorkOrderPage> createState() => _NewWorkOrderPageState();
}

class _NewWorkOrderPageState extends ConsumerState<NewWorkOrderPage> {
  final _formKey = GlobalKey<FormState>();

  // Plaka & Fokus takibi (odak çıkıldığında otomatik sorgu)
  final _plateController = TextEditingController();
  final _plateFocusNode = FocusNode();
  String _lastLookedUpPlate = '';
  Timer? _plateDebounce;
  bool _isSearchingPlate = false;
  VehicleLookupResult? _lookupResult;

  // Araç ana alanları
  final _brandController = TextEditingController();
  final _modelController = TextEditingController();
  final _yearController = TextEditingController();
  final _mileageController = TextEditingController();

  /// Sonraki Bakım KM — kullanıcı elle değiştirmedikçe "Giriş KM + 10.000" önerilir.
  final _nextServiceKmController = TextEditingController();
  bool _nextServiceKmTouched = false;
  static const int _serviceIntervalKm = 10000;

  // Detaylı araç & kabul alanları (daraltılabilir bölüm)
  final _vinController = TextEditingController();
  final _engineCodeController = TextEditingController();
  final _colorController = TextEditingController();
  String? _selectedFuelType;
  String _priority = 'NORMAL'; // NORMAL | URGENT
  String _serviceType = 'ARIZA_ONARIM';
  String? _fuelLevel = 'HALF';
  int? _selectedMechanicId;
  DateTime? _estimatedDeliveryAt;
  final _estimatedCostController = TextEditingController();
  final _deliveredByNameController = TextEditingController();
  final _deliveredByPhoneController = TextEditingController();
  final _intakeNoteController = TextEditingController();
  final _complaintController = TextEditingController();

  // Bağımsız Toros Müşteri Seçimi (TAMAMEN OPSİYONEL!)
  ServiceCustomer? _selectedTorosCustomer;

  final Set<String> _selectedBelongings = {'Ruhsat'};
  static const List<String> _belongingOptions = [
    'Ruhsat',
    'Yedek Anahtar',
    'Stepne',
    'Trafik Seti',
    'Kriko / Bijon',
  ];

  static const List<String> _fuelTypeOptions = [
    'Benzin',
    'Dizel',
    'LPG',
    'Hibrit',
    'Elektrik',
  ];

  static const List<Map<String, String>> _serviceTypeOptions = [
    {'key': 'ARIZA_ONARIM', 'label': 'Arıza / Onarım'},
    {'key': 'PERIYODIK_BAKIM', 'label': 'Periyodik Bakım'},
    {'key': 'EKSPERTIZ', 'label': 'Ekspertiz'},
    {'key': 'KAPORTA_BOYA', 'label': 'Kaporta & Boya'},
    {'key': 'LASTIK_ROT', 'label': 'Lastik / Rot'},
    {'key': 'DIGER', 'label': 'Diğer'},
  ];

  static const List<Map<String, String>> _fuelLevelOptions = [
    {'key': 'EMPTY', 'label': 'Boş'},
    {'key': 'QUARTER', 'label': '1/4'},
    {'key': 'HALF', 'label': '1/2'},
    {'key': 'THREE_QUARTER', 'label': '3/4'},
    {'key': 'FULL', 'label': 'Dolu'},
  ];

  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _plateFocusNode.addListener(_onPlateFocusChanged);
    _mileageController.addListener(_suggestNextServiceKm);

    if (widget.initialServiceCustomer != null) {
      _selectedTorosCustomer = widget.initialServiceCustomer;
    }
    final complaint = widget.initialComplaint?.trim();
    if (complaint != null && complaint.isNotEmpty) {
      _complaintController.text = complaint;
    }
    if (widget.initialPlate != null && widget.initialPlate!.trim().isNotEmpty) {
      _plateController.text = widget.initialPlate!.trim().toUpperCase();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _lookupPlate(_plateController.text, force: true);
      });
    }
  }

  @override
  void dispose() {
    _plateDebounce?.cancel();
    _plateFocusNode.removeListener(_onPlateFocusChanged);
    _plateFocusNode.dispose();
    _plateController.dispose();
    _brandController.dispose();
    _modelController.dispose();
    _yearController.dispose();
    _mileageController.removeListener(_suggestNextServiceKm);
    _mileageController.dispose();
    _nextServiceKmController.dispose();
    _vinController.dispose();
    _engineCodeController.dispose();
    _colorController.dispose();
    _estimatedCostController.dispose();
    _deliveredByNameController.dispose();
    _deliveredByPhoneController.dispose();
    _intakeNoteController.dispose();
    _complaintController.dispose();
    super.dispose();
  }

  /// Giriş KM değiştikçe (kullanıcı elle girmediyse) Sonraki Bakım KM = Giriş KM + 10.000.
  void _suggestNextServiceKm() {
    if (_nextServiceKmTouched) return;
    final km = int.tryParse(_mileageController.text.trim());
    final suggestion = km == null || km < 0 ? '' : '${km + _serviceIntervalKm}';
    if (_nextServiceKmController.text != suggestion) {
      _nextServiceKmController.text = suggestion;
    }
  }

  void _onPlateFocusChanged() {
    if (!_plateFocusNode.hasFocus) {
      final clean = _plateController.text.replaceAll(RegExp(r'\s+'), '').trim();
      if (clean.length >= 4 && clean.toUpperCase() != _lastLookedUpPlate) {
        _lookupPlate(clean);
      }
    }
  }

  void _onPlateChanged(String val) {
    _plateDebounce?.cancel();
    final clean = val.replaceAll(RegExp(r'\s+'), '').trim().toUpperCase();
    if (clean.length < 5) {
      if (_lookupResult != null) {
        setState(() {
          _lookupResult = null;
          _lastLookedUpPlate = '';
        });
      }
      return;
    }
    _plateDebounce = Timer(const Duration(milliseconds: 700), () {
      if (clean != _lastLookedUpPlate) {
        _lookupPlate(clean);
      }
    });
  }

  Future<void> _lookupPlate(String rawPlate, {bool force = false}) async {
    final clean = rawPlate.replaceAll(RegExp(r'\s+'), '').trim().toUpperCase();
    if (clean.isEmpty) return;
    if (!force && clean == _lastLookedUpPlate) return;

    setState(() => _isSearchingPlate = true);
    _lastLookedUpPlate = clean;

    try {
      final result = await ref
          .read(torosRepositoryProvider)
          .lookupVehicleByPlate(clean);
      if (!mounted) return;

      setState(() {
        _lookupResult = result;
        if (result.found && result.vehicle != null) {
          final v = result.vehicle!;
          _brandController.text = v.brand;
          _modelController.text = v.model;
          if (v.year != null) _yearController.text = v.year.toString();
          if (result.lastKm != null && result.lastKm! > 0) {
            _mileageController.text = result.lastKm.toString();
          } else if (v.lastKm > 0) {
            _mileageController.text = v.lastKm.toString();
          }
          if (v.vin != null && v.vin!.isNotEmpty) {
            _vinController.text = v.vin!;
          }
          if (v.engineCode != null && v.engineCode!.isNotEmpty) {
            _engineCodeController.text = v.engineCode!;
          }
          if (v.color != null && v.color!.isNotEmpty) {
            _colorController.text = v.color!;
          }
          if (v.fuelType != null && _fuelTypeOptions.contains(v.fuelType)) {
            _selectedFuelType = v.fuelType;
          }
          if (result.torosCustomer != null) {
            _selectedTorosCustomer = result.torosCustomer;
          }
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _lookupResult = null);
      }
    } finally {
      if (mounted) {
        setState(() => _isSearchingPlate = false);
      }
    }
  }

  /// Bağımsız Toros Müşterisi Arama & Seçme Modalı (OnPar Carileri HİÇ görünmez)
  Future<void> _openTorosCustomerPicker() async {
    String searchQuery = '';
    final picked = await showModalBottomSheet<ServiceCustomer>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          return SizedBox(
            height: MediaQuery.of(context).size.height * 0.78,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Toros Müşterisi / Şirket Seç',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: AppColors.corporateNavy,
                            ),
                          ),
                          Text(
                            'OnPar carilerinden bağımsız Toros Servis CRM rehberi',
                            style: TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          autofocus: true,
                          decoration: InputDecoration(
                            hintText: 'Ad Soyad, Şirket, Telefon veya Plaka...',
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              color: AppColors.corporateNavy,
                            ),
                            filled: true,
                            fillColor: AppColors.backgroundLight,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            isDense: true,
                          ),
                          onChanged: (v) =>
                              setModalState(() => searchQuery = v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.energeticOrange,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await _openInlineQuickAddCustomerModal(
                            initialName: searchQuery.trim(),
                          );
                        },
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text(
                          'Yeni',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: FutureBuilder<List<ServiceCustomer>>(
                      future: ref
                          .read(torosRepositoryProvider)
                          .getServiceCustomers(query: searchQuery),
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const Center(
                            child: CircularProgressIndicator(
                              color: AppColors.corporateNavy,
                            ),
                          );
                        }
                        if (snapshot.hasError) {
                          return Center(
                            child: Text(
                              'Müşteriler yüklenemedi: ${snapshot.error}',
                              style: const TextStyle(color: Colors.red),
                            ),
                          );
                        }
                        final list = snapshot.data ?? [];
                        if (list.isEmpty) {
                          return Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.person_search_rounded,
                                  size: 46,
                                  color: Colors.grey.shade400,
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'Eşleşen Toros müşterisi bulunamadı.',
                                  style: TextStyle(color: Colors.grey),
                                ),
                                const SizedBox(height: 12),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.corporateNavy,
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: () async {
                                    Navigator.pop(ctx);
                                    await _openInlineQuickAddCustomerModal(
                                      initialName: searchQuery.trim(),
                                    );
                                  },
                                  icon: const Icon(Icons.person_add_alt_1),
                                  label: const Text('+ Yeni Müşteri Oluştur'),
                                ),
                              ],
                            ),
                          );
                        }

                        return ListView.separated(
                          itemCount: list.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, idx) {
                            final c = list[idx];
                            final isSel = _selectedTorosCustomer?.id == c.id;
                            return ListTile(
                              selected: isSel,
                              selectedTileColor: AppColors.energeticOrange
                                  .withValues(alpha: 0.08),
                              leading: CircleAvatar(
                                backgroundColor: c.isCorporate
                                    ? AppColors.corporateNavy
                                    : AppColors.energeticOrange
                                        .withValues(alpha: 0.15),
                                child: Icon(
                                  c.isCorporate
                                      ? Icons.business_rounded
                                      : Icons.person_rounded,
                                  color: c.isCorporate
                                      ? Colors.white
                                      : AppColors.energeticOrange,
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                c.displayTitle,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${c.isCorporate ? "Şirket" : "Bireysel"} • ${c.phone ?? "Tel yok"}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  if (c.plates.isNotEmpty)
                                    Text(
                                      'Plakalar: ${c.plates.join(", ")}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.blueGrey.shade700,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                ],
                              ),
                              trailing: const Icon(
                                Icons.chevron_right_rounded,
                                color: Colors.grey,
                              ),
                              onTap: () => Navigator.pop(ctx, c),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (picked != null && mounted) {
      setState(() => _selectedTorosCustomer = picked);
    }
  }

  /// GÖREV 3: Sayfadan ayrılmadan Satır İçi "+ Yeni Müşteri" Hızlı Kayıt Modalı
  Future<void> _openInlineQuickAddCustomerModal({String initialName = ''}) async {
    final modalFormKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: initialName);
    final phoneCtrl = TextEditingController();
    final taxCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String customerType = 'INDIVIDUAL';
    bool isSaving = false;

    final created = await showModalBottomSheet<ServiceCustomer>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom + 20,
            left: 20,
            right: 20,
            top: 20,
          ),
          child: Form(
            key: modalFormKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Hızlı Yeni Toros Müşterisi',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: AppColors.corporateNavy,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const Text(
                    'Kaydedildiği anda bu iş emrine otomatik seçilir (sayfadan ayrılmaz).',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  const Divider(height: 18),
                  Row(
                    children: [
                      ChoiceChip(
                        label: const Text('Bireysel'),
                        selected: customerType == 'INDIVIDUAL',
                        selectedColor: AppColors.corporateNavy,
                        labelStyle: TextStyle(
                          color: customerType == 'INDIVIDUAL'
                              ? Colors.white
                              : AppColors.textDark,
                        ),
                        onSelected: (_) =>
                            setModalState(() => customerType = 'INDIVIDUAL'),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('Şirket / Kurumsal'),
                        selected: customerType == 'COMPANY',
                        selectedColor: AppColors.corporateNavy,
                        labelStyle: TextStyle(
                          color: customerType == 'COMPANY'
                              ? Colors.white
                              : AppColors.textDark,
                        ),
                        onSelected: (_) =>
                            setModalState(() => customerType = 'COMPANY'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: nameCtrl,
                    autofocus: true,
                    textCapitalization: TextCapitalization.words,
                    decoration: _inputDec(
                      customerType == 'COMPANY'
                          ? 'Şirket Unvanı *'
                          : 'Ad Soyad *',
                      icon: customerType == 'COMPANY'
                          ? Icons.business_outlined
                          : Icons.person_outline,
                    ),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Ad Soyad / Şirket Unvanı zorunludur.'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: _inputDec(
                      'Telefon Numarası',
                      hint: '05XX XXX XX XX',
                      icon: Icons.phone_outlined,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: taxCtrl,
                          decoration: _inputDec(
                            'VKN / TCKN (Opsiyonel)',
                            icon: Icons.badge_outlined,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: _inputDec(
                            'E-posta (Opsiyonel)',
                            icon: Icons.email_outlined,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: notesCtrl,
                    decoration: _inputDec(
                      'Not (Opsiyonel)',
                      icon: Icons.note_outlined,
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.corporateNavy,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: isSaving
                          ? null
                          : () async {
                              if (!modalFormKey.currentState!.validate()) return;
                              setModalState(() => isSaving = true);
                              try {
                                final newCust = await ref
                                    .read(torosRepositoryProvider)
                                    .createServiceCustomer(
                                      fullName: nameCtrl.text.trim(),
                                      phone: phoneCtrl.text.trim(),
                                      customerType: customerType,
                                      taxNumber: taxCtrl.text.trim(),
                                      email: emailCtrl.text.trim(),
                                      notes: notesCtrl.text.trim(),
                                    );
                                ref.invalidate(serviceCustomersProvider);
                                if (ctx.mounted) Navigator.pop(ctx, newCust);
                              } catch (e) {
                                if (mounted) {
                                  AppSnackBar.showError(
                                    this.context,
                                    'Müşteri oluşturulamadı: ${DioErrorHandler.getErrorMessage(e)}',
                                  );
                                }
                              } finally {
                                if (ctx.mounted) {
                                  setModalState(() => isSaving = false);
                                }
                              }
                            },
                      icon: isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(
                              Icons.check_rounded,
                              color: AppColors.energeticOrange,
                            ),
                      label: Text(
                        isSaving ? 'Kaydediliyor...' : 'Kaydet ve Seç',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (created != null && mounted) {
      setState(() => _selectedTorosCustomer = created);
      AppSnackBar.showSuccess(
        context,
        '"${created.fullName}" Toros CRM\'e eklendi ve seçildi.',
      );
    }
  }

  Future<void> _pickEstimatedDeliveryDate() async {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1, 17);
    // Tek pencerede Türkçe takvim + 24 saat çarkı (Apple tarzı ErpDatePicker)
    final picked = await ErpDatePicker.pickDateTime(
      context,
      title: 'Tahmini Teslim',
      initialDate: _estimatedDeliveryAt ?? tomorrow,
      firstDate: now,
      lastDate: now.add(const Duration(days: 180)),
      presets: ErpDatePreset.future(),
    );
    if (picked == null || !mounted) return;
    setState(() => _estimatedDeliveryAt = picked);
  }

  String? _buildCombinedIntakeNotes() {
    final parts = <String>[];
    if (_selectedBelongings.isNotEmpty) {
      parts.add('Teslim Alınanlar: ${_selectedBelongings.join(", ")}');
    }
    final freeNote = _intakeNoteController.text.trim();
    if (freeNote.isNotEmpty) {
      parts.add(freeNote);
    }
    return parts.isEmpty ? null : parts.join(' | ');
  }

  Future<void> _handleSubmit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final order = await ref.read(workOrdersProvider.notifier).createWorkOrder(
        plateNumber: _plateController.text.trim(),
        serviceCustomerId: _selectedTorosCustomer?.id,
        assignedMechanicId: _selectedMechanicId,
        complaint: _complaintController.text.trim(),
        mileageIn: int.tryParse(_mileageController.text.trim()),
        serviceType: _serviceType,
        priority: _priority,
        fuelLevel: _fuelLevel,
        deliveredBy: _deliveredByNameController.text.trim(),
        deliveredByPhone: _deliveredByPhoneController.text.trim(),
        estimatedDeliveryDate: _estimatedDeliveryAt,
        estimatedCost: double.tryParse(
          _estimatedCostController.text.trim().replaceAll(',', '.'),
        ),
        intakeNotes: _buildCombinedIntakeNotes(),
        vehicleBrand: TurkishText.vehicleTitle(_brandController.text),
        vehicleModel: TurkishText.vehicleTitle(_modelController.text),
        vehicleYear: int.tryParse(_yearController.text.trim()),
        vehicleVin: _vinController.text.trim(),
        vehicleEngineCode: _engineCodeController.text.trim(),
        vehicleFuelType: _selectedFuelType,
        vehicleColor: _colorController.text.trim(),
        nextServiceKm: int.tryParse(_nextServiceKmController.text.trim()),
      );

      final partsNote = await _addInitialParts(order.id);

      if (mounted) {
        AppSnackBar.showSuccess(
          context,
          'İş Emri #${order.orderNumber} başarıyla açıldı.$partsNote',
        );
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => WorkOrderDetailPage(workOrderId: order.id),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'İş emri oluşturulamadı: ${DioErrorHandler.getErrorMessage(e)}');
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  /// Yeni açılan iş emrine barkoddan gelen parçaları ekler. Önce atomik
  /// `transfer-parts`, eski sunucuda (404) tek tek `items` ucuna düşer.
  /// Hata iş emri açılışını geri almaz; kullanıcıya bildirilir.
  Future<String> _addInitialParts(int workOrderId) async {
    final lines = widget.initialParts;
    if (lines.isEmpty) return '';
    final repo = ref.read(torosRepositoryProvider);
    try {
      final res = await repo.transferPartsToWorkOrder(
        workOrderId,
        lines,
        source: 'BARCODE_SCAN',
      );
      return ' ${res.transferredCount} parça eklendi.';
    } catch (e) {
      final notFound = e is DioException && e.response?.statusCode == 404;
      if (!notFound) {
        if (mounted) {
          AppSnackBar.showError(
            context,
            'İş emri açıldı ancak parça eklenemedi: ${DioErrorHandler.getErrorMessage(e)}',
          );
        }
        return '';
      }
      int added = 0;
      for (final l in lines) {
        try {
          await repo.addWorkOrderItem(
            workOrderId,
            itemType: 'PART',
            productId: l.sparePartId,
            description: l.description ?? 'Yedek Parça',
            quantity: l.quantity.toDouble(),
            unitPrice: l.unitPrice ?? 0,
          );
          added++;
        } catch (_) {}
      }
      return ' $added parça eklendi.';
    }
  }

  Widget _buildInitialPartsBanner() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.accentBlue.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.accentBlue.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.inventory_2_rounded,
              color: AppColors.accentBlue, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'İş emri açılınca eklenecek parçalar (OnPar stoğundan iç kullanım)',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 4),
                for (final l in widget.initialParts)
                  Text(
                    '• ${l.quantity} x ${l.description ?? 'Parça #${l.sparePartId}'}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDec(
    String label, {
    String? hint,
    IconData? icon,
    String? suffix,
    String? helper,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      helperMaxLines: 2,
      prefixIcon: icon != null ? Icon(icon, size: 18) : null,
      suffixText: suffix,
    );
  }

  Widget _buildSectionCard({
    required String step,
    required String title,
    String? subtitle,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.corporateNavy,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  step,
                  style: ErpTheme.tabular(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 11.5,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textTertiary(context),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          Divider(height: 18, color: AppColors.border(context)),
          child,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mechanicsAsync = ref.watch(torosMechanicsProvider);

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Yeni Araç Kabul & İş Emri'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              if (widget.initialParts.isNotEmpty) _buildInitialPartsBanner(),
              // ===============================================================
              // 1. PLAKADAN OTOMATİK DOLDURMA (/api/toros/vehicles/lookup/{plate})
              // ===============================================================
              _buildSectionCard(
                step: '1',
                title: 'Araç Plakası (Otomatik Sorgulama)',
                subtitle: 'Plakayı girip çıktığınızda veya ara butonuna bastığınızda bilgiler dolar',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppColors.corporateNavy,
                                width: 1.5,
                              ),
                            ),
                            child: Row(
                              children: [
                                  Container(
                                    width: 38,
                                    height: 52,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF1D4ED8),
                                      borderRadius: BorderRadius.only(
                                        topLeft: Radius.circular(7),
                                        bottomLeft: Radius.circular(7),
                                      ),
                                    ),
                                    alignment: Alignment.bottomCenter,
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: const Text(
                                      'TR',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _plateController,
                                      focusNode: _plateFocusNode,
                                      textCapitalization:
                                          TextCapitalization.characters,
                                      style: ErpTheme.tabular(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 19,
                                        letterSpacing: 1.6,
                                        color: AppColors.textPrimary(context),
                                      ),
                                      decoration: const InputDecoration(
                                        hintText: '34 ABC 123',
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        contentPadding: EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 12,
                                        ),
                                      ),
                                      onChanged: _onPlateChanged,
                                      onFieldSubmitted: (v) =>
                                          _lookupPlate(v, force: true),
                                      validator: (val) =>
                                          val == null || val.trim().isEmpty
                                              ? 'Plaka zorunludur.'
                                              : null,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            height: 52,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.corporateNavy,
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    ErpTheme.inputRadius,
                                  ),
                                ),
                              ),
                            onPressed: _isSearchingPlate
                                ? null
                                : () => _lookupPlate(
                                      _plateController.text,
                                      force: true,
                                    ),
                            child: _isSearchingPlate
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.search_rounded),
                          ),
                        ),
                      ],
                    ),

                    // GÖREV 3: "Kayıtlı Araç — Son Geliş: X km (Geçmişi Gör)" BİLGİ BANDI
                    if (_lookupResult != null && _lookupResult!.found) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.green.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.green.shade400),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.verified_rounded,
                              color: Colors.green.shade700,
                              size: 22,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Kayıtlı Araç — Son Geliş: ${_lookupResult!.lastKm ?? _lookupResult!.vehicle?.lastKm ?? 0} km',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: Colors.green.shade900,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${_lookupResult!.totalVisits} servis kaydı${_lookupResult!.lastVisitAt != null ? " • ${DateFormat("dd.MM.yyyy").format(_lookupResult!.lastVisitAt!.toLocal())}" : ""}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.green.shade800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.corporateNavy,
                                backgroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  side: BorderSide(color: Colors.green.shade300),
                                ),
                              ),
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => TorosVehicleDetailPage(
                                      plate: _lookupResult!.plate,
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.history_rounded, size: 16),
                              label: const Text(
                                'Geçmişi Gör',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else if (_lookupResult != null && !_lookupResult!.found) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.blue.shade50,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.blue.shade200),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 16,
                              color: Colors.blue.shade700,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Yeni plaka! Araç kartı toros_vehicles tablosuna otomatik eklenecek.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.blue.shade900,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // ===============================================================
              // 2. BAĞIMSIZ & OPSİYONEL MÜŞTERİ SEÇİMİ + "+ YENİ MÜŞTERİ" BUTONU
              // ===============================================================
              _buildSectionCard(
                step: '2',
                title: 'Araç Sahibi / Şirket (İsteğe Bağlı)',
                subtitle:
                    'Müşteri seçmeden de iş emri açabilirsiniz (Misafir Kabul)',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: _openTorosCustomerPicker,
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 13,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.backgroundLight,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: _selectedTorosCustomer != null
                                      ? AppColors.corporateNavy
                                      : Colors.grey.shade300,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    _selectedTorosCustomer == null
                                        ? Icons.person_search_outlined
                                        : (_selectedTorosCustomer!.isCorporate
                                            ? Icons.business_rounded
                                            : Icons.person_rounded),
                                    size: 20,
                                    color: AppColors.corporateNavy,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _selectedTorosCustomer != null
                                          ? '${_selectedTorosCustomer!.displayTitle}${_selectedTorosCustomer!.phone != null ? " (${_selectedTorosCustomer!.phone})" : ""}'
                                          : 'Toros Müşterisi Ara (İsteğe Bağlı)...',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight:
                                            _selectedTorosCustomer != null
                                                ? FontWeight.bold
                                                : FontWeight.normal,
                                        color: _selectedTorosCustomer != null
                                            ? AppColors.corporateNavy
                                            : Colors.grey.shade600,
                                      ),
                                    ),
                                  ),
                                  if (_selectedTorosCustomer != null)
                                    InkWell(
                                      onTap: () => setState(
                                        () => _selectedTorosCustomer = null,
                                      ),
                                      child: const Padding(
                                        padding: EdgeInsets.only(left: 4),
                                        child: Icon(
                                          Icons.close_rounded,
                                          size: 18,
                                          color: Colors.grey,
                                        ),
                                      ),
                                    )
                                  else
                                    const Icon(
                                      Icons.arrow_drop_down_rounded,
                                      color: Colors.grey,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 48,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.energeticOrange,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _openInlineQuickAddCustomerModal,
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text(
                              'Yeni Müşteri',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_selectedTorosCustomer == null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Not: Müşteri seçilmezse araç doğrudan "Misafir Müşteri" olarak kabul edilir.',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.blueGrey.shade600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // ===============================================================
              // 3. ANA ARAÇ BİLGİLERİ & ÖNCELİK
              // ===============================================================
              _buildSectionCard(
                step: '3',
                title: 'Araç Bilgileri & Öncelik',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _brandController,
                            textCapitalization: TextCapitalization.words,
                            decoration: _inputDec('Marka *', hint: 'Renault'),
                            validator: (val) => val == null || val.trim().isEmpty
                                ? 'Marka zorunludur.'
                                : null,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _modelController,
                            textCapitalization: TextCapitalization.words,
                            decoration: _inputDec('Model *', hint: 'Megane IV'),
                            validator: (val) => val == null || val.trim().isEmpty
                                ? 'Model zorunludur.'
                                : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _yearController,
                            keyboardType: TextInputType.number,
                            style: ErpTheme.tabular(
                              fontSize: 13.5,
                              color: AppColors.textPrimary(context),
                            ),
                            decoration: _inputDec('Yıl', hint: '2021'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _mileageController,
                            keyboardType: TextInputType.number,
                            style: ErpTheme.tabular(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(context),
                            ),
                            decoration: _inputDec(
                              'Giriş KM',
                              hint: '145000',
                              suffix: 'KM',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      key: const ValueKey('next_service_km_field'),
                      controller: _nextServiceKmController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: (v) => _nextServiceKmTouched = v.trim().isNotEmpty,
                      style: ErpTheme.tabular(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                      decoration: _inputDec(
                        'Sonraki Bakım KM',
                        hint: 'Giriş KM + 10.000 önerilir',
                        suffix: 'KM',
                      ),
                      validator: (v) {
                        final next = int.tryParse((v ?? '').trim());
                        if ((v ?? '').trim().isEmpty) return null;
                        if (next == null || next > 5000000) return 'Geçerli bir KM girin';
                        final inKm = int.tryParse(_mileageController.text.trim());
                        if (inKm != null && next <= inKm) {
                          return 'Sonraki bakım KM, giriş KM\'den büyük olmalı';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'İŞ EMRİ ÖNCELİĞİ',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: _priorityTile(
                            keyVal: 'NORMAL',
                            label: 'Normal Sıra',
                            icon: Icons.schedule_rounded,
                            activeColor: AppColors.corporateNavy,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _priorityTile(
                            keyVal: 'URGENT',
                            label: 'ACİL (Öncelikli)',
                            icon: Icons.priority_high_rounded,
                            activeColor: AppColors.dangerRed,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // ===============================================================
              // 4. DARALTILABİLİR DETAYLI ARAÇ & KABUL BİLGİLERİ
              // ===============================================================
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: AppColors.surface(context),
                  borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                  border: Border.all(color: AppColors.border(context)),
                ),
                child: Theme(
                  data: Theme.of(context)
                      .copyWith(dividerColor: Colors.transparent),
                  child: Material(
                    type: MaterialType.transparency,
                    child: ExpansionTile(
                    tilePadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    leading: Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.energeticOrange.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.tune_rounded,
                        size: 16,
                        color: AppColors.energeticOrange,
                      ),
                    ),
                    title: const Text(
                      'Detaylı Araç & Kabul Bilgileri',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: AppColors.corporateNavy,
                      ),
                    ),
                    subtitle: const Text(
                      'Şasi No (VIN), Yakıt Tipi, Teslim Eden, Usta, Tahmini Teslim & Emanetler',
                      style: TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                    children: [
                      const Divider(height: 16),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextFormField(
                              controller: _vinController,
                              textCapitalization: TextCapitalization.characters,
                              decoration: _inputDec(
                                'Şasi No (VIN)',
                                hint: '17 haneli şasi no',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: DropdownButtonFormField<String>(
                              initialValue: _selectedFuelType,
                              decoration: _inputDec('Yakıt Tipi'),
                              items: _fuelTypeOptions
                                  .map(
                                    (f) => DropdownMenuItem(
                                      value: f,
                                      child: Text(f),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) =>
                                  setState(() => _selectedFuelType = v),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _deliveredByNameController,
                              textCapitalization: TextCapitalization.words,
                              decoration: _inputDec(
                                'Teslim Eden Kişi',
                                hint: 'Şoför / Yakını',
                                icon: Icons.person_pin_outlined,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: _deliveredByPhoneController,
                              keyboardType: TextInputType.phone,
                              decoration: _inputDec(
                                'Teslim Eden Tel',
                                hint: '05XX...',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Servis Türü
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'SERVİS / İŞLEM TÜRÜ',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Colors.grey,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _serviceTypeOptions.map((opt) {
                            final isSel = _serviceType == opt['key'];
                            return ChoiceChip(
                              label: Text(
                                opt['label']!,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isSel
                                      ? Colors.white
                                      : AppColors.textDark,
                                ),
                              ),
                              selected: isSel,
                              selectedColor: AppColors.corporateNavy,
                              backgroundColor: AppColors.backgroundLight,
                              onSelected: (_) =>
                                  setState(() => _serviceType = opt['key']!),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Yakıt Seviyesi
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'DEPO YAKIT SEVİYESİ',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Colors.grey,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: _fuelLevelOptions.map((opt) {
                          final isSel = _fuelLevel == opt['key'];
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2),
                              child: InkWell(
                                onTap: () =>
                                    setState(() => _fuelLevel = opt['key']),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: isSel
                                        ? AppColors.energeticOrange
                                        : AppColors.backgroundLight,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isSel
                                          ? AppColors.energeticOrange
                                          : Colors.grey.shade300,
                                    ),
                                  ),
                                  child: Text(
                                    opt['label']!,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: isSel
                                          ? Colors.white
                                          : AppColors.textDark,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),

                      // Sorumlu Usta & Tahmini Teslim
                      mechanicsAsync.when(
                        loading: () => const LinearProgressIndicator(),
                        error: (_, _) => const SizedBox.shrink(),
                        data: (mechanics) => DropdownButtonFormField<int?>(
                          initialValue: _selectedMechanicId,
                          decoration: _inputDec(
                            'Sorumlu Usta',
                            icon: Icons.engineering_outlined,
                          ),
                          items: [
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('Atanmadı (Servis Havuzu)'),
                            ),
                            ...mechanics.map(
                              (m) => DropdownMenuItem<int?>(
                                value: m.id,
                                child: Text('${m.username} (${m.role})'),
                              ),
                            ),
                          ],
                          onChanged: (val) =>
                              setState(() => _selectedMechanicId = val),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: _pickEstimatedDeliveryDate,
                              borderRadius: BorderRadius.circular(12),
                              child: InputDecorator(
                                decoration: _inputDec(
                                  'Tahmini Teslim',
                                  icon: Icons.event_available_outlined,
                                ),
                                child: Text(
                                  _estimatedDeliveryAt != null
                                      ? '${ErpDatePicker.relativeLabel(_estimatedDeliveryAt!)} • ${DateFormat('HH:mm').format(_estimatedDeliveryAt!)}'
                                      : 'Seçiniz',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: _estimatedDeliveryAt != null
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                    color: _estimatedDeliveryAt != null
                                        ? AppColors.textPrimary(context)
                                        : AppColors.textTertiary(context),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: _estimatedCostController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: _inputDec(
                                'Tahmini Tutar',
                                hint: '0.00',
                                suffix: '₺',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Emanetler + Kabul Notu
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: _belongingOptions.map((item) {
                            final selected = _selectedBelongings.contains(item);
                            return FilterChip(
                              label: Text(
                                item,
                                style: const TextStyle(fontSize: 11),
                              ),
                              selected: selected,
                              selectedColor: AppColors.corporateNavy
                                  .withValues(alpha: 0.14),
                              checkmarkColor: AppColors.corporateNavy,
                              onSelected: (val) {
                                setState(() {
                                  if (val) {
                                    _selectedBelongings.add(item);
                                  } else {
                                    _selectedBelongings.remove(item);
                                  }
                                });
                              },
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _intakeNoteController,
                        maxLines: 2,
                        decoration: _inputDec(
                          'Kabul / Hasar Notu',
                          hint: 'Kaporta çizik, emanet eşya notu...',
                          helper: kCustomerNoteWarning,
                        ),
                      ),
                    ],
                  ),
                  ),
                ),
              ),

              // ===============================================================
              // 5. MÜŞTERİ ŞİKAYETİ / SERVİS TALEBİ
              // ===============================================================
              _buildSectionCard(
                step: '4',
                title: 'Müşteri Şikayeti / Servis Talebi',
                child: TextFormField(
                  controller: _complaintController,
                  maxLines: 3,
                  decoration: _inputDec(
                    'Şikayet / Talep',
                    hint:
                        'Müşterinin belirttiği arıza, bakım talebi veya ses şikayetleri...',
                    helper: kCustomerNoteWarning,
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // KAYDET BUTONU
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _isLoading ? null : _handleSubmit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.energeticOrange,
                    foregroundColor: Colors.white,
                    elevation: 0,
                  ),
                  icon: _isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(Icons.check_circle_outline_rounded, size: 19),
                  label: Text(
                    _isLoading
                        ? 'Kaydediliyor...'
                        : 'İş Emrini Başlat (Araç Kabul)',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
          ),
        ),
      ),
    );
  }

  Widget _priorityTile({
    required String keyVal,
    required String label,
    required IconData icon,
    required Color activeColor,
  }) {
    final isSel = _priority == keyVal;
    return InkWell(
      onTap: () => setState(() => _priority = keyVal),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: isSel ? activeColor : AppColors.backgroundLight,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSel ? activeColor : Colors.grey.shade300,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 17,
              color: isSel ? Colors.white : activeColor,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isSel ? Colors.white : AppColors.textDark,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
