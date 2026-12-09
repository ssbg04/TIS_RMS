import 'package:flutter/material.dart';

class AppColors {
  // Prevent instantiation
  AppColors._();

  // Primary Brand Colors
  static const Color primaryGreen = Color(0xFF1C8248);
  /// High-contrast green for text and icons on dark surfaces (>= 6.8:1).
  static const Color primaryGreenLight = Color(0xFF34D399);
  static const Color darkGreen = Color(0xFF085F32);
  static const Color fourPs = Color(0xFF2E3192);

  // ── Light Theme Backgrounds ──────────────────────────────────
  static const Color pageBackground = Color(
    0xFFF2F2F7,
  ); // iOS systemGroupedBackground
  static const Color surfaceWhite = Color(0xFFFFFFFF); // Cards, Dialogs
  static const Color inputBackground = Color(0xFFEFEFF4); // Subtle iOS filled input
  static const Color borderLight = Color(0xFFE5E5EA); // iOS separator
  static const Color hoverLight = Color(0xFFE5E5EA);
  static const Color overlayLight = Color(0x7F000000);

  // ── Light Theme Text Colors ──────────────────────────────────
  static const Color textPrimary = Color(0xFF1C1C1E);
  static const Color textSecondary = Color(0xFF48484A);
  static const Color textMuted = Color(0xFF636366);

  // ── Status Colors ────────────────────────────────────────────
  static const Color error = Colors.redAccent;
  static const Color warning = Colors.orange;
  static const Color success = Color(0xFF1C8248);
  static const Color info = Colors.blue;

  // ── Dark Theme Backgrounds ───────────────────────────────────
  /// iOS dark systemGroupedBackground
  static const Color darkPageBackground = Color(0xFF000000);

  /// iOS dark secondarySystemGroupedBackground (cards / dialogs)
  static const Color darkSurfaceCard = Color(0xFF1C1C1E);

  /// iOS dark tertiarySystemGroupedBackground (inputs, secondary surfaces)
  static const Color darkSurface2 = Color(0xFF2C2C2E);
  static const Color hoverDark = Color(0xFF3A3A3C);
  static const Color overlayDark = Color(0xB3000000);

  // ── Dark Theme Text Colors ───────────────────────────────────
  static const Color darkTextPrimary = Color(0xFFFFFFFF);
  static const Color darkTextSecondary = Color(0xFFAEAEB2);
  static const Color darkTextMuted = Color(0xFF8E8E93);

  // ── Dark Theme Borders & Dividers ───────────────────────────
  static const Color darkBorder = Color(0xFF38383A);
}
