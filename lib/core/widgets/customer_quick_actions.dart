import 'package:flutter/material.dart';

import '../network/dio_error_handler.dart';
import '../constants/app_colors.dart';

/// Cari / servis müşterisi liste satırları için ortak hızlı Düzenle formu alanları.
class CustomerQuickFormValues {
  const CustomerQuickFormValues({
    required this.name,
    this.phone,
    this.companyName,
    this.taxNumber,
    this.taxOffice,
    this.address,
    this.notes,
  });

  final String name;
  final String? phone;
  final String? companyName;
  final String? taxNumber;
  final String? taxOffice;
  final String? address;
  final String? notes;
}

/// Hızlı düzenleme diyaloğu. [onSave] hata fırlatırsa mesaj diyalogda gösterilir; başarıda `true` döner.
Future<bool> showCustomerQuickEditDialog(
  BuildContext context, {
  required String title,
  required CustomerQuickFormValues initial,
  required Future<void> Function(CustomerQuickFormValues values) onSave,
  bool showNotes = false,
}) async {
  final formKey = GlobalKey<FormState>();
  final name = TextEditingController(text: initial.name);
  final phone = TextEditingController(text: initial.phone ?? '');
  final company = TextEditingController(text: initial.companyName ?? '');
  final taxNo = TextEditingController(text: initial.taxNumber ?? '');
  final taxOffice = TextEditingController(text: initial.taxOffice ?? '');
  final address = TextEditingController(text: initial.address ?? '');
  final notes = TextEditingController(text: initial.notes ?? '');
  var saving = false;
  String? error;

  String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dCtx) => StatefulBuilder(
      builder: (sCtx, setState) => AlertDialog(
        icon: const Icon(Icons.edit_rounded, color: AppColors.accentBlue),
        title: Text(title),
        content: SizedBox(
          width: 460,
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: name,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'Ad Soyad / Ünvan *', isDense: true),
                    validator: (v) => (v ?? '').trim().length < 2 ? 'Ad en az 2 karakter olmalı' : null,
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: phone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Telefon', isDense: true),
                    validator: (v) {
                      final digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
                      if (digits.isEmpty) return null;
                      return digits.length < 10 || digits.length > 13 ? 'Geçerli bir telefon girin' : null;
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: company,
                    decoration: const InputDecoration(labelText: 'Firma Adı', isDense: true),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: taxNo,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Vergi / TC No', isDense: true),
                          validator: (v) {
                            final t = (v ?? '').trim();
                            if (t.isEmpty) return null;
                            return RegExp(r'^\d{10,11}$').hasMatch(t) ? null : '10-11 hane';
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          controller: taxOffice,
                          decoration: const InputDecoration(labelText: 'Vergi Dairesi', isDense: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: address,
                    decoration: const InputDecoration(labelText: 'Adres', isDense: true),
                  ),
                  if (showNotes) ...[
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: notes,
                      maxLines: 2,
                      decoration: const InputDecoration(labelText: 'Not', isDense: true),
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(error!, style: const TextStyle(color: AppColors.dangerRed, fontWeight: FontWeight.w700)),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: saving ? null : () => Navigator.pop(dCtx, false), child: const Text('Vazgeç')),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    if (!formKey.currentState!.validate()) return;
                    setState(() {
                      saving = true;
                      error = null;
                    });
                    try {
                      await onSave(CustomerQuickFormValues(
                        name: name.text.trim(),
                        phone: opt(phone),
                        companyName: opt(company),
                        taxNumber: opt(taxNo),
                        taxOffice: opt(taxOffice),
                        address: opt(address),
                        notes: opt(notes),
                      ));
                      if (dCtx.mounted) Navigator.pop(dCtx, true);
                    } catch (e) {
                      setState(() {
                        saving = false;
                        error = DioErrorHandler.getErrorMessage(e);
                      });
                    }
                  },
            child: saving
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Kaydet'),
          ),
        ],
      ),
    ),
  );
  for (final c in [name, phone, company, taxNo, taxOffice, address, notes]) {
    c.dispose();
  }
  return ok == true;
}

/// Silme onayı. [blockedReason] doluysa silme butonu gösterilmez (örn. açık bakiye).
Future<bool> confirmCustomerQuickDelete(
  BuildContext context, {
  required String name,
  String? blockedReason,
  String body = 'Geçmiş kayıtlar korunur, müşteri listelerde görünmez. Onaylıyor musunuz?',
}) async {
  final blocked = blockedReason != null;
  final ok = await showDialog<bool>(
    context: context,
    builder: (dCtx) => AlertDialog(
      icon: Icon(
        blocked ? Icons.lock_outline_rounded : Icons.person_remove_rounded,
        color: blocked ? AppColors.warningAmber : AppColors.dangerRed,
      ),
      title: Text(blocked ? 'Silinemez' : 'Müşteriyi Sil'),
      content: Text(blocked ? '"$name": $blockedReason' : '"$name" silinecek. $body'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dCtx, false), child: Text(blocked ? 'Kapat' : 'Vazgeç')),
        if (!blocked)
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.dangerRed, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('Evet, Sil'),
          ),
      ],
    ),
  );
  return ok == true;
}
