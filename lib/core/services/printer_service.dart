// lib/core/services/printer_service.dart

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'erp_pdf_fonts.dart';
import 'label_layout.dart';
import 'windows_raw_printer.dart';

enum ThermalLabelTemplate {
  roll58x40Code128('58x40_1d', '60 × 40 mm Barkod', 'Code128 / EAN-13'),
  roll58x40Qr('58x40_qr', '60 × 40 mm Küçük Etiket', '2D QR Kod'),
  box100x70Code128('100x70_1d', '100 × 70 mm Büyük Etiket', '1D Code128 Sevkiyat');

  final String storageKey;
  final String title;
  final String symbologyLabel;
  const ThermalLabelTemplate(this.storageKey, this.title, this.symbologyLabel);

  static ThermalLabelTemplate fromStorage(String? raw) {
    for (final t in ThermalLabelTemplate.values) {
      if (t.storageKey == raw) return t;
    }
    return ThermalLabelTemplate.roll58x40Qr;
  }

  /// Eski şablonun eşdeğer etiket ölçüsü + barkod tipi karşılığı
  ThermalLabelSpec get spec {
    switch (this) {
      case ThermalLabelTemplate.roll58x40Code128:
        return const ThermalLabelSpec(
          widthMm: 60,
          heightMm: 40,
          symbology: LabelSymbology.linear1D,
        );
      case ThermalLabelTemplate.roll58x40Qr:
        return const ThermalLabelSpec(
          widthMm: 60,
          heightMm: 40,
          symbology: LabelSymbology.qr2D,
        );
      case ThermalLabelTemplate.box100x70Code128:
        return const ThermalLabelSpec(
          widthMm: 100,
          heightMm: 70,
          symbology: LabelSymbology.linear1D,
        );
    }
  }
}

/// PalmX DXP-400 / 4BARCODE 4B-2074C (203 DPI, 20–118 mm rulo) etiket ölçüleri
enum ThermalLabelSize {
  s40x20('40x20', '40 × 20 mm', 40, 20, 'Küçük raf / poşet'),
  s60x40('60x40', '60 × 40 mm', 60, 40, 'Tekli poşet & kutu (2D QR)'),
  s58x40('58x40', '58 × 40 mm', 58, 40, 'Klasik parça rulosu'),
  s80x50('80x50', '80 × 50 mm', 80, 50, 'Orta boy kutu'),
  s100x70('100x70', '100 × 70 mm', 100, 70, 'Büyük koli & dış sevkiyat'),
  custom('custom', 'Özel Ölçü', 0, 0, '20–118 mm serbest giriş');

  final String storageKey;
  final String title;
  final double widthMm;
  final double heightMm;
  final String usageHint;
  const ThermalLabelSize(
    this.storageKey,
    this.title,
    this.widthMm,
    this.heightMm,
    this.usageHint,
  );

  static ThermalLabelSize fromStorage(String? raw) {
    for (final s in ThermalLabelSize.values) {
      if (s.storageKey == raw) return s;
    }
    return ThermalLabelSize.s60x40;
  }
}

/// Etiket üzerindeki barkod tipi: 1D (Code128 / EAN-13 otomatik) veya 2D (QR Karekod)
enum LabelSymbology {
  linear1D('1d', '1D Barkod', 'Code128 / EAN-13'),
  qr2D('qr', '2D Karekod', 'QR Kod');

  final String storageKey;
  final String title;
  final String detail;
  const LabelSymbology(this.storageKey, this.title, this.detail);

  static LabelSymbology fromStorage(String? raw) {
    for (final s in LabelSymbology.values) {
      if (s.storageKey == raw) return s;
    }
    return LabelSymbology.linear1D;
  }
}

/// Fiziksel etiket ölçüsü (mm) + barkod tipi. PalmX DXP-400 medya sınırlarına göre doğrulanır.
@immutable
class ThermalLabelSpec {
  /// PalmX DXP-400 desteklenen rulo genişliği (20 mm – 118 mm)
  static const double minWidthMm = 20;
  static const double maxWidthMm = 118;
  static const double minHeightMm = 15;
  static const double maxHeightMm = 250;

  /// 203 DPI = 8 nokta / mm
  static const int dotsPerMm = 8;

  final double widthMm;
  final double heightMm;
  final LabelSymbology symbology;

  const ThermalLabelSpec({
    required this.widthMm,
    required this.heightMm,
    required this.symbology,
  });

  ThermalLabelSpec clamped() => ThermalLabelSpec(
        widthMm: widthMm.clamp(minWidthMm, maxWidthMm).toDouble(),
        heightMm: heightMm.clamp(minHeightMm, maxHeightMm).toDouble(),
        symbology: symbology,
      );

  bool matches(double w, double h) =>
      (widthMm - w).abs() < 0.01 && (heightMm - h).abs() < 0.01;

  String get sizeLabel => '${_fmtMm(widthMm)} × ${_fmtMm(heightMm)} mm';

  String get displayLabel => '$sizeLabel • ${symbology.title}';

  static String _fmtMm(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  @override
  bool operator ==(Object other) =>
      other is ThermalLabelSpec &&
      matches(other.widthMm, other.heightMm) &&
      other.symbology == symbology;

  @override
  int get hashCode => Object.hash(
        widthMm.toStringAsFixed(1),
        heightMm.toStringAsFixed(1),
        symbology,
      );
}

/// Termal yazıcı bağlantı modu (Ayarlar ve etiket ekranından seçilir).
enum ThermalConnectionMode {
  /// Önce Ethernet (IP:9100), ulaşılamazsa USB (Windows Spooler -> paylaşım).
  auto('auto', 'Otomatik (Önce Ethernet, Yoksa USB)'),

  /// Yalnız USB: Windows Spooler (winspool RAW) + \\127.0.0.1\paylaşım yedeği.
  usbOnly('usb', 'Sadece USB (Windows Spooler)'),

  /// Yalnız Ethernet: IP:9100 ham TCP.
  ethernetOnly('ethernet', 'Sadece Ethernet (IP:9100)');

  const ThermalConnectionMode(this.storageKey, this.label);
  final String storageKey;
  final String label;

  String get shortLabel => switch (this) {
        ThermalConnectionMode.auto => 'Otomatik',
        ThermalConnectionMode.usbOnly => 'USB',
        ThermalConnectionMode.ethernetOnly => 'Ethernet',
      };

  static ThermalConnectionMode fromStorage(String? raw) {
    for (final m in ThermalConnectionMode.values) {
      if (m.storageKey == raw) return m;
    }
    return ThermalConnectionMode.auto;
  }
}

/// Çift Yazıcı Mimarisi (PalmX DXP-400 / 4BARCODE 4B-2074C Termal TSPL vs. A4 Belge Yazıcısı) Tercih Modeli
@immutable
class DualPrinterSettings {
  final String? thermalPrinterUrl;
  final String? thermalPrinterName;
  final String thermalShareName;
  final String thermalPrinterIp;
  final int thermalPrinterPort;
  final String? a4PrinterUrl;
  final String? a4PrinterName;
  final ThermalLabelTemplate defaultTemplate;
  final ThermalLabelSize labelSize;
  final double customWidthMm;
  final double customHeightMm;
  final LabelSymbology labelSymbology;
  final bool showPriceOnLabel;
  final ThermalConnectionMode connectionMode;

  const DualPrinterSettings({
    this.thermalPrinterUrl,
    this.thermalPrinterName,
    this.thermalShareName = PrinterService.windowsSharedPrinterName,
    this.thermalPrinterIp = PrinterService.printerIp,
    this.thermalPrinterPort = PrinterService.printerPort,
    this.a4PrinterUrl,
    this.a4PrinterName,
    this.defaultTemplate = ThermalLabelTemplate.roll58x40Qr,
    this.labelSize = ThermalLabelSize.s60x40,
    this.customWidthMm = 60,
    this.customHeightMm = 40,
    this.labelSymbology = LabelSymbology.qr2D,
    this.showPriceOnLabel = false,
    this.connectionMode = ThermalConnectionMode.auto,
  });

  bool get hasThermalPrinter =>
      (thermalPrinterUrl != null && thermalPrinterUrl!.trim().isNotEmpty) ||
      (thermalPrinterName != null && thermalPrinterName!.trim().isNotEmpty) ||
      thermalShareName.trim().isNotEmpty;

  bool get hasA4Printer =>
      (a4PrinterUrl != null && a4PrinterUrl!.trim().isNotEmpty) ||
      (a4PrinterName != null && a4PrinterName!.trim().isNotEmpty);

  String get thermalDisplayLabel {
    if (thermalPrinterName != null && thermalPrinterName!.trim().isNotEmpty) {
      return '$thermalPrinterName (\\\\127.0.0.1\\$thermalShareName)';
    }
    return 'PalmX / 4BARCODE (\\\\127.0.0.1\\$thermalShareName)';
  }

  String get a4DisplayLabel =>
      (a4PrinterName != null && a4PrinterName!.trim().isNotEmpty)
          ? a4PrinterName!
          : 'Sistem Yazıcı Seçim Penceresi (Varsayılan)';

  /// Seçili hazır veya özel mm ölçüsü + 1D/2D barkod tipinden aktif etiket spesifikasyonunu üretir.
  ThermalLabelSpec get activeLabelSpec {
    final w = labelSize == ThermalLabelSize.custom
        ? customWidthMm
        : labelSize.widthMm;
    final h = labelSize == ThermalLabelSize.custom
        ? customHeightMm
        : labelSize.heightMm;
    return ThermalLabelSpec(
      widthMm: w,
      heightMm: h,
      symbology: labelSymbology,
    ).clamped();
  }

