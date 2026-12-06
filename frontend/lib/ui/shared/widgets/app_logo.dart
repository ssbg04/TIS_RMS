import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/utils/philippine_holiday_service.dart';

/// Displays the TIS RMS in-app logo, automatically adapting with subtle
/// seasonal styling (or a custom bundled asset if provided under
/// `assets/images/holidays/<key>.webp|png`) on Philippine national holidays.
class AppLogo extends StatefulWidget {
  final double? width;
  final double? height;
  final BoxFit fit;
  final bool showTooltip;
  final DateTime? dateOverride;
  final ImageErrorWidgetBuilder? errorBuilder;

  const AppLogo({
    super.key,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.showTooltip = true,
    this.dateOverride,
    this.errorBuilder,
  });

  @override
  State<AppLogo> createState() => _AppLogoState();
}

class _AppLogoState extends State<AppLogo> {
  static Set<String>? _bundledAssets;
  static Future<Set<String>>? _manifestFuture;

  @override
  void initState() {
    super.initState();
    _ensureManifestLoaded();
  }

  void _ensureManifestLoaded() {
    if (_bundledAssets != null) return;
    _manifestFuture ??= AssetManifest.loadFromAssetBundle(rootBundle).then((manifest) {
      final holidayAssets = manifest
          .listAssets()
          .where((path) => path.startsWith('assets/images/holidays/'))
          .toSet();
      _bundledAssets = holidayAssets;
      return holidayAssets;
    }).catchError((_) {
      _bundledAssets = const <String>{};
      return const <String>{};
    });

    _manifestFuture!.then((_) {
      if (mounted) setState(() {});
    });
  }

  String? _resolveCustomHolidayAsset(PhilippineHoliday holiday) {
    final assets = _bundledAssets;
    if (assets == null || assets.isEmpty) return null;
    final webp = 'assets/images/holidays/${holiday.key}.webp';
    if (assets.contains(webp)) return webp;
    final png = 'assets/images/holidays/${holiday.key}.png';
    if (assets.contains(png)) return png;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final holiday = PhilippineHolidayService.getHolidayForDate(widget.dateOverride);
    final customAsset = holiday != null ? _resolveCustomHolidayAsset(holiday) : null;

    final effectiveW = widget.width;
    final effectiveH = widget.height;
    final cacheW = effectiveW != null && effectiveW.isFinite ? (effectiveW * 2).round() : 160;
    final cacheH = effectiveH != null && effectiveH.isFinite ? (effectiveH * 2).round() : 160;

    final baseImage = Image.asset(
      customAsset ?? 'assets/images/logo.webp',
      width: effectiveW,
      height: effectiveH,
      cacheWidth: cacheW,
      cacheHeight: cacheH,
      fit: widget.fit,
      errorBuilder: widget.errorBuilder,
    );

    if (holiday == null) {
      return baseImage;
    }

    // If a custom full-replacement asset exists for this holiday, render it cleanly.
    if (customAsset != null) {
      return widget.showTooltip
          ? Tooltip(message: 'TIS RMS • ${holiday.name}', child: baseImage)
          : baseImage;
    }

    // Otherwise render the base logo with a proportional seasonal accent ring & badge.
    final refSize = effectiveW ?? effectiveH ?? 48.0;
    final isCompact = refSize < 44;
    final ringWidth = isCompact ? 1.5 : (refSize * 0.032).clamp(2.0, 4.0);
    final badgeSize = isCompact
        ? (refSize * 0.42).clamp(11.0, 14.0)
        : (refSize * 0.27).clamp(18.0, 30.0);
    final iconSize = badgeSize * 0.62;

    final themed = Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Container(
          width: effectiveW,
          height: effectiveH,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                holiday.primaryAccent,
                holiday.secondaryAccent,
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: holiday.primaryAccent.withValues(alpha: 0.25),
                blurRadius: isCompact ? 4 : 10,
                spreadRadius: isCompact ? 0 : 1,
              ),
            ],
          ),
          padding: EdgeInsets.all(ringWidth),
          child: ClipOval(
            child: Image.asset(
              'assets/images/logo.webp',
              cacheWidth: cacheW,
              cacheHeight: cacheH,
              fit: widget.fit,
              errorBuilder: widget.errorBuilder,
            ),
          ),
        ),
        Positioned(
          top: isCompact ? -2 : 0,
          right: isCompact ? -2 : 0,
          child: Container(
            width: badgeSize,
            height: badgeSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  holiday.primaryAccent,
                  holiday.secondaryAccent,
                ],
              ),
              border: Border.all(
                color: Theme.of(context).colorScheme.surface,
                width: isCompact ? 1.2 : 2.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.18),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Icon(
              holiday.badgeIcon,
              size: iconSize,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );

    if (!widget.showTooltip) return themed;
    return Tooltip(
      message: 'TIS RMS • ${holiday.name}',
      child: themed,
    );
  }
}
