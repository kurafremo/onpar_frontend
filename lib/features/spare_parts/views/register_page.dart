import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:on_par/core/utils/snackbar_utils.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/network/dio_error_handler.dart';
import '../providers/auth_provider.dart';

/// Patron: yeni personel hesabı ekranı (Ayarlar → Personel Yönetimi)
class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key});

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _pinController = TextEditingController();
  final _confirmPinController = TextEditingController();
  final _masterKeyController = TextEditingController();
  String _selectedRole = 'parts_sales';
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _obscureMasterKey = true;

  int _calculatePasswordScore(String pw) {
    if (pw.isEmpty) return 0;
    int score = 0;
    if (pw.length >= 6) score++;
    if (pw.length >= 10) score++;
    if (RegExp(r'[A-Z]').hasMatch(pw) && RegExp(r'[a-z]').hasMatch(pw)) score++;
    if (RegExp(r'\d').hasMatch(pw)) score++;
    if (RegExp(r'[!@#$%^&*(),.?":{}|<>_\-]').hasMatch(pw)) score++;
    return score;
  }

  Future<void> _register() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final masterKeyText = _masterKeyController.text.trim();
      await ref.read(authStateProvider.notifier).register(
            _usernameController.text,
            _pinController.text,
            masterKey: masterKeyText.isNotEmpty ? masterKeyText : null,
            selectedRole: _selectedRole,
          );

      if (mounted) {
        Navigator.pop(context, true);
        AppSnackBar.showSuccess(
          context,
          'Personel hesabı oluşturuldu. Kullanıcı adı ve şifresiyle giriş yapabilir.',
        );
      }
    } on DioException catch (e) {
      if (mounted) {
        final errorMessage =
            e.response?.data is Map && e.response?.data['detail'] != null
                ? e.response?.data['detail']
                : 'Kayıt sırasında bir hata oluştu (${e.response?.statusCode ?? "Ağ Hatası"})';
        AppSnackBar.showError(context, errorMessage.toString());
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, DioErrorHandler.getErrorMessage(e));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _pinController.dispose();
    _confirmPinController.dispose();
    _masterKeyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Yeni Personel'),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 840;
          if (isWide) {
            return Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Container(
                    padding: const EdgeInsets.all(40),
                    decoration: const BoxDecoration(
                      color: AppColors.corporateNavy,
                      border: Border(
                        right: BorderSide(color: Color(0xFF1E293B), width: 1),
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color:
                                AppColors.energeticOrange.withValues(alpha: 0.14),
                            borderRadius:
                                BorderRadius.circular(ErpTheme.cardRadius),
                            border: Border.all(
                              color: AppColors.energeticOrange
                                  .withValues(alpha: 0.35),
                            ),
                          ),
                          child: const Icon(
                            Icons.person_add_alt_1_rounded,
                            size: 22,
                            color: AppColors.energeticOrange,
                          ),
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          'Rol Tabanlı Kurumsal Hesap',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Personeller yalnızca yetkili oldukları çalışma alanlarına (OnPar Yedek Parça veya Toros Tamirhane) erişebilir. Yönetici hesapları sunucu doğrulamalı Patron Anahtarı ile oluşturulur.',
                          style: TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 13,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  flex: 6,
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(32),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: _buildFormCard(context),
                      ),
                    ),
                  ),
                ),
              ],
            );
          }

          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: _buildFormCard(context),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFormCard(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final pw = _pinController.text;
    final score = _calculatePasswordScore(pw);

    String strengthLabel = '';
    Color strengthColor = AppColors.textMuted;
    double strengthProgress = 0.0;
    if (pw.isNotEmpty) {
      if (score <= 2) {
        strengthLabel = 'Zayıf Şifre';
        strengthColor = AppColors.dangerRed;
        strengthProgress = 0.33;
      } else if (score == 3) {
        strengthLabel = 'Orta Seviye Şifre';
        strengthColor = AppColors.warningAmber;
        strengthProgress = 0.66;
      } else {
        strengthLabel = 'Güçlü Şifre';
        strengthColor = AppColors.successGreen;
        strengthProgress = 1.0;
      }
    }

    return Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context), width: 1),
      ),
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Yeni Personel Hesabı',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary(context),
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Personelin görev yapacağı çalışma alanını seçin ve güvenli bir şifre belirleyin.',
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary(context),
              ),
            ),
            const SizedBox(height: 20),

            TextFormField(
              controller: _usernameController,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Kullanıcı Adı',
                hintText: 'Örn: ahmet_usta',
                prefixIcon: Icon(Icons.badge_outlined, size: 18),
              ),
              validator: (value) {
                if (value == null || value.trim().length < 3) {
                  return 'Kullanıcı adı en az 3 karakter olmalıdır.';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),

            TextFormField(
              controller: _pinController,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.next,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Şifre',
                hintText: 'En az 6 karakter, harf ve rakam',
                prefixIcon: const Icon(Icons.lock_outline_rounded, size: 18),
                suffixIcon: IconButton(
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18,
                  ),
                ),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Lütfen bir şifre girin.';
                }
                final regex = RegExp(r'^(?=.*[a-zA-Z])(?=.*\d).{6,}$');
                if (!regex.hasMatch(value)) {
                  return 'En az 6 karakter olmalı, harf ve rakam içermelidir.';
                }
                return null;
              },
            ),
            if (pw.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: strengthProgress,
                        minHeight: 4,
                        backgroundColor: AppColors.border(context),
                        valueColor:
                            AlwaysStoppedAnimation<Color>(strengthColor),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    strengthLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: strengthColor,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),

            TextFormField(
              controller: _confirmPinController,
              obscureText: _obscureConfirm,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: 'Şifre Tekrar',
                hintText: 'Şifrenizi tekrar giriniz',
                prefixIcon: const Icon(Icons.lock_reset_rounded, size: 18),
                suffixIcon: IconButton(
                  onPressed: () =>
                      setState(() => _obscureConfirm = !_obscureConfirm),
                  icon: Icon(
                    _obscureConfirm
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18,
                  ),
                ),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Şifre tekrarı zorunludur.';
                }
                if (value != _pinController.text) {
                  return 'Girilen şifreler eşleşmiyor.';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),

            DropdownButtonFormField<String>(
              initialValue: _selectedRole,
              decoration: const InputDecoration(
                labelText: 'Çalışma Alanı / Görev',
                prefixIcon: Icon(Icons.work_outline_rounded, size: 18),
              ),
              items: const [
                DropdownMenuItem(
                  value: 'parts_sales',
                  child: Text('OnPar Yedek Parça Satış'),
                ),
                DropdownMenuItem(
                  value: 'mechanic',
                  child: Text('Toros Tamirhane Ustası'),
                ),
              ],
              onChanged: (val) {
                if (val != null) setState(() => _selectedRole = val);
              },
            ),
            const SizedBox(height: 12),

            TextFormField(
              controller: _masterKeyController,
              obscureText: _obscureMasterKey,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) {
                if (!_isLoading) _register();
              },
              decoration: InputDecoration(
                labelText: 'Patron Anahtarı (Opsiyonel)',
                hintText: 'Sadece Yönetici hesabı için giriniz',
                prefixIcon: const Icon(Icons.key_outlined, size: 18),
                suffixIcon: IconButton(
                  onPressed: () =>
                      setState(() => _obscureMasterKey = !_obscureMasterKey),
                  icon: Icon(
                    _obscureMasterKey
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 22),

            SizedBox(
              height: 44,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      isDark ? AppColors.energeticOrange : AppColors.corporateNavy,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
                  ),
                ),
                onPressed: _isLoading ? null : _register,
                child: _isLoading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Text(
                        'PERSONELİ EKLE',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
