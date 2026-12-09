import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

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
/// Optimized for zero extra GPU cost:
/// - No `BackdropFilter` or `BoxShadow` blur (uses crisp 0.5px hairline border + flat scrim).
/// - `RepaintBoundary` + `SlideTransition` (`Curves.easeOutQuart`) on a single
///   composited GPU layer, respecting `MediaQuery.disableAnimationsOf(context)`.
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
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final disableAnimations = MediaQuery.disableAnimationsOf(context);
  final defaultScrim = Colors.black.withValues(alpha: isDark ? 0.50 : 0.28);

  if (useWindowsRightSideSheet(context)) {
    final panelBg =
        isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.08);

    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: isDismissible,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: barrierColor ?? defaultScrim,
      transitionDuration: disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 240),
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
        if (disableAnimations) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutQuart,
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
      barrierColor: barrierColor ?? defaultScrim,
      builder: builder,
    );
  }

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    enableDrag: isDismissible,
    barrierColor: barrierColor ?? defaultScrim,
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
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final baseWidth =
        _overrideWidth ??
        widget.initialWidth ??
        (screenWidth * 0.36).clamp(380.0, 520.0);
    final resolvedWidth = baseWidth.clamp(320.0, screenWidth - 24.0);

    return Material(
      color: widget.panelBg,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: widget.borderColor, width: 0.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: AnimatedContainer(
        duration: disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOutQuart,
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
