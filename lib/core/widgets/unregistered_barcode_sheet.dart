import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/spare_parts/providers/auth_provider.dart';
import '../../features/spare_parts/views/add_part_page.dart';
import '../../features/toros/views/new_work_order_page.dart';
import '../constants/app_colors.dart';
import '../services/hardware_barcode_service.dart';
import '../theme/erp_theme.dart';
import '../utils/snackbar_utils.dart';

/// Kayıtsız barkod modalında seçilebilecek aksiyonlar.
enum UnregisteredBarcodeAction { addNewPart, torosPartRequest, copyAndClose }

/// ============================================================================
/// YENİ BARKOD AKSİYON MODALI (Kayıtsız Ürün — `GET /api/spare-parts/{barcode}` 404)
/// ============================================================================
/// Hata göstermek yerine klavyeden seçilebilen 3 aksiyon sunar:
/// - [1] Yeni Ürün Ekle -> AddPartPage(initialBarcode) — barkod/OEM dolar, Gemini AI analiz eder,
///   kaydedince Etiket Bas ekranı otomatik açılır.
/// - [2] Toros Yeni İş Emri / Parça Talebi -> NewWorkOrderPage, şikayet alanında barkod notu.
/// - [3] Kodu Panoya Kopyala & Kapat
/// - [Esc] Kapat
class UnregisteredBarcodeSheet extends ConsumerStatefulWidget {
  final String barcode;

  /// Sunucu zaman aşımı / bağlantı hatası nedeniyle kayıt durumu doğrulanamadıysa true.
  final bool lookupFailed;

  const UnregisteredBarcodeSheet({
    super.key,
    required this.barcode,
    this.lookupFailed = false,
  });

  /// Modalı açar; seçilen aksiyonu çalıştırır ve döndürür (Esc / kapatma -> null).
  static Future<UnregisteredBarcodeAction?> show(
    BuildContext context, {
    required String barcode,
    bool lookupFailed = false,
  }) async {
    final safeCtx =
        context.mounted ? context : (rootNavigatorKey.currentContext ?? context);
    if (!safeCtx.mounted) return null;
    final service = HardwareBarcodeService();
    service.isGlobalModalSuppressed = true;
    UnregisteredBarcodeAction? selected;
    try {
      selected = await showModalBottomSheet<UnregisteredBarcodeAction>(
        context: safeCtx,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => UnregisteredBarcodeSheet(
          barcode: barcode,
          lookupFailed: lookupFailed,
        ),
      );
    } finally {
      service.isGlobalModalSuppressed = false;
    }
    if (selected != null) {
      await runAction(selected, barcode);
    }
    return selected;
  }

  /// Seçilen aksiyonu kök navigator üzerinden çalıştırır (modal kapandıktan sonra).
  static Future<void> runAction(
    UnregisteredBarcodeAction action,
    String barcode,
  ) async {
    switch (action) {
      case UnregisteredBarcodeAction.addNewPart:
        rootNavigatorKey.currentState?.push(
          MaterialPageRoute(builder: (_) => AddPartPage(initialBarcode: barcode)),
        );
        break;
      case UnregisteredBarcodeAction.torosPartRequest:
        rootNavigatorKey.currentState?.push(
          MaterialPageRoute(
            builder: (_) => NewWorkOrderPage(
              initialComplaint: 'Parça talebi — kayıtsız barkod/OEM: $barcode',
            ),
          ),
        );
        break;
      case UnregisteredBarcodeAction.copyAndClose:
        await Clipboard.setData(ClipboardData(text: barcode));
        AppSnackBar.showInfo(null, '"$barcode" panoya kopyalandı.');
        break;
    }
  }

  @override
  ConsumerState<UnregisteredBarcodeSheet> createState() =>
      _UnregisteredBarcodeSheetState();
}

