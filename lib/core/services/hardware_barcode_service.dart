import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_barcode_scanner/simple_barcode_scanner.dart';

import '../utils/snackbar_utils.dart';
import '../widgets/erp_command_palette.dart';
import 'windows_raw_printer.dart';

export '../widgets/global_barcode_listener.dart';

/// Aktif ekran bazlı barkod yakalayıcı kaydı (LIFO öncelikli)
class ScopedBarcodeHandler {
  final String id;
  final String debugLabel;
  final BuildContext Function() contextGetter;
  final FutureOr<bool> Function(String barcode) onBarcode;
  final bool Function()? isVisible;

  const ScopedBarcodeHandler({
    required this.id,
    required this.debugLabel,
    required this.contextGetter,
    required this.onBarcode,
    this.isVisible,
  });
}

/// Canlı Donanım Test Aracı ve Telemetri Kaydı (Netum YHDA 1D/2D — HID & COM)
@immutable
class BarcodeScanDiagnostic {
  final String rawPayload;
  final String cleanCode;
  final bool is2D;
  final String symbologyLabel;
  final String sourceLabel;
  final double avgInterKeyMs;
  final int maxInterKeyMs;
  final int totalDurationMs;
  final int charCount;
  final int thresholdUsedMs;
  final DateTime scannedAt;

  const BarcodeScanDiagnostic({
    required this.rawPayload,
    required this.cleanCode,
    required this.is2D,
    required this.symbologyLabel,
    this.sourceLabel = 'HID Klavye',
    required this.avgInterKeyMs,
    required this.maxInterKeyMs,
    required this.totalDurationMs,
    required this.charCount,
    required this.thresholdUsedMs,
    required this.scannedAt,
  });
}

/// Ayarlar > Canlı Klavye/Barkod Dinleme Konsolu için her ham tuşun ayrıntılı kaydı.
@immutable
class RawKeyDebugEvent {
  final String keyLabel;
  final String character;
  final int? charCode;
  final int deltaMs;
  final bool textFieldFocused;
  final bool isEnterSignal;
  final int bufferLength;
  final String outcome;
  final DateTime timestamp;

  const RawKeyDebugEvent({
    required this.keyLabel,
    required this.character,
    this.charCode,
    required this.deltaMs,
    required this.textFieldFocused,
    this.isEnterSignal = false,
    required this.bufferLength,
    required this.outcome,
    required this.timestamp,
  });

  String get charCodeHex => charCode != null
      ? '0x${charCode!.toRadixString(16).toUpperCase().padLeft(2, '0')}'
      : '-';
}

/// Netum YHDA 1D/2D Çift Modlu (HID Klavye + Opsiyonel USB Seri COM Port) Ayarları
@immutable
class BarcodeScannerSettings {
  /// Sıfır-filtreli HID tampon zaman aşımı (varsayılan: 400 ms)
  final int interKeyThresholdMs;

  /// Açık olduğunda kullanıcı Hızlı Satış (POS) ekranındaysa modal açmadan doğrudan sepete ekler.
  final bool posFastCheckoutMode;

  /// Açık olduğunda kayıtsız barkod okutulunca "Yeni Barkod Aksiyon Modalı" sorulmadan
  /// doğrudan Yeni Ürün Ekle (AddPartPage) açılır. Varsayılan: kapalı (modal sorar).
  final bool unregisteredOpensAddPartDirectly;

  /// Opsiyonel USB Seri (Virtual COM) Port adı (örn. "COM3"); null ise yalnızca HID Klavye aktiftir.
  final String? serialPortName;

  /// COM Port baud hızı (varsayılan: 9600)
  final int serialBaudRate;

  /// COM Port aktif olarak dinleniyor mu?
  final bool serialConnected;

  /// Son COM Port bağlantı/hata durumu metni
  final String? serialStatusMessage;

  const BarcodeScannerSettings({
    this.interKeyThresholdMs = HardwareBarcodeService.defaultScannerInterKeyMs,
    this.posFastCheckoutMode = true,
    this.unregisteredOpensAddPartDirectly = false,
    this.serialPortName,
    this.serialBaudRate = 9600,
    this.serialConnected = false,
    this.serialStatusMessage,
  });

