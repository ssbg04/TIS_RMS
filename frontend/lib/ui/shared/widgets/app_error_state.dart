import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/utils/theme_extension.dart';

class AppErrorState extends StatelessWidget {
  final String title;
  final String? message;
  final VoidCallback? onRetry;
  final String retryLabel;
  final IconData? icon;

  const AppErrorState({
    super.key,
    this.title = 'Unable to Load Data',
    this.message,
    this.onRetry,
    this.retryLabel = 'Retry',
    this.icon,
  });

  /// Factory constructor that presents a polite, non-technical message
  /// guiding the user to check network connection (Wi-Fi, internet, mobile data).
  factory AppErrorState.fromError({
    Key? key,
    dynamic error,
    VoidCallback? onRetry,
    String retryLabel = 'Retry',
    String? customTitle,
    String? customMessage,
  }) {
    return AppErrorState(
      key: key,
      title: customTitle ?? 'Unable to Load Data',
      message: customMessage ?? _friendlyMessage(error),
      onRetry: onRetry,
      retryLabel: retryLabel,
      icon: Icons.wifi_off_rounded,
    );
  }

  static String _friendlyMessage(dynamic error) {
    // If a clean custom message was passed, keep it only if not raw technical jargon
    if (error != null) {
      final str = error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      final lower = str.toLowerCase();
      final isTechnical = lower.contains('exception') ||
          lower.contains('socket') ||
          lower.contains('xmlhttprequest') ||
          lower.contains('host lookup') ||
          lower.contains('handshake') ||
          lower.contains('dio') ||
          lower.contains('http') ||
          lower.contains('stack trace') ||
          lower.contains('status code') ||
          lower.contains('typeerror') ||
          lower.contains('nosuchmethod') ||
          lower.contains('internal server');

      if (!isTechnical && str.length < 120 && !str.startsWith('Error:')) {
        return str;
      }
    }

    return 'Please check your Wi-Fi, internet connection, or mobile data and try again.';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final badgeBg = AppColors.error.withValues(alpha: isDark ? 0.16 : 0.10);
    final badgeBorder = AppColors.error.withValues(alpha: isDark ? 0.28 : 0.18);
    final textPrimary =
        isDark ? const Color(0xFFF2F2F7) : const Color(0xFF1C1C1E);
    final textSecondary =
        isDark ? const Color(0xFFAEAEB2) : const Color(0xFF636366);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSizes.p24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: badgeBorder, width: 0.5),
              ),
              child: Icon(
                icon ?? Icons.wifi_off_rounded,
                size: 26,
                color: AppColors.error,
              ),
            ),
            const SizedBox(height: AppSizes.p16),
            Text(
              title,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
                height: 1.25,
                color: textPrimary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Text(
                message ??
                    'Please check your Wi-Fi, internet connection, or mobile data and try again.',
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: AppSizes.p20),
              ElevatedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(
                  retryLabel,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryGreen,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shadowColor: Colors.transparent,
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSizes.p20,
                    vertical: 11,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
