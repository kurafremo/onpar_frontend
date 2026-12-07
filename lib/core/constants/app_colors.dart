// lib/core/constants/app_colors.dart
import 'package:flutter/material.dart';

/// Precision Automotive / Industrial SaaS Renk Sistemi (Linear / Stripe Kalitesi)
class AppColors {
  AppColors._();

  // ── Kurumsal Ana Vurgu & Aksiyon Renkleri ──────────────────────────────────
  /// Ana Vurgu: Kurumsal Koyu Lacivert / Antrasit (#0F172A)
  static const Color corporateNavy = Color(0xFF0F172A);

  /// Aksiyon / Uyarı Vurgusu: Otomotiv Turuncusu (#EA580C)
  static const Color energeticOrange = Color(0xFFEA580C);
  static const Color automotiveOrange = Color(0xFFEA580C);

  /// İkincil Kurumsal Bilgi Mavisi (Sadece ince rozet ve bilgi noktalarında)
  static const Color accentBlue = Color(0xFF2563EB);

  // ── Aydınlık Tema (Light Mode) Yüzey & Kenarlıklar ─────────────────────────
  /// Göz yormayan çok hafif soğuk gri zemin (#F8FAFC)
  static const Color backgroundLight = Color(0xFFF8FAFC);

  /// Saf beyaz kart / tablo yüzeyi (#FFFFFF)
  static const Color surfaceLight = Color(0xFFFFFFFF);

  /// Tablo başlığı ve ikincil yüzey (#F1F5F9)
  static const Color surfaceSubtleLight = Color(0xFFF1F5F9);

  /// 1px keskin yapısal kenarlık (#E2E8F0)
  static const Color borderLight = Color(0xFFE2E8F0);

  /// Form / Input kenarlığı (#CBD5E1)
  static const Color borderStrongLight = Color(0xFFCBD5E1);

  // ── Koyu Tema (Dark Mode) Yüzey & Kenarlıklar ──────────────────────────────
  /// Simsiyah yerine derin arduvaz zemin (#0B0F17)
  static const Color backgroundDark = Color(0xFF0B0F17);

  /// Koyu tema kart / tablo yüzeyi (#111827)
  static const Color surfaceDark = Color(0xFF111827);

  /// Koyu tema tablo başlığı ve ikincil yüzey (#161F30)
  static const Color surfaceSubtleDark = Color(0xFF161F30);

  /// Koyu tema 1px keskin kenarlık (#1F2937)
  static const Color borderDark = Color(0xFF1F2937);

  /// Koyu tema form / input kenarlığı (#374151)
  static const Color borderStrongDark = Color(0xFF374151);

  // ── Tipografi Renkleri ─────────────────────────────────────────────────────
  static const Color textPrimaryLight = Color(0xFF0F172A);
  static const Color textDark = Color(0xFF334155);
  static const Color textMuted = Color(0xFF64748B);
  static const Color textPrimaryDark = Color(0xFFF8FAFC);
  static const Color textSecondaryDark = Color(0xFF94A3B8);
  static const Color textLight = Colors.white;

  // ── Net Anlamsal Durum Renkleri (Sadece ince rozet ve durum noktalarında) ──
  static const Color successGreen = Color(0xFF16A34A);
  static const Color dangerRed = Color(0xFFDC2626);
  static const Color warningAmber = Color(0xFFD97706);

  // ── Tema Duyarlı Yardımcılar ───────────────────────────────────────────────
  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color bg(BuildContext context) =>
      isDark(context) ? backgroundDark : backgroundLight;

  static Color surface(BuildContext context) =>
      isDark(context) ? surfaceDark : surfaceLight;

  static Color surfaceSubtle(BuildContext context) =>
      isDark(context) ? surfaceSubtleDark : surfaceSubtleLight;

  static Color rowHover(BuildContext context) =>
      isDark(context) ? const Color(0xFF182234) : const Color(0xFFF1F5F9);

  static Color border(BuildContext context) =>
      isDark(context) ? borderDark : borderLight;

  static Color borderStrong(BuildContext context) =>
      isDark(context) ? borderStrongDark : borderStrongLight;

  static Color textPrimary(BuildContext context) =>
      isDark(context) ? textPrimaryDark : textPrimaryLight;

  static Color textSecondary(BuildContext context) =>
      isDark(context) ? textSecondaryDark : textDark;

  static Color textTertiary(BuildContext context) =>
      isDark(context) ? const Color(0xFF64748B) : textMuted;
}