  BarcodeScannerSettings copyWith({
    int? interKeyThresholdMs,
    bool? posFastCheckoutMode,
    bool? unregisteredOpensAddPartDirectly,
    String? serialPortName,
    bool clearSerialPort = false,
    int? serialBaudRate,
    bool? serialConnected,
    String? serialStatusMessage,
    bool clearSerialStatus = false,
  }) {
    return BarcodeScannerSettings(
      interKeyThresholdMs: interKeyThresholdMs ?? this.interKeyThresholdMs,
      posFastCheckoutMode: posFastCheckoutMode ?? this.posFastCheckoutMode,
      unregisteredOpensAddPartDirectly: unregisteredOpensAddPartDirectly ??
          this.unregisteredOpensAddPartDirectly,
      serialPortName:
          clearSerialPort ? null : (serialPortName ?? this.serialPortName),
      serialBaudRate: serialBaudRate ?? this.serialBaudRate,
      serialConnected: serialConnected ?? this.serialConnected,
      serialStatusMessage: clearSerialStatus
          ? null
          : (serialStatusMessage ?? this.serialStatusMessage),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is BarcodeScannerSettings &&
      other.interKeyThresholdMs == interKeyThresholdMs &&
      other.posFastCheckoutMode == posFastCheckoutMode &&
      other.unregisteredOpensAddPartDirectly ==
          unregisteredOpensAddPartDirectly &&
      other.serialPortName == serialPortName &&
      other.serialBaudRate == serialBaudRate &&
      other.serialConnected == serialConnected &&
      other.serialStatusMessage == serialStatusMessage;

  @override
  int get hashCode => Object.hash(
        interKeyThresholdMs,
        posFastCheckoutMode,
        unregisteredOpensAddPartDirectly,
        serialPortName,
        serialBaudRate,
        serialConnected,
        serialStatusMessage,
      );
}

class BarcodeScannerSettingsNotifier extends Notifier<BarcodeScannerSettings> {
  static const _kInterKeyMs = 'pref_scanner_inter_key_ms';
  static const _kPosFastMode = 'pref_scanner_pos_fast_checkout';
  static const _kUnregisteredDirectAdd = 'pref_scanner_unregistered_direct_add';
  static const _kSerialPort = 'pref_scanner_serial_port';
  static const _kSerialBaud = 'pref_scanner_serial_baud';

  @override
  BarcodeScannerSettings build() {
    _loadFromPrefs();
    return const BarcodeScannerSettings();
  }

  Future<void> _loadFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted) return;
    final savedMs = prefs.getInt(_kInterKeyMs) ??
        HardwareBarcodeService.defaultScannerInterKeyMs;
    final clampedMs = savedMs.clamp(100, 1000);
    final posFast = prefs.getBool(_kPosFastMode) ?? true;
    final directAdd = prefs.getBool(_kUnregisteredDirectAdd) ?? false;
    final savedPort = prefs.getString(_kSerialPort)?.trim();
    final savedBaud = prefs.getInt(_kSerialBaud) ?? 9600;

    HardwareBarcodeService().setInterKeyThresholdMs(clampedMs);
    var loaded = BarcodeScannerSettings(
      interKeyThresholdMs: clampedMs,
      posFastCheckoutMode: posFast,
      unregisteredOpensAddPartDirectly: directAdd,
      serialPortName:
          (savedPort != null && savedPort.isNotEmpty) ? savedPort : null,
      serialBaudRate: savedBaud,
    );
    state = loaded;

    // Kullanıcı daha önce bir COM portu kaydettiyse açılışta otomatik bağlan
    if (loaded.serialPortName != null &&
        WindowsRawPrinter.isSupportedPlatform) {
      final res = await HardwareBarcodeService().connectSerialPort(
        loaded.serialPortName!,
        baudRate: loaded.serialBaudRate,
      );
      if (!ref.mounted) return;
      state = state.copyWith(
        serialConnected: res.ok,
        serialStatusMessage: res.ok
            ? '${loaded.serialPortName} (${loaded.serialBaudRate} baud) bağlı'
            : '${loaded.serialPortName} açılamadı (Kod ${res.win32Error}): ${res.errorMessage}',
      );
    }
  }

  Future<void> setInterKeyThresholdMs(int ms) async {
    final clamped = ms.clamp(100, 1000);
    HardwareBarcodeService().setInterKeyThresholdMs(clamped);
    state = state.copyWith(interKeyThresholdMs: clamped);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kInterKeyMs, clamped);
  }

  Future<void> setPosFastCheckoutMode(bool enabled) async {
    state = state.copyWith(posFastCheckoutMode: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kPosFastMode, enabled);
  }

  Future<void> setUnregisteredOpensAddPartDirectly(bool enabled) async {
    state = state.copyWith(unregisteredOpensAddPartDirectly: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kUnregisteredDirectAdd, enabled);
  }

  Future<({bool ok, int win32Error, String errorMessage})> connectSerialPort(
    String portName, {
    int baudRate = 9600,
  }) async {
    final cleanPort = portName.trim();
    final res = await HardwareBarcodeService().connectSerialPort(
      cleanPort,
      baudRate: baudRate,
    );
    final prefs = await SharedPreferences.getInstance();
    if (res.ok) {
      await prefs.setString(_kSerialPort, cleanPort);
      await prefs.setInt(_kSerialBaud, baudRate);
    }
    if (ref.mounted) {
      state = state.copyWith(
        serialPortName: cleanPort,
        serialBaudRate: baudRate,
        serialConnected: res.ok,
        serialStatusMessage: res.ok
            ? '$cleanPort ($baudRate baud) aktif olarak dinleniyor'
            : '$cleanPort açılamadı (Win32 Kod ${res.win32Error}): ${res.errorMessage}',
      );
    }
    return res;
  }

  Future<void> disconnectSerialPort() async {
    await HardwareBarcodeService().disconnectSerialPort();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kSerialPort);
    if (ref.mounted) {
      state = state.copyWith(
        clearSerialPort: true,
        serialConnected: false,
        serialStatusMessage: 'COM Port kapatıldı — HID Klavye modu aktif',
      );
    }
  }
}

