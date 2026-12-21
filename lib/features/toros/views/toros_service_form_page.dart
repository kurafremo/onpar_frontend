import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/services/erp_pdf_helper.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_pdf_preview_page.dart';
import '../../spare_parts/providers/auth_provider.dart';

/// Kullanıcının görebileceği nüshalar: patron nüshası yalnız yöneticiye açıktır
/// (sunucu da admin olmayana 403 döner).
List<TorosPdfVariant> _allowedVariants(WidgetRef ref) =>
    (ref.watch(authStateProvider)?.isAdmin ?? false)
        ? TorosPdfVariant.values
        : const [TorosPdfVariant.customer];

/// Toros servis formu önizlemesi: müşteri ve patron nüshası arasında geçiş,
/// A4 yazdırma, kaydetme ve paylaşma ([ErpPdfPreviewPage]).
class TorosServiceFormPage extends ConsumerStatefulWidget {
  final int workOrderId;
  final TorosPdfVariant initialVariant;

  const TorosServiceFormPage({
    super.key,
    required this.workOrderId,
    this.initialVariant = TorosPdfVariant.customer,
  });

  @override
  ConsumerState<TorosServiceFormPage> createState() => _TorosServiceFormPageState();
}

class _TorosServiceFormPageState extends ConsumerState<TorosServiceFormPage> {
  /// Ekrandaki nüsha. Yalnız indirme başarılı olunca değişir; başlık ile içerik ayrışmaz.
  TorosPdfVariant? _shown;
  TorosPdfFile? _file;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final isAdmin = ref.read(authStateProvider)?.isAdmin ?? false;
    _load(isAdmin ? widget.initialVariant : TorosPdfVariant.customer);
  }

  Future<void> _load(TorosPdfVariant variant) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final file = await ErpPdfHelper.fetchTorosWorkOrderPdf(widget.workOrderId, variant);
      if (!mounted) return;
      setState(() {
        _shown = variant;
        _file = file;
      });
    } catch (e) {
      if (!mounted) return;
      final message = 'Servis formu oluşturulamadı: ${DioErrorHandler.getErrorMessage(e)}';
      if (_file == null) {
        setState(() => _error = message);
      } else {
        AppSnackBar.showError(context, message);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final variants = _allowedVariants(ref);
    final file = _file;
    final shown = _shown;
    if (file == null || shown == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Toros Servis Formu')),
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator(color: AppColors.corporateNavy)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(_error!, textAlign: TextAlign.center),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _load(TorosPdfVariant.customer),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Tekrar Dene'),
                    ),
                  ],
                ),
        ),
      );
    }

    return ErpPdfPreviewPage(
      key: ValueKey(shown),
      title: 'Toros Servis Formu — ${shown.shortLabel}',
      fileName: file.fileName,
      pdfBytes: file.bytes,
      header: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final variant in variants)
            ChoiceChip(
              label: Text(variant.label),
              selected: variant == shown,
              onSelected: _loading || variant == shown ? null : (_) => _load(variant),
            ),
          if (_loading)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      ),
    );
  }
}

/// İş emri ekranındaki servis formu düğmeleri.
class TorosServiceFormButtons extends ConsumerWidget {
  final ValueChanged<TorosPdfVariant> onSelected;

  const TorosServiceFormButtons({super.key, required this.onSelected});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final variant in _allowedVariants(ref))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SizedBox(
              height: 44,
              child: OutlinedButton.icon(
                onPressed: () => onSelected(variant),
                icon: Icon(
                  variant == TorosPdfVariant.owner
                      ? Icons.admin_panel_settings_outlined
                      : Icons.print_outlined,
                  size: 18,
                ),
                label: Text(
                  variant.label,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
