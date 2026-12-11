import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';

/// Inherited scope placed around the Windows right-side panel by
/// [showAdaptiveSideSheet]. Widgets should check [isInsideAdaptiveSideSheet]
/// inside `build()` before stripping `Dialog` / `Material` wrappers so they
/// never break if opened via a regular `showDialog`.
class _AdaptiveSideSheetScope extends InheritedWidget {
  final void Function(double? width) setWidth;

  const _AdaptiveSideSheetScope({
    required this.setWidth,
    required super.child,
  });

  @override
  bool updateShouldNotify(covariant _AdaptiveSideSheetScope oldWidget) => false;
}

/// Returns true only when [context] is currently mounted inside the Windows
/// right-side panel opened by [showAdaptiveSideSheet].
bool isInsideAdaptiveSideSheet(BuildContext context) {
  return context.dependOnInheritedWidgetOfExactType<_AdaptiveSideSheetScope>() !=
      null;
}

/// Dynamically updates the width of the enclosing Windows adaptive side sheet.
/// Pass `null` to reset to the sheet's initial width.
void setAdaptiveSideSheetWidth(BuildContext context, double? width) {
  final scope =
      context.getInheritedWidgetOfExactType<_AdaptiveSideSheetScope>();
  scope?.setWidth(width);
}

/// Returns true when the viewport should present a Floating Right-Side Inspector
/// Panel instead of a centered modal or mobile bottom sheet:
/// - Desktop / Web with `width >= 760`
/// - Mobile / Tablet in landscape orientation (`width > height && width >= 600`)
bool useWindowsRightSideSheet(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  if (size.width >= 760) return true;
  final isLandscape = size.width > size.height;
  return isLandscape && size.width >= 600;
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final panelBg = isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.grey.shade200;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final isWindowsDesktop = !kIsWeb && Platform.isWindows;
    final effectivePadding = desktopPadding ??
        EdgeInsets.only(
          top: isWindowsDesktop ? 44 : 12,
          right: 12,
          bottom: 12,
          left: 12,
        );

    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: isDismissible,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: barrierColor ?? Colors.black.withValues(alpha: 0.28),
      transitionDuration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 170),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return SafeArea(
          child: Padding(
            padding: effectivePadding,
            child: Align(
              alignment: Alignment.centerRight,
              child: RepaintBoundary(
                child: _AdaptiveSideSheetHost(
                  initialWidth: width,
                  panelBg: panelBg,
                  borderColor: borderColor,
                  builder: builder,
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

class _AdaptiveSideSheetHost extends StatefulWidget {
  final double? initialWidth;
  final Color panelBg;
  final Color borderColor;
  final WidgetBuilder builder;

  const _AdaptiveSideSheetHost({
    required this.initialWidth,
    required this.panelBg,
    required this.borderColor,
    required this.builder,
  });

  @override
  State<_AdaptiveSideSheetHost> createState() => _AdaptiveSideSheetHostState();
}

class _AdaptiveSideSheetHostState extends State<_AdaptiveSideSheetHost> {
  double? _overrideWidth;

  void _setWidth(double? width) {
    if (_overrideWidth == width) return;
    setState(() => _overrideWidth = width);
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final baseWidth =
        _overrideWidth ??
        widget.initialWidth ??
        (screenWidth * 0.36).clamp(380.0, 520.0);
    final resolvedWidth = baseWidth.clamp(320.0, screenWidth - 24.0);

    return Material(
      color: widget.panelBg,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: widget.borderColor, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 210),
        curve: Curves.easeOutCubic,
        width: resolvedWidth,
        height: double.infinity,
        child: _AdaptiveSideSheetScope(
          setWidth: _setWidth,
          child: Builder(builder: widget.builder),
        ),
      ),
    );
  }
}
