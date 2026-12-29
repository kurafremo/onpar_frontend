// lib/core/widgets/print_label_modal_sheet.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../network/dio_error_handler.dart';
import '../../features/spare_parts/models/spare_part_model.dart';
import '../../features/spare_parts/providers/spare_part_provider.dart';
import '../constants/app_colors.dart';
import '../services/hardware_barcode_service.dart';
import '../services/printer_service.dart';
import '../theme/erp_theme.dart';
import '../utils/snackbar_utils.dart';
import 'erp_ui.dart';
import 'thermal_label_40x58_widget.dart';
import 'thermal_connection_mode_selector.dart';

enum LabelFormat { largeBox1D, smallPart2D, miniLabel1D, customSize }

class PrintLabelBottomSheet extends ConsumerStatefulWidget {
  final SparePart part;
  final bool isNewRegistration;

  /// "Stoğa da ekle" anahtarının başlangıç değeri (null -> !isNewRegistration).
  /// "Sadece Etiket Bas" ve "Düzenle -> Kaydet -> Etiket" akışlarında false verilir (çift stok artışı olmaz).
  final bool? initialAddToStock;

  /// Başlangıç kopya adedi (ör. mal kabulde eklenen adet kadar etiket).
  final int? initialQuantity;

  const PrintLabelBottomSheet({
    super.key,
    required this.part,
    this.isNewRegistration = false,
    this.initialAddToStock,
    this.initialQuantity,
  });

  static Future<void> show(
    BuildContext context, {
    required SparePart part,
    bool isNewRegistration = false,
    bool? initialAddToStock,
    int? initialQuantity,
  }) async {
    final safeCtx =
        context.mounted ? context : (rootNavigatorKey.currentContext ?? context);
    if (!safeCtx.mounted) return;
    HardwareBarcodeService().isGlobalModalSuppressed = true;
    try {
      await showModalBottomSheet<void>(
        context: safeCtx,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => PrintLabelBottomSheet(
          part: part,
          isNewRegistration: isNewRegistration,
          initialAddToStock: initialAddToStock,
          initialQuantity: initialQuantity,
        ),
      );
    } finally {
      HardwareBarcodeService().isGlobalModalSuppressed = false;
    }
  }

  @override
  ConsumerState<PrintLabelBottomSheet> createState() =>
      _PrintLabelBottomSheetState();
}

class _PrintLabelBottomSheetState extends ConsumerState<PrintLabelBottomSheet> {
  late SparePart _workingPart;
  late LabelFormat _selectedFormat;
  late TextEditingController _quantityController;
  late TextEditingController _customWidthController;
  late TextEditingController _customHeightController;
  int _quantity = 1;
  bool _isPrinting = false;
  bool _isGeneratingBarcode = false;
  late bool _addToStock;

  @override
  void initState() {
    super.initState();
    _workingPart = widget.part;
    final prefs = ref.read(dualPrinterSettingsProvider);
    _selectedFormat = _formatFromSettings(prefs);
    final startQty = (widget.initialQuantity ?? 1).clamp(1, 999);
    _quantity = startQty;
    _quantityController = TextEditingController(text: startQty.toString());
    _customWidthController = TextEditingController(
      text: prefs.customWidthMm.toStringAsFixed(0),
    );
    _customHeightController = TextEditingController(
      text: prefs.customHeightMm.toStringAsFixed(0),
    );
    // Yeni parça kaydı sonrasında kapalı; Mal Kabul / Stok Tükendi akışında açık başlar.
    _addToStock = widget.initialAddToStock ?? !widget.isNewRegistration;
  }

  LabelFormat _formatFromSettings(DualPrinterSettings prefs) {
    switch (prefs.labelSize) {
      case ThermalLabelSize.s100x70:
        return LabelFormat.largeBox1D;
      case ThermalLabelSize.s40x20:
        return LabelFormat.miniLabel1D;
      case ThermalLabelSize.custom:
        return LabelFormat.customSize;
      default:
        return LabelFormat.smallPart2D;
    }
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _customWidthController.dispose();
    _customHeightController.dispose();
    super.dispose();
  }

