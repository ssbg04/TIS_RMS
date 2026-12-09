import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_colors.dart';
import '../constants/app_sizes.dart';

class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    final platform = getPlatform(context);
    if (platform == TargetPlatform.android || platform == TargetPlatform.iOS) {
      return const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      );
    }
    return const ClampingScrollPhysics();
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    final platform = getPlatform(context);
    if (platform == TargetPlatform.android || platform == TargetPlatform.iOS) {
      return child;
    }
    return super.buildOverscrollIndicator(context, child, details);
  }
}

class AppTheme {
  // Prevent instantiation
  AppTheme._();

  static const PageTransitionsTheme _pageTransitionsTheme = PageTransitionsTheme(
    builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
      TargetPlatform.fuchsia: CupertinoPageTransitionsBuilder(),
    },
  );

  static ThemeData get lightTheme => _buildTheme(
        brightness: Brightness.light,
        scaffoldBackground: AppColors.pageBackground,
        seedColor: AppColors.primaryGreen,
        primary: AppColors.primaryGreen,
        onPrimary: Colors.white,
        secondary: AppColors.darkGreen,
        filledButtonBg: AppColors.primaryGreen,
        surface: AppColors.surfaceWhite,
        cardSurface: AppColors.surfaceWhite,
        appBarSurface: AppColors.surfaceWhite,
        onSurface: AppColors.textPrimary,
        onSurfaceVariant: AppColors.textSecondary,
        inputFill: AppColors.inputBackground,
        hintColor: AppColors.textMuted,
        labelColor: AppColors.textSecondary,
        errorColor: AppColors.error,
        appBarShadowColor: Colors.black.withValues(alpha: 0.05),
        cardShadowColor: Colors.black.withValues(alpha: 0.08),
      );

  static ThemeData get darkTheme => _buildTheme(
        brightness: Brightness.dark,
        scaffoldBackground: AppColors.darkPageBackground,
        seedColor: AppColors.primaryGreen,
        primary: AppColors.primaryGreenLight,
        onPrimary: const Color(0xFF0B100D),
        secondary: AppColors.darkGreen,
        filledButtonBg: AppColors.primaryGreen,
        surface: AppColors.darkSurface2,
        cardSurface: AppColors.darkSurfaceCard,
        appBarSurface: AppColors.darkSurface2,
        onSurface: AppColors.darkTextPrimary,
        onSurfaceVariant: AppColors.darkTextSecondary,
        inputFill: AppColors.darkSurface2,
        hintColor: AppColors.darkTextMuted,
        labelColor: AppColors.darkTextSecondary,
        errorColor: AppColors.error,
        appBarShadowColor: Colors.black.withValues(alpha: 0.2),
        cardShadowColor: Colors.black.withValues(alpha: 0.3),
      );

  static ThemeData get highContrastLightTheme => _buildTheme(
        brightness: Brightness.light,
        scaffoldBackground: const Color(0xFFFFFFFF),
        seedColor: const Color(0xFF146336),
        primary: const Color(0xFF146336),
        onPrimary: Colors.white,
        secondary: AppColors.darkGreen,
        filledButtonBg: const Color(0xFF146336),
        surface: const Color(0xFFFFFFFF),
        cardSurface: const Color(0xFFFFFFFF),
        appBarSurface: const Color(0xFFFFFFFF),
        onSurface: const Color(0xFF000000),
        onSurfaceVariant: const Color(0xFF1F2937),
        inputFill: const Color(0xFFFFFFFF),
        hintColor: const Color(0xFF1F2937),
        labelColor: const Color(0xFF1F2937),
        errorColor: const Color(0xFFB91C1C),
        appBarShadowColor: Colors.black.withValues(alpha: 0.12),
        cardShadowColor: Colors.black.withValues(alpha: 0.12),
        cardBorderColor: const Color(0xFF1F2937),
        inputBorderColor: const Color(0xFF1F2937),
        dividerColor: const Color(0xFF1F2937),
        outlineColor: const Color(0xFF1F2937),
        textColor: const Color(0xFF000000),
      );

  static ThemeData get highContrastDarkTheme => _buildTheme(
        brightness: Brightness.dark,
        scaffoldBackground: const Color(0xFF0B100D),
        seedColor: const Color(0xFF146336),
        primary: const Color(0xFF4ADE80),
        onPrimary: const Color(0xFF0B100D),
        secondary: const Color(0xFF146336),
        filledButtonBg: const Color(0xFF146336),
        surface: const Color(0xFF141C17),
        cardSurface: const Color(0xFF141C17),
        appBarSurface: const Color(0xFF141C17),
        onSurface: const Color(0xFFFFFFFF),
        onSurfaceVariant: const Color(0xFFD1DDD5),
        inputFill: const Color(0xFF141C17),
        hintColor: const Color(0xFFD1DDD5),
        labelColor: const Color(0xFFD1DDD5),
        errorColor: const Color(0xFFF87171),
        appBarShadowColor: Colors.black.withValues(alpha: 0.4),
        cardShadowColor: Colors.black.withValues(alpha: 0.4),
        cardBorderColor: const Color(0xFF7A9183),
        inputBorderColor: const Color(0xFF7A9183),
        dividerColor: const Color(0xFF7A9183),
        outlineColor: const Color(0xFF7A9183),
        textColor: const Color(0xFFFFFFFF),
      );

  static ThemeData _buildTheme({
    required Brightness brightness,
    required Color scaffoldBackground,
    required Color seedColor,
    required Color primary,
    required Color onPrimary,
    required Color secondary,
    required Color filledButtonBg,
    required Color surface,
    required Color cardSurface,
    required Color appBarSurface,
    required Color onSurface,
    required Color onSurfaceVariant,
    required Color inputFill,
    required Color hintColor,
    required Color labelColor,
    required Color errorColor,
    required Color appBarShadowColor,
    required Color cardShadowColor,
    Color? cardBorderColor,
    Color? inputBorderColor,
    Color? dividerColor,
    Color? outlineColor,
    Color? textColor,
  }) {
    final isDark = brightness == Brightness.dark;
    final overlayBrightness = isDark ? Brightness.light : Brightness.dark;
    final baseTextTheme = isDark
        ? GoogleFonts.interTextTheme(ThemeData.dark().textTheme)
        : GoogleFonts.interTextTheme();
    final textTheme = textColor != null
        ? baseTextTheme.apply(bodyColor: textColor, displayColor: textColor)
        : baseTextTheme;
    final defaultInputBorderSide = inputBorderColor != null
        ? BorderSide(color: inputBorderColor, width: 1.5)
        : BorderSide.none;

    final defaultHairline = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.07);
    final effectiveBorderColor = cardBorderColor ?? defaultHairline;
    final effectiveBorderWidth = cardBorderColor != null ? 1.5 : 0.5;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: scaffoldBackground,
      primaryColor: filledButtonBg,
      dividerColor: dividerColor ?? defaultHairline,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: (isDark ? Colors.white : Colors.black)
          .withValues(alpha: isDark ? 0.08 : 0.05),
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: primary,
      ),

      // Color Scheme
      colorScheme: ColorScheme.fromSeed(
        seedColor: seedColor,
        brightness: brightness,
        primary: primary,
        onPrimary: onPrimary,
        secondary: secondary,
        surface: surface,
        onSurface: onSurface,
        onSurfaceVariant: onSurfaceVariant,
        outline: outlineColor ?? defaultHairline,
        error: errorColor,
      ),

      // AppBar Theme — crisp 0.5px hairline divider, zero elevation shadow
      appBarTheme: AppBarTheme(
        backgroundColor: appBarSurface,
        elevation: 0,
        shadowColor: Colors.transparent,
        scrolledUnderElevation: 0,
        shape: Border(
          bottom: BorderSide(
            color: effectiveBorderColor,
            width: effectiveBorderWidth,
          ),
        ),
        iconTheme: IconThemeData(color: onSurface),
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: overlayBrightness,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: overlayBrightness,
          systemNavigationBarDividerColor: Colors.transparent,
        ),
        titleTextStyle: GoogleFonts.inter(
          color: onSurface,
          fontSize: 19,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
      ),

      // Card Theme — iOS-style flat 14px rounded card with 0.5px hairline border (zero shadow GPU cost)
      cardTheme: CardThemeData(
        color: cardSurface,
        elevation: 0,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: effectiveBorderColor,
            width: effectiveBorderWidth,
          ),
        ),
        margin: EdgeInsets.zero,
      ),

      // Dialog Theme — crisp iOS rounded dialog with hairline border
      dialogTheme: DialogThemeData(
        backgroundColor: cardSurface,
        elevation: 0,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: effectiveBorderColor,
            width: effectiveBorderWidth,
          ),
        ),
      ),

      // Bottom Sheet Theme — clean iOS sheet corners
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cardSurface,
        elevation: 0,
        shadowColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),

      // Switch Theme — iOS-style pill switch
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return filledButtonBg;
          }
          return (isDark ? Colors.white : Colors.black)
              .withValues(alpha: isDark ? 0.22 : 0.16);
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),

      // Elevated Button Theme — flat iOS-style filled button, zero elevation shadow
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: filledButtonBg,
          foregroundColor: Colors.white,
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSizes.p24,
            vertical: AppSizes.p16,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
          ),
          textStyle: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
      ),

      // Filled Button Theme — keeps dark green bg + white text when colorScheme.primary is light
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: filledButtonBg,
          foregroundColor: Colors.white,
        ),
      ),

      // Outlined Button Theme
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: BorderSide(color: primary, width: 1.5),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSizes.p24,
            vertical: AppSizes.p16,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
          ),
          textStyle: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
          ),
        ),
      ),

      // Text Button Theme
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSizes.p16,
            vertical: AppSizes.p12,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
          ),
          textStyle: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      // Default Input Decoration (Text Fields)
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputFill,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSizes.p16,
          vertical: AppSizes.p16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
          borderSide: defaultInputBorderSide,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
          borderSide: defaultInputBorderSide,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
          borderSide: BorderSide(
            color: primary,
            width: 2.0,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
          borderSide: BorderSide(color: errorColor, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
          borderSide: BorderSide(color: errorColor, width: 2.0),
        ),
        hintStyle: GoogleFonts.inter(color: hintColor),
        labelStyle: GoogleFonts.inter(color: labelColor),
      ),

      // ListTile Theme
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSizes.p16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
        ),
      ),

      // Scrollbar Theme — subtle thin pill scrollbar that hides when idle
      scrollbarTheme: ScrollbarThemeData(
        thumbVisibility: WidgetStateProperty.all(false),
        trackVisibility: WidgetStateProperty.all(false),
        thickness: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.dragged)) {
            return 7.0;
          }
          return 5.0;
        }),
        radius: const Radius.circular(8),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          final base = isDark ? Colors.white : Colors.black;
          if (states.contains(WidgetState.dragged)) {
            return base.withValues(alpha: isDark ? 0.42 : 0.35);
          }
          if (states.contains(WidgetState.hovered)) {
            return base.withValues(alpha: isDark ? 0.30 : 0.25);
          }
          return base.withValues(alpha: isDark ? 0.18 : 0.14);
        }),
        crossAxisMargin: 2,
        mainAxisMargin: 4,
      ),

      // Font Family & Typography
      textTheme: textTheme,

      // Page Transitions
      pageTransitionsTheme: _pageTransitionsTheme,
    );
  }
}
