import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../constants/constants.dart';
import '../../features/executive/providers/executive_provider.dart';
import '../../features/spare_parts/models/spare_part_model.dart';
import '../../features/spare_parts/providers/auth_provider.dart';
import '../../features/spare_parts/providers/cart_provider.dart';
import '../../features/spare_parts/providers/spare_part_provider.dart';
import '../../features/spare_parts/repositories/spare_part_repository.dart';
import '../../features/spare_parts/views/add_part_page.dart';
import '../../features/spare_parts/views/edit_part_page.dart';
import '../../features/toros/models/cross_shop_models.dart';
import '../../features/toros/models/work_order_model.dart';
import '../../features/toros/views/new_work_order_page.dart';
import '../../features/toros/providers/toros_provider.dart';
import '../../features/toros/views/work_order_detail_page.dart';
import '../constants/app_colors.dart';
import '../network/dio_error_handler.dart';
import '../services/hardware_barcode_service.dart';
import '../theme/erp_theme.dart';
import '../utils/plate_utils.dart';
import '../utils/snackbar_utils.dart';
import 'barcode_action_bottom_sheet.dart';
import 'erp_ui.dart';
import 'print_label_modal_sheet.dart';

/// ============================================================================
/// EVRENSEL AKILLI BARKOD AKSİYON MODALI (BarcodeQuickActionDialog)
/// ============================================================================
/// Hangi ERP ekranında olunursa olunsun (Patron Paneli, Stok, Toros, Cariler vb.)
/// Netum YHDA 1D/2D okuyucu ile barkod/karekod okutulduğunda anında açılır:
/// - Arka planda (yerel önbellek + API) anında sorgular.
/// - Klavyeden `1` / `2` / `3`, `↑` / `↓` yön tuşları + `Enter` veya fareyle tek tıkla çalışır.
class BarcodeQuickActionDialog extends ConsumerStatefulWidget {
  final String initialBarcode;
  final BarcodeScanDiagnostic? initialDiagnostic;

  const BarcodeQuickActionDialog({
    super.key,
    required this.initialBarcode,
    this.initialDiagnostic,
  });

  static bool isOpen = false;

  /// Barkod okutulduğu anda kullanıcının önünde açık olan Toros İş Emri Detay ekranının ID'si.
  /// Global dinleyici her taramada sıfırlar; WorkOrderDetailPage kendi yakalayıcısında doldurur.
  static int? activeWorkOrderIdHint;

  /// Açık bir Toros servis iş emrine hızlı parça aktarım penceresini açar.
  static Future<void> showTransferToWorkOrder(
    BuildContext context, {
    required String scannedCode,
    SparePart? matchedPart,
    int? preselectedWorkOrderId,
    int initialQuantity = 1,
  }) async {
    final safeCtx =
        context.mounted ? context : (rootNavigatorKey.currentContext ?? context);
    if (!safeCtx.mounted) return;
    HardwareBarcodeService().isGlobalModalSuppressed = true;
    try {
      await showDialog<void>(
        context: safeCtx,
        builder: (dCtx) => _QuickTransferToWorkOrderDialog(
          scannedCode: scannedCode,
          matchedPart: matchedPart,
          preselectedWorkOrderId: preselectedWorkOrderId,
          initialQuantity: initialQuantity,
        ),
      );
    } finally {
      HardwareBarcodeService().isGlobalModalSuppressed = false;
    }
  }

  static Future<void> show(
    BuildContext context, {
    required String barcode,
    BarcodeScanDiagnostic? diagnostic,
  }) async {
    if (isOpen) {
      HardwareBarcodeService().activeQuickModalUpdater?.call(
            barcode,
            diagnostic,
          );
      return;
    }

    final safeCtx =
        context.mounted ? context : (rootNavigatorKey.currentContext ?? context);
    isOpen = true;
    HardwareBarcodeService().isGlobalModalSuppressed = true;
    try {
      await showDialog<void>(
        context: safeCtx,
        barrierDismissible: true,
        builder: (dCtx) => BarcodeQuickActionDialog(
          initialBarcode: barcode,
          initialDiagnostic: diagnostic,
        ),
      );
    } finally {
      isOpen = false;
      HardwareBarcodeService().activeQuickModalUpdater = null;
      HardwareBarcodeService().isGlobalModalSuppressed = false;
    }
  }

  @override
  ConsumerState<BarcodeQuickActionDialog> createState() =>
      _BarcodeQuickActionDialogState();
}

