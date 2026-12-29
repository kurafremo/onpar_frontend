import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../constants/app_colors.dart';
import '../theme/erp_theme.dart';
import '../theme/theme_provider.dart';
import '../utils/snackbar_utils.dart';
import '../../features/agents/views/agent_control_center_page.dart';
import '../../features/spare_parts/models/spare_part_model.dart';
import '../../features/spare_parts/providers/auth_provider.dart';
import '../../features/spare_parts/providers/customer_provider.dart';
import '../../features/spare_parts/providers/spare_part_provider.dart';
import '../../features/spare_parts/providers/supplier_provider.dart';
import '../../features/spare_parts/views/add_part_page.dart';
import '../../features/spare_parts/views/label_queue_page.dart';
import '../../features/spare_parts/views/critical_stock_page.dart';
import '../../features/spare_parts/views/customer_detail_page.dart';
import '../../features/spare_parts/views/part_detail_page.dart';
import '../../features/spare_parts/views/price_approvals_page.dart';
import '../../features/spare_parts/views/purchase_invoices_page.dart';
import '../../features/spare_parts/views/sale_price_queue_page.dart';
import '../../features/spare_parts/repositories/sale_price_queue_repository.dart';
import '../../features/spare_parts/views/supplier_detail_page.dart';
import '../../features/toros/providers/toros_provider.dart';
import '../../features/toros/views/new_work_order_page.dart';
import '../../features/toros/views/toros_customer_detail_page.dart';
import '../../features/toros/views/toros_vehicle_detail_page.dart';
import '../../features/toros/views/work_order_detail_page.dart';
import 'barcode_action_bottom_sheet.dart';
import 'erp_ui.dart';

class _PaletteEntry {
  final String category;
  final String title;
  final String subtitle;
  final String? trailingValue;
  final String? plateBadge;
  final IconData icon;
  final Color iconColor;
  final VoidCallback onSelect;

  const _PaletteEntry({
    required this.category,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.iconColor,
    required this.onSelect,
    this.trailingValue,
    this.plateBadge,
  });
}

/// Masaüstü Global Hızlı Arama & Komut Paleti (Ctrl+K / Esc)
class ErpCommandPaletteDialog extends ConsumerStatefulWidget {
  const ErpCommandPaletteDialog({super.key});

  static bool _isOpen = false;
  static bool get isOpen => _isOpen;

  static Future<void> show(BuildContext context) async {
    if (_isOpen) return;
    final targetContext = rootNavigatorKey.currentContext ?? context;
    if (!targetContext.mounted) return;

    _isOpen = true;
    try {
      await showDialog<void>(
        context: targetContext,
        barrierDismissible: true,
        barrierColor: Colors.black.withValues(alpha: 0.45),
        builder: (_) => const ErpCommandPaletteDialog(),
      );
    } finally {
      _isOpen = false;
    }
  }

  @override
  ConsumerState<ErpCommandPaletteDialog> createState() =>
      _ErpCommandPaletteDialogState();
}

