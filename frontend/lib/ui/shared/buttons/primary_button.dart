import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../widgets/app_button_loader.dart';

class PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final double? width;
  final double height;
  final double fontSize;
  final IconData? icon;

  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.width = double.infinity,
    this.height = 50,
    this.fontSize = 16,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final textStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.1,
      color: Colors.white,
    );

    final button = ElevatedButton(
      onPressed: isLoading ? null : onPressed,
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return AppColors.primaryGreen.withValues(alpha: 0.48);
          }
          if (states.contains(WidgetState.pressed)) {
            return AppColors.primaryGreen.withValues(alpha: 0.78);
          }
          if (states.contains(WidgetState.hovered)) {
            return AppColors.primaryGreen.withValues(alpha: 0.92);
          }
          return AppColors.primaryGreen;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return Colors.white.withValues(alpha: 0.85);
          }
          return Colors.white;
        }),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        splashFactory: NoSplash.splashFactory,
        elevation: const WidgetStatePropertyAll(0),
        animationDuration: const Duration(milliseconds: 110),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12.0),
          ),
        ),
      ),
      child: isLoading
          ? const AppButtonLoader(
              color: Colors.white,
              size: 20,
              strokeWidth: 2.5,
            )
          : (icon != null
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: fontSize + 1, color: Colors.white),
                    const SizedBox(width: 6),
                    Text(label, style: textStyle),
                  ],
                )
              : Text(label, style: textStyle)),
    );

    if (width != null) {
      return SizedBox(
        width: width,
        height: height,
        child: button,
      );
    }

    return SizedBox(
      height: height,
      child: button,
    );
  }
}
