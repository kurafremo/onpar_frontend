// lib/features/spare_parts/views/add_part_page.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/hardware_barcode_service.dart';
import '../../../core/services/printer_service.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/network/dio_error_handler.dart';
import '../models/spare_part_model.dart';
import '../providers/spare_part_provider.dart';
import '../providers/supplier_provider.dart';
import '../../../core/widgets/print_label_modal_sheet.dart';

class AddPartPage extends ConsumerStatefulWidget {
  final String? initialBarcode;
  const AddPartPage({super.key, this.initialBarcode});

  @override
  ConsumerState<AddPartPage> createState() => _AddPartPageState();
}

class _AddPartPageState extends ConsumerState<AddPartPage> {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _oemController = TextEditingController();
  final _barcodeController = TextEditingController();
  final _brandController = TextEditingController();
  final _vehiclesController = TextEditingController();
  final _locationController = TextEditingController();
  final _buyPriceController = TextEditingController();
  final _sellPriceController = TextEditingController();
  final _criticalStockController = TextEditingController(text: '5');

  String? _selectedSupplierId;
  bool _isLoading = false;
  bool _isAiLoading = false;
  bool _barcodeHighlighted = false;
  VoidCallback? _unregisterBarcodeHandler;
  Timer? _highlightTimer;

  @override
  void initState() {
    super.initState();
    HardwareBarcodeService().isGlobalModalSuppressed = true;

    if (widget.initialBarcode != null && widget.initialBarcode!.isNotEmpty) {
      final initialCode = widget.initialBarcode!.trim();
      _barcodeController.text = initialCode;
      // Saf 13 haneli EAN barkodu değilse OEM kodu formatı olarak OEM alanını da destekle
      if (!PrinterService.isValidEan13(initialCode)) {
        _oemController.text = initialCode;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _fetchAiSmartBarcode();
      });
    }

    _unregisterBarcodeHandler = HardwareBarcodeService().registerScopedHandler(
      debugLabel: 'Yeni Parça Kartı',
      contextGetter: () => context,
      onBarcode: (scannedBarcode) {
        if (!mounted) return false;
        // Yeni Parça Ekleme sayfasındayken barkod kutusuna tıklamaya gerek kalmadan
        // okutulan barkod doğrudan Barkod alanını günceller.
        final code = scannedBarcode.trim();
        setState(() {
          _barcodeController.text = code;
          if (_oemController.text.trim().isEmpty &&
              !PrinterService.isValidEan13(code)) {
            _oemController.text = code;
          }
          _barcodeHighlighted = true;
        });
        _highlightTimer?.cancel();
        _highlightTimer = Timer(const Duration(milliseconds: 1400), () {
          if (mounted) setState(() => _barcodeHighlighted = false);
        });

        AppSnackBar.showSuccess(
          context,
          'Barkod okundu: $code',
          behavior: SnackBarBehavior.fixed,
        );
        if (_nameController.text.trim().isEmpty && !_isAiLoading) {
          _fetchAiSmartBarcode();
        }
        return true;
      },
    );
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _unregisterBarcodeHandler?.call();
    HardwareBarcodeService().isGlobalModalSuppressed = false;

