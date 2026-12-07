import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/network/dio_error_handler.dart';
import '../providers/auth_provider.dart';
import 'register_page.dart';

/// Kurumsal Endüstriyel Otomotiv ERP Giriş Ekranı
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _pinController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _rememberMe = true;

  @override
  void initState() {
    super.initState();
    _loadSavedPrefs();
  }

  Future<void> _loadSavedPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final remember = prefs.getBool('remember_me') ?? true;
      final lastUsername = prefs.getString('last_username');
      if (!mounted) return;
      setState(() {
        _rememberMe = remember;
        if (remember && lastUsername != null && lastUsername.isNotEmpty) {
          _usernameController.text = lastUsername;
        }
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      await ref
          .read(authStateProvider.notifier)
          .login(_usernameController.text, _pinController.text);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('remember_me', _rememberMe);
      if (_rememberMe) {
        await prefs.setString('last_username', _usernameController.text.trim());
      } else {
        await prefs.remove('last_username');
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
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 840;
          if (isWide) {
            return Row(
              children: [
                Expanded(
                  flex: 5,
                  child: _buildBrandShowcasePanel(),
                ),
                Expanded(
                  flex: 6,
                  child: Stack(
                    children: [
                      Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(32),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 420),
                            child: _buildFormCard(
                              context,
                              isDark: isDark,
                              showCompactHeader: false,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 16,
                        right: 16,
                        child: _buildThemeToggleButton(context),
                      ),
                    ],
                  ),
                ),
              ],
            );
          }

          return SafeArea(
            child: Stack(
              children: [
                Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: _buildFormCard(
                        context,
                        isDark: isDark,
                        showCompactHeader: true,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: _buildThemeToggleButton(context),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildThemeToggleButton(BuildContext context) {
    final isDarkMode = ref.watch(themeModeProvider) == ThemeMode.dark;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        minimumSize: Size.zero,
      ),
      onPressed: () => ref.read(themeModeProvider.notifier).toggleTheme(),
      icon: Icon(
        isDarkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
        size: 16,
      ),
      label: Text(
        isDarkMode ? 'Açık Tema' : 'Koyu Tema',
        style: const TextStyle(fontSize: 12),
      ),
    );
  }

  Widget _buildBrandShowcasePanel() {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.corporateNavy,
        border: Border(
          right: BorderSide(color: Color(0xFF1E293B), width: 1),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 44, vertical: 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                  border: Border.all(color: const Color(0xFF334155)),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.asset(
                    'assets/branding/onpar_logo_icon.png',
                    width: 44,
                    height: 44,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.precision_manufacturing_rounded,
                      color: AppColors.energeticOrange,
                      size: 36,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ON-PAR & TOROS',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                    Text(
                      'Endüstriyel Otomotiv ERP Sistemi',
                      style: TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 36),
          const Text(
            'Yedek Parça, Oto Servis ve Çift Kasa Finans Tek Çatı Altında.',
            style: TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'OnPar Yedek Parça envanteri ile Toros Tamirhane iş emirlerini gerçek zamanlı stok düşümü, atomik çift kasa virman ve A4/termal baskı mimarisiyle yönetin.',
            style: TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 13.5,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 32),
          _buildValuePillar(
            Icons.inventory_2_outlined,
            'OnPar Yedek Parça & POS',
            'Barkod destekli hızlı satış, cari veresiye ve termal raf etiketi.',
            AppColors.accentBlue,
          ),
          const SizedBox(height: 14),
          _buildValuePillar(
            Icons.car_repair_outlined,
            'Toros Tamirhane & Servis CRM',
            'Plaka sorgulama, araç servis karnesi ve atomik parça kullanımı.',
            AppColors.energeticOrange,
          ),
          const SizedBox(height: 14),
          _buildValuePillar(
            Icons.swap_horiz_rounded,
            'Çift Kasa & Virman Mutabakatı',
            'Kuruş hassasiyetinde Toros ↔ OnPar kasa defteri ve Patron Paneli.',
            AppColors.successGreen,
          ),
          const Spacer(),
          Text(
            'On-Par & Toros Otomotiv • Enterprise v$kCurrentAppVersion',
            style: ErpTheme.tabular(
              color: const Color(0xFF64748B),
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildValuePillar(
    IconData icon,
    String title,
    String subtitle,
    Color color,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
            border: Border.all(color: color.withValues(alpha: 0.3)),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  color: Color(0xFF94A3B8),
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFormCard(
    BuildContext context, {
    required bool isDark,
    required bool showCompactHeader,
  }) {
    final titleColor = AppColors.textPrimary(context);
    final subColor = AppColors.textSecondary(context);

    return Container(
      padding: const EdgeInsets.all(28),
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
            if (showCompactHeader) ...[
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: AppColors.corporateNavy,
                      borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
                    ),
                    child: Image.asset(
                      'assets/branding/onpar_logo_icon.png',
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.precision_manufacturing_rounded,
                        size: 22,
                        color: AppColors.energeticOrange,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'ON-PAR & TOROS ERP',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: titleColor,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: AppColors.border(context)),
              const SizedBox(height: 16),
            ],
            Text(
              'Sisteme Giriş',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: titleColor,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Devam etmek için kurumsal kullanıcı bilgilerinizi giriniz.',
              style: TextStyle(fontSize: 12.5, color: subColor),
            ),
            const SizedBox(height: 22),

            TextFormField(
              controller: _usernameController,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Kullanıcı Adı',
                hintText: 'Örn: ahmet_usta',
                prefixIcon: Icon(Icons.person_outline_rounded, size: 18),
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty) {
                  return 'Kullanıcı adı zorunludur.';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),

            TextFormField(
              controller: _pinController,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) {
                if (!_isLoading) _login();
              },
              decoration: InputDecoration(
                labelText: 'Şifre',
                hintText: 'Şifrenizi giriniz',
                prefixIcon: const Icon(Icons.lock_outline_rounded, size: 18),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword ? 'Şifreyi Göster' : 'Şifreyi Gizle',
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
              validator: (v) {
                if (v == null || v.isEmpty) {
                  return 'Şifre zorunludur.';
                }
                return null;
              },
            ),
            const SizedBox(height: 8),

            Row(
              children: [
                SizedBox(
                  width: 24,
                  height: 24,
                  child: Checkbox(
                    value: _rememberMe,
                    activeColor: AppColors.energeticOrange,
                    onChanged: (v) => setState(() => _rememberMe = v ?? true),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => setState(() => _rememberMe = !_rememberMe),
                  child: Text(
                    'Beni Hatırla',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: subColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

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
                onPressed: _isLoading ? null : _login,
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
                        'SİSTEME GİRİŞ YAP',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 12),

            TextButton(
              onPressed: _isLoading
                  ? null
                  : () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const RegisterPage(),
                        ),
                      ),
              child: const Text(
                'Yeni sistem hesabı oluştur',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