/// Sistemdeki aktif Windows COM portlarını listeleyen sağlayıcı
final availableSerialPortsProvider =
    FutureProvider<List<WindowsSerialPortInfo>>((ref) async {
  return WindowsRawPrinter.listSerialPorts();
});

final barcodeScannerSettingsProvider =
    NotifierProvider<BarcodeScannerSettingsNotifier, BarcodeScannerSettings>(
  BarcodeScannerSettingsNotifier.new,
);

/// POS ekranına kayıtsız barkod yönlendirildiğinde arama/hızlı ekleme kutusuna yazılacak kod
class PosPendingSearchBarcodeNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void setPendingBarcode(String? code) => state = code;

  void consume() => state = null;
}

final posPendingSearchBarcodeProvider =
    NotifierProvider<PosPendingSearchBarcodeNotifier, String?>(
  PosPendingSearchBarcodeNotifier.new,
);

/// Kurumsal Endüstriyel USB / 2.4GHz / Bluetooth HID 1D & 2D Barkod Motoru (Netum YHDA Uyumlu)
///
/// Sıfır Çakışma (Zero-Collision) Prensipleri:
/// 1. Karakterler arası süreyi (varsayılan `<= 120 ms`, Ayarlar'dan değiştirilebilir) ve seri
///    uzunluğunu (`>= 4 karakter`) ölçerek 1D/2D kablosuz barkod okuyucuyu insan yazımından ayırır.
/// 2. Ctrl+K Komut Paleti (`ErpCommandPaletteDialog.isOpen`), kısayol tuşları (Ctrl/Alt/Meta)
///    ve şifre (`obscureText`) kutularına KESİNLİKLE müdahale etmez.
/// 3. 1D (EAN-13, Code128) ve 2D (QR, DataMatrix — URL, GS1, boşluk, -, /, _ ve Türkçe Q klavye
///    karakter dönüşümleri dahil) ham verileri temizleyip saf Barkod / OEM Kodu çıkarır.
/// 4. Canlı Donanım Test Aracı için tuş hızı (ortalama ms, maks ms, toplam ms) ve 1D/2D telemetrisi üretir.
class HardwareBarcodeService {
  static final HardwareBarcodeService _instance =
      HardwareBarcodeService._internal();
  factory HardwareBarcodeService() => _instance;
  HardwareBarcodeService._internal();

  /// Sıfır-filtreli HID klavye yakalayıcı zaman aşımı (400 ms).
  static const int defaultScannerInterKeyMs = 400;

  /// Geçerli bir barkod / OEM kodu için minimum karakter sayısı.
  static const int minBarcodeLength = 3;

  int _interKeyThresholdMs = defaultScannerInterKeyMs;

  /// Aktif karakterler arası zaman aşımı eşiği (ms).
  int get interKeyThresholdMs => _interKeyThresholdMs;

  void setInterKeyThresholdMs(int ms) {
    _interKeyThresholdMs = ms.clamp(100, 1000);
  }

  final StringBuffer _buffer = StringBuffer();
  final List<int> _intervalsMs = [];
  DateTime? _burstStartTime;
  DateTime? _lastCharTime;
  String? _activeSerialPort;

  String? get activeSerialPort => _activeSerialPort;

  final StreamController<String> _barcodeStreamController =
      StreamController<String>.broadcast();
  Stream<String> get onBarcodeScanned => _barcodeStreamController.stream;

  final StreamController<BarcodeScanDiagnostic> _diagnosticStreamController =
      StreamController<BarcodeScanDiagnostic>.broadcast();
  Stream<BarcodeScanDiagnostic> get onScanDiagnostic =>
      _diagnosticStreamController.stream;

  final StreamController<RawKeyDebugEvent> _rawKeyDebugController =
      StreamController<RawKeyDebugEvent>.broadcast();
  Stream<RawKeyDebugEvent> get onRawKeyDebug => _rawKeyDebugController.stream;

  BarcodeScanDiagnostic? _lastDiagnostic;
  BarcodeScanDiagnostic? get lastDiagnostic => _lastDiagnostic;

  /// Donanım klavye dinleyicisinin şu an Windows/OS üzerinde aktif olup olmadığını döner.
  bool get isListening => _isListening;

  final List<ScopedBarcodeHandler> _scopedHandlers = [];
  List<ScopedBarcodeHandler> get scopedHandlers =>
      List.unmodifiable(_scopedHandlers);

  /// Açık aksiyon/etiket modallarında mükerrer global popup açılmasını engeller.
  bool isGlobalModalSuppressed = false;

  /// Evrensel Barkod Modalı açıkken yeni bir barkod okutulursa doğrudan açık modalı günceller.
  void Function(String cleanCode, BarcodeScanDiagnostic? diagnostic)?
      activeQuickModalUpdater;

  bool _isListening = false;
  int _handlerSeq = 0;

