import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../features/spare_parts/models/spare_part_model.dart';
import '../../features/spare_parts/providers/auth_provider.dart';
import '../../features/spare_parts/providers/cart_provider.dart';
import '../../features/executive/providers/executive_provider.dart';
import '../../features/spare_parts/providers/spare_part_provider.dart';
import '../../features/spare_parts/providers/label_queue_provider.dart';
import '../../features/spare_parts/views/edit_part_page.dart';
import '../../features/spare_parts/views/label_queue_page.dart';
import '../../features/spare_parts/views/part_detail_page.dart';
import '../../features/toros/models/cross_shop_models.dart';
import '../../features/toros/providers/toros_provider.dart';
import '../../features/toros/views/new_work_order_page.dart';
import '../constants/app_colors.dart';
import '../services/hardware_barcode_service.dart';
import '../theme/erp_theme.dart';
import '../network/dio_error_handler.dart';
import '../services/hardware_feedback.dart';
import '../utils/plate_utils.dart';
import '../utils/snackbar_utils.dart';
import 'barcode_quick_action_dialog.dart';
import 'erp_ui.dart';
import 'print_label_modal_sheet.dart';

/// Sekme değiştirici ve durum izleyici Notifier
class ActiveBottomTabNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void setTab(int index) {
    // Sekme değişiminde önceki sayfadan kalan bildirim yeni sekmeyi örtmesin.
    if (index != state) AppSnackBar.dismissStale();
    state = index;
  }
}

final activeBottomTabIndexProvider =
    NotifierProvider<ActiveBottomTabNotifier, int>(ActiveBottomTabNotifier.new);

/// Barkod modalının çalıştığı bağlam.
enum BarcodeSheetContext { onPar, toros }

/// Kurumsal Endüstriyel ERP Bağlamsal Barkod Aksiyon Modalı
///
/// **OnPar modu** (OnPar modülü / parça satış rolü):
/// - [1] Satış Yap (Sepete Ekle)
/// - [2] Stoğa Ekle -> EditPartPage, kaydettikten sonra PrintLabelBottomSheet otomatik açılır
/// - [3] Etiket Bas (stok değişmez, doğrudan PrintLabelBottomSheet)
/// - [4] Parça Kartını Aç / Düzenle
/// - [5] Toros İş Emrine Ekle (açık iş emri seç veya yeni iş emri aç)
/// - [6] Toplu Etiket Kuyruğuna Ekle (mal kabul)
/// - [Esc] Kapat
///
/// **Toros modu** (Toros modülü / usta / iş emri ekranı):
/// - [Enter] Bu Araca Ekle — WorkOrderDetailPage açıkken en üstte, tek tık
/// - [1] Yeni İş Emri Aç & Parçayı Ekle
/// - [2] Açık İş Emrine Ekle (plaka, marka/model, müşteri listesi)
///
/// Her iki dükkâna yetkili kullanıcı `Tab` ile modlar arasında geçebilir.
class BarcodeActionBottomSheet extends ConsumerStatefulWidget {
  final SparePart part;
  final int? activeWorkOrderIdHint;
  final BarcodeSheetContext? initialContext;

  const BarcodeActionBottomSheet({
    super.key,
    required this.part,
    this.activeWorkOrderIdHint,
    this.initialContext,
  });

  static Future<void> show(
    BuildContext context, {
    required SparePart part,
    int? activeWorkOrderIdHint,
    BarcodeSheetContext? initialContext,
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
        builder: (ctx) => BarcodeActionBottomSheet(
          part: part,
          activeWorkOrderIdHint: activeWorkOrderIdHint,
          initialContext: initialContext,
        ),
      );
    } finally {
      HardwareBarcodeService().isGlobalModalSuppressed = false;
    }
  }

  @override
  ConsumerState<BarcodeActionBottomSheet> createState() =>
      _BarcodeActionBottomSheetState();
}

