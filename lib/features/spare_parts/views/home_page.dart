// lib/features/spare_parts/views/home_page.dart

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../providers/spare_part_provider.dart';
import '../providers/auth_provider.dart';
import 'add_part_page.dart';
import 'part_detail_page.dart';
import 'sales_ledger_page.dart';
import 'app_drawer.dart';
import 'new_sale_page.dart';
import 'critical_stock_page.dart';
import 'price_approvals_page.dart';
import '../providers/price_approvals_provider.dart';
import '../../../core/navigation/shell_navigation.dart';
import '../../../core/services/hardware_barcode_service.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/product_card.dart';
import '../../../core/widgets/shimmer_loading.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../core/widgets/corporate_logo.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  Timer? _debounce;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final NumberFormat _currency =
      NumberFormat.currency(locale: 'tr_TR', symbol: '₺');

  void _onSearchChanged(String query) {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      ref.read(searchQueryProvider.notifier).updateQuery(query);
      ref.read(sparePartsProvider.notifier).search(query);
    });
  }

  void _onBarcodeScanned(String barcode) {
    if (barcode.trim().isEmpty) return;
    _searchController.clear();
    FocusScope.of(context).unfocus();
    ref.read(searchQueryProvider.notifier).updateQuery('');

    Navigator.push(
      context,
      shellPageRoute(
        ShellPage.pos,
        (context) => NewSalePage(initialBarcode: barcode.trim()),
      ),
    );
  }

  Future<void> _scanBarcodeWithCamera() async {
    final barcode = await HardwareBarcodeService().scanWithCamera(context);
    if (!mounted) return;
    if (barcode != null && barcode.isNotEmpty) {
      _onBarcodeScanned(barcode);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Widget _buildActionCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required VoidCallback onTap,
    double width = 240,
  }) {
    return SizedBox(
      width: width,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface(context),
            borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
            border: Border.all(color: AppColors.border(context), width: 1),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
                  border: Border.all(
                    color: accentColor.withValues(alpha: 0.25),
                  ),
                ),
                child: Icon(icon, color: accentColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textTertiary(context),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textTertiary(context),
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final partsAsync = ref.watch(sparePartsProvider);
    final user = ref.watch(authStateProvider);
    final isAdmin = user?.isAdmin ?? false;
    final searchQuery = ref.watch(searchQueryProvider);
    final dailySalesAsync = ref.watch(dailySalesProvider);
    final isDesktopShell = MediaQuery.sizeOf(context).width >= 960;

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      drawer: isDesktopShell ? null : const AppDrawer(),
      appBar: AppBar(
        automaticallyImplyLeading: !isDesktopShell,
        title: const CorporateLogo(
          isVertical: false,
          iconSize: 28,
          fontSize: 17,
        ),
        actions: [
          if (!isDesktopShell)
            IconButton(
              icon: Icon(
                ref.watch(themeModeProvider) == ThemeMode.dark
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
              ),
              tooltip: 'Açık / Koyu Tema',
              onPressed: () =>
                  ref.read(themeModeProvider.notifier).toggleTheme(),
            ),
          if (isAdmin) ...[
            Consumer(
              builder: (context, ref, _) {
                final pendingAsync = ref.watch(pendingApprovalsProvider);
                final pendingCount = pendingAsync.value?.length ?? 0;
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.verified_outlined),
                      tooltip: 'Fiyat Onay Masası',
                      onPressed: () {
                        Navigator.push(
                          context,
                          shellPageRoute(
                            ShellPage.priceApprovals,
                            (_) => const PriceApprovalsPage(),
                          ),
                        );
                      },
                    ),
                    if (pendingCount > 0)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.energeticOrange,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$pendingCount',
                            style: ErpTheme.tabular(
                              color: Colors.white,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(width: 6),
          ],
        ],
      ),
      body: CustomScrollView(
        slivers: [
          // 1. KULLANICI KARŞILAMA
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.surface(context),
                      borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                      border: Border.all(color: AppColors.border(context)),
                    ),
                    child: Icon(
                      Icons.person_outline_rounded,
                      color: AppColors.textSecondary(context),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'İyi çalışmalar, ${user?.username ?? "Kullanıcı"}',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      Text(
                        user?.roleDisplayTitle ??
                            'Yedek Parça Satış (Parts Sales)',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textTertiary(context),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // 2. GÜNLÜK FİNANSAL ÖZET ŞERİDİ (Sadece Admin)
          if (isAdmin)
            SliverToBoxAdapter(
              child: dailySalesAsync.when(
                data: (sales) {
                  double todayRevenue = 0;
                  int todaySalesCount = 0;
                  for (final sale in sales) {
                    todayRevenue += sale.totalPrice;
                    todaySalesCount += sale.quantity;
                  }
                  return Container(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppColors.surface(context),
                      borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                      border: Border.all(color: AppColors.border(context)),
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 16,
                      runSpacing: 12,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'BUGÜNKÜ ONPAR CİROSU',
                                  style: TextStyle(
                                    color: AppColors.textTertiary(context),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const ErpStatusBadge(
                                  label: 'Aktif Kasa',
                                  color: AppColors.successGreen,
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _currency.format(todayRevenue),
                              style: ErpTheme.tabular(
                                color: AppColors.textPrimary(context),
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.bg(context),
                            borderRadius:
                                BorderRadius.circular(ErpTheme.cardRadius),
                            border: Border.all(color: AppColors.border(context)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'Günlük Satış Hacmi',
                                style: TextStyle(
                                  color: AppColors.textTertiary(context),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${sales.length} İşlem • $todaySalesCount Adet Parça',
                                style: ErpTheme.tabular(
                                  color: AppColors.energeticOrange,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
                loading: () => const SizedBox(
                  height: 80,
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, _) => const SizedBox.shrink(),
              ),
            ),

          // 3. KRİTİK STOK UYARISI (Tüm katalog genelinde critical_only sorgusu ile)
          SliverToBoxAdapter(
            child: ref.watch(criticalSparePartsProvider).maybeWhen(
              data: (parts) {
                final criticalCount = parts
                    .where(
                      (p) =>
                          p.stockQuantity > 0 &&
                          p.stockQuantity <= p.criticalStockLevel,
                    )
                    .length;
                final outOfStockCount =
                    parts.where((p) => p.stockQuantity == 0).length;
                if (criticalCount == 0 && outOfStockCount == 0) {
                  return const SizedBox.shrink();
                }

                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 6,
                  ),
                  child: InkWell(
                    onTap: () => Navigator.push(
                      context,
                      shellPageRoute(
                        ShellPage.criticalStock,
                        (_) => const CriticalStockPage(),
                      ),
                    ),
                    borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.dangerRed.withValues(alpha: 0.08),
                        border: Border.all(
                          color: AppColors.dangerRed.withValues(alpha: 0.3),
                        ),
                        borderRadius:
                            BorderRadius.circular(ErpTheme.cardRadius),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            color: AppColors.dangerRed,
                            size: 20,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Kritik Stok Uyarısı',
                                  style: TextStyle(
                                    color: AppColors.dangerRed,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                  ),
                                ),
                                Text(
                                  '$outOfStockCount kalem tükendi, $criticalCount kalem kritik eşikte.',
                                  style: ErpTheme.tabular(
                                    color: AppColors.textSecondary(context),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: AppColors.dangerRed,
                            size: 18,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
              orElse: () => const SizedBox.shrink(),
            ),
          ),

          // 4. HIZLI PARÇA SORGULAMA ÇUBUĞU
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'PARÇA SORGULA / BARKOD OKUT',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      letterSpacing: 0.5,
                      color: AppColors.textTertiary(context),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    onChanged: _onSearchChanged,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textPrimary(context),
                      fontFeatures: ErpTheme.tabularFigures,
                    ),
                    onSubmitted: (query) {
                      _debounce?.cancel();
                      ref.read(searchQueryProvider.notifier).updateQuery(query);
                      ref.read(sparePartsProvider.notifier).search(query.trim());
                    },
                    decoration: InputDecoration(
                      hintText:
                          'OEM Kodu, Barkod, Parça Adı veya Araç Modeli...',
                      prefixIcon: HardwareBarcodeService.isDesktopPlatform
                          ? const Icon(Icons.search_rounded, size: 18)
                          : IconButton(
                              icon: const Icon(
                                Icons.qr_code_scanner_rounded,
                                color: AppColors.energeticOrange,
                                size: 18,
                              ),
                              onPressed: _scanBarcodeWithCamera,
                            ),
                      suffixIcon: searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 17),
                              onPressed: () {
                                _searchController.clear();
                                _onSearchChanged('');
                              },
                            )
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 5. HIZLI İŞLEMLER
          if (searchQuery.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final cols = constraints.maxWidth >= 760
                        ? 2
                        : 1;
                    const gap = 12.0;
                    final cardW =
                        (constraints.maxWidth - gap * (cols - 1)) / cols;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'HIZLI İŞLEMLER',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textTertiary(context),
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: [
                            _buildActionCard(
                              context,
                              title: 'Hızlı Satış (POS)',
                              subtitle: 'Barkod ve cari destekli perakende satış',
                              icon: Icons.shopping_cart_checkout_rounded,
                              accentColor: AppColors.energeticOrange,
                              width: cardW,
                              onTap: () => Navigator.push(
                                context,
                                shellPageRoute(
                                  ShellPage.pos,
                                  (_) => const NewSalePage(),
                                ),
                              ),
                            ),
                            _buildActionCard(
                              context,
                              title: 'Satış Defteri',
                              subtitle: 'Günlük kasa hareketleri ve PDF rapor',
                              icon: Icons.receipt_long_outlined,
                              accentColor: AppColors.accentBlue,
                              width: cardW,
                              onTap: () => Navigator.push(
                                context,
                                shellPageRoute(
                                  ShellPage.salesLedger,
                                  (_) => const SalesLedgerPage(),
                                ),
                              ),
                            ),
                            _buildActionCard(
                              context,
                              title: 'Yeni Parça Ekle',
                              subtitle: 'OEM / barkod ile yeni stok kartı aç',
                              icon: Icons.add_box_outlined,
                              accentColor: AppColors.successGreen,
                              width: cardW,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const AddPartPage(),
                                ),
                              ),
                            ),
                            if (isAdmin)
                              _buildActionCard(
                                context,
                                title: 'Fiyat Onay Masası',
                                subtitle: 'B2B fiyat ajanı önerilerini denetle',
                                icon: Icons.verified_outlined,
                                accentColor: AppColors.warningAmber,
                                width: cardW,
                                onTap: () => Navigator.push(
                                  context,
                                  shellPageRoute(
                                    ShellPage.priceApprovals,
                                    (_) => const PriceApprovalsPage(),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),

          // 6. ARAMA SONUÇLARI
          if (searchQuery.isNotEmpty)
            partsAsync.when(
              data: (parts) {
                if (parts.isEmpty) {
                  return SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: StateFeedbackWidget.empty(
                        title: 'Aranan Parça Bulunamadı',
                        message:
                            '"$searchQuery" ile eşleşen stok kaydı bulunamadı.',
                      ),
                    ),
                  );
                }
                return SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 6,
                  ),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final part = parts[index];
                        return ProductCard(
                          part: part,
                          showAdminPrice: isAdmin,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => PartDetailPage(part: part),
                            ),
                          ),
                        );
                      },
                      childCount: parts.length,
                    ),
                  ),
                );
              },
              loading: () => const SliverToBoxAdapter(
                child:
                    SizedBox(height: 320, child: PartListShimmer(itemCount: 4)),
              ),
              error: (e, _) => SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 32,
                  ),
                  child: StateFeedbackWidget.error(
                    error: e,
                    customTitle: 'Parçalar Yüklenemedi',
                    onRetry: () => ref.invalidate(sparePartsProvider),
                  ),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 60)),
        ],
      ),
    );
  }
}
