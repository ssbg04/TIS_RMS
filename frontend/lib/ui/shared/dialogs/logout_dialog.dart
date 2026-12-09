import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/haptic_service.dart';
import '../../../core/services/sound_service.dart';
import '../../providers/auth_provider.dart';
import '../../screens/login/login_screen.dart';

/// A reusable function to show the logout confirmation and handle the logout process.
Future<void> showLogoutConfirmationDialog(BuildContext context) async {
  if (!context.mounted) return;
  try {
    SoundService.playWarning();
    HapticService.warning();
  } catch (_) {}

  final isDarkOuter = Theme.of(context).brightness == Brightness.dark;

  return showDialog(
    context: context,
    barrierColor: Colors.black.withValues(alpha: isDarkOuter ? 0.55 : 0.32),
    builder: (ctx) => Consumer(
      builder: (context, ref, child) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final cardBg =
            isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
        final borderColor = isDark
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.black.withValues(alpha: 0.08);
        final textPrimary =
            isDark ? const Color(0xFFF2F2F7) : const Color(0xFF1C1C1E);
        final textSecondary =
            isDark ? const Color(0xFFAEAEB2) : const Color(0xFF636366);
        final cancelBg =
            isDark ? const Color(0xFF2C2C2E) : const Color(0xFFF2F2F7);

        return AlertDialog(
          backgroundColor: cardBg,
          surfaceTintColor: Colors.transparent,
          shadowColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: borderColor, width: 0.5),
          ),
          titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
          contentPadding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          title: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(
                    alpha: isDark ? 0.18 : 0.12,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.error.withValues(
                      alpha: isDark ? 0.28 : 0.18,
                    ),
                    width: 0.5,
                  ),
                ),
                child: const Icon(
                  Icons.logout_rounded,
                  color: AppColors.error,
                  size: 22,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Confirm Logout',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                  height: 1.25,
                  color: textPrimary,
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Text(
              'Are you sure you want to log out of your account?',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: textSecondary,
              ),
            ),
          ),
          actions: [
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    style: TextButton.styleFrom(
                      backgroundColor: cancelBg,
                      foregroundColor: textPrimary,
                      elevation: 0,
                      shadowColor: Colors.transparent,
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.error,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shadowColor: Colors.transparent,
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () async {
                      // Capture navigator before the dialog is unmounted
                      final navigator = Navigator.of(
                        context,
                        rootNavigator: true,
                      );

                      // 1. Close the dialog immediately for responsiveness
                      navigator.pop();

                      // 2. Remove all saved credentials for security
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.remove('rememberMe');
                      await prefs.remove('saved_username');
                      await prefs.remove('saved_password');

                      // 3. Capture notifier BEFORE unmounting to prevent ProviderException
                      final authNotifier = ref.read(authProvider.notifier);

                      // 4. Navigate FIRST to LoginScreen and destroy routing history.
                      //    This unmounts all active screens BEFORE providers are invalidated,
                      //    preventing "ref used after unmount" / ProviderException errors
                      //    when logging out from non-dashboard tabs.
                      navigator.pushAndRemoveUntil(
                        MaterialPageRoute(builder: (_) => const LoginScreen()),
                        (route) => false,
                      );

                      // 5. Wait for the route transition animation to finish.
                      //    This guarantees the old screens are fully unmounted before their
                      //    providers are invalidated, preventing "used after unmount" or
                      //    "multiple tickers" exceptions during the transition.
                      await Future.delayed(const Duration(milliseconds: 500));

                      // 6. Invalidate all persistent providers safely in the background.
                      await authNotifier.logout();
                    },
                    child: const Text(
                      'Logout',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