    _nameController.dispose();
    _oemController.dispose();
    _barcodeController.dispose();
    _brandController.dispose();
    _vehiclesController.dispose();
    _locationController.dispose();
    _buyPriceController.dispose();
    _sellPriceController.dispose();
    _criticalStockController.dispose();
    super.dispose();
  }

  Future<void> _scanBarcodeWithCamera() async {
    try {
      final res = await HardwareBarcodeService().scanWithCamera(context);
      if (!mounted) return;
      if (res != null && res.isNotEmpty) {
        setState(() {
          _barcodeController.text = res;
        });
        HapticFeedback.mediumImpact();
        SystemSound.play(SystemSoundType.click);
        AppSnackBar.showSuccess(
          context,
          'Barkod kameradan okundu: $res',
          behavior: SnackBarBehavior.fixed,
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          'Kamera açılırken bir hata oluştu.',
          behavior: SnackBarBehavior.fixed,
        );
      }
    }
  }

  Future<void> _fetchAiSmartBarcode() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final barcode = _barcodeController.text.trim();
    final name = _nameController.text.trim();

    if (barcode.isEmpty && name.isEmpty) {
      AppSnackBar.showWarning(
        context,
        'Otomatik analiz için önce bir barkod okutun veya parça adı girin.',
        behavior: SnackBarBehavior.fixed,
      );
      return;
    }

    setState(() => _isAiLoading = true);

    try {
      final repo = ref.read(sparePartRepositoryProvider);
      final data = await repo.fetchAiSmartBarcode(
        barcode.isNotEmpty ? barcode : name,
        promptHint: name.isNotEmpty ? name : null,
      );
      if (!mounted) return;

      setState(() {
        if (data['brand'] != null && data['brand'].toString().isNotEmpty) {
          _brandController.text = data['brand'].toString();
        }
        if (data['oem_code'] != null &&
            data['oem_code'].toString().isNotEmpty) {
          _oemController.text = data['oem_code'].toString();
        }
        final partTitle = data['name'] ?? data['product_type'];
        if (partTitle != null && partTitle.toString().isNotEmpty) {
          if (_nameController.text.trim().isEmpty ||
              _nameController.text == barcode) {
            _nameController.text = partTitle.toString();
          }
        }
        if (data['model'] != null && data['model'].toString().isNotEmpty) {
          _vehiclesController.text = data['model'].toString();
        } else if (data['compatible_vehicles'] != null &&
            data['compatible_vehicles'] is List) {
          final vehicles = (data['compatible_vehicles'] as List)
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .join(', ');
          if (vehicles.isNotEmpty) {
            _vehiclesController.text = vehicles;
          }
        }
        if (data['estimated_buy_price'] != null) {
          final buyP =
              num.tryParse(data['estimated_buy_price'].toString()) ?? 0;
          if (buyP > 0 &&
              (_buyPriceController.text.isEmpty ||
                  _buyPriceController.text == '0')) {
            _buyPriceController.text = buyP.toStringAsFixed(2);
          }
        }
        if (data['estimated_sell_price'] != null) {
          final sellP =
              num.tryParse(data['estimated_sell_price'].toString()) ?? 0;
          if (sellP > 0 &&
              (_sellPriceController.text.isEmpty ||
                  _sellPriceController.text == '0')) {
            _sellPriceController.text = sellP.toStringAsFixed(2);
          }
        }
      });

      HapticFeedback.mediumImpact();
      if (mounted) {
        AppSnackBar.showSuccess(
          context,
          'Parça bilgileri, Marka ve OEM otomatik olarak dolduruldu.',
          behavior: SnackBarBehavior.fixed,
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          'Otomatik analiz hatası: ${DioErrorHandler.getErrorMessage(e)}',
          behavior: SnackBarBehavior.fixed,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isAiLoading = false);
      }
    }
  }

  Future<void> _submitForm() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _isLoading = true);

    try {
      final vehiclesList = _vehiclesController.text
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();

      final newPart = SparePart(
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
        compatibleVehicles: vehiclesList,
        location: _locationController.text.trim().isEmpty
            ? null
            : _locationController.text.trim(),
        buyPrice: double.tryParse(
              _buyPriceController.text.replaceAll(',', '.').trim(),
            ) ??
            0.0,
        sellPrice: double.tryParse(
              _sellPriceController.text.replaceAll(',', '.').trim(),
            ) ??
            0.0,
        stockQuantity: 0,
        criticalStockLevel:
            int.tryParse(_criticalStockController.text.trim()) ?? 5,
        supplierId: _selectedSupplierId,
      );

      final createdPart =
          await ref.read(sparePartsProvider.notifier).addPart(newPart);

      if (mounted) {
        setState(() => _isLoading = false);
        Navigator.pop(context);
        final rootCtx = rootNavigatorKey.currentContext;
        if (rootCtx != null && rootCtx.mounted) {
          PrintLabelBottomSheet.show(
            rootCtx,
            part: createdPart,
            isNewRegistration: true,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        AppSnackBar.showError(
          context,
          'Parça eklenemedi: ${DioErrorHandler.getErrorMessage(e)}',
          behavior: SnackBarBehavior.fixed,
        );
      }
    }
  }

  InputDecoration _inputDec(String label, {IconData? icon, String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: icon != null ? Icon(icon, size: 18) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final suppliersAsync = ref.watch(supplierProvider);

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Yeni Yedek Parça Kartı'),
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
                      _sectionHeader(
                        context,
                        'TEMEL PARÇA & KATALOG BİLGİLERİ',
                        Icons.inventory_2_outlined,
                      ),
                      const SizedBox(height: 12),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        decoration: BoxDecoration(
                          borderRadius:
                              BorderRadius.circular(ErpTheme.inputRadius),
                          boxShadow: _barcodeHighlighted
                              ? [
                                  BoxShadow(
                                    color: AppColors.energeticOrange
                                        .withValues(alpha: 0.28),
                                    blurRadius: 8,
                                    spreadRadius: 1,
                                  ),
                                ]
                              : null,
                        ),
                        child: TextFormField(
                          controller: _barcodeController,
                          textInputAction: TextInputAction.search,
                          onFieldSubmitted: (raw) {
                            final cleaned = HardwareBarcodeService
                                .normalizeScannedBarcode(raw);
                            if (cleaned.isNotEmpty) {
                              _barcodeController.text = cleaned;
                              if (_oemController.text.trim().isEmpty &&
                                  !PrinterService.isValidEan13(cleaned)) {
                                _oemController.text = cleaned;
                              }
                            }
                            _fetchAiSmartBarcode();
                          },
                          style: ErpTheme.tabular(
                            fontSize: 13.5,
                            fontFamily: 'Consolas',
                            color: AppColors.textPrimary(context),
                          ),
                          decoration: InputDecoration(
                            labelText: 'Barkod veya OEM Kodu (Opsiyonel)',
                            hintText:
                                'USB barkod okuyucuyla okutun veya boş bırakın',
                            prefixIcon: IconButton(
                              icon: Icon(
                                Icons.qr_code_scanner,
                                size: 18,
                                color: _barcodeHighlighted
                                    ? AppColors.energeticOrange
                                    : null,
                              ),
                              tooltip: 'Barkod Okuyucu / Kamera',
                              onPressed: _scanBarcodeWithCamera,
                            ),
                            suffixIcon:
                                !HardwareBarcodeService.isDesktopPlatform
                                    ? IconButton(
                                        icon: const Icon(
                                          Icons.camera_alt_outlined,
                                          size: 18,
                                        ),
                                        tooltip: 'Kamera ile Tara',
                                        onPressed: _scanBarcodeWithCamera,
                                      )
                                    : null,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildAiAssistantCard(context),
                      const SizedBox(height: 12),

                      suppliersAsync.when(
                        data: (suppliers) {
                          return DropdownButtonFormField<String?>(
                            initialValue: _selectedSupplierId,
                            decoration: InputDecoration(
                              labelText: 'Tedarikçi / Toptancı',
                              prefixIcon: const Icon(
                                Icons.local_shipping_outlined,
                                size: 18,
                              ),
                              helperText: suppliers.isEmpty
                                  ? 'Kayıtlı tedarikçi yok (isteğe bağlı)'
                                  : 'Ürünün temin edildiği cariyi seçin',
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('Tedarikçi Belirtilmemiş'),
                              ),
                              ...suppliers.map((supplier) {
                                return DropdownMenuItem<String?>(
                                  value: supplier.id,
                                  child: Text(supplier.name),
                                );
                              }),
                            ],
                            onChanged: (value) =>
                                setState(() => _selectedSupplierId = value),
                          );
                        },
                        loading: () => const LinearProgressIndicator(minHeight: 2),
                        error: (_, _) => const SizedBox.shrink(),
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
                              decoration: _inputDec('OEM Kodu'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: TextFormField(
                              controller: _nameController,
                              textInputAction: TextInputAction.next,
                              decoration: _inputDec('Parça Adı *'),
                              validator: (val) => val == null || val.isEmpty
                                  ? 'Parça adı zorunludur'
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
                              controller: _brandController,
                              textInputAction: TextInputAction.next,
                              decoration: _inputDec(
                                'Marka',
                                icon: Icons.label_outline,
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
                              decoration: _inputDec(
                                'Raf Konumu',
                                icon: Icons.shelves,
                                hint: 'Örn: A-12-03',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _vehiclesController,
                        textInputAction: TextInputAction.next,
                        decoration: _inputDec(
                          'Uyumlu Araçlar',
                          icon: Icons.directions_car_outlined,
                          hint: 'Örn: Megane 4, Fiat Egea, Clio 5',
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
                      _sectionHeader(
                        context,
                        'FİYATLANDIRMA VE STOK EŞİĞİ',
                        Icons.payments_outlined,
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
                              decoration: _inputDec(
                                'Alış Fiyatı (₺) *',
                                icon: Icons.south_west_rounded,
                              ),
                              validator: (val) {
                                if (val == null || val.trim().isEmpty) {
                                  return 'Gerekli';
                                }
                                final p = double.tryParse(
                                  val.replaceAll(',', '.').trim(),
                                );
                                if (p == null || p < 0) return 'Geçersiz';
                                return null;
                              },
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
                              decoration: _inputDec(
                                'Satış Fiyatı (₺) *',
                                icon: Icons.north_east_rounded,
                              ),
                              validator: (val) {
                                if (val == null || val.trim().isEmpty) {
                                  return 'Gerekli';
                                }
                                final p = double.tryParse(
                                  val.replaceAll(',', '.').trim(),
                                );
                                if (p == null || p < 0) return 'Geçersiz';
                                return null;
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _criticalStockController,
                        textInputAction: TextInputAction.done,
                        style: ErpTheme.tabular(
                          fontSize: 13.5,
                          color: AppColors.textPrimary(context),
                        ),
                        keyboardType: TextInputType.number,
                        decoration: _inputDec(
                          'Kritik Stok Uyarı Seviyesi',
                          icon: Icons.warning_amber_outlined,
                          hint: 'Örn: 5',
                        ),
                        validator: (val) {
                          if (val == null || val.trim().isEmpty) {
                            return 'Gerekli';
                          }
                          final n = int.tryParse(val.trim());
                          if (n == null || n < 0) return 'Geçersiz';
                          return null;
                        },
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
                    label: const Text('Parça Kartını Kaydet'),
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

  Widget _sectionHeader(BuildContext context, String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 16, color: AppColors.energeticOrange),
        const SizedBox(width: 6),
        Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 11.5,
            color: AppColors.textSecondary(context),
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }

  Widget _buildAiAssistantCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bg(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppColors.energeticOrange.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
            ),
            child: const Icon(
              Icons.manage_search_rounded,
              color: AppColors.energeticOrange,
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Akıllı Parça & OEM Çözümleyici',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                    fontSize: 13,
                  ),
                ),
                Text(
                  'Barkod veya isimden marka, OEM ve uyumlu araçları otomatik sorgular',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: _isAiLoading ? null : _fetchAiSmartBarcode,
            icon: _isAiLoading
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.bolt_rounded, size: 16),
            label: Text(_isAiLoading ? 'Sorgulanıyor' : 'Otomatik Doldur'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.energeticOrange,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
          ),
        ],
      ),
    );
  }
}