class _UnregisteredBarcodeSheetState
    extends ConsumerState<UnregisteredBarcodeSheet> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'UnregisteredBarcodeSheet');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  bool get _canAddPart => ref.read(authStateProvider)?.canAccessOnPar ?? false;
  bool get _canAccessToros => ref.read(authStateProvider)?.canAccessToros ?? false;

  void _select(UnregisteredBarcodeAction action) {
    if (action == UnregisteredBarcodeAction.addNewPart && !_canAddPart) return;
    if (action == UnregisteredBarcodeAction.torosPartRequest && !_canAccessToros) {
      return;
    }
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(action);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    bool isDigit(int n) =>
        key == LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + n) ||
        key == LogicalKeyboardKey(LogicalKeyboardKey.numpad0.keyId + n);

    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (isDigit(1)) {
      _select(UnregisteredBarcodeAction.addNewPart);
      return KeyEventResult.handled;
    }
    if (isDigit(2)) {
      _select(UnregisteredBarcodeAction.torosPartRequest);
      return KeyEventResult.handled;
    }
    if (isDigit(3)) {
      _select(UnregisteredBarcodeAction.copyAndClose);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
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
                  _buildHeader(context),
                  const SizedBox(height: 12),
                  _buildCodeBox(context),
                  if (widget.lookupFailed) ...[
                    const SizedBox(height: 10),
                    _buildLookupWarning(context),
                  ],
                  const SizedBox(height: 14),
                  _buildActionCard(
                    context,
                    shortcutKey: '1',
                    title: 'Yeni Ürün Ekle',
                    subtitle: _canAddPart
                        ? 'Barkod/OEM otomatik dolar, Gemini AI analiz eder; kaydedince etiket ekranı açılır'
                        : 'Bu kullanıcı rolünün parça ekleme yetkisi yok',
                    icon: Icons.add_box_rounded,
                    accentColor: AppColors.energeticOrange,
                    enabled: _canAddPart,
                    onTap: () => _select(UnregisteredBarcodeAction.addNewPart),
                  ),
                  const SizedBox(height: 10),
                  _buildActionCard(
                    context,
                    shortcutKey: '2',
                    title: 'Toros Yeni İş Emri / Parça Talebi',
                    subtitle: _canAccessToros
                        ? 'Araç kabul formu açılır; barkod parça talebi notu olarak eklenir'
                        : 'Bu kullanıcı rolünün Toros yetkisi yok',
                    icon: Icons.car_repair_rounded,
                    accentColor: AppColors.accentBlue,
                    enabled: _canAccessToros,
                    onTap: () => _select(UnregisteredBarcodeAction.torosPartRequest),
                  ),
                  const SizedBox(height: 10),
                  _buildActionCard(
                    context,
                    shortcutKey: '3',
                    title: 'Kodu Panoya Kopyala & Kapat',
                    subtitle: 'Kodu kopyalar; tedarikçi sorgusu veya not için yapıştırabilirsiniz',
                    icon: Icons.copy_rounded,
                    accentColor: AppColors.textSecondary(context),
                    enabled: true,
                    onTap: () => _select(UnregisteredBarcodeAction.copyAndClose),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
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
            Icons.new_label_rounded,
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
                'YENİ BARKOD • KAYITSIZ ÜRÜN',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: AppColors.textTertiary(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Bu kod stok kataloğunda kayıtlı değil',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: () => Navigator.of(context).pop(),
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

  Widget _buildCodeBox(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.bg(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Row(
        children: [
          Text(
            'Okunan Kod: ',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textTertiary(context),
            ),
          ),
          Expanded(
            child: SelectableText(
              widget.barcode,
              maxLines: 1,
              style: ErpTheme.tabular(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                fontFamily: 'Consolas',
                color: AppColors.textPrimary(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLookupWarning(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.warningAmber.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.warningAmber.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          const Icon(Icons.wifi_off_rounded, size: 16, color: AppColors.warningAmber),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Sunucu 3 sn içinde doğrulayamadı. Ürün kayıtlı olabilir; mükerrer kart '
              'açmamak için önce tekrar okutmayı deneyin.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary(context)),
            ),
          ),
        ],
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
            color: enabled ? accentColor.withValues(alpha: 0.38) : AppColors.border(context),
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
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary(context)),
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
                  color: enabled ? accentColor.withValues(alpha: 0.5) : AppColors.border(context),
                ),
              ),
              child: Text(
                shortcutKey,
                style: ErpTheme.tabular(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  fontFamily: 'Consolas',
                  color: enabled ? accentColor : AppColors.textTertiary(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