  void _updateQuantity(int newQty) {
    if (newQty < 1) newQty = 1;
    if (newQty > 999) newQty = 999;
    setState(() {
      _quantity = newQty;
      _quantityController.text = _quantity.toString();
    });
    HapticFeedback.selectionClick();
  }

  ThermalLabelSpec _resolveActiveSpec(DualPrinterSettings prefs) {
    switch (_selectedFormat) {
      case LabelFormat.largeBox1D:
        return const ThermalLabelSpec(
          widthMm: 100,
          heightMm: 70,
          symbology: LabelSymbology.linear1D,
        );
      case LabelFormat.smallPart2D:
        return const ThermalLabelSpec(
          widthMm: 60,
          heightMm: 40,
          symbology: LabelSymbology.qr2D,
        );
      case LabelFormat.miniLabel1D:
        return const ThermalLabelSpec(
          widthMm: 40,
          heightMm: 20,
          symbology: LabelSymbology.linear1D,
        );
      case LabelFormat.customSize:
        final w = double.tryParse(
              _customWidthController.text.replaceAll(',', '.').trim(),
            ) ??
            prefs.customWidthMm;
        final h = double.tryParse(
              _customHeightController.text.replaceAll(',', '.').trim(),
            ) ??
            prefs.customHeightMm;
        return ThermalLabelSpec(
          widthMm: w,
          heightMm: h,
          symbology: prefs.labelSymbology,
        ).clamped();
    }
  }

  void _applyCustomSize() {
    final w = double.tryParse(
          _customWidthController.text.replaceAll(',', '.').trim(),
        ) ??
        60;
    final h = double.tryParse(
          _customHeightController.text.replaceAll(',', '.').trim(),
        ) ??
        40;
    ref
        .read(dualPrinterSettingsProvider.notifier)
        .setCustomDimensions(widthMm: w, heightMm: h);
    setState(() {});
  }

  Future<SparePart> _resolveServerPart(SparePart initial) async {
    if (initial.id != null) return initial;

    final currentParts = ref.read(sparePartsProvider).value ?? const [];
    for (final p in currentParts) {
      if (p.id == null) continue;
      if ((initial.barcode != null &&
              initial.barcode!.isNotEmpty &&
              p.barcode == initial.barcode) ||
          (initial.oemCode != null &&
              initial.oemCode!.isNotEmpty &&
              p.oemCode == initial.oemCode) ||
          p.name == initial.name) {
        return p;
      }
    }

    try {
      final query = initial.barcode ?? initial.oemCode ?? initial.name;
      final fetched = await ref
          .read(sparePartRepositoryProvider)
          .getSpareParts(query: query, limit: 5);
      for (final p in fetched) {
        if (p.id == null) continue;
        if ((initial.barcode != null && p.barcode == initial.barcode) ||
            (initial.oemCode != null && p.oemCode == initial.oemCode) ||
            p.name == initial.name) {
          return p;
        }
      }
      if (fetched.isNotEmpty) return fetched.first;
    } catch (_) {}

    return initial;
  }

