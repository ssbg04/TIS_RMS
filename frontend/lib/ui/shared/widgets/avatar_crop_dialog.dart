import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../core/constants/app_colors.dart';

/// Cross-platform (Windows, Android, iOS, macOS) circular avatar crop modal.
/// Lets the user pan and zoom (mouse wheel, pinch, or slider) before exporting
/// a crisp square PNG ready for avatar upload.
class AvatarCropDialog extends StatefulWidget {
  final File imageFile;

  const AvatarCropDialog({super.key, required this.imageFile});

  static Future<File?> show(
    BuildContext context, {
    required File imageFile,
  }) {
    return showDialog<File?>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AvatarCropDialog(imageFile: imageFile),
    );
  }

  @override
  State<AvatarCropDialog> createState() => _AvatarCropDialogState();
}

class _AvatarCropDialogState extends State<AvatarCropDialog> {
  static const double _viewportSize = 272.0;
  static const double _minScale = 1.0;
  static const double _maxScale = 4.0;

  final GlobalKey _cropKey = GlobalKey();
  final TransformationController _transformCtrl = TransformationController();

  Uint8List? _imageBytes;
  double? _imageWidth;
  double? _imageHeight;
  double _currentScale = 1.0;
  bool _isCropping = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _transformCtrl.addListener(_onTransformChanged);
    _loadImage();
  }

  @override
  void dispose() {
    _transformCtrl.removeListener(_onTransformChanged);
    _transformCtrl.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    final scale = _transformCtrl.value.getMaxScaleOnAxis().clamp(
      _minScale,
      _maxScale,
    );
    if ((scale - _currentScale).abs() > 0.01 && mounted) {
      setState(() => _currentScale = scale);
    }
  }

  Future<void> _loadImage() async {
    try {
      final bytes = await widget.imageFile.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final w = img.width.toDouble();
      final h = img.height.toDouble();
      img.dispose();

      if (!mounted) return;
      setState(() {
        _imageBytes = bytes;
        _imageWidth = w;
        _imageHeight = h;
      });
      _centerInitialTransform(w, h);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Could not load the selected image.';
      });
    }
  }

  /// Compute base cover dimensions so the image always fills the square viewport.
  Size _baseImageSize(double imgW, double imgH) {
    final aspect = imgW / imgH;
    if (aspect >= 1.0) {
      // Landscape: height = viewport, width >= viewport
      return Size(_viewportSize * aspect, _viewportSize);
    } else {
      // Portrait: width = viewport, height >= viewport
      return Size(_viewportSize, _viewportSize / aspect);
    }
  }

  void _centerInitialTransform(double imgW, double imgH) {
    final base = _baseImageSize(imgW, imgH);
    final dx = (_viewportSize - base.width) / 2;
    final dy = (_viewportSize - base.height) / 2;
    final matrix = Matrix4.identity()
      ..setEntry(0, 3, dx)
      ..setEntry(1, 3, dy);
    _transformCtrl.value = matrix;
    setState(() => _currentScale = 1.0);
  }

  void _setZoomFromSlider(double newScale) {
    if (_imageWidth == null || _imageHeight == null) return;
    final oldScale = _transformCtrl.value.getMaxScaleOnAxis();
    if (oldScale <= 0) return;

    final current = _transformCtrl.value.clone();
    final tx = current.entry(0, 3);
    final ty = current.entry(1, 3);

    // Keep the center of the crop viewport fixed while zooming
    const center = _viewportSize / 2;
    final ratio = newScale / oldScale;
    var nextTx = center - (center - tx) * ratio;
    var nextTy = center - (center - ty) * ratio;

    // Clamp translation so image edges never pull inside the viewport
    final base = _baseImageSize(_imageWidth!, _imageHeight!);
    final scaledW = base.width * newScale;
    final scaledH = base.height * newScale;
    final minTx = _viewportSize - scaledW;
    final minTy = _viewportSize - scaledH;
    nextTx = nextTx.clamp(minTx, 0.0);
    nextTy = nextTy.clamp(minTy, 0.0);

    final matrix = Matrix4.identity()
      ..setEntry(0, 0, newScale)
      ..setEntry(1, 1, newScale)
      ..setEntry(2, 2, 1.0)
      ..setEntry(0, 3, nextTx)
      ..setEntry(1, 3, nextTy);
    _transformCtrl.value = matrix;
    setState(() => _currentScale = newScale);
  }

  Future<void> _confirmCrop() async {
    if (_isCropping || _imageBytes == null) return;
    setState(() => _isCropping = true);
    try {
      final boundary =
          _cropKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        throw Exception('Crop viewport is not ready.');
      }

      // Export 544x544 crisp PNG (backend sharp resizes to 256x256 WebP)
      final ui.Image image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (byteData == null) {
        throw Exception('Failed to encode cropped image.');
      }

      final tempFile = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'tis_rms_avatar_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await tempFile.writeAsBytes(byteData.buffer.asUint8List(), flush: true);

      if (!mounted) return;
      Navigator.of(context).pop(tempFile);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isCropping = false;
        _loadError = 'Failed to crop image: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppColors.darkSurfaceCard : Colors.white;
    final borderColor = isDark ? AppColors.darkBorder : Colors.grey.shade200;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;

    return PopScope(
      canPop: !_isCropping,
      child: Dialog(
        backgroundColor: cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: borderColor),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.primaryGreen.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.crop_rounded,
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
                            'Crop Profile Picture',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                          ),
                          Text(
                            'Drag to reposition, scroll or slide to zoom',
                            style: TextStyle(
                              fontSize: 12,
                              color: textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed:
                          _isCropping ? null : () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: textSecondary),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Crop Viewport
                if (_loadError != null)
                  Container(
                    width: _viewportSize,
                    height: _viewportSize,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.error.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      _loadError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.error,
                        fontSize: 13,
                      ),
                    ),
                  )
                else if (_imageBytes == null ||
                    _imageWidth == null ||
                    _imageHeight == null)
                  SizedBox(
                    width: _viewportSize,
                    height: _viewportSize,
                    child: const Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primaryGreen,
                      ),
                    ),
                  )
                else
                  Builder(
                    builder: (context) {
                      final base = _baseImageSize(_imageWidth!, _imageHeight!);
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox(
                          width: _viewportSize,
                          height: _viewportSize,
                          child: Stack(
                            children: [
                              // Captured region (clean image without mask)
                              RepaintBoundary(
                                key: _cropKey,
                                child: Container(
                                  width: _viewportSize,
                                  height: _viewportSize,
                                  color: Colors.black,
                                  child: ClipRect(
                                    child: InteractiveViewer(
                                      transformationController: _transformCtrl,
                                      constrained: false,
                                      minScale: _minScale,
                                      maxScale: _maxScale,
                                      panEnabled: !_isCropping,
                                      scaleEnabled: !_isCropping,
                                      child: SizedBox(
                                        width: base.width,
                                        height: base.height,
                                        child: Image.memory(
                                          _imageBytes!,
                                          fit: BoxFit.fill,
                                          filterQuality: FilterQuality.high,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              // Circular crop guide overlay (not captured)
                              IgnorePointer(
                                child: CustomPaint(
                                  size: const Size(_viewportSize, _viewportSize),
                                  painter: _CircleCropOverlayPainter(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),

                const SizedBox(height: 14),

                // Zoom Slider + Reset
                if (_imageBytes != null && _loadError == null)
                  Row(
                    children: [
                      Icon(
                        Icons.zoom_out_rounded,
                        size: 18,
                        color: textSecondary,
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: AppColors.primaryGreen,
                            inactiveTrackColor: isDark
                                ? AppColors.darkBorder
                                : Colors.grey.shade300,
                            thumbColor: AppColors.primaryGreen,
                            overlayColor: AppColors.primaryGreen.withValues(
                              alpha: 0.16,
                            ),
                            trackHeight: 3,
                          ),
                          child: Slider(
                            value: _currentScale.clamp(_minScale, _maxScale),
                            min: _minScale,
                            max: _maxScale,
                            onChanged: _isCropping ? null : _setZoomFromSlider,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.zoom_in_rounded,
                        size: 18,
                        color: textSecondary,
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Reset position & zoom',
                        onPressed: _isCropping
                            ? null
                            : () {
                                if (_imageWidth != null && _imageHeight != null) {
                                  _centerInitialTransform(
                                    _imageWidth!,
                                    _imageHeight!,
                                  );
                                }
                              },
                        icon: Icon(
                          Icons.refresh_rounded,
                          size: 18,
                          color: textSecondary,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),

                const SizedBox(height: 12),

                // Footer Actions
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isCropping
                            ? null
                            : () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: textPrimary,
                          side: BorderSide(color: borderColor),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        onPressed: (_isCropping ||
                                _imageBytes == null ||
                                _loadError != null)
                            ? null
                            : _confirmCrop,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryGreen,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: _isCropping
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.check_rounded, size: 17),
                        label: Text(
                          _isCropping ? 'Cropping...' : 'Use Photo',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CircleCropOverlayPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.shortestSide / 2) - 2;

    // Dimmed area outside the circular avatar crop
    final overlayPath = Path()
      ..addRect(rect)
      ..addOval(Rect.fromCircle(center: center, radius: radius))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      overlayPath,
      Paint()..color = Colors.black.withValues(alpha: 0.52),
    );

    // Crisp circular border ring
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
