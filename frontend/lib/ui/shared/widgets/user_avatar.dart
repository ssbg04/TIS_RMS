import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_constants.dart';
import 'avatar_crop_dialog.dart';

/// Represents a built-in, free, offline-ready avatar preset.
class AvatarPreset {
  final String id;
  final String label;
  final IconData icon;
  final List<Color> colors;

  const AvatarPreset({
    required this.id,
    required this.label,
    required this.icon,
    required this.colors,
  });
}

/// 12 harmonious Material 3 dual-tone gradient presets with crisp icons.
const List<AvatarPreset> kAvatarPresets = [
  AvatarPreset(
    id: 'preset:scholar',
    label: 'Scholar',
    icon: Icons.school_rounded,
    colors: [Color(0xFF1C8248), Color(0xFF0D9488)],
  ),
  AvatarPreset(
    id: 'preset:educator',
    label: 'Educator',
    icon: Icons.cast_for_education_rounded,
    colors: [Color(0xFF085F32), Color(0xFF22C55E)],
  ),
  AvatarPreset(
    id: 'preset:owl',
    label: 'Owl',
    icon: Icons.flutter_dash_rounded,
    colors: [Color(0xFF4F46E5), Color(0xFF7C3AED)],
  ),
  AvatarPreset(
    id: 'preset:book',
    label: 'Book',
    icon: Icons.menu_book_rounded,
    colors: [Color(0xFF2563EB), Color(0xFF0284C7)],
  ),
  AvatarPreset(
    id: 'preset:compass',
    label: 'Compass',
    icon: Icons.explore_rounded,
    colors: [Color(0xFF0891B2), Color(0xFF0EA5E9)],
  ),
  AvatarPreset(
    id: 'preset:leaf',
    label: 'Leaf',
    icon: Icons.eco_rounded,
    colors: [Color(0xFF15803D), Color(0xFF65A30D)],
  ),
  AvatarPreset(
    id: 'preset:star',
    label: 'Star',
    icon: Icons.star_rounded,
    colors: [Color(0xFFD97706), Color(0xFFF59E0B)],
  ),
  AvatarPreset(
    id: 'preset:shield',
    label: 'Shield',
    icon: Icons.shield_rounded,
    colors: [Color(0xFF334155), Color(0xFF475569)],
  ),
  AvatarPreset(
    id: 'preset:globe',
    label: 'Globe',
    icon: Icons.public_rounded,
    colors: [Color(0xFF0F766E), Color(0xFF06B6D4)],
  ),
  AvatarPreset(
    id: 'preset:lightbulb',
    label: 'Lightbulb',
    icon: Icons.lightbulb_rounded,
    colors: [Color(0xFFEA580C), Color(0xFFFBBF24)],
  ),
  AvatarPreset(
    id: 'preset:palette',
    label: 'Palette',
    icon: Icons.palette_rounded,
    colors: [Color(0xFFDB2777), Color(0xFF9333EA)],
  ),
  AvatarPreset(
    id: 'preset:science',
    label: 'Science',
    icon: Icons.science_rounded,
    colors: [Color(0xFF6D28D9), Color(0xFF2563EB)],
  ),
];

/// Looks up an [AvatarPreset] by its preset ID (e.g. `preset:scholar`).
AvatarPreset? findAvatarPreset(String? id) {
  if (id == null || !id.startsWith('preset:')) return null;
  for (final preset in kAvatarPresets) {
    if (preset.id == id) return preset;
  }
  return null;
}

String _resolveAvatarUrl(String url) {
  if (url.startsWith('http://') || url.startsWith('https://')) {
    return url;
  }
  final origin = ApiConstants.baseUrl.replaceFirst(RegExp(r'/api/?$'), '');
  final normalized = url.startsWith('/') ? url : '/$url';
  return '$origin$normalized';
}

/// Circular user avatar supporting offline presets, network images with smooth
/// initials fallback, crisp initials-only rendering, optional border, and an
/// optional camera/edit badge.
class UserAvatar extends StatelessWidget {
  final String? avatarUrl;
  final String initials;
  final double radius;
  final Color? backgroundColor;
  final Color? textColor;
  final bool showBorder;
  final bool showEditBadge;
  final VoidCallback? onTap;

