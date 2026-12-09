import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/haptic_service.dart';
import '../../../core/services/sound_service.dart';
import '../../../core/utils/download_service.dart';

/// Shows a reusable success dialog.
///
/// Parameters:
/// - [context] – The [BuildContext] to use for showing the dialog.
/// - [message] – The body message to display (e.g. "Student added successfully!").
/// - [title] – Optional dialog title. Defaults to `'Success'`.
/// - [buttonLabel] – Optional OK button label. Defaults to `'OK'`.
/// - [onDismissed] – Optional callback invoked after the user taps the button.
/// - [filePath] – Optional file path to show as a clickable link.
/// - [notes] – Optional notes or instructions to display in an info callout.
Future<void> showSuccessDialog(
  BuildContext context, {
  required String message,
  String title = 'Success',
  String buttonLabel = 'OK',
  VoidCallback? onDismissed,
  String? filePath,
  String? notes,
}) {
  try {
    SoundService.playSuccess();
  } catch (_) {}
  try {
    HapticService.success();
  } catch (_) {}

  if (!context.mounted) return Future.value();

  final isDarkOuter = Theme.of(context).brightness == Brightness.dark;

  return showDialog<void>(
    context: context,
    barrierDismissible: false,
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
      final secondaryBtnBg =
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
                color: AppColors.success.withValues(alpha: isDark ? 0.18 : 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.success.withValues(
                    alpha: isDark ? 0.28 : 0.18,
                  ),
                  width: 0.5,
                ),
              ),
              child: const Icon(
                Icons.check_circle_rounded,
                color: AppColors.success,
                size: 22,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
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
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: textSecondary,
                ),
              ),
              if (notes != null && notes.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.info.withValues(
                      alpha: isDark ? 0.14 : 0.08,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.info.withValues(
                        alpha: isDark ? 0.28 : 0.18,
                      ),
                      width: 0.5,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        color: AppColors.info,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          notes,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: isDark
                                ? Colors.blue.shade200
                                : Colors.blue.shade900,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (filePath != null && filePath.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Saved Location',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                Tooltip(
                  message: 'Click to open file location',
                  child: InkWell(
                    onTap: () async {
                      try {
                        await DownloadService.openStorageFolder(filePath);
                      } catch (e) {
                        debugPrint('Error opening path: $e');
                      }
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primaryGreen.withValues(
                          alpha: isDark ? 0.14 : 0.08,
                        ),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppColors.primaryGreen.withValues(
                            alpha: isDark ? 0.28 : 0.22,
                          ),
                          width: 0.5,
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.folder_open_rounded,
                            color: AppColors.primaryGreen,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              filePath,
                              style: const TextStyle(
                                color: AppColors.primaryGreen,
                                decoration: TextDecoration.underline,
                                fontWeight: FontWeight.w500,
                                fontSize: 12.5,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.open_in_new_rounded,
                            color: AppColors.primaryGreen,
                            size: 15,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (filePath != null && filePath.isNotEmpty) ...[
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          backgroundColor: secondaryBtnBg,
                          foregroundColor: textPrimary,
                          elevation: 0,
                          shadowColor: Colors.transparent,
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 11,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () async {
                          try {
                            await DownloadService.openStorageFolder(filePath);
                          } catch (e) {
                            debugPrint('Error opening folder: $e');
                          }
                        },
                        icon: const Icon(Icons.folder_open_outlined, size: 16),
                        label: const Text(
                          'Show Folder',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryGreen,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shadowColor: Colors.transparent,
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 11,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () async {
                          try {
                            await DownloadService.openDownloadedFile(filePath);
                          } catch (e) {
                            debugPrint('Error opening file: $e');
                          }
                        },
                        icon: const Icon(Icons.visibility_outlined, size: 16),
                        label: const Text(
                          'Open File',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: textSecondary,
                    elevation: 0,
                    shadowColor: Colors.transparent,
                    minimumSize: const Size(0, 40),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                    onDismissed?.call();
                  },
                  child: const Text(
                    'Close',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.success,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shadowColor: Colors.transparent,
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  onDismissed?.call();
                },
                child: Text(
                  buttonLabel,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ],
      );
    },
  );
}
