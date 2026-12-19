// lib/features/spare_parts/views/add_part_page.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/hardware_barcode_service.dart';
import '../../../core/services/printer_service.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/network/dio_error_handler.dart';
import '../models/barcode_candidate_model.dart';
import '../models/spare_part_model.dart';
import '../providers/spare_part_provider.dart';
import '../providers/supplier_provider.dart';
import '../../../core/widgets/print_label_modal_sheet.dart';
import 'edit_part_page.dart';
import 'part_detail_page.dart';
import 'widgets/barcode_candidate_panel.dart';

/// "Geri Al" için doldurmadan önceki katalog alanları. Fiyat/stok/raf burada YOKTUR; adaylar onlara dokunmaz.
class _FillSnapshot {
  final Map<TextEditingController, String> texts;
  final Map<TextEditingController, String> autoFilled;
  final Map<TextEditingController, String> beforeFill;
  final BarcodeCandidate? selected;

  const _FillSnapshot(
    this.texts,
    this.autoFilled,
    this.beforeFill,
    this.selected,
  );
}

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
  final _categoryController = TextEditingController();
  final _vehiclesController = TextEditingController();
  final _locationController = TextEditingController();
  final _buyPriceController = TextEditingController();
  final _sellPriceController = TextEditingController();
  final _criticalStockController = TextEditingController(text: '5');

  String? _selectedSupplierId;
  bool _isLoading = false;

  /// Son çözümleyici yanıtı ve üretildiği kod. Form yalnız "Bu Bilgilerle Doldur" ile değişir.
  BarcodeResolution? _resolution;
  String _resolvedCode = '';

  /// Sorgulanan kod; `null` = bekleyen sorgu yok. Aynı okutmanın hem okuyucu hem Enter'dan gelmesini ayıklar.
  String? _loadingCode;
  int _resolveSeq = 0;

  BarcodeCandidate? _selected;
  final List<_FillSnapshot> _undoStack = [];

  /// Adayın yazdığı metin ve aday yazmadan önceki metin (aday değişince eski adayın verisi kalmasın).
  Map<TextEditingController, String> _autoFilled = {};
  Map<TextEditingController, String> _beforeFill = {};
  Set<TextEditingController> _highlightedFields = const {};
  Timer? _fieldHighlightTimer;
  String? _seededOem;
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
      _seedOem(initialCode);
      WidgetsBinding.instance.addPostFrameCallback((_) => _resolveBarcode());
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
          _seedOem(code);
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
        _resolveBarcode();
        return true;
      },
    );
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _fieldHighlightTimer?.cancel();
    _unregisterBarcodeHandler?.call();
    HardwareBarcodeService().isGlobalModalSuppressed = false;

    _nameController.dispose();
    _oemController.dispose();
    _barcodeController.dispose();
    _brandController.dispose();
    _categoryController.dispose();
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
          _seedOem(res);
        });
        HapticFeedback.mediumImpact();
        SystemSound.play(SystemSoundType.click);
        AppSnackBar.showSuccess(
          context,
          'Barkod kameradan okundu: $res',
          behavior: SnackBarBehavior.fixed,
        );
        _resolveBarcode();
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

  List<TextEditingController> get _catalogFields => [
    _nameController,
    _brandController,
    _oemController,
    _categoryController,
    _vehiclesController,
  ];

  /// Barkod biçiminde olmayan kod (OEM) okutulduysa boş OEM alanına da yazılır; elle yazılana dokunulmaz.
  void _seedOem(String code) {
    final current = _oemController.text.trim();
    if (current.isNotEmpty && current != _seededOem) return;
    final looksLikeBarcode =
        RegExp(r'^(\d{8}|\d{12,14})$').hasMatch(code) ||
        code.toUpperCase().startsWith('ONPAR-');
    _seededOem = looksLikeBarcode ? null : code;
    _oemController.text = _seededOem ?? '';
  }

  void _clearResolution() {
    _resolveSeq++;
    _loadingCode = null;
    _resolution = null;
    _selected = null;
    _undoStack.clear();
  }

  /// Adayları getirir; form alanlarını DEĞİŞTİRMEZ.
  Future<void> _resolveBarcode({bool webSearch = false}) async {
    final barcode = _barcodeController.text.trim();
    final name = _nameController.text.trim();
    final code = barcode.isNotEmpty ? barcode : name;

    if (code.isEmpty) {
      AppSnackBar.showWarning(
        context,
        'Aday aramak için önce bir barkod okutun veya parça adı girin.',
        behavior: SnackBarBehavior.fixed,
      );
      return;
    }
    if (_loadingCode == code) return;

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _clearResolution();
      _loadingCode = code;
      _resolvedCode = code;
    });
    final seq = _resolveSeq;

    try {
      final data = await ref
          .read(sparePartRepositoryProvider)
          .fetchAiSmartBarcode(
            code,
            // Adayın yazdığı ad ipucu sayılmaz; başka barkodun aramasını yanıltır.
            promptHint: name.isNotEmpty && _autoFilled[_nameController] != name
                ? name
                : null,
            webSearch: webSearch,
          );
      // Bu arada başka barkod okutulduysa eski yanıt yok sayılır.
      if (!mounted || seq != _resolveSeq) return;
      setState(() {
        _resolution = BarcodeResolution.fromJson(data);
        _loadingCode = null;
      });
      HapticFeedback.mediumImpact();
    } catch (e) {
      if (!mounted || seq != _resolveSeq) return;
      setState(() => _loadingCode = null);
      AppSnackBar.showError(
        context,
        'Aday arama hatası: ${DioErrorHandler.getErrorMessage(e)}',
        behavior: SnackBarBehavior.fixed,
      );
    }
  }

  /// Yalnız katalog alanlarını doldurur. Alış/satış fiyatı, stok eşiği, raf ve tedarikçi korunur.
  void _fillFrom(BarcodeCandidate candidate) {
    final values = {
      _nameController: candidate.partName,
      _brandController: candidate.brand ?? '',
      _oemController: candidate.oemCodes.firstOrNull ?? '',
      _categoryController: candidate.category ?? '',
      _vehiclesController: candidate.compatibleVehicles.join(', '),
    };
    final changed = <TextEditingController>{};
    setState(() {
      _undoStack.add(
        _FillSnapshot(
          {for (final c in _catalogFields) c: c.text},
          {..._autoFilled},
          {..._beforeFill},
          _selected,
        ),
      );
      for (final MapEntry(key: field, value: value) in values.entries) {
        final wasAuto = _autoFilled[field] == field.text;
        if (value.isNotEmpty) {
          if (!wasAuto) _beforeFill[field] = field.text;
          if (field.text != value) changed.add(field);
          field.text = value;
          _autoFilled[field] = value;
        } else if (wasAuto) {
          // Yeni adayda bu bilgi yok: önceki adayın değeri kalırsa iki ürün karışır.
          field.text = _beforeFill[field] ?? '';
          _autoFilled.remove(field);
          changed.add(field);
        }
      }
      _selected = candidate;
      _highlightedFields = changed;
    });
    _fieldHighlightTimer?.cancel();
    _fieldHighlightTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _highlightedFields = const {});
    });
  }

  BarcodeCandidate? get _nextCandidate {
    final list = _resolution?.candidates ?? const <BarcodeCandidate>[];
    final selected = _selected;
    return selected == null
        ? list.firstOrNull
        : list.where((c) => c.rank > selected.rank).firstOrNull;
  }

  void _undoFill() {
    if (_undoStack.isEmpty) return;
    setState(() {
      final last = _undoStack.removeLast();
      last.texts.forEach((field, text) => field.text = text);
      _autoFilled = last.autoFilled;
      _beforeFill = last.beforeFill;
      _selected = last.selected;
      _highlightedFields = const {};
    });
  }

  /// Kayıtla gönderilen aday kararı. Aday gösterilip kullanılmadıysa `selected_rank` null gider.
  Map<String, dynamic>? _barcodeSelection() {
    final candidates = _resolution?.candidates ?? const <BarcodeCandidate>[];
    if (candidates.isEmpty) return null;
    final selected = _selected;
    return {
      'selected_rank': selected?.rank,
      'resolved_code': _resolvedCode.length > 100
          ? _resolvedCode.substring(0, 100)
          : _resolvedCode,
      'candidate': (selected ?? candidates.first).toJson(),
      'was_corrected':
          selected != null &&
          _autoFilled.entries.any((e) => e.key.text.trim() != e.value),
    };
  }

  Future<void> _openExisting(
    ExistingPart existing, {
    bool addStock = false,
  }) async {
    try {
      final part = await ref
          .read(sparePartRepositoryProvider)
          .getPartByBarcode(existing.barcode ?? _resolvedCode);
      if (!mounted) return;
      if (part == null || part.id != existing.id) {
        throw Exception('Ürün kartı bulunamadı.');
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => addStock
              ? EditPartPage(part: part, openLabelSheetAfterSave: true)
              : PartDetailPage(part: part),
        ),
      );
      if (!mounted) return;
      _resolveBarcode(); // stok bilgisi değişmiş olabilir
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(
        context,
        'Mevcut ürün açılamadı: ${DioErrorHandler.getErrorMessage(e)}',
        behavior: SnackBarBehavior.fixed,
      );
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
        category: _categoryController.text.trim().isEmpty
            ? null
            : _categoryController.text.trim(),
        compatibleVehicles: vehiclesList,
        location: _locationController.text.trim().isEmpty
            ? null
            : _locationController.text.trim(),
        buyPrice:
            double.tryParse(
              _buyPriceController.text.replaceAll(',', '.').trim(),
            ) ??
            0.0,
        sellPrice:
            double.tryParse(
              _sellPriceController.text.replaceAll(',', '.').trim(),
            ) ??
            0.0,
        stockQuantity: 0,
        criticalStockLevel:
            int.tryParse(_criticalStockController.text.trim()) ?? 5,
        supplierId: _selectedSupplierId,
      );

      final createdPart = await ref
          .read(sparePartsProvider.notifier)
          .addPart(newPart, barcodeSelection: _barcodeSelection());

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
      appBar: AppBar(title: const Text('Yeni Yedek Parça Kartı')),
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
                          borderRadius: BorderRadius.circular(
                            ErpTheme.inputRadius,
                          ),
                          boxShadow: _barcodeHighlighted
                              ? [
                                  BoxShadow(
                                    color: AppColors.energeticOrange.withValues(
                                      alpha: 0.28,
                                    ),
                                    blurRadius: 8,
                                    spreadRadius: 1,
                                  ),
                                ]
                              : null,
                        ),
                        child: TextFormField(
                          controller: _barcodeController,
                          textInputAction: TextInputAction.search,
                          onChanged: (value) {
                            // Kod elle değişti: eski kodun adayları bu ürüne ait değil.
                            if (value.trim() != _resolvedCode &&
                                (_resolution != null || _loadingCode != null)) {
                              setState(_clearResolution);
                            }
                          },
                          onFieldSubmitted: (raw) {
                            final cleaned =
                                HardwareBarcodeService.normalizeScannedBarcode(
                                  raw,
                                );
                            if (cleaned.isNotEmpty) {
                              _barcodeController.text = cleaned;
                              _seedOem(cleaned);
                            }
                            _resolveBarcode();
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
                      if (_resolution?.existingPart case final existing?) ...[
                        ExistingPartCard(
                          part: existing,
                          onOpen: () => _openExisting(existing),
                          onAddStock: () =>
                              _openExisting(existing, addStock: true),
                        ),
                        const SizedBox(height: 10),
                      ],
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
                        loading: () =>
                            const LinearProgressIndicator(minHeight: 2),
                        error: (_, _) => const SizedBox.shrink(),
                      ),
                      const SizedBox(height: 12),

                      Row(
                        children: [
                          Expanded(
                            child: _highlight(
                              _oemController,
                              TextFormField(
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
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: _highlight(
                              _nameController,
                              TextFormField(
                                controller: _nameController,
                                textInputAction: TextInputAction.next,
                                decoration: _inputDec('Parça Adı *'),
                                validator: (val) => val == null || val.isEmpty
                                    ? 'Parça adı zorunludur'
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                      ..._buildOemAlternativeChips(context),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _highlight(
                              _brandController,
                              TextFormField(
                                controller: _brandController,
                                textInputAction: TextInputAction.next,
                                decoration: _inputDec(
                                  'Marka',
                                  icon: Icons.label_outline,
                                ),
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
                      Row(
                        children: [
                          Expanded(
                            child: _highlight(
                              _categoryController,
                              TextFormField(
                                controller: _categoryController,
                                textInputAction: TextInputAction.next,
                                decoration: _inputDec(
                                  'Kategori',
                                  icon: Icons.category_outlined,
                                  hint: 'Örn: Fren',
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: _highlight(
                              _vehiclesController,
                              TextFormField(
                                controller: _vehiclesController,
                                textInputAction: TextInputAction.next,
                                decoration: _inputDec(
                                  'Uyumlu Araçlar',
                                  icon: Icons.directions_car_outlined,
                                  hint: 'Örn: Megane 4, Fiat Egea, Clio 5',
                                ),
                              ),
                            ),
                          ),
                        ],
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

  /// Adayın doldurduğu alanı kısa süre vurgular.
  Widget _highlight(TextEditingController field, Widget child) {
    final on = _highlightedFields.contains(field);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ErpTheme.inputRadius),
        color: on ? AppColors.successGreen.withValues(alpha: 0.14) : null,
        boxShadow: on
            ? [
                BoxShadow(
                  color: AppColors.successGreen.withValues(alpha: 0.35),
                  blurRadius: 8,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      child: child,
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

  /// OEM alanının altında tıklanabilir Alternatif OEM / Üretici (MPN) kodları.
  List<Widget> _buildOemAlternativeChips(BuildContext context) {
    final c = _selected;
    if (c == null) return const [];
    final barcode = _barcodeController.text.trim();
    final codes = <String, String>{}; // kod -> etiket
    void addCode(String? code, String label) {
      if (code == null ||
          code == barcode ||
          PrinterService.isValidEan13(code)) {
        return;
      }
      codes.putIfAbsent(code, () => label);
    }

    addCode(c.manufacturerCode, 'MPN');
    for (final code in c.oemCodes) {
      addCode(code, 'OEM');
    }
    codes.remove(_oemController.text.trim());
    if (codes.isEmpty) return const [];
    return [
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Adaydaki diğer kodlar:',
            style: TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary(context),
            ),
          ),
          for (final e in codes.entries)
            ActionChip(
              visualDensity: VisualDensity.compact,
              avatar: Text(
                e.value,
                style: const TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              label: Text(
                e.key,
                style: const TextStyle(fontFamily: 'Consolas', fontSize: 12),
              ),
              tooltip: 'OEM alanına yaz',
              onPressed: () {
                setState(() => _oemController.text = e.key);
                AppSnackBar.showSuccess(
                  context,
                  'OEM alanı güncellendi: ${e.key}',
                  behavior: SnackBarBehavior.fixed,
                );
              },
            ),
        ],
      ),
    ];
  }

  Future<void> _openSourceUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      AppSnackBar.showError(
        context,
        'Bağlantı açılamadı.',
        behavior: SnackBarBehavior.fixed,
      );
    }
  }

  Widget _buildAiAssistantCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bg(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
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
                      'Adayları listeler; form yalnız siz seçince dolar',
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
                onPressed: _loadingCode != null ? null : _resolveBarcode,
                icon: _loadingCode != null
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.bolt_rounded, size: 16),
                label: Text(_loadingCode != null ? 'Aranıyor' : 'Adayları Bul'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.energeticOrange,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
              ),
            ],
          ),
          if (_resolution case final resolution?)
            BarcodeCandidatePanel(
              resolution: resolution,
              selectedRank: _selected?.rank,
              onFill: _fillFrom,
              onNext: switch (_nextCandidate) {
                final next? => () => _fillFrom(next),
                null => null,
              },
              onUndo: _undoStack.isEmpty ? null : _undoFill,
              onSearchWeb: () => _resolveBarcode(webSearch: true),
              onOpenSource: _openSourceUrl,
            ),
        ],
      ),
    );
  }
}