  DualPrinterSettings copyWith({
    String? thermalPrinterUrl,
    String? thermalPrinterName,
    String? thermalShareName,
    String? thermalPrinterIp,
    int? thermalPrinterPort,
    bool clearThermal = false,
    String? a4PrinterUrl,
    String? a4PrinterName,
    bool clearA4 = false,
    ThermalLabelTemplate? defaultTemplate,
    ThermalLabelSize? labelSize,
    double? customWidthMm,
    double? customHeightMm,
    LabelSymbology? labelSymbology,
    bool? showPriceOnLabel,
    ThermalConnectionMode? connectionMode,
  }) {
    return DualPrinterSettings(
      thermalPrinterUrl:
          clearThermal ? null : (thermalPrinterUrl ?? this.thermalPrinterUrl),
      thermalPrinterName:
          clearThermal ? null : (thermalPrinterName ?? this.thermalPrinterName),
      thermalShareName: thermalShareName ?? this.thermalShareName,
      thermalPrinterIp: thermalPrinterIp ?? this.thermalPrinterIp,
      thermalPrinterPort: thermalPrinterPort ?? this.thermalPrinterPort,
      a4PrinterUrl: clearA4 ? null : (a4PrinterUrl ?? this.a4PrinterUrl),
      a4PrinterName: clearA4 ? null : (a4PrinterName ?? this.a4PrinterName),
      defaultTemplate: defaultTemplate ?? this.defaultTemplate,
      labelSize: labelSize ?? this.labelSize,
      customWidthMm: customWidthMm ?? this.customWidthMm,
      customHeightMm: customHeightMm ?? this.customHeightMm,
      labelSymbology: labelSymbology ?? this.labelSymbology,
      showPriceOnLabel: showPriceOnLabel ?? this.showPriceOnLabel,
      connectionMode: connectionMode ?? this.connectionMode,
    );
  }
}

class DualPrinterSettingsNotifier extends Notifier<DualPrinterSettings> {
  static const _kThermalUrl = 'pref_default_thermal_printer_url';
  static const _kThermalName = 'pref_default_thermal_printer_name';
  static const _kThermalShareName = 'pref_thermal_share_name';
  static const _kThermalIp = 'pref_thermal_printer_ip';
  static const _kThermalPort = 'pref_thermal_printer_port';
  static const _kA4Url = 'pref_default_a4_printer_url';
  static const _kA4Name = 'pref_default_a4_printer_name';
  static const _kTemplate = 'pref_default_thermal_template';
  static const _kLabelSize = 'pref_thermal_label_size';
  static const _kCustomWidthMm = 'pref_thermal_custom_width_mm';
  static const _kCustomHeightMm = 'pref_thermal_custom_height_mm';
  static const _kSymbology = 'pref_thermal_label_symbology';
  static const _kShowPrice = 'pref_thermal_label_show_price';
  static const _kConnectionMode = 'pref_thermal_connection_mode';

  @override
  DualPrinterSettings build() {
    _loadFromPrefs();
    return const DualPrinterSettings();
  }

  Future<void> _loadFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted) return;
    final rawTemplate = prefs.getString(_kTemplate);
    final legacyTpl = rawTemplate != null
        ? ThermalLabelTemplate.fromStorage(rawTemplate)
        : ThermalLabelTemplate.roll58x40Qr;

    final rawSize = prefs.getString(_kLabelSize);
    final rawSymbology = prefs.getString(_kSymbology);

    final resolvedSize = rawSize != null
        ? ThermalLabelSize.fromStorage(rawSize)
        : (legacyTpl == ThermalLabelTemplate.box100x70Code128
            ? ThermalLabelSize.s100x70
            : ThermalLabelSize.s60x40);

    final resolvedSymbology = rawSymbology != null
        ? LabelSymbology.fromStorage(rawSymbology)
        : (legacyTpl == ThermalLabelTemplate.roll58x40Code128 ||
                legacyTpl == ThermalLabelTemplate.box100x70Code128
            ? LabelSymbology.linear1D
            : LabelSymbology.qr2D);

    final customW = (prefs.getDouble(_kCustomWidthMm) ?? 60.0)
        .clamp(ThermalLabelSpec.minWidthMm, ThermalLabelSpec.maxWidthMm)
        .toDouble();
    final customH = (prefs.getDouble(_kCustomHeightMm) ?? 40.0)
        .clamp(ThermalLabelSpec.minHeightMm, ThermalLabelSpec.maxHeightMm)
        .toDouble();

    final savedShare = prefs.getString(_kThermalShareName)?.trim();
    final savedIp = prefs.getString(_kThermalIp)?.trim();
    final savedPort = prefs.getInt(_kThermalPort) ?? PrinterService.printerPort;

    var loaded = DualPrinterSettings(
      thermalPrinterUrl: prefs.getString(_kThermalUrl),
      thermalPrinterName: prefs.getString(_kThermalName),
      thermalShareName: (savedShare != null && savedShare.isNotEmpty)
          ? savedShare
          : PrinterService.windowsSharedPrinterName,
      thermalPrinterIp: (savedIp != null && savedIp.isNotEmpty)
          ? savedIp
          : PrinterService.printerIp,
      thermalPrinterPort: savedPort.clamp(1, 65535),
      a4PrinterUrl: prefs.getString(_kA4Url),
      a4PrinterName: prefs.getString(_kA4Name),
      defaultTemplate: legacyTpl,
      labelSize: resolvedSize,
      customWidthMm: customW,
      customHeightMm: customH,
      labelSymbology: resolvedSymbology,
      showPriceOnLabel: prefs.getBool(_kShowPrice) ?? false,
      connectionMode: ThermalConnectionMode.fromStorage(
        prefs.getString(_kConnectionMode),
      ),
    );
    PrinterService.activeConnectionMode = loaded.connectionMode;

    // Henüz termal yazıcı adı kayıtlı değilse ve sistemde PalmX DXP-400 / 4BARCODE vb. bağlıysa otomatik algıla!
    if (loaded.thermalPrinterName == null ||
        loaded.thermalPrinterName!.trim().isEmpty) {
      final printers = await PrinterService.listSystemPrinters();
      if (!ref.mounted) return;
      final autoThermal = PrinterService.detectThermalPrinter(printers);
      if (autoThermal != null) {
        await prefs.setString(_kThermalUrl, autoThermal.url);
        await prefs.setString(_kThermalName, autoThermal.name);
        if (!ref.mounted) return;
        loaded = loaded.copyWith(
          thermalPrinterUrl: autoThermal.url,
          thermalPrinterName: autoThermal.name,
        );
      }
    }

    if (!ref.mounted) return;
    state = loaded;
  }

  Future<void> setThermalConnection({
    String? shareName,
    String? ip,
    int? port,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final nextShare = (shareName != null && shareName.trim().isNotEmpty)
        ? shareName.trim()
        : state.thermalShareName;
    final nextIp = (ip != null && ip.trim().isNotEmpty)
        ? ip.trim()
        : state.thermalPrinterIp;
    final nextPort = (port ?? state.thermalPrinterPort).clamp(1, 65535);

    await prefs.setString(_kThermalShareName, nextShare);
    await prefs.setString(_kThermalIp, nextIp);
    await prefs.setInt(_kThermalPort, nextPort);
    state = state.copyWith(
      thermalShareName: nextShare,
      thermalPrinterIp: nextIp,
      thermalPrinterPort: nextPort,
    );
  }

  Future<void> setConnectionMode(ThermalConnectionMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kConnectionMode, mode.storageKey);
    PrinterService.activeConnectionMode = mode;
    state = state.copyWith(connectionMode: mode);
  }

  Future<void> setThermalPrinter(Printer? printer) async {
    final prefs = await SharedPreferences.getInstance();
    if (printer == null) {
      await prefs.remove(_kThermalUrl);
      await prefs.remove(_kThermalName);
      state = state.copyWith(clearThermal: true);
    } else {
      await prefs.setString(_kThermalUrl, printer.url);
      await prefs.setString(_kThermalName, printer.name);
      state = state.copyWith(
        thermalPrinterUrl: printer.url,
        thermalPrinterName: printer.name,
      );
    }
  }

  Future<void> setA4Printer(Printer? printer) async {
    final prefs = await SharedPreferences.getInstance();
    if (printer == null) {
      await prefs.remove(_kA4Url);
      await prefs.remove(_kA4Name);
      state = state.copyWith(clearA4: true);
    } else {
      await prefs.setString(_kA4Url, printer.url);
      await prefs.setString(_kA4Name, printer.name);
      state = state.copyWith(
        a4PrinterUrl: printer.url,
        a4PrinterName: printer.name,
      );
    }
  }

  ThermalLabelTemplate _deriveLegacyTemplate(
    ThermalLabelSize size,
    LabelSymbology symbology,
  ) {
    if (size == ThermalLabelSize.s100x70 &&
        symbology == LabelSymbology.linear1D) {
      return ThermalLabelTemplate.box100x70Code128;
    }
    if (symbology == LabelSymbology.qr2D) {
      return ThermalLabelTemplate.roll58x40Qr;
    }
    return ThermalLabelTemplate.roll58x40Code128;
  }

  Future<void> setLabelSize(ThermalLabelSize size) async {
    final prefs = await SharedPreferences.getInstance();
    final derivedTpl = _deriveLegacyTemplate(size, state.labelSymbology);
    await prefs.setString(_kLabelSize, size.storageKey);
    await prefs.setString(_kTemplate, derivedTpl.storageKey);
    state = state.copyWith(labelSize: size, defaultTemplate: derivedTpl);
  }

  Future<void> setCustomDimensions({
    required double widthMm,
    required double heightMm,
  }) async {
    final clampedW = widthMm
        .clamp(ThermalLabelSpec.minWidthMm, ThermalLabelSpec.maxWidthMm)
        .toDouble();
    final clampedH = heightMm
        .clamp(ThermalLabelSpec.minHeightMm, ThermalLabelSpec.maxHeightMm)
        .toDouble();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kCustomWidthMm, clampedW);
    await prefs.setDouble(_kCustomHeightMm, clampedH);
    await prefs.setString(_kLabelSize, ThermalLabelSize.custom.storageKey);
    state = state.copyWith(
      labelSize: ThermalLabelSize.custom,
      customWidthMm: clampedW,
      customHeightMm: clampedH,
    );
  }

  Future<void> setLabelSymbology(LabelSymbology symbology) async {
    final prefs = await SharedPreferences.getInstance();
    final derivedTpl = _deriveLegacyTemplate(state.labelSize, symbology);
    await prefs.setString(_kSymbology, symbology.storageKey);
    await prefs.setString(_kTemplate, derivedTpl.storageKey);
    state = state.copyWith(
      labelSymbology: symbology,
      defaultTemplate: derivedTpl,
    );
  }

  Future<void> setDefaultTemplate(ThermalLabelTemplate template) async {
    final prefs = await SharedPreferences.getInstance();
    final nextSize = template == ThermalLabelTemplate.box100x70Code128
        ? ThermalLabelSize.s100x70
        : ThermalLabelSize.s60x40;
    final nextSymbology = template == ThermalLabelTemplate.roll58x40Qr
        ? LabelSymbology.qr2D
        : LabelSymbology.linear1D;
    await prefs.setString(_kTemplate, template.storageKey);
    await prefs.setString(_kLabelSize, nextSize.storageKey);
    await prefs.setString(_kSymbology, nextSymbology.storageKey);
    state = state.copyWith(
      defaultTemplate: template,
      labelSize: nextSize,
      labelSymbology: nextSymbology,
    );
  }

  Future<void> setShowPriceOnLabel(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kShowPrice, value);
    state = state.copyWith(showPriceOnLabel: value);
  }
}

