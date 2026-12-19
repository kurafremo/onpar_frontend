import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Native Windows `EnumPrintersW` (Level 2) yazıcı bilgisi.
@immutable
class WindowsPrinterInfo {
  final String name;
  final String shareName;
  final String portName;
  final String driverName;
  final bool isShared;
  final bool isOffline;
  final bool isDefault;
  final int status;
  final int jobCount;

  const WindowsPrinterInfo({
    required this.name,
    required this.shareName,
    required this.portName,
    required this.driverName,
    required this.isShared,
    required this.isOffline,
    required this.isDefault,
    required this.status,
    required this.jobCount,
  });

  bool get isAvailable => !isOffline;

  factory WindowsPrinterInfo.fromMap(Map<Object?, Object?> map) {
    return WindowsPrinterInfo(
      name: (map['name'] as String?)?.trim() ?? '',
      shareName: (map['shareName'] as String?)?.trim() ?? '',
      portName: (map['portName'] as String?)?.trim() ?? '',
      driverName: (map['driverName'] as String?)?.trim() ?? '',
      isShared: map['isShared'] == true,
      isOffline: map['isOffline'] == true,
      isDefault: map['isDefault'] == true,
      status: (map['status'] as num?)?.toInt() ?? 0,
      jobCount: (map['jobCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Native Windows `winspool.lib` RAW gönderim sonucu.
@immutable
class RawPrintAttemptResult {
  final bool ok;
  final String printerName;
  final int bytesWritten;
  final int jobId;
  final int win32Error;
  final String stage;
  final String errorMessage;

  /// Boş ad gönderildiğinde C++ tarafının seçtiği gerçek yazıcı (termal anahtar kelime / varsayılan).
  final String? resolvedPrinterName;

  /// Ad nasıl çözüldü: `explicit` | `thermal_keyword` | `default_printer`.
  final String resolvedBy;

  const RawPrintAttemptResult({
    required this.ok,
    required this.printerName,
    this.bytesWritten = 0,
    this.jobId = 0,
    this.win32Error = 0,
    this.stage = '',
    this.errorMessage = '',
    this.resolvedPrinterName,
    this.resolvedBy = 'explicit',
  });

  factory RawPrintAttemptResult.fromMap(
    Map<Object?, Object?> map, {
    required String fallbackPrinterName,
  }) {
    return RawPrintAttemptResult(
      ok: map['ok'] == true,
      printerName: (map['printerName'] as String?) ?? fallbackPrinterName,
      bytesWritten: (map['bytesWritten'] as num?)?.toInt() ?? 0,
      jobId: (map['jobId'] as num?)?.toInt() ?? 0,
      win32Error: (map['win32Error'] as num?)?.toInt() ?? 0,
      stage: (map['stage'] as String?) ?? '',
      errorMessage: (map['errorMessage'] as String?) ?? '',
      resolvedPrinterName: map['resolvedPrinterName'] as String?,
      resolvedBy: (map['resolvedBy'] as String?) ?? 'explicit',
    );
  }

  String get _resolvedNote => resolvedBy == 'explicit'
      ? ''
      : ' [otomatik seçim: ${resolvedBy == 'thermal_keyword' ? 'termal anahtar kelime' : 'Windows varsayılan yazıcı'}]';

  String get summary => ok
      ? 'Win32 Spooler OK: "$printerName"$_resolvedNote (Job #$jobId, $bytesWritten byte)'
      : 'Win32 Spooler Hata [$stage] ("$printerName"$_resolvedNote): GetLastError=$win32Error ${errorMessage.isNotEmpty ? "- $errorMessage" : ""}';
}

/// Windows Seri (COM) Port Bilgisi (Registry HARDWARE\DEVICEMAP\SERIALCOMM).
@immutable
class WindowsSerialPortInfo {
  final String port;
  final String device;

  const WindowsSerialPortInfo({
    required this.port,
    required this.device,
  });

  factory WindowsSerialPortInfo.fromMap(Map<Object?, Object?> map) {
    return WindowsSerialPortInfo(
      port: (map['port'] as String?)?.trim() ?? '',
      device: (map['device'] as String?)?.trim() ?? '',
    );
  }
}

/// Native Windows C++ (`windows/runner/hardware_channel.cpp`) üzerinden
/// `<winspool.h>` EnumPrintersW, RAW TSPL yazdırma ve USB Seri (COM) Port barkod okuyucu köprüsü.
class WindowsRawPrinter {
  WindowsRawPrinter._();

  static const MethodChannel _channel =
      MethodChannel('com.onpar/windows_hardware');
  static void Function(String port, String payload)? _serialCallback;
  static bool _handlerRegistered = false;

  static bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// COM portundan gelen barkod satırları için dinleyici kaydeder.
  static void setSerialBarcodeHandler(
    void Function(String port, String payload)? callback,
  ) {
    _serialCallback = callback;
    if (!_handlerRegistered && isSupportedPlatform) {
      _handlerRegistered = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onSerialBarcode' && call.arguments is Map) {
          final map = call.arguments as Map<Object?, Object?>;
          final port = (map['port'] as String?) ?? 'COM';
          final payload = (map['payload'] as String?) ?? '';
          if (payload.isNotEmpty) {
            _serialCallback?.call(port, payload);
          }
        }
      });
    }
  }

  /// Windows ortak "Dosya Aç" penceresi (.csv/.xlsx; [kind] 'invoice' ise .xml/.pdf/.jpg/.png).
  /// Vazgeçilirse veya desteklenmeyen platformda `null` döner.
  static Future<String?> pickOpenFile({String title = 'Dosya Seç', String? kind}) async {
    if (!isSupportedPlatform) return null;
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'pickOpenFile',
        {'title': title, 'kind': ?kind},
      );
      if (raw == null || raw['ok'] != true) return null;
      final path = raw['path'] as String?;
      return (path == null || path.isEmpty) ? null : path;
    } on MissingPluginException {
      return null;
    }
  }