  static bool get isDesktopPlatform =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  // ===========================================================================
  // 1D & 2D BARKOD / QR / DATAMATRIX TEMİZLEME VE TÜRKÇE KLAVYE DÖNÜŞÜM MOTORU
  // ===========================================================================

  /// US klavye düzeninde programlanmış HID barkod okuyucuların Türkçe-Q Windows'ta
  /// ürettiği bozuk URL / ayraç dizilerini (`httpsŞ..siteçcom.p.OEM*123`) geri çevirir.
  static String _decodeTurkishQScannerMangling(String input) {
    var s = input;

    // 1. US HID -> Türkçe Q bozulmuş URL şeması: `httpsŞ..` veya `httpŞ..`
    if (RegExp(r'^https?[Şş]\.\.', caseSensitive: false).hasMatch(s)) {
      final buffer = StringBuffer();
      for (int i = 0; i < s.length; i++) {
        final ch = s[i];
        switch (ch) {
          case 'Ş':
          case 'ş':
            buffer.write(':');
          case '.':
            buffer.write('/');
          case 'ç':
          case 'Ç':
            buffer.write('.');
          case '*':
            buffer.write('-');
          case '_':
            buffer.write('?');
          case '-':
            buffer.write('=');
          case 'ö':
          case 'Ö':
            buffer.write(',');
          default:
            buffer.write(ch);
        }
      }
      return buffer.toString();
    }

    // 2. Normal OEM / Barkod kodlarında US '-' tuşunun Türkçe-Q'da '*' basması (örn. 04E*115*561H)
    if (s.contains('*') && !s.contains('://')) {
      s = s.replaceAllMapped(
        RegExp(r'(?<=[A-Za-z0-9])\*(?=[A-Za-z0-9])'),
        (_) => '-',
      );
    }

    return s;
  }

  static String _normalizeTurkishAsciiChars(String text) {
    if (text.isEmpty) return text;
    return text
        .replaceAll('Ğ', 'G')
        .replaceAll('ğ', 'G')
        .replaceAll('Ü', 'U')
        .replaceAll('ü', 'U')
        .replaceAll('Ş', 'S')
        .replaceAll('ş', 'S')
        .replaceAll('İ', 'I')
        .replaceAll('ı', 'I')
        .replaceAll('Ö', 'O')
        .replaceAll('ö', 'O')
        .replaceAll('Ç', 'C')
        .replaceAll('ç', 'C');
  }

