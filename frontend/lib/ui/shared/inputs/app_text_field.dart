import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';

/// Shared decoration helper for dropdowns and custom inputs that should match
/// [AppTextField]'s modern 1px-border + subtle-fill style.
InputDecoration buildAppInputDecoration(
  BuildContext context, {
  String? hintText,
  String? helperText,
  String? counterText,
  Widget? prefixIcon,
  Widget? suffixIcon,
  bool enabled = true,
  EdgeInsetsGeometry? contentPadding,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final fillColor = !enabled
      ? (isDark
            ? AppColors.darkSurface2.withValues(alpha: 0.45)
            : const Color(0xFFF1F5F9))
      : (isDark ? AppColors.darkSurface2 : const Color(0xFFF8FAFC));
  final idleBorderColor = isDark
      ? AppColors.darkBorder
      : Colors.grey.shade300;
  final hintColor = isDark
      ? AppColors.darkTextSecondary.withValues(alpha: 0.7)
      : Colors.grey.shade500;

  OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide(color: color, width: width),
  );

  return InputDecoration(
    hintText: hintText,
    helperText: helperText,
    counterText: counterText,
    hintStyle: TextStyle(fontSize: 13, color: hintColor),
    helperStyle: TextStyle(
      fontSize: 11,
      color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
    ),
    errorStyle: const TextStyle(fontSize: 11, height: 1.2),
    prefixIcon: prefixIcon,
    prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 38),
    suffixIcon: suffixIcon,
    suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
    filled: true,
    fillColor: fillColor,
    isDense: true,
    contentPadding:
        contentPadding ??
        const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    border: border(idleBorderColor, 1),
    enabledBorder: border(idleBorderColor, 1),
    disabledBorder: border(idleBorderColor.withValues(alpha: 0.55), 1),
    focusedBorder: border(AppColors.primaryGreen, 1.6),
    errorBorder: border(AppColors.error, 1.3),
    focusedErrorBorder: border(AppColors.error, 1.6),
  );
}

/// Optimized, modern Material 3 text field with a static above-field label,
/// crisp 1px border, smooth focus ring, and optional zero-rebuild clear button.
class AppTextField extends StatelessWidget {
  final TextEditingController? controller;
  final String? label;
  final bool isRequired;
  final String? hintText;
  final String? helperText;
  final IconData? prefixIcon;
  final Widget? suffixIcon;
  final bool showClearButton;
  final bool readOnly;
  final bool enabled;
  final bool obscureText;
  final int? maxLength;
  final int maxLines;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final List<TextInputFormatter>? inputFormatters;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onTap;
  final FocusNode? focusNode;
  final String? counterText;
  final bool autofocus;

  const AppTextField({
    super.key,
    this.controller,
    this.label,
    this.isRequired = false,
    this.hintText,
    this.helperText,
    this.prefixIcon,
    this.suffixIcon,
    this.showClearButton = false,
    this.readOnly = false,
    this.enabled = true,
    this.obscureText = false,
    this.maxLength,
    this.maxLines = 1,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters,
    this.validator,
    this.onChanged,
    this.onTap,
    this.focusNode,
    this.counterText,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;
    final labelColor = isDark
        ? AppColors.darkTextSecondary
        : AppColors.textSecondary;

    Widget? resolvedSuffix = suffixIcon;
    if (showClearButton && controller != null && enabled && !readOnly) {
      resolvedSuffix = ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller!,
        builder: (ctx, value, _) {
          if (value.text.isEmpty) {
            return suffixIcon ?? const SizedBox.shrink();
          }
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: labelColor,
                ),
                tooltip: 'Clear',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                onPressed: () {
                  controller!.clear();
                  onChanged?.call('');
                },
              ),
              ?suffixIcon,
            ],
          );
        },
      );
    }

    final field = TextFormField(
      controller: controller,
      focusNode: focusNode,
      readOnly: readOnly,
      enabled: enabled,
      obscureText: obscureText,
      autofocus: autofocus,
      maxLength: maxLength,
      maxLines: maxLines,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      textCapitalization: textCapitalization,
      inputFormatters: inputFormatters,
      validator: validator,
      onChanged: onChanged,
      onTap: onTap,
      style: TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: enabled ? textPrimary : labelColor,
      ),
      decoration: buildAppInputDecoration(
        context,
        hintText: hintText,
        helperText: helperText,
        counterText: counterText,
        enabled: enabled,
        prefixIcon: prefixIcon != null
            ? Icon(prefixIcon, size: 18, color: labelColor)
            : null,
        suffixIcon: resolvedSuffix,
      ),
    );

    if (label == null || label!.isEmpty) {
      return field;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label!,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: labelColor,
                ),
              ),
              if (isRequired)
                const Text(
                  ' *',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.error,
                  ),
                ),
            ],
          ),
        ),
        field,
      ],
    );
  }
}
