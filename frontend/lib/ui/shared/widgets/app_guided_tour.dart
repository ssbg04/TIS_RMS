import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/app_colors.dart';

/// Incrementing this provider from anywhere (e.g. Settings → About & Support)
/// triggers the active shell layout to start/replay the interactive Guided Tour.
final guidedTourTriggerProvider = StateProvider<int>((ref) => 0);

/// Single step in the interactive Spotlight Guided Tour.
class TourStep {
  final String id;
  final String title;
  final String description;
  final IconData icon;
  final GlobalKey? targetKey;
  final VoidCallback? onBeforeStep;
  final EdgeInsets highlightPadding;
  final double highlightRadius;

  const TourStep({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    this.targetKey,
    this.onBeforeStep,
    this.highlightPadding = const EdgeInsets.all(6),
    this.highlightRadius = 12,
  });
}

/// Manages per-user guided tour completion state and overlay lifecycle.
class GuidedTourService {
  GuidedTourService._();

  static OverlayEntry? _activeEntry;
  static const String _prefPrefix = 'guided_tour_seen_v1_';

  static bool get isRunning => _activeEntry != null;

  static Future<bool> shouldAutoStart(
    int userId, {
    String scope = 'main',
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = scope == 'main'
          ? '$_prefPrefix$userId'
          : '$_prefPrefix${userId}_$scope';
      return !(prefs.getBool(key) ?? false);
    } catch (_) {
      return false;
    }
  }

  static Future<void> markCompleted(
    int userId, {
    String scope = 'main',
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = scope == 'main'
          ? '$_prefPrefix$userId'
          : '$_prefPrefix${userId}_$scope';
      await prefs.setBool(key, true);
    } catch (_) {}
  }

  static void dismiss() {
    if (_activeEntry != null) {
      if (_activeEntry!.mounted) {
        _activeEntry!.remove();
      }
      _activeEntry = null;
    }
  }

  static void start(
    BuildContext context, {
    required List<TourStep> steps,
    VoidCallback? onComplete,
  }) {
    if (steps.isEmpty) return;
    dismiss();

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _activeEntry = OverlayEntry(
      builder: (_) => _GuidedTourOverlay(
        steps: steps,
        onClose: () {
          dismiss();
          onComplete?.call();
        },
      ),
    );
    overlay.insert(_activeEntry!);
  }
}

class _GuidedTourOverlay extends StatefulWidget {
  final List<TourStep> steps;
  final VoidCallback onClose;

  const _GuidedTourOverlay({
    required this.steps,
    required this.onClose,
  });

  @override
  State<_GuidedTourOverlay> createState() => _GuidedTourOverlayState();
}

