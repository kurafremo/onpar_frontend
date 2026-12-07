import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/spare_parts/models/spare_part_model.dart';
import '../../features/spare_parts/providers/auth_provider.dart';
import '../../features/spare_parts/providers/cart_provider.dart';
import '../../features/spare_parts/providers/spare_part_provider.dart';
import '../../features/spare_parts/repositories/spare_part_repository.dart';
import '../../features/spare_parts/views/add_part_page.dart';
import '../constants/app_colors.dart';
import '../services/hardware_barcode_service.dart';
import '../services/hardware_feedback.dart';
import '../theme/erp_theme.dart';
import '../utils/snackbar_utils.dart';
import 'barcode_action_bottom_sheet.dart';
import 'barcode_quick_action_dialog.dart';
import 'erp_command_palette.dart';
import 'print_status_badge.dart';

/// ============================================================================
/// MERKEZİ DONANIM BARKOD YÖNLENDİRİCİSİ (Netum YHDA 1D/2D) — BAĞLAMSAL AKILLI AKIŞ
/// ============================================================================
/// Sorgu 3 sn zaman aşımlı ve `try/finally` korumalıdır: "aranıyor" durumu asla asılı kalmaz.
/// 1. KAYITSIZ ÜRÜN (404): AddPartPage(initialBarcode) açılır, Gemini AI analizi başlar,
///    kayıttan sonra PrintLabelBottomSheet otomatik açılır.
/// 2. ZAMAN AŞIMI / AĞ HATASI: Yeni kayıt açılmaz (yanlışlıkla mükerrer kayıt önlenir), uyarı gösterilir.
/// 3. PARÇA BULUNDU:
///    - POS (Hızlı Satış) ekranı + hızlı mod: doğrudan sepete +1.
///    - Diğer ekranlar: BarcodeActionBottomSheet (aktif modüle göre OnPar veya Toros aksiyonları).
class GlobalBarcodeListenerWidget extends ConsumerStatefulWidget {
  final Widget child;

  const GlobalBarcodeListenerWidget({super.key, required this.child});

  @override
  ConsumerState<GlobalBarcodeListenerWidget> createState() =>
      _GlobalBarcodeListenerWidgetState();
}

