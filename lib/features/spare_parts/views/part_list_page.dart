import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../providers/auth_provider.dart';
import '../providers/cart_provider.dart';
import '../providers/spare_part_provider.dart';
import '../models/spare_part_model.dart';
import '../../../core/services/csv_export_service.dart';
import '../../../core/services/erp_pdf_helper.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/widgets/barcode_action_bottom_sheet.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/print_label_modal_sheet.dart';
import '../../../core/widgets/product_card.dart';
import 'add_part_page.dart';
import 'edit_part_page.dart';
import 'part_detail_page.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/shimmer_loading.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/widgets/state_feedback_widget.dart';

class PartsListPage extends ConsumerStatefulWidget {
  const PartsListPage({super.key});

  @override
  ConsumerState<PartsListPage> createState() => _PartsListPageState();
}

class _PartsListPageState extends ConsumerState<PartsListPage> {
  final TextEditingController _searchController = TextEditingController();
  final NumberFormat _currencyFormat = NumberFormat.currency(
    locale: 'tr_TR',
    symbol: '₺',
  );
  String _searchQuery = '';
  String? _selectedBrand;
  bool _showBrandGrid = false;
  Timer? _debounceTimer;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    // Not: Stok Kataloğunda barkod okutulduğunda merkezi Evrensel Barkod Modalı
    // (BarcodeQuickActionDialog) açılır; parça kayıtlıysa "Parça Detay / Düzenle" ilk seçenektir.
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      if (_selectedBrand != null) {
        ref.read(brandPartsProvider(_selectedBrand!).notifier).fetchNextPage();
      } else {
        ref.read(sparePartsProvider.notifier).fetchMore();
      }
    }
  }

  void _onSearchChanged(String val) {
    setState(() => _searchQuery = val);
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 320), () {
      if (mounted) {
        ref.read(sparePartsProvider.notifier).search(val.trim());
      }
    });
  }

  void _clearSearch() {
    _debounceTimer?.cancel();
    _searchController.clear();
    setState(() => _searchQuery = '');
    ref.read(sparePartsProvider.notifier).search('');
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _editBrand(String oldBrand) {
    if (oldBrand == 'Diğer / Markasız') return;

    final editCtrl = TextEditingController(text: oldBrand);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Markayı Düzenle'),
        content: TextField(
          controller: editCtrl,
          decoration: const InputDecoration(labelText: 'Yeni Marka İsmi'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('İptal'),
          ),
          ElevatedButton(
            onPressed: () async {
              final newName = editCtrl.text.trim();
              if (newName.isEmpty || newName == oldBrand) {
                Navigator.pop(context);
                return;
              }
              Navigator.pop(context);
              try {
                await ref
                    .read(sparePartsProvider.notifier)
                    .updateBrandName(oldBrand, newName);
                if (!context.mounted) return;
                AppSnackBar.showSuccess(
                  context,
                  'Marka başarıyla güncellendi!',
                );
              } catch (e) {
                if (!context.mounted) return;
                AppSnackBar.showError(
                  context,
                  'Marka güncellenemedi: ${DioErrorHandler.getErrorMessage(e)}',
                );
              }
            },
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
  }

  void _deleteBrand(String brandName, int productCount) {
    if (brandName == 'Diğer / Markasız') return;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(
          'Markayı Sil',
          style: TextStyle(color: AppColors.dangerRed),
        ),
        content: Text(
          'DİKKAT: $brandName markasını silerseniz, bu markaya ait $productCount adet ürün de stoktan kalıcı olarak silinecektir.\n\nEmin misiniz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('İptal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(context);
              try {
                await ref
                    .read(sparePartsProvider.notifier)
                    .deleteBrand(brandName);
                if (!context.mounted) return;
                AppSnackBar.showSuccess(
                  context,
                  'Marka ve tüm ürünleri başarıyla silindi!',
                );
              } catch (e) {
                if (!context.mounted) return;
                AppSnackBar.showError(
                  context,
                  'Silme hatası: ${DioErrorHandler.getErrorMessage(e)}',
                );
              }
            },
            child: const Text('Evet, Sil'),
          ),
        ],
      ),
    );
  }

  void _quickAddToCart(SparePart part) {
    if (part.stockQuantity <= 0) {
      AppSnackBar.showWarning(context, 'Bu ürünün stoğu tükenmiş.');
      return;
    }
    final cart = ref.read(cartProvider);
    final currentQty = cart
        .where((item) => item.part.id == part.id)
        .fold(0, (sum, item) => sum + item.quantity);

    if (currentQty >= part.stockQuantity) {
      AppSnackBar.showWarning(
        context,
        'Stokta daha fazla ürün yok! (Mevcut: ${part.stockQuantity} Adet)',
      );
      return;
    }

    ref.read(cartProvider.notifier).addToCart(part);
    AppSnackBar.showSuccess(
      context,
      '${part.name} sepete eklendi.',
      actionLabel: 'Sepete Git',
      onAction: () {
        ref.read(activeBottomTabIndexProvider.notifier).setTab(2);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isSearching = _searchQuery.trim().isNotEmpty;
    final allPartsAsync = ref.watch(sparePartsProvider);
    final activeExportPartsAsync = _selectedBrand != null
        ? ref.watch(brandPartsProvider(_selectedBrand!))
        : allPartsAsync;
    final brandSummaryAsync = ref.watch(brandSummaryProvider);
    final isAdmin = ref.watch(authStateProvider)?.isAdmin ?? false;
    final isWide = MediaQuery.sizeOf(context).width >= 860;

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: Row(
          children: [
            if (_selectedBrand != null) ...[
              IconButton(
                onPressed: () => setState(() => _selectedBrand = null),
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                visualDensity: VisualDensity.compact,
                tooltip: 'Tüm Markalar',
              ),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                _selectedBrand != null
                    ? '$_selectedBrand Stok Kataloğu'
                    : (isSearching
                          ? 'Stok Arama Sonuçları'
                          : 'Stok & Parça Kataloğu'),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          activeExportPartsAsync.maybeWhen(
            data: (parts) {
              if (parts.isEmpty) return const SizedBox.shrink();
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.table_view_outlined,
                      color: AppColors.successGreen,
                    ),
                    tooltip: 'Excel / CSV Dışa Aktar',
                    onPressed: () {
                      final headers = [
                        'OEM Kodu',
                        'Barkod',
                        'Parça Adı',
                        'Marka',
                        'Raf Konumu',
                        'Stok Adedi',
                        'Kritik Eşik',
                        if (isAdmin) 'Alış Fiyatı (TL)',
                        'Satış Fiyatı (TL)',
                      ];
                      final rows = parts.map((p) {
                        return [
                          p.oemCode ?? '',
                          p.barcode ?? '',
                          p.name,
                          p.brand ?? '',
                          p.location ?? '',
                          p.stockQuantity,
                          p.criticalStockLevel,
                          if (isAdmin) p.buyPrice.toStringAsFixed(2),
                          p.sellPrice.toStringAsFixed(2),
                        ];
                      }).toList();
                      CsvExportService.exportAndNotify(
                        context,
                        baseFileName:
                            'OnPar_Stok_Listesi_${DateFormat('yyyyMMdd').format(DateTime.now())}',
                        headers: headers,
                        rows: rows,
                      );
                    },
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.picture_as_pdf_outlined,
                      color: AppColors.energeticOrange,
                    ),
                    tooltip: 'A4 PDF Stok Listesi',
                    onPressed: () => ErpPdfHelper.previewSparePartsCatalogA4Pdf(
                      context,
                      parts: parts,
                      includeBuyPrice: isAdmin,
                      filterTitle: _selectedBrand != null
                          ? '$_selectedBrand Marka Stok Listesi'
                          : 'Genel Yedek Parça Stok Listesi',
                    ),
                  ),
                ],
              );
            },
            orElse: () => const SizedBox.shrink(),
          ),
          IconButton(
            icon: Icon(
              _showBrandGrid
                  ? Icons.table_rows_outlined
                  : Icons.grid_view_outlined,
            ),
            tooltip: _showBrandGrid
                ? 'Tablo / Liste Görünümü'
                : 'Marka Kartları',
            onPressed: () {
              setState(() {
                _showBrandGrid = !_showBrandGrid;
                if (_showBrandGrid) _selectedBrand = null;
              });
            },
          ),
          if (isWide)
            Padding(
              padding: const EdgeInsets.only(right: 14, left: 6),
              child: ElevatedButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const AddPartPage()),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.energeticOrange,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Yeni Parça Ekle'),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          // ── ARAMA VE MARKA FİLTRE ÇUBUĞU ──────────────────────────────────
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              border: Border(
                bottom: BorderSide(color: AppColors.border(context), width: 1),
              ),
            ),
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textPrimary(context),
                    fontFeatures: ErpTheme.tabularFigures,
                  ),
                  decoration: InputDecoration(
                    hintText:
                        'Parça adı, OEM kodu, barkod, raf veya uyumlu araç ara...',
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 18,
                      color: AppColors.textTertiary(context),
                    ),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 17),
                            onPressed: _clearSearch,
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 8),
                _buildBrandFilterChips(brandSummaryAsync),
              ],
            ),
          ),

          // ── ANA TABLO VEYA LİSTE BÖLGESİ ──────────────────────────────────
          Expanded(
            child: _selectedBrand != null
                ? _buildBrandPartsList(_selectedBrand!, isAdmin, isWide)
                : (_showBrandGrid && !isSearching
                      ? _buildBrandGrid(brandSummaryAsync)
                      : _buildAllPartsList(allPartsAsync, isAdmin, isWide)),
          ),
        ],
      ),
      floatingActionButton: isWide
          ? null
          : FloatingActionButton.extended(
              heroTag: 'parts_list_fab',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const AddPartPage()),
              ),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('Yeni Parça Ekle'),
            ),
    );
  }

  Future<void> _editPart(SparePart part) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => EditPartPage(part: part)),
    );
  }

  bool _isDeleting = false;

  /// Kurumsal silme onayı: ad, OEM ve mevcut stok gösterilir. Backend soft-delete yapar
  /// (geçmiş satış / iş emri kayıtları bozulmaz, FK hatası oluşmaz).
  Future<void> _confirmDeletePart(SparePart part) async {
    if (_isDeleting || part.id == null) return;
    final hasStock = part.stockQuantity > 0;
    final codes = [
      part.oemCode,
      part.barcode,
    ].whereType<String>().where((e) => e.trim().isNotEmpty).join(' • ');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.delete_forever_rounded, color: AppColors.dangerRed),
            SizedBox(width: 8),
            Expanded(child: Text('Parçayı Sil (Arşivle)')),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _deleteInfoRow(dCtx, 'Parça', part.name),
              _deleteInfoRow(dCtx, 'OEM / Barkod', codes.isEmpty ? '-' : codes),
              _deleteInfoRow(dCtx, 'Mevcut Stok', '${part.stockQuantity} Adet'),
              const SizedBox(height: 12),
              if (hasStock)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.warningAmber.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                    border: Border.all(
                      color: AppColors.warningAmber.withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Text(
                    'Dikkat: Bu parçanın stoğu sıfır değil. Silinen parça katalogdan ve '
                    'satış ekranlarından kaldırılır, stok değeri raporlara dahil edilmez.',
                    style: TextStyle(fontSize: 12.5, height: 1.35),
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                'Kayıt kalıcı olarak silinmez; geçmiş satışlar, iş emirleri ve '
                'raporlar korunur (arşivleme).',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary(dCtx),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('Vazgeç'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dCtx, true),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('Sil'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isDeleting = true);
    try {
      await ref.read(sparePartsProvider.notifier).deletePart(part.id!);
      if (_selectedBrand != null) {
        ref.invalidate(brandPartsProvider(_selectedBrand!));
      }
      if (!mounted) return;
      AppSnackBar.showSuccess(context, '${part.name} silindi (arşivlendi).');
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(
        context,
        'Parça silinemedi: ${DioErrorHandler.getErrorMessage(e)}',
      );
    } finally {
      if (mounted) setState(() => _isDeleting = false);
    }
  }

  Widget _deleteInfoRow(BuildContext ctx, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textTertiary(ctx),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(ctx),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBrandFilterChips(
    AsyncValue<List<Map<String, dynamic>>> brandSummaryAsync,
  ) {
    return brandSummaryAsync.when(
      data: (summaries) {
        final brands = <String>[];
        for (final item in summaries) {
          final brand = (item['brand'] as String? ?? '').trim();
          if (brand.isNotEmpty &&
              brand != 'Diğer / Markasız' &&
              !brands.contains(brand)) {
            brands.add(brand);
          }
        }
        brands.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

        final hasOther = summaries.any(
          (item) =>
              (item['brand'] as String? ?? '').trim() == 'Diğer / Markasız',
        );
        if (hasOther) {
          brands.add('Diğer / Markasız');
        }

        return SizedBox(
          height: 32,
          // Windows'ta fareyle sürükleyerek de yatay kaydırılabilsin
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(
              dragDevices: {
                PointerDeviceKind.touch,
                PointerDeviceKind.mouse,
                PointerDeviceKind.trackpad,
              },
            ),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: brands.length + 1,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final bool isAll = index == 0;
                final String label = isAll ? 'Tüm Markalar' : brands[index - 1];
                final bool isSelected = isAll
                    ? _selectedBrand == null
                    : _selectedBrand == label;
                final isDark = AppColors.isDark(context);

                return InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _selectedBrand = isAll
                          ? null
                          : (isSelected ? null : label);
                      if (!isAll) _showBrandGrid = false;
                    });
                  },
                  borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? (isDark
                                ? AppColors.energeticOrange
                                : AppColors.corporateNavy)
                          : AppColors.bg(context),
                      borderRadius: BorderRadius.circular(
                        ErpTheme.buttonRadius,
                      ),
                      border: Border.all(
                        color: isSelected
                            ? Colors.transparent
                            : AppColors.border(context),
                      ),
                    ),
                    alignment: Alignment.center,
                    // Uzun marka adları çipi ve satırı taşırmasın: azami genişlik + "…"
                    constraints: const BoxConstraints(maxWidth: 168),
                    child: Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isSelected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: isSelected
                            ? Colors.white
                            : AppColors.textSecondary(context),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
      loading: () => const SizedBox(height: 32),
      error: (_, _) => const SizedBox.shrink(),
    );
  }

  Widget _buildPartsDataView({
    required List<SparePart> parts,
    required bool isAdmin,
    required bool isWide,
    required bool hasMoreLoading,
    required Future<void> Function() onRefresh,
  }) {
    if (isWide) {
      final totalUnits = parts.fold<int>(
        0,
        (sum, item) => sum + item.stockQuantity,
      );
      final criticalCount = parts
          .where((p) => p.stockQuantity <= p.criticalStockLevel)
          .length;

      return Padding(
        padding: const EdgeInsets.all(16),
        child: ErpDataTable<SparePart>(
          scrollController: _scrollController,
          hasMoreLoading: hasMoreLoading,
          items: parts,
          onRowTap: (part) => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => PartDetailPage(part: part)),
          ),
          columns: [
            const ErpTableColumn(label: 'OEM / Barkod', fixedWidth: 164),
            const ErpTableColumn(label: 'Parça Adı & Uyumlu Araçlar', flex: 4),
            const ErpTableColumn(label: 'Marka', flex: 2),
            const ErpTableColumn(label: 'Raf', fixedWidth: 86),
            const ErpTableColumn(
              label: 'Stok Durumu',
              fixedWidth: 136,
              alignment: Alignment.centerRight,
            ),
            if (isAdmin)
              const ErpTableColumn(
                label: 'Alış (₺)',
                fixedWidth: 112,
                alignment: Alignment.centerRight,
              ),
            const ErpTableColumn(
              label: 'Satış (₺)',
              fixedWidth: 118,
              alignment: Alignment.centerRight,
            ),
            ErpTableColumn(
              label: 'İşlem',
              fixedWidth: isAdmin ? 148 : 116,
              alignment: Alignment.centerRight,
            ),
          ],
          rowBuilder: (ctx, part, _) {
            final isOut = part.stockQuantity <= 0;
            final isCrit =
                !isOut && part.stockQuantity <= part.criticalStockLevel;
            final statusColor = isOut
                ? AppColors.dangerRed
                : (isCrit ? AppColors.warningAmber : AppColors.successGreen);
            final statusText = isOut
                ? 'Tükendi (0)'
                : (isCrit
                      ? 'Kritik (${part.stockQuantity})'
                      : '${part.stockQuantity} Adet');
            final codeText = (part.oemCode != null && part.oemCode!.isNotEmpty)
                ? part.oemCode!
                : (part.barcode ?? '-');

            return [
              ErpCodePill(text: codeText),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      part.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary(ctx),
                      ),
                    ),
                    if (part.compatibleVehicles.isNotEmpty)
                      Text(
                        part.compatibleVehicles.join(', '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textTertiary(ctx),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  part.brand ?? '-',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary(ctx),
                  ),
                ),
              ),
              Text(
                part.location?.isNotEmpty == true ? part.location! : '-',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ErpTheme.tabular(
                  fontSize: 12,
                  color: AppColors.textSecondary(ctx),
                ),
              ),
              ErpStatusBadge(label: statusText, color: statusColor),
              if (isAdmin)
                Text(
                  _currencyFormat.format(part.buyPrice),
                  style: ErpTheme.tabular(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary(ctx),
                  ),
                ),
              Text(
                _currencyFormat.format(part.sellPrice),
                style: ErpTheme.tabular(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(ctx),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    onPressed: isOut ? null : () => _quickAddToCart(part),
                    tooltip: 'Sepete Ekle',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.add_shopping_cart_rounded,
                      size: 16,
                      color: isOut
                          ? AppColors.textTertiary(ctx)
                          : AppColors.energeticOrange,
                    ),
                  ),
                  IconButton(
                    onPressed: () =>
                        PrintLabelBottomSheet.show(ctx, part: part),
                    tooltip: 'Etiket Yazdır / Stok Girişi',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.print_outlined,
                      size: 16,
                      color: AppColors.textSecondary(ctx),
                    ),
                  ),
                  IconButton(
                    onPressed: () => _editPart(part),
                    tooltip: 'Düzenle',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    padding: EdgeInsets.zero,
                    icon: const Icon(
                      Icons.edit_outlined,
                      size: 16,
                      color: AppColors.accentBlue,
                    ),
                  ),
                  if (isAdmin)
                    IconButton(
                      onPressed: () => _confirmDeletePart(part),
                      tooltip: 'Sil (Arşivle)',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 30,
                        minHeight: 30,
                      ),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 16,
                        color: AppColors.dangerRed,
                      ),
                    ),
                ],
              ),
            ];
          },
          footer: Row(
            children: [
              Text(
                'Listelenen: ${parts.length} Kalem',
                style: ErpTheme.tabular(
                  fontSize: 11.5,
                  color: AppColors.textSecondary(context),
                ),
              ),
              const SizedBox(width: 16),
              Text(
                'Toplam Stok: $totalUnits Adet',
                style: ErpTheme.tabular(
                  fontSize: 11.5,
                  color: AppColors.textSecondary(context),
                ),
              ),
              if (criticalCount > 0) ...[
                const SizedBox(width: 16),
                ErpStatusBadge(
                  label: '$criticalCount Kritik / Tükenen',
                  color: AppColors.warningAmber,
                ),
              ],
              const Spacer(),
              IconButton(
                onPressed: onRefresh,
                tooltip: 'Tabloyu Yenile',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.refresh_rounded,
                  size: 16,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 92),
        itemCount: parts.length,
        itemBuilder: (context, index) {
          final part = parts[index];
          return ProductCard(
            part: part,
            showAdminPrice: isAdmin,
            onPrintLabel: () => PrintLabelBottomSheet.show(context, part: part),
            onQuickSale: part.stockQuantity > 0
                ? () => _quickAddToCart(part)
                : null,
            onEdit: () => _editPart(part),
            onDelete: isAdmin ? () => _confirmDeletePart(part) : null,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => PartDetailPage(part: part),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBrandPartsList(String brand, bool isAdmin, bool isWide) {
    final brandPartsAsync = ref.watch(brandPartsProvider(brand));
    final notifier = ref.read(brandPartsProvider(brand).notifier);

    return brandPartsAsync.when(
      data: (brandParts) {
        final filteredParts = brandParts.where((part) {
          if (_searchQuery.trim().isEmpty) return true;
          final q = _searchQuery.toLowerCase();
          return part.name.toLowerCase().contains(q) ||
              (part.oemCode?.toLowerCase().contains(q) ?? false) ||
              (part.barcode?.toLowerCase().contains(q) ?? false);
        }).toList();

        if (filteredParts.isEmpty) {
          return StateFeedbackWidget.empty(
            icon: Icons.search_off_rounded,
            title: '$brand İçin Parça Bulunamadı',
            message: _searchQuery.isNotEmpty
                ? '"$_searchQuery" aramasıyla eşleşen $brand parçası bulunamadı.'
                : '$brand markasına ait kayıtlı ürün bulunmuyor.',
            actionLabel: _searchQuery.isNotEmpty
                ? 'Aramayı Temizle'
                : 'Tüm Parçaları Göster',
            actionIcon: _searchQuery.isNotEmpty
                ? Icons.clear
                : Icons.apps_rounded,
            onAction: () {
              if (_searchQuery.isNotEmpty) {
                _searchController.clear();
                setState(() => _searchQuery = '');
              } else {
                setState(() => _selectedBrand = null);
              }
            },
          );
        }

        return _buildPartsDataView(
          parts: filteredParts,
          isAdmin: isAdmin,
          isWide: isWide,
          hasMoreLoading: notifier.hasMore && filteredParts.length >= 30,
          onRefresh: () async => ref.invalidate(brandPartsProvider(brand)),
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => StateFeedbackWidget.error(
        error: e,
        onRetry: () => ref.invalidate(brandPartsProvider(brand)),
      ),
    );
  }

  Widget _buildAllPartsList(
    AsyncValue<List<SparePart>> partsAsync,
    bool isAdmin,
    bool isWide,
  ) {
    final notifier = ref.read(sparePartsProvider.notifier);
    return partsAsync.when(
      data: (parts) {
        if (parts.isEmpty) {
          return StateFeedbackWidget.empty(
            icon: Icons.search_off_rounded,
            title: 'Parça Bulunamadı',
            message: _searchQuery.isNotEmpty
                ? '"$_searchQuery" aramasıyla eşleşen parça kaydı bulunamadı.'
                : 'Katalogda henüz kayıtlı parça bulunmuyor.',
            actionLabel: _searchQuery.isNotEmpty
                ? 'Aramayı Temizle'
                : 'Yeni Parça Ekle',
            actionIcon: _searchQuery.isNotEmpty
                ? Icons.clear
                : Icons.add_rounded,
            onAction: () {
              if (_searchQuery.isNotEmpty) {
                _clearSearch();
              } else {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const AddPartPage()),
                );
              }
            },
          );
        }

        return _buildPartsDataView(
          parts: parts,
          isAdmin: isAdmin,
          isWide: isWide,
          hasMoreLoading: notifier.isFetchingMore,
          onRefresh: () async {
            ref.invalidate(sparePartsProvider);
            ref.invalidate(brandSummaryProvider);
          },
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => StateFeedbackWidget.error(
        error: e,
        onRetry: () =>
            ref.read(sparePartsProvider.notifier).search(_searchQuery.trim()),
      ),
    );
  }

  Widget _buildBrandGrid(
    AsyncValue<List<Map<String, dynamic>>> brandSummaryAsync,
  ) {
    final isAdmin = ref.watch(authStateProvider)?.isAdmin ?? false;
    return brandSummaryAsync.when(
      data: (summaries) {
        if (summaries.isEmpty) {
          return StateFeedbackWidget.empty(
            icon: Icons.category_outlined,
            title: 'Kayıtlı Marka Bulunamadı',
            message: 'Stokta henüz kayıtlı marka veya parça bulunmuyor.',
          );
        }

        final sortedList = List<Map<String, dynamic>>.from(summaries);
        sortedList.sort((a, b) {
          final brandA = a['brand'] as String? ?? 'Diğer / Markasız';
          final brandB = b['brand'] as String? ?? 'Diğer / Markasız';
          if (brandA == 'Diğer / Markasız') return 1;
          if (brandB == 'Diğer / Markasız') return -1;
          return brandA.compareTo(brandB);
        });

        return LayoutBuilder(
          builder: (context, constraints) {
            final crossAxisCount = (constraints.maxWidth / 160).floor().clamp(
              2,
              6,
            );
            return RefreshIndicator(
              onRefresh: () async => ref.invalidate(brandSummaryProvider),
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 88),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  childAspectRatio: 1.45,
                ),
                itemCount: sortedList.length,
                itemBuilder: (context, index) {
                  final item = sortedList[index];
                  final brand = item['brand'] as String? ?? 'Diğer / Markasız';
                  final rawCount =
                      item['total_items'] ??
                      item['totalItems'] ??
                      item['count'] ??
                      item['total_count'] ??
                      item['total_parts'] ??
                      0;
                  final count = int.tryParse(rawCount.toString()) ?? 0;
                  final isSystemBrand = brand == 'Diğer / Markasız';

                  return Stack(
                    children: [
                      InkWell(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _selectedBrand = brand;
                            _showBrandGrid = false;
                          });
                        },
                        borderRadius: BorderRadius.circular(
                          ErpTheme.cardRadius,
                        ),
                        child: Container(
                          width: double.infinity,
                          height: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.surface(context),
                            borderRadius: BorderRadius.circular(
                              ErpTheme.cardRadius,
                            ),
                            border: Border.all(
                              color: AppColors.border(context),
                              width: 1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceSubtle(context),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: AppColors.border(context),
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  isSystemBrand
                                      ? '?'
                                      : (brand.isNotEmpty
                                            ? brand[0].toUpperCase()
                                            : '?'),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textPrimary(context),
                                  ),
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    brand,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                      color: AppColors.textPrimary(context),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$count Çeşit Parça',
                                    style: ErpTheme.tabular(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.textTertiary(context),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (!isSystemBrand && isAdmin)
                        Positioned(
                          top: 4,
                          right: 4,
                          child: PopupMenuButton<String>(
                            icon: Icon(
                              Icons.more_horiz_rounded,
                              size: 16,
                              color: AppColors.textTertiary(context),
                            ),
                            padding: EdgeInsets.zero,
                            onSelected: (val) {
                              if (val == 'edit') {
                                _editBrand(brand);
                              } else if (val == 'delete') {
                                _deleteBrand(brand, count);
                              }
                            },
                            itemBuilder: (context) => const [
                              PopupMenuItem(
                                value: 'edit',
                                child: Text('Markayı Düzenle'),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(
                                  'Markayı Sil',
                                  style: TextStyle(color: AppColors.dangerRed),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            );
          },
        );
      },
      loading: () => const BrandGridShimmer(),
      error: (error, _) => StateFeedbackWidget.error(
        error: error,
        onRetry: () => ref.refresh(brandSummaryProvider),
      ),
    );
  }
}
