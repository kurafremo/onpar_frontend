import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_date_picker.dart';
import '../../executive/providers/executive_provider.dart';
import '../../spare_parts/providers/spare_part_provider.dart';
import '../../../core/utils/turkish_text.dart';
import '../models/vehicle_model.dart';
import '../models/work_order_model.dart';
import '../providers/toros_provider.dart';

/// Toros iş emri / servis geçmişi kaydı için ortak "Düzenle" ve "Sil" akışları.
/// İş emri detay sayfası ve araç servis geçmişi listesi aynı akışı kullanır.
///
/// - Düzenle: finansal olmayan alanlar (şikayet, teşhis, KM, teslim eden, tahmini teslim...).
///   Kasa / stok / kalemler değişmez. Teslim edilmiş kaydı yalnız yönetici düzenler (sunucu da denetler).
/// - Sil: yalnız yönetici; tahsilatı veya açık hesabı olan kayıt silinemez (kasa/cari bütünlüğü),
///   stoktan düşülmüş parçalar OnPar stoğuna iade edilir.
class WorkOrderEditActions {
  WorkOrderEditActions._();

  static bool canDelete(WorkOrder o) =>
      o.paidAmount <= 0.004 && o.paymentStatus != 'ON_ACCOUNT';

  static void _refreshAll(WidgetRef ref, int workOrderId) {
    ref.invalidate(workOrderDetailProvider(workOrderId));
    ref.invalidate(torosVehicleDetailProvider);
    ref.invalidate(torosVehicleHistoryByPlateProvider);
    ref.invalidate(serviceCustomerDetailProvider);
    ref.invalidate(torosMetricsProvider);
    ref.invalidate(executiveDashboardProvider);
    ref.invalidate(executiveAlertsProvider);
    ref.read(workOrdersProvider.notifier).refresh();
  }

