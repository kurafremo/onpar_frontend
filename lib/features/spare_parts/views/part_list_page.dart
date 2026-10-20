import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/spare_part_provider.dart';
import '../models/spare_part_model.dart';
import '../../../core/widgets/product_card.dart';
import 'add_part_page.dart';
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
  String _searchQuery = '';
  String? _selectedBrand;
  bool _showBrandGrid = false;
  Timer? _debounceTimer;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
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
    _debounceTimer = Timer(const Duration(milliseconds: 350), () {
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

  // --- MARKA İSİM DÜZENLEME DİYALOĞU ---
  void _editBrand(String oldBrand) {
    if (oldBrand == 'Diğer / Markasız') return;

    final editCtrl = TextEditingController(text: oldBrand);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Markayı Düzenle',
            style: TextStyle(color: AppColors.corporateNavy, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: editCtrl,
          decoration: InputDecoration(
            labelText: 'Yeni Marka İsmi',
            labelStyle: const TextStyle(color: AppColors.corporateNavy),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.corporateNavy),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('İptal', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.corporateNavy,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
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
                AppSnackBar.showSuccess(context, 'Marka başarıyla güncellendi!');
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

  // --- MARKA SİLME DİYALOĞU ---
  void _deleteBrand(String brandName, int productCount) {
    if (brandName == 'Diğer / Markasız') return;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Markayı Sil',
            style: TextStyle(color: AppColors.dangerRed, fontWeight: FontWeight.bold)),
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
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () async {
              Navigator.pop(context);
              try {
                await ref
                    .read(sparePartsProvider.notifier)
                    .deleteBrand(brandName);
                if (!context.mounted) return;
                AppSnackBar.showSuccess(context, 'Marka ve tüm ürünleri başarıyla silindi!');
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

  @override
  Widget build(BuildContext context) {
    final isSearching = _searchQuery.trim().isNotEmpty;
    final allPartsAsync = ref.watch(sparePartsProvider);
    final brandSummaryAsync = ref.watch(brandSummaryProvider);

    return Scaffold(
      backgroundColor: AppColors.backgroundLight,
      appBar: AppBar(
        title: Text(
          _selectedBrand != null
              ? '$_selectedBrand Kataloğu'
              : (isSearching ? 'Parça Arama Sonuçları' : 'Ürün Kataloğu'),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: Icon(
              _showBrandGrid ? Icons.view_list_rounded : Icons.grid_view_rounded,
              color: AppColors.corporateNavy,
            ),
            tooltip: _showBrandGrid ? 'Liste Görünümü' : 'Marka Kartları',
            onPressed: () {
              setState(() {
                _showBrandGrid = !_showBrandGrid;
                if (_showBrandGrid) _selectedBrand = null;
              });
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // ── Search bar ────────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.corporateNavy.withValues(alpha: 0.07),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: TextField(
                controller: _searchController,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  hintText: 'Parça adı, OEM, Barkod veya Marka ara...',
                  hintStyle: TextStyle(color: Colors.grey[400], fontSize: 14),
                  prefixIcon: const Icon(Icons.search_rounded, color: AppColors.corporateNavy),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, color: Colors.grey),
                          onPressed: _clearSearch,
                        )
                      : null,
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),

          // ── 3. Yatay Kaydırılabilir Filtreleme Çipleri (Horizontal Chips) ──
          _buildBrandFilterChips(brandSummaryAsync),
          const SizedBox(height: 4),

          // ── Ana İçerik Bölgesi ────────────────────────────────────────────
          Expanded(
            child: _selectedBrand != null
                ? _buildBrandPartsList(_selectedBrand!)
                : (_showBrandGrid && !isSearching
                    ? _buildBrandGrid(brandSummaryAsync)
                    : _buildAllPartsList(allPartsAsync)),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'parts_list_fab',
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const AddPartPage()),
        ),
        backgroundColor: AppColors.corporateNavy,
        foregroundColor: Colors.white,
        elevation: 3,
        icon: const Icon(Icons.add_rounded, size: 22),
        label: const Text(
          'Yeni Parça Ekle',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, letterSpacing: 0.3),
        ),
      ),
    );
  }

  /// Yatay kaydırılabilir (Horizontal ListView) marka filtreleme çipleri
  Widget _buildBrandFilterChips(AsyncValue<List<Map<String, dynamic>>> brandSummaryAsync) {
    return brandSummaryAsync.when(
      data: (summaries) {
        final brands = <String>[];
        for (final item in summaries) {
          final brand = (item['brand'] as String? ?? '').trim();
          if (brand.isNotEmpty && brand != 'Diğer / Markasız' && !brands.contains(brand)) {
            brands.add(brand);
          }
        }
        brands.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

        // Eğer 'Diğer / Markasız' varsa en sona ekle
        final hasOther = summaries.any((item) => (item['brand'] as String? ?? '').trim() == 'Diğer / Markasız');
        if (hasOther) {
          brands.add('Diğer / Markasız');
        }

        return Container(
          height: 46,
          margin: const EdgeInsets.only(top: 2, bottom: 4),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: brands.length + 1,
            separatorBuilder: (context, index) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              if (index == 0) {
                final isSelected = _selectedBrand == null;
                return ChoiceChip(
                  showCheckmark: false,
                  avatar: Icon(
                    Icons.apps_rounded,
                    size: 15,
                    color: isSelected ? Colors.white : AppColors.corporateNavy,
                  ),
                  label: const Text('Tümü'),
                  labelStyle: TextStyle(
                    fontSize: 12.5,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                    color: isSelected ? Colors.white : const Color(0xFF334155),
                  ),
                  selected: isSelected,
                  selectedColor: AppColors.corporateNavy,
                  backgroundColor: Colors.white,
                  side: BorderSide(
                    color: isSelected ? AppColors.corporateNavy : const Color(0xFFCBD5E1),
                    width: isSelected ? 1.4 : 1.0,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  onSelected: (_) {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _selectedBrand = null;
                    });
                  },
                );
              }

              final brand = brands[index - 1];
              final isSelected = _selectedBrand == brand;
              return ChoiceChip(
                showCheckmark: false,
                avatar: Icon(
                  Icons.branding_watermark_outlined,
                  size: 14,
                  color: isSelected ? Colors.white : AppColors.corporateNavy,
                ),
                label: Text(brand),
                labelStyle: TextStyle(
                  fontSize: 12.5,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  color: isSelected ? Colors.white : const Color(0xFF334155),
                ),
                selected: isSelected,
                selectedColor: AppColors.corporateNavy,
                backgroundColor: Colors.white,
                side: BorderSide(
                  color: isSelected ? AppColors.corporateNavy : const Color(0xFFCBD5E1),
                  width: isSelected ? 1.4 : 1.0,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                onSelected: (selected) {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _selectedBrand = selected ? brand : null;
                    _showBrandGrid = false;
                  });
                },
              );
            },
          ),
        );
      },
      loading: () => SizedBox(
        height: 46,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: 6,
          separatorBuilder: (context, index) => const SizedBox(width: 8),
          itemBuilder: (context, index) => Container(
            width: 78,
            margin: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
          ),
        ),
      ),
      error: (e, stack) => const SizedBox.shrink(),
    );
  }

  /// Seçili markaya ait parçaları listeleyen görünüm
  Widget _buildBrandPartsList(String brand) {
    final brandPartsAsync = ref.watch(brandPartsProvider(brand));

    return brandPartsAsync.when(
      data: (brandParts) {
        final filteredParts = brandParts.where((part) {
          if (_searchQuery.trim().isEmpty) return true;
          final q = _searchQuery.toLowerCase();
          final nameMatch = part.name.toLowerCase().contains(q);
          final oemMatch = part.oemCode?.toLowerCase().contains(q) ?? false;
          final barcodeMatch = part.barcode?.toLowerCase().contains(q) ?? false;
          return nameMatch || oemMatch || barcodeMatch;
        }).toList();

        if (filteredParts.isEmpty) {
          return StateFeedbackWidget.empty(
            icon: Icons.search_off_rounded,
            title: '$brand İçin Parça Bulunamadı',
            message: _searchQuery.isNotEmpty
                ? '"$_searchQuery" aramasıyla eşleşen $brand parçası bulunamadı.'
                : '$brand markasına ait kayıtlı ürün bulunmuyor.',
            actionLabel: _searchQuery.isNotEmpty ? 'Aramayı Temizle' : 'Tüm Parçaları Göster',
            actionIcon: _searchQuery.isNotEmpty ? Icons.clear : Icons.apps_rounded,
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

        return RefreshIndicator(
          color: AppColors.corporateNavy,
          onRefresh: () async {
            ref.invalidate(brandPartsProvider(brand));
          },
          child: ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
            itemCount: filteredParts.length + 1,
            itemBuilder: (context, index) {
              if (index == filteredParts.length) return const SizedBox(height: 20);
              final part = filteredParts[index];
              return ProductCard(
                part: part,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => PartDetailPage(part: part)),
                ),
              );
            },
          ),
        );
      },
      loading: () => const Center(
        child: CircularProgressIndicator(color: AppColors.corporateNavy),
      ),
      error: (e, st) => StateFeedbackWidget.error(
        error: e,
        onRetry: () => ref.invalidate(brandPartsProvider(brand)),
      ),
    );
  }

  /// Tüm parçaları listeleyen genel katalog görünümü
  Widget _buildAllPartsList(AsyncValue<List<SparePart>> partsAsync) {
    return partsAsync.when(
      data: (parts) {
        if (parts.isEmpty) {
          return StateFeedbackWidget.empty(
            icon: Icons.search_off_rounded,
            title: 'Parça Bulunamadı',
            message: _searchQuery.isNotEmpty
                ? '"$_searchQuery" aramasıyla eşleşen parça kaydı bulunamadı.'
                : 'Katalogda henüz kayıtlı parça bulunmuyor.',
            actionLabel: _searchQuery.isNotEmpty ? 'Aramayı Temizle' : 'Yeni Parça Ekle',
            actionIcon: _searchQuery.isNotEmpty ? Icons.clear : Icons.add_rounded,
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

        return RefreshIndicator(
          color: AppColors.corporateNavy,
          onRefresh: () async {
            ref.invalidate(sparePartsProvider);
            ref.invalidate(brandSummaryProvider);
          },
          child: ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
            itemCount: parts.length + 1,
            itemBuilder: (context, index) {
              if (index == parts.length) return const SizedBox(height: 20);
              final part = parts[index];
              return ProductCard(
                part: part,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => PartDetailPage(part: part)),
                ),
              );
            },
          ),
        );
      },
      loading: () => const Center(
        child: CircularProgressIndicator(color: AppColors.corporateNavy),
      ),
      error: (e, st) => StateFeedbackWidget.error(
        error: e,
        onRetry: () => ref.read(sparePartsProvider.notifier).search(_searchQuery.trim()),
      ),
    );
  }

  /// Marka özet kartları ızgara görünümü
  Widget _buildBrandGrid(AsyncValue<List<Map<String, dynamic>>> brandSummaryAsync) {
    return brandSummaryAsync.when(
      data: (summaries) {
        if (summaries.isEmpty) {
          return StateFeedbackWidget.empty(
            icon: Icons.category_outlined,
            title: 'Kayıtlı Marka Bulunamadı',
            message:
                'Stokta henüz kayıtlı herhangi bir marka veya parça bulunmuyor.\nAlttaki butona dokunarak ilk parçanızı ekleyebilirsiniz.',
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
            final crossAxisCount = (constraints.maxWidth / 125).floor().clamp(2, 6);
            return RefreshIndicator(
              color: AppColors.energeticOrange,
              onRefresh: () async => ref.invalidate(brandSummaryProvider),
              child: GridView.builder(
                padding: const EdgeInsets.only(left: 16, right: 16, top: 10, bottom: 100),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  childAspectRatio: crossAxisCount <= 2 ? 1.35 : 1.05,
                ),
                itemCount: sortedList.length,
                itemBuilder: (context, index) {
                  final item = sortedList[index];
                  final brand = item['brand'] as String? ?? 'Diğer / Markasız';
                  final rawCount = item['total_items'] ??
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
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          width: double.infinity,
                          height: double.infinity,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.corporateNavy.withValues(alpha: 0.07),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                            border: Border.all(
                              color: AppColors.corporateNavy.withValues(alpha: 0.07),
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              CircleAvatar(
                                radius: 18,
                                backgroundColor: AppColors.corporateNavy.withValues(alpha: 0.08),
                                child: Text(
                                  isSystemBrand
                                      ? '?'
                                      : brand.isNotEmpty ? brand[0].toUpperCase() : '?',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.corporateNavy,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: Text(
                                  brand,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: AppColors.corporateNavy,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '$count Çeşit',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey[600],
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (!isSystemBrand)
                        Positioned(
                          top: 2,
                          right: 2,
                          child: PopupMenuButton<String>(
                            icon: const Icon(Icons.more_vert, size: 16, color: Colors.grey),
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            onSelected: (val) {
                              if (val == 'edit') {
                                _editBrand(brand);
                              } else if (val == 'delete') {
                                _deleteBrand(brand, count);
                              }
                            },
                            itemBuilder: (context) => [
                              const PopupMenuItem(
                                value: 'edit',
                                child: Row(children: [
                                  Icon(Icons.edit, size: 16, color: AppColors.corporateNavy),
                                  SizedBox(width: 8),
                                  Text('Düzenle'),
                                ]),
                              ),
                              const PopupMenuItem(
                                value: 'delete',
                                child: Row(children: [
                                  Icon(Icons.delete, size: 16, color: AppColors.dangerRed),
                                  SizedBox(width: 8),
                                  Text('Sil', style: TextStyle(color: AppColors.dangerRed)),
                                ]),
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
      error: (error, stack) => StateFeedbackWidget.error(
        error: error,
        onRetry: () => ref.refresh(brandSummaryProvider),
      ),
    );
  }
}
