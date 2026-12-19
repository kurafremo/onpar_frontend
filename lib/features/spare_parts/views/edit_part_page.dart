import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/spare_part_model.dart';
import '../providers/spare_part_provider.dart';
import '../providers/supplier_provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/hardware_barcode_service.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/widgets/print_label_modal_sheet.dart';

class EditPartPage extends ConsumerStatefulWidget {
  final SparePart part;

  /// Evrensel Barkod Modalından gelindiğinde okutulan 1D/2D kod (boş Barkod / OEM alanlarına yazılır)
  final String? initialScannedCode;

  /// Barkod modalındaki "[2] Stoğa Ekle" akışı: kaydettikten sonra etiket basım ekranını otomatik aç.
  final bool openLabelSheetAfterSave;

  const EditPartPage({
    super.key,
    required this.part,
    this.initialScannedCode,
    this.openLabelSheetAfterSave = false,
  });

  @override
  ConsumerState<EditPartPage> createState() => _EditPartPageState();
}

class _EditPartPageState extends ConsumerState<EditPartPage> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _nameController;
  late TextEditingController _oemController;
  late TextEditingController _barcodeController;
  late TextEditingController _brandController;
  late TextEditingController _vehiclesController;
  late TextEditingController _locationController;
  late TextEditingController _buyPriceController;
  late TextEditingController _sellPriceController;
  late TextEditingController _stockController;
  late TextEditingController _criticalStockController;

  String? _selectedSupplierId;
  bool _isLoading = false;
  VoidCallback? _unregisterBarcodeHandler;

  /// Altta açık kalan sayfanın (ör. Yeni Parça) modal engeli kapanışta geri verilir.
  bool _modalWasSuppressed = false;

  @override
  void initState() {
    super.initState();
    _modalWasSuppressed = HardwareBarcodeService().isGlobalModalSuppressed;
    HardwareBarcodeService().isGlobalModalSuppressed = true;
    _selectedSupplierId = widget.part.supplierId;
    _nameController = TextEditingController(text: widget.part.name);
    _oemController = TextEditingController(text: widget.part.oemCode ?? '');
    _barcodeController = TextEditingController(text: widget.part.barcode ?? '');
    _brandController = TextEditingController(text: widget.part.brand ?? '');
    _vehiclesController = TextEditingController(
      text: widget.part.compatibleVehicles.join(', '),
    );
    _locationController =
        TextEditingController(text: widget.part.location ?? '');
    _buyPriceController = TextEditingController(
      text: widget.part.buyPrice.toStringAsFixed(2),
    );
    _sellPriceController = TextEditingController(
      text: widget.part.sellPrice.toStringAsFixed(2),
    );
    _stockController = TextEditingController(
      text: widget.part.stockQuantity.toString(),
    );
    _criticalStockController = TextEditingController(
      text: widget.part.criticalStockLevel.toString(),
    );

    final scanned = widget.initialScannedCode?.trim();
    if (scanned != null && scanned.isNotEmpty) {
      if (_barcodeController.text.trim().isEmpty) {
        _barcodeController.text = scanned;
      }
      if (_oemController.text.trim().isEmpty) {
        _oemController.text = scanned;
      }
    }

    _unregisterBarcodeHandler = HardwareBarcodeService().registerScopedHandler(
      debugLabel: 'Parça Düzenleme',
      contextGetter: () => context,
      onBarcode: (scannedBarcode) {
        if (!mounted) return false;
        // Parça Düzenleme formunda Barkod/OEM kutusu odaklıyken veya başka kutuda yazılmıyorken doğrudan barkodu güncelle.
        final code = scannedBarcode.trim();
        setState(() {
          _barcodeController.text = code;
          if (_oemController.text.trim().isEmpty) {
            _oemController.text = code;
          }
        });
        AppSnackBar.showSuccess(context, 'Barkod güncellendi: $code');
        return true;
      },
    );
  }

  @override
  void dispose() {
    _unregisterBarcodeHandler?.call();
    HardwareBarcodeService().isGlobalModalSuppressed = _modalWasSuppressed;
    _nameController.dispose();
    _oemController.dispose();
    _barcodeController.dispose();
    _brandController.dispose();
    _vehiclesController.dispose();
    _locationController.dispose();
    _buyPriceController.dispose();
    _sellPriceController.dispose();
    _stockController.dispose();
    _criticalStockController.dispose();
    super.dispose();
  }

  Future<void> _submitForm() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final vehiclesList = _vehiclesController.text
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();

      final updatedPart = widget.part.copyWith(
        name: _nameController.text.trim(),
        oemCode: _oemController.text.trim().isEmpty
            ? null
            : _oemController.text.trim(),
        barcode: _barcodeController.text.trim().isEmpty
            ? null
            : _barcodeController.text.trim(),
        brand: _brandController.text.trim().isEmpty
            ? null
            : _brandController.text.trim(),
        location: _locationController.text.trim().isEmpty
            ? null
            : _locationController.text.trim(),
        compatibleVehicles: vehiclesList,
        buyPrice: double.tryParse(
              _buyPriceController.text.replaceAll(',', '.').trim(),
            ) ??
            widget.part.buyPrice,
        sellPrice: double.tryParse(
              _sellPriceController.text.replaceAll(',', '.').trim(),
            ) ??
            widget.part.sellPrice,
        stockQuantity:
            int.tryParse(_stockController.text.trim()) ?? widget.part.stockQuantity,
        criticalStockLevel:
            int.tryParse(_criticalStockController.text.trim()) ??
                widget.part.criticalStockLevel,
        supplierId: _selectedSupplierId,
      );

      await ref.read(sparePartsProvider.notifier).updatePart(updatedPart);

      if (!mounted) return;
      Navigator.pop(context);
      final rootCtx = rootNavigatorKey.currentContext;
      if (rootCtx != null && rootCtx.mounted) {
        AppSnackBar.showSuccess(rootCtx, 'Parça başarıyla güncellendi!');
        if (widget.openLabelSheetAfterSave) {
          // Stok zaten bu formda güncellendi -> etiket ekranında "stoğa ekle" kapalı başlar.
          final added = updatedPart.stockQuantity - widget.part.stockQuantity;
          await PrintLabelBottomSheet.show(
            rootCtx,
            part: updatedPart,
            initialAddToStock: false,
            initialQuantity: added > 0 ? added : 1,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          'Güncelleme başarısız: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final suppliersAsync = ref.watch(supplierProvider);

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Parça Kartını Düzenle'),
        actions: [
          IconButton(
            icon: const Icon(Icons.print_outlined),
            tooltip: 'Etiket Yazdır',
            onPressed: () =>
                PrintLabelBottomSheet.show(context, part: widget.part),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface(context),
                    borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                    border: Border.all(color: AppColors.border(context)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TEMEL BİLGİLER',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: AppColors.textTertiary(context),
                        ),
                      ),
                      const SizedBox(height: 12),
                      suppliersAsync.when(
                        data: (suppliers) {
                          if (suppliers.isEmpty) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: DropdownButtonFormField<String>(
                              initialValue: _selectedSupplierId,
                              decoration: const InputDecoration(
                                labelText: 'Tedarikçi (Toptancı)',
                                prefixIcon: Icon(
                                  Icons.local_shipping_outlined,
                                  size: 18,
                                ),
                              ),
                              items: [
                                const DropdownMenuItem<String>(
                                  value: null,
                                  child: Text('Tedarikçi Seçilmedi'),
                                ),
                                ...suppliers.map((supplier) {
                                  return DropdownMenuItem(
                                    value: supplier.id,
                                    child: Text(supplier.name),
                                  );
                                }),
                              ],
                              onChanged: (value) =>
                                  setState(() => _selectedSupplierId = value),
                            ),
                          );
                        },
                        loading: () => const SizedBox.shrink(),
                        error: (_, _) => const SizedBox.shrink(),
                      ),
                      TextFormField(
                        controller: _nameController,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Parça Adı *',
                        ),
                        validator: (val) => val == null || val.isEmpty
                            ? 'Boş bırakılamaz'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _oemController,
                              textInputAction: TextInputAction.next,
                              style: ErpTheme.tabular(
                                fontSize: 13.5,
                                fontFamily: 'Consolas',
                                color: AppColors.textPrimary(context),
                              ),
                              decoration: const InputDecoration(
                                labelText: 'OEM Kodu',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _barcodeController,
                              textInputAction: TextInputAction.next,
                              style: ErpTheme.tabular(
                                fontSize: 13.5,
                                fontFamily: 'Consolas',
                                color: AppColors.textPrimary(context),
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Barkod',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _brandController,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'Marka',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _locationController,
                              textInputAction: TextInputAction.next,
                              style: ErpTheme.tabular(
                                fontSize: 13.5,
                                color: AppColors.textPrimary(context),
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Raf Konumu',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _vehiclesController,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Uyumlu Araçlar',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface(context),
                    borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                    border: Border.all(color: AppColors.border(context)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'FİYAT VE STOK MİKTARI',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: AppColors.textTertiary(context),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _buyPriceController,
                              textInputAction: TextInputAction.next,
                              style: ErpTheme.tabular(
                                fontSize: 14,
                                color: AppColors.textPrimary(context),
                              ),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Alış Fiyatı (₺)',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _sellPriceController,
                              textInputAction: TextInputAction.next,
                              style: ErpTheme.tabular(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary(context),
                              ),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Satış Fiyatı (₺)',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _stockController,
                              textInputAction: TextInputAction.next,
                              style: ErpTheme.tabular(
                                fontSize: 14,
                                color: AppColors.textPrimary(context),
                              ),
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Stok Miktarı',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _criticalStockController,
                              textInputAction: TextInputAction.done,
                              style: ErpTheme.tabular(
                                fontSize: 14,
                                color: AppColors.textPrimary(context),
                              ),
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Kritik Sınır',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                SizedBox(
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: _isLoading ? null : _submitForm,
                    icon: _isLoading
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(Icons.save_outlined, size: 18),
                    label: const Text('Değişiklikleri Kaydet'),
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