  /// Düzenleme penceresini açar. Kaydedildiyse `true`.
  static Future<bool> edit(
    BuildContext context,
    WidgetRef ref,
    WorkOrder order, {
    required bool isAdmin,
  }) async {
    if (order.status == 'CANCELLED') {
      AppSnackBar.showWarning(context, 'İptal edilmiş iş emri düzenlenemez.');
      return false;
    }
    if (order.status == 'CLOSED' && !isAdmin) {
      AppSnackBar.showWarning(
        context,
        'Teslim edilmiş servis kaydını yalnızca Yönetici/Patron düzenleyebilir.',
      );
      return false;
    }
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _WorkOrderEditDialog(order: order, isAdmin: isAdmin),
    );
    if (saved == true) {
      _refreshAll(ref, order.id);
      if (context.mounted) {
        AppSnackBar.showSuccess(
          context,
          'İş Emri #${order.orderNumber} güncellendi.',
        );
      }
      return true;
    }
    return false;
  }

  /// Onaylı silme. Silindiyse `true` (çağıran sayfa kapanabilir).
  static Future<bool> delete(
    BuildContext context,
    WidgetRef ref,
    WorkOrder order,
  ) async {
    final currency = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
    if (!canDelete(order)) {
      await showDialog<void>(
        context: context,
        builder: (dCtx) => AlertDialog(
          icon: const Icon(
            Icons.lock_outline_rounded,
            color: AppColors.warningAmber,
          ),
          title: const Text('Bu kayıt silinemez'),
          content: Text(
            'İş Emri #${order.orderNumber} için ${currency.format(order.paidAmount)} tahsilat '
            '${order.paymentStatus == 'ON_ACCOUNT' ? 've açık hesap (cari) ' : ''}hareketi var.\n\n'
            'Kasa ve cari bakiyelerinin çift/eksik kayda düşmemesi için tahsilatlı servis kayıtları silinmez. '
            'Kaydı "Düzenle" ile düzeltebilir ya da iade/iptal işlemi yapabilirsiniz.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dCtx),
              child: const Text('Anladım'),
            ),
          ],
        ),
      );
      return false;
    }

    final deductedParts = order.items
        .where((i) => i.itemType == 'PART' && i.stockDeducted)
        .toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        icon: const Icon(
          Icons.delete_forever_rounded,
          color: AppColors.dangerRed,
          size: 32,
        ),
        title: const Text('İş Emrini Kalıcı Sil'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'İş Emri #${order.orderNumber} • ${order.plateNumber ?? order.vehiclePlate ?? '-'}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                '${order.items.length} kalem • Toplam ${currency.format(order.grandTotal)}',
              ),
              if (deductedParts.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  '${deductedParts.length} parça kalemi (${deductedParts.fold<double>(0, (s, i) => s + i.quantity).toStringAsFixed(0)} adet) OnPar stoğuna iade edilecek.',
                  style: const TextStyle(
                    color: AppColors.successGreen,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              const Text(
                'Bu işlem geri alınamaz. Kayıt servis geçmişinden kaldırılır; işlem denetim kaydına yazılır.',
                style: TextStyle(color: AppColors.dangerRed),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.dangerRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('Evet, Sil'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return false;

    try {
      final res = await ref
          .read(torosRepositoryProvider)
          .deleteWorkOrder(order.id);
      _refreshAll(ref, order.id);
      ref.invalidate(sparePartsProvider);
      if (context.mounted) {
        final restored = (res['restored_stock_units'] as num?)?.toInt() ?? 0;
        AppSnackBar.showSuccess(
          context,
          restored > 0
              ? 'İş Emri #${order.orderNumber} silindi, $restored adet parça stoğa iade edildi.'
              : 'İş Emri #${order.orderNumber} silindi.',
        );
      }
      return true;
    } catch (e) {
      if (context.mounted) {
        AppSnackBar.showError(
          context,
          'İş emri silinemedi: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
      return false;
    }
  }
}

class _WorkOrderEditDialog extends ConsumerStatefulWidget {
  final WorkOrder order;
  final bool isAdmin;

  const _WorkOrderEditDialog({required this.order, required this.isAdmin});

  @override
  ConsumerState<_WorkOrderEditDialog> createState() =>
      _WorkOrderEditDialogState();
}

class _WorkOrderEditDialogState extends ConsumerState<_WorkOrderEditDialog> {
  late final TextEditingController _complaint;
  late final TextEditingController _diagnosis;
  late final TextEditingController _intake;
  late final TextEditingController _mileage;
  late final TextEditingController _deliveredBy;
  late final TextEditingController _deliveredPhone;
  late final TextEditingController _guestName;
  late final TextEditingController _guestPhone;
  late bool _urgent;
  DateTime? _estimatedDelivery;
  DateTime? _createdAt;
  bool _saving = false;

  WorkOrder get o => widget.order;

  @override
  void initState() {
    super.initState();
    _complaint = TextEditingController(text: o.complaint ?? o.complaints ?? '');
    _diagnosis = TextEditingController(text: o.diagnosis ?? '');
    _intake = TextEditingController(text: o.intakeNotes ?? '');
    _mileage = TextEditingController(text: o.mileageIn?.toString() ?? '');
    _deliveredBy = TextEditingController(text: o.deliveredBy ?? '');
    _deliveredPhone = TextEditingController(text: o.deliveredByPhone ?? '');
    _guestName = TextEditingController(text: o.guestCustomerName ?? '');
    _guestPhone = TextEditingController(text: o.guestCustomerPhone ?? '');
    _urgent = o.isUrgent;
    _estimatedDelivery = o.estimatedDeliveryDate?.toLocal();
    _createdAt = o.createdAt?.toLocal();
  }

  @override
  void dispose() {
    for (final c in [
      _complaint,
      _diagnosis,
      _intake,
      _mileage,
      _deliveredBy,
      _deliveredPhone,
      _guestName,
      _guestPhone,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Yalnız değişen metin alanını gönder ("" sunucuda alanı temizler).
  String? _changed(TextEditingController c, String? original) {
    final v = c.text.trim();
    return v == (original ?? '').trim() ? null : v;
  }

  Future<void> _save() async {
    if (_saving) return; // çift tıklama / çift kayıt koruması
    final mileageText = _mileage.text.trim();
    final mileage = mileageText.isEmpty ? null : int.tryParse(mileageText);
    if (mileageText.isNotEmpty && mileage == null) {
      AppSnackBar.showWarning(context, 'Kilometre yalnız rakam olmalıdır.');
      return;
    }
    final origEst = o.estimatedDeliveryDate?.toLocal();
    final origCreated = o.createdAt?.toLocal();
    setState(() => _saving = true);
    try {
      await ref
          .read(torosRepositoryProvider)
          .updateWorkOrder(
            o.id,
            complaint: _changed(_complaint, o.complaint ?? o.complaints),
            diagnosis: _changed(_diagnosis, o.diagnosis),
            intakeNotes: _changed(_intake, o.intakeNotes),
            mileageIn: mileage != o.mileageIn ? mileage : null,
            priority: _urgent != o.isUrgent
                ? (_urgent ? 'URGENT' : 'NORMAL')
                : null,
            deliveredByName: _changed(_deliveredBy, o.deliveredBy),
            deliveredByPhone: _changed(_deliveredPhone, o.deliveredByPhone),
            guestCustomerName: o.isGuestCustomer
                ? _changed(_guestName, o.guestCustomerName)
                : null,
            guestCustomerPhone: o.isGuestCustomer
                ? _changed(_guestPhone, o.guestCustomerPhone)
                : null,
            estimatedDeliveryAt: _estimatedDelivery != origEst
                ? _estimatedDelivery
                : null,
            clearEstimatedDelivery:
                _estimatedDelivery == null && origEst != null,
            createdAt: widget.isAdmin && _createdAt != origCreated
                ? _createdAt
                : null,
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        AppSnackBar.showError(
          context,
          'Kaydedilemedi: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    }
  }

  InputDecoration _dec(String label, IconData icon) => InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon, size: 18),
    isDense: true,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
  );

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6, top: 4),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: AppColors.textSecondary(context),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final isClosed = o.status == 'CLOSED';
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (!_saving) Navigator.of(context).pop(false);
        },
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
      },
      child: AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.edit_note_rounded, color: AppColors.accentBlue),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'İş Emri #${o.orderNumber} Düzenle',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isClosed)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.warningAmber.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'Teslim edilmiş servis kaydını düzenliyorsunuz. Tutar, kalem ve tahsilatlar değişmez.',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                TextField(
                  controller: _complaint,
                  maxLines: 3,
                  minLines: 1,
                  decoration: _dec(
                    'Müşteri Şikayeti',
                    Icons.report_problem_outlined,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _diagnosis,
                  maxLines: 3,
                  minLines: 1,
                  decoration: _dec(
                    'Usta Teşhisi / Yapılan İşlem',
                    Icons.build_outlined,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _mileage,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: _dec('Giriş KM', Icons.speed_outlined),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SwitchListTile.adaptive(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Acil',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        value: _urgent,
                        activeThumbColor: AppColors.dangerRed,
                        onChanged: (v) => setState(() => _urgent = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _deliveredBy,
                        decoration: _dec(
                          'Aracı Teslim Eden',
                          Icons.person_outline,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _deliveredPhone,
                        keyboardType: TextInputType.phone,
                        decoration: _dec('Telefon', Icons.phone_outlined),
                      ),
                    ),
                  ],
                ),
                if (o.isGuestCustomer) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _guestName,
                          decoration: _dec(
                            'Misafir Müşteri',
                            Icons.badge_outlined,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _guestPhone,
                          keyboardType: TextInputType.phone,
                          decoration: _dec(
                            'Müşteri Tel.',
                            Icons.phone_outlined,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _intake,
                  maxLines: 2,
                  minLines: 1,
                  decoration: _dec(
                    'Kabul Notu / Emanetler',
                    Icons.inventory_2_outlined,
                  ),
                ),
                const SizedBox(height: 12),
                _label('Tahmini Teslim'),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ErpDateCard(
                    date: _estimatedDelivery,
                    placeholder: 'Tahmini teslim seçin',
                    showTime: true,
                    onClear: () => setState(() => _estimatedDelivery = null),
                    onTap: () async {
                      final now = DateTime.now();
                      final picked = await ErpDatePicker.pickDateTime(
                        context,
                        title: 'Tahmini Teslim',
                        initialDate: _estimatedDelivery,
                        firstDate: now.subtract(const Duration(days: 365)),
                        lastDate: now.add(const Duration(days: 180)),
                        presets: ErpDatePreset.future(),
                      );
                      if (picked != null && mounted) {
                        setState(() => _estimatedDelivery = picked);
                      }
                    },
                  ),
                ),
                if (widget.isAdmin) ...[
                  const SizedBox(height: 12),
                  _label('Servis Giriş Tarihi (Yönetici düzeltmesi)'),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ErpDateCard(
                      date: _createdAt,
                      showTime: true,
                      onTap: () async {
                        final now = DateTime.now();
                        final picked = await ErpDatePicker.pickDateTime(
                          context,
                          title: 'Servis Giriş Tarihi',
                          initialDate: _createdAt ?? now,
                          firstDate: DateTime(2015),
                          lastDate: now,
                          presets: ErpDatePreset.past(),
                        );
                        if (picked != null && mounted) {
                          setState(() => _createdAt = picked);
                        }
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check_rounded, size: 18),
            label: Text(_saving ? 'Kaydediliyor…' : 'Kaydet'),
          ),
        ],
      ),
    );
  }
}

/// Kayıtlı Toros aracının bilgilerini düzenleme (marka/model Türkçe başlık biçimine getirilir,
/// "renault master ııı" -> "Renault Master III"). Plaka değiştirilmez (geçmiş kayıtlar plakaya bağlı).
class VehicleEditActions {
  VehicleEditActions._();

  static Future<bool> edit(
    BuildContext context,
    WidgetRef ref,
    Vehicle vehicle,
  ) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _VehicleEditDialog(vehicle: vehicle),
    );
    if (saved == true) {
      ref.invalidate(torosVehicleDetailProvider);
      ref.invalidate(torosVehicleHistoryByPlateProvider);
      ref.invalidate(torosVehiclesProvider);
      if (context.mounted) {
        AppSnackBar.showSuccess(context, 'Araç bilgileri güncellendi.');
      }
      return true;
    }
    return false;
  }
}