  const UserAvatar({
    super.key,
    this.avatarUrl,
    required this.initials,
    this.radius = 20,
    this.backgroundColor,
    this.textColor,
    this.showBorder = false,
    this.showEditBadge = false,
    this.onTap,
  });

  Widget _buildInitialsCircle(bool isDark) {
    final size = radius * 2;
    final bg = backgroundColor ??
        (isDark
            ? AppColors.primaryGreen.withValues(alpha: 0.24)
            : AppColors.primaryGreen.withValues(alpha: 0.14));
    final fg = textColor ??
        (isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen);
    final displayText =
        initials.trim().isNotEmpty ? initials.trim().toUpperCase() : '?';

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: bg,
      ),
      alignment: Alignment.center,
      child: Text(
        displayText,
        style: TextStyle(
          color: fg,
          fontSize: (radius * 0.72).clamp(10.0, 36.0),
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          height: 1.0,
        ),
      ),
    );
  }

  Widget _buildPresetCircle(AvatarPreset preset) {
    final size = radius * 2;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: preset.colors,
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        preset.icon,
        size: (radius * 1.05).clamp(14.0, 48.0),
        color: Colors.white,
      ),
    );
  }

  Widget _buildNetworkCircle(String url, bool isDark) {
    final size = radius * 2;
    final fullUrl = _resolveAvatarUrl(url);
    final fallback = _buildInitialsCircle(isDark);

    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: Image.network(
          fullUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) return child;
            return Stack(
              fit: StackFit.expand,
              children: [
                fallback,
                Container(
                  color: Colors.black.withValues(alpha: 0.08),
                ),
              ],
            );
          },
          errorBuilder: (context, error, stackTrace) => fallback,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final trimmedUrl = avatarUrl?.trim();

    Widget core;
    if (trimmedUrl != null && trimmedUrl.startsWith('preset:')) {
      final preset = findAvatarPreset(trimmedUrl);
      core = preset != null
          ? _buildPresetCircle(preset)
          : _buildInitialsCircle(isDark);
    } else if (trimmedUrl != null && trimmedUrl.isNotEmpty) {
      core = _buildNetworkCircle(trimmedUrl, isDark);
    } else {
      core = _buildInitialsCircle(isDark);
    }

    if (showBorder) {
      final borderColor =
          isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;
      core = Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: borderColor.withValues(alpha: 0.85),
            width: 2,
          ),
        ),
        child: core,
      );
    }

    Widget result = core;
    if (showEditBadge) {
      final badgeSize = (radius * 0.62).clamp(18.0, 28.0);
      final surfaceColor =
          isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite;
      result = Stack(
        clipBehavior: Clip.none,
        children: [
          core,
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: badgeSize,
              height: badgeSize,
              decoration: BoxDecoration(
                color: AppColors.primaryGreen,
                shape: BoxShape.circle,
                border: Border.all(color: surfaceColor, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.2),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.camera_alt_rounded,
                size: badgeSize * 0.56,
                color: Colors.white,
              ),
            ),
          ),
        ],
      );
    }

    if (onTap != null) {
      result = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: result,
        ),
      );
    }

    return result;
  }
}

/// Material 3 modal dialog allowing users to upload a custom profile photo,
/// select one of 12 free offline preset avatars, or remove their current avatar.
class AvatarPickerDialog extends StatefulWidget {
  final String initials;
  final String? currentAvatarUrl;
  final Future<String?> Function(File file) onUploadFile;
  final Future<String?> Function(String presetId) onSelectPreset;
  final Future<void> Function() onRemove;

  const AvatarPickerDialog({
    super.key,
    required this.initials,
    this.currentAvatarUrl,
    required this.onUploadFile,
    required this.onSelectPreset,
    required this.onRemove,
  });

