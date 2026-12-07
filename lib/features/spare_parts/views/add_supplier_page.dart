// lib/features/spare_parts/views/add_supplier_page.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../models/supplier_model.dart';
import '../providers/supplier_provider.dart';

class AddSupplierPage extends ConsumerStatefulWidget {
  const AddSupplierPage({super.key});

  @override
  ConsumerState<AddSupplierPage> createState() => _AddSupplierPageState();
}

class _AddSupplierPageState extends ConsumerState<AddSupplierPage> {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _contactPersonController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _taxNumberController = TextEditingController();
  final _taxOfficeController = TextEditingController();
  final _bankNameController = TextEditingController();
  final _ibanController = TextEditingController();
  final _balanceController = TextEditingController();
  final _addressController = TextEditingController();
  final _notesController = TextEditingController();

  bool _isLoading = false;

  @override
  void dispose() {
    _nameController.dispose();
    _contactPersonController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _taxNumberController.dispose();
    _taxOfficeController.dispose();
    _bankNameController.dispose();
    _ibanController.dispose();
    _balanceController.dispose();
    _addressController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _submitForm() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final double initBalance = double.tryParse(
            _balanceController.text.trim().replaceAll(',', '.'),
          ) ??
          0.0;

      final newSupplier = Supplier(
        name: _nameController.text.trim(),
        contactPerson: _contactPersonController.text.trim().isNotEmpty
            ? _contactPersonController.text.trim()
            : null,
        phone: _phoneController.text.trim().isNotEmpty
            ? _phoneController.text.trim()
            : null,
        email: _emailController.text.trim().isNotEmpty
            ? _emailController.text.trim()
            : null,
        taxNumber: _taxNumberController.text.trim().isNotEmpty
            ? _taxNumberController.text.trim()
            : null,
        taxOffice: _taxOfficeController.text.trim().isNotEmpty
            ? _taxOfficeController.text.trim()
            : null,
        bankName: _bankNameController.text.trim().isNotEmpty
            ? _bankNameController.text.trim()
            : null,
        iban: _ibanController.text.trim().isNotEmpty
            ? _ibanController.text.trim()
            : null,
        balance: initBalance,
        address: _addressController.text.trim().isNotEmpty
            ? _addressController.text.trim()
            : null,
        notes: _notesController.text.trim().isNotEmpty
            ? _notesController.text.trim()
            : null,
      );

      await ref.read(supplierProvider.notifier).addSupplier(newSupplier);

      if (mounted) {
        AppSnackBar.showSuccess(
          context,
          'Tedarikçi cari kartı başarıyla kaydedildi!',
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          'Tedarikçi eklenemedi: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  InputDecoration _dec(BuildContext context, String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: AppColors.textSecondary(context), size: 18),
    );
  }

  Widget _responsivePair(bool twoCols, Widget left, Widget right) {
    if (!twoCols) {
      return Column(
        children: [
          left,
          const SizedBox(height: 12),
          right,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: left),
        const SizedBox(width: 12),
        Expanded(child: right),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Yeni Tedarikçi Ekle'),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final twoCols = constraints.maxWidth >= 600;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 840),
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.surface(context),
                    borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                    border: Border.all(color: AppColors.border(context)),
                  ),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Kurumsal Tedarikçi & Cari Bilgileri',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _nameController,
                          decoration: _dec(
                            context,
                            'Firma / Toptancı Adı *',
                            Icons.business_outlined,
                          ),
                          validator: (val) =>
                              val == null || val.trim().isEmpty
                                  ? 'Firma adı zorunludur'
                                  : null,
                        ),
                        const SizedBox(height: 12),
                        _responsivePair(
                          twoCols,
                          TextFormField(
                            controller: _contactPersonController,
                            decoration: _dec(
                              context,
                              'İlgili Kişi',
                              Icons.person_outline_rounded,
                            ),
                          ),
                          TextFormField(
                            controller: _phoneController,
                            keyboardType: TextInputType.phone,
                            style: ErpTheme.tabular(
                              fontSize: 13.5,
                              color: AppColors.textPrimary(context),
                            ),
                            decoration: _dec(
                              context,
                              'Telefon Numarası',
                              Icons.phone_outlined,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        _responsivePair(
                          twoCols,
                          TextFormField(
                            controller: _bankNameController,
                            decoration: _dec(
                              context,
                              'Banka Adı',
                              Icons.account_balance_outlined,
                            ),
                          ),
                          TextFormField(
                            controller: _ibanController,
                            style: ErpTheme.tabular(
                              fontSize: 13.5,
                              color: AppColors.textPrimary(context),
                            ),
                            decoration: _dec(
                              context,
                              'IBAN (TR...)',
                              Icons.credit_card_outlined,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        _responsivePair(
                          twoCols,
                          TextFormField(
                            controller: _taxNumberController,
                            style: ErpTheme.tabular(
                              fontSize: 13.5,
                              color: AppColors.textPrimary(context),
                            ),
                            decoration: _dec(
                              context,
                              'Vergi No (VKN)',
                              Icons.badge_outlined,
                            ),
                          ),
                          TextFormField(
                            controller: _taxOfficeController,
                            decoration: _dec(
                              context,
                              'Vergi Dairesi',
                              Icons.location_city_outlined,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        _responsivePair(
                          twoCols,
                          TextFormField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            decoration: _dec(
                              context,
                              'E-Posta Adresi',
                              Icons.email_outlined,
                            ),
                          ),
                          TextFormField(
                            controller: _balanceController,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: ErpTheme.tabular(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(context),
                            ),
                            decoration: _dec(
                              context,
                              'Açılış Borcu (₺)',
                              Icons.currency_lira_rounded,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _addressController,
                          maxLines: 2,
                          decoration: _dec(
                            context,
                            'Adres / Lokasyon',
                            Icons.location_on_outlined,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _notesController,
                          maxLines: 2,
                          decoration: _dec(
                            context,
                            'Özel Notlar',
                            Icons.note_alt_outlined,
                          ),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          height: 44,
                          child: ElevatedButton.icon(
                            onPressed: _isLoading ? null : _submitForm,
                            icon: _isLoading
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.save_outlined, size: 18),
                            label: const Text('TEDARİKÇİYİ KAYDET'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
