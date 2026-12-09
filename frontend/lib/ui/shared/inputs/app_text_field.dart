import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';

/// Shared decoration helper for dropdowns and custom inputs that should match
/// [AppTextField]'s Apple HIG 12px-radius, 0.5px-hairline border + subtle-fill style.
InputDecoration buildAppInputDecoration(
  BuildContext context, {
  String? hintText,
  String? helperText,
  String? errorText,
  String? counterText,
  String? prefixText,
  String? suffixText,
  Widget? prefixIcon,
  Widget? suffixIcon,
  bool enabled = true,
  EdgeInsetsGeometry? contentPadding,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final fillColor = !enabled
      ? (isDark
            ? AppColors.darkSurface2.withValues(alpha: 0.5)
            : AppColors.inputBackground.withValues(alpha: 0.6))
      : (isDark ? AppColors.darkSurface2 : AppColors.inputBackground);
  final idleBorderColor = isDark
      ? AppColors.darkBorder
      : AppColors.borderLight;
  final hintColor = isDark ? AppColors.darkTextMuted : AppColors.textMuted;

  OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: color, width: width),
  );

  return InputDecoration(
    hintText: hintText,
    helperText: helperText,
    errorText: errorText,
    counterText: counterText,
    prefixText: prefixText,
    suffixText: suffixText,
    hintStyle: TextStyle(
      fontSize: 13.5,
      letterSpacing: -0.1,
      color: hintColor,
    ),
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
    border: border(idleBorderColor, 0.5),
    enabledBorder: border(idleBorderColor, 0.5),
    disabledBorder: border(idleBorderColor.withValues(alpha: 0.5), 0.5),
    focusedBorder: border(AppColors.primaryGreen, 1.5),
    errorBorder: border(AppColors.error, 1.0),
    focusedErrorBorder: border(AppColors.error, 1.5),
  );
}

/// Optimized, iOS-style rounded filled text field with a static above-field label,
/// 0.5px hairline border, crisp 1.5px focus border, and optional zero-rebuild clear button.
class AppTextField extends StatelessWidget {
  final TextEditingController? controller;
  final String? initialValue;
  final String? label;
  final bool isRequired;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final String? prefixText;
  final String? suffixText;
  final IconData? prefixIcon;
  final Color? prefixIconColor;
  final Widget? suffixIcon;
  final bool isPassword;
  final VoidCallback? onToggleVisibility;
  final bool showClearButton;
  final bool readOnly;
  final bool enabled;
  final bool obscureText;
  final int? maxLength;
  final int? minLines;
  final int? maxLines;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final TextAlign textAlign;
  final TextStyle? style;
  final EdgeInsetsGeometry? contentPadding;
  final List<TextInputFormatter>? inputFormatters;
  final String? Function(String?)? validator;
  final AutovalidateMode? autovalidateMode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onFieldSubmitted;
  final VoidCallback? onTap;
  final FocusNode? focusNode;
  final String? counterText;
  final bool autofocus;
  final Iterable<String>? autofillHints;

  const AppTextField({
    super.key,
    this.controller,
    this.initialValue,
    this.label,
    this.isRequired = false,
    this.hintText,
    this.helperText,
    this.errorText,
    this.prefixText,
    this.suffixText,
    this.prefixIcon,
    this.prefixIconColor,
    this.suffixIcon,
    this.isPassword = false,
    this.onToggleVisibility,
    this.showClearButton = false,
    this.readOnly = false,
    this.enabled = true,
    this.obscureText = false,
    this.maxLength,
    this.minLines,
    this.maxLines = 1,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.textAlign = TextAlign.start,
    this.style,
    this.contentPadding,
    this.inputFormatters,
    this.validator,
    this.autovalidateMode,
    this.onChanged,
    this.onFieldSubmitted,
    this.onTap,
    this.focusNode,
    this.counterText,
    this.autofocus = false,
    this.autofillHints,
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

    Widget? baseSuffix = suffixIcon;
    if (baseSuffix == null && isPassword && onToggleVisibility != null) {
      baseSuffix = IconButton(
        icon: Icon(
          obscureText
              ? Icons.visibility_off_outlined
              : Icons.visibility_outlined,
          size: 18,
          color: labelColor,
        ),
        tooltip: obscureText ? 'Show password' : 'Hide password',
        visualDensity: VisualDensity.compact,
        onPressed: onToggleVisibility,
      );
    }

    Widget? resolvedSuffix = baseSuffix;
    if (showClearButton && controller != null && enabled && !readOnly) {
      resolvedSuffix = ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller!,
        builder: (ctx, value, _) {
          if (value.text.isEmpty) {
            return baseSuffix ?? const SizedBox.shrink();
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
              ?baseSuffix,
            ],
          );
        },
      );
    }

    final field = TextFormField(
      controller: controller,
      initialValue: initialValue,
      focusNode: focusNode,
      readOnly: readOnly,
      enabled: enabled,
      obscureText: obscureText,
      autofocus: autofocus,
      autofillHints: autofillHints,
      maxLength: maxLength,
      minLines: minLines,
      maxLines: obscureText ? 1 : maxLines,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      textCapitalization: textCapitalization,
      textAlign: textAlign,
      inputFormatters: inputFormatters,
      validator: validator,
      autovalidateMode: autovalidateMode,
      onChanged: onChanged,
      onFieldSubmitted: onFieldSubmitted,
      onTap: onTap,
      style:
          style ??
          TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            color: enabled ? textPrimary : labelColor,
          ),
      decoration: buildAppInputDecoration(
        context,
        hintText: hintText,
        helperText: helperText,
        errorText: errorText,
        counterText: counterText,
        prefixText: prefixText,
        suffixText: suffixText,
        enabled: enabled,
        contentPadding: contentPadding,
        prefixIcon: prefixIcon != null
            ? Icon(prefixIcon, size: 18, color: prefixIconColor ?? labelColor)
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

/// Optimized, iOS-style dropdown field matching [AppTextField]'s
/// static above-field label, 0.5px hairline border, subtle fill, and 1.5px focus border.
class AppDropdownField<T> extends StatelessWidget {
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final String? label;
  final bool isRequired;
  final String? hintText;
  final String? helperText;
  final IconData? prefixIcon;
  final Color? prefixIconColor;
  final Widget? suffixIcon;
  final bool enabled;
  final bool isExpanded;
  final String? Function(T?)? validator;
  final EdgeInsetsGeometry? contentPadding;

  const AppDropdownField({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.label,
    this.isRequired = false,
    this.hintText,
    this.helperText,
    this.prefixIcon,
    this.prefixIconColor,
    this.suffixIcon,
    this.enabled = true,
    this.isExpanded = true,
    this.validator,
    this.contentPadding,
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

    final field = DropdownButtonFormField<T>(
      initialValue: value,
      items: items,
      onChanged: enabled ? onChanged : null,
      isExpanded: isExpanded,
      validator: validator,
      dropdownColor: isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite,
      style: TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: enabled ? textPrimary : labelColor,
      ),
      decoration: buildAppInputDecoration(
        context,
        hintText: hintText,
        helperText: helperText,
        enabled: enabled,
        contentPadding: contentPadding,
        prefixIcon: prefixIcon != null
            ? Icon(prefixIcon, size: 18, color: prefixIconColor ?? labelColor)
            : null,
        suffixIcon: suffixIcon,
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
