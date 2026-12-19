import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/services/windows_raw_printer.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../models/purchase_invoice_model.dart';
import '../providers/supplier_provider.dart';
import '../repositories/purchase_invoice_repository.dart';
import 'purchase_invoice_detail_page.dart';

final _tl = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
final _day = DateFormat('dd.MM.yyyy');

Color invoiceStatusColor(InvoiceStatus s) => switch (s) {
      InvoiceStatus.draft => AppColors.warningAmber,
      InvoiceStatus.approved => AppColors.successGreen,
      InvoiceStatus.rejected => AppColors.textMuted,
      InvoiceStatus.reverted => AppColors.dangerRed,
    };

/// Fatura İçe Aktarma & Stok Onay: yüklenen faturalar ve yükleme.
class PurchaseInvoicesPage extends ConsumerStatefulWidget {
  const PurchaseInvoicesPage({super.key});

  @override
  ConsumerState<PurchaseInvoicesPage> createState() => _PurchaseInvoicesPageState();
}

class _PurchaseInvoicesPageState extends ConsumerState<PurchaseInvoicesPage> {
  InvoiceStatus? _filter;
  int? _supplierId;
  bool _uploading = false;

  Future<void> _open(int id) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => PurchaseInvoiceDetailPage(invoiceId: id)),
    );
    if (mounted) ref.invalidate(purchaseInvoicesProvider);
  }

  Future<void> _upload() async {
    if (_uploading) return;
    if (!WindowsRawPrinter.isSupportedPlatform) {
      AppSnackBar.showWarning(context, 'Fatura yükleme Windows masaüstü uygulamasında kullanılabilir.');
      return;
    }
    final path = await WindowsRawPrinter.pickOpenFile(
      title: 'Fatura Seç (.xml / .pdf / .jpg / .png)',
      kind: 'invoice',
    );
    if (path == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final invoice = await ref.read(purchaseInvoiceRepositoryProvider).upload(
            bytes: await File(path).readAsBytes(),
            filename: p.basename(path),
            supplierId: _supplierId,
          );
      if (mounted) await _open(invoice.id);
    } on DuplicateInvoiceException catch (e) {
      if (mounted) await _showDuplicate(e);
    } on FileSystemException {
      if (mounted) AppSnackBar.showError(context, 'Dosya okunamadı.');
    } catch (e) {
      if (mounted) AppSnackBar.showError(context, DioErrorHandler.getErrorMessage(e));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _showDuplicate(DuplicateInvoiceException e) async {
    final open = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.content_copy_rounded, color: AppColors.warningAmber, size: 30),
        title: const Text('Bu fatura zaten yüklü'),
        content: Text(e.message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Kapat')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Mevcut Faturayı Aç')),
        ],
      ),
    );
    if (open == true && mounted) await _open(e.existingId);
  }

  @override
  Widget build(BuildContext context) {
    final invoices = ref.watch(purchaseInvoicesProvider);
    final suppliers = ref.watch(supplierProvider).value ?? const [];
    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Fatura İçe Aktarma & Stok Onay'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Yenile',
            onPressed: () => ref.invalidate(purchaseInvoicesProvider),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                DropdownMenu<int?>(
                  width: 300,
                  enableFilter: true,
                  requestFocusOnTap: true,
                  label: const Text('Tedarikçi (isteğe bağlı)'),
                  initialSelection: _supplierId,
                  onSelected: (v) => setState(() => _supplierId = v),
                  dropdownMenuEntries: [
                    const DropdownMenuEntry(value: null, label: 'Faturadan bul'),
                    for (final s in suppliers)
                      if (int.tryParse(s.id ?? '') case final id?) DropdownMenuEntry(value: id, label: s.name),
                  ],
                ),
                FilledButton.icon(
                  onPressed: _uploading ? null : _upload,
                  icon: _uploading
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.upload_file_rounded, size: 18),
                  label: Text(_uploading ? 'Fatura okunuyor...' : 'Fatura Yükle (XML / PDF / Fotoğraf)'),
                ),
                Text(
                  'En güvenilir kaynak e-Fatura XML dosyasıdır. Siz onaylamadan stok ve alış fiyatı değişmez.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary(context)),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final f in <InvoiceStatus?>[null, ...InvoiceStatus.values])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(f?.label ?? 'TÜMÜ', style: const TextStyle(fontSize: 12)),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: invoices.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => StateFeedbackWidget.empty(
                icon: Icons.error_outline_rounded,
                title: 'Faturalar alınamadı',
                message: DioErrorHandler.getErrorMessage(e),
                actionLabel: 'Tekrar Dene',
                onAction: () => ref.invalidate(purchaseInvoicesProvider),
              ),
              data: (all) {
                final rows = _filter == null ? all : all.where((e) => e.status == _filter).toList();
                if (rows.isEmpty) {
                  return StateFeedbackWidget.empty(
                    icon: Icons.receipt_long_outlined,
                    title: 'Fatura yok',
                    message: 'Tedarikçi faturasını XML, PDF veya fotoğraf olarak yükleyin.',
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, i) => _tile(rows[i]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(PurchaseInvoice inv) => Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          onTap: () => _open(inv.id),
          leading: Icon(
            switch (inv.sourceType) {
              'XML' => Icons.code_rounded,
              'PDF' => Icons.picture_as_pdf_outlined,
              _ => Icons.photo_camera_outlined,
            },
            color: AppColors.accentBlue,
          ),
          title: Text(
            '${inv.supplierName ?? 'Tedarikçi belirsiz'}  •  ${inv.invoiceNo ?? 'No okunamadı'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text([
            if (inv.invoiceDate != null) _day.format(inv.invoiceDate!),
            if (inv.payableTotal != null)
              inv.currency == 'TRY' ? _tl.format(inv.payableTotal) : '${inv.payableTotal} ${inv.currency}',
            ?inv.fileName,
          ].join('  •  ')),
          trailing: ErpStatusBadge(label: inv.status.label, color: invoiceStatusColor(inv.status)),
        ),
      );
}
