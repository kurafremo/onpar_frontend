// lib/features/spare_parts/views/settings_page.dart

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/services/hardware_barcode_service.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/printer_service.dart';
import '../../../core/widgets/thermal_connection_mode_selector.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/barcode_quick_action_dialog.dart';
import '../../../core/widgets/erp_ui.dart';
import '../providers/auth_provider.dart';
import '../providers/spare_part_provider.dart';
import 'audit_logs_page.dart';
import 'archive_page.dart';
import 'staff_page.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  static const _prefCriticalKey = 'pref_notif_critical_stock';
  static const _prefHighValueKey = 'pref_notif_high_value_sale';

  bool _criticalStockNotification = true;
  bool _highValueSaleNotification = true;
  bool _isCleaningDuplicates = false;
  bool _isFixingBrands = false;
  bool _isTestingThermalPrinter = false;
  bool _isCheckingUpdates = false;

  // Özel mm etiket boyutu ve TSPL bağlantı girişleri
  late TextEditingController _customWidthCtrl;
  late TextEditingController _customHeightCtrl;
  late TextEditingController _thermalShareCtrl;
  late TextEditingController _thermalIpCtrl;
  bool _isScanningNetwork = false;
  List<String>? _networkScanResults;
  late TextEditingController _thermalPortCtrl;

  // Canlı Barkod Okuyucu Donanım Test Aracı & COM Port durumu
  bool _captureTestWithoutModal = true;
  bool _isConnectingSerial = false;
  String? _selectedSerialPortDraft;
  int _selectedBaudDraft = 9600;
  final List<BarcodeScanDiagnostic> _recentDiagnostics = [];
  final List<RawKeyDebugEvent> _recentRawKeys = [];
  final TextEditingController _barcodeTextboxTestCtrl = TextEditingController();
  StreamSubscription<BarcodeScanDiagnostic>? _diagnosticSub;
  StreamSubscription<RawKeyDebugEvent>? _rawKeySub;
  VoidCallback? _unregisterTestBarcodeHandler;
  ThermalPrintReport? _lastThermalReport;
  bool _isTestingGdiPrinter = false;

  @override
  void initState() {
    super.initState();
    final printerPrefs = ref.read(dualPrinterSettingsProvider);
    _customWidthCtrl = TextEditingController(
      text: printerPrefs.customWidthMm.toStringAsFixed(0),
    );
    _customHeightCtrl = TextEditingController(
      text: printerPrefs.customHeightMm.toStringAsFixed(0),
    );
    _thermalShareCtrl = TextEditingController(
      text: printerPrefs.thermalShareName,
    );
    _thermalIpCtrl = TextEditingController(
      text: printerPrefs.thermalPrinterIp,
    );
    _thermalPortCtrl = TextEditingController(
      text: printerPrefs.thermalPrinterPort.toString(),
    );

    final lastDiag = HardwareBarcodeService().lastDiagnostic;
    if (lastDiag != null) {
      _recentDiagnostics.add(lastDiag);
    }

    _diagnosticSub = HardwareBarcodeService().onScanDiagnostic.listen((diag) {
      if (!mounted) return;
      setState(() {
        _recentDiagnostics.insert(0, diag);
        if (_recentDiagnostics.length > 6) {
          _recentDiagnostics.removeRange(6, _recentDiagnostics.length);
        }
      });
    });

    _rawKeySub = HardwareBarcodeService().onRawKeyDebug.listen((ev) {
      if (!mounted) return;
      setState(() {
        _recentRawKeys.insert(0, ev);
        if (_recentRawKeys.length > 8) {
          _recentRawKeys.removeRange(8, _recentRawKeys.length);
        }
      });
    });
    _lastThermalReport = PrinterService.lastPrintReport;

    // Ayarlar sayfasındayken "Test Modu" açıksa okutulan barkod modal açmadan canlı test paneline düşsün
    _unregisterTestBarcodeHandler =
        HardwareBarcodeService().registerScopedHandler(
      debugLabel: 'Barkod Donanım Test Alanı',
      contextGetter: () => context,
      onBarcode: (_) => _captureTestWithoutModal,
    );

    _loadNotificationPrefs();
  }

  @override
  void dispose() {
    _diagnosticSub?.cancel();
    _rawKeySub?.cancel();
    _unregisterTestBarcodeHandler?.call();
    _barcodeTextboxTestCtrl.dispose();
    _customWidthCtrl.dispose();
    _customHeightCtrl.dispose();
    _thermalShareCtrl.dispose();
    _thermalIpCtrl.dispose();
    _thermalPortCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadNotificationPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _criticalStockNotification = prefs.getBool(_prefCriticalKey) ?? true;
      _highValueSaleNotification = prefs.getBool(_prefHighValueKey) ?? true;
    });
  }

  Future<void> _saveNotificationPref(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }

  void _applyCustomLabelSize() {
    final w = double.tryParse(
          _customWidthCtrl.text.replaceAll(',', '.').trim(),
        ) ??
        60;
    final h = double.tryParse(
          _customHeightCtrl.text.replaceAll(',', '.').trim(),
        ) ??
        40;
    ref
        .read(dualPrinterSettingsProvider.notifier)
        .setCustomDimensions(widthMm: w, heightMm: h);
    AppSnackBar.showSuccess(
      context,
      'Özel etiket ölçüsü kaydedildi: ${w.clamp(20, 118).toStringAsFixed(0)} × ${h.clamp(15, 250).toStringAsFixed(0)} mm',
    );
  }

  void _applyThermalConnectionSettings() {
    final share = _thermalShareCtrl.text.trim().isEmpty
        ? PrinterService.windowsSharedPrinterName
        : _thermalShareCtrl.text.trim();
    final ip = _thermalIpCtrl.text.trim().isEmpty
        ? PrinterService.printerIp
        : _thermalIpCtrl.text.trim();
    final port = int.tryParse(_thermalPortCtrl.text.trim()) ??
        PrinterService.printerPort;
    ref.read(dualPrinterSettingsProvider.notifier).setThermalConnection(
          shareName: share,
          ip: ip,
          port: port,
        );
    AppSnackBar.showSuccess(
      context,
      'Termal TSPL bağlantısı kaydedildi: \\\\127.0.0.1\\$share / $ip:${port.clamp(1, 65535)}',
    );
  }

  /// "Ağdaki Termal Yazıcıyı Bul": /24 alt ağda 9100 portunu tarar, ilk bulunanı kaydeder.
  Future<void> _scanNetworkForThermalPrinter() async {
    if (_isScanningNetwork) return;
    setState(() {
      _isScanningNetwork = true;
      _networkScanResults = null;
    });
    final sw = Stopwatch()..start();
    try {
      final port = int.tryParse(_thermalPortCtrl.text.trim()) ??
          PrinterService.printerPort;
      final found = await PrinterService.scanNetworkForThermalPrinters(
        port: port,
        preferredIp: _thermalIpCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() => _networkScanResults = found);
      if (found.isEmpty) {
        AppSnackBar.showWarning(
          context,
          'Ağda $port portu açık termal yazıcı bulunamadı (${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} sn). '
          'Yazıcının Ethernet kablosunu ve IP ayarını kontrol edin.',
        );
        return;
      }
      await _useScannedPrinterIp(found.first, port);
    } finally {
      if (mounted) setState(() => _isScanningNetwork = false);
    }
  }

  Future<void> _useScannedPrinterIp(String ip, int port) async {
    _thermalIpCtrl.text = ip;
    await ref.read(dualPrinterSettingsProvider.notifier).setThermalConnection(
          ip: ip,
          port: port,
        );
    if (!mounted) return;
    AppSnackBar.showSuccess(
      context,
      'Termal yazıcı bulundu ve kaydedildi: $ip:$port',
    );
  }

  Widget _buildNetworkScanRow(BuildContext context) {
    final results = _networkScanResults;
    final port =
        int.tryParse(_thermalPortCtrl.text.trim()) ?? PrinterService.printerPort;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          onPressed: _isScanningNetwork ? null : _scanNetworkForThermalPrinter,
          icon: _isScanningNetwork
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.radar_rounded, size: 18),
          label: Text(
            _isScanningNetwork
                ? 'Ağ taranıyor (port $port)...'
                : 'Ağdaki Termal Yazıcıyı Bul (Port $port Tara)',
          ),
        ),
        if (results != null && results.length > 1) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final ip in results)
                ActionChip(
                  avatar: Icon(
                    ip == _thermalIpCtrl.text.trim()
                        ? Icons.check_circle_rounded
                        : Icons.print_outlined,
                    size: 16,
                  ),
                  label: Text('$ip:$port'),
                  onPressed: () => _useScannedPrinterIp(ip, port),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _handleTestThermalPrint({required bool useRawTspl}) async {
    if (_isTestingThermalPrinter || _isTestingGdiPrinter) return;
    if (ref.read(dualPrinterSettingsProvider).labelSize ==
        ThermalLabelSize.custom) {
      _applyCustomLabelSize();
    }
    if (_thermalShareCtrl.text.trim().isNotEmpty ||
        _thermalIpCtrl.text.trim().isNotEmpty ||
        _thermalPortCtrl.text.trim().isNotEmpty) {
      await ref.read(dualPrinterSettingsProvider.notifier).setThermalConnection(
            shareName: _thermalShareCtrl.text.trim(),
            ip: _thermalIpCtrl.text.trim(),
            port: int.tryParse(_thermalPortCtrl.text.trim()),
          );
    }
    setState(() {
      if (useRawTspl) {
        _isTestingThermalPrinter = true;
      } else {
        _isTestingGdiPrinter = true;
      }
    });
    try {
      final printerPrefs = ref.read(dualPrinterSettingsProvider);
      final spec = printerPrefs.activeLabelSpec;
      final ok = useRawTspl
          ? await PrinterService.printViaRawTsplOnly(
              settings: printerPrefs,
              spec: spec,
              partName: 'ON-PAR RAW TSPL TEST (4BARCODE / PALMX)',
              oemCode: 'TEST-TSPL-2026',
              barcodeData: '4006381333931',
              brand: 'ON-PAR ERP',
              compatibleVehicles: 'Tüm Modeller',
              location: 'A-01-01',
              sellPrice: 100.00,
              showPrice: printerPrefs.showPriceOnLabel,
              quantity: 1,
            )
          : await PrinterService.printViaPdfGdiOnly(
              settings: printerPrefs,
              spec: spec,
              partName: 'ON-PAR GDI/PDF TEST (203 DPI)',
              oemCode: 'TEST-GDI-2026',
              barcodeData: '4006381333931',
              brand: 'ON-PAR ERP',
              compatibleVehicles: 'Tüm Modeller',
              location: 'A-01-01',
              sellPrice: 100.00,
              showPrice: printerPrefs.showPriceOnLabel,
              quantity: 1,
            );
      if (mounted) {
        final report = PrinterService.lastPrintReport;
        setState(() => _lastThermalReport = report);
        final engineLabel = useRawTspl ? 'RAW TSPL (Motor A)' : 'GDI/PDF (Motor B)';
        if (ok) {
          AppSnackBar.showSuccess(
            context,
            '$engineLabel test etiketi gönderildi${report != null ? " — ${report.transportUsed}" : ""}.',
          );
        } else {
          AppSnackBar.showError(
            context,
            '$engineLabel başarısız: ${report?.userMessage ?? "Yazıcıya ulaşılamadı."}',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Test baskısı hatası: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isTestingThermalPrinter = false;
          _isTestingGdiPrinter = false;
        });
      }
    }
  }

  void _showChangePasswordDialog() {
    final formKey = GlobalKey<FormState>();
    final currentPwCtrl = TextEditingController();
    final newPwCtrl = TextEditingController();
    final confirmPwCtrl = TextEditingController();
    bool obscureCurrent = true;
    bool obscureNew = true;
    bool isSubmitting = false;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dCtx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(ErpTheme.modalRadius),
            ),
            title: const Row(
              children: [
                Icon(
                  Icons.lock_reset_rounded,
                  color: AppColors.energeticOrange,
                  size: 21,
                ),
                SizedBox(width: 8),
                Text('Hesap Şifresini Değiştir'),
              ],
            ),
            content: SizedBox(
              width: 400,
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: currentPwCtrl,
                      obscureText: obscureCurrent,
                      decoration: InputDecoration(
                        labelText: 'Mevcut Şifre *',
                        prefixIcon:
                            const Icon(Icons.lock_outline_rounded, size: 18),
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscureCurrent
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 18,
                          ),
                          onPressed: () => setDlgState(
                            () => obscureCurrent = !obscureCurrent,
                          ),
                        ),
                      ),
                      validator: (v) =>
                          (v == null || v.isEmpty) ? 'Mevcut şifre gerekli' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: newPwCtrl,
                      obscureText: obscureNew,
                      decoration: InputDecoration(
                        labelText: 'Yeni Şifre (En az 6 karakter) *',
                        prefixIcon: const Icon(Icons.key_rounded, size: 18),
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscureNew
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 18,
                          ),
                          onPressed: () =>
                              setDlgState(() => obscureNew = !obscureNew),
                        ),
                      ),
                      validator: (v) {
                        if (v == null || v.trim().length < 6) {
                          return 'Yeni şifre en az 6 karakter olmalıdır';
                        }
                        if (v.trim() == currentPwCtrl.text) {
                          return 'Yeni şifre mevcut şifreyle aynı olamaz';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: confirmPwCtrl,
                      obscureText: obscureNew,
                      decoration: const InputDecoration(
                        labelText: 'Yeni Şifre (Tekrar) *',
                        prefixIcon:
                            Icon(Icons.verified_user_outlined, size: 18),
                      ),
                      validator: (v) {
                        if (v != newPwCtrl.text) {
                          return 'Yeni şifreler birbiriyle eşleşmiyor';
                        }
                        return null;
                      },
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.pop(dCtx),
                child: const Text('Vazgeç'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.corporateNavy,
                  foregroundColor: Colors.white,
                ),
                onPressed: isSubmitting
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        setDlgState(() => isSubmitting = true);
                        try {
                          await ref
                              .read(authStateProvider.notifier)
                              .changePassword(
                                currentPassword: currentPwCtrl.text,
                                newPassword: newPwCtrl.text.trim(),
                              );
                          if (dCtx.mounted) Navigator.pop(dCtx);
                          if (mounted) {
                            AppSnackBar.showSuccess(
                              context,
                              'Şifreniz güvenli bir şekilde güncellendi.',
                            );
                          }
                        } catch (e) {
                          setDlgState(() => isSubmitting = false);
                          if (mounted) {
                            AppSnackBar.showError(
                              context,
                              DioErrorHandler.getErrorMessage(e),
                            );
                          }
                        }
                      },
                icon: isSubmitting
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.save_outlined, size: 17),
                label: Text(
                  isSubmitting ? 'Güncelleniyor...' : 'Şifreyi Güncelle',
                ),
              ),
            ],
          ),
        );
      },
    ).whenComplete(() {
      currentPwCtrl.dispose();
      newPwCtrl.dispose();
      confirmPwCtrl.dispose();
    });
  }

  void _confirmLogout(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.logout_rounded, color: AppColors.dangerRed, size: 20),
            SizedBox(width: 8),
            Text('Oturumu Kapat'),
          ],
        ),
        content: const Text(
          'ERP oturumunuz kapatılacaktır. Devam etmek istiyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('İptal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              ref.read(authStateProvider.notifier).logout();
            },
            child: const Text('Çıkış Yap'),
          ),
        ],
      ),
    );
  }

  void _promptCleanupDuplicates() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(
              Icons.cleaning_services_outlined,
              color: AppColors.energeticOrange,
              size: 20,
            ),
            SizedBox(width: 8),
            Expanded(child: Text('Mükerrer Ürünleri Temizle')),
          ],
        ),
        content: const Text(
          'Excel aktarımı veya çift giriş nedeniyle mükerrer oluşan ürünlerin stokları ana kayıtta birleştirilecek ve fazlalıklar güvenle temizlenecektir.\n\nBu işlemi başlatmak istiyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Vazgeç'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.energeticOrange,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              setState(() => _isCleaningDuplicates = true);
              try {
                final result = await ref
                    .read(sparePartsProvider.notifier)
                    .cleanupDuplicates();
                if (mounted) {
                  final msg =
                      result['message'] ?? 'Mükerrer ürünler temizlendi!';
                  AppSnackBar.showSuccess(context, msg.toString());
                }
              } catch (e) {
                if (mounted) {
                  AppSnackBar.showError(
                    context,
                    'Temizleme işlemi başarısız: ${DioErrorHandler.getErrorMessage(e)}',
                  );
                }
              } finally {
                if (mounted) setState(() => _isCleaningDuplicates = false);
              }
            },
            child: const Text('Temizle ve Birleştir'),
          ),
        ],
      ),
    );
  }

  void _promptFixUnassignedBrands() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(
              Icons.build_circle_outlined,
              color: AppColors.accentBlue,
              size: 20,
            ),
            SizedBox(width: 8),
            Expanded(child: Text('Markaları Otomatik Onar')),
          ],
        ),
        content: const Text(
          'Markası boş veya belirtilmemiş olan parçaların isimleri taranarak (Renault, Fiat, Bosch, Valeo vb.) üretici markaları veritabanında otomatik atanacaktır.\n\nİşlemi onaylıyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Vazgeç'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              setState(() => _isFixingBrands = true);
              try {
                final result = await ref
                    .read(sparePartsProvider.notifier)
                    .fixUnassignedBrands();
                if (mounted) {
                  final msg = result['message'] ??
                      'Kayıp markalar başarıyla onarıldı!';
                  AppSnackBar.showSuccess(context, msg.toString());
                }
              } catch (e) {
                if (mounted) {
                  AppSnackBar.showError(
                    context,
                    'Onarma işlemi başarısız: ${DioErrorHandler.getErrorMessage(e)}',
                  );
                }
              } finally {
                if (mounted) setState(() => _isFixingBrands = false);
              }
            },
            child: const Text('Markaları Onar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authStateProvider);
    final isAdmin = user?.isAdmin ?? false;
    final printerPrefs = ref.watch(dualPrinterSettingsProvider);
    final scannerPrefs = ref.watch(barcodeScannerSettingsProvider);
    final printersAsync = ref.watch(availableSystemPrintersProvider);
    final updateInfoAsync = ref.watch(appUpdateInfoProvider);

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Sistem, Donanım & ERP Ayarları'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // 1. KULLANICI PROFİL VE ŞİFRE GÜVENLİK KARTI
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.surface(context),
                  borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                  border: Border.all(color: AppColors.border(context)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: AppColors.corporateNavy,
                        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                      ),
                      child: Icon(
                        isAdmin
                            ? Icons.admin_panel_settings_outlined
                            : Icons.badge_outlined,
                        size: 24,
                        color: AppColors.energeticOrange,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user?.username ?? 'Giriş Yapılmadı',
                            style: TextStyle(
                              color: AppColors.textPrimary(context),
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          ErpStatusBadge(
                            label: user?.roleBadgeLabel ?? 'PERSONEL',
                            color: isAdmin
                                ? AppColors.energeticOrange
                                : AppColors.successGreen,
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed:
                          user == null ? null : _showChangePasswordDialog,
                      icon: const Icon(Icons.lock_reset_rounded, size: 17),
                      label: const Text('Şifre Değiştir'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // 2. DONANIM & YAZICI MERKEZİ — NETUM YHDA 1D/2D OKUYUCU + CANLI TEST ARACI
              _buildSectionHeader(
                context,
                'DONANIM & YAZICI — NETUM YHDA 1D/2D BARKOD OKUYUCU VE CANLI TEST ALANI',
              ),
              _buildScannerSettingsAndLiveTestCard(context, scannerPrefs),
              const SizedBox(height: 20),

              // 3. DONANIM & YAZICI MERKEZİ — PALMX DXP-400 TERMAL & A4 ÇİFT YAZICI MİMARİSİ
              _buildSectionHeader(
                context,
                'DONANIM & YAZICI — PALMX DXP-400 TERMAL ETİKET (203 DPI) & A4 YAZICI AYARLARI',
              ),
              _buildDualPrinterSettingsCard(
                context,
                printerPrefs,
                printersAsync,
              ),
              const SizedBox(height: 20),

              if (isAdmin) ...[
                _buildSectionHeader(context, 'YÖNETİM VE GÜVENLİK ARAÇLARI'),
                Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.group_outlined,
                      color: AppColors.energeticOrange,
                      size: 20,
                    ),
                    title: const Text(
                      'Personel Yönetimi',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    subtitle: const Text(
                      'Personel hesaplarını gör, yeni personel ekle, pasife al',
                      style: TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const StaffPage(),
                        ),
                      );
                    },
                  ),
                ),
                Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.policy_outlined,
                      color: AppColors.accentBlue,
                      size: 20,
                    ),
                    title: const Text(
                      'Personel İşlem Kayıtları',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    subtitle: const Text(
                      'Satış, stok, şifre ve cari hareket denetim günlükleri',
                      style: TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const AuditLogsPage(),
                        ),
                      );
                    },
                  ),
                ),
                Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.restore_from_trash_outlined,
                      color: AppColors.dangerRed,
                      size: 20,
                    ),
                    title: const Text(
                      'Silinenler / Arşiv',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    subtitle: const Text(
                      'Silinen ürün, cari, araç ve iş emirlerini tek tıkla geri yükle',
                      style: TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const ArchivePage(),
                        ),
                      );
                    },
                  ),
                ),
                const DiscountPolicyCard(),
                const SizedBox(height: 20),

                _buildSectionHeader(context, 'VERİTABANI VE BAKIM İŞLEMLERİ'),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(
                          Icons.cleaning_services_outlined,
                          color: AppColors.energeticOrange,
                          size: 20,
                        ),
                        title: const Text(
                          'Mükerrer Kayıtları Temizle',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: const Text(
                          'Çiftleyen barkod kayıtlarının stoklarını birleştirip temizler',
                          style: TextStyle(fontSize: 12),
                        ),
                        trailing: _isCleaningDuplicates
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : OutlinedButton(
                                onPressed: _promptCleanupDuplicates,
                                child: const Text('Temizle'),
                              ),
                      ),
                      Divider(height: 1, color: AppColors.border(context)),
                      ListTile(
                        leading: const Icon(
                          Icons.build_circle_outlined,
                          color: AppColors.accentBlue,
                          size: 20,
                        ),
                        title: const Text(
                          'Kayıp Markaları Otomatik Onar',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: const Text(
                          'Markası boş olan parçaların üreticilerini isminden otomatik atar',
                          style: TextStyle(fontSize: 12),
                        ),
                        trailing: _isFixingBrands
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : OutlinedButton(
                                onPressed: _promptFixUnassignedBrands,
                                child: const Text('Onar'),
                              ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],

              _buildSectionHeader(context, 'BİLDİRİM AYARLARI (FCM)'),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      secondary: const Icon(
                        Icons.warning_amber_rounded,
                        color: AppColors.warningAmber,
                        size: 20,
                      ),
                      title: const Text(
                        'Kritik Stok Uyarıları',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: const Text(
                        'Stoku kritik eşiğe veya sıfıra düşen parçalar için bildirim al',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _criticalStockNotification,
                      onChanged: (val) {
                        setState(() => _criticalStockNotification = val);
                        _saveNotificationPref(_prefCriticalKey, val);
                        NotificationService().registerDeviceToken();
                        AppSnackBar.showSuccess(
                          context,
                          val
                              ? 'Kritik stok bildirimleri açıldı.'
                              : 'Kritik stok bildirimleri kapatıldı.',
                        );
                      },
                    ),
                    Divider(height: 1, color: AppColors.border(context)),
                    SwitchListTile(
                      secondary: const Icon(
                        Icons.payments_outlined,
                        color: AppColors.successGreen,
                        size: 20,
                      ),
                      title: const Text(
                        'Yüksek Montanlı Satış Bildirimi',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: Text(
                        '10.000 ₺ üzeri toptan satışlarda yönetici uyarısı gönder',
                        style: ErpTheme.tabular(
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                      value: _highValueSaleNotification,
                      onChanged: (val) {
                        setState(() => _highValueSaleNotification = val);
                        _saveNotificationPref(_prefHighValueKey, val);
                        NotificationService().registerDeviceToken();
                        AppSnackBar.showSuccess(
                          context,
                          val
                              ? 'Yüksek montanlı satış bildirimleri açıldı.'
                              : 'Bildirimler kapatıldı.',
                        );
                      },
                    ),
                    Divider(height: 1, color: AppColors.border(context)),
                    ListTile(
                      leading: Icon(
                        Icons.notifications_active_outlined,
                        color: AppColors.textSecondary(context),
                        size: 20,
                      ),
                      title: const Text(
                        'Cihaz Bildirimlerini Yeniden Bağla',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: const Text(
                        'Bu cihazın token kaydını sunucu ile senkronize et',
                        style: TextStyle(fontSize: 12),
                      ),
                      trailing: OutlinedButton(
                        onPressed: () async {
                          final success =
                              await NotificationService().registerDeviceToken();
                          if (context.mounted) {
                            if (success) {
                              AppSnackBar.showSuccess(
                                context,
                                'Cihaz bildirimi sunucu ile senkronize edildi.',
                              );
                            } else {
                              AppSnackBar.showWarning(
                                context,
                                'Bildirim bağlantısı yenilendi.',
                              );
                            }
                          }
                        },
                        child: const Text('Senkronize Et'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              _buildSectionHeader(context, 'SİSTEM VE ALTYAPI BİLGİSİ'),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(
                        Icons.sync_outlined,
                        color: AppColors.textSecondary(context),
                        size: 20,
                      ),
                      title: const Text(
                        'Çevrimdışı Kuyruğu Senkronize Et',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: const Text(
                        'Bekleyen yerel satışları sunucuya gönder',
                        style: TextStyle(fontSize: 12),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        onPressed: () async {
                          final synced =
                              await OfflineSyncManager().syncPendingSales();
                          ref.invalidate(offlineQueueCountProvider);
                          if (synced > 0) {
                            ref.invalidate(sparePartsProvider);
                            ref.invalidate(salesDataVersionProvider);
                          }
                          if (context.mounted) {
                            AppSnackBar.showSuccess(
                              context,
                              synced > 0
                                  ? '$synced bekleyen satış sunucuyla senkronize edildi.'
                                  : 'Bekleyen çevrimdışı satış bulunmuyor.',
                            );
                          }
                        },
                      ),
                    ),
                    Divider(height: 1, color: AppColors.border(context)),
                    ListTile(
                      leading: Icon(
                        Icons.info_outline_rounded,
                        color: AppColors.textSecondary(context),
                        size: 20,
                      ),
                      title: const Text(
                        'ERP Yazılım Sürümü & Güncelleme Denetimi',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: updateInfoAsync.maybeWhen(
                        data: (info) {
                          if (info == null) {
                            return Text(
                              'Kurulu: v$kCurrentAppVersion • Sürüm kontrolü yapılamadı',
                              style: ErpTheme.tabular(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: AppColors.textSecondary(context),
                              ),
                            );
                          }
                          if (info.needsUpdate) {
                            return Text(
                              'Kurulu: v$kCurrentAppVersion • Yeni Sürüm Mevcut: v${info.targetVersion}',
                              style: ErpTheme.tabular(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.energeticOrange,
                              ),
                            );
                          }
                          return Text(
                            'On-Par & Toros Enterprise v$kCurrentAppVersion (Güncel)',
                            style: ErpTheme.tabular(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: AppColors.textSecondary(context),
                            ),
                          );
                        },
                        orElse: () => Text(
                          'On-Par & Toros Enterprise v$kCurrentAppVersion',
                          style: ErpTheme.tabular(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ),
                      trailing: _isCheckingUpdates
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : OutlinedButton(
                              onPressed: () async {
                                setState(() => _isCheckingUpdates = true);
                                ref
                                    .read(appUpdateDismissedProvider.notifier)
                                    .reset();
                                ref.invalidate(appUpdateInfoProvider);
                                try {
                                  final info = await ref
                                      .read(appUpdateInfoProvider.future);
                                  if (!context.mounted) return;
                                  if (info == null) {
                                    AppSnackBar.showWarning(
                                      context,
                                      'Sunucuya ulaşılamadı, sürüm kontrolü yapılamadı.',
                                    );
                                  } else if (info.needsUpdate) {
                                    AppSnackBar.showWarning(
                                      context,
                                      'Yeni sürüm bulundu: v${info.targetVersion}. Üst bildirim bandından indirebilirsiniz.',
                                    );
                                  } else {
                                    AppSnackBar.showSuccess(
                                      context,
                                      'Kullandığınız sürüm (v$kCurrentAppVersion) güncel.',
                                    );
                                  }
                                } finally {
                                  if (mounted) {
                                    setState(() => _isCheckingUpdates = false);
                                  }
                                }
                              },
                              child: const Text('Denetle'),
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              OutlinedButton.icon(
                onPressed: () => _confirmLogout(context, ref),
                icon: const Icon(
                  Icons.logout_rounded,
                  color: AppColors.dangerRed,
                  size: 18,
                ),
                label: const Text(
                  'Oturumu Güvenli Kapat',
                  style: TextStyle(
                    color: AppColors.dangerRed,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  side: BorderSide(
                    color: AppColors.dangerRed.withValues(alpha: 0.35),
                  ),
                ),
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // GÖREV 1 & GÖREV 3: NETUM YHDA 1D/2D AYARLARI + CANLI BARKOD TEST ALANI
  // ===========================================================================
  Widget _buildScannerSettingsAndLiveTestCard(
    BuildContext context,
    BarcodeScannerSettings scannerPrefs,
  ) {
    final latestDiag =
        _recentDiagnostics.isNotEmpty ? _recentDiagnostics.first : null;
    const thresholdPresets = <int>[200, 300, 400, 600, 800];
    final serialPortsAsync = ref.watch(availableSerialPortsProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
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
                        'Netum YHDA 1D/2D Kablosuz Barkod Okuyucu & Akıllı Modal Ayarları',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '2.4GHz / Bluetooth kablosuz 1D & 2D (QR / DataMatrix) paket gecikme toleransı ve Hızlı Kasa tercihi.',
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
            const SizedBox(height: 14),

            // 1. KARAKTERLER ARASI HIZ EŞİĞİ (MS)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.bg(context),
                borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                border: Border.all(color: AppColors.border(context)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Karakterler Arası Maksimum Zaman Eşiği',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      ErpStatusBadge(
                        label: '${scannerPrefs.interKeyThresholdMs} ms',
                        color: scannerPrefs.interKeyThresholdMs == 400
                            ? AppColors.successGreen
                            : AppColors.accentBlue,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sıfır-filtreli HID Klavye zaman aşımı (önerilen: 400 ms). Odaklı metin kutularına doğrudan yazar; odak dışındayken Enter bitişli her barkodu yakalar.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                  Slider(
                    value: scannerPrefs.interKeyThresholdMs
                        .clamp(100, 1000)
                        .toDouble(),
                    min: 100,
                    max: 1000,
                    divisions: 18,
                    activeColor: AppColors.energeticOrange,
                    label: '${scannerPrefs.interKeyThresholdMs} ms',
                    onChanged: (val) {
                      ref
                          .read(barcodeScannerSettingsProvider.notifier)
                          .setInterKeyThresholdMs(val.round());
                    },
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: thresholdPresets.map((ms) {
                      final selected = scannerPrefs.interKeyThresholdMs == ms;
                      final label = ms == 400
                          ? '400 ms (Sıfır-Filtre • Önerilen)'
                          : '$ms ms';
                      return ChoiceChip(
                        label: Text(
                          label,
                          style: ErpTheme.tabular(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        selected: selected,
                        selectedColor:
                            AppColors.energeticOrange.withValues(alpha: 0.18),
                        onSelected: (_) {
                          ref
                              .read(barcodeScannerSettingsProvider.notifier)
                              .setInterKeyThresholdMs(ms);
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 10),

            // 1.5. DOĞRUDAN USB SERİ / COM PORT DİNLEYİCİ (OPSİYONEL SANAL COM MODU)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.bg(context),
                borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                border: Border.all(
                  color: scannerPrefs.serialConnected
                      ? AppColors.successGreen.withValues(alpha: 0.55)
                      : AppColors.border(context),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'USB Seri / Virtual COM Port Dinleyici (Opsiyonel)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                      ),
                      ErpStatusBadge(
                        label: scannerPrefs.serialConnected
                            ? '${scannerPrefs.serialPortName} BAĞLI'
                            : 'HID OTOMATİK',
                        color: scannerPrefs.serialConnected
                            ? AppColors.successGreen
                            : AppColors.accentBlue,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Netum okuyucu Virtual COM (Seri Port) modundaysa aşağıdan COM portunu seçip bağlayın; normal HID Klavye modunda kapalı bırakabilirsiniz.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                  const SizedBox(height: 8),
                  serialPortsAsync.when(
                    data: (ports) {
                      final currentSelection = _selectedSerialPortDraft ??
                          scannerPrefs.serialPortName ??
                          (ports.isNotEmpty ? ports.first.port : null);
                      final validValue =
                          ports.any((p) => p.port == currentSelection)
                              ? currentSelection
                              : null;
                      return Row(
                        children: [
                          Expanded(
                            flex: 4,
                            child: DropdownButtonFormField<String?>(
                              isExpanded: true,
                              initialValue: validValue,
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Aktif Windows COM Portu',
                                prefixIcon: Icon(Icons.usb_rounded, size: 17),
                              ),
                              items: [
                                if (ports.isEmpty)
                                  const DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text('Aktif COM portu bulunamadı'),
                                  ),
                                ...ports.map(
                                  (p) => DropdownMenuItem<String?>(
                                    value: p.port,
                                    child: Text(
                                      p.device.isNotEmpty
                                          ? '${p.port} (${p.device})'
                                          : p.port,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: (v) =>
                                  setState(() => _selectedSerialPortDraft = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: DropdownButtonFormField<int>(
                              isExpanded: true,
                              initialValue: _selectedBaudDraft,
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Baud',
                              ),
                              items: const [
                                DropdownMenuItem(value: 9600, child: Text('9600')),
                                DropdownMenuItem(
                                    value: 19200, child: Text('19200')),
                                DropdownMenuItem(
                                    value: 38400, child: Text('38400')),
                                DropdownMenuItem(
                                    value: 115200, child: Text('115200')),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _selectedBaudDraft = v);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'COM Portlarını Yenile',
                            onPressed: () =>
                                ref.invalidate(availableSerialPortsProvider),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                          ),
                          if (scannerPrefs.serialConnected)
                            OutlinedButton(
                              onPressed: () async {
                                await ref
                                    .read(barcodeScannerSettingsProvider.notifier)
                                    .disconnectSerialPort();
                              },
                              child: const Text('Kes'),
                            )
                          else
                            ElevatedButton(
                              onPressed: (_isConnectingSerial ||
                                      validValue == null)
                                  ? null
                                  : () async {
                                      setState(
                                          () => _isConnectingSerial = true);
                                      final res = await ref
                                          .read(barcodeScannerSettingsProvider
                                              .notifier)
                                          .connectSerialPort(
                                            validValue,
                                            baudRate: _selectedBaudDraft,
                                          );
                                      if (mounted) {
                                        setState(
                                            () => _isConnectingSerial = false);
                                      }
                                      if (!context.mounted) return;
                                      if (res.ok) {
                                        AppSnackBar.showSuccess(
                                          context,
                                          '$validValue ($_selectedBaudDraft baud) barkod dinlemeye başladı.',
                                        );
                                      } else {
                                        AppSnackBar.showError(
                                          context,
                                          '$validValue açılamadı (Kod ${res.win32Error}): ${res.errorMessage}',
                                        );
                                      }
                                    },
                              child: const Text('Bağlan'),
                            ),
                        ],
                      );
                    },
                    loading: () => const LinearProgressIndicator(minHeight: 2),
                    error: (e, _) => Text(
                      'COM portları okunamadı: $e',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.dangerRed,
                      ),
                    ),
                  ),
                  if (scannerPrefs.serialStatusMessage != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      scannerPrefs.serialStatusMessage!,
                      style: ErpTheme.tabular(
                        fontSize: 11,
                        fontFamily: 'Consolas',
                        color: scannerPrefs.serialConnected
                            ? AppColors.successGreen
                            : AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 8),

            // 2. POS HIZLI KASA MODU TERCİHİ
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'POS Hızlı Kasa Modu (Hızlı Satış Ekranında Doğrudan Sepete Ekle)',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
              ),
              subtitle: const Text(
                'Açık (Varsayılan): Hızlı Satış (POS) ekranındayken kayıtlı ürünü modal açmadan doğrudan sepete +1 ekler.\nKapalı: POS ekranında da 1-5 kısayollu Barkod İşlem Modalı açılır.',
                style: TextStyle(fontSize: 11.5, height: 1.35),
              ),
              value: scannerPrefs.posFastCheckoutMode,
              activeThumbColor: AppColors.successGreen,
              onChanged: (val) {
                ref
                    .read(barcodeScannerSettingsProvider.notifier)
                    .setPosFastCheckoutMode(val);
                AppSnackBar.showSuccess(
                  context,
                  val
                      ? 'POS Hızlı Kasa Modu açıldı.'
                      : '1-5 kısayollu Barkod İşlem Modalı tüm ekranlar için etkin.',
                );
              },
            ),

            // 2.1 KAYITSIZ BARKOD DAVRANIŞI
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Kayıtsız barkodda sormadan doğrudan Yeni Ürün Ekle\'yi aç',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
              ),
              subtitle: const Text(
                'Kapalı (Varsayılan): Kayıtsız barkodda 1-3 kısayollu Yeni Barkod Aksiyon Modalı açılır.\nAçık: Modal atlanır; Yeni Parça formu (barkod/OEM dolu, AI analizli) doğrudan açılır.',
                style: TextStyle(fontSize: 11.5, height: 1.35),
              ),
              value: scannerPrefs.unregisteredOpensAddPartDirectly,
              activeThumbColor: AppColors.successGreen,
              onChanged: (val) {
                ref
                    .read(barcodeScannerSettingsProvider.notifier)
                    .setUnregisteredOpensAddPartDirectly(val);
                AppSnackBar.showSuccess(
                  context,
                  val
                      ? 'Kayıtsız barkodlar doğrudan Yeni Parça formunu açacak.'
                      : 'Kayıtsız barkodlarda Yeni Barkod Aksiyon Modalı sorulacak.',
                );
              },
            ),

            Divider(height: 20, color: AppColors.border(context)),

            // 3. CANLI BARKOD OKUYUCU TEST ALANI (GÖREV 3)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.corporateNavy.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                border: Border.all(
                  color: _captureTestWithoutModal
                      ? AppColors.successGreen.withValues(alpha: 0.55)
                      : AppColors.borderStrong(context),
                  width: 1.3,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: _captureTestWithoutModal
                                  ? AppColors.successGreen
                                  : AppColors.warningAmber,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'BARKOD OKUYUCU CANLI TEST ALANI',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ErpStatusBadge(
                            label: HardwareBarcodeService().isListening
                                ? 'DİNLEYİCİ AKTİF'
                                : 'DİNLEYİCİ KAPALI',
                            color: HardwareBarcodeService().isListening
                                ? AppColors.successGreen
                                : AppColors.dangerRed,
                          ),
                        ],
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () {
                              HardwareBarcodeService().triggerBarcodeScanned(
                                'https://onpar.com/qr/0986-494-660',
                                simulatedIntervalsMs: const [
                                  14,
                                  18,
                                  12,
                                  24,
                                  15,
                                  19,
                                ],
                              );
                            },
                            icon: const Icon(Icons.bolt_rounded, size: 16),
                            label: const Text(
                              '2D Simüle Et',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          if (_recentDiagnostics.isNotEmpty)
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () =>
                                  setState(_recentDiagnostics.clear),
                              child: const Text(
                                'Temizle',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Seri Test Modu (Bu ekrandayken aksiyon modalı açmadan sadece ölçüm yap)',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      value: _captureTestWithoutModal,
                      activeThumbColor: AppColors.successGreen,
                      onChanged: (v) =>
                          setState(() => _captureTestWithoutModal = v),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _barcodeTextboxTestCtrl,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: 'Metin Kutusu Doğrudan Okuma Testi (Odaklanıp okutun)',
                      hintText:
                          'Kutuya tıklayıp okutursanız buraya yazar; kutu dışına tıklayıp okutursanız alttaki global dinleyici yakalar',
                      prefixIcon: const Icon(Icons.keyboard_alt_outlined, size: 18),
                      suffixIcon: _barcodeTextboxTestCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 17),
                              onPressed: () {
                                _barcodeTextboxTestCtrl.clear();
                                setState(() {});
                              },
                            )
                          : null,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  if (_recentRawKeys.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.corporateNavy.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: AppColors.border(context)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'CANLI KLAVYE / BARKOD DİNLEME KONSOLU (TUŞ • KARAKTER • KOD • ENTER)',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                          const SizedBox(height: 6),
                          ..._recentRawKeys.take(6).map(
                                (k) => Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Text(
                                    '${k.isEnterSignal ? "[ENTER] " : ""}${k.keyLabel} | ch="${k.character}" | kod=${k.charCodeHex} | +${k.deltaMs}ms | ${k.textFieldFocused ? "TEXTBOX" : "GLOBAL"} -> ${k.outcome}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: ErpTheme.tabular(
                                      fontSize: 11,
                                      fontFamily: 'Consolas',
                                      color: k.isEnterSignal
                                          ? const Color(0xFF4ADE80)
                                          : const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                ),
                              ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),

                  if (latestDiag == null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 18,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface(context),
                        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                        border: Border.all(color: AppColors.border(context)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.sensors_rounded,
                            color: AppColors.energeticOrange,
                            size: 24,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'USB / 2.4GHz alıcıyı takın ve herhangi bir 1D barkod veya 2D QR kodu okutun.\nHam veri, saf OEM kodu, 1D/2D ayrımı ve milisaniye (ms) tuş hızı anında burada görünecektir.',
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.4,
                                color: AppColors.textSecondary(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surface(context),
                        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                        border: Border.all(
                          color: AppColors.successGreen.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              ErpStatusBadge(
                                label: latestDiag.is2D
                                    ? '2D KAREKOD'
                                    : '1D BARKOD',
                                color: latestDiag.is2D
                                    ? AppColors.accentBlue
                                    : AppColors.energeticOrange,
                              ),
                              ErpCodePill(text: latestDiag.symbologyLabel),
                              ErpCodePill(
                                text:
                                    'Ort. Hız: ${latestDiag.avgInterKeyMs.toStringAsFixed(1)} ms/tuş',
                              ),
                              ErpCodePill(
                                text:
                                    'Maks. Gecikme: ${latestDiag.maxInterKeyMs} ms (Eşik: ${latestDiag.thresholdUsedMs} ms)',
                              ),
                              ErpCodePill(
                                text:
                                    'Toplam: ${latestDiag.totalDurationMs} ms (${latestDiag.charCount} krk)',
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          _buildDiagKeyValueRow(
                            context,
                            label: 'Ham Okuyucu Verisi:',
                            value: latestDiag.rawPayload,
                          ),
                          const SizedBox(height: 6),
                          _buildDiagKeyValueRow(
                            context,
                            label: 'Ayıklanan Saf Kod:',
                            value: latestDiag.cleanCode,
                            highlight: true,
                          ),
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerRight,
                            child: OutlinedButton.icon(
                              onPressed: () {
                                BarcodeQuickActionDialog.show(
                                  context,
                                  barcode: latestDiag.cleanCode,
                                  diagnostic: latestDiag,
                                );
                              },
                              icon: const Icon(
                                Icons.open_in_new_rounded,
                                size: 16,
                              ),
                              label: const Text(
                                'Akıllı Barkod Aksiyon Modalında Aç',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  if (_recentDiagnostics.length > 1) ...[
                    const SizedBox(height: 10),
                    Text(
                      'SON TEST OKUMALARI (${_recentDiagnostics.length})',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textTertiary(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    ..._recentDiagnostics.skip(1).take(4).map(
                          (d) => Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              children: [
                                ErpStatusBadge(
                                  label: d.is2D ? '2D' : '1D',
                                  color: d.is2D
                                      ? AppColors.accentBlue
                                      : AppColors.energeticOrange,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    d.cleanCode,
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
                                Text(
                                  '${d.avgInterKeyMs.toStringAsFixed(1)} ms/tuş • maks ${d.maxInterKeyMs} ms',
                                  style: ErpTheme.tabular(
                                    fontSize: 11,
                                    color: AppColors.textSecondary(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDiagKeyValueRow(
    BuildContext context, {
    required String label,
    required String value,
    bool highlight = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 140,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary(context),
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: ErpTheme.tabular(
              fontSize: highlight ? 14 : 12.5,
              fontWeight: highlight ? FontWeight.w900 : FontWeight.w600,
              fontFamily: 'Consolas',
              color: highlight
                  ? AppColors.energeticOrange
                  : AppColors.textPrimary(context),
            ),
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // GÖREV 2: PALMX DXP-400 TERMAL ETİKET & A4 BELGE ÇİFT YAZICI AYARLARI
  // ===========================================================================
  Widget _buildDualPrinterSettingsCard(
    BuildContext context,
    DualPrinterSettings prefs,
    AsyncValue<List<Printer>> printersAsync,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PalmX DXP-400 / 4BARCODE 4B-2074C Termal (Ham TSPL) & A4 PDF Yazıcı Ayrımı',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Etiketler 3 katmanlı Ham TSPL motoruyla basılır: (1) Windows Raw Spooler (paylaşımsız USB), (2) Paylaşım Yedeği (\\\\127.0.0.1\\PalmX), (3) Ağ TCP/IP. A4 belgeler A4 yazıcıdan PDF çıkar.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () =>
                      ref.invalidate(availableSystemPrintersProvider),
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Yazıcıları Yenile'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            printersAsync.when(
              data: (printers) {
                final matchedThermal = PrinterService.matchSavedPrinter(
                  printers,
                  url: prefs.thermalPrinterUrl,
                  name: prefs.thermalPrinterName,
                );
                final matchedA4 = PrinterService.matchSavedPrinter(
                  printers,
                  url: prefs.a4PrinterUrl,
                  name: prefs.a4PrinterName,
                );

                return Column(
                  children: [
                    // 1. VARSAYILAN TERMAL ETİKET YAZICISI (PALMX DXP-400 vb.)
                    DropdownButtonFormField<String?>(
                      isExpanded: true,
                      initialValue: matchedThermal?.url,
                      decoration: const InputDecoration(
                        labelText:
                            'Varsayılan Termal Etiket Yazıcısı (Örn: PalmX DXP-400 / 4BARCODE / Zebra)',
                        prefixIcon: Icon(
                          Icons.qr_code_2_rounded,
                          color: AppColors.energeticOrange,
                          size: 19,
                        ),
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Otomatik Algıla / Yazdırırken Seç'),
                        ),
                        ...printers.map(
                          (p) => DropdownMenuItem<String?>(
                            value: p.url,
                            child: Text(
                              PrinterService.isThermalPrinterName(p.name)
                                  ? '${p.name} (Termal Etiket)'
                                  : p.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (val) {
                        final chosen = val == null
                            ? null
                            : printers.where((p) => p.url == val).firstOrNull;
                        ref
                            .read(dualPrinterSettingsProvider.notifier)
                            .setThermalPrinter(chosen);
                        AppSnackBar.showSuccess(
                          context,
                          chosen != null
                              ? 'Varsayılan termal etiket yazıcısı kaydedildi: ${chosen.name}'
                              : 'Termal yazıcı tercihi otomatik algılamaya alındı.',
                        );
                      },
                    ),
                    const SizedBox(height: 12),

                    // 2. VARSAYILAN A4 BELGE YAZICISI
                    DropdownButtonFormField<String?>(
                      isExpanded: true,
                      initialValue: matchedA4?.url,
                      decoration: const InputDecoration(
                        labelText:
                            'Varsayılan A4 Belge Yazıcısı (Servis Formu / Satış Fişi / Ekstre)',
                        prefixIcon: Icon(
                          Icons.description_outlined,
                          color: AppColors.accentBlue,
                          size: 19,
                        ),
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text(
                            'Her Seferinde A4 Yazıcı Seçim Penceresini Aç',
                          ),
                        ),
                        ...printers.map(
                          (p) => DropdownMenuItem<String?>(
                            value: p.url,
                            child: Text(
                              p.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (val) {
                        final chosen = val == null
                            ? null
                            : printers.where((p) => p.url == val).firstOrNull;
                        ref
                            .read(dualPrinterSettingsProvider.notifier)
                            .setA4Printer(chosen);
                        AppSnackBar.showSuccess(
                          context,
                          chosen != null
                              ? 'Varsayılan A4 belge yazıcısı kaydedildi: ${chosen.name}'
                              : 'A4 belgelerde yazıcı seçim penceresi kullanılacak.',
                        );
                      },
                    ),
                  ],
                );
              },
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: LinearProgressIndicator(minHeight: 2),
              ),
              error: (err, _) => Text(
                'Sistem yazıcıları okunamadı: $err',
                style: const TextStyle(fontSize: 12, color: AppColors.dangerRed),
              ),
            ),
            const SizedBox(height: 12),
            // 2.4. BAĞLANTI MODU: Otomatik (Önce Ethernet) / Sadece USB / Sadece Ethernet
            const Text(
              'Termal Yazıcı Bağlantı Modu',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const SizedBox(
              width: double.infinity,
              child: ThermalConnectionModeSelector(),
            ),
            const SizedBox(height: 12),
            // 2.5. DOĞRUDAN HAM TSPL BAĞLANTI AYARLARI (WINDOWS PAYLAŞIM YEDEĞİ & AĞ IP/PORT)
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _thermalShareCtrl,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Windows Paylaşım Adı (Yedek)',
                      hintText: 'PalmX',
                      prefixIcon: Icon(Icons.usb_rounded, size: 18),
                    ),
                    onSubmitted: (_) => _applyThermalConnectionSettings(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _thermalIpCtrl,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Ethernet Yazıcı IP',
                      hintText: '192.168.1.100',
                      prefixIcon: Icon(Icons.lan_outlined, size: 18),
                    ),
                    onSubmitted: (_) => _applyThermalConnectionSettings(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _thermalPortCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Port',
                      hintText: '9100',
                    ),
                    onSubmitted: (_) => _applyThermalConnectionSettings(),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _applyThermalConnectionSettings,
                  child: const Text('Kaydet'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _buildNetworkScanRow(context),
            const SizedBox(height: 14),

            // 3. ETİKET BOYUTU (40x20, 58x40, 80x50, 100x70, ÖZEL MM) & 1D / 2D BARKOD SEÇİMİ
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<ThermalLabelSize>(
                    isExpanded: true,
                    initialValue: prefs.labelSize,
                    decoration: const InputDecoration(
                      labelText: 'Varsayılan Rulo Etiket Ölçüsü (20–118 mm)',
                      prefixIcon: Icon(Icons.straighten_rounded, size: 18),
                    ),
                    items: ThermalLabelSize.values
                        .map(
                          (sz) => DropdownMenuItem<ThermalLabelSize>(
                            value: sz,
                            child: Text(
                              '${sz.title} (${sz.usageHint})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (sz) {
                      if (sz != null) {
                        ref
                            .read(dualPrinterSettingsProvider.notifier)
                            .setLabelSize(sz);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<LabelSymbology>(
                    isExpanded: true,
                    initialValue: prefs.labelSymbology,
                    decoration: const InputDecoration(
                      labelText: 'Varsayılan Barkod Tipi (1D / 2D)',
                      prefixIcon: Icon(Icons.qr_code_rounded, size: 18),
                    ),
                    items: LabelSymbology.values
                        .map(
                          (sym) => DropdownMenuItem<LabelSymbology>(
                            value: sym,
                            child: Text(
                              '${sym.title} (${sym.detail})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (sym) {
                      if (sym != null) {
                        ref
                            .read(dualPrinterSettingsProvider.notifier)
                            .setLabelSymbology(sym);
                      }
                    },
                  ),
                ),
              ],
            ),

            if (prefs.labelSize == ThermalLabelSize.custom) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _customWidthCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: 'Özel Genişlik (20–118 mm)',
                        suffixText: 'mm',
                      ),
                      onSubmitted: (_) => _applyCustomLabelSize(),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      '×',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _customHeightCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: 'Özel Yükseklik (mm)',
                        suffixText: 'mm',
                      ),
                      onSubmitted: (_) => _applyCustomLabelSize(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _applyCustomLabelSize,
                    child: const Text('Kaydet'),
                  ),
                ],
              ),
            ],

            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Termal Etiketlerde Satış Fiyatını Göster (₺)',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                    subtitle: Text(
                      'Aktif Şablon: ${prefs.activeLabelSpec.displayLabel}',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    value: prefs.showPriceOnLabel,
                    activeThumbColor: AppColors.energeticOrange,
                    onChanged: (val) => ref
                        .read(dualPrinterSettingsProvider.notifier)
                        .setShowPriceOnLabel(val),
                  ),
                ),
                const SizedBox(width: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.energeticOrange,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                      onPressed: (_isTestingThermalPrinter || _isTestingGdiPrinter)
                          ? null
                          : () => _handleTestThermalPrint(useRawTspl: true),
                      icon: _isTestingThermalPrinter
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.print_rounded, size: 16),
                      label: const Text('RAW TSPL Testi (Motor A)'),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                      onPressed: (_isTestingThermalPrinter || _isTestingGdiPrinter)
                          ? null
                          : () => _handleTestThermalPrint(useRawTspl: false),
                      icon: _isTestingGdiPrinter
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.picture_as_pdf_outlined, size: 16),
                      label: const Text('GDI / PDF Testi (Motor B)'),
                    ),
                  ],
                ),
              ],
            ),
            if (_lastThermalReport != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: (_lastThermalReport!.success
                          ? AppColors.successGreen
                          : AppColors.dangerRed)
                      .withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                  border: Border.all(
                    color: (_lastThermalReport!.success
                            ? AppColors.successGreen
                            : AppColors.dangerRed)
                        .withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _lastThermalReport!.success
                          ? 'SON TSPL BASKI BAŞARILI: ${_lastThermalReport!.transportUsed} — ${_lastThermalReport!.target} (${_lastThermalReport!.bytesSent} byte)'
                          : 'SON TSPL BASKI HATASI (3 Katmanlı Tanılama):',
                      style: ErpTheme.tabular(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: _lastThermalReport!.success
                            ? AppColors.successGreen
                            : AppColors.dangerRed,
                      ),
                    ),
                    if (_lastThermalReport!.attemptLogs.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      ..._lastThermalReport!.attemptLogs.map(
                        (line) => Text(
                          '• $line',
                          style: ErpTheme.tabular(
                            fontSize: 10.5,
                            fontFamily: 'Consolas',
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: AppColors.textTertiary(context),
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}
