import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';

/// Inherited scope placed around the Windows right-side panel by
/// [showAdaptiveSideSheet]. Widgets should check [isInsideAdaptiveSideSheet]
/// inside `build()` before stripping `Dialog` / `Material` wrappers so they
/// never break if opened via a regular `showDialog`.
class _AdaptiveSideSheetScope extends InheritedWidget {
  const _AdaptiveSideSheetScope({required super.child});

  @override
  bool updateShouldNotify(covariant _AdaptiveSideSheetScope oldWidget) => false;
}

/// Returns true only when [context] is currently mounted inside the Windows
/// right-side panel opened by [showAdaptiveSideSheet].
bool isInsideAdaptiveSideSheet(BuildContext context) {
  return context.dependOnInheritedWidgetOfExactType<_AdaptiveSideSheetScope>() !=
      null;
}

/// Returns true when running on Windows desktop with enough width (>= 760px)
/// to present an Option A Floating Right-Side Inspector Panel instead of
/// a centered modal or mobile bottom sheet.
bool useWindowsRightSideSheet(BuildContext context) {
  if (kIsWeb || !Platform.isWindows) return false;
  return MediaQuery.sizeOf(context).width >= 760;
}

/// Shows an Option A Floating Right-Side Inspector Panel on Windows desktop
/// (`width >= 760`), and falls back to [showModalBottomSheet] (or [showDialog]
/// when [fallbackAsDialog] is true) on Android and narrow windows.
///
/// Optimized for zero lag on Windows:
/// - No `BackdropFilter` or `BoxShadow` blur (uses crisp 1px border + flat scrim).
/// - `RepaintBoundary` + `SlideTransition` (`170ms`, `Curves.easeOutCubic`) on
///   a single composited GPU layer.
Future<T?> showAdaptiveSideSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double? width,
  bool isDismissible = true,
  bool fallbackAsDialog = false,
  bool isScrollControlled = true,
  Color? barrierColor,
  EdgeInsets? desktopPadding,
}) {
  if (useWindowsRightSideSheet(context)) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final resolvedWidth = (width ?? (screenWidth * 0.36).clamp(380.0, 520.0))
        .clamp(320.0, screenWidth - 48.0);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final panelBg = isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.grey.shade200;

    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: isDismissible,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: barrierColor ?? Colors.black.withValues(alpha: 0.28),
      transitionDuration: const Duration(milliseconds: 170),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return SafeArea(
          child: Padding(
            // Leave room below the custom Windows title bar + 12px outer margin
            padding:
                desktopPadding ??
                const EdgeInsets.only(top: 44, right: 12, bottom: 12, left: 12),
            child: Align(
              alignment: Alignment.centerRight,
              child: RepaintBoundary(
                child: Material(
                  color: panelBg,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: borderColor, width: 1),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(
                    width: resolvedWidth,
                    height: double.infinity,
                    child: _AdaptiveSideSheetScope(
                      child: Builder(builder: builder),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1.0, 0.0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    );
  }

  if (fallbackAsDialog) {
    return showDialog<T>(
      context: context,
      barrierDismissible: isDismissible,
      barrierColor: barrierColor ?? Colors.black54,
      builder: builder,
    );
  }

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    enableDrag: isDismissible,
    backgroundColor: Colors.transparent,
    builder: builder,
  );
}