  /// Windows'taki aktif COM portlarını (COM1, COM3, ...) listeler.
  static Future<List<WindowsSerialPortInfo>> listSerialPorts() async {
    if (!isSupportedPlatform) return const [];
    try {
      final raw = await _channel.invokeMethod<List<Object?>>('listSerialPorts');
      if (raw == null) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(WindowsSerialPortInfo.fromMap)
          .where((p) => p.port.isNotEmpty)
          .toList();
    } catch (e) {
      debugPrint('[WindowsRawPrinter] listSerialPorts hatası: $e');
      return const [];
    }
  }

  /// Seçili COM portunu (örn. `COM3`, `9600` baud) arka planda barkod dinlemek için açar.
  static Future<({bool ok, int win32Error, String errorMessage})>
      openSerialPort({
    required String portName,
    int baudRate = 9600,
  }) async {
    if (!isSupportedPlatform) {
      return (
        ok: false,
        win32Error: 0,
        errorMessage: 'Yalnızca Windows masaüstünde desteklenir',
      );
    }
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'openSerialPort',
        <String, Object>{
          'portName': portName.trim(),
          'baudRate': baudRate,
        },
      );
      if (raw == null) {
        return (
          ok: false,
          win32Error: 0,
          errorMessage: 'Seri port kanalından yanıt alınamadı',
        );
      }
      return (
        ok: raw['ok'] == true,
        win32Error: (raw['win32Error'] as num?)?.toInt() ?? 0,
        errorMessage: (raw['errorMessage'] as String?) ?? '',
      );
    } catch (e) {
      return (ok: false, win32Error: 0, errorMessage: e.toString());
    }
  }

  /// Açık COM port bağlantısını güvenli şekilde kapatır.
  static Future<void> closeSerialPort() async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<Object?>('closeSerialPort');
    } catch (_) {}
  }

  /// Windows Print Spooler'daki tüm yerel ve bağlı yazıcıları doğrudan `EnumPrintersW` ile listeler.
  static Future<List<WindowsPrinterInfo>> listPrinters() async {
    if (!isSupportedPlatform) return const [];
    try {
      final raw = await _channel.invokeMethod<List<Object?>>('listPrinters');
      if (raw == null) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(WindowsPrinterInfo.fromMap)
          .where((p) => p.name.isNotEmpty)
          .toList();
    } catch (e) {
      debugPrint('[WindowsRawPrinter] listPrinters hatası: $e');
      return const [];
    }
  }

  /// Seçili Windows yazıcısına `winspool.lib` (`OpenPrinterW` -> `StartDocPrinterW(RAW)` -> `WritePrinter`)
  /// ile doğrudan ham TSPL baytlarını gönderir.
  static Future<RawPrintAttemptResult> sendRawBytes({
    required String printerName,
    required Uint8List bytes,
    String documentName = 'ON-PAR TSPL Etiket',
  }) async {
    if (!isSupportedPlatform) {
      return RawPrintAttemptResult(
        ok: false,
        printerName: printerName,
        stage: 'platform',
        errorMessage: 'Yalnızca Windows masaüstünde desteklenir',
      );
    }
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'sendRawBytes',
        <String, Object>{
          'printerName': printerName.trim(),
          'documentName': documentName,
          'bytes': bytes,
        },
      );
      if (raw == null) {
        return RawPrintAttemptResult(
          ok: false,
          printerName: printerName,
          stage: 'null_response',
          errorMessage: 'Native yazıcı kanalından yanıt alınamadı',
        );
      }
      return RawPrintAttemptResult.fromMap(
        raw,
        fallbackPrinterName: printerName,
      );
    } catch (e) {
      return RawPrintAttemptResult(
        ok: false,
        printerName: printerName,
        stage: 'channel_exception',
        errorMessage: e.toString(),
      );
    }
  }
}