  /// 1D (EAN-13, Code128) ve 2D (QR, DataMatrix, URL, GS1, JSON, Türkçe klavye dönüşümlü)
  /// ham okuyucu verisini temizleyerek saf Barkod / OEM Kodu döndürür.
  static String normalizeScannedBarcode(String raw) {
    if (raw.isEmpty) return '';

    // 1. Kontrol karakterleri (GS1 FNC1 \x1D, CR, LF, TAB, BOM vb.) ve AIM öneklerini ayıkla
    var working = raw
        .replaceAll('\x1D', '|')
        .replaceAll(RegExp(r'[\x00-\x1F\x7F\u200B-\u200D\uFEFF]'), ' ')
        .trim();

    // AIM Symbology ID önekleri (örn. ]C1, ]E0, ]Q1, ]d2)
    working = working.replaceFirst(RegExp(r'^\][A-Za-z][0-9]'), '').trim();

    if (working.isEmpty) return '';

    // 2. Türkçe-Q HID klavye dönüşüm düzeltmesi
    working = _decodeTurkishQScannerMangling(working);

    // 3. JSON biçimli 2D QR yükü (örn. {"oem":"0986494660","brand":"Bosch"})
    if (working.startsWith('{') && working.endsWith('}')) {
      try {
        final decoded = jsonDecode(working);
        if (decoded is Map) {
          for (final key in const [
            'barcode',
            'oem',
            'oem_code',
            'oemCode',
            'code',
            'sku',
            'gtin',
            'part_no',
            'id',
          ]) {
            final val = decoded[key]?.toString().trim();
            if (val != null && val.isNotEmpty) {
              working = val;
              break;
            }
          }
        }
      } catch (_) {}
    }

    // 4. URL biçimli 2D QR yükü (https://..., http://..., www....)
    if (RegExp(r'^(https?://|www\.)', caseSensitive: false).hasMatch(working)) {
      final normalizedUrl =
          working.toLowerCase().startsWith('www.') ? 'https://$working' : working;
      final uri = Uri.tryParse(normalizedUrl);
      if (uri != null) {
        String? extracted;
        for (final key in const [
          'barcode',
          'oem',
          'oem_code',
          'code',
          'sku',
          'part',
          'gtin',
          'id',
          'q',
        ]) {
          final qp = uri.queryParameters[key]?.trim();
          if (qp != null && qp.isNotEmpty) {
            extracted = qp;
            break;
          }
        }
        if (extracted == null) {
          final nonEmptySegments = uri.pathSegments
              .map((s) => Uri.decodeComponent(s).trim())
              .where((s) => s.isNotEmpty)
              .toList();
          if (nonEmptySegments.isNotEmpty) {
            extracted = nonEmptySegments.last;
          }
        }
        if (extracted != null && extracted.isNotEmpty) {
          working = extracted;
        }
      }
    }

    // 5. Anahtar-Değer / Çoklu Alanlı 2D DataMatrix (örn. "OEM: 0986494660 | LOT: 12")
    if (working.contains('|') || working.contains(';')) {
      final tokens = working
          .split(RegExp(r'[|;]'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (tokens.isNotEmpty) {
        String? preferred;
        for (final t in tokens) {
          final kvMatch = RegExp(
            r'^(?:oem|barkod|barcode|sku|part|kod|code|gtin)\s*[:=]\s*(.+)$',
            caseSensitive: false,
          ).firstMatch(t);
          if (kvMatch != null) {
            preferred = kvMatch.group(1)?.trim();
            break;
          }
        }
        working = preferred ?? tokens.first;
      }
    } else {
      final singleKv = RegExp(
        r'^(?:oem|barkod|barcode|sku|part|kod|code|gtin)\s*[:=]\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(working);
      if (singleKv != null) {
        working = singleKv.group(1)!.trim();
      }
    }

    // 6. GS1 DataMatrix / GS1-128 GTIN ayıklama: (01)08690001234567... veya 010869000123456710...
    final gs1Paren = RegExp(r'^\(01\)(\d{14})').firstMatch(working);
    if (gs1Paren != null) {
      final gtin14 = gs1Paren.group(1)!;
      working = gtin14.startsWith('0') ? gtin14.substring(1) : gtin14;
    }

    // 7. Türkçe karakterleri standart ASCII karşılıklarına dönüştür ve boşluk/ayraç fazlalıklarını temizle
    working = _normalizeTurkishAsciiChars(working);
    working = working.replaceAll(RegExp(r'\s+'), '');

    // Baş ve sondaki gereksiz -, /, _, :, . karakterlerini temizle; içteki geçerli OEM tirelerini koru
    working = working.replaceAll(RegExp(r'^[-/_:.]+|[-/_:.]+$'), '');

    return working.trim();
  }

  /// Ham ve temizlenmiş veriden barkodun 1D mi yoksa 2D (QR / DataMatrix) mi olduğunu sınıflandırır.
  static ({bool is2D, String label}) classifySymbology(
    String rawPayload,
    String cleanCode,
  ) {
    final trimmedRaw = rawPayload.trim();
    final hasUrl = RegExp(
      r'(https?://|https?[Şş]\.\.|www\.)',
      caseSensitive: false,
    ).hasMatch(trimmedRaw);
    final hasStructured2D = trimmedRaw.contains('\x1D') ||
        trimmedRaw.contains('\n') ||
        trimmedRaw.contains('|') ||
        trimmedRaw.contains(';') ||
        (trimmedRaw.startsWith('{') && trimmedRaw.endsWith('}')) ||
        RegExp(r'^\(01\)\d{14}').hasMatch(trimmedRaw) ||
        trimmedRaw.startsWith(']Q') ||
        trimmedRaw.startsWith(']d');

    if (hasUrl) {
      return (is2D: true, label: '2D QR Kod (URL)');
    }
    if (hasStructured2D || trimmedRaw.length > 28) {
      return (is2D: true, label: '2D Karekod (QR / DataMatrix)');
    }
    if (RegExp(r'^\d{13}$').hasMatch(cleanCode)) {
      return (is2D: false, label: '1D Barkod (EAN-13)');
    }
    if (RegExp(r'^\d{8}$').hasMatch(cleanCode)) {
      return (is2D: false, label: '1D Barkod (EAN-8)');
    }
    if (RegExp(r'^\d{12}$').hasMatch(cleanCode)) {
      return (is2D: false, label: '1D Barkod (UPC-A)');
    }
    return (is2D: false, label: '1D Barkod (Code128 / OEM)');
  }

  /// Katalog aramalarında `-`, `/`, `_`, boşluk farklarından etkilenmemek için saf alfanümerik anahtar üretir.
  static String canonicalAlphanumericKey(String? input) {
    if (input == null || input.isEmpty) return '';
    return _normalizeTurkishAsciiChars(input)
        .replaceAll(RegExp(r'[^a-zA-Z0-9]'), '')
        .toLowerCase();
  }

  // ===========================================================================
  // DİNLEYİCİ KAYIT VE YÖNETİMİ
  // ===========================================================================

  /// Ekran bazlı özel barkod aksiyonu kaydeder; `dispose()` içinde çağrılacak silme fonksiyonu döner.
  VoidCallback registerScopedHandler({
    required String debugLabel,
    required BuildContext Function() contextGetter,
    required FutureOr<bool> Function(String barcode) onBarcode,
    bool Function()? isVisible,
  }) {
    final id = 'bch_${++_handlerSeq}_$debugLabel';
    final entry = ScopedBarcodeHandler(
      id: id,
      debugLabel: debugLabel,
      contextGetter: contextGetter,
      onBarcode: onBarcode,
      isVisible: isVisible,
    );
    _scopedHandlers.add(entry);
    return () {
      _scopedHandlers.removeWhere((h) => h.id == id);
    };
  }

  void startListening() {
    if (_isListening) return;
    _isListening = true;
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    WindowsRawPrinter.setSerialBarcodeHandler((port, payload) {
      _emitScan(
        rawPayload: payload,
        intervalsMs: const [],
        totalDurationMs: 0,
        sourceLabel: 'USB Seri ($port)',
      );
    });
  }

  Future<({bool ok, int win32Error, String errorMessage})> connectSerialPort(
    String portName, {
    int baudRate = 9600,
  }) async {
    startListening();
    final res = await WindowsRawPrinter.openSerialPort(
      portName: portName,
      baudRate: baudRate,
    );
    _activeSerialPort = res.ok ? portName.trim() : null;
    return res;
  }

  Future<void> disconnectSerialPort() async {
    _activeSerialPort = null;
    await WindowsRawPrinter.closeSerialPort();
  }

  void stopListening() {
    if (!_isListening) return;
    _isListening = false;
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    _resetBurst();
  }

  void _resetBurst() {
    _buffer.clear();
    _intervalsMs.clear();
    _burstStartTime = null;
    _lastCharTime = null;
  }

  void _emitScan({
    required String rawPayload,
    required List<int> intervalsMs,
    required int totalDurationMs,
    String sourceLabel = 'HID Klavye',
  }) {
    final cleanCode = normalizeScannedBarcode(rawPayload);
    if (cleanCode.length < minBarcodeLength) return;

    final classification = classifySymbology(rawPayload, cleanCode);
    final avgMs = intervalsMs.isEmpty
        ? 0.0
        : intervalsMs.fold<int>(0, (s, v) => s + v) / intervalsMs.length;
    final maxMs = intervalsMs.isEmpty ? 0 : intervalsMs.reduce(math.max);

    final diagnostic = BarcodeScanDiagnostic(
      rawPayload: rawPayload,
      cleanCode: cleanCode,
      is2D: classification.is2D,
      symbologyLabel: classification.label,
      sourceLabel: sourceLabel,
      avgInterKeyMs: avgMs,
      maxInterKeyMs: maxMs,
      totalDurationMs: totalDurationMs,
      charCount: rawPayload.length,
      thresholdUsedMs: _interKeyThresholdMs,
      scannedAt: DateTime.now(),
    );

    _lastDiagnostic = diagnostic;
    _diagnosticStreamController.add(diagnostic);

    HapticFeedback.mediumImpact();
    SystemSound.play(SystemSoundType.click);

    if (kDebugMode) {
      debugPrint(
        '[HardwareBarcodeService] Barkod Yakalandı ($sourceLabel): $cleanCode '
        '(${classification.label}, ort: ${avgMs.toStringAsFixed(1)}ms, maks: ${maxMs}ms)',
      );
    }

    _barcodeStreamController.add(cleanCode);
  }

  /// Manuel, simülasyon veya kamera kaynaklı barkod tetikleyici (Testler dahil).
  void triggerBarcodeScanned(
    String barcode, {
    List<int> simulatedIntervalsMs = const [12, 14, 11, 13],
  }) {
    final raw = barcode.trim();
    if (raw.length >= 3) {
      final totalMs = simulatedIntervalsMs.fold<int>(0, (s, v) => s + v);
      _emitScan(
        rawPayload: raw,
        intervalsMs: simulatedIntervalsMs,
        totalDurationMs: totalMs,
      );
    }
  }

  /// Kamera ile Barkod Okuma Arayüzü (Mobil cihazlar için; masaüstünde bilgilendirir).
  Future<String?> scanWithCamera(BuildContext context) async {
    if (isDesktopPlatform) {
      AppSnackBar.showInfo(
        context,
        'Netum 1D/2D kablosuz barkod okuyucunuz aktif — herhangi bir kutuya tıklamadan doğrudan okutabilirsiniz.',
      );
      return null;
    }

    final res = await SimpleBarcodeScanner.scanBarcode(
      context,
      scanType: ScanType.barcode,
      isShowFlashIcon: true,
    );

    if (res != null && res.isNotEmpty && res != '-1') {
      return normalizeScannedBarcode(res);
    }
    return null;
  }

  Future<void> openCameraScanner(BuildContext context) async {
    final res = await scanWithCamera(context);
    if (res != null && res.isNotEmpty) {
      triggerBarcodeScanned(res);
    }
  }

  EditableText? _findFocusedEditableText() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return null;
    if (focusContext.widget is EditableText) {
      return focusContext.widget as EditableText;
    }
    return focusContext.findAncestorWidgetOfExactType<EditableText>();
  }

  /// Verilen metin denetleyicilerinden biri (örn. Barkod / OEM kutusu) şu an klavye odağında mı?
  bool isAnyControllerFocused(Iterable<TextEditingController> controllers) {
    final editable = _findFocusedEditableText();
    if (editable == null) return false;
    return controllers.any((c) => identical(c, editable.controller));
  }

  bool _isModifierKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight ||
        key == LogicalKeyboardKey.capsLock ||
        key == LogicalKeyboardKey.numLock ||
        key == LogicalKeyboardKey.scrollLock ||
        key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight ||
        key == LogicalKeyboardKey.controlLeft ||
        key == LogicalKeyboardKey.controlRight ||
        key == LogicalKeyboardKey.metaLeft ||
        key == LogicalKeyboardKey.metaRight;
  }

  /// Windows'ta bazı HID okuyucuların (özellikle Numpad veya hızlı USB HID kombinasyonları)
  /// `event.character` alanını boş göndermesi durumunda güvenli karakter çıkarımı.
  String? _extractPrintableChar(KeyDownEvent event) {
    final char = event.character;
    if (char != null && char.isNotEmpty) {
      final code = char.codeUnitAt(0);
      if (code >= 32 || code == 29) {
        return char;
      }
      return null;
    }

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.numpad0 || key == LogicalKeyboardKey.digit0) return '0';
    if (key == LogicalKeyboardKey.numpad1 || key == LogicalKeyboardKey.digit1) return '1';
    if (key == LogicalKeyboardKey.numpad2 || key == LogicalKeyboardKey.digit2) return '2';
    if (key == LogicalKeyboardKey.numpad3 || key == LogicalKeyboardKey.digit3) return '3';
    if (key == LogicalKeyboardKey.numpad4 || key == LogicalKeyboardKey.digit4) return '4';
    if (key == LogicalKeyboardKey.numpad5 || key == LogicalKeyboardKey.digit5) return '5';
    if (key == LogicalKeyboardKey.numpad6 || key == LogicalKeyboardKey.digit6) return '6';
    if (key == LogicalKeyboardKey.numpad7 || key == LogicalKeyboardKey.digit7) return '7';
    if (key == LogicalKeyboardKey.numpad8 || key == LogicalKeyboardKey.digit8) return '8';
    if (key == LogicalKeyboardKey.numpad9 || key == LogicalKeyboardKey.digit9) return '9';
    if (key == LogicalKeyboardKey.numpadDecimal || key == LogicalKeyboardKey.period) return '.';
    if (key == LogicalKeyboardKey.numpadSubtract || key == LogicalKeyboardKey.minus) return '-';
    if (key == LogicalKeyboardKey.numpadAdd) return '+';
    if (key == LogicalKeyboardKey.numpadDivide || key == LogicalKeyboardKey.slash) return '/';
    if (key == LogicalKeyboardKey.numpadMultiply) return '*';

    // Tek ASCII karakterlik logicalKey fallback (örn. keyA..keyZ)
    final label = key.keyLabel;
    if (label.length == 1) {
      final unit = label.codeUnitAt(0);
      if (unit >= 32 && unit <= 126) {
        final isShift = HardwareKeyboard.instance.isShiftPressed;
        return isShift ? label.toUpperCase() : label.toLowerCase();
      }
    }
    return null;
  }

