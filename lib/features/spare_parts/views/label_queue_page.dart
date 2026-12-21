import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_error_handler.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/hardware_barcode_service.dart';
import '../../../core/services/hardware_feedback.dart';
import '../../../core/services/printer_service.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/thermal_connection_mode_selector.dart';
import '../models/spare_part_model.dart';
import '../providers/label_queue_provider.dart';
import '../providers/spare_part_provider.dart';
import 'add_part_page.dart';

/// MAL KABUL — TOPLU ETİKET KUYRUĞU
///
/// Gelen koli/parti açılırken parçalar art arda okutulur: her okutma kuyruğa +1 ekler.
/// "Hepsini Bas" tüm satırları sırayla termal yazıcıya gönderir; her satırda hangi
/// motor/hedefin (Ethernet IP, USB Spooler, PDF/GDI) kullanıldığı görünür.
/// İsteğe bağlı "Stoğa da ekle" her satır için stoğu bir kez artırır.
class LabelQueuePage extends ConsumerStatefulWidget {
  const LabelQueuePage({super.key});

  @override
  ConsumerState<LabelQueuePage> createState() => _LabelQueuePageState();
}

class _LabelQueuePageState extends ConsumerState<LabelQueuePage> {
  VoidCallback? _unregisterBarcodeHandler;
  bool _isPrinting = false;
  bool _addToStock = true;
  int _done = 0;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    _unregisterBarcodeHandler = HardwareBarcodeService().registerScopedHandler(
      debugLabel: 'Toplu Etiket Kuyruğu',
      contextGetter: () => context,
      onBarcode: (code) async {
        if (!mounted || _isPrinting) return _isPrinting;
        await _addScannedCode(code);
        return true;
      },
    );
  }

  @override
  void dispose() {
    _unregisterBarcodeHandler?.call();
    super.dispose();
  }

  Future<SparePart?> _lookup(String code) async {
    final lower = code.trim().toLowerCase();
    final canonical = HardwareBarcodeService.canonicalAlphanumericKey(code);
    for (final p in ref.read(sparePartsProvider).value ?? const <SparePart>[]) {
      final b = p.barcode?.trim().toLowerCase();
      final o = p.oemCode?.trim().toLowerCase();
      if (b == lower || o == lower) return p;
      if (canonical.length >= 4 &&
          (HardwareBarcodeService.canonicalAlphanumericKey(p.barcode) ==
                  canonical ||
              HardwareBarcodeService.canonicalAlphanumericKey(p.oemCode) ==
                  canonical)) {
        return p;
      }
    }
    return ref.read(sparePartRepositoryProvider).getPartByBarcode(code.trim());
  }

  Future<void> _addScannedCode(String code) async {
    SparePart? part;
    try {
      part = await _lookup(code);
    } on TimeoutException {
      HardwareFeedback.error();
      if (mounted) {
        AppSnackBar.showWarning(context, 'Sunucu 3 sn içinde yanıt vermedi: $code');
      }
      return;
    } catch (e) {
      HardwareFeedback.error();
      if (mounted) AppSnackBar.showError(context, 'Barkod sorgulanamadı: ${DioErrorHandler.getErrorMessage(e)}');
      return;
    }
    if (!mounted) return;
    if (part == null) {
      HardwareFeedback.error();
      AppSnackBar.showWarning(
        context,
        'Kayıtsız Ürün: $code — Yeni Parça formu açıldı (kaydettikten sonra tekrar okutun).',
      );
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => AddPartPage(initialBarcode: code)),
      );
      return;
    }
    final qty = ref.read(labelQueueProvider.notifier).add(part);
    HardwareFeedback.success();
    AppSnackBar.showSuccess(context, '${part.name} kuyrukta ($qty adet)');
  }

  String _barcodeFor(SparePart p) {
    if (p.barcode?.trim().isNotEmpty ?? false) return p.barcode!.trim();
    if (p.oemCode?.trim().isNotEmpty ?? false) return p.oemCode!.trim();
    if (p.id?.trim().isNotEmpty ?? false) {
      return 'ONPAR-${p.id!.trim().padLeft(6, '0')}';
    }
    return 'ONPAR-000001';
  }

  Future<void> _printAll() async {
    final items = ref
        .read(labelQueueProvider)
        .where((e) => e.status != LabelQueueStatus.printed)
        .toList();
    if (items.isEmpty || _isPrinting) return;
    final notifier = ref.read(labelQueueProvider.notifier);
    final settings = ref.read(dualPrinterSettingsProvider);
    final spec = settings.activeLabelSpec;

    setState(() {
      _isPrinting = true;
      _done = 0;
      _total = items.length;
    });
    HardwareBarcodeService().isGlobalModalSuppressed = true;
    int okCount = 0;
    try {
      for (final item in items) {
        if (!mounted) break;
        notifier.update(item.key, (e) => e.copyWith(status: LabelQueueStatus.printing));
        final p = item.part;
        bool ok = false;
        try {
          ok = await PrinterService.printThermalLabelDirect(
            settings: settings,
            spec: spec,
            partName: p.name,
            oemCode: p.oemCode ?? '-',
            barcodeData: _barcodeFor(p),
            brand: p.brand ?? 'Belirtilmemis',
            compatibleVehicles: p.compatibleVehicles.isNotEmpty
                ? p.compatibleVehicles.join(', ')
                : 'Genel',
            location: p.location,
            sellPrice: p.sellPrice,
            showPrice: settings.showPriceOnLabel,
            quantity: item.quantity,
          );
        } catch (e) {
          debugPrint('[LabelQueue] Baskı istisnası: $e');
        }
        final report = PrinterService.lastPrintReport;
        bool stockAdded = item.stockAdded;
        if (_addToStock && !item.stockAdded && p.id != null) {
          stockAdded = await _addStock(p, item.quantity);
        }
        if (ok) okCount++;
        notifier.update(
          item.key,
          (e) => e.copyWith(
            status: ok ? LabelQueueStatus.printed : LabelQueueStatus.failed,
            resultText: ok
                ? '${report?.transportUsed ?? 'Termal'} → ${report?.target ?? '-'}'
                : (report?.attemptLogs.isNotEmpty ?? false)
                    ? report!.attemptLogs.last
                    : 'Yazıcıya ulaşılamadı',
            stockAdded: stockAdded,
          ),
        );
        if (mounted) setState(() => _done++);
      }
    } finally {
      HardwareBarcodeService().isGlobalModalSuppressed = false;
      if (mounted) setState(() => _isPrinting = false);
    }
    if (!mounted) return;
    if (okCount == items.length) {
      AppSnackBar.showSuccess(context, '$okCount satırın etiketi basıldı.');
    } else {
      AppSnackBar.showWarning(
        context,
        '${items.length - okCount} satır basılamadı; kırmızı satırları kontrol edip tekrar deneyin.',
      );
    }
  }

  Future<bool> _addStock(SparePart part, int qty) async {
    try {
      final fresh = await ref.read(sparePartRepositoryProvider).getPartByBarcode(
                _barcodeFor(part),
              ) ??
          part;
      await ref
          .read(sparePartsProvider.notifier)
          .updatePart(fresh.copyWith(stockQuantity: fresh.stockQuantity + qty));
      return true;
    } catch (e) {
      debugPrint('[LabelQueue] Stok artışı başarısız: $e');
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(labelQueueProvider);
    final pendingCount =
        items.where((e) => e.status != LabelQueueStatus.printed).length;
    final totalLabels = items.fold<int>(0, (s, e) => s + e.quantity);
    final spec = ref.watch(dualPrinterSettingsProvider).activeLabelSpec;

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Toplu Etiket Kuyruğu (Mal Kabul)'),
        actions: [
          if (items.any((e) => e.status == LabelQueueStatus.printed))
            TextButton.icon(
              onPressed: _isPrinting
                  ? null
                  : ref.read(labelQueueProvider.notifier).removePrinted,
              icon: const Icon(Icons.done_all_rounded, size: 18),
              label: const Text('Basılanları Temizle'),
            ),
          IconButton(
            tooltip: 'Kuyruğu boşalt',
            onPressed: (_isPrinting || items.isEmpty)
                ? null
                : ref.read(labelQueueProvider.notifier).clear,
            icon: const Icon(Icons.delete_sweep_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            color: AppColors.surface(context),
            child: Wrap(
              spacing: 14,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const ThermalConnectionModeSelector(compact: true),
                Text(
                  'Etiket: ${spec.sizeLabel}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary(context),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      value: _addToStock,
                      onChanged: _isPrinting
                          ? null
                          : (v) => setState(() => _addToStock = v),
                    ),
                    const Text('Stoğa da ekle (mal kabul)'),
                  ],
                ),
              ],
            ),
          ),
          if (_isPrinting)
            LinearProgressIndicator(value: _total == 0 ? null : _done / _total),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Barkod okuyucuyla parçaları art arda okutun.\n'
                        'Her okutma kuyruğa 1 adet ekler; aynı parça tekrar okutulursa adet artar.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) => _buildRow(ctx, items[i]),
                  ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              onPressed: (_isPrinting || pendingCount == 0) ? null : _printAll,
              icon: _isPrinting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.print_rounded),
              label: Text(
                _isPrinting
                    ? 'Basılıyor ($_done / $_total)...'
                    : 'Hepsini Bas ($pendingCount satır, $totalLabels etiket)',
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.energeticOrange,
                foregroundColor: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRow(BuildContext context, LabelQueueItem item) {
    final notifier = ref.read(labelQueueProvider.notifier);
    final (Color color, IconData icon) = switch (item.status) {
      LabelQueueStatus.pending => (AppColors.textTertiary(context), Icons.schedule_rounded),
      LabelQueueStatus.printing => (AppColors.accentBlue, Icons.print_rounded),
      LabelQueueStatus.printed => (AppColors.successGreen, Icons.check_circle_rounded),
      LabelQueueStatus.failed => (AppColors.dangerRed, Icons.error_rounded),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.part.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                Text(
                  [
                    _barcodeFor(item.part),
                    if (item.stockAdded) 'stoğa eklendi',
                    ?item.resultText,
                  ].join(' • '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: item.status == LabelQueueStatus.failed
                        ? AppColors.dangerRed
                        : AppColors.textSecondary(context),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Azalt',
            onPressed: _isPrinting || item.quantity <= 1
                ? null
                : () => notifier.setQuantity(item.key, item.quantity - 1),
            icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
          ),
          SizedBox(
            width: 34,
            child: Text(
              '${item.quantity}',
              textAlign: TextAlign.center,
              style: ErpTheme.tabular(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary(context),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Artır',
            onPressed: _isPrinting
                ? null
                : () => notifier.setQuantity(item.key, item.quantity + 1),
            icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
          ),
          IconButton(
            tooltip: 'Kuyruktan çıkar',
            onPressed: _isPrinting ? null : () => notifier.remove(item.key),
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}