  Future<void> _handleGenerateAutoBarcode() async {
    if (_isGeneratingBarcode) return;
    setState(() => _isGeneratingBarcode = true);
    try {
      final resolved = await _resolveServerPart(_workingPart);
      final generated = PrinterService.generateOnParBarcode(
        partId: resolved.id,
      );
      final updated = resolved.copyWith(barcode: generated);
      if (resolved.id != null) {
        await ref.read(sparePartsProvider.notifier).updatePart(updated);
        ref.invalidate(sparePartsProvider);
      }
      if (mounted) {
        setState(() => _workingPart = updated);
        AppSnackBar.showSuccess(
          context,
          'Otomatik barkod üretildi ve kaydedildi: $generated',
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Barkod üretilemedi: ${DioErrorHandler.getErrorMessage(e)}');
      }
    } finally {
      if (mounted) setState(() => _isGeneratingBarcode = false);
    }
  }

  Future<bool> _applyStockAdditionIfNeeded(SparePart targetPart) async {
    if (!_addToStock) return false;
    try {
      final resolved = await _resolveServerPart(targetPart);
      if (resolved.id == null) return false;

      final updatedPart = resolved.copyWith(
        stockQuantity: resolved.stockQuantity + _quantity,
      );
      await ref.read(sparePartsProvider.notifier).updatePart(updatedPart);
      ref.invalidate(sparePartsProvider);
      ref.invalidate(brandSummaryProvider);
      ref.invalidate(brandPartsProvider);
      return true;
    } catch (e) {
      debugPrint('[PrintLabelBottomSheet] Stok güncelleme hatası: $e');
      return false;
    }
  }

  String _resolveBarcodeString(SparePart p) {
    if (p.barcode != null && p.barcode!.trim().isNotEmpty) {
      return p.barcode!.trim();
    }
    if (p.oemCode != null && p.oemCode!.trim().isNotEmpty) {
      return p.oemCode!.trim();
    }
    if (p.id != null && p.id!.trim().isNotEmpty) {
      return 'ONPAR-${p.id!.trim().padLeft(6, '0')}';
    }
    return 'ONPAR-000001';
  }

  /// Çift Motorlu Garantili Baskı:
  /// Motor A (Win32 RAW TSPL -> Paylaşım -> TCP/IP) -> Başarısız olursa otomatik Motor B (203 DPI PDF/GDI)
  Future<void> _handleGuaranteedDualEnginePrint() async {
    if (_isPrinting) return;
    if (_selectedFormat == LabelFormat.customSize) {
      _applyCustomSize();
    }
    setState(() => _isPrinting = true);
    HapticFeedback.mediumImpact();

    final printerPrefs = ref.read(dualPrinterSettingsProvider);
    final activeSpec = _resolveActiveSpec(printerPrefs);
    final targetPart = await _resolveServerPart(_workingPart);
    final barcodeToPrint = _resolveBarcodeString(targetPart);
    final vehicleText = targetPart.compatibleVehicles.isNotEmpty
        ? targetPart.compatibleVehicles.join(', ')
        : 'Genel';

    bool printSuccess = false;
    try {
      printSuccess = await PrinterService.printThermalLabelDirect(
        settings: printerPrefs,
        spec: activeSpec,
        partName: targetPart.name,
        oemCode: targetPart.oemCode ?? '-',
        barcodeData: barcodeToPrint,
        brand: targetPart.brand ?? 'Belirtilmemis',
        compatibleVehicles: vehicleText,
        location: targetPart.location,
        sellPrice: targetPart.sellPrice,
        showPrice: printerPrefs.showPriceOnLabel,
        quantity: _quantity,
        allowPdfGdiFallback: true,
      );
    } catch (e) {
      debugPrint('[PrintLabelBottomSheet] Yazdırma istisnası: $e');
      printSuccess = false;
    }

    final stockUpdated = await _applyStockAdditionIfNeeded(targetPart);

    if (!mounted) return;
    setState(() => _isPrinting = false);

    final report = PrinterService.lastPrintReport;
    if (printSuccess) {
      Navigator.pop(context);
      final via = report != null
          ? ' (${report.transportUsed} → ${report.target})'
          : '';
      AppSnackBar.showSuccess(
        null,
        '$_quantity Adet (${activeSpec.sizeLabel}) Etiket Basıldı$via${stockUpdated ? ' ve Stoğa Eklendi!' : '.'}',
      );
    } else {
      final detail = report != null && report.attemptLogs.isNotEmpty
          ? '\nDetay: ${report.attemptLogs.last}'
          : '';
      if (_addToStock && stockUpdated) {
        Navigator.pop(context);
        AppSnackBar.showWarning(
          null,
          'Yazıcı bağlantı hatası! ($_quantity adet ürün STOĞA EKLENDİ)$detail',
        );
      } else {
        AppSnackBar.showError(
          context,
          'Yazıcı bağlantı hatası!$detail',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final printerPrefs = ref.watch(dualPrinterSettingsProvider);
    final printersAsync = ref.watch(availableSystemPrintersProvider);
    final activeSpec = _resolveActiveSpec(printerPrefs);
    final hasNoBarcode =
        _workingPart.barcode == null || _workingPart.barcode!.trim().isEmpty;

    return Center(
      heightFactor: 1.0,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 660),
        decoration: BoxDecoration(
          color: AppColors.surface(context),
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(ErpTheme.modalRadius),
          ),
          border: Border.all(color: AppColors.border(context), width: 1),
        ),
        padding: EdgeInsets.only(bottom: bottomInset),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildTopHandle(context),
                _buildHeader(context, printerPrefs, printersAsync),
                Divider(height: 1, thickness: 1, color: AppColors.border(context)),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildThermalPrinterSelector(
                        context,
                        printerPrefs,
                        printersAsync,
                      ),
                      const SizedBox(height: 8),
                      const SizedBox(
                        width: double.infinity,
                        child: ThermalConnectionModeSelector(compact: true),
                      ),
                      const SizedBox(height: 12),
                      _buildProductSummaryCard(context, hasNoBarcode),
                      const SizedBox(height: 14),
                      _buildSectionTitle(
                        context,
                        title: 'ETİKET BOYUTU & FORMATI',
                        badge: 'Motor A (TSPL) + Motor B (203 DPI PDF/GDI)',
                      ),
                      const SizedBox(height: 8),
                      _buildLabelFormatSelector(context),
                      if (_selectedFormat == LabelFormat.customSize) ...[
                        const SizedBox(height: 8),
                        _buildCustomSizeRow(context, printerPrefs),
                      ],
                      const SizedBox(height: 12),
                      _buildLivePreview(
                        context,
                        activeSpec,
                        printerPrefs.showPriceOnLabel,
                      ),
                      const SizedBox(height: 8),
                      Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Etikette Satış Fiyatını Göster (₺)',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                          subtitle: Text(
                            'Raf / perakende kutu etiketinde KDV dahil satış fiyatını basar',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textTertiary(context),
                            ),
                          ),
                          value: printerPrefs.showPriceOnLabel,
                          activeThumbColor: AppColors.energeticOrange,
                          onChanged: (val) => ref
                              .read(dualPrinterSettingsProvider.notifier)
                              .setShowPriceOnLabel(val),
                        ),
                      ),
                      Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Basılan Adet Kadar Stoğa Ekle',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                          subtitle: Text(
                            widget.isNewRegistration
                                ? 'Ürün yeni kaydedildiği için bu seçenek kapalı.'
                                : 'Gelen malları içeri alırken kullanın.',
                            style: TextStyle(
                              fontSize: 11,
                              color: widget.isNewRegistration
                                  ? AppColors.warningAmber
                                  : AppColors.textTertiary(context),
                            ),
                          ),
                          value: _addToStock,
                          activeThumbColor: AppColors.successGreen,
                          onChanged: (val) => setState(() => _addToStock = val),
                        ),
                      ),
                      Divider(color: AppColors.border(context)),
                      const SizedBox(height: 6),
                      _buildSectionTitle(
                        context,
                        title: 'BASKI ADEDİ',
                        badge:
                            'Mevcut Stok: ${_workingPart.stockQuantity} Adet',
                      ),
                      const SizedBox(height: 8),
                      _buildQuantityInput(context),
                      const SizedBox(height: 16),
                      _buildActionButtons(context, printerPrefs),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopHandle(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: 10, bottom: 6),
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: AppColors.borderStrong(context),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    DualPrinterSettings prefs,
    AsyncValue<List<Printer>> printersAsync,
  ) {
    final printers = printersAsync.value ?? const <Printer>[];
    final detected = PrinterService.matchSavedPrinter(
          printers,
          url: prefs.thermalPrinterUrl,
          name: prefs.thermalPrinterName,
        ) ??
        PrinterService.detectThermalPrinter(printers);
    final displayPrinterName =
        detected?.name ?? prefs.thermalPrinterName ?? 'PalmX DXP-400 / 4BARCODE 4B-2074C';
    final isOnline = detected != null ? detected.isAvailable : true;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.corporateNavy,
              borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
            ),
            child: const Icon(
              Icons.print_rounded,
              color: AppColors.energeticOrange,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Termal Etiket Yazdır',
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary(context),
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: isOnline
                            ? AppColors.successGreen
                            : AppColors.warningAmber,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '$displayPrinterName ${isOnline ? "Çevrimiçi" : "Beklemede"} • Çift Motor (TSPL + GDI)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.pop(context),
            tooltip: 'Kapat',
            icon: Icon(
              Icons.close_rounded,
              color: AppColors.textSecondary(context),
              size: 20,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildThermalPrinterSelector(
    BuildContext context,
    DualPrinterSettings prefs,
    AsyncValue<List<Printer>> printersAsync,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.bg(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.usb_rounded,
            size: 17,
            color: AppColors.energeticOrange,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: printersAsync.when(
              data: (printers) {
                if (printers.isEmpty) {
                  return Text(
                    'Hedef Yazıcı: ${prefs.thermalPrinterName ?? "PalmX"} (\\\\127.0.0.1\\${prefs.thermalShareName})',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary(context),
                    ),
                  );
                }

                final matched = PrinterService.matchSavedPrinter(
                  printers,
                  url: prefs.thermalPrinterUrl,
                  name: prefs.thermalPrinterName,
                );

                return DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    isDense: true,
                    value: matched?.url,
                    hint: Text(
                      'Termal Yazıcı Seçin (4BARCODE / PalmX DXP-400)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                    items: printers.map((p) {
                      final isThermal =
                          PrinterService.isThermalPrinterName(p.name);
                      return DropdownMenuItem<String>(
                        value: p.url,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isThermal
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                            if (isThermal)
                              Container(
                                margin: const EdgeInsets.only(left: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.energeticOrange
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'TERMAL',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.energeticOrange,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    }).toList(),
                    onChanged: (selectedUrl) {
                      if (selectedUrl == null) return;
                      final chosen = printers
                          .where((p) => p.url == selectedUrl)
                          .firstOrNull;
                      if (chosen != null) {
                        ref
                            .read(dualPrinterSettingsProvider.notifier)
                            .setThermalPrinter(chosen);
                      }
                    },
                  ),
                );
              },
              loading: () => const LinearProgressIndicator(minHeight: 2),
              error: (_, _) => Text(
                'TSPL Hedef: \\\\127.0.0.1\\${prefs.thermalShareName}',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Yazıcı Listesini Yenile',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.refresh_rounded, size: 17),
            onPressed: () => ref.invalidate(availableSystemPrintersProvider),
          ),
        ],
      ),
    );
  }

  Widget _buildProductSummaryCard(BuildContext context, bool hasNoBarcode) {
    final oem = _workingPart.oemCode?.isNotEmpty == true
        ? _workingPart.oemCode!
        : 'N/A';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bg(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _workingPart.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ErpCodePill(text: 'OEM: $oem'),
            ],
          ),
          if (hasNoBarcode) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Bu parçada kayıtlı barkod yok.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.warningAmber,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed:
                      _isGeneratingBarcode ? null : _handleGenerateAutoBarcode,
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    side: BorderSide(
                      color: AppColors.energeticOrange.withValues(alpha: 0.6),
                    ),
                  ),
                  icon: _isGeneratingBarcode
                      ? const SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(
                          Icons.auto_awesome_rounded,
                          size: 15,
                          color: AppColors.energeticOrange,
                        ),
                  label: const Text(
                    'Otomatik Barkod Üret (ONPAR)',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionTitle(
    BuildContext context, {
    required String title,
    required String badge,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: AppColors.textTertiary(context),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          badge,
          style: ErpTheme.tabular(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary(context),
          ),
        ),
      ],
    );
  }

  Widget _buildLabelFormatSelector(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildFormatCard(
                context,
                format: LabelFormat.largeBox1D,
                title: 'Koli Etiketi',
                dimensions: '100 × 70 mm',
                barcodeType: '1D Code128',
                subtitle: 'Koli & Dış Sevkiyat',
                isSelected: _selectedFormat == LabelFormat.largeBox1D,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildFormatCard(
                context,
                format: LabelFormat.smallPart2D,
                title: 'Raf / Poşet',
                dimensions: '60 × 40 mm',
                barcodeType: '2D QR',
                subtitle: 'Tekli Kutu & Poşet',
                isSelected: _selectedFormat == LabelFormat.smallPart2D,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _buildFormatCard(
                context,
                format: LabelFormat.miniLabel1D,
                title: 'Mini Barkod',
                dimensions: '40 × 20 mm',
                barcodeType: '1D Mini',
                subtitle: 'Küçük Civata / Sensör',
                isSelected: _selectedFormat == LabelFormat.miniLabel1D,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildFormatCard(
                context,
                format: LabelFormat.customSize,
                title: 'Özel Ölçü',
                dimensions: '20–118 mm',
                barcodeType: 'Serbest',
                subtitle: 'Özel rulo genişliği',
                isSelected: _selectedFormat == LabelFormat.customSize,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCustomSizeRow(
    BuildContext context,
    DualPrinterSettings prefs,
  ) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.bg(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _customWidthController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                isDense: true,
                labelText: 'Genişlik (mm)',
                suffixText: 'mm',
              ),
              onSubmitted: (_) => _applyCustomSize(),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Text('×', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          Expanded(
            child: TextField(
              controller: _customHeightController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                isDense: true,
                labelText: 'Yükseklik (mm)',
                suffixText: 'mm',
              ),
              onSubmitted: (_) => _applyCustomSize(),
            ),
          ),
          const SizedBox(width: 8),
          SegmentedButton<LabelSymbology>(
            segments: const [
              ButtonSegment(value: LabelSymbology.linear1D, label: Text('1D')),
              ButtonSegment(value: LabelSymbology.qr2D, label: Text('QR')),
            ],
            selected: {prefs.labelSymbology},
            onSelectionChanged: (s) {
              ref
                  .read(dualPrinterSettingsProvider.notifier)
                  .setLabelSymbology(s.first);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildFormatCard(
    BuildContext context, {
    required LabelFormat format,
    required String title,
    required String dimensions,
    required String barcodeType,
    required String subtitle,
    required bool isSelected,
  }) {
    return InkWell(
      onTap: () {
        setState(() => _selectedFormat = format);
        final notifier = ref.read(dualPrinterSettingsProvider.notifier);
        if (format == LabelFormat.largeBox1D) {
          notifier.setDefaultTemplate(ThermalLabelTemplate.box100x70Code128);
        } else if (format == LabelFormat.smallPart2D) {
          notifier.setDefaultTemplate(ThermalLabelTemplate.roll58x40Qr);
        } else if (format == LabelFormat.miniLabel1D) {
          notifier.setLabelSize(ThermalLabelSize.s40x20);
          notifier.setLabelSymbology(LabelSymbology.linear1D);
        } else {
          notifier.setLabelSize(ThermalLabelSize.custom);
        }
        HapticFeedback.selectionClick();
      },
      borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.energeticOrange.withValues(alpha: 0.08)
              : AppColors.surface(context),
          borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
          border: Border.all(
            color: isSelected
                ? AppColors.energeticOrange
                : AppColors.border(context),
            width: isSelected ? 1.8 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                ),
                Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected
                        ? AppColors.energeticOrange
                        : Colors.transparent,
                    border: Border.all(
                      color: isSelected
                          ? AppColors.energeticOrange
                          : AppColors.borderStrong(context),
                      width: 1.6,
                    ),
                  ),
                  child: isSelected
                      ? const Icon(Icons.check, size: 11, color: Colors.white)
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 3),
            Row(
              children: [
                Text(
                  dimensions,
                  style: ErpTheme.tabular(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary(context),
                  ),
                ),
                const SizedBox(width: 5),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppColors.energeticOrange.withValues(alpha: 0.16)
                        : AppColors.bg(context),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    barcodeType,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: isSelected
                          ? AppColors.energeticOrange
                          : AppColors.textTertiary(context),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: AppColors.textTertiary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLivePreview(
    BuildContext context,
    ThermalLabelSpec spec,
    bool showPrice,
  ) {
    final vehicleModelText = _workingPart.compatibleVehicles.isNotEmpty
        ? _workingPart.compatibleVehicles.join(', ')
        : 'Genel';
    final barcodeToPrint = _resolveBarcodeString(_workingPart);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle(
          context,
          title: 'CANLI ETİKET ÖNİZLEMESİ',
          badge: spec.displayLabel,
        ),
        const SizedBox(height: 6),
        ThermalLabel40x58Widget(
          partName: _workingPart.name,
          oemCode: _workingPart.oemCode ?? '-',
          compatibleVehicles: vehicleModelText,
          qrData: barcodeToPrint,
          brand: _workingPart.brand,
          location: _workingPart.location,
          sellPrice: _workingPart.sellPrice,
          showPrice: showPrice,
          spec: spec,
        ),
      ],
    );
  }

  Widget _buildQuantityInput(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              borderRadius: BorderRadius.circular(ErpTheme.inputRadius),
              border: Border.all(color: AppColors.borderStrong(context)),
            ),
            child: Row(
              children: [
                IconButton(
                  onPressed:
                      _quantity > 1 ? () => _updateQuantity(_quantity - 1) : null,
                  icon: const Icon(Icons.remove, size: 18),
                  visualDensity: VisualDensity.compact,
                ),
                Expanded(
                  child: TextField(
                    controller: _quantityController,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    style: ErpTheme.tabular(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary(context),
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: EdgeInsets.zero,
                    ),
                    onChanged: (val) {
                      final parsed = int.tryParse(val);
                      if (parsed != null && parsed > 0) {
                        setState(() => _quantity = parsed);
                      }
                    },
                  ),
                ),
                IconButton(
                  onPressed: () => _updateQuantity(_quantity + 1),
                  icon: const Icon(Icons.add, size: 18),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        _buildPresetChip(context, '+5', 5),
        const SizedBox(width: 6),
        _buildPresetChip(context, '+10', 10),
        const SizedBox(width: 6),
        _buildStockMatchChip(context),
      ],
    );
  }

  Widget _buildPresetChip(BuildContext context, String label, int addCount) {
    return OutlinedButton(
      onPressed: () => _updateQuantity(_quantity + addCount),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(44, 42),
        padding: const EdgeInsets.symmetric(horizontal: 10),
      ),
      child: Text(
        label,
        style: ErpTheme.tabular(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary(context),
        ),
      ),
    );
  }

  Widget _buildStockMatchChip(BuildContext context) {
    final stock = _workingPart.stockQuantity;
    return OutlinedButton(
      onPressed: stock > 0 ? () => _updateQuantity(stock) : null,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 42),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        side: BorderSide(color: AppColors.warningAmber.withValues(alpha: 0.45)),
        backgroundColor: AppColors.warningAmber.withValues(alpha: 0.08),
      ),
      child: Text(
        'Stok ($stock)',
        style: ErpTheme.tabular(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: AppColors.warningAmber,
        ),
      ),
    );
  }

  Widget _buildActionButtons(
    BuildContext context,
    DualPrinterSettings printerPrefs,
  ) {
    final targetName =
        printerPrefs.thermalPrinterName ?? '4BARCODE / PalmX DXP-400';

    return SizedBox(
      height: 46,
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: _isPrinting ? null : _handleGuaranteedDualEnginePrint,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.energeticOrange,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
          ),
        ),
        icon: _isPrinting
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.print_rounded, size: 19),
        label: Text(
          _isPrinting
              ? 'Yazıcıya Gönderiliyor...'
              : 'Etiket Yazdır ($targetName)',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}
