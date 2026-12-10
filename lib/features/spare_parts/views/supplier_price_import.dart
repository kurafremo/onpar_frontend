import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/services/windows_raw_printer.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../providers/price_approvals_provider.dart';
import '../repositories/erp_admin_repository.dart';

final _tl = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');

String _money(Object? v) {
  final d = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  return d == null ? '-' : _tl.format(d);
}

/// "Toptancı Excel / CSV Fiyat Listesi Yükle": dosya seç → önizle → Onay Masası'na öner.
Future<void> showSupplierPriceImport(BuildContext context, WidgetRef ref) async {
  if (!WindowsRawPrinter.isSupportedPlatform) {
    AppSnackBar.showWarning(context, 'Toptancı listesi yükleme Windows masaüstü uygulamasında kullanılabilir.');
    return;
  }
  final path = await WindowsRawPrinter.pickOpenFile(title: 'Toptancı Fiyat Listesi Seç (.csv / .xlsx)');
  if (path == null || !context.mounted) return;
  List<int> bytes;
  try {
    bytes = await File(path).readAsBytes();
  } catch (e) {
    if (context.mounted) AppSnackBar.showError(context, 'Dosya okunamadı: $e');
    return;
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _SupplierImportDialog(bytes: bytes, filename: p.basename(path)),
  );
}

class _SupplierImportDialog extends ConsumerStatefulWidget {
  const _SupplierImportDialog({required this.bytes, required this.filename});

  final List<int> bytes;
  final String filename;

  @override
  ConsumerState<_SupplierImportDialog> createState() => _SupplierImportDialogState();
}

class _SupplierImportDialogState extends ConsumerState<_SupplierImportDialog> {
  final _supplier = TextEditingController();
  final _discount = TextEditingController();
  final _oemCol = TextEditingController();
  final _priceCol = TextEditingController();
  Map<String, dynamic>? _result;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _supplier.dispose();
    _discount.dispose();
    _oemCol.dispose();
    _priceCol.dispose();
    super.dispose();
  }

  Future<void> _run({required bool preview}) async {
    if (_busy) return;
    final disc = double.tryParse(_discount.text.trim().replaceAll(',', '.'));
    if (_discount.text.trim().isNotEmpty && (disc == null || disc < 0 || disc >= 100)) {
      setState(() => _error = 'İskonto 0–99 arasında olmalı.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await ref.read(erpAdminRepositoryProvider).importSupplierPriceList(
            bytes: widget.bytes,
            filename: widget.filename,
            supplierName: _supplier.text.trim(),
            discountPercent: disc,
            oemColumn: _oemCol.text.trim(),
            priceColumn: _priceCol.text.trim(),
            preview: preview,
          );
      if (!mounted) return;
      if (!preview) {
        await ref.read(pendingApprovalsProvider.notifier).refresh();
        if (!mounted) return;
        Navigator.pop(context);
        AppSnackBar.showSuccess(
          context,
          '${res['proposed_count'] ?? 0} ürün Fiyat Onay Masası\'na önerildi '
          '(${res['saved_rows'] ?? 0} satır kaydedildi).',
        );
        return;
      }
      setState(() => _result = res);
    } catch (e) {
      if (mounted) setState(() => _error = DioErrorHandler.getErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final matches = (r?['matches'] is List ? r!['matches'] as List : const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final proposeCount = (r?['propose_count'] as num?)?.toInt() ?? 0;
    return AlertDialog(
      icon: const Icon(Icons.upload_file_rounded, color: AppColors.accentBlue, size: 30),
      title: Text('Toptancı Fiyat Listesi • ${widget.filename}'),
      content: SizedBox(
        width: 760,
        height: r == null ? null : 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                SizedBox(
                  width: 220,
                  child: TextField(
                    controller: _supplier,
                    decoration: const InputDecoration(labelText: 'Tedarikçi (Başbuğ, Martaş...)', isDense: true),
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: TextField(
                    controller: _discount,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'İskonto %', isDense: true),
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: TextField(
                    controller: _oemCol,
                    decoration: const InputDecoration(labelText: 'OEM sütunu (ops.)', isDense: true),
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: TextField(
                    controller: _priceCol,
                    decoration: const InputDecoration(labelText: 'Fiyat sütunu (ops.)', isDense: true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Sütunlar başlıklardan otomatik bulunur; bulunamazsa başlık adını yazın. '
              'Alış fiyatı doğrudan değişmez — fiyatı farklı ürünler onay masasına önerilir.',
              style: TextStyle(fontSize: 11.5),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: AppColors.dangerRed, fontWeight: FontWeight.w700)),
            ],
            if (r != null) ...[
              const Divider(height: 18),
              Text(
                'Eşleme: OEM="${r['mapping']?['oem'] ?? '-'}", Fiyat="${r['mapping']?['price'] ?? '-'}"'
                ', Marka="${r['mapping']?['brand'] ?? '-'}"  •  Fiyat tipi: ${r['price_type'] == 'LIST' ? 'Liste' : 'Alış'}',
                style: const TextStyle(fontSize: 12),
              ),
              Text(
                '${r['total_rows']} satır • ${r['matched_count']} stok eşleşmesi • $proposeCount öneri • '
                '${r['equivalent_count']} muadil (farklı marka) • ${r['same_count']} aynı fiyat • '
                '${r['unmatched_count']} eşleşmeyen • ${r['skipped_rows']} atlanan',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: matches.isEmpty
                    ? const Center(child: Text('Stoktaki ürünlerle OEM eşleşmesi bulunamadı.'))
                    : ListView.separated(
                        itemCount: matches.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) => _matchTile(matches[i]),
                      ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Kapat')),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _run(preview: true),
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.preview_rounded, size: 18),
          label: const Text('Önizle / Eşleştir'),
        ),
        FilledButton.icon(
          onPressed: _busy || r == null || proposeCount == 0 ? null : () => _run(preview: false),
          icon: const Icon(Icons.fact_check_rounded, size: 18),
          label: Text('Onay Masasına Öner ($proposeCount)'),
        ),
      ],
    );
  }

  Widget _matchTile(Map<String, dynamic> m) {
    final action = (m['action'] ?? '').toString();
    final (label, color) = switch (action) {
      'PROPOSE' => ('ÖNERİLECEK', AppColors.energeticOrange),
      'SAME' => ('AYNI FİYAT', AppColors.successGreen),
      _ => ('MUADİL / FARKLI MARKA', AppColors.accentBlue),
    };
    final change = m['change_percent'] is num ? (m['change_percent'] as num).toDouble() : null;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(
        '${m['name']}  •  ${m['oem_code']}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        'Stok markası: ${m['part_brand'] ?? '-'}  •  Liste markası: ${m['supplier_brand'] ?? '-'}  •  '
        'Mevcut alış: ${_money(m['current_buy_price'])}',
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '${_money(m['supplier_price'])}${change != null ? '  (${change >= 0 ? '+' : ''}%${change.toStringAsFixed(1)})' : ''}',
            style: TextStyle(fontWeight: FontWeight.w800, color: color),
          ),
          Text(label, style: TextStyle(fontSize: 10.5, color: color, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