class _BarcodeActionBottomSheetState
    extends ConsumerState<BarcodeActionBottomSheet> {
  final FocusNode _focusNode = FocusNode();
  late BarcodeSheetContext _mode;
  bool _isAddingToHintOrder = false;

  /// Pencere açıkken aynı barkod yeniden okutuldukça artar; seçilen işlem bu adetle yapılır.
  int _scanCount = 1;
  VoidCallback? _unregisterScanHandler;

  /// Okuyucu da klavyedir: rakamı kısayol saymadan önce arkasından tuş gelip gelmediğine bakılır.
  static const _scannerKeyGap = Duration(milliseconds: 150);
  Timer? _keyGapTimer;
  VoidCallback? _pendingShortcut;

  @override
  void initState() {
    super.initState();
    _unregisterScanHandler = HardwareBarcodeService().registerScopedHandler(
      debugLabel: 'Barkod penceresi',
      contextGetter: () => context,
      isVisible: () => mounted,
      onBarcode: _onRescan,
    );
    _mode = widget.initialContext ?? _resolveInitialMode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _keyGapTimer?.cancel();
    _unregisterScanHandler?.call();
    _focusNode.dispose();
    super.dispose();
  }

  BarcodeSheetContext _resolveInitialMode() {
    final user = ref.read(authStateProvider);
    if (user == null) return BarcodeSheetContext.onPar;
    if (!user.canAccessOnPar) return BarcodeSheetContext.toros;
    if (!user.canAccessToros) return BarcodeSheetContext.onPar;
    if (widget.activeWorkOrderIdHint != null) return BarcodeSheetContext.toros;
    return ref.read(activeModuleProvider) == ActiveErpModule.toros
        ? BarcodeSheetContext.toros
        : BarcodeSheetContext.onPar;
  }

  bool get _canSwitchMode {
    final user = ref.read(authStateProvider);
    return user != null && user.canAccessOnPar && user.canAccessToros;
  }

  void _toggleMode() {
    if (!_canSwitchMode) return;
    setState(() {
      _mode = _mode == BarcodeSheetContext.onPar
          ? BarcodeSheetContext.toros
          : BarcodeSheetContext.onPar;
    });
  }

  String get _scanCode {
    final part = widget.part;
    if (part.barcode?.trim().isNotEmpty == true) return part.barcode!.trim();
    if (part.oemCode?.trim().isNotEmpty == true) return part.oemCode!.trim();
    return part.id ?? part.name;
  }

  String get _partDescription {
    final p = widget.part;
    final brand = (p.brand?.trim().isNotEmpty ?? false) ? '${p.brand!.trim()} - ' : '';
    return '$brand${p.name}';
  }

  bool _onRescan(String barcode) {
    final part = widget.part;
    final key = HardwareBarcodeService.canonicalAlphanumericKey(barcode);
    final isSamePart = [part.barcode, part.oemCode]
        .any((code) => HardwareBarcodeService.canonicalAlphanumericKey(code) == key);
    if (!isSamePart) {
      AppSnackBar.showWarning(context, 'Farklı barkod okutuldu; önce açık pencerede işlem seçin.');
    } else if (part.stockQuantity > 0 && _scanCount >= part.stockQuantity) {
      AppSnackBar.showWarning(context, 'Stokta daha fazla ürün yok! (Mevcut: ${part.stockQuantity} Adet)');
    } else {
      setState(() => _scanCount++);
    }
    return true;
  }

  // ---------------------------------------------------------------- OnPar
  void _addToCartAction() {
    final part = widget.part;
    if (part.stockQuantity <= 0) return;

    HapticFeedback.mediumImpact();
    Navigator.pop(context);

    final cart = ref.read(cartProvider);
    final currentQty = cart
        .where((item) => item.part.id == part.id)
        .fold(0, (sum, item) => sum + item.quantity);

    final rootCtx = rootNavigatorKey.currentContext;
    if (currentQty + _scanCount > part.stockQuantity) {
      AppSnackBar.showWarning(
        rootCtx,
        'Stokta daha fazla ürün yok! (Mevcut: ${part.stockQuantity} Adet)',
      );
      return;
    }

    ref.read(cartProvider.notifier).addToCart(part, quantity: _scanCount);
    AppSnackBar.showSuccess(
      rootCtx,
      '${part.name} sepete eklendi (${currentQty + _scanCount}. adet).',
      actionLabel: 'Sepete Git',
      onAction: () {
        rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);
        final user = ref.read(authStateProvider);
        if (user != null && user.isAdmin) {
          ref
              .read(activeModuleProvider.notifier)
              .switchModule(ActiveErpModule.onPar);
        }
        ref.read(activeBottomTabIndexProvider.notifier).setTab(2);
      },
    );
  }

  /// [2] Stoğa Ekle: parça kartı düzenleme -> kaydet -> etiket ekranı otomatik.
  void _openStockInAction() {
    HapticFeedback.mediumImpact();
    Navigator.pop(context);
    rootNavigatorKey.currentState?.push(
      MaterialPageRoute(
        builder: (_) => EditPartPage(
          part: widget.part,
          openLabelSheetAfterSave: true,
        ),
      ),
    );
  }

  /// [3] Sadece Etiket Bas: stok değişmez.
  void _openPrintLabelOnlyAction() {
    HapticFeedback.mediumImpact();
    Navigator.pop(context);
    final rootCtx = rootNavigatorKey.currentContext;
    if (rootCtx != null && rootCtx.mounted) {
      PrintLabelBottomSheet.show(
        rootCtx,
        part: widget.part,
        initialAddToStock: false,
      );
    }
  }

  void _openPartCardAction() {
    HapticFeedback.mediumImpact();
    Navigator.pop(context);
    rootNavigatorKey.currentState?.push(
      MaterialPageRoute(
        builder: (_) => PartDetailPage(part: widget.part),
      ),
    );
  }

  /// [5] Toplu Etiket Kuyruğuna Ekle (mal kabul).
  void _addToLabelQueueAction() {
    HapticFeedback.mediumImpact();
    Navigator.pop(context);
    final qty = ref.read(labelQueueProvider.notifier).add(widget.part, quantity: _scanCount);
    final total = ref.read(labelQueueProvider).length;
    AppSnackBar.showSuccess(
      rootNavigatorKey.currentContext,
      '${widget.part.name} etiket kuyruğunda ($qty adet, toplam $total satır).',
      actionLabel: 'Kuyruğa Git',
      onAction: () => rootNavigatorKey.currentState?.push(
        MaterialPageRoute(builder: (_) => const LabelQueuePage()),
      ),
    );
  }

  bool get _canAccessToros => ref.read(authStateProvider)?.canAccessToros ?? false;

  /// [5] Toros İş Emrine Ekle: açık iş emri ekranı biliniyorsa doğrudan o araca,
  /// değilse açık iş emri seçici (içinde "Yeni İş Emri Aç" seçeneği de var).
  void _addToTorosWorkOrderAction() {
    if (widget.activeWorkOrderIdHint != null) {
      _addToHintOrderAction();
      return;
    }
    _openActiveWorkOrderPickerAction();
  }

  // ---------------------------------------------------------------- Toros
  PartTransferLine? get _transferLine {
    final id = int.tryParse(widget.part.id ?? '');
    if (id == null) return null;
    return PartTransferLine(
      sparePartId: id,
      quantity: _scanCount,
      unitPrice: widget.part.sellPrice,
      description: _partDescription,
    );
  }

  /// [1] Yeni İş Emri Aç & Parçayı Ekle
  void _openNewWorkOrderWithPartAction() {
    final line = _transferLine;
    HapticFeedback.mediumImpact();
    Navigator.pop(context);
    rootNavigatorKey.currentState?.push(
      MaterialPageRoute(
        builder: (_) => NewWorkOrderPage(
          initialParts: line == null ? const [] : [line],
        ),
      ),
    );
  }

  /// [2] Açık İş Emrine Ekle: plaka / marka-model / müşteri listesi.
  void _openActiveWorkOrderPickerAction() {
    HapticFeedback.mediumImpact();
    Navigator.pop(context);
    final rootCtx = rootNavigatorKey.currentContext;
    if (rootCtx != null && rootCtx.mounted) {
      BarcodeQuickActionDialog.showTransferToWorkOrder(
        rootCtx,
        scannedCode: _scanCode,
        matchedPart: widget.part,
        preselectedWorkOrderId: widget.activeWorkOrderIdHint,
        initialQuantity: _scanCount,
      );
    }
  }

  /// [Enter] Bu Araca Ekle: açık iş emri ekranına tek tıkla okutulan adet kadar ekler.
  Future<void> _addToHintOrderAction() async {
    final orderId = widget.activeWorkOrderIdHint;
    if (orderId == null || _isAddingToHintOrder) return;
    if (widget.part.stockQuantity <= 0) {
      HardwareFeedback.error();
      AppSnackBar.showWarning(context, 'Stok yok: ${widget.part.name} eklenemez.');
      return;
    }
    setState(() => _isAddingToHintOrder = true);
    try {
      await ref.read(torosRepositoryProvider).addWorkOrderItem(
            orderId,
            itemType: 'PART',
            productId: int.tryParse(widget.part.id ?? ''),
            description: _partDescription,
            quantity: _scanCount.toDouble(),
            unitPrice: widget.part.sellPrice,
          );
      ref.invalidate(workOrderDetailProvider(orderId));
      ref.invalidate(workOrdersProvider);
      ref.invalidate(sparePartsProvider);
      ref.invalidate(executiveDashboardProvider);
      HardwareFeedback.success();
      if (!mounted) return;
      Navigator.pop(context);
      AppSnackBar.showSuccess(
        rootNavigatorKey.currentContext,
        '${widget.part.name} bu araca eklendi (İş Emri #$orderId).',
      );
    } catch (e) {
      HardwareFeedback.error();
      if (!mounted) return;
      setState(() => _isAddingToHintOrder = false);
      AppSnackBar.showError(
        context,
        'İş emrine eklenemedi: ${DioErrorHandler.getErrorMessage(e)}',
      );
    }
  }

  // ---------------------------------------------------------------- Klavye
  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final isEnter = key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter;
    if (isEnter || key.keyLabel.length == 1 || (event.character?.trim().isNotEmpty ?? false)) {
      final inBurst = _keyGapTimer?.isActive ?? false;
      _keyGapTimer?.cancel();
      _pendingShortcut = inBurst || isEnter ? null : _shortcutFor(key);
      _keyGapTimer = Timer(_scannerKeyGap, () {
        final shortcut = _pendingShortcut;
        _pendingShortcut = null;
        if (mounted) shortcut?.call();
      });
      if (inBurst) return KeyEventResult.handled; // okuyucunun rakamları ve sondaki Enter'ı
      if (isEnter && _mode == BarcodeSheetContext.toros && widget.activeWorkOrderIdHint != null) {
        _addToHintOrderAction();
        return KeyEventResult.handled;
      }
      return _pendingShortcut == null ? KeyEventResult.ignored : KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.escape) {
      Navigator.pop(context);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.tab && _canSwitchMode) {
      _toggleMode();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  VoidCallback? _shortcutFor(LogicalKeyboardKey key) {
    bool isDigit(int n) =>
        key == LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + n) ||
        key == LogicalKeyboardKey(LogicalKeyboardKey.numpad0.keyId + n);

    if (_mode == BarcodeSheetContext.toros) {
      if (isDigit(1)) return _openNewWorkOrderWithPartAction;
      if (isDigit(2)) return _openActiveWorkOrderPickerAction;
      return null;
    }
    if (isDigit(1) && widget.part.stockQuantity > 0) return _addToCartAction;
    if (isDigit(2)) return _openStockInAction;
    if (isDigit(3)) return _openPrintLabelOnlyAction;
    if (isDigit(4)) return _openPartCardAction;
    if (isDigit(5) && _canAccessToros) return _addToTorosWorkOrderAction;
    if (isDigit(6)) return _addToLabelQueueAction;
    return null;
  }

  // ---------------------------------------------------------------- UI
  @override
  Widget build(BuildContext context) {
    final part = widget.part;
    final isOutOfStock = part.stockQuantity <= 0;
    final currencyFormat = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Center(
        heightFactor: 1.0,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 560),
          decoration: BoxDecoration(
            color: AppColors.surface(context),
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(ErpTheme.modalRadius),
            ),
            border: Border.all(color: AppColors.border(context), width: 1),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.borderStrong(context),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  _buildHeader(context, part),
                  if (_scanCount > 1) ...[
                    const SizedBox(height: 8),
                    Text(
                      '$_scanCount adet okutuldu',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.energeticOrange,
                      ),
                    ),
                  ],
                  if (_canSwitchMode) ...[
                    const SizedBox(height: 12),
                    _buildModeSwitch(context),
                  ],
                  const SizedBox(height: 12),
                  _buildPartSummary(context, part, isOutOfStock, currencyFormat),
                  const SizedBox(height: 14),
                  ...(_mode == BarcodeSheetContext.onPar
                      ? _buildOnParActions(context, isOutOfStock)
                      : _buildTorosActions(context, isOutOfStock)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, SparePart part) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.corporateNavy,
            borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
          ),
          child: const Icon(
            Icons.qr_code_scanner_rounded,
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
                _mode == BarcodeSheetContext.onPar
                    ? 'ONPAR YEDEK PARÇA • BARKOD OKUNDU'
                    : 'TOROS TAMİRHANE • BARKOD OKUNDU',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: AppColors.textTertiary(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                part.name,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                  height: 1.2,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: () => Navigator.pop(context),
          tooltip: 'Kapat (Esc)',
          icon: Icon(
            Icons.close_rounded,
            color: AppColors.textSecondary(context),
            size: 20,
          ),
        ),
      ],
    );
  }

  Widget _buildModeSwitch(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: SegmentedButton<BarcodeSheetContext>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: BarcodeSheetContext.onPar,
                icon: Icon(Icons.storefront_rounded, size: 16),
                label: Text('OnPar Satış/Stok'),
              ),
              ButtonSegment(
                value: BarcodeSheetContext.toros,
                icon: Icon(Icons.car_repair_rounded, size: 16),
                label: Text('Toros İş Emri'),
              ),
            ],
            selected: {_mode},
            onSelectionChanged: (sel) => setState(() => _mode = sel.first),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          'Tab',
          style: ErpTheme.tabular(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            fontFamily: 'Consolas',
            color: AppColors.textTertiary(context),
          ),
        ),
      ],
    );
  }

  Widget _buildPartSummary(
    BuildContext context,
    SparePart part,
    bool isOutOfStock,
    NumberFormat currencyFormat,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.bg(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _buildBadge(
                  context,
                  label: 'OEM',
                  value: part.oemCode?.isNotEmpty == true ? part.oemCode! : '-',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildBadge(
                  context,
                  label: 'Barkod',
                  value: part.barcode?.isNotEmpty == true ? part.barcode! : '-',
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: AppColors.border(context)),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Satış Fiyatı',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textTertiary(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    currencyFormat.format(part.sellPrice),
                    style: ErpTheme.tabular(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                ],
              ),
              ErpStatusBadge(
                label: isOutOfStock
                    ? 'STOK TÜKENDİ'
                    : 'Stok: ${part.stockQuantity} Adet',
                color: isOutOfStock ? AppColors.dangerRed : AppColors.successGreen,
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _buildOnParActions(BuildContext context, bool isOutOfStock) {
    return [
      _buildActionCard(
        context,
        shortcutKey: '1',
        title: 'Satış Yap (Sepete Ekle)',
        subtitle: isOutOfStock
            ? 'Stok bittiği için satış yapılamaz — önce [2] Stoğa Ekle'
            : 'Ürünü hızlı satış sepetine ekler ve "Sepete Git" kısayolu sunar',
        icon: Icons.add_shopping_cart_rounded,
        accentColor: AppColors.successGreen,
        enabled: !isOutOfStock,
        onTap: _addToCartAction,
      ),
      const SizedBox(height: 10),
      _buildActionCard(
        context,
        shortcutKey: '2',
        title: 'Stoğa Ekle (Mal Kabul)',
        subtitle:
            'Parça kartında stok/fiyatı güncelle; kaydedince etiket ekranı otomatik açılır',
        icon: Icons.add_business_rounded,
        accentColor: AppColors.energeticOrange,
        enabled: true,
        onTap: _openStockInAction,
      ),
      const SizedBox(height: 10),
      _buildActionCard(
        context,
        shortcutKey: '3',
        title: 'Etiket Bas',
        subtitle: 'Stok değişmeden TSPL termal raf etiketi basar',
        icon: Icons.print_rounded,
        accentColor: AppColors.accentBlue,
        enabled: true,
        onTap: _openPrintLabelOnlyAction,
      ),
      const SizedBox(height: 10),
      _buildActionCard(
        context,
        shortcutKey: '4',
        title: 'Parça Kartını Aç / Düzenle',
        subtitle: 'Fiyat, raf konumu, OEM kodu ve stok hareketlerini görüntüle, düzenle',
        icon: Icons.edit_note_rounded,
        accentColor: AppColors.corporateNavy,
        enabled: true,
        onTap: _openPartCardAction,
      ),
      const SizedBox(height: 10),
      _buildActionCard(
        context,
        shortcutKey: '5',
        title: 'Toros İş Emrine Ekle',
        subtitle: !_canAccessToros
            ? 'Bu kullanıcı rolünün Toros yetkisi yok'
            : widget.activeWorkOrderIdHint != null
                ? 'Açık iş emri ekranındaki araca 1 adet ekler (#${widget.activeWorkOrderIdHint})'
                : 'Açık iş emri seç veya yeni iş emri aç; parça OnPar stoğundan iç transferle düşer',
        icon: Icons.car_repair_rounded,
        accentColor: AppColors.accentBlue,
        enabled: _canAccessToros,
        onTap: _addToTorosWorkOrderAction,
      ),
      const SizedBox(height: 10),
      _buildActionCard(
        context,
        shortcutKey: '6',
        title: 'Toplu Etiket Kuyruğuna Ekle',
        subtitle: 'Mal kabulde birden çok parçayı biriktir, hepsini sırayla bas',
        icon: Icons.queue_rounded,
        accentColor: AppColors.textSecondary(context),
        enabled: true,
        onTap: _addToLabelQueueAction,
      ),
    ];
  }

  List<Widget> _buildTorosActions(BuildContext context, bool isOutOfStock) {
    final hintId = widget.activeWorkOrderIdHint;
    return [
      if (hintId != null) ...[
        _buildHintOrderCard(context, hintId, isOutOfStock),
        const SizedBox(height: 10),
      ],
      _buildActionCard(
        context,
        shortcutKey: '1',
        title: 'Yeni İş Emri Aç & Parçayı Ekle',
        subtitle: isOutOfStock
            ? 'İş emri açılır; parça stok yetersizse eklenmez, uyarı verilir'
            : 'Araç kabul formu açılır; kaydedince parça iş emrine eklenir',
        icon: Icons.post_add_rounded,
        accentColor: AppColors.energeticOrange,
        enabled: true,
        onTap: _openNewWorkOrderWithPartAction,
      ),
      const SizedBox(height: 10),
      _buildActionCard(
        context,
        shortcutKey: '2',
        title: 'Açık İş Emrine Ekle',
        subtitle: 'Atölyedeki açık iş emirlerini plaka, marka/model ve müşteriyle listeler',
        icon: Icons.car_repair_rounded,
        accentColor: AppColors.accentBlue,
        enabled: true,
        onTap: _openActiveWorkOrderPickerAction,
      ),
    ];
  }

  Widget _buildHintOrderCard(BuildContext context, int hintId, bool isOutOfStock) {
    final orderAsync = ref.watch(workOrderDetailProvider(hintId));
    final order = orderAsync.value;
    final plate = PlateUtils.display(order?.vehiclePlate ?? order?.plateNumber);
    final info = [
      if (plate.isNotEmpty) plate,
      if (order?.vehicleInfo?.trim().isNotEmpty ?? false) order!.vehicleInfo!.trim(),
    ].join(' • ');

    return InkWell(
      onTap: (isOutOfStock || _isAddingToHintOrder) ? null : _addToHintOrderAction,
      borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isOutOfStock ? AppColors.surfaceSubtle(context) : AppColors.successGreen,
          borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        ),
        child: Row(
          children: [
            _isAddingToHintOrder
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                  )
                : Icon(
                    Icons.add_circle_rounded,
                    color: isOutOfStock ? AppColors.textTertiary(context) : Colors.white,
                    size: 26,
                  ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isOutOfStock ? 'Bu Araca Ekle — STOK YOK' : 'Bu Araca Ekle (1 Adet)',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: isOutOfStock ? AppColors.textTertiary(context) : Colors.white,
                    ),
                  ),
                  Text(
                    info.isEmpty ? 'Açık iş emri #$hintId' : '$info • İş Emri #$hintId',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: isOutOfStock
                          ? AppColors.textSecondary(context)
                          : Colors.white.withValues(alpha: 0.9),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Enter',
                style: ErpTheme.tabular(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  fontFamily: 'Consolas',
                  color: isOutOfStock ? AppColors.textTertiary(context) : Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionCard(
    BuildContext context, {
    required String shortcutKey,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: enabled
              ? accentColor.withValues(alpha: 0.08)
              : AppColors.surfaceSubtle(context),
          borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
          border: Border.all(
            color: enabled
                ? accentColor.withValues(alpha: 0.38)
                : AppColors.border(context),
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: enabled ? accentColor : AppColors.borderStrong(context),
                borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
              ),
              child: Icon(icon, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: enabled
                          ? AppColors.textPrimary(context)
                          : AppColors.textTertiary(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.surface(context),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: enabled
                      ? accentColor.withValues(alpha: 0.5)
                      : AppColors.border(context),
                ),
              ),
              child: Text(
                shortcutKey,
                style: ErpTheme.tabular(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  fontFamily: 'Consolas',
                  color: enabled
                      ? accentColor
                      : AppColors.textTertiary(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBadge(
    BuildContext context, {
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Row(
        children: [
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.textTertiary(context),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ErpTheme.tabular(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                fontFamily: 'Consolas',
                color: AppColors.textPrimary(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