class _GlobalBarcodeListenerWidgetState
    extends ConsumerState<GlobalBarcodeListenerWidget> {
  StreamSubscription<String>? _barcodeSubscription;
  DateTime? _lastScannedTime;
  String? _lastScannedBarcode;

  // Hafif Görsel Geri Bildirim (HUD) Durumu
  Timer? _hudTimer;
  String? _hudBarcode;
  String? _hudStatusText;
  Color _hudAccentColor = AppColors.energeticOrange;
  bool _hudVisible = false;

  @override
  void initState() {
    super.initState();
    // Ayarları erken yükle ve süreç ömrü boyunca aktif barkod dinleyicisine bağlan
    ref.read(barcodeScannerSettingsProvider);
    final service = HardwareBarcodeService();
    service.startListening();
    _barcodeSubscription =
        service.onBarcodeScanned.listen(_handleScannedBarcode);
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    _barcodeSubscription?.cancel();
    super.dispose();
  }

  void _showScanHud({
    required String barcode,
    required String statusText,
    Color accentColor = AppColors.energeticOrange,
    bool sticky = false,
  }) {
    _hudTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _hudBarcode = barcode;
      _hudStatusText = statusText;
      _hudAccentColor = accentColor;
      _hudVisible = true;
    });
    if (sticky) return; // sorgu bitince (finally) güncellenir
    _hudTimer = Timer(const Duration(milliseconds: 2400), () {
      if (mounted) {
        setState(() => _hudVisible = false);
      }
    });
  }

  /// Yerel önbellek (`sparePartsProvider`) ve sunucu (`GET /api/spare-parts/{barcode}` + arama)
  /// üzerinden parçayı arar. Her ağ adımı 3 sn zaman aşımlıdır.
  Future<BarcodeLookupResult> _lookupPartByBarcodeOrOem(String code) async {
    final normalized = code.trim().toLowerCase();
    final canonical = HardwareBarcodeService.canonicalAlphanumericKey(code);

    bool matches(SparePart p) {
      final b = p.barcode?.trim().toLowerCase();
      final o = p.oemCode?.trim().toLowerCase();
      if (b == normalized || o == normalized) return true;
      if (canonical.length < 4) return false;
      return HardwareBarcodeService.canonicalAlphanumericKey(p.barcode) ==
              canonical ||
          HardwareBarcodeService.canonicalAlphanumericKey(p.oemCode) ==
              canonical;
    }

    // 1. Önce yerel önbellekten (0 ms) ara
    final localParts = ref.read(sparePartsProvider).value ?? const [];
    for (final p in localParts) {
      if (matches(p)) return BarcodeLookupResult.found(p);
    }

    // 2. Sunucu: önce tam /api/spare-parts/{barcode}, sonra genel arama
    try {
      final repo = ref.read(sparePartRepositoryProvider);
      final exact = await repo.getPartByBarcode(code.trim());
      if (exact != null) return BarcodeLookupResult.found(exact);

      final results = await repo
          .getSpareParts(query: code.trim(), limit: 10)
          .timeout(SparePartRepositoryTimeouts.search);
      for (final p in results) {
        if (matches(p)) return BarcodeLookupResult.found(p);
      }
      if (results.length == 1) return BarcodeLookupResult.found(results.first);
      return const BarcodeLookupResult.notFound();
    } on TimeoutException {
      debugPrint('[GlobalBarcodeListener] Barkod sorgusu 3 sn zaman aşımı: $code');
      return const BarcodeLookupResult.timeout();
    } catch (e) {
      debugPrint('[GlobalBarcodeListener] Sunucu barkod sorgu hatası: $e');
      return BarcodeLookupResult.error(e.toString());
    }
  }

  /// Kayıtlı bir ScopedBarcodeHandler gerçekten kullanıcının önündeki aktif ekran mı?
  bool _isHandlerCurrentlyActive(ScopedBarcodeHandler handler) {
    final ctx = handler.contextGetter();
    if (!ctx.mounted) return false;
    if (handler.isVisible != null && !handler.isVisible!()) return false;

    final route = ModalRoute.of(ctx);
    if (route == null || !route.isCurrent) return false;

    final ownerNav = Navigator.maybeOf(ctx);
    final rootNav = rootNavigatorKey.currentState;
    if (ownerNav != null && rootNav != null && ownerNav != rootNav) {
      final ownerContext = ownerNav.context;
      if (ownerContext.mounted) {
        final parentRoute = ModalRoute.of(ownerContext);
        if (parentRoute != null && !parentRoute.isCurrent) {
          return false;
        }
      }
    }
    return true;
  }

  /// Root Navigator üzerinde ana çalışma kabuğunun üstüne itilmiş başka bir rota var mı?
  bool _isRootHomeCurrent() {
    final rootCtx = rootNavigatorKey.currentContext;
    if (rootCtx == null || !rootCtx.mounted) return true;
    bool isFirstOnTop = true;
    rootNavigatorKey.currentState?.popUntil((route) {
      isFirstOnTop = route.isFirst;
      return true;
    });
    return isFirstOnTop;
  }

  Future<void> _handleScannedBarcode(String barcode) async {
    final cleaned = HardwareBarcodeService.normalizeScannedBarcode(barcode);
    if (cleaned.isEmpty) return;

    // 0. OTURUM VE KOMUT PALETİ KORUMASI
    final user = ref.read(authStateProvider);
    if (user == null) return;
    if (ErpCommandPaletteDialog.isOpen) return;

    // 0.1 DEBOUNCE & DEDUPLICATION: Seri okuyuculardan 500 ms içinde gelen mükerrer verileri yoksay
    final now = DateTime.now();
    if (_lastScannedBarcode == cleaned &&
        _lastScannedTime != null &&
        now.difference(_lastScannedTime!).inMilliseconds < 500) {
      return;
    }
    _lastScannedBarcode = cleaned;
    _lastScannedTime = now;

    final service = HardwareBarcodeService();

    // 1. AÇIK AKILLI MODAL GÜNCELLEMESİ (varsa)
    if (BarcodeQuickActionDialog.isOpen) {
      service.activeQuickModalUpdater?.call(cleaned, service.lastDiagnostic);
      _showScanHud(
        barcode: cleaned,
        statusText: 'Açık barkod penceresi güncellendi',
        accentColor: AppColors.accentBlue,
      );
      return;
    }

    // 2. EKRAN BAZLI YAKALAYICILAR (LIFO: Ayarlar Test Alanı, AddPartPage, EditPartPage, WorkOrderDetailPage vb.)
    BarcodeQuickActionDialog.activeWorkOrderIdHint = null;
    final handlers = service.scopedHandlers.reversed.toList();
    for (final handler in handlers) {
      if (_isHandlerCurrentlyActive(handler)) {
        final handled = await handler.onBarcode(cleaned);
        if (handled) {
          _showScanHud(
            barcode: cleaned,
            statusText: '${handler.debugLabel} ekranına aktarıldı',
            accentColor: AppColors.accentBlue,
          );
          return;
        }
      }
    }

    // 3. KORUMA: Parça ekleme/düzenleme veya etiket/aksiyon modalı açıkken ikinci modal açma!
    if (service.isGlobalModalSuppressed) return;

    // Yetki kontrolü
    if (!user.canAccessOnPar && !user.canAccessToros) {
      _showScanHud(
        barcode: cleaned,
        statusText: 'Bu kullanıcı rolünde barkod işlemi yetkisi yok',
        accentColor: AppColors.warningAmber,
      );
      return;
    }

    // 4. FOCUS STEALING ÖNLEMİ: Arama kutusu vb. odaklıysa klavye odağını düşür
    FocusManager.instance.primaryFocus?.unfocus();

    _showScanHud(
      barcode: cleaned,
      statusText: 'Stok kataloğunda aranıyor...',
      sticky: true,
    );

    BarcodeLookupResult lookup = const BarcodeLookupResult.notFound();
    try {
      lookup = await _lookupPartByBarcodeOrOem(cleaned);
    } finally {
      // "aranıyor" HUD'u her koşulda kapanır / güncellenir
      if (mounted && _hudStatusText == 'Stok kataloğunda aranıyor...') {
        _showScanHud(barcode: cleaned, statusText: 'Sorgu tamamlandı');
      }
    }
    if (!mounted) return;
    final navContext = rootNavigatorKey.currentContext;
    if (navContext == null || !navContext.mounted) return;

    // Zaman aşımı / ağ hatası: kayıtsız sayma (mükerrer kayıt riski), uyar
    if (lookup.status == BarcodeLookupStatus.timeout ||
        lookup.status == BarcodeLookupStatus.error) {
      final msg = lookup.status == BarcodeLookupStatus.timeout
          ? 'Sunucu 3 sn içinde yanıt vermedi — tekrar okutun'
          : 'Barkod sorgulanamadı (bağlantı hatası)';
      _showScanHud(
        barcode: cleaned,
        statusText: msg,
        accentColor: AppColors.dangerRed,
      );
      HardwareFeedback.error();
      AppSnackBar.showWarning(navContext, '$msg: $cleaned');
      return;
    }

    final matchedPart = lookup.part;

    // -------------------------------------------------------------------------
    // DURUM 1: KAYITSIZ ÜRÜN (404)
    // -------------------------------------------------------------------------
    // Doğrudan AddPartPage(initialBarcode: cleaned) aç -> Gemini AI otomatik dolar,
    // kayıttan sonra etiket ekranı otomatik açılır.
    if (matchedPart == null) {
      if (!user.canAccessOnPar) {
        _showScanHud(
          barcode: cleaned,
          statusText: 'Kayıtsız Ürün — parça ekleme yetkisi yok',
          accentColor: AppColors.warningAmber,
        );
        return;
      }
      _showScanHud(
        barcode: cleaned,
        statusText: 'Kayıtsız Ürün — Yeni Parça & AI Analiz açıldı',
        accentColor: AppColors.accentBlue,
      );
      rootNavigatorKey.currentState?.push(
        MaterialPageRoute(
          builder: (_) => AddPartPage(initialBarcode: cleaned),
        ),
      );
      return;
    }

    // -------------------------------------------------------------------------
    // DURUM 2: PARÇA BULUNDU (stok 0 olsa da bağlamsal modal açılır; satış pasif olur)
    // -------------------------------------------------------------------------
    final scannerPrefs = ref.read(barcodeScannerSettingsProvider);
    final isOnParModule = user.isPartsSales ||
        ref.read(activeModuleProvider) == ActiveErpModule.onPar;
    final isCurrentlyOnNewSale = _isRootHomeCurrent() &&
        isOnParModule &&
        user.canAccessOnPar &&
        ref.read(activeBottomTabIndexProvider) == 2;

    if (isCurrentlyOnNewSale &&
        scannerPrefs.posFastCheckoutMode &&
        matchedPart.stockQuantity > 0) {
      // 3.1: Kullanıcı Hızlı Satış / Sepet (POS) ekranında -> popup ile bölme, doğrudan sepete +1 ekle!
      final cart = ref.read(cartProvider);
      final currentQtyInCart = cart
          .where((item) => item.part.id == matchedPart.id)
          .fold(0, (sum, item) => sum + item.quantity);

      if (currentQtyInCart >= matchedPart.stockQuantity) {
        _showScanHud(
          barcode: cleaned,
          statusText:
              'Maksimum stok sınırında (${matchedPart.stockQuantity} Adet)',
          accentColor: AppColors.warningAmber,
        );
        AppSnackBar.showWarning(
          navContext,
          'Stokta daha fazla ürün yok! (Mevcut: ${matchedPart.stockQuantity} Adet)',
        );
      } else {
        ref.read(cartProvider.notifier).addToCart(matchedPart);
        _showScanHud(
          barcode: cleaned,
          statusText:
              'Sepete eklendi (${currentQtyInCart + 1}. adet) • ${matchedPart.name}',
          accentColor: AppColors.successGreen,
        );
        AppSnackBar.showSuccess(
          navContext,
          '${matchedPart.name} sepete eklendi (${currentQtyInCart + 1}. adet)',
        );
      }
      return;
    }

    // 3.2: Diğer tüm ekranlarda: bağlamsal BarcodeActionBottomSheet
    // OnPar -> [1] Satış Yap [2] Stoğa Ekle [3] Sadece Etiket Bas [4] Parça Kartı
    // Toros -> [Enter] Bu Araca Ekle (iş emri ekranındaysa) [1] Yeni İş Emri Aç & Ekle [2] Açık İş Emrine Ekle
    _showScanHud(
      barcode: cleaned,
      statusText: matchedPart.stockQuantity > 0
          ? '${matchedPart.name} • Aksiyon seçin'
          : '${matchedPart.name} • STOK YOK — aksiyon seçin',
      accentColor: matchedPart.stockQuantity > 0
          ? AppColors.successGreen
          : AppColors.warningAmber,
    );
    await BarcodeActionBottomSheet.show(
      navContext,
      part: matchedPart,
      activeWorkOrderIdHint: BarcodeQuickActionDialog.activeWorkOrderIdHint,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        // Baskı durum rozeti: motor + hedef (IP / Windows yazıcı) + ses
        const Positioned(top: 112, right: 18, child: PrintStatusBadge()),
        if (_hudBarcode != null)
          Positioned(
            top: 58,
            right: 18,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _hudVisible ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 380),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.corporateNavy.withValues(alpha: 0.96),
                      borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                      border: Border.all(
                        color: _hudAccentColor.withValues(alpha: 0.65),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.22),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: _hudAccentColor.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Icon(
                            Icons.qr_code_scanner_rounded,
                            size: 15,
                            color: _hudAccentColor,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _hudBarcode!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ErpTheme.tabular(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  fontFamily: 'Consolas',
                                  color: Colors.white,
                                ),
                              ),
                              if (_hudStatusText != null)
                                Text(
                                  _hudStatusText!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: Color(0xFFCBD5E1),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

enum BarcodeLookupStatus { found, notFound, timeout, error }

/// Barkod sorgu sonucu: bulundu / kayıtsız (404) / zaman aşımı / hata.
class BarcodeLookupResult {
  final BarcodeLookupStatus status;
  final SparePart? part;
  final String? errorMessage;

  const BarcodeLookupResult._(this.status, {this.part, this.errorMessage});

  const BarcodeLookupResult.found(SparePart p)
      : this._(BarcodeLookupStatus.found, part: p);
  const BarcodeLookupResult.notFound() : this._(BarcodeLookupStatus.notFound);
  const BarcodeLookupResult.timeout() : this._(BarcodeLookupStatus.timeout);
  const BarcodeLookupResult.error(String message)
      : this._(BarcodeLookupStatus.error, errorMessage: message);
}