class _VehicleEditDialog extends ConsumerStatefulWidget {
  final Vehicle vehicle;
  const _VehicleEditDialog({required this.vehicle});

  @override
  ConsumerState<_VehicleEditDialog> createState() => _VehicleEditDialogState();
}

class _VehicleEditDialogState extends ConsumerState<_VehicleEditDialog> {
  late final TextEditingController _brand;
  late final TextEditingController _model;
  late final TextEditingController _year;
  late final TextEditingController _vin;
  late final TextEditingController _engine;
  late final TextEditingController _color;
  late final TextEditingController _km;
  late final TextEditingController _notes;
  bool _saving = false;

  Vehicle get v => widget.vehicle;

  @override
  void initState() {
    super.initState();
    _brand = TextEditingController(
      text: v.brand == 'Belirtilmemiş' ? '' : v.brand,
    );
    _model = TextEditingController(
      text: v.model == 'Belirtilmemiş' ? '' : v.model,
    );
    _year = TextEditingController(text: v.modelYear?.toString() ?? '');
    _vin = TextEditingController(text: v.vinNumber ?? '');
    _engine = TextEditingController(text: v.engineCode ?? '');
    _color = TextEditingController(text: v.color ?? '');
    _km = TextEditingController(text: v.mileage > 0 ? '${v.mileage}' : '');
    _notes = TextEditingController(text: v.notes ?? '');
  }

