import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/haptic_service.dart';
import '../../../core/services/sound_service.dart';

/// Shows a reusable confirmation dialog and returns true if confirmed, false/null otherwise.
///
/// Parameters:
/// - [context]      – BuildContext to show the dialog.
/// - [title]        – Dialog title (e.g. "Deactivate User?").
/// - [message]      – Body description or prompt.
/// - [confirmLabel] – Label for the positive/action button (defaults to 'Confirm').
/// - [cancelLabel]  – Label for the dismiss button (defaults to 'Cancel').
/// - [isDanger]     – When true, styles the action as destructive/danger (red).
/// - [confirmColor] – Custom color for the confirm button.
/// - [icon]         – Optional leading icon (defaults to help/warning icon).
/// - [iconColor]    – Optional color for the icon.
/// - [customBody]   – Optional additional widget below the message.
Future<bool?> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  bool isDanger = false,
  Color? confirmColor,
  IconData? icon,
  Color? iconColor,
  Widget? customBody,
}) {
  final effectiveIconColor =
      iconColor ?? (isDanger ? AppColors.error : AppColors.primaryGreen);
  final effectiveConfirmColor =
      confirmColor ?? (isDanger ? AppColors.error : AppColors.primaryGreen);
  final effectiveIcon =
      icon ?? (isDanger ? Icons.warning_amber_rounded : Icons.help_outline_rounded);

  if (!context.mounted) return Future.value(false);

  try {
    if (isDanger) {
      SoundService.playWarning();
      HapticService.warning();
    } else {
      SoundService.playConfirm();
      HapticService.medium();
    }
  } catch (_) {}

  final isDarkOuter = Theme.of(context).brightness == Brightness.dark;

  return showDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withValues(alpha: isDarkOuter ? 0.55 : 0.32),
    builder: (dialogContext) {
      final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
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
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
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
                color: effectiveIconColor.withValues(
                  alpha: isDark ? 0.18 : 0.12,
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: effectiveIconColor.withValues(
                    alpha: isDark ? 0.28 : 0.18,
                  ),
                  width: 0.5,
                ),
              ),
              child: Icon(effectiveIcon, color: effectiveIconColor, size: 22),
            ),
            const SizedBox(height: 14),
            Text(
              title,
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: textSecondary,
                  height: 1.45,
                ),
              ),
              if (customBody != null) ...[
                const SizedBox(height: 14),
                customBody,
              ],
            ],
          ),
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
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
                  child: Text(
                    cancelLabel,
                    style: const TextStyle(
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
                    backgroundColor: effectiveConfirmColor,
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
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: Text(
                    confirmLabel,
                    style: const TextStyle(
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
  );
}