  void _recordRawKeyDebug({
    required KeyDownEvent event,
    required int deltaMs,
    required bool textFieldFocused,
    required String outcome,
    bool isEnterSignal = false,
  }) {
    if (!_rawKeyDebugController.hasListener) return;
    final ch = event.character ?? '';
    _rawKeyDebugController.add(
      RawKeyDebugEvent(
        keyLabel: event.logicalKey.keyLabel.isNotEmpty
            ? event.logicalKey.keyLabel
            : (event.logicalKey.debugName ?? 'key'),
        character: ch,
        charCode: ch.isNotEmpty ? ch.codeUnitAt(0) : null,
        deltaMs: deltaMs > 9999 ? 9999 : deltaMs,
        textFieldFocused: textFieldFocused,
        isEnterSignal: isEnterSignal,
        bufferLength: _buffer.length,
        outcome: outcome,
        timestamp: DateTime.now(),
      ),
    );
  }

  /// Sıfır-filtreli sonlandırıcı: Hiçbir yazı kutusu odaklı değilken 400 ms zaman aşımı
  /// içinde birikmiş en az 3 karakterli her barkodu yapay hız/jitter filtresi olmadan tetikler.
  bool _finalizeBurstIfValid({
    required DateTime now,
    required int elapsedMs,
  }) {
    final rawCandidate = _buffer.toString();
    final trimmedCandidate = rawCandidate.trim();
    final totalMs = _burstStartTime == null
        ? 0
        : now.difference(_burstStartTime!).inMilliseconds;
    final recordedIntervals = List<int>.from(_intervalsMs);

    final isValid = trimmedCandidate.length >= minBarcodeLength &&
        elapsedMs <= _interKeyThresholdMs;

    _resetBurst();

    if (isValid) {
      _emitScan(
        rawPayload: trimmedCandidate,
        intervalsMs: recordedIntervals,
        totalDurationMs: totalMs,
        sourceLabel: 'HID Klavye',
      );
      return true;
    }

    return false;
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return false;

    // 1. KORUMA: Ctrl+K Komut Paleti açıkken hiçbir tuşa dokunma!
    if (ErpCommandPaletteDialog.isOpen) {
      _resetBurst();
      return false;
    }

    // Shift, CapsLock, NumLock, Alt, Ctrl, Meta basılmaları tamponu ASLA sıfırlamaz.
    if (_isModifierKey(event.logicalKey)) {
      return false;
    }

    final now = DateTime.now();
    final elapsedMs = _lastCharTime == null
        ? 0
        : now.difference(_lastCharTime!).inMilliseconds;

    final isEnterKey = event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter ||
        event.character == '\r' ||
        event.character == '\n';

    // 2. ODAKLI METİN KUTUSU KORUMASI:
    // Ekranda bir TextField / EditableText odaklıysa sistemin kendi yazımını KESİNLİKLE
    // engelleme veya silme; onFieldSubmitted (Enter) doğrudan widget tarafından işlensin!
    final focusedEditable = _findFocusedEditableText();
    if (focusedEditable != null) {
      _resetBurst();
      _recordRawKeyDebug(
        event: event,
        deltaMs: elapsedMs,
        textFieldFocused: true,
        isEnterSignal: isEnterKey,
        outcome: isEnterKey ? 'textfield_enter' : 'textfield_pass',
      );
      return false;
    }

    final kb = HardwareKeyboard.instance;

    // 3. KISAYOL & ASCII CR/LF KONTROLÜ:
    // Yalnızca Ctrl+K (Komut Paleti) ve Meta kısayollarını hariç tut;
    // okuyucuların gönderdiği Ctrl+M (CR) ve Ctrl+J (LF) sonlandırıcılarını destekle!
    if (kb.isControlPressed) {
      if ((event.logicalKey == LogicalKeyboardKey.keyM ||
              event.logicalKey == LogicalKeyboardKey.keyJ) &&
          _buffer.isNotEmpty) {
        final accepted = _finalizeBurstIfValid(
          now: now,
          elapsedMs: elapsedMs,
        );
        _recordRawKeyDebug(
          event: event,
          deltaMs: elapsedMs,
          textFieldFocused: false,
          isEnterSignal: true,
          outcome: accepted ? 'emit_ctrl_crlf' : 'skip_ctrl_crlf',
        );
        return accepted;
      }
      _resetBurst();
      return false;
    }

    if (kb.isMetaPressed) {
      _resetBurst();
      return false;
    }

    // 4. BİTİRİCİ TUŞ (Enter / NumpadEnter / CR / LF) — SIFIR YAPAY HIZ FİLTRESİ
    if (isEnterKey) {
      final accepted = _finalizeBurstIfValid(
        now: now,
        elapsedMs: elapsedMs,
      );
      _recordRawKeyDebug(
        event: event,
        deltaMs: elapsedMs,
        textFieldFocused: false,
        isEnterSignal: true,
        outcome: accepted ? 'emit_enter' : 'skip_enter',
      );
      return accepted;
    }

    // Backspace / Escape geldiğinde tamponu sıfırla.
    if (event.logicalKey == LogicalKeyboardKey.backspace ||
        event.logicalKey == LogicalKeyboardKey.escape) {
      _resetBurst();
      return false;
    }

    // 5. SIFIR-FİLTRELİ KARAKTER TAMPONLAMA (400 ms zaman aşımı)
    final char = _extractPrintableChar(event);
    if (char != null && char.isNotEmpty) {
      if (_buffer.isEmpty || elapsedMs > _interKeyThresholdMs) {
        _buffer.clear();
        _intervalsMs.clear();
        _buffer.write(char);
        _burstStartTime = now;
      } else {
        _buffer.write(char);
        _intervalsMs.add(elapsedMs);
      }
      _lastCharTime = now;
      _recordRawKeyDebug(
        event: event,
        deltaMs: elapsedMs,
        textFieldFocused: false,
        outcome: 'buf($char)',
      );
      return false;
    }

    return false;
  }

  /// Birim testleri için klavye tuş olayını doğrudan simüle eder.
  @visibleForTesting
  bool debugHandleKeyEvent(KeyEvent event) => _handleKeyEvent(event);

  void dispose() {
    stopListening();
    _barcodeStreamController.close();
    _diagnosticStreamController.close();
    _rawKeyDebugController.close();
  }
}

/// ÖNEMLİ: Süreç ömrü boyunca (process-lifetime) tekil donanım klavye dinleyicisi.
/// Ayar değişikliklerinde ASLA dispose edilip `stopListening()` çağrılmaz!
final hardwareBarcodeServiceProvider = Provider<HardwareBarcodeService>((ref) {
  final service = HardwareBarcodeService();
  service.startListening();
  return service;
});

final hardwareBarcodeStreamProvider = StreamProvider<String>((ref) {
  final service = ref.watch(hardwareBarcodeServiceProvider);
  return service.onBarcodeScanned;
});

final barcodeScanDiagnosticStreamProvider =
    StreamProvider<BarcodeScanDiagnostic>((ref) {
  final service = ref.watch(hardwareBarcodeServiceProvider);
  return service.onScanDiagnostic;
});