  @override
  void dispose() {
    for (final c in [
      _brand,
      _model,
      _year,
      _vin,
      _engine,
      _color,
      _km,
      _notes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final year = _year.text.trim().isEmpty
        ? null
        : int.tryParse(_year.text.trim());
    final km = _km.text.trim().isEmpty ? null : int.tryParse(_km.text.trim());
    if (year != null && (year < 1950 || year > DateTime.now().year + 1)) {
      AppSnackBar.showWarning(context, 'Model yılı geçersiz.');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(torosRepositoryProvider)
          .updateVehicle(
            v.id,
            brand: _brand.text.trim().isEmpty
                ? null
                : TurkishText.vehicleTitle(_brand.text),
            model: _model.text.trim().isEmpty
                ? null
                : TurkishText.vehicleTitle(_model.text),
            year: year,
            vin: _vin.text.trim().toUpperCase(),
            engineCode: _engine.text.trim().toUpperCase(),
            color: _color.text.trim(),
            lastKm: km,
            notes: _notes.text.trim(),
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        AppSnackBar.showError(
          context,
          'Araç güncellenemedi: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    }
  }

  InputDecoration _dec(String label) => InputDecoration(
    labelText: label,
    isDense: true,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
  );

  @override
  Widget build(BuildContext context) {
    Widget row(Widget a, Widget b) => Row(
      children: [
        Expanded(child: a),
        const SizedBox(width: 10),
        Expanded(child: b),
      ],
    );
    return AlertDialog(
      title: Text('Araç Bilgileri • ${v.plateNumber}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              row(
                TextField(controller: _brand, decoration: _dec('Marka')),
                TextField(controller: _model, decoration: _dec('Model')),
              ),
              const SizedBox(height: 10),
              row(
                TextField(
                  controller: _year,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: _dec('Model Yılı'),
                ),
                TextField(
                  controller: _km,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: _dec('Son KM'),
                ),
              ),
              const SizedBox(height: 10),
              row(
                TextField(controller: _vin, decoration: _dec('Şasi (VIN)')),
                TextField(controller: _engine, decoration: _dec('Motor Kodu')),
              ),
              const SizedBox(height: 10),
              TextField(controller: _color, decoration: _dec('Renk')),
              const SizedBox(height: 10),
              TextField(
                controller: _notes,
                maxLines: 2,
                minLines: 1,
                decoration: _dec('Not'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Kaydediliyor…' : 'Kaydet'),
        ),
      ],
    );
  }
}
