import 'package:flutter/material.dart';

/// Clean, modern Emerald Green folder icon matching the TIS RMS design system
/// across both Light and Dark themes.
///
/// Features:
/// - Deep emerald back plate with smooth curved tab geometry.
/// - Crisp off-white document sheets peeking from the pocket.
/// - Clean two-stop emerald front flap with a subtle 1px top-rim highlight border.
/// - Documents screen: Sleek translucent capsule pills for JHS & SHS completion status.
/// - Archives screen: Minimalist archival vault seal emblem.
class StyledFolderIcon extends StatelessWidget {
  final int jhsCompleted;
  final int jhsTotal;
  final int shsCompleted;
  final int shsTotal;
  final bool isMobile;
  final bool isArchived;
  final bool showBadges;

  const StyledFolderIcon({
    super.key,
    required this.jhsCompleted,
    required this.jhsTotal,
    required this.shsCompleted,
    required this.shsTotal,
    this.isMobile = false,
    this.isArchived = false,
    this.showBadges = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Proportions calibrated for touch targets and crisp vector scaling
    final width = isMobile ? 92.0 : 104.0;
    final height = isMobile ? 66.0 : 74.0;
    final frontHeight = isMobile ? 50.0 : 56.0;

    // TIS RMS Emerald Green palette (Light & Dark mode)
    final backColor = isDark
        ? const Color(0xFF064E3B)
        : const Color(0xFF006B3B);

    final pocketInteriorColor = isDark
        ? const Color(0xFF022C22)
        : const Color(0xFF004D2A);

    final frontGradient = isDark
        ? const [
            Color(0xFF059669),
            Color(0xFF047857),
          ]
        : const [
            Color(0xFF009150),
            Color(0xFF00A85E),
          ];

    final frontSheetColor = isDark
        ? const Color(0xFFE2E8F0)
        : Colors.white.withValues(alpha: 0.92);

    final backSheetColor = isDark
        ? const Color(0xFFCBD5E1).withValues(alpha: 0.80)
        : Colors.white.withValues(alpha: 0.72);

    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          // ── 1. Back Plate with Smooth Organic Tab ───────────────────────────
          Positioned.fill(
            child: CustomPaint(
              painter: _ModernFolderBackPainter(
                colorTop: backColor,
                colorBottom: backColor,
                tabWidthRatio: 0.44,
              ),
            ),
          ),

          // ── 2. Subtle Interior Pocket Depth ─────────────────────────────────
          Positioned(
            top: isMobile ? 12.0 : 14.0,
            left: 5,
            right: 5,
            height: isMobile ? 16.0 : 18.0,
            child: Container(
              decoration: BoxDecoration(
                color: pocketInteriorColor.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),

          // ── 3. Crisp Document Papers Peeking Out ────────────────────────────
          // Back Document Sheet (Slightly tilted)
          Positioned(
            top: isMobile ? 7.0 : 8.0,
            left: width * 0.17,
            right: width * 0.13,
            height: isMobile ? 28.0 : 32.0,
            child: Transform.rotate(
              angle: 0.03,
              child: Container(
                decoration: BoxDecoration(
                  color: backSheetColor,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                ),
              ),
            ),
          ),
          // Front Document Sheet (Crisp Off-White with Subtle Rule Lines)
          Positioned(
            top: isMobile ? 8.0 : 9.5,
            left: width * 0.14,
            right: width * 0.16,
            height: isMobile ? 30.0 : 34.0,
            child: Container(
              decoration: BoxDecoration(
                color: frontSheetColor,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
              ),
              padding: const EdgeInsets.only(top: 5, left: 7, right: 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 2.2,
                    width: width * 0.38,
                    decoration: BoxDecoration(
                      color: const Color(0xFF94A3B8).withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(1.5),
                    ),
                  ),
                  const SizedBox(height: 3.5),
                  Container(
                    height: 2.0,
                    width: width * 0.24,
                    decoration: BoxDecoration(
                      color: const Color(0xFF94A3B8).withValues(alpha: 0.30),
                      borderRadius: BorderRadius.circular(1.5),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ── 4. Clean Emerald Front Flap with 1px Subtle Highlight Border ────
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: frontHeight,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: frontGradient,
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.18),
                  width: 1.0,
                ),
              ),
              child: Center(
                child: isArchived
                    // Archives: Minimalist Vault Emblem
                    ? Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.16),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.24),
                            width: 0.8,
                          ),
                        ),
                        child: Icon(
                          Icons.inventory_2_rounded,
                          size: isMobile ? 18 : 21,
                          color: Colors.white.withValues(alpha: 0.95),
                        ),
                      )
                    // Documents: Sleek Modern Capsule Progress Pills (when showBadges is true)
                    : showBadges
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _buildCapsulePill('JHS', jhsCompleted, jhsTotal, isJhs: true),
                                  const SizedBox(width: 5),
                                  _buildCapsulePill('SHS', shsCompleted, shsTotal, isJhs: false),
                                ],
                              ),
                            ),
                          )
                        : Container(
                            width: isMobile ? 28 : 32,
                            height: 3.5,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.28),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCapsulePill(String label, int done, int total, {required bool isJhs}) {
    final isComplete = total > 0 && done >= total;

    final dotColor = isComplete
        ? const Color(0xFF6EE7B7)
        : (isJhs
            ? const Color(0xFFFDE68A)
            : const Color(0xFFBFDBFE));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 3),
      decoration: BoxDecoration(
        color: isComplete
            ? const Color(0xFF022C22).withValues(alpha: 0.42)
            : Colors.black.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.24),
          width: 0.75,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isComplete)
            const Padding(
              padding: EdgeInsets.only(right: 3),
              child: Icon(Icons.check_rounded, size: 10.5, color: Color(0xFF6EE7B7)),
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Container(
                width: 4.5,
                height: 4.5,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          Text(
            '$label $done/$total',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.15,
            ),
          ),
        ],
      ),
    );
  }
}

/// Custom painter for the back plate of the folder, rendering continuous bezier curves
class _ModernFolderBackPainter extends CustomPainter {
  final Color colorTop;
  final Color colorBottom;
  final double tabWidthRatio;

  _ModernFolderBackPainter({
    required this.colorTop,
    required this.colorBottom,
    required this.tabWidthRatio,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final tabW = w * tabWidthRatio;
    const tabH = 13.0;
    const r = 9.0;

    final path = Path();
    // Start at bottom-left corner
    path.moveTo(0, h - r);
    path.quadraticBezierTo(0, h, r, h);
    // Bottom edge to bottom-right
    path.lineTo(w - r, h);
    path.quadraticBezierTo(w, h, w, h - r);
    // Right side up to shoulder
    path.lineTo(w, tabH + 2);
    path.quadraticBezierTo(w, tabH - 2, w - r, tabH - 2);
    // Shoulder to tab curve
    path.lineTo(tabW + 7, tabH - 2);
    path.quadraticBezierTo(tabW + 1, tabH - 2, tabW - 3, tabH - 6);
    path.lineTo(tabW - 6, 3);
    path.quadraticBezierTo(tabW - 8, 0, tabW - 14, 0);
    // Tab top to top-left corner
    path.lineTo(r, 0);
    path.quadraticBezierTo(0, 0, 0, r);
    path.close();

    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [colorTop, colorBottom],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ModernFolderBackPainter oldDelegate) {
    return oldDelegate.colorTop != colorTop ||
        oldDelegate.colorBottom != colorBottom ||
        oldDelegate.tabWidthRatio != tabWidthRatio;
  }
}