class _ErpCommandPaletteDialogState
    extends ConsumerState<ErpCommandPaletteDialog> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final NumberFormat _currency =
      NumberFormat.currency(locale: 'tr_TR', symbol: '₺');

  String _query = '';
  int _selectedIndex = 0;
  Timer? _debounce;
  List<SparePart> _remoteParts = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    final trimmed = value.trim();
    setState(() {
      _query = trimmed;
      _selectedIndex = 0;
    });

    _debounce?.cancel();
    final user = ref.read(authStateProvider);
    if (trimmed.length >= 2 && (user?.canAccessOnPar ?? false)) {
      _debounce = Timer(const Duration(milliseconds: 180), () async {
        try {
          final results = await ref
              .read(sparePartRepositoryProvider)
              .getSpareParts(query: trimmed, limit: 8);
          if (mounted && _query == trimmed) {
            setState(() => _remoteParts = results);
          }
        } catch (_) {}
      });
    } else if (_remoteParts.isNotEmpty) {
      setState(() => _remoteParts = const []);
    }
  }

  void _pushFromRoot(Widget page) {
    Navigator.of(context).pop();
    final nav = rootNavigatorKey.currentState;
    if (nav != null) {
      nav.push(MaterialPageRoute(builder: (_) => page));
    }
  }

  List<_PaletteEntry> _buildEntries() {
    final user = ref.watch(authStateProvider);
    final isAdmin = user?.isAdmin ?? false;
    final canOnPar = user?.canAccessOnPar ?? false;
    final canToros = user?.canAccessToros ?? false;
    final salePriceCount = isAdmin ? (ref.watch(salePriceQueueCountProvider).value ?? 0) : 0;
    final q = _query.toLowerCase();

    final List<_PaletteEntry> entries = [];

    // 1. HIZLI AKSİYONLAR
    final List<_PaletteEntry> quickActions = [
      if (canToros)
        _PaletteEntry(
          category: 'HIZLI İŞLEM',
          title: 'Yeni İş Emri / Araç Kabul',
          subtitle: 'Plaka ve müşteri ile yeni servis kaydı oluştur',
          icon: Icons.car_repair_rounded,
          iconColor: AppColors.energeticOrange,
          onSelect: () => _pushFromRoot(const NewWorkOrderPage()),
        ),
      if (canOnPar)
        _PaletteEntry(
          category: 'HIZLI İŞLEM',
          title: 'Hızlı Satış / POS Kasası',
          subtitle: 'Barkod veya OEM ile perakende / veresiye satış yap',
          icon: Icons.shopping_cart_checkout_rounded,
          iconColor: AppColors.accentBlue,
          onSelect: () {
            Navigator.of(context).pop();
            if (isAdmin) {
              ref
                  .read(activeModuleProvider.notifier)
                  .switchModule(ActiveErpModule.onPar);
            }
            ref.read(activeBottomTabIndexProvider.notifier).setTab(2);
          },
        ),
      if (canOnPar)
        _PaletteEntry(
          category: 'HIZLI İŞLEM',
          title: 'Yeni Yedek Parça Kartı Ekle',
          subtitle: 'Stok kataloğuna yeni OEM / barkodlu parça tanımla',
          icon: Icons.add_box_outlined,
          iconColor: AppColors.corporateNavy,
          onSelect: () => _pushFromRoot(const AddPartPage()),
        ),
      if (canOnPar)
        _PaletteEntry(
          category: 'HIZLI İŞLEM',
          title: 'Toplu Etiket Kuyruğu (Mal Kabul)',
          subtitle: 'Gelen partiyi art arda okut, tüm etiketleri sırayla bas',
          icon: Icons.queue_rounded,
          iconColor: AppColors.energeticOrange,
          onSelect: () => _pushFromRoot(const LabelQueuePage()),
        ),
      if (canOnPar)
        _PaletteEntry(
          category: 'HIZLI İŞLEM',
          title: 'Kritik & Tükenen Stok Uyarıları',
          subtitle: 'Kritik eşik altındaki ve sıfırlanan tüm parçaları görüntüle',
          icon: Icons.warning_amber_rounded,
          iconColor: AppColors.dangerRed,
          onSelect: () => _pushFromRoot(const CriticalStockPage()),
        ),
      if (isAdmin)
        _PaletteEntry(
          category: 'HIZLI İŞLEM',
          title: 'Fatura İçe Aktarma & Stok Onay',
          subtitle: 'Tedarikçi faturasını XML, PDF veya fotoğraftan stoğa işle',
          icon: Icons.receipt_long_outlined,
          iconColor: AppColors.accentBlue,
          onSelect: () => _pushFromRoot(const PurchaseInvoicesPage()),
        ),
      if (isAdmin)
        _PaletteEntry(
          category: 'HIZLI İŞLEM',
          title: 'Fiyat Onay Masası',
          subtitle: 'B2B fiyat ajanı önerilerini incele ve onayla',
          icon: Icons.verified_outlined,
          iconColor: AppColors.successGreen,
          onSelect: () => _pushFromRoot(const PriceApprovalsPage()),
        ),
      if (isAdmin)
        _PaletteEntry(
          category: 'HIZLI İŞLEM',
          title: 'Satış Fiyatı Güncelleme',
          subtitle: salePriceCount > 0
              ? '$salePriceCount ürün satış fiyatı bekliyor'
              : 'Alışı değişen ve yeni ürünlerin satış fiyatını onayla',
          icon: Icons.sell_outlined,
          iconColor: AppColors.accentBlue,
          onSelect: () => _pushFromRoot(const SalePriceQueuePage()),
        ),
      if (isAdmin)
        _PaletteEntry(
          category: 'HIZLI İŞLEM',
          title: 'Ajan Kontrol Merkezi',
          subtitle: 'Ajan başarısı, site engelleri, öğrenme hafızası ve sorun teşhisi',
          icon: Icons.smart_toy_outlined,
          iconColor: AppColors.accentBlue,
          onSelect: () => _pushFromRoot(const AgentControlCenterPage()),
        ),
      _PaletteEntry(
        category: 'SİSTEM',
        title: 'Açık / Koyu Tema Değiştir',
        subtitle: 'Aydınlık ve koyu endüstriyel çalışma teması arasında geçiş yap',
        icon: Icons.contrast_rounded,
        iconColor: AppColors.textMuted,
        onSelect: () {
          Navigator.of(context).pop();
          ref.read(themeModeProvider.notifier).toggleTheme();
        },
      ),
    ];

    if (q.isEmpty) {
      entries.addAll(quickActions);
    } else {
      entries.addAll(
        quickActions.where(
          (a) =>
              a.title.toLowerCase().contains(q) ||
              a.subtitle.toLowerCase().contains(q),
        ),
      );
    }

    // 2. PLAKA & İŞ EMİRLERİ (TOROS)
    if (canToros) {
      final orders = ref.watch(workOrdersProvider).value ?? const [];
      final matchedOrders = orders.where((wo) {
        if (q.isEmpty) return true;
        final plate = (wo.plateNumber ?? wo.vehiclePlate ?? '').toLowerCase();
        final orderNo = wo.orderNumber.toLowerCase();
        final cust = (wo.customerName ?? wo.guestCustomerName ?? '').toLowerCase();
        final veh = (wo.vehicleInfo ?? '').toLowerCase();
        return plate.contains(q) ||
            orderNo.contains(q) ||
            cust.contains(q) ||
            veh.contains(q);
      }).take(q.isEmpty ? 3 : 6);

      for (final wo in matchedOrders) {
        final plate = wo.plateNumber ?? wo.vehiclePlate ?? '';
        entries.add(
          _PaletteEntry(
            category: 'İŞ EMRİ',
            title: '${wo.orderNumber} • ${wo.vehicleInfo ?? "Araç Kaydı"}',
            subtitle: wo.customerName ?? wo.guestCustomerName ?? 'Misafir Müşteri',
            plateBadge: plate.isNotEmpty ? plate : null,
            trailingValue: _currency.format(wo.grandTotal),
            icon: Icons.assignment_outlined,
            iconColor: AppColors.energeticOrange,
            onSelect: () => _pushFromRoot(WorkOrderDetailPage(workOrderId: wo.id)),
          ),
        );
      }

      if (q.isNotEmpty) {
        final vehicles = ref.watch(torosVehiclesProvider(null)).value ?? const [];
        final matchedVehicles = vehicles.where((v) {
          return v.plateNumber.toLowerCase().contains(q) ||
              v.fullTitle.toLowerCase().contains(q) ||
              v.ownerDisplayName.toLowerCase().contains(q);
        }).take(4);

        for (final v in matchedVehicles) {
          entries.add(
            _PaletteEntry(
              category: 'ARAÇ KARNESİ',
              title: v.fullTitle,
              subtitle: 'Sahibi: ${v.ownerDisplayName}',
              plateBadge: v.plateNumber,
              trailingValue: '${NumberFormat.decimalPattern('tr_TR').format(v.mileage)} KM',
              icon: Icons.directions_car_outlined,
              iconColor: AppColors.accentBlue,
              onSelect: () => _pushFromRoot(
                TorosVehicleDetailPage(vehicleId: v.id, plate: v.plateNumber),
              ),
            ),
          );
        }
      }
    }

    // 3. YEDEK PARÇA / OEM / BARKOD (ONPAR)
    if (canOnPar) {
      final localParts = ref.watch(sparePartsProvider).value ?? const [];
      final Map<String, SparePart> merged = {};
      for (final p in [..._remoteParts, ...localParts]) {
        final key = p.id ?? '${p.name}_${p.oemCode}';
        merged.putIfAbsent(key, () => p);
      }

      final matchedParts = merged.values.where((p) {
        if (q.isEmpty) return true;
        return p.name.toLowerCase().contains(q) ||
            (p.oemCode?.toLowerCase().contains(q) ?? false) ||
            (p.barcode?.toLowerCase().contains(q) ?? false) ||
            (p.brand?.toLowerCase().contains(q) ?? false);
      }).take(q.isEmpty ? 3 : 8);

      for (final p in matchedParts) {
        entries.add(
          _PaletteEntry(
            category: 'STOK / OEM',
            title: p.name,
            subtitle:
                'OEM: ${p.oemCode ?? "-"} • Stok: ${p.stockQuantity} Adet • ${p.brand ?? "-"}',
            trailingValue: _currency.format(p.sellPrice),
            icon: Icons.inventory_2_outlined,
            iconColor: AppColors.accentBlue,
            onSelect: () => _pushFromRoot(PartDetailPage(part: p)),
          ),
        );
      }
    }

    // 4. CARİ HESAPLAR (MÜŞTERİ & TEDARİKÇİ)
    if (q.isNotEmpty) {
      if (canOnPar) {
        final customers = ref.watch(customerProvider).value ?? const [];
        for (final c in customers
            .where((c) =>
                c.name.toLowerCase().contains(q) ||
                (c.companyName?.toLowerCase().contains(q) ?? false) ||
                (c.phone?.contains(q) ?? false))
            .take(5)) {
          entries.add(
            _PaletteEntry(
              category: 'ONPAR CARİ',
              title: c.name,
              subtitle: c.companyName ?? c.phone ?? 'Veresiye Müşterisi',
              trailingValue: _currency.format(c.balance),
              icon: Icons.person_outline_rounded,
              iconColor: AppColors.corporateNavy,
              onSelect: () => _pushFromRoot(CustomerDetailPage(customer: c)),
            ),
          );
        }

        final suppliers = ref.watch(supplierProvider).value ?? const [];
        for (final s in suppliers
            .where((s) =>
                s.name.toLowerCase().contains(q) ||
                (s.contactPerson?.toLowerCase().contains(q) ?? false) ||
                (s.phone?.contains(q) ?? false))
            .take(4)) {
          entries.add(
            _PaletteEntry(
              category: 'TEDARİKÇİ',
              title: s.name,
              subtitle: s.contactPerson ?? s.phone ?? 'Tedarikçi Cari Kartı',
              trailingValue: _currency.format(s.balance),
              icon: Icons.local_shipping_outlined,
              iconColor: AppColors.warningAmber,
              onSelect: () => _pushFromRoot(SupplierDetailPage(supplier: s)),
            ),
          );
        }
      }

      if (canToros) {
        final serviceCustomers =
            ref.watch(serviceCustomersProvider).value ?? const [];
        for (final sc in serviceCustomers
            .where((sc) =>
                sc.fullName.toLowerCase().contains(q) ||
                (sc.phone?.contains(q) ?? false) ||
                sc.plates.any((pl) => pl.toLowerCase().contains(q)))
            .take(4)) {
          entries.add(
            _PaletteEntry(
              category: 'SERVİS CARİ',
              title: sc.displayTitle,
              subtitle: sc.plates.isNotEmpty
                  ? 'Plakalar: ${sc.plates.join(", ")}'
                  : (sc.phone ?? 'Toros Servis Müşterisi'),
              trailingValue: _currency.format(sc.balance),
              icon: Icons.contacts_outlined,
              iconColor: AppColors.energeticOrange,
              onSelect: () => _pushFromRoot(
                TorosCustomerDetailPage(serviceCustomerId: sc.id),
              ),
            ),
          );
        }
      }
    }

    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final entries = _buildEntries();
    final safeSelected = entries.isEmpty
        ? 0
        : _selectedIndex.clamp(0, entries.length - 1);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () {
          if (entries.isNotEmpty) {
            setState(() => _selectedIndex = (safeSelected + 1) % entries.length);
          }
        },
        const SingleActivator(LogicalKeyboardKey.arrowUp): () {
          if (entries.isNotEmpty) {
            setState(
              () => _selectedIndex =
                  (safeSelected - 1 + entries.length) % entries.length,
            );
          }
        },
        const SingleActivator(LogicalKeyboardKey.enter): () {
          if (entries.isNotEmpty) {
            entries[safeSelected].onSelect();
          }
        },
      },
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 48),
        alignment: Alignment.topCenter,
        backgroundColor: AppColors.surface(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ErpTheme.modalRadius),
          side: BorderSide(color: AppColors.borderStrong(context), width: 1),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 500),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // ARAMA ÇUBUĞU
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: AppColors.textTertiary(context),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        focusNode: _focusNode,
                        onChanged: _onQueryChanged,
                        onSubmitted: (_) {
                          if (entries.isNotEmpty) {
                            entries[safeSelected].onSelect();
                          }
                        },
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary(context),
                          fontFeatures: ErpTheme.tabularFigures,
                        ),
                        decoration: InputDecoration(
                          hintText:
                              'Plaka (34ABC123), OEM kodu, parça adı veya müşteri ara...',
                          hintStyle: TextStyle(
                            fontSize: 13.5,
                            color: AppColors.textTertiary(context),
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          isDense: true,
                          contentPadding:
                              const EdgeInsets.symmetric(vertical: 6),
                        ),
                      ),
                    ),
                    if (_query.isNotEmpty)
                      IconButton(
                        onPressed: () {
                          _searchController.clear();
                          _onQueryChanged('');
                        },
                        icon: Icon(
                          Icons.clear_rounded,
                          size: 16,
                          color: AppColors.textTertiary(context),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    const SizedBox(width: 4),
                    _KeycapPill(label: 'ESC', onTap: () => Navigator.of(context).pop()),
                  ],
                ),
              ),
              Divider(height: 1, thickness: 1, color: AppColors.border(context)),

              // SONUÇ LİSTESİ
              Flexible(
                child: entries.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 36,
                        ),
                        child: Text(
                          '"$_query" için eşleşen plaka, OEM, parça veya cari bulunamadı.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 1),
                        itemBuilder: (context, index) {
                          final item = entries[index];
                          final isSelected = index == safeSelected;
                          return InkWell(
                            onTap: item.onSelect,
                            onHover: (hovering) {
                              if (hovering && _selectedIndex != index) {
                                setState(() => _selectedIndex = index);
                              }
                            },
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? AppColors.rowHover(context)
                                    : Colors.transparent,
                                borderRadius:
                                    BorderRadius.circular(ErpTheme.buttonRadius),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 30,
                                    height: 30,
                                    decoration: BoxDecoration(
                                      color: item.iconColor.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Icon(
                                      item.icon,
                                      size: 16,
                                      color: item.iconColor,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  if (item.plateBadge != null) ...[
                                    ErpPlateBadge(
                                      plate: item.plateBadge!,
                                      compact: true,
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 5,
                                                vertical: 1,
                                              ),
                                              decoration: BoxDecoration(
                                                color: AppColors.surfaceSubtle(
                                                  context,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                                border: Border.all(
                                                  color:
                                                      AppColors.border(context),
                                                ),
                                              ),
                                              child: Text(
                                                item.category,
                                                style: TextStyle(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w700,
                                                  letterSpacing: 0.4,
                                                  color: AppColors.textTertiary(
                                                    context,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                item.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppColors.textPrimary(
                                                    context,
                                                  ),
                                                  fontFeatures:
                                                      ErpTheme.tabularFigures,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          item.subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color:
                                                AppColors.textTertiary(context),
                                            fontFeatures:
                                                ErpTheme.tabularFigures,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (item.trailingValue != null) ...[
                                    const SizedBox(width: 8),
                                    Text(
                                      item.trailingValue!,
                                      style: ErpTheme.tabular(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary(context),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.keyboard_return_rounded,
                                    size: 14,
                                    color: isSelected
                                        ? AppColors.energeticOrange
                                        : Colors.transparent,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),

              // ALT KISAYOL BİLGİ ŞERİDİ
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle(context),
                  border: Border(
                    top: BorderSide(color: AppColors.border(context), width: 1),
                  ),
                ),
                child: Row(
                  children: [
                    const _KeycapPill(label: '↑↓'),
                    const SizedBox(width: 5),
                    Text(
                      'Gezin',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textTertiary(context),
                      ),
                    ),
                    const SizedBox(width: 14),
                    const _KeycapPill(label: 'ENTER'),
                    const SizedBox(width: 5),
                    Text(
                      'Aç',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textTertiary(context),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'Global Arama (Ctrl+K)',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textTertiary(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KeycapPill extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const _KeycapPill({required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: AppColors.borderStrong(context), width: 1),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontFamily: 'Consolas',
          fontWeight: FontWeight.w700,
          color: AppColors.textSecondary(context),
        ),
      ),
    );
    if (onTap == null) return pill;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: pill,
    );
  }
}