  static Future<String?> show(
    BuildContext context, {
    required String initials,
    String? currentAvatarUrl,
    required Future<String?> Function(File file) onUploadFile,
    required Future<String?> Function(String presetId) onSelectPreset,
    required Future<void> Function() onRemove,
  }) {
    return showDialog<String?>(
      context: context,
      barrierDismissible: true,
      builder: (context) => AvatarPickerDialog(
        initials: initials,
        currentAvatarUrl: currentAvatarUrl,
        onUploadFile: onUploadFile,
        onSelectPreset: onSelectPreset,
        onRemove: onRemove,
      ),
    );
  }

  @override
  State<AvatarPickerDialog> createState() => _AvatarPickerDialogState();
}

class _AvatarPickerDialogState extends State<AvatarPickerDialog> {
  String? _previewAvatarUrl;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _previewAvatarUrl = widget.currentAvatarUrl;
  }

  bool get _hasAvatar =>
      _previewAvatarUrl != null && _previewAvatarUrl!.trim().isNotEmpty;

  String get _currentStatusLabel {
    final current = _previewAvatarUrl?.trim();
    if (current == null || current.isEmpty) {
      return 'Using default initials';
    }
    final preset = findAvatarPreset(current);
    if (preset != null) {
      return 'Preset: ${preset.label}';
    }
    return 'Custom uploaded photo';
  }

  Future<void> _handleUploadPhoto() async {
    if (_isSaving) return;
    setState(() => _errorMessage = null);

    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
      );
      if (result == null || result.files.isEmpty) return;

      final path = result.files.single.path;
      if (path == null || path.isEmpty) {
        setState(() {
          _errorMessage = 'Could not read the selected image file.';
        });
        return;
      }

      if (!mounted) return;
      final croppedFile = await AvatarCropDialog.show(
        context,
        imageFile: File(path),
      );
      if (croppedFile == null || !mounted) return;

      final confirmed = await _confirmAvatarChange(
        title: 'Save Profile Picture?',
        message: 'Save this photo as the new profile picture?',
        confirmLabel: 'Save Photo',
      );
      if (!confirmed || !mounted) {
        try {
          if (await croppedFile.exists()) {
            await croppedFile.delete();
          }
        } catch (_) {}
        return;
      }

      setState(() => _isSaving = true);
      try {
        final updatedUrl = await widget.onUploadFile(croppedFile);
        if (!mounted) return;
        setState(() {
          _previewAvatarUrl = updatedUrl;
          _isSaving = false;
        });
        Navigator.of(context).pop(updatedUrl);
      } finally {
        try {
          if (await croppedFile.exists()) {
            await croppedFile.delete();
          }
        } catch (_) {}
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = ApiConstants.extractErrorMessage(
          e,
          'Failed to upload avatar photo.',
        );
      });
    }
  }

  Future<bool> _confirmAvatarChange({
    required String title,
    required String message,
    required String confirmLabel,
    bool isDanger = false,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor:
                  isDanger ? Colors.red.shade700 : AppColors.primaryGreen,
              foregroundColor: Colors.white,
            ),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _handleSelectPreset(AvatarPreset preset) async {
    if (_isSaving) return;
    if (_previewAvatarUrl == preset.id) return;

    final confirmed = await _confirmAvatarChange(
      title: 'Change Profile Avatar?',
      message: 'Set profile picture to the "${preset.label}" preset avatar?',
      confirmLabel: 'Save Avatar',
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _errorMessage = null;
      _isSaving = true;
      _previewAvatarUrl = preset.id;
    });

    try {
      final updatedUrl = await widget.onSelectPreset(preset.id);
      if (!mounted) return;
      setState(() {
        _previewAvatarUrl = updatedUrl ?? preset.id;
        _isSaving = false;
      });
      Navigator.of(context).pop(updatedUrl ?? preset.id);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _previewAvatarUrl = widget.currentAvatarUrl;
        _errorMessage = ApiConstants.extractErrorMessage(
          e,
          'Failed to update avatar preset.',
        );
      });
    }
  }

  Future<void> _handleRemoveAvatar() async {
    if (_isSaving) return;

    final confirmed = await _confirmAvatarChange(
      title: 'Remove Profile Picture?',
      message: 'Remove the current profile picture and revert to default initials?',
      confirmLabel: 'Remove',
      isDanger: true,
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _errorMessage = null;
      _isSaving = true;
    });

    try {
      await widget.onRemove();
      if (!mounted) return;
      setState(() {
        _previewAvatarUrl = null;
        _isSaving = false;
      });
      Navigator.of(context).pop('');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = ApiConstants.extractErrorMessage(
          e,
          'Failed to remove avatar.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor =
        isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite;
    final secondarySurface =
        isDark ? AppColors.darkSurface2 : AppColors.hoverLight;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.borderLight;
    final primaryText =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final secondaryText =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;
    final accentGreen =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;

    return PopScope(
      canPop: !_isSaving,
      child: Dialog(
        backgroundColor: surfaceColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: borderColor.withValues(alpha: 0.7)),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Stack(
            children: [
              SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: AppColors.primaryGreen
                                .withValues(alpha: isDark ? 0.22 : 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.account_circle_rounded,
                            color: accentGreen,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Choose Profile Picture',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: primaryText,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: _isSaving
                              ? null
                              : () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.close_rounded,
                            color: secondaryText,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Live preview
                    Center(
                      child: Column(
                        children: [
                          UserAvatar(
                            avatarUrl: _previewAvatarUrl,
                            initials: widget.initials,
                            radius: 40,
                            showBorder: true,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _currentStatusLabel,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Upload & Remove actions
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: _isSaving ? null : _handleUploadPhoto,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primaryGreen,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 11,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(Icons.upload_rounded, size: 18),
                          label: const Text(
                            'Upload Photo',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (_hasAvatar) ...[
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            onPressed: _isSaving ? null : _handleRemoveAvatar,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.error,
                              side: BorderSide(
                                color: AppColors.error.withValues(alpha: 0.6),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                            ),
                            label: const Text(
                              'Remove',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ],
                    ),

                    // Inline error banner
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.error.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.error.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              color: AppColors.error,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _errorMessage!,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: isDark
                                      ? Colors.red.shade200
                                      : Colors.red.shade800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 18),
                    Divider(height: 1, color: borderColor.withValues(alpha: 0.6)),
                    const SizedBox(height: 14),

                    // Presets section header
                    Text(
                      'Choose a Free Preset Avatar',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: primaryText,
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 4-column grid of 12 presets
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: kAvatarPresets.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 4,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        mainAxisExtent: 96,
                      ),
                      itemBuilder: (context, index) {
                        final preset = kAvatarPresets[index];
                        final isSelected = _previewAvatarUrl == preset.id;

                        return Tooltip(
                          message: preset.label,
                          child: InkWell(
                            onTap: _isSaving
                                ? null
                                : () => _handleSelectPreset(preset),
                            borderRadius: BorderRadius.circular(12),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? AppColors.primaryGreen.withValues(
                                        alpha: isDark ? 0.2 : 0.1,
                                      )
                                    : secondarySurface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSelected
                                      ? accentGreen
                                      : borderColor.withValues(alpha: 0.5),
                                  width: isSelected ? 2 : 1,
                                ),
                              ),
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 44,
                                          height: 44,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            gradient: LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: preset.colors,
                                            ),
                                          ),
                                          alignment: Alignment.center,
                                          child: Icon(
                                            preset.icon,
                                            color: Colors.white,
                                            size: 22,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          preset.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: isSelected
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: isSelected
                                                ? accentGreen
                                                : secondaryText,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isSelected)
                                    Positioned(
                                      top: -2,
                                      right: -2,
                                      child: Container(
                                        width: 18,
                                        height: 18,
                                        decoration: BoxDecoration(
                                          color: AppColors.primaryGreen,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: surfaceColor,
                                            width: 1.5,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: const Icon(
                                          Icons.check_rounded,
                                          size: 11,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),

              // Loading overlay while saving
              if (_isSaving)
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      color: (isDark ? Colors.black : Colors.white)
                          .withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    alignment: Alignment.center,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(color: accentGreen),
                        const SizedBox(height: 12),
                        Text(
                          'Saving avatar...',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: primaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