final dualPrinterSettingsProvider =
    NotifierProvider<DualPrinterSettingsNotifier, DualPrinterSettings>(
  DualPrinterSettingsNotifier.new,
);

/// Sistemdeki kurulu Windows / OS yazıcılarını listeleyen sağlayıcı
final availableSystemPrintersProvider =
    FutureProvider<List<Printer>>((ref) async {
  return PrinterService.listSystemPrinters();
});

class _CachedPdfFonts {
  final pw.Font regular;
  final pw.Font bold;
  final bool supportsTurkishUnicode;
  const _CachedPdfFonts(
    this.regular,
    this.bold, {
    required this.supportsTurkishUnicode,
  });
}

/// Termal TSPL yazdırma işleminin 3 katmanlı detaylı tanılama raporu.
@immutable
class ThermalPrintReport {
  final bool success;
  final String transportUsed;
  final String target;
  final int bytesSent;
  final List<String> attemptLogs;
  final DateTime timestamp;

  const ThermalPrintReport({
    required this.success,
    required this.transportUsed,
    required this.target,
    required this.bytesSent,
    required this.attemptLogs,
    required this.timestamp,
  });

  String get userMessage => success
      ? '$transportUsed ($target, $bytesSent byte)'
      : (attemptLogs.isNotEmpty
          ? attemptLogs.join(' | ')
          : 'Termal yazıcıya ulaşılamadı.');
}

/// On-Par & Toros Çift Yazıcı Motoru ve PalmX DXP-400 / 4BARCODE 4B-2074C (203 DPI, Ham TSPL) Termal Etiket Servisi
class PrinterService {
  static const String printerIp = '192.168.1.100';
  static const int printerPort = 9100;
  static const String windowsSharedPrinterName = 'PalmX';

  static _CachedPdfFonts? _cachedFonts;
  static ThermalPrintReport? _lastPrintReport;

  /// Etkin bağlantı modu (DualPrinterSettingsNotifier yükleyince/değişince günceller).
  static ThermalConnectionMode activeConnectionMode = ThermalConnectionMode.auto;

  /// Her baskı sonucunda yayınlanır (durum rozeti + ses için).
  static final ValueNotifier<ThermalPrintReport?> printReportNotifier =
      ValueNotifier<ThermalPrintReport?>(null);

  static void _publishReport(ThermalPrintReport report) {
    _lastPrintReport = report;
    printReportNotifier.value = report;
  }

  /// En son gerçekleştirilen TSPL termal baskı denemesinin 3 katmanlı detaylı raporu.
  static ThermalPrintReport? get lastPrintReport => _lastPrintReport;

  /// Otomatik Termal Etiket Yazıcı Algılama Anahtar Kelimeleri (Öncelik sırasıyla)
  static const List<String> thermalPrinterKeywords = [
    'palmx',
    'dxp-400',
    'dxp400',
    'dxp',
    '4barcode',
    '4b-',
    '2074',
    'xprinter',
    'xp-',
    'argox',
    'zebra',
    'zd220',
    'zd420',
    'tsc',
    'godex',
    'gprinter',
    'bixolon',
    'hprt',
    'tspl',
    'zpl',
    'barcode',
    'label',
    'etiket',
  ];

  static String clearTurkishChars(String text) {
    if (text.isEmpty) return text;
    return text
        .replaceAll('Ü', 'U')
        .replaceAll('ü', 'u')
        .replaceAll('Ğ', 'G')
        .replaceAll('ğ', 'g')
        .replaceAll('Ş', 'S')
        .replaceAll('ş', 's')
        .replaceAll('İ', 'I')
        .replaceAll('ı', 'i')
        .replaceAll('Ö', 'O')
        .replaceAll('ö', 'o')
        .replaceAll('Ç', 'C')
        .replaceAll('ç', 'c')
        .replaceAll('₺', 'TL ');
  }

  /// Windows'ta çevrimdışı (0ms) Türkçe karakter ve ₺ simgesi destekli sistem fontlarını yükler.
  static Future<_CachedPdfFonts> _getLabelFonts() async {
    if (_cachedFonts != null) return _cachedFonts!;

    // 1. Uygulamaya paketlenmiş Roboto (assets/fonts): çevrimdışı, tüm Türkçe glifler + ₺
    try {
      final bundled = await ErpPdfFonts.load();
      _cachedFonts = _CachedPdfFonts(
        bundled.regular,
        bundled.bold,
        supportsTurkishUnicode: true,
      );
      return _cachedFonts!;
    } catch (e) {
      debugPrint('[PrinterService] Paket fontu yüklenemedi, sistem fontu denenecek: $e');
    }

    if (!kIsWeb && Platform.isWindows) {
      final winDir = Platform.environment['WINDIR'] ?? r'C:\Windows';
      final candidates = [
        ('$winDir\\Fonts\\segoeui.ttf', '$winDir\\Fonts\\segoeuib.ttf'),
        ('$winDir\\Fonts\\arial.ttf', '$winDir\\Fonts\\arialbd.ttf'),
        ('$winDir\\Fonts\\tahoma.ttf', '$winDir\\Fonts\\tahomabd.ttf'),
      ];
      for (final pair in candidates) {
        try {
          final regFile = File(pair.$1);
          final boldFile = File(pair.$2);
          if (regFile.existsSync() && boldFile.existsSync()) {
            final regBytes = await regFile.readAsBytes();
            final boldBytes = await boldFile.readAsBytes();
            _cachedFonts = _CachedPdfFonts(
              pw.Font.ttf(regBytes.buffer.asByteData()),
              pw.Font.ttf(boldBytes.buffer.asByteData()),
              supportsTurkishUnicode: true,
            );
            return _cachedFonts!;
          }
        } catch (_) {}
      }
    }

    try {
      final reg = await PdfGoogleFonts.robotoRegular();
      final bold = await PdfGoogleFonts.robotoBold();
      _cachedFonts = _CachedPdfFonts(reg, bold, supportsTurkishUnicode: true);
      return _cachedFonts!;
    } catch (_) {
      _cachedFonts = _CachedPdfFonts(
        pw.Font.helvetica(),
        pw.Font.helveticaBold(),
        supportsTurkishUnicode: false,
      );
      return _cachedFonts!;
    }
  }

  static String _safePdfText(String text, bool supportsUnicode) {
    return supportsUnicode ? text : clearTurkishChars(text);
  }

  /// 13 haneli geçerli EAN-13 kontrol basamağını doğrular; geçerliyse EAN-13, değilse Code128 seçer.
  static bool isValidEan13(String code) {
    final trimmed = code.trim();
    if (!RegExp(r'^\d{13}$').hasMatch(trimmed)) return false;
    int sum = 0;
    for (int i = 0; i < 12; i++) {
      final digit = int.parse(trimmed[i]);
      sum += (i.isEven) ? digit : digit * 3;
    }
    final checkDigit = (10 - (sum % 10)) % 10;
    return checkDigit == int.parse(trimmed[12]);
  }

  static pw.Barcode resolve1DBarcode(String code) {
    if (isValidEan13(code)) {
      return pw.Barcode.ean13();
    }
    return pw.Barcode.code128();
  }

  /// Native Windows `EnumPrintersW` üzerinden ayrıntılı yazıcı listesi döner (USB port, paylaşım adı, çevrimdışı durumu dahil).
  static Future<List<WindowsPrinterInfo>> listWindowsPrinters() {
    return WindowsRawPrinter.listPrinters();
  }

