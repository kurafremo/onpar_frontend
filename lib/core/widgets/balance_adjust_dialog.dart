import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../constants/app_colors.dart';
import '../network/dio_error_handler.dart';
import '../utils/erp_discount.dart';
import '../utils/snackbar_utils.dart';

/// Patron: "Cari Bakiye Düzelt (Borç/Alacak Ayarla)" diyaloğu.
///
/// Yeni bakiye girilir (pozitif = müşteri borçlu, negatif = alacaklı); açıklama zorunludur.
/// [onSubmit] sunucuya `new_balance` + `note` gönderir. Başarılıysa `true` döner.
Future<bool> showBalanceAdjustDialog(
  BuildContext context, {
  required String customerName,
  required double currentBalance,
  required Future<void> Function(double newBalance, String note) onSubmit,
}) async {
  final currency = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
  final balanceCtrl = TextEditingController(text: currentBalance.toStringAsFixed(2));
  final noteCtrl = TextEditingController();
  var saving = false;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dCtx) => StatefulBuilder(
      builder: (dCtx, setD) {
        final nb = double.tryParse(balanceCtrl.text.replaceAll(',', '.'));
        final delta = nb == null ? null : round2(nb - currentBalance);
        return AlertDialog(
          icon: const Icon(Icons.balance_rounded, color: AppColors.accentBlue, size: 30),
          title: Text('Cari Bakiye Düzelt • $customerName'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Mevcut bakiye: ${currency.format(currentBalance)}'),
                const SizedBox(height: 12),
                TextField(
                  controller: balanceCtrl,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: const InputDecoration(
                    labelText: 'Yeni Bakiye (₺)',
                    helperText: 'Pozitif = müşteri borçlu, negatif = alacaklı',
                    isDense: true,
                  ),
                  onChanged: (_) => setD(() {}),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Açıklama (zorunlu)',
                    isDense: true,
                  ),
                ),
                if (delta != null && delta != 0) ...[
                  const SizedBox(height: 10),
                  Text(
                    delta > 0
                        ? 'Borçlandırma: +${currency.format(delta)}'
                        : 'Alacak / Borç düşümü: ${currency.format(delta)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: delta > 0 ? AppColors.dangerRed : AppColors.successGreen,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                const Text(
                  'Kasa etkilenmez; işlem denetim kaydına (eski/yeni bakiye + not) yazılır.',
                  style: TextStyle(fontSize: 11.5),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dCtx, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: saving || nb == null || delta == 0
                  ? null
                  : () async {
                      if (noteCtrl.text.trim().length < 3) {
                        AppSnackBar.showWarning(dCtx, 'Açıklama zorunludur (en az 3 karakter).');
                        return;
                      }
                      setD(() => saving = true);
                      try {
                        await onSubmit(nb, noteCtrl.text.trim());
                        if (dCtx.mounted) Navigator.pop(dCtx, true);
                      } catch (e) {
                        if (dCtx.mounted) {
                          setD(() => saving = false);
                          AppSnackBar.showError(dCtx, 'Kaydedilemedi: ${DioErrorHandler.getErrorMessage(e)}');
                        }
                      }
                    },
              child: Text(saving ? 'Kaydediliyor…' : 'Bakiyeyi Düzelt'),
            ),
          ],
        );
      },
    ),
  );
  return ok == true;
}