class _BarcodeQuickActionDialogState
    extends ConsumerState<BarcodeQuickActionDialog> {
  final FocusNode _dialogFocusNode = FocusNode();
  final NumberFormat _currencyFormat = NumberFormat.currency(
    locale: 'tr_TR',
    symbol: '₺',
    decimalDigits: 2,
  );

  late String _cleanCode;
  BarcodeScanDiagnostic? _diagnostic;
  SparePart? _matchedPart;
  bool _isSearching = true;
  int _selectedIndex = 0;
  int _lookupSeq = 0;

  @override
  void initState() {
    super.initState();
    _cleanCode = HardwareBarcodeService.normalizeScannedBarcode(
      widget.initialBarcode,
    );
    if (_cleanCode.isEmpty) {
      _cleanCode = widget.initialBarcode.trim();
    }
    _diagnostic =
        widget.initialDiagnostic ?? HardwareBarcodeService().lastDiagnostic;

    HardwareBarcodeService().activeQuickModalUpdater = (newCode, newDiag) {
      if (!mounted) return;
      final normalized =
          HardwareBarcodeService.normalizeScannedBarcode(newCode);
      setState(() {
        _cleanCode = normalized.isNotEmpty ? normalized : newCode.trim();
        _diagnostic = newDiag;
      });
      _performLookup(_cleanCode);
    };

    _performLookup(_cleanCode);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _dialogFocusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    if (HardwareBarcodeService().activeQuickModalUpdater != null) {
      HardwareBarcodeService().activeQuickModalUpdater = null;
    }
    _dialogFocusNode.dispose();
    super.dispose();
  }

  Future<void> _performLookup(String code) async {
    final currentSeq = ++_lookupSeq;
    final lower = code.trim().toLowerCase();
    final canonical = HardwareBarcodeService.canonicalAlphanumericKey(code);

    // 1. Önce yerel önbellekte anında ara (0 ms gecikme)
    final localParts = ref.read(sparePartsProvider).value ?? const [];
    SparePart? instantMatch;
    for (final p in localParts) {
      final b = p.barcode?.trim().toLowerCase();
      final o = p.oemCode?.trim().toLowerCase();
      final bCanon =
          HardwareBarcodeService.canonicalAlphanumericKey(p.barcode);
      final oCanon =
          HardwareBarcodeService.canonicalAlphanumericKey(p.oemCode);
      if (b == lower ||
          o == lower ||
          (canonical.length >= 4 && (bCanon == canonical || oCanon == canonical))) {
        instantMatch = p;
        break;
      }
    }

    if (instantMatch != null) {
      if (!mounted || currentSeq != _lookupSeq) return;
      setState(() {
        _matchedPart = instantMatch;
        _isSearching = false;
        // Kayıtlı ve stokta varsa POS veya Parça Düzenle için hazır; varsayılan 0 (1. aksiyon)
        _selectedIndex = 0;
      });
      return;
    }

    setState(() {
      _matchedPart = null;
      _isSearching = true;
    });

    // 2. Sunucu API sorgusu
    SparePart? remoteMatch;
    try {
      final repo = ref.read(sparePartRepositoryProvider);
      // 3 sn zaman aşımı: "aranıyor" durumu asla asılı kalmaz (finally aşağıda)
      remoteMatch = await repo.getPartByBarcode(code.trim());
      final results = remoteMatch != null
          ? const <SparePart>[]
          : await repo
              .getSpareParts(query: code.trim(), limit: 15)
              .timeout(SparePartRepositoryTimeouts.search);
      for (final p in results) {
        final b = p.barcode?.trim().toLowerCase();
        final o = p.oemCode?.trim().toLowerCase();
        final bCanon =
            HardwareBarcodeService.canonicalAlphanumericKey(p.barcode);
        final oCanon =
            HardwareBarcodeService.canonicalAlphanumericKey(p.oemCode);
        if (b == lower ||
            o == lower ||
            (canonical.length >= 4 &&
                (bCanon == canonical || oCanon == canonical))) {
          remoteMatch = p;
          break;
        }
      }
      if (remoteMatch == null && results.length == 1) {
        remoteMatch = results.first;
      }
    } catch (e) {
      debugPrint('[BarcodeQuickActionDialog] Katalog sorgu hatası: $e');
    } finally {
      if (mounted && currentSeq == _lookupSeq) {
        setState(() {
          _matchedPart = remoteMatch;
          _isSearching = false;
          _selectedIndex = 0;
        });
      }
    }
  }

  List<_QuickActionItem> _buildActions(BuildContext context) {
    final user = ref.read(authStateProvider);
    final canAccessOnPar = user?.canAccessOnPar ?? false;
    final canAccessToros = user?.canAccessToros ?? false;
    final activeModule = ref.read(activeModuleProvider);
    final activeWorkOrderId = BarcodeQuickActionDialog.activeWorkOrderIdHint;
    final isTorosActive = (user?.isMechanic ?? false) ||
        activeModule == ActiveErpModule.toros ||
        activeWorkOrderId != null;

    final part = _matchedPart;
    final actions = <_QuickActionItem>[];

    if (canAccessOnPar) {
      // 1. PARÇA EKLE / DÜZENLE
      actions.add(
        _QuickActionItem(
          shortcutNumber: actions.length + 1,
          title: part != null
              ? 'Parça Detay / Düzenle'
              : 'Yeni Parça Kartı Ekle',
          subtitle: part != null
              ? 'Stok kartını açar; fiyat, raf, OEM ve barkod bilgilerini günceller'
              : '"$_cleanCode" kodunu Barkod ve OEM alanlarına otomatik yazar',
          icon: part != null
              ? Icons.edit_note_rounded
              : Icons.add_box_rounded,
          accentColor: AppColors.energeticOrange,
          onExecute: _executeAddOrEditPart,
        ),
      );

      // 2. SATIŞ YAP (POS)
      final isOutOfStock = part != null && part.stockQuantity <= 0;
      actions.add(
        _QuickActionItem(
          shortcutNumber: actions.length + 1,
          title: 'Satış Yap (Hızlı Satış / POS)',
          subtitle: part != null
              ? (isOutOfStock
                  ? 'Stok 0 görünüyor — POS ekranına geçip kodu arama kutusuna yazar'
                  : 'POS ekranına geçer ve "${part.name}" ürününü otomatik sepete ekler')
              : 'POS ekranına geçer ve "$_cleanCode" kodunu arama alanına yazar',
          icon: Icons.shopping_cart_checkout_rounded,
          accentColor: AppColors.successGreen,
          onExecute: _executeGoToPos,
        ),
      );
    }

    // 3. İŞ EMRİNE EKLE (Sadece Toros aktifse veya parça kayıtlıysa ve kullanıcının Toros yetkisi varsa)
    if (canAccessToros && (isTorosActive || part != null)) {
      actions.add(
        _QuickActionItem(
          shortcutNumber: actions.length + 1,
          title: activeWorkOrderId != null
              ? 'Açık İş Emrine (#$activeWorkOrderId) Ekle'
              : 'Toros İş Emrine Ekle',
          subtitle: part != null
              ? 'Parçayı açık bir Toros araç servis iş emrine hızlıca aktarır'
              : 'Kodu açık bir Toros servis iş emrine parça kalemi olarak ekler',
          icon: Icons.car_repair_rounded,
          accentColor: AppColors.accentBlue,
          onExecute: _executeAddToWorkOrder,
        ),
      );
    }

    return actions;
  }

  void _executeAddOrEditPart() {
    final part = _matchedPart;
    final code = _cleanCode;
    Navigator.of(context).pop();

    final rootNav = rootNavigatorKey.currentState;
    if (rootNav == null) return;

    if (part != null) {
      rootNav.push(
        MaterialPageRoute(
          builder: (_) => EditPartPage(
            part: part,
            initialScannedCode: code,
          ),
        ),
      );
    } else {
      rootNav.push(
        MaterialPageRoute(
          builder: (_) => AddPartPage(initialBarcode: code),
        ),
      );
    }
  }

  void _executeGoToPos() {
    final part = _matchedPart;
    final code = _cleanCode;
    final user = ref.read(authStateProvider);
    Navigator.of(context).pop();

    // Ana çalışma kabuğuna dön ve OnPar -> POS (Sekme 2) ekranını aktif et
    rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);
    if (user != null && user.isAdmin) {
      ref.read(activeModuleProvider.notifier).switchModule(ActiveErpModule.onPar);
    }
    ref.read(activeBottomTabIndexProvider.notifier).setTab(2);

    final rootCtx = rootNavigatorKey.currentContext;
    if (part != null && part.stockQuantity > 0) {
      final cart = ref.read(cartProvider);
      final currentQty = cart
          .where((item) => item.part.id == part.id)
          .fold(0, (sum, item) => sum + item.quantity);

      if (currentQty >= part.stockQuantity) {
        if (rootCtx != null && rootCtx.mounted) {
          AppSnackBar.showWarning(
            rootCtx,
            'Stokta daha fazla adet yok! (Mevcut: ${part.stockQuantity} Adet)',
          );
        }
      } else {
        ref.read(cartProvider.notifier).addToCart(part);
        if (rootCtx != null && rootCtx.mounted) {
          AppSnackBar.showSuccess(
            rootCtx,
            '${part.name} POS sepetine eklendi (${currentQty + 1}. adet).',
          );
        }
      }
    } else {
      // Parça kayıtlı değilse veya stok 0 ise POS arama kutusuna kodu yaz
      ref.read(posPendingSearchBarcodeProvider.notifier).setPendingBarcode(code);
      if (rootCtx != null && rootCtx.mounted) {
        AppSnackBar.showInfo(
          rootCtx,
          part != null
              ? '"${part.name}" stokta 0 görünüyor — POS arama alanına aktarıldı.'
              : '"$code" POS arama/hızlı ekleme alanına yazıldı.',
        );
      }
    }
  }

  Future<void> _executeAddToWorkOrder() async {
    final part = _matchedPart;
    final code = _cleanCode;
    final preselectedWorkOrderId = BarcodeQuickActionDialog.activeWorkOrderIdHint;

    Navigator.of(context).pop();

    final rootCtx = rootNavigatorKey.currentContext;
    if (rootCtx == null || !rootCtx.mounted) return;

    HardwareBarcodeService().isGlobalModalSuppressed = true;
    try {
      await showDialog<void>(
        context: rootCtx,
        builder: (dCtx) => _QuickTransferToWorkOrderDialog(
          scannedCode: code,
          matchedPart: part,
          preselectedWorkOrderId: preselectedWorkOrderId,
        ),
      );
    } finally {
      HardwareBarcodeService().isGlobalModalSuppressed = false;
    }
  }

  void _openDirectThermalLabelSheet() {
    final part = _matchedPart;
    if (part == null) return;
    Navigator.of(context).pop();
    final rootCtx = rootNavigatorKey.currentContext;
    if (rootCtx != null && rootCtx.mounted) {
      PrintLabelBottomSheet.show(rootCtx, part: part);
    }
  }

  KeyEventResult _handleDialogKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    // Barkod okuyucudan gelen çok hızlı yeni seri için HardwareBarcodeService zaten çalışır;
    // burada kullanıcı tek tuşla 1 / 2 / 3 / Yön tuşları / Enter / Esc bastığında aksiyon alıyoruz.
    final actions = _buildActions(context);
    if (actions.isEmpty) return KeyEventResult.ignored;

    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.tab) {
      setState(() {
        _selectedIndex = (_selectedIndex + 1) % actions.length;
      });
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowUp) {
      setState(() {
        _selectedIndex =
            (_selectedIndex - 1 + actions.length) % actions.length;
      });
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (!_isSearching) {
        final safeIdx = _selectedIndex.clamp(0, actions.length - 1);
        HapticFeedback.mediumImpact();
        actions[safeIdx].onExecute();
        return KeyEventResult.handled;
      }
    }

    if (!_isSearching) {
      if (key == LogicalKeyboardKey.digit1 ||
          key == LogicalKeyboardKey.numpad1) {
        HapticFeedback.mediumImpact();
        actions[0].onExecute();
        return KeyEventResult.handled;
      }
      if ((key == LogicalKeyboardKey.digit2 ||
              key == LogicalKeyboardKey.numpad2) &&
          actions.length >= 2) {
        HapticFeedback.mediumImpact();
        actions[1].onExecute();
        return KeyEventResult.handled;
      }
      if ((key == LogicalKeyboardKey.digit3 ||
              key == LogicalKeyboardKey.numpad3) &&
          actions.length >= 3) {
        HapticFeedback.mediumImpact();
        actions[2].onExecute();
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final actions = _buildActions(context);
    final classification = _diagnostic != null
        ? (is2D: _diagnostic!.is2D, label: _diagnostic!.symbologyLabel)
        : HardwareBarcodeService.classifySymbology(_cleanCode, _cleanCode);

    return Focus(
      focusNode: _dialogFocusNode,
      autofocus: true,
      onKeyEvent: _handleDialogKeyEvent,
      child: Dialog(
        backgroundColor: AppColors.surface(context),
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ErpTheme.modalRadius),
          side: BorderSide(color: AppColors.borderStrong(context), width: 1.2),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── ÜST BAŞLIK ──
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppColors.corporateNavy,
                        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                      ),
                      child: Icon(
                        classification.is2D
                            ? Icons.qr_code_2_rounded
                            : Icons.qr_code_scanner_rounded,
                        color: AppColors.energeticOrange,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'AKILLI BARKOD / OEM MERKEZİ',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.7,
                                    color: AppColors.textTertiary(context),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              ErpStatusBadge(
                                label: classification.is2D ? '2D KAREKOD' : '1D BARKOD',
                                color: classification.is2D
                                    ? AppColors.accentBlue
                                    : AppColors.energeticOrange,
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            classification.label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_matchedPart != null)
                      Tooltip(
                        message: 'PalmX DXP-400 Termal Etiket Yazdır',
                        child: OutlinedButton.icon(
                          onPressed: _openDirectThermalLabelSheet,
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                          ),
                          icon: const Icon(Icons.print_rounded, size: 15),
                          label: const Text(
                            'Etiket Bas',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Kapat (Esc)',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // ── BARKOD DURUM & PARÇA ÖZET KARTI ──
                if (_isSearching)
                  _buildLoadingCard(context)
                else if (_matchedPart != null)
                  _buildMatchedPartCard(context, _matchedPart!)
                else
                  _buildUnregisteredBarcodeCard(context),

                const SizedBox(height: 16),

                // ── HIZLI AKSİYON BUTONLARI (KLAVYE 1/2/3 & YÖN TUŞLARI DESTEKLİ) ──
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'HIZLI İŞLEM SEÇİN',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: AppColors.textTertiary(context),
                      ),
                    ),
                    Text(
                      'Kısayol: [1-${actions.length}] • [↑/↓ + Enter] • [Esc]',
                      style: ErpTheme.tabular(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textTertiary(context),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                ...List.generate(actions.length, (idx) {
                  final item = actions[idx];
                  final isSelected = idx == _selectedIndex;
                  return Padding(
                    padding: EdgeInsets.only(
                      bottom: idx < actions.length - 1 ? 8 : 0,
                    ),
                    child: _buildActionTile(
                      context,
                      item: item,
                      isSelected: isSelected,
                      enabled: !_isSearching,
                      onHover: () {
                        if (_selectedIndex != idx) {
                          setState(() => _selectedIndex = idx);
                        }
                      },
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.bg(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: AppColors.energeticOrange,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _cleanCode,
                  style: ErpTheme.tabular(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    fontFamily: 'Consolas',
                    color: AppColors.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'On-Par stok kataloğunda sorgulanıyor...',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMatchedPartCard(BuildContext context, SparePart part) {
    final isOutOfStock = part.stockQuantity <= 0;
    final isCritical =
        !isOutOfStock && part.stockQuantity <= part.criticalStockLevel;
    final stockColor = isOutOfStock
        ? AppColors.dangerRed
        : (isCritical ? AppColors.warningAmber : AppColors.successGreen);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.bg(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(
          color: AppColors.successGreen.withValues(alpha: 0.45),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const ErpStatusBadge(
                label: 'SİSTEMDE KAYITLI PARÇA',
                color: AppColors.successGreen,
              ),
              ErpStatusBadge(
                label: isOutOfStock
                    ? 'STOK TÜKENDİ (0 Adet)'
                    : 'Güncel Stok: ${part.stockQuantity} Adet',
                color: stockColor,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            part.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary(context),
              height: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ErpCodePill(
                text:
                    'OEM: ${part.oemCode?.isNotEmpty == true ? part.oemCode! : "-"}',
              ),
              ErpCodePill(
                text:
                    'Barkod: ${part.barcode?.isNotEmpty == true ? part.barcode! : _cleanCode}',
              ),
              if (part.brand != null && part.brand!.trim().isNotEmpty)
                ErpCodePill(text: 'Marka: ${part.brand}'),
              if (part.location != null && part.location!.trim().isNotEmpty)
                ErpCodePill(text: 'Raf: ${part.location}'),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: AppColors.border(context)),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'KDV Dahil Satış Fiyatı',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary(context),
                ),
              ),
              Text(
                _currencyFormat.format(part.sellPrice),
                style: ErpTheme.tabular(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildUnregisteredBarcodeCard(BuildContext context) {
    final rawDiffers = _diagnostic != null &&
        _diagnostic!.rawPayload.trim().isNotEmpty &&
        _diagnostic!.rawPayload.trim() != _cleanCode;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.energeticOrange.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(
          color: AppColors.energeticOrange.withValues(alpha: 0.45),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              ErpStatusBadge(
                label: 'Yeni Barkod / OEM Algılandı',
                color: AppColors.energeticOrange,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.tag_rounded,
                size: 18,
                color: AppColors.textSecondary(context),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SelectableText(
                  _cleanCode,
                  style: ErpTheme.tabular(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    fontFamily: 'Consolas',
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
            ],
          ),
          if (rawDiffers) ...[
            const SizedBox(height: 4),
            Text(
              'Ham Okuyucu Verisi: ${_diagnostic!.rawPayload}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ErpTheme.tabular(
                fontSize: 11,
                fontFamily: 'Consolas',
                color: AppColors.textTertiary(context),
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            'Bu kod stok kataloğunda henüz kayıtlı değil. Tek tuşla yeni parça kartı açabilir veya POS ekranına aktarabilirsiniz.',
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionTile(
    BuildContext context, {
    required _QuickActionItem item,
    required bool isSelected,
    required bool enabled,
    required VoidCallback onHover,
  }) {
    return MouseRegion(
      onEnter: (_) => onHover(),
      child: InkWell(
        onTap: enabled
            ? () {
                HapticFeedback.mediumImpact();
                item.onExecute();
              }
            : null,
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: isSelected
                ? item.accentColor.withValues(alpha: 0.10)
                : AppColors.bg(context),
            borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
            border: Border.all(
              color: isSelected
                  ? item.accentColor
                  : AppColors.border(context),
              width: isSelected ? 1.6 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: item.accentColor,
                  borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
                ),
                child: Icon(item.icon, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isSelected
                      ? item.accentColor
                      : AppColors.surface(context),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isSelected
                        ? item.accentColor
                        : AppColors.borderStrong(context),
                  ),
                ),
                child: Text(
                  '${item.shortcutNumber}',
                  style: ErpTheme.tabular(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    fontFamily: 'Consolas',
                    color: isSelected
                        ? Colors.white
                        : AppColors.textPrimary(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickActionItem {
  final int shortcutNumber;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accentColor;
  final VoidCallback onExecute;

  const _QuickActionItem({
    required this.shortcutNumber,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
    required this.onExecute,
  });
}

/// ============================================================================
/// AÇIK TOROS İŞ EMRİNE HIZLI PARÇA AKTARIM PENCERESİ
/// ============================================================================
class _QuickTransferToWorkOrderDialog extends ConsumerStatefulWidget {
  final String scannedCode;
  final SparePart? matchedPart;
  final int? preselectedWorkOrderId;
  final int initialQuantity;

  const _QuickTransferToWorkOrderDialog({
    required this.scannedCode,
    required this.matchedPart,
    this.preselectedWorkOrderId,
    this.initialQuantity = 1,
  });

  @override
  ConsumerState<_QuickTransferToWorkOrderDialog> createState() =>
      _QuickTransferToWorkOrderDialogState();
}

class _QuickTransferToWorkOrderDialogState
    extends ConsumerState<_QuickTransferToWorkOrderDialog> {
  List<WorkOrder>? _openOrders;
  int? _selectedOrderId;
  bool _isLoadingOrders = true;
  bool _isSubmitting = false;

  late final TextEditingController _descController;
  late final TextEditingController _qtyController;
  late final TextEditingController _priceController;

  @override
  void initState() {
    super.initState();
    final p = widget.matchedPart;
    _descController = TextEditingController(
      text: p != null
          ? '${p.brand != null && p.brand!.isNotEmpty ? "${p.brand} - " : ""}${p.name}'
          : 'Yedek Parça (${widget.scannedCode})',
    );
    _qtyController = TextEditingController(text: '${widget.initialQuantity}');
    _priceController = TextEditingController(
      text: p != null ? p.sellPrice.toStringAsFixed(2) : '',
    );
    _fetchOpenWorkOrders();
  }

  @override
  void dispose() {
    _descController.dispose();
    _qtyController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  String _orderFilter = '';

  Future<void> _fetchOpenWorkOrders() async {
    try {
      final repo = ref.read(torosRepositoryProvider);
      List<WorkOrder> active;
      try {
        // Yeni uç: yalnız açık iş emirleri, en yeni önce (mekanik kendi işlerini görür)
        active = await repo
            .getActiveWorkOrders(limit: 100)
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        // Eski sunucu uyumluluğu (Sıfır Kırılma): tüm listeden süz
        final all = await repo.getWorkOrders();
        active = all
            .where((wo) => wo.status != 'CLOSED' && wo.status != 'CANCELLED')
            .toList();
      }
      if (!mounted) return;
      setState(() {
        _openOrders = active;
        if (widget.preselectedWorkOrderId != null &&
            active.any((w) => w.id == widget.preselectedWorkOrderId)) {
          _selectedOrderId = widget.preselectedWorkOrderId;
        } else if (active.isNotEmpty) {
          _selectedOrderId = active.first.id;
        }
        _isLoadingOrders = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _openOrders = const [];
        _isLoadingOrders = false;
      });
    }
  }

  /// Seçili parçayla (stokta kayıtlıysa) yeni iş emri açar; parça iç transferle eklenir.
  void _openNewWorkOrderInstead() {
    final partId = int.tryParse(widget.matchedPart?.id ?? '');
    final qty =
        (double.tryParse(_qtyController.text.replaceAll(',', '.')) ?? 1).round();
    final unitPrice =
        double.tryParse(_priceController.text.replaceAll(',', '.')) ??
            (widget.matchedPart?.sellPrice ?? 0);
    final desc = _descController.text.trim();
    Navigator.pop(context);
    rootNavigatorKey.currentState?.push(
      MaterialPageRoute(
        builder: (_) => NewWorkOrderPage(
          initialParts: partId == null
              ? const []
              : [
                  PartTransferLine(
                    sparePartId: partId,
                    quantity: qty <= 0 ? 1 : qty,
                    unitPrice: unitPrice,
                    description: desc.isEmpty ? null : desc,
                  ),
                ],
          initialComplaint: partId == null
              ? 'Parça talebi — kayıtsız barkod/OEM: ${widget.scannedCode}'
              : null,
        ),
      ),
    );
  }

  Future<void> _submitTransfer() async {
    if (_selectedOrderId == null || _isSubmitting) return;
    final qty = double.tryParse(_qtyController.text.replaceAll(',', '.')) ?? 0;
    final unitPrice =
        double.tryParse(_priceController.text.replaceAll(',', '.')) ?? 0;
    final desc = _descController.text.trim();

    if (qty <= 0 || desc.isEmpty) {
      AppSnackBar.showWarning(context, 'Lütfen geçerli açıklama ve adet girin.');
      return;
    }

    final partId = widget.matchedPart?.id != null
        ? int.tryParse(widget.matchedPart!.id!)
        : null;

    setState(() => _isSubmitting = true);
    try {
      final targetOrderId = _selectedOrderId!;
      await ref.read(torosRepositoryProvider).addWorkOrderItem(
            targetOrderId,
            itemType: 'PART',
            productId: partId,
            description: desc,
            quantity: qty,
            unitPrice: unitPrice,
          );

      ref.invalidate(workOrderDetailProvider(targetOrderId));
      ref.invalidate(workOrdersProvider);
      ref.invalidate(sparePartsProvider);
      ref.invalidate(executiveDashboardProvider);

      if (!mounted) return;
      final alreadyViewingThisOrder =
          BarcodeQuickActionDialog.activeWorkOrderIdHint == targetOrderId;
      Navigator.of(context).pop();

      final rootCtx = rootNavigatorKey.currentContext;
      if (rootCtx != null && rootCtx.mounted) {
        AppSnackBar.showSuccess(
          rootCtx,
          'Parça #$targetOrderId numaralı Toros iş emrine eklendi.',
          actionLabel: alreadyViewingThisOrder ? null : 'İş Emrine Git',
          onAction: alreadyViewingThisOrder
              ? null
              : () {
                  rootNavigatorKey.currentState?.push(
                    MaterialPageRoute(
                      builder: (_) =>
                          WorkOrderDetailPage(workOrderId: targetOrderId),
                    ),
                  );
                },
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        AppSnackBar.showError(
          context,
          'İş emrine eklenemedi: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    }
  }

  String _customerOf(WorkOrder wo) {
    if (wo.customerName?.trim().isNotEmpty ?? false) {
      return wo.customerName!.trim();
    }
    if (wo.guestCustomerName?.trim().isNotEmpty ?? false) {
      return wo.guestCustomerName!.trim();
    }
    return 'Misafir Müşteri';
  }

  Widget _buildOrderList(List<WorkOrder> orders) {
    final filterPlate = PlateUtils.normalize(_orderFilter);
    final visible = _orderFilter.isEmpty
        ? orders
        : orders.where((wo) {
            final plate = PlateUtils.normalize(wo.vehiclePlate ?? wo.plateNumber);
            final hay = '${wo.vehicleInfo ?? ''} ${_customerOf(wo)} ${wo.orderNumber}'
                .toLowerCase();
            return (filterPlate.isNotEmpty && plate.contains(filterPlate)) ||
                hay.contains(_orderFilter);
          }).toList();

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 240),
      child: visible.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('Aramaya uyan açık iş emri yok.'),
            )
          : ListView.separated(
              shrinkWrap: true,
              itemCount: visible.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (ctx, i) {
                final wo = visible[i];
                final selected = wo.id == _selectedOrderId;
                final isHint =
                    wo.id == BarcodeQuickActionDialog.activeWorkOrderIdHint;
                return InkWell(
                  borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                  onTap: () => setState(() => _selectedOrderId = wo.id),
                  onDoubleTap: () {
                    setState(() => _selectedOrderId = wo.id);
                    _submitTransfer();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? AppColors.accentBlue.withValues(alpha: 0.10)
                          : AppColors.surface(ctx),
                      borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                      border: Border.all(
                        color: selected
                            ? AppColors.accentBlue
                            : AppColors.border(ctx),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.corporateNavy,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            PlateUtils.display(
                                      wo.vehiclePlate ?? wo.plateNumber,
                                    ).isEmpty
                                ? 'PLAKASIZ'
                                : PlateUtils.display(
                                    wo.vehiclePlate ?? wo.plateNumber,
                                  ),
                            style: ErpTheme.tabular(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              fontFamily: 'Consolas',
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                wo.vehicleInfo?.trim().isNotEmpty == true
                                    ? wo.vehicleInfo!.trim()
                                    : 'Marka/Model girilmemiş',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary(ctx),
                                ),
                              ),
                              Text(
                                '${_customerOf(wo)} • #${wo.orderNumber}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: AppColors.textSecondary(ctx),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isHint)
                          const Padding(
                            padding: EdgeInsets.only(left: 6),
                            child: ErpStatusBadge(
                              label: 'AÇIK EKRAN',
                              color: AppColors.successGreen,
                            ),
                          ),
                        if (selected)
                          const Padding(
                            padding: EdgeInsets.only(left: 6),
                            child: Icon(
                              Icons.check_circle_rounded,
                              color: AppColors.accentBlue,
                              size: 18,
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final orders = _openOrders ?? const [];

    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ErpTheme.modalRadius),
      ),
      title: const Row(
        children: [
          Icon(
            Icons.car_repair_rounded,
            color: AppColors.accentBlue,
            size: 21,
          ),
          SizedBox(width: 8),
          Expanded(child: Text('Toros İş Emrine Parça Aktar')),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: _isLoadingOrders
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            : orders.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Şu anda açık (aktif) bir Toros araç servis iş emri bulunmuyor. Önce Toros modülünden araç kabulü oluşturun.',
                      style: TextStyle(fontSize: 13.5, height: 1.4),
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: 'İş emri ara (plaka, müşteri, marka/model)',
                          prefixIcon: Icon(Icons.search_rounded, size: 18),
                        ),
                        onChanged: (v) => setState(
                          () => _orderFilter = v.trim().toLowerCase(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _buildOrderList(orders),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _descController,
                        decoration: const InputDecoration(
                          labelText: 'Parça Kalem Açıklaması',
                          helperText: kCustomerNoteWarning,
                          helperMaxLines: 2,
                          prefixIcon:
                              Icon(Icons.inventory_2_outlined, size: 18),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _qtyController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Adet',
                                prefixIcon: Icon(Icons.numbers_rounded, size: 18),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _priceController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Birim Fiyat (₺)',
                                prefixIcon:
                                    Icon(Icons.payments_outlined, size: 18),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
          child: const Text('Vazgeç'),
        ),
        // Açık iş emri yoksa / araç yeni geldiyse: Yeni İş Emri Aç & parçayı ekle
        OutlinedButton.icon(
          onPressed: _isSubmitting ? null : _openNewWorkOrderInstead,
          icon: const Icon(Icons.post_add_rounded, size: 17),
          label: const Text('Yeni İş Emri Aç'),
        ),
        if (!_isLoadingOrders && orders.isNotEmpty)
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.accentBlue,
              foregroundColor: Colors.white,
            ),
            onPressed: _isSubmitting ? null : _submitTransfer,
            icon: _isSubmitting
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check_circle_outline_rounded, size: 17),
            label: Text(_isSubmitting ? 'Aktarılıyor...' : 'İş Emrine Aktar'),
          ),
      ],
    );
  }
}