class _GuidedTourOverlayState extends State<_GuidedTourOverlay>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  int _index = 0;
  Rect? _prevRect;
  Rect? _targetRect;
  late final AnimationController _animCtrl;
  late final CurvedAnimation _curve;
  final FocusNode _focusNode = FocusNode();
  final GlobalKey _overlayStackKey = GlobalKey();
  final List<Timer> _remeasureTimers = [];

  TourStep get _current => widget.steps[_index];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _curve = CurvedAnimation(parent: _animCtrl, curve: Curves.easeInOut);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNode.requestFocus();
      _enterStep(0);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    _animCtrl.duration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 300);
  }

  @override
  void dispose() {
    _cancelRemeasureTimers();
    WidgetsBinding.instance.removeObserver(this);
    _curve.dispose();
    _animCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncTargetRect(_current, animate: false);
    });
  }

  void _cancelRemeasureTimers() {
    for (final timer in _remeasureTimers) {
      timer.cancel();
    }
    _remeasureTimers.clear();
  }

  bool _rectsClose(Rect? a, Rect? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    return (a.left - b.left).abs() < 0.5 &&
        (a.top - b.top).abs() < 0.5 &&
        (a.right - b.right).abs() < 0.5 &&
        (a.bottom - b.bottom).abs() < 0.5;
  }

  void _syncTargetRect(TourStep step, {bool animate = true}) {
    final measured = _measureTarget(step);
    if (_rectsClose(measured, _targetRect)) return;
    setState(() {
      _prevRect = animate ? _targetRect : measured;
      _targetRect = measured;
    });
    if (animate) {
      _animCtrl.forward(from: 0.0);
    }
  }

  Rect? _measureTarget(TourStep step) {
    final ctx = step.targetKey?.currentContext;
    if (ctx == null) return null;
    final renderBox = ctx.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize || !renderBox.attached) {
      return null;
    }

    final stackBox =
        _overlayStackKey.currentContext?.findRenderObject() as RenderBox?;
    final overlayBox = Overlay.maybeOf(
      context,
      rootOverlay: true,
    )?.context.findRenderObject() as RenderBox?;

    final Rect raw;
    if (stackBox != null && stackBox.attached) {
      final topLeft = stackBox.globalToLocal(
        renderBox.localToGlobal(Offset.zero),
      );
      final bottomRight = stackBox.globalToLocal(
        renderBox.localToGlobal(renderBox.size.bottomRight(Offset.zero)),
      );
      raw = Rect.fromPoints(topLeft, bottomRight);
    } else if (overlayBox != null && overlayBox.attached) {
      final topLeft = renderBox.localToGlobal(
        Offset.zero,
        ancestor: overlayBox,
      );
      final bottomRight = renderBox.localToGlobal(
        renderBox.size.bottomRight(Offset.zero),
        ancestor: overlayBox,
      );
      raw = Rect.fromPoints(topLeft, bottomRight);
    } else {
      raw = renderBox.localToGlobal(Offset.zero) & renderBox.size;
    }

    return Rect.fromLTRB(
      raw.left - step.highlightPadding.left,
      raw.top - step.highlightPadding.top,
      raw.right + step.highlightPadding.right,
      raw.bottom + step.highlightPadding.bottom,
    );
  }

  void _enterStep(int newIndex) {
    if (!mounted) return;
    _cancelRemeasureTimers();
    final step = widget.steps[newIndex];
    step.onBeforeStep?.call();

    setState(() {
      _prevRect = _targetRect;
      _index = newIndex;
    });

    // Wait one frame in case onBeforeStep switched tabs or scrolled
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _index != newIndex) return;
      final measured = _measureTarget(step);
      setState(() {
        _targetRect = measured;
      });
      _animCtrl.forward(from: 0.0);

      // Re-measure after drawer/scroll/layout animations settle (especially on Android)
      for (final delayMs in const [150, 350]) {
        _remeasureTimers.add(
          Timer(Duration(milliseconds: delayMs), () {
            if (!mounted || _index != newIndex) return;
            _syncTargetRect(step, animate: true);
          }),
        );
      }
    });
  }

  void _next() {
    if (_index < widget.steps.length - 1) {
      _enterStep(_index + 1);
    } else {
      widget.onClose();
    }
  }

  void _back() {
    if (_index > 0) {
      _enterStep(_index - 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.of(context).size;
    final safePad = MediaQuery.of(context).padding;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isFirst = _index == 0;
    final isLast = _index == widget.steps.length - 1;

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (event) {
        if (event is! KeyDownEvent) return;
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          widget.onClose();
        } else if (event.logicalKey == LogicalKeyboardKey.arrowRight ||
            event.logicalKey == LogicalKeyboardKey.enter) {
          _next();
        } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          _back();
        }
      },
      child: Material(
        color: Colors.transparent,
        child: AnimatedBuilder(
          animation: _curve,
          builder: (context, _) {
            final t = _curve.value;
            final Rect? activeRect = (_prevRect != null && _targetRect != null)
                ? Rect.lerp(_prevRect, _targetRect, t)
                : _targetRect;

            return Stack(
              key: _overlayStackKey,
              children: [
                // Full-screen spotlight scrim (absorbs taps so user doesn't click behind)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _next,
                    child: CustomPaint(
                      painter: _SpotlightPainter(
                        spotlightRect: activeRect,
                        radius: _current.highlightRadius,
                        accentColor: AppColors.primaryGreen,
                      ),
                    ),
                  ),
                ),

                // Smart-positioned floating tooltip card
                _buildPositionedCard(
                  screen: screen,
                  safePad: safePad,
                  spotlight: activeRect,
                  isDark: isDark,
                  isFirst: isFirst,
                  isLast: isLast,
                  reduceMotion: reduceMotion,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildPositionedCard({
    required Size screen,
    required EdgeInsets safePad,
    required Rect? spotlight,
    required bool isDark,
    required bool isFirst,
    required bool isLast,
    required bool reduceMotion,
  }) {
    final double cardWidth = (screen.width - 32).clamp(260.0, 360.0);
    const double estimatedCardHeight = 230.0;
    const double gap = 14.0;

    final card = _buildTooltipCard(
      width: cardWidth,
      isDark: isDark,
      isFirst: isFirst,
      isLast: isLast,
      reduceMotion: reduceMotion,
    );

    if (spotlight == null) {
      return Center(child: card);
    }

    final minLeft = 16.0;
    final maxLeft = (screen.width - cardWidth - 16.0).clamp(16.0, screen.width);
    final minTop = safePad.top + 16.0;
    final maxTop =
        (screen.height - safePad.bottom - estimatedCardHeight - 16.0).clamp(
          minTop,
          screen.height,
        );

    double left;
    double top;

    // Prefer right of sidebar items on desktop when there is room
    final spaceRight = screen.width - spotlight.right - 16.0;
    final spaceBelow = screen.height - safePad.bottom - spotlight.bottom - 16.0;
    final spaceAbove = spotlight.top - safePad.top - 16.0;

    if (spaceRight >= cardWidth + gap && spotlight.width < screen.width * 0.45) {
      left = (spotlight.right + gap).clamp(minLeft, maxLeft);
      top = (spotlight.center.dy - estimatedCardHeight / 2).clamp(minTop, maxTop);
    } else if (spaceBelow >= estimatedCardHeight + gap) {
      left = (spotlight.center.dx - cardWidth / 2).clamp(minLeft, maxLeft);
      top = (spotlight.bottom + gap).clamp(minTop, maxTop);
    } else if (spaceAbove >= estimatedCardHeight + gap) {
      left = (spotlight.center.dx - cardWidth / 2).clamp(minLeft, maxLeft);
      top = (spotlight.top - estimatedCardHeight - gap).clamp(minTop, maxTop);
    } else {
      return Center(child: card);
    }

    return AnimatedPositioned(
      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 260),
      curve: Curves.easeInOut,
      left: left,
      top: top,
      child: card,
    );
  }

  Widget _buildTooltipCard({
    required double width,
    required bool isDark,
    required bool isFirst,
    required bool isLast,
    required bool reduceMotion,
  }) {
    final bg = isDark ? AppColors.darkSurfaceCard : Colors.white;
    final border = isDark ? AppColors.darkBorder : Colors.grey.shade200;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;

    return Container(
      width: width,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.22),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Icon + Step Counter + Close
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primaryGreen.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  _current.icon,
                  size: 18,
                  color: AppColors.primaryGreen,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'STEP ${_index + 1} OF ${widget.steps.length}',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                        color: AppColors.primaryGreen,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _current.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: widget.onClose,
                tooltip: 'Close tour (Esc)',
                icon: Icon(Icons.close_rounded, size: 18, color: textSecondary),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _current.description,
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: textSecondary,
            ),
          ),
          const SizedBox(height: 14),

          // Progress dots
          Row(
            children: List.generate(widget.steps.length, (i) {
              final active = i == _index;
              return AnimatedContainer(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeInOut,
                margin: const EdgeInsets.only(right: 5),
                width: active ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: active
                      ? AppColors.primaryGreen
                      : (isDark ? AppColors.darkBorder : Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            }),
          ),
          const SizedBox(height: 14),

          // Footer buttons
          Row(
            children: [
              TextButton(
                onPressed: widget.onClose,
                style: TextButton.styleFrom(
                  foregroundColor: textSecondary,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Skip',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
              const Spacer(),
              if (!isFirst) ...[
                OutlinedButton(
                  onPressed: _back,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: textPrimary,
                    side: BorderSide(color: border),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text(
                    'Back',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              ElevatedButton(
                onPressed: _next,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryGreen,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  isLast ? 'Finish' : 'Next',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  final Rect? spotlightRect;
  final double radius;
  final Color accentColor;

  _SpotlightPainter({
    required this.spotlightRect,
    required this.radius,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fullRect = Offset.zero & size;
    final scrimPaint = Paint()..color = Colors.black.withValues(alpha: 0.62);

    if (spotlightRect == null) {
      canvas.drawRect(fullRect, scrimPaint);
      return;
    }

    final rrect = RRect.fromRectAndRadius(
      spotlightRect!,
      Radius.circular(radius),
    );

    final path = Path()
      ..addRect(fullRect)
      ..addRRect(rrect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, scrimPaint);

    // Subtle green highlight ring around spotlighted element
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = accentColor.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
  }

  @override
  bool shouldRepaint(covariant _SpotlightPainter oldDelegate) =>
      oldDelegate.spotlightRect != spotlightRect ||
      oldDelegate.radius != radius;
}

/// Compact `?` button placed in screen headers/toolbars to replay that screen's mini-tour.
class GuidedTourHelpButton extends StatelessWidget {
  final VoidCallback onPressed;
  final Color? color;
  final String tooltip;

  const GuidedTourHelpButton({
    super.key,
    required this.onPressed,
    this.color,
    this.tooltip = 'Screen Guide',
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final resolvedColor = color ??
        (isDark ? AppColors.darkTextSecondary : AppColors.textSecondary);
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(Icons.help_outline_rounded, size: 20, color: resolvedColor),
      visualDensity: VisualDensity.compact,
    );
  }
}
