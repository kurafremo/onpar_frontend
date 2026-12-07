import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../providers/spare_part_provider.dart';
import '../models/spare_part_model.dart';
import '../models/sale_record_model.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/product_card.dart';
import 'part_detail_page.dart';
import 'add_part_page.dart';
import '../../../core/widgets/shimmer_loading.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/network/dio_error_handler.dart';
import '../providers/auth_provider.dart';

class BrandPartsPage extends ConsumerStatefulWidget {
  final String brandName;
  const BrandPartsPage({super.key, required this.brandName});

  @override
  ConsumerState<BrandPartsPage> createState() => _BrandPartsPageState();
}

class _BrandPartsPageState extends ConsumerState<BrandPartsPage> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  final currencyFormat = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');

  final ScrollController _scrollController = ScrollController();
  bool _isInitialLoading = true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadBrandParts();
    });
  }

  Future<void> _loadBrandParts() async {
    setState(() => _isInitialLoading = true);
    try {
      await ref
          .read(brandPartsProvider(widget.brandName).notifier)
          .init(widget.brandName);
    } finally {
      if (mounted) {
        setState(() => _isInitialLoading = false);
      }
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      ref.read(brandPartsProvider(widget.brandName).notifier).fetchNextPage();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final partsAsync = ref.watch(brandPartsProvider(widget.brandName));
    final notifier = ref.read(brandPartsProvider(widget.brandName).notifier);

    final user = ref.watch(authStateProvider);
    final bool isAdminOrPatron = user?.isAdmin ?? false;
    final bool isLoading = _isInitialLoading || partsAsync.isLoading;
    final bool isWide = MediaQuery.sizeOf(context).width >= 860;

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: Text('${widget.brandName} Kataloğu'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Yenile',
            onPressed: () {
              _searchController.clear();
              setState(() => _searchQuery = '');
              _loadBrandParts();
            },
          ),
          if (isWide)
            Padding(
              padding: const EdgeInsets.only(right: 14, left: 6),
              child: ElevatedButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AddPartPage()),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.energeticOrange,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Yeni Parça Ekle'),
              ),
            ),
        ],
      ),
      body: isLoading
          ? const PartListShimmer()
          : partsAsync.when(
              data: (brandParts) {
                final filteredParts = brandParts.where((part) {
                  final q = _searchQuery.toLowerCase();
                  return part.name.toLowerCase().contains(q) ||
                      (part.oemCode?.toLowerCase().contains(q) ?? false) ||
                      (part.barcode?.toLowerCase().contains(q) ?? false);
                }).toList();

                final totalStockCount = filteredParts.fold<int>(
                  0,
                  (sum, item) => sum + item.stockQuantity,
                );
                final totalInventoryValue = filteredParts.fold<double>(
                  0.0,
                  (sum, item) => sum + (item.buyPrice * item.stockQuantity),
                );

                return Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface(context),
                        border: Border(
                          bottom: BorderSide(color: AppColors.border(context)),
                        ),
                      ),
                      child: Column(
                        children: [
                          TextField(
                            controller: _searchController,
                            onChanged: (val) =>
                                setState(() => _searchQuery = val.trim()),
                            style: TextStyle(
                              fontSize: 13.5,
                              color: AppColors.textPrimary(context),
                              fontFeatures: ErpTheme.tabularFigures,
                            ),
                            decoration: InputDecoration(
                              hintText:
                                  '${widget.brandName} içinde parça adı, OEM veya barkod ara...',
                              prefixIcon: const Icon(
                                Icons.search_rounded,
                                size: 18,
                              ),
                              suffixIcon: _searchQuery.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(
                                        Icons.clear_rounded,
                                        size: 17,
                                      ),
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() => _searchQuery = '');
                                      },
                                    )
                                  : null,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  ErpCodePill(
                                    text: '${filteredParts.length} Çeşit',
                                    icon: Icons.inventory_2_outlined,
                                  ),
                                  const SizedBox(width: 8),
                                  ErpCodePill(
                                    text: 'Stok: $totalStockCount Adet',
                                  ),
                                ],
                              ),
                              if (isAdminOrPatron)
                                Text(
                                  'Envanter Değeri: ${currencyFormat.format(totalInventoryValue)}',
                                  style: ErpTheme.tabular(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.successGreen,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (filteredParts.isEmpty)
                      Expanded(
                        child: StateFeedbackWidget.empty(
                          message: _searchQuery.isEmpty
                              ? '"${widget.brandName}" markasına ait henüz parça bulunmuyor.'
                              : '"$_searchQuery" aramasına uygun parça bulunamadı.',
                        ),
                      )
                    else if (isWide)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: ErpDataTable<SparePart>(
                            scrollController: _scrollController,
                            hasMoreLoading: notifier.hasMore,
                            items: filteredParts,
                            onRowTap: (part) => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => PartDetailPage(part: part),
                              ),
                            ),
                            columns: [
                              const ErpTableColumn(
                                label: 'OEM / Barkod',
                                fixedWidth: 160,
                              ),
                              const ErpTableColumn(
                                label: 'Parça Adı & Uyumlu Araçlar',
                                flex: 4,
                              ),
                              const ErpTableColumn(
                                label: 'Raf',
                                fixedWidth: 90,
                              ),
                              const ErpTableColumn(
                                label: 'Stok Durumu',
                                fixedWidth: 136,
                                alignment: Alignment.centerRight,
                              ),
                              if (isAdminOrPatron)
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
                              const ErpTableColumn(
                                label: 'Hızlı Satış',
                                fixedWidth: 90,
                                alignment: Alignment.centerRight,
                              ),
                            ],
                            rowBuilder: (ctx, part, _) {
                              final isOut = part.stockQuantity <= 0;
                              final isCrit = !isOut &&
                                  part.stockQuantity <= part.criticalStockLevel;
                              final statusColor = isOut
                                  ? AppColors.dangerRed
                                  : (isCrit
                                      ? AppColors.warningAmber
                                      : AppColors.successGreen);
                              return [
                                ErpCodePill(
                                  text: part.oemCode?.isNotEmpty == true
                                      ? part.oemCode!
                                      : (part.barcode ?? '-'),
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(right: 12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                                Text(
                                  part.location ?? '-',
                                  style: ErpTheme.tabular(
                                    fontSize: 12,
                                    color: AppColors.textSecondary(ctx),
                                  ),
                                ),
                                ErpStatusBadge(
                                  label: isOut
                                      ? 'Tükendi (0)'
                                      : '${part.stockQuantity} Adet',
                                  color: statusColor,
                                ),
                                if (isAdminOrPatron)
                                  Text(
                                    currencyFormat.format(part.buyPrice),
                                    style: ErpTheme.tabular(
                                      fontSize: 12.5,
                                      color: AppColors.textSecondary(ctx),
                                    ),
                                  ),
                                Text(
                                  currencyFormat.format(part.sellPrice),
                                  style: ErpTheme.tabular(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary(ctx),
                                  ),
                                ),
                                IconButton(
                                  onPressed: isOut
                                      ? null
                                      : () => _showQuickSaleModal(
                                            ctx,
                                            ref,
                                            part,
                                          ),
                                  tooltip: 'Hızlı Satış Yap',
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    Icons.shopping_cart_checkout_rounded,
                                    size: 16,
                                    color: isOut
                                        ? AppColors.textTertiary(ctx)
                                        : AppColors.energeticOrange,
                                  ),
                                ),
                              ];
                            },
                          ),
                        ),
                      )
                    else
                      Expanded(
                        child: RefreshIndicator(
                          onRefresh: () async {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                            await _loadBrandParts();
                          },
                          child: ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 88),
                            itemCount: filteredParts.length,
                            itemBuilder: (context, index) {
                              final part = filteredParts[index];
                              return ProductCard(
                                part: part,
                                showAdminPrice: isAdminOrPatron,
                                onQuickSale: part.stockQuantity <= 0
                                    ? null
                                    : () => _showQuickSaleModal(
                                          context,
                                          ref,
                                          part,
                                        ),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) =>
                                        PartDetailPage(part: part),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                  ],
                );
              },
              loading: () => const PartListShimmer(),
              error: (error, _) => StateFeedbackWidget.error(
                error: error,
                onRetry: _loadBrandParts,
              ),
            ),
      floatingActionButton: isWide
          ? null
          : FloatingActionButton.extended(
              heroTag: 'brand_parts_fab',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const AddPartPage()),
              ),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('Yeni Parça Ekle'),
            ),
    );
  }

  void _showQuickSaleModal(
    BuildContext context,
    WidgetRef ref,
    SparePart part,
  ) {
    int qty = 1;
    final sellPriceCtrl =
        TextEditingController(text: part.sellPrice.toStringAsFixed(2));

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface(context),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final currentUnitPrice =
                double.tryParse(sellPriceCtrl.text) ?? part.sellPrice;
            final currentTotal = currentUnitPrice * qty;

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 18,
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Hızlı Satış',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  Divider(color: AppColors.border(context)),
                  const SizedBox(height: 8),
                  Text(
                    part.name,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Mevcut Stok: ${part.stockQuantity} Adet',
                    style: ErpTheme.tabular(
                      fontSize: 12,
                      color: part.stockQuantity <= 3
                          ? AppColors.dangerRed
                          : AppColors.textSecondary(context),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: sellPriceCtrl,
                          style: ErpTheme.tabular(
                            fontSize: 14,
                            color: AppColors.textPrimary(context),
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Birim Satış Fiyatı (₺)',
                          ),
                          onChanged: (_) => setModalState(() {}),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: AppColors.borderStrong(context),
                          ),
                          borderRadius:
                              BorderRadius.circular(ErpTheme.inputRadius),
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.remove, size: 18),
                              onPressed: qty > 1
                                  ? () => setModalState(() => qty--)
                                  : null,
                            ),
                            Text(
                              '$qty',
                              style: ErpTheme.tabular(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.add, size: 18),
                              onPressed: qty < part.stockQuantity
                                  ? () => setModalState(() => qty++)
                                  : null,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.bg(context),
                      borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                      border: Border.all(color: AppColors.border(context)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Toplam Tutar:',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                        Text(
                          currencyFormat.format(currentTotal),
                          style: ErpTheme.tabular(
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.check_circle_outline, size: 18),
                      label: const Text('Satışı Onayla ve Stoktan Düş'),
                      onPressed: () async {
                        final parsedPrice =
                            double.tryParse(sellPriceCtrl.text) ??
                                part.sellPrice;
                        if (parsedPrice <= 0) {
                          SnackBarUtils.showError(
                            context,
                            'Geçerli bir satış fiyatı giriniz.',
                          );
                          return;
                        }

                        Navigator.pop(ctx);
                        try {
                          final sale = SaleRecord(
                            partId: part.id?.toString() ?? '',
                            partName: part.name,
                            quantity: qty,
                            unitPrice: parsedPrice,
                            totalPrice: parsedPrice * qty,
                            paymentMethod: 'Nakit',
                            createdAt: DateTime.now(),
                          );
                          await ref
                              .read(sparePartsProvider.notifier)
                              .recordSale(sale);
                          ref.invalidate(brandPartsProvider(widget.brandName));
                          ref.invalidate(sparePartsProvider);
                          ref.invalidate(brandSummaryProvider);
                          if (context.mounted) {
                            SnackBarUtils.showSuccess(
                              context,
                              '$qty adet "${part.name}" satışı kaydedildi.',
                            );
                          }
                        } catch (e) {
                          if (context.mounted) {
                            SnackBarUtils.showError(
                              context,
                              DioErrorHandler.getErrorMessage(e),
                            );
                          }
                        }
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