  /// Sistemdeki kurulu Windows / OS yazıcılarını güvenle listeler.
  /// Windows'ta önce native Win32 `EnumPrintersW` kullanır (hızlı, PowerShell'siz, paylaşım ve port bilgili).
  static Future<List<Printer>> listSystemPrinters() async {
    if (WindowsRawPrinter.isSupportedPlatform) {
      final nativePrinters = await WindowsRawPrinter.listPrinters();
      if (nativePrinters.isNotEmpty) {
        return nativePrinters
            .map(
              (wp) => Printer(
                url: wp.name,
                name: wp.name,
                model: wp.driverName,
                location: wp.portName,
                comment: wp.shareName,
                isDefault: wp.isDefault,
                isAvailable: wp.isAvailable,
              ),
            )
            .toList();
      }
    }

    try {
      final info = await Printing.info();
      if (!info.canListPrinters) return const [];
      final printers = await Printing.listPrinters();
      return printers.where((p) => p.name.trim().isNotEmpty).toList();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PrinterService] Yazıcı listesi alınamadı: $e');
      }
      return const [];
    }
  }

  static bool isThermalPrinterName(String name) {
    final lower = name.toLowerCase();
    return thermalPrinterKeywords.any((kw) => lower.contains(kw));
  }

  /// Sistemde PalmX DXP-400 / 4BARCODE / Xprinter / Argox / Zebra vb. termal yazıcıyı öncelik sırasıyla bulur.
  static Printer? detectThermalPrinter(List<Printer> printers) {
    // 1. Önce erişilebilir olanlarda anahtar kelime önceliğine göre ara (PalmX DXP-400 en üstte)
    for (final kw in thermalPrinterKeywords) {
      for (final p in printers) {
        if (p.isAvailable && p.name.toLowerCase().contains(kw)) {
          return p;
        }
      }
    }
    // 2. Çevrimdışı/beklemede görünen sürücülerde ara
    for (final kw in thermalPrinterKeywords) {
      for (final p in printers) {
        if (p.name.toLowerCase().contains(kw)) {
          return p;
        }
      }
    }
    return null;
  }

  static Printer? matchSavedPrinter(
    List<Printer> printers, {
    String? url,
    String? name,
  }) {
    if (url != null && url.trim().isNotEmpty) {
      for (final p in printers) {
        if (p.url.toLowerCase() == url.trim().toLowerCase()) return p;
      }
    }
    if (name != null && name.trim().isNotEmpty) {
      for (final p in printers) {
        if (p.name.toLowerCase() == name.trim().toLowerCase()) return p;
      }
    }
    return null;
  }

  static PdfPageFormat pageFormatForSpec(ThermalLabelSpec rawSpec) {
    final spec = rawSpec.clamped();
    final minDim = math.min(spec.widthMm, spec.heightMm);
    final marginMm = minDim <= 24
        ? 1.2
        : (minDim <= 42 ? 2.0 : 3.0);
    return PdfPageFormat(
      spec.widthMm * PdfPageFormat.mm,
      spec.heightMm * PdfPageFormat.mm,
      marginAll: marginMm * PdfPageFormat.mm,
    );
  }

  static PdfPageFormat pageFormatForTemplate(ThermalLabelTemplate template) {
    return pageFormatForSpec(template.spec);
  }

  /// PalmX DXP-400 (203 DPI, 8 dot/mm) için keskin siyah-beyaz vektörel rulo PDF etiketi üretir.
  /// Tüm boyutları (40x20, 58x40, 80x50, 100x70 ve özel 20-118 mm) ve 1D / 2D barkod tiplerini destekler.
  static Future<Uint8List> generateThermalLabelPdf({
    ThermalLabelTemplate? template,
    ThermalLabelSpec? spec,
    required String partName,
    required String oemCode,
    required String barcodeData,
    String brand = '',
    String compatibleVehicles = 'Genel',
    String? location,
    double? sellPrice,
    bool showPrice = true,
    int quantity = 1,
  }) async {
    final resolvedSpec =
        (spec ?? template?.spec ?? ThermalLabelTemplate.roll58x40Code128.spec)
            .clamped();
    final fonts = await _getLabelFonts();
    final u = fonts.supportsTurkishUnicode;
    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(
        base: fonts.regular,
        bold: fonts.bold,
        italic: fonts.regular,
        boldItalic: fonts.bold,
      ),
    );

    final pageFormat = pageFormatForSpec(resolvedSpec);
    final cleanCode = barcodeData.trim().isNotEmpty
        ? _safePdfText(barcodeData.trim(), false)
        : 'ONPAR-0';

    final priceStr = (showPrice && sellPrice != null && sellPrice > 0)
        ? _safePdfText(
            NumberFormat.currency(
              locale: 'tr_TR',
              symbol: u ? '₺' : 'TL ',
              decimalDigits: 2,
            ).format(sellPrice),
            u,
          )
        : null;

    final safeName = _safePdfText(partName, u);
    final safeOem = _safePdfText(oemCode.isNotEmpty ? oemCode : '-', u);
    final safeBrand = _safePdfText(brand, u);
    final safeVehicles = _safePdfText(
      compatibleVehicles.isNotEmpty ? compatibleVehicles : 'Genel',
      u,
    );
    final safeLoc = (location != null && location.trim().isNotEmpty)
        ? _safePdfText(location.trim(), u)
        : null;

    final copies = quantity < 1 ? 1 : quantity;

    // 100×70 1D ve 60×40 / 58×40 QR: TSPL ile birebir aynı dot yerleşimi (çok satırlı Araç sarma)
    final layout = labelLayoutForSpec(
      resolvedSpec,
      partName: safeName,
      oemCode: safeOem,
      brand: safeBrand,
      compatibleVehicles: safeVehicles,
      barcodeData: cleanCode,
      location: safeLoc,
      priceText: priceStr,
    );
    if (layout != null) {
      for (int i = 0; i < copies; i++) {
        pdf.addPage(
          pw.Page(
            pageFormat: PdfPageFormat(
              resolvedSpec.widthMm * PdfPageFormat.mm,
              resolvedSpec.heightMm * PdfPageFormat.mm,
              marginAll: 0,
            ),
            build: (_) => _buildDotLayoutPage(layout, fonts),
          ),
        );
      }
      return pdf.save();
    }

    for (int i = 0; i < copies; i++) {
      pdf.addPage(
        pw.Page(
          pageFormat: pageFormat,
          build: (_) => resolvedSpec.symbology == LabelSymbology.qr2D
              ? _buildAdaptive2DQrPage(
                  spec: resolvedSpec,
                  fonts: fonts,
                  partName: safeName,
                  oemCode: safeOem,
                  brand: safeBrand,
                  compatibleVehicles: safeVehicles,
                  location: safeLoc,
                  priceText: priceStr,
                  qrData: cleanCode,
                )
              : _buildAdaptive1DBarcodePage(
                  spec: resolvedSpec,
                  fonts: fonts,
                  partName: safeName,
                  oemCode: safeOem,
                  brand: safeBrand,
                  compatibleVehicles: safeVehicles,
                  location: safeLoc,
                  priceText: priceStr,
                  barcodeData: cleanCode,
                ),
        ),
      );
    }

    return pdf.save();
  }

  /// 100×70 1D ve 60×40 / 58×40 QR için ortak dot yerleşimi; diğer ölçülerde `null`.
  static LabelLayout? labelLayoutForSpec(
    ThermalLabelSpec rawSpec, {
    required String partName,
    required String oemCode,
    required String brand,
    required String compatibleVehicles,
    required String barcodeData,
    String? location,
    String? priceText,
  }) {
    final s = rawSpec.clamped();
    if (s.matches(100, 70) && s.symbology == LabelSymbology.linear1D) {
      return buildLargeLabelLayout(
        partName: partName,
        brand: brand,
        vehicles: compatibleVehicles,
        oem: oemCode,
        barcodeData: barcodeData,
        location: location,
        priceText: priceText,
        dateText: _formatPrintDate(),
      );
    }
    if ((s.matches(60, 40) || s.matches(58, 40)) &&
        s.symbology == LabelSymbology.qr2D) {
      return buildSmallLabelLayout(
        partName: partName,
        brand: brand,
        vehicles: compatibleVehicles,
        oem: oemCode,
        qrData: barcodeData,
        location: location,
        priceText: priceText,
        dateText: _formatPrintDate(),
        widthMm: s.widthMm.round(),
        heightMm: s.heightMm.round(),
      );
    }
    return null;
  }

  /// Dot yerleşimini 203 DPI PDF sayfasına (Motor B / GDI) birebir aktarır.
  static pw.Widget _buildDotLayoutPage(LabelLayout layout, _CachedPdfFonts fonts) {
    const dot = PdfPageFormat.mm / 8; // 1 dot = 0.125 mm
    final c = layout.code;
    return pw.Stack(
      children: [
        for (final l in layout.lines)
          pw.Positioned(
            left: l.x * dot,
            top: l.y * dot,
            child: pw.Text(
              l.text,
              maxLines: 1,
              style: pw.TextStyle(
                font: l.bold || l.font.id == '3' ? fonts.bold : fonts.regular,
                fontSize: l.height * dot * 0.92,
              ),
            ),
          ),
        pw.Positioned(
          left: c.x * dot,
          top: c.y * dot,
          child: c.isQr
              ? pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: c.data,
                  width: c.qrSize * dot,
                  height: c.qrSize * dot,
                  drawText: false,
                  color: PdfColors.black,
                )
              : pw.BarcodeWidget(
                  barcode: resolve1DBarcode(c.data),
                  data: c.data,
                  width: (layout.widthDots - 2 * c.x) * dot,
                  height: (c.height + 26) * dot,
                  drawText: true,
                  color: PdfColors.black,
                  textStyle: pw.TextStyle(font: fonts.bold, fontSize: 18 * dot),
                ),
        ),
      ],
    );
  }

  /// 203 DPI keskinliğinde ölçeklenen 1D (Code128 / EAN-13) etiket düzeni (20–118 mm uyumlu)
  static pw.Widget _buildAdaptive1DBarcodePage({
    required ThermalLabelSpec spec,
    required _CachedPdfFonts fonts,
    required String partName,
    required String oemCode,
    required String brand,
    required String compatibleVehicles,
    required String? location,
    required String? priceText,
    required String barcodeData,
  }) {
    final hMm = spec.heightMm;
    final wMm = spec.widthMm;

    // Kompakt (örn. 40x20 mm) Etiket Modu
    if (hMm <= 26) {
      final barHeightPt =
          (hMm * 0.42 * PdfPageFormat.mm).clamp(18.0, 28.0);
      return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Text(
                  partName,
                  maxLines: 1,
                  overflow: pw.TextOverflow.clip,
                  style: pw.TextStyle(font: fonts.bold, fontSize: 6.2),
                ),
              ),
              if (priceText != null) ...[
                pw.SizedBox(width: 3),
                pw.Text(
                  priceText,
                  style: pw.TextStyle(font: fonts.bold, fontSize: 6.2),
                ),
              ],
            ],
          ),
          pw.Text(
            'OEM: $oemCode${location != null ? " • $location" : ""}',
            maxLines: 1,
            overflow: pw.TextOverflow.clip,
            style: pw.TextStyle(font: fonts.bold, fontSize: 5.5),
          ),
          pw.SizedBox(
            height: barHeightPt,
            width: double.infinity,
            child: pw.BarcodeWidget(
              barcode: resolve1DBarcode(barcodeData),
              data: barcodeData,
              color: PdfColors.black,
              drawText: true,
              textStyle: pw.TextStyle(font: fonts.bold, fontSize: 5.2),
              textPadding: 0.8,
            ),
          ),
        ],
      );
    }

    // Büyük Kutu / Koli Modu (örn. 80x50 mm, 100x70 mm ve üzeri)
    final isLarge = hMm >= 48 && wMm >= 72;
    final scale = (math.min(wMm / 58.0, hMm / 40.0)).clamp(0.85, 1.65);

    final metaRight = [
      if (brand.isNotEmpty &&
          brand != 'Belirtilmemis' &&
          brand != 'Belirtilmemiş')
        brand,
      ?location,
    ].join(' • ');

    final barHeightPt =
        (hMm * 0.34 * PdfPageFormat.mm).clamp(32.0, 64.0);

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Expanded(
              child: pw.Text(
                isLarge ? 'ON-PAR OTOMOTIV YEDEK PARCA' : 'ON-PAR OTOMOTIV',
                maxLines: 1,
                overflow: pw.TextOverflow.clip,
                style: pw.TextStyle(
                  font: fonts.bold,
                  fontSize: 7.4 * scale,
                  letterSpacing: 0.5,
                ),
              ),
            ),
            if (priceText != null)
              pw.Container(
                padding: pw.EdgeInsets.symmetric(
                  horizontal: 3.5 * scale,
                  vertical: 1.0 * scale,
                ),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black, width: 0.85),
                  borderRadius: pw.BorderRadius.circular(2),
                ),
                child: pw.Text(
                  priceText,
                  style: pw.TextStyle(
                    font: fonts.bold,
                    fontSize: 7.4 * scale,
                  ),
                ),
              ),
          ],
        ),
        pw.Divider(height: 3 * scale, thickness: 0.75, color: PdfColors.black),
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              partName,
              maxLines: 2,
              overflow: pw.TextOverflow.clip,
              style: pw.TextStyle(
                font: fonts.bold,
                fontSize: 8.0 * scale,
                height: 1.12,
              ),
            ),
            pw.SizedBox(height: 1.8 * scale),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Text(
                    'OEM: $oemCode',
                    maxLines: 1,
                    overflow: pw.TextOverflow.clip,
                    style: pw.TextStyle(
                      font: fonts.bold,
                      fontSize: 6.8 * scale,
                    ),
                  ),
                ),
                if (metaRight.isNotEmpty)
                  pw.Text(
                    metaRight,
                    maxLines: 1,
                    style: pw.TextStyle(
                      font: fonts.bold,
                      fontSize: 6.2 * scale,
                    ),
                  ),
              ],
            ),
            if (isLarge) ...[
              pw.SizedBox(height: 1.5 * scale),
              pw.Text(
                'Uyumlu: $compatibleVehicles',
                maxLines: 1,
                overflow: pw.TextOverflow.clip,
                style: pw.TextStyle(
                  font: fonts.regular,
                  fontSize: 5.8 * scale,
                ),
              ),
            ],
          ],
        ),
        pw.SizedBox(height: 1.5 * scale),
        pw.SizedBox(
          height: barHeightPt,
          width: double.infinity,
          child: pw.BarcodeWidget(
            barcode: resolve1DBarcode(barcodeData),
            data: barcodeData,
            color: PdfColors.black,
            drawText: true,
            textStyle: pw.TextStyle(
              font: fonts.bold,
              fontSize: (6.4 * scale).clamp(6.0, 10.0),
            ),
            textPadding: 1.5,
          ),
        ),
      ],
    );
  }

  /// 203 DPI keskinliğinde ölçeklenen 2D Karekod (QR) etiket düzeni (20–118 mm uyumlu)
  static pw.Widget _buildAdaptive2DQrPage({
    required ThermalLabelSpec spec,
    required _CachedPdfFonts fonts,
    required String partName,
    required String oemCode,
    required String brand,
    required String compatibleVehicles,
    required String? location,
    required String? priceText,
    required String qrData,
  }) {
    final hMm = spec.heightMm;
    final wMm = spec.widthMm;

    // Kompakt (örn. 40x20 mm) yan yana QR düzeni
    if (hMm <= 26) {
      final qrPt = ((hMm - 3.0) * PdfPageFormat.mm).clamp(28.0, 48.0);
      return pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
              children: [
                pw.Text(
                  partName,
                  maxLines: 2,
                  overflow: pw.TextOverflow.clip,
                  style: pw.TextStyle(
                    font: fonts.bold,
                    fontSize: 6.0,
                    height: 1.1,
                  ),
                ),
                pw.Text(
                  'OEM: $oemCode',
                  maxLines: 1,
                  overflow: pw.TextOverflow.clip,
                  style: pw.TextStyle(font: fonts.bold, fontSize: 5.5),
                ),
                if (priceText != null)
                  pw.Text(
                    priceText,
                    maxLines: 1,
                    style: pw.TextStyle(font: fonts.bold, fontSize: 6.0),
                  ),
              ],
            ),
          ),
          pw.SizedBox(width: 3),
          pw.SizedBox(
            width: qrPt,
            height: qrPt,
            child: pw.BarcodeWidget(
              barcode: pw.Barcode.qrCode(),
              data: qrData,
              color: PdfColors.black,
              drawText: false,
              textStyle: pw.TextStyle(font: fonts.regular, fontSize: 5),
            ),
          ),
        ],
      );
    }

    final scale = (math.min(wMm / 58.0, hMm / 40.0)).clamp(0.85, 1.65);
    final qrBoxPt = (math.min(wMm * 0.40, hMm * 0.64) * PdfPageFormat.mm)
        .clamp(50.0, 125.0);

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'ON-PAR OTOMOTIV',
              style: pw.TextStyle(
                font: fonts.bold,
                fontSize: 7.8 * scale,
                letterSpacing: 0.7,
              ),
            ),
            if (priceText != null)
              pw.Container(
                padding: pw.EdgeInsets.symmetric(
                  horizontal: 3 * scale,
                  vertical: 1,
                ),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black, width: 0.8),
                  borderRadius: pw.BorderRadius.circular(2),
                ),
                child: pw.Text(
                  priceText,
                  style: pw.TextStyle(
                    font: fonts.bold,
                    fontSize: 7.4 * scale,
                  ),
                ),
              ),
          ],
        ),
        pw.Divider(height: 3 * scale, thickness: 0.75, color: PdfColors.black),
        pw.Expanded(
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
                  children: [
                    pw.Text(
                      partName,
                      maxLines: 2,
                      overflow: pw.TextOverflow.clip,
                      style: pw.TextStyle(
                        font: fonts.bold,
                        fontSize: 7.6 * scale,
                        height: 1.15,
                      ),
                    ),
                    pw.Text(
                      'OEM: $oemCode',
                      maxLines: 1,
                      overflow: pw.TextOverflow.clip,
                      style: pw.TextStyle(
                        font: fonts.bold,
                        fontSize: 6.6 * scale,
                      ),
                    ),
                    if (brand.isNotEmpty || location != null)
                      pw.Text(
                        [
                          if (brand.isNotEmpty) brand,
                          if (location != null) 'Raf: $location',
                        ].join(' • '),
                        maxLines: 1,
                        overflow: pw.TextOverflow.clip,
                        style: pw.TextStyle(
                          font: fonts.bold,
                          fontSize: 6.0 * scale,
                        ),
                      ),
                    pw.Text(
                      'Araç: $compatibleVehicles',
                      maxLines: 2,
                      overflow: pw.TextOverflow.clip,
                      style: pw.TextStyle(
                        font: fonts.regular,
                        fontSize: 5.8 * scale,
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 4 * scale),
              pw.SizedBox(
                width: qrBoxPt,
                height: qrBoxPt,
                child: pw.Center(
                  child: pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(),
                    data: qrData,
                    color: PdfColors.black,
                    drawText: false,
                    textStyle: pw.TextStyle(font: fonts.regular, fontSize: 6),
                    width: qrBoxPt - 2,
                    height: qrBoxPt - 2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _formatPrintDate() {
    final now = DateTime.now();
    final d = now.day.toString().padLeft(2, '0');
    final m = now.month.toString().padLeft(2, '0');
    return '$d.$m.${now.year}';
  }

  /// Barkodu olmayan yedek parçalar için benzersiz `ONPAR-XXXXXX` barkod kodu üretir.
  static String generateOnParBarcode({String? partId}) {
    final seed = DateTime.now().millisecondsSinceEpoch;
    final idPart = (partId ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (idPart.isNotEmpty) {
      final padded = idPart.padLeft(4, '0');
      final tail = (seed % 100).toString().padLeft(2, '0');
      final code = '${padded.substring(math.max(0, padded.length - 4))}$tail';
      return 'ONPAR-$code';
    }
    final sixDigits = (seed % 900000 + 100000).toString();
    return 'ONPAR-$sixDigits';
  }

  /// Motor A (Ham TSPL) -> başarısız olursa otomatik Motor B (203 DPI PDF/GDI -> Sistem Diyaloğu)
  /// Çift motorlu garantili termal etiket yazdırma akışı. Asla sessiz başarısız olmaz!
  static Future<bool> printThermalLabelDirect({
    required DualPrinterSettings settings,
    ThermalLabelTemplate? template,
    ThermalLabelSpec? spec,
    required String partName,
    required String oemCode,
    required String barcodeData,
    String brand = '',
    String compatibleVehicles = 'Genel',
    String? location,
    double? sellPrice,
    bool showPrice = true,
    int quantity = 1,
    Printer? explicitPrinter,
    bool allowPdfGdiFallback = true,
  }) async {
    final resolvedSpec =
        (spec ?? template?.spec ?? settings.activeLabelSpec).clamped();

    // ── MOTOR A: Win32 RAW TSPL (winspool.lib -> Paylaşım -> Ağ TCP/IP) ──────
    final motorAOk = await printViaRawTsplOnly(
      settings: settings,
      spec: resolvedSpec,
      partName: partName,
      oemCode: oemCode,
      barcodeData: barcodeData,
      brand: brand,
      compatibleVehicles: compatibleVehicles,
      location: location,
      sellPrice: sellPrice,
      showPrice: showPrice,
      quantity: quantity,
      explicitPrinter: explicitPrinter,
    );
    if (motorAOk || !allowPdfGdiFallback) {
      return motorAOk;
    }

    final motorALogs = List<String>.from(_lastPrintReport?.attemptLogs ?? const []);

    // ── MOTOR B: Otomatik 203 DPI PDF/GDI Yedek Motoru ───────────────────────
    final motorBOk = await printViaPdfGdiOnly(
      settings: settings,
      spec: resolvedSpec,
      partName: partName,
      oemCode: oemCode,
      barcodeData: barcodeData,
      brand: brand,
      compatibleVehicles: compatibleVehicles,
      location: location,
      sellPrice: sellPrice,
      showPrice: showPrice,
      quantity: quantity,
      explicitPrinter: explicitPrinter,
      priorAttemptLogs: motorALogs,
    );
    return motorBOk;
  }

  /// MOTOR A (Yalnızca RAW TSPL): Win32 Spooler -> Paylaşım -> Ağ TCP/IP
  static Future<bool> printViaRawTsplOnly({
    required DualPrinterSettings settings,
    ThermalLabelSpec? spec,
    required String partName,
    required String oemCode,
    required String barcodeData,
    String brand = '',
    String compatibleVehicles = 'Genel',
    String? location,
    double? sellPrice,
    bool showPrice = true,
    int quantity = 1,
    Printer? explicitPrinter,
  }) async {
    final resolvedSpec = (spec ?? settings.activeLabelSpec).clamped();
    return printRawTsplBySpec(
      spec: resolvedSpec,
      partName: partName,
      oemCode: oemCode,
      barcodeData: barcodeData,
      quantity: quantity,
      brand: brand,
      compatibleVehicles: compatibleVehicles,
      location: location,
      sellPrice: showPrice ? sellPrice : null,
      preferredShareName: settings.thermalShareName,
      preferredPrinterName: explicitPrinter?.name ?? settings.thermalPrinterName,
      printerIpOverride: settings.thermalPrinterIp,
      printerPortOverride: settings.thermalPrinterPort,
      connectionMode: settings.connectionMode,
    );
  }

  /// MOTOR B (Yalnızca 203 DPI PDF/GDI): Doğrudan seçili Windows yazıcısına vektör PDF basar,
  /// başarısız olursa sistem yazdırma penceresini açar ve gerçek sonucu raporlar.
  static Future<bool> printViaPdfGdiOnly({
    required DualPrinterSettings settings,
    ThermalLabelSpec? spec,
    required String partName,
    required String oemCode,
    required String barcodeData,
    String brand = '',
    String compatibleVehicles = 'Genel',
    String? location,
    double? sellPrice,
    bool showPrice = true,
    int quantity = 1,
    Printer? explicitPrinter,
    List<String> priorAttemptLogs = const [],
  }) async {
    final resolvedSpec = (spec ?? settings.activeLabelSpec).clamped();
    final logs = List<String>.from(priorAttemptLogs);

    try {
      final pdfBytes = await generateThermalLabelPdf(
        spec: resolvedSpec,
        partName: partName,
        oemCode: oemCode,
        barcodeData: barcodeData,
        brand: brand,
        compatibleVehicles: compatibleVehicles,
        location: location,
        sellPrice: sellPrice,
        showPrice: showPrice,
        quantity: quantity,
      );

      final pageFormat = pageFormatForSpec(resolvedSpec);
      final safeDocName =
          'ONPAR_ETIKET_${oemCode.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}';

      Printer? targetPrinter = explicitPrinter;
      if (targetPrinter == null) {
        final printers = await listSystemPrinters();
        targetPrinter = matchSavedPrinter(
          printers,
          url: settings.thermalPrinterUrl,
          name: settings.thermalPrinterName,
        );
        targetPrinter ??= detectThermalPrinter(printers);
      }

      if (targetPrinter != null) {
        try {
          final directOk = await Printing.directPrintPdf(
            printer: targetPrinter,
            name: safeDocName,
            format: pageFormat,
            dynamicLayout: false,
            usePrinterSettings: false,
            onLayout: (_) async => pdfBytes,
          );
          if (directOk) {
            logs.add(
              'Motor B (GDI/PDF Direct) OK: "${targetPrinter.name}" (${pdfBytes.length} byte)',
            );
            _publishReport(ThermalPrintReport(
              success: true,
              transportUsed: 'Motor B — 203 DPI PDF/GDI Direct',
              target: targetPrinter.name,
              bytesSent: pdfBytes.length,
              attemptLogs: logs,
              timestamp: DateTime.now(),
            ));
            return true;
          }
          logs.add(
            'Motor B (GDI/PDF Direct) başarısız ("${targetPrinter.name}") — sistem diyaloğuna geçiliyor',
          );
        } catch (e) {
          logs.add('Motor B (GDI/PDF Direct) istisna: $e');
        }
      } else {
        logs.add('Motor B: Kayıtlı/algılanan Windows termal yazıcısı yok — sistem diyaloğu açılıyor');
      }

      final dialogOk = await Printing.layoutPdf(
        name: safeDocName,
        format: pageFormat,
        dynamicLayout: false,
        usePrinterSettings: false,
        onLayout: (_) async => pdfBytes,
      );
      logs.add(
        dialogOk
            ? 'Motor B (Sistem Yazdırma Diyaloğu) OK (${pdfBytes.length} byte)'
            : 'Motor B (Sistem Yazdırma Diyaloğu) iptal edildi veya başarısız',
      );
      _publishReport(ThermalPrintReport(
        success: dialogOk,
        transportUsed: dialogOk ? 'Motor B — Sistem Yazdırma Diyaloğu' : 'Yok',
        target: targetPrinter?.name ?? 'Sistem Yazıcı Seçici',
        bytesSent: dialogOk ? pdfBytes.length : 0,
        attemptLogs: logs,
        timestamp: DateTime.now(),
      ));
      return dialogOk;
    } catch (e) {
      logs.add('Motor B (PDF/GDI) kritik hata: $e');
      _publishReport(ThermalPrintReport(
        success: false,
        transportUsed: 'Yok',
        target: explicitPrinter?.name ?? settings.thermalPrinterName ?? 'Bilinmiyor',
        bytesSent: 0,
        attemptLogs: logs,
        timestamp: DateTime.now(),
      ));
      return false;
    }
  }

  /// A4 Kurumsal Belgeleri (Servis Formu, Satış Fişi, Cari Ekstre, Stok Listesi) yazdırır.
  static Future<bool> printA4Document({
    required Uint8List pdfBytes,
    required String fileName,
    DualPrinterSettings? settings,
    bool directToDefaultA4 = false,
  }) async {
    if (directToDefaultA4 && settings != null && settings.hasA4Printer) {
      final printers = await listSystemPrinters();
      final a4Printer = matchSavedPrinter(
        printers,
        url: settings.a4PrinterUrl,
        name: settings.a4PrinterName,
      );
      if (a4Printer != null) {
        return await Printing.directPrintPdf(
          printer: a4Printer,
          name: fileName,
          format: PdfPageFormat.a4,
          dynamicLayout: false,
          usePrinterSettings: false,
          onLayout: (_) async => pdfBytes,
        );
      }
    }

    return await Printing.layoutPdf(
      name: fileName,
      format: PdfPageFormat.a4,
      usePrinterSettings: false,
      onLayout: (_) async => pdfBytes,
    );
  }

  /// Eski API uyumluluğu
  static Future<Uint8List> generate40x58LabelPdf({
    required String partName,
    required String oemCode,
    required String compatibleVehicles,
    required String qrData,
    double? sellPrice,
    bool showPrice = true,
    ThermalLabelTemplate template = ThermalLabelTemplate.roll58x40Code128,
    int quantity = 1,
  }) {
    return generateThermalLabelPdf(
      template: template,
      partName: partName,
      oemCode: oemCode,
      barcodeData: qrData,
      compatibleVehicles: compatibleVehicles,
      sellPrice: sellPrice,
      showPrice: showPrice,
      quantity: quantity,
    );
  }

  /// Etiketi sistem önizleme diyaloğu ile yazdırır (Seçili rulo sayfa boyutu korunur).
  static Future<bool> printPdf40x58Label({
    required String partName,
    required String oemCode,
    required String compatibleVehicles,
    required String qrData,
    String brand = '',
    String? location,
    double? sellPrice,
    bool showPrice = true,
    ThermalLabelTemplate? template,
    ThermalLabelSpec? spec,
    int quantity = 1,
  }) async {
    try {
      final resolvedSpec =
          (spec ?? template?.spec ?? ThermalLabelTemplate.roll58x40Code128.spec)
              .clamped();
      final pdfBytes = await generateThermalLabelPdf(
        spec: resolvedSpec,
        partName: partName,
        oemCode: oemCode,
        barcodeData: qrData,
        brand: brand,
        compatibleVehicles: compatibleVehicles,
        location: location,
        sellPrice: sellPrice,
        showPrice: showPrice,
        quantity: quantity,
      );
      final format = pageFormatForSpec(resolvedSpec);
      return await Printing.layoutPdf(
        format: format,
        dynamicLayout: false,
        usePrinterSettings: false,
        onLayout: (_) async => pdfBytes,
        name: 'ONPAR_ETIKET_${oemCode.replaceAll('/', '_')}',
      );
    } catch (e) {
      debugPrint('[PRINTER PDF] Yazdırma hatası: $e');
      return false;
    }
  }

  /// 3 Katmanlı Akıllı Ham TSPL İletim Motoru (Her Bilgisayarda Sıfır-Ayar Çalışma):
  /// 1. Birincil: Native C++ Windows Raw Spooler (`winspool.lib` -> OpenPrinterW/StartDocPrinterW/WritePrinter)
  ///    Yazıcı Paylaşımı kapalı olsa dahi USB'den takıldığı an %100 çalışır.
  /// 2. Yedek: Windows Paylaşım (`cmd /c copy /b "<path>" "\\127.0.0.1\<PaylasimAdi>"`).
  /// 3. Yedek: Ağ Yazıcısı (TCP/IP `192.168.1.100:9100`, 2 sn timeout).
  static Future<bool> _sendTsplCommand(
    String tsplCommand, {
    String? preferredShareName,
    String? preferredPrinterName,
    String? printerIpOverride,
    int? printerPortOverride,
    ThermalConnectionMode? connectionMode,
  }) async {
    final normalizedTspl = _enforcePureAsciiTspl(tsplCommand);
    final rawBytes = Uint8List.fromList(ascii.encode(normalizedTspl));
    final logs = <String>[];
    final mode = connectionMode ?? activeConnectionMode;

    final targetIp = (printerIpOverride != null &&
            printerIpOverride.trim().isNotEmpty)
        ? printerIpOverride.trim()
        : printerIp;
    final targetPort = printerPortOverride ?? printerPort;
    final isWindows = !kIsWeb && Platform.isWindows;
    logs.add('Mod: ${mode.label}');

    Future<bool> tryEthernet(Duration timeout) async {
      final r = await _tryTcp9100(rawBytes, targetIp, targetPort, timeout, logs);
      if (r) {
        _publishReport(ThermalPrintReport(
          success: true,
          transportUsed: 'Ethernet (TCP/IP 9100)',
          target: '$targetIp:$targetPort',
          bytesSent: rawBytes.length,
          attemptLogs: logs,
          timestamp: DateTime.now(),
        ));
      }
      return r;
    }

    Future<bool> tryUsb() async {
      if (!isWindows) {
        logs.add('USB (Windows Spooler) yalnız Windows masaüstünde kullanılabilir.');
        return false;
      }
      final spooler = await _tryWindowsSpooler(rawBytes, preferredPrinterName, logs);
      if (spooler != null) {
        _publishReport(ThermalPrintReport(
          success: true,
          transportUsed: 'USB (Windows Raw Spooler)',
          target: spooler.$1,
          bytesSent: spooler.$2,
          attemptLogs: logs,
          timestamp: DateTime.now(),
        ));
        return true;
      }
      final share = await _tryShareCopy(
        rawBytes,
        preferredShareName,
        preferredPrinterName,
        logs,
      );
      if (share != null) {
        _publishReport(ThermalPrintReport(
          success: true,
          transportUsed: 'USB (Windows Paylaşım)',
          target: share,
          bytesSent: rawBytes.length,
          attemptLogs: logs,
          timestamp: DateTime.now(),
        ));
        return true;
      }
      return false;
    }

    bool ok;
    switch (mode) {
      case ThermalConnectionMode.ethernetOnly:
        ok = await tryEthernet(const Duration(seconds: 2));
      case ThermalConnectionMode.usbOnly:
        ok = await tryUsb();
      case ThermalConnectionMode.auto:
        // Önce Ethernet (LAN'da bağlantı <100 ms; yoksa 1 sn'de vazgeç), sonra USB.
        ok = await tryEthernet(const Duration(milliseconds: 1000)) ||
            await tryUsb();
    }

    if (!ok) {
      debugPrint('[PRINTER TSPL] İletim başarısız: ${logs.join(" | ")}');
      _publishReport(ThermalPrintReport(
        success: false,
        transportUsed: 'Yok',
        target: mode == ThermalConnectionMode.ethernetOnly
            ? '$targetIp:$targetPort'
            : (preferredPrinterName ?? '$targetIp:$targetPort'),
        bytesSent: 0,
        attemptLogs: logs,
        timestamp: DateTime.now(),
      ));
    }
    return ok;
  }

  /// Ham TSPL'i IP:9100'e gönderir.
  static Future<bool> _tryTcp9100(
    Uint8List rawBytes,
    String ip,
    int port,
    Duration timeout,
    List<String> logs,
  ) async {
    Socket? socket;
    try {
      socket = await Socket.connect(ip, port, timeout: timeout);
      socket.add(rawBytes);
      await socket.flush();
      logs.add('Ethernet OK: $ip:$port (${rawBytes.length} byte)');
      debugPrint('[PRINTER TSPL] Ethernet ($ip:$port) başarılı.');
      return true;
    } catch (e) {
      logs.add('Ethernet Hata ($ip:$port): $e');
      return false;
    } finally {
      try {
        await socket?.close();
      } catch (_) {}
    }
  }

  /// Win32 winspool RAW. Aday listesi: kayıtlı ad -> termal anahtar kelime eşleşmeleri.
  /// Hiç aday yoksa boş ad gönderilir; C++ tarafı termal anahtar kelime -> GetDefaultPrinterW
  /// ile çözer (OpenPrinterW asla boş adla çağrılmaz). Döner: (yazıcı adı, yazılan byte).
  static Future<(String, int)?> _tryWindowsSpooler(
    Uint8List rawBytes,
    String? preferredPrinterName,
    List<String> logs,
  ) async {
    final winPrinters = await WindowsRawPrinter.listPrinters();
    final candidatePrinters = <String>[];
    void addPrinterCandidate(String? name) {
      final v = name?.trim();
      if (v != null &&
          v.isNotEmpty &&
          !candidatePrinters.any((e) => e.toLowerCase() == v.toLowerCase())) {
        candidatePrinters.add(v);
      }
    }

    addPrinterCandidate(preferredPrinterName);
    // Önce çevrimiçi, sonra çevrimdışı görünen termal yazıcılar
    for (final onlineOnly in [true, false]) {
      for (final kw in thermalPrinterKeywords) {
        for (final wp in winPrinters) {
          if ((!onlineOnly || !wp.isOffline) &&
              wp.name.toLowerCase().contains(kw)) {
            addPrinterCandidate(wp.name);
          }
        }
      }
    }
    if (candidatePrinters.isEmpty) {
      // C++ otomatik çözümleme (termal anahtar kelime -> varsayılan yazıcı)
      candidatePrinters.add('');
    }

    for (final winPrinterName in candidatePrinters) {
      final attempt = await WindowsRawPrinter.sendRawBytes(
        printerName: winPrinterName,
        bytes: rawBytes,
        documentName: 'ON-PAR TSPL Etiket',
      );
      logs.add(attempt.summary);
      debugPrint('[PRINTER TSPL] ${attempt.summary}');
      if (attempt.ok) {
        final used = attempt.resolvedPrinterName?.isNotEmpty == true
            ? attempt.resolvedPrinterName!
            : winPrinterName;
        return (used, attempt.bytesWritten);
      }
    }
    return null;
  }

  /// Windows paylaşım yedeği: `copy /b <tspl> \\127.0.0.1\<ShareName>`.
  static Future<String?> _tryShareCopy(
    Uint8List rawBytes,
    String? preferredShareName,
    String? preferredPrinterName,
    List<String> logs,
  ) async {
    final winPrinters = await WindowsRawPrinter.listPrinters();
    final candidateShares = <String>[];
    void addShareCandidate(String? s) {
      final v = s?.trim();
      if (v != null &&
          v.isNotEmpty &&
          !candidateShares.any((e) => e.toLowerCase() == v.toLowerCase())) {
        candidateShares.add(v);
      }
    }

    for (final wp in winPrinters) {
      if (wp.isShared && wp.shareName.isNotEmpty) {
        final matchesPreferred = preferredPrinterName != null &&
            wp.name.toLowerCase() == preferredPrinterName.trim().toLowerCase();
        if (matchesPreferred || isThermalPrinterName(wp.name)) {
          addShareCandidate(wp.shareName);
        }
      }
    }
    addShareCandidate(preferredShareName);
    addShareCandidate(windowsSharedPrinterName); // 'PalmX'
    addShareCandidate('DXP-400');
    addShareCandidate('4BARCODE');

    final file = File('${Directory.systemTemp.path}\\print_job.tspl');
    try {
      await file.writeAsBytes(rawBytes, flush: true);
    } catch (e) {
      logs.add('Temp TSPL dosyası yazılamadı: $e');
      return null;
    }

    for (final shareName in candidateShares) {
      try {
        final target = '\\\\127.0.0.1\\$shareName';
        final process = await Process.run(
          'cmd',
          ['/c', 'copy /b "${file.path}" "$target"'],
        );
        if (process.exitCode == 0) {
          logs.add('Paylaşım OK: $target (${rawBytes.length} byte)');
          return target;
        }
        final errTxt = (process.stderr.toString().trim().isNotEmpty
                ? process.stderr.toString().trim()
                : process.stdout.toString().trim())
            .replaceAll(RegExp(r'\s+'), ' ');
        logs.add('Paylaşım Hata ($target, kod=${process.exitCode}): $errTxt');
      } catch (e) {
        logs.add('Paylaşım İstisna ($shareName): $e');
      }
    }
    return null;
  }

  // ===========================================================================
  // AĞDAKİ TERMAL YAZICIYI BUL (Port 9100 taraması)
  // ===========================================================================

  /// Bilgisayarın IPv4 ağ(lar)ındaki /24 alt ağı eşzamanlı tarar ve 9100 portu açık
  /// cihazları döner (~1–2 sn). Kayıtlı IP varsa önce o denenir ve listede başa alınır.
  static Future<List<String>> scanNetworkForThermalPrinters({
    int port = printerPort,
    String? preferredIp,
    Duration perHostTimeout = const Duration(milliseconds: 700),
    int maxConcurrent = 128,
  }) async {
    final subnets = <String>{};
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final ni in interfaces) {
        for (final addr in ni.addresses) {
          final parts = addr.address.split('.');
          if (parts.length != 4) continue;
          final a = int.tryParse(parts[0]) ?? 0;
          final b = int.tryParse(parts[1]) ?? 0;
          final isPrivate = a == 10 ||
              (a == 172 && b >= 16 && b <= 31) ||
              (a == 192 && b == 168);
          if (isPrivate) subnets.add('${parts[0]}.${parts[1]}.${parts[2]}');
        }
      }
    } catch (e) {
      debugPrint('[PRINTER SCAN] Ağ arayüzleri okunamadı: $e');
    }

    final hosts = <String>[];
    final pref = preferredIp?.trim();
    if (pref != null && pref.isNotEmpty) hosts.add(pref);
    for (final subnet in subnets) {
      for (int i = 1; i <= 254; i++) {
        final h = '$subnet.$i';
        if (h != pref) hosts.add(h);
      }
    }

    final found = <String>[];
    Future<void> probe(String host) async {
      Socket? s;
      try {
        s = await Socket.connect(host, port, timeout: perHostTimeout);
        found.add(host);
      } catch (_) {
        // kapalı / yanıt yok
      } finally {
        s?.destroy();
      }
    }

    for (int i = 0; i < hosts.length; i += maxConcurrent) {
      final batch = hosts.skip(i).take(maxConcurrent);
      await Future.wait(batch.map(probe));
    }

    found.sort((x, y) {
      if (x == pref) return -1;
      if (y == pref) return 1;
      final xl = int.tryParse(x.split('.').last) ?? 0;
      final yl = int.tryParse(y.split('.').last) ?? 0;
      return xl.compareTo(yl);
    });
    debugPrint('[PRINTER SCAN] ${hosts.length} adres tarandı, 9100 açık: $found');
    return found;
  }

  /// TSPL komut dizisini %100 saf ASCII (0x20-0x7E + CRLF) formatına zorlar;
  /// böylece parça adındaki hiçbir Unicode sembolü (₺, •, –, × vb.) encode hatası üretmez.
  static String _enforcePureAsciiTspl(String raw) {
    final cleaned = clearTurkishChars(raw)
        .replaceAll('–', '-')
        .replaceAll('—', '-')
        .replaceAll('•', '-')
        .replaceAll('·', '-')
        .replaceAll('×', 'x')
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll('“', "'")
        .replaceAll('”', "'")
        .replaceAll('€', 'EUR ')
        .replaceAll('\r\n', '\n');

    final out = StringBuffer();
    for (int i = 0; i < cleaned.length; i++) {
      final code = cleaned.codeUnitAt(i);
      if (code == 10) {
        out.write('\r\n');
      } else if (code >= 32 && code <= 126) {
        out.writeCharCode(code);
      } else {
        out.write(' ');
      }
    }
    return out.toString();
  }

  static String _tsplSafe(String text) {
    final base = clearTurkishChars(text)
        .replaceAll('"', "'")
        .replaceAll('–', '-')
        .replaceAll('—', '-')
        .replaceAll('•', '-')
        .replaceAll('×', 'x')
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll('“', "'")
        .replaceAll('”', "'")
        .replaceAll('\r', ' ')
        .replaceAll('\n', ' ');

    final out = StringBuffer();
    for (int i = 0; i < base.length; i++) {
      final code = base.codeUnitAt(i);
      if (code >= 32 && code <= 126) {
        out.writeCharCode(code);
      }
    }
    return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// 100×70 mm Büyük Etiket TSPL Komutu (Eski sürümde kanıtlanmış dinamik satır kaydırmalı 1D Code128 düzeni)
  static String buildLargeLabelTspl({
    required String partName,
    required String oemCode,
    required String barcodeData,
    required int quantity,
    required String brand,
    required String model,
    String? location,
    double? sellPrice,
  }) {
    final priceSuffix = (sellPrice != null && sellPrice > 0)
        ? '${sellPrice.toStringAsFixed(2)} TL'
        : null;
    final layout = buildLargeLabelLayout(
      partName: _tsplSafe(partName),
      brand: _tsplSafe(brand.isNotEmpty ? brand : 'Belirtilmemis'),
      vehicles: _tsplSafe(model.isNotEmpty ? model : 'Genel'),
      oem: _tsplSafe(oemCode.isNotEmpty ? oemCode : '-'),
      barcodeData: _tsplSafe(barcodeData.isNotEmpty ? barcodeData : 'ONPAR-0'),
      location: location != null ? _tsplSafe(location) : null,
      priceText: priceSuffix,
      dateText: _formatPrintDate(),
    );
    return layoutToTspl(
      layout,
      widthMm: 100,
      heightMm: 70,
      copies: quantity,
      sanitize: _tsplSafe,
    );
  }

  /// 100×70 mm Büyük Etiket Doğrudan TSPL Yazdır (Eski API uyumluluğu)
  static Future<bool> printLargeLabel({
    required String partName,
    required String oemCode,
    required String barcodeData,
    required int quantity,
    required String brand,
    required String model,
    String? location,
    double? sellPrice,
    String? preferredShareName,
    String? preferredPrinterName,
    String? printerIpOverride,
    int? printerPortOverride,
  }) async {
    final tspl = buildLargeLabelTspl(
      partName: partName,
      oemCode: oemCode,
      barcodeData: barcodeData,
      quantity: quantity,
      brand: brand,
      model: model,
      location: location,
      sellPrice: sellPrice,
    );
    return _sendTsplCommand(
      tspl,
      preferredShareName: preferredShareName,
      preferredPrinterName: preferredPrinterName,
      printerIpOverride: printerIpOverride,
      printerPortOverride: printerPortOverride,
    );
  }

  /// Küçük Etiket (60×40 mm — 2D QR Code) Ham TSPL Komutu
  /// Üstte ON-PAR başlığı, solda Urun, Mrk, Arac, varsa raf konumu (*$location*), OEM ve sağda QRCODE.
  static String buildSmallLabelTspl({
    required String partName,
    required String oemCode,
    required String qrData,
    required int quantity,
    required String brand,
    required String model,
    String? location,
    double? sellPrice,
    int widthMm = 60,
    int heightMm = 40,
  }) {
    final layout = buildSmallLabelLayout(
      partName: _tsplSafe(partName),
      brand: _tsplSafe(brand.isNotEmpty ? brand : '-'),
      vehicles: _tsplSafe(model.isNotEmpty ? model : 'Genel'),
      oem: _tsplSafe(oemCode.isNotEmpty ? oemCode : '-'),
      qrData: _tsplSafe(qrData.isNotEmpty ? qrData : 'ONPAR-0'),
      location: location != null ? _tsplSafe(location) : null,
      priceText: (sellPrice != null && sellPrice > 0)
          ? '${sellPrice.toStringAsFixed(2)} TL'
          : null,
      dateText: _formatPrintDate(),
      widthMm: widthMm,
      heightMm: heightMm,
    );
    return layoutToTspl(
      layout,
      widthMm: widthMm,
      heightMm: heightMm,
      copies: quantity,
      sanitize: _tsplSafe,
    );
  }

  /// 40×58 mm Termal Etiket Doğrudan TSPL Yazdır (Eski API uyumluluğu)
  static Future<bool> printSmallLabel({
    required String partName,
    required String oemCode,
    required String qrData,
    required int quantity,
    required String brand,
    required String model,
    String? location,
    double? sellPrice,
    String? preferredShareName,
    String? preferredPrinterName,
    String? printerIpOverride,
    int? printerPortOverride,
  }) async {
    final tspl = buildSmallLabelTspl(
      partName: partName,
      oemCode: oemCode,
      qrData: qrData,
      quantity: quantity,
      brand: brand,
      model: model,
      location: location,
      sellPrice: sellPrice,
    );
    return _sendTsplCommand(
      tspl,
      preferredShareName: preferredShareName,
      preferredPrinterName: preferredPrinterName,
      printerIpOverride: printerIpOverride,
      printerPortOverride: printerPortOverride,
    );
  }

  /// Seçili ölçü ve 1D/2D barkod tipine göre 203 DPI (8 dot/mm) ham TSPL komutu üretir.
  /// 58×40 QR ve 100×70 1D için kanıtlanmış orijinal şablonları kullanır.
  static String buildTsplBySpec({
    required ThermalLabelSpec spec,
    required String partName,
    required String oemCode,
    required String barcodeData,
    required int quantity,
    String brand = '',
    String compatibleVehicles = 'Genel',
    String? location,
    double? sellPrice,
  }) {
    final s = spec.clamped();
    if ((s.matches(60, 40) || s.matches(58, 40)) &&
        s.symbology == LabelSymbology.qr2D) {
      return buildSmallLabelTspl(
        partName: partName,
        oemCode: oemCode,
        qrData: barcodeData,
        quantity: quantity,
        brand: brand,
        model: compatibleVehicles,
        location: location,
        sellPrice: sellPrice,
        widthMm: s.widthMm.round(),
        heightMm: s.heightMm.round(),
      );
    }

    if (s.matches(100, 70) && s.symbology == LabelSymbology.linear1D) {
      return buildLargeLabelTspl(
        partName: partName,
        oemCode: oemCode,
        barcodeData: barcodeData,
        quantity: quantity,
        brand: brand,
        model: compatibleVehicles,
        location: location,
        sellPrice: sellPrice,
      );
    }

    final wMm = s.widthMm.round();
    final hMm = s.heightMm.round();
    final wDots = wMm * ThermalLabelSpec.dotsPerMm;
    final hDots = hMm * ThermalLabelSpec.dotsPerMm;
    final safeName = _tsplSafe(partName);
    final safeOem = _tsplSafe(oemCode.isNotEmpty ? oemCode : '-');
    final safeCode = _tsplSafe(barcodeData.isNotEmpty ? barcodeData : 'ONPAR-0');
    final safeLoc = location != null ? _tsplSafe(location) : '';
    final safeVehicles =
        _tsplSafe(compatibleVehicles.isNotEmpty ? compatibleVehicles : 'Genel');
    final copies = quantity < 1 ? 1 : quantity;
    final priceTxt = (sellPrice != null && sellPrice > 0)
        ? ' ${sellPrice.toStringAsFixed(2)} TL'
        : '';

    final buf = StringBuffer()
      ..writeln('SIZE $wMm mm, $hMm mm')
      ..writeln('GAP 2 mm, 0 mm')
      ..writeln('DIRECTION 1')
      ..writeln('REFERENCE 0,0')
      ..writeln('CLS');

    if (hMm <= 26) {
      // Kompakt etiket (örn. 40x20 mm)
      final maxChars = math.max(12, ((wDots - 24) / 10).floor());
      final shortName = safeName.length > maxChars
          ? safeName.substring(0, maxChars)
          : safeName;
      if (s.symbology == LabelSymbology.qr2D) {
        final qrX = math.max(16, wDots - 108);
        final leftMax = math.max(10, ((qrX - 24) / 10).floor());
        final leftName = safeName.length > leftMax
            ? safeName.substring(0, leftMax)
            : safeName;
        buf
          ..writeln('TEXT 12,14,"1",0,1,1,"$leftName"')
          ..writeln('TEXT 12,42,"1",0,1,1,"OEM:$safeOem"')
          ..writeln(
            'TEXT 12,70,"1",0,1,1,"${priceTxt.trim().isNotEmpty ? priceTxt.trim() : "ON-PAR"}"',
          )
          ..writeln('QRCODE $qrX,16,L,3,A,0,"$safeCode"');
      } else {
        final barHeight = math.max(36, hDots - 92);
        buf
          ..writeln('TEXT 12,10,"1",0,1,1,"$shortName"')
          ..writeln('TEXT 12,32,"1",0,1,1,"OEM:$safeOem$priceTxt"')
          ..writeln('BARCODE 12,56,"128",$barHeight,1,0,1,2,"$safeCode"');
      }
      buf.writeln('PRINT $copies,1');
      return buf.toString();
    }

    // Orta / Genel ölçü (örn. 58x40 1D, 80x50, özel 20-118mm)
    final maxChars = math.max(16, ((wDots - 36) / 12).floor());
    final trimmedName = safeName.length > maxChars
        ? '${safeName.substring(0, maxChars - 3)}...'
        : safeName;
    final trimmedVehicles = safeVehicles.length > maxChars
        ? '${safeVehicles.substring(0, maxChars - 3)}...'
        : safeVehicles;

    buf
      ..writeln('TEXT 18,14,"2",0,1,1,"ON-PAR$priceTxt"')
      ..writeln('TEXT 18,44,"2",0,1,1,"$trimmedName"')
      ..writeln(
        'TEXT 18,74,"1",0,1,1,"OEM: $safeOem${safeLoc.isNotEmpty ? " | Raf: $safeLoc" : ""}"',
      );

    if (s.symbology == LabelSymbology.qr2D) {
      final qrCell = hMm >= 55 ? 5 : 4;
      final qrX = math.max(18, wDots - (qrCell * 35));
      buf
        ..writeln('TEXT 18,104,"1",0,1,1,"Arac: $trimmedVehicles"')
        ..writeln('QRCODE $qrX,74,L,$qrCell,A,0,"$safeCode"');
    } else {
      final barY = math.max(106, (hDots * 0.42).round());
      final barHeight = math.max(48, math.min(110, hDots - barY - 46));
      final narrow = wMm >= 75 ? 2 : 1;
      if (hDots >= 360) {
        buf.writeln('TEXT 18,102,"1",0,1,1,"Arac: $trimmedVehicles"');
      }
      buf.writeln(
        'BARCODE 18,$barY,"128",$barHeight,1,0,$narrow,2,"$safeCode"',
      );
    }

    buf.writeln('PRINT $copies,1');
    return buf.toString();
  }

  /// PalmX DXP-400 / 4BARCODE 4B-2074C (203 DPI = 8 dot/mm) doğrudan TSPL komutu gönderici
  static Future<bool> printRawTsplBySpec({
    required ThermalLabelSpec spec,
    required String partName,
    required String oemCode,
    required String barcodeData,
    required int quantity,
    String brand = '',
    String compatibleVehicles = 'Genel',
    String? location,
    double? sellPrice,
    String? preferredShareName,
    String? preferredPrinterName,
    String? printerIpOverride,
    int? printerPortOverride,
    ThermalConnectionMode? connectionMode,
  }) async {
    final tspl = buildTsplBySpec(
      spec: spec,
      partName: partName,
      oemCode: oemCode,
      barcodeData: barcodeData,
      quantity: quantity,
      brand: brand,
      compatibleVehicles: compatibleVehicles,
      location: location,
      sellPrice: sellPrice,
    );
    return _sendTsplCommand(
      tspl,
      preferredShareName: preferredShareName,
      preferredPrinterName: preferredPrinterName,
      printerIpOverride: printerIpOverride,
      printerPortOverride: printerPortOverride,
      connectionMode: connectionMode,
    );
  }
}
