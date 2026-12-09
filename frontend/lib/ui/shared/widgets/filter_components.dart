import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/utils/theme_extension.dart';

class FilterDropdownSection<T> extends StatelessWidget {
  final String label;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;
  final IconData? icon;

  const FilterDropdownSection({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final hairlineColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.10);
    final fieldFill = isDark
        ? const Color(0xFF2C2C2E)
        : const Color(0xFFF2F2F7);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
            color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: AppSizes.p4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: AppSizes.p12),
          decoration: BoxDecoration(
            color: fieldFill,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: hairlineColor, width: 0.5),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: value,
              items: items,
              onChanged: onChanged,
              elevation: 0,
              borderRadius: BorderRadius.circular(12),
              icon: Icon(
                icon ?? Icons.keyboard_arrow_down_rounded,
                size: 19,
                color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
              ),
              isExpanded: true,
              dropdownColor: isDark ? const Color(0xFF2C2C2E) : Colors.white,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class FilterChipGroup<T> extends StatelessWidget {
  final List<T> options;
  final T selectedValue;
  final ValueChanged<T> onSelected;
  final String Function(T option) labelBuilder;

  const FilterChipGroup({
    super.key,
    required this.options,
    required this.selectedValue,
    required this.onSelected,
    required this.labelBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final animDuration =
        disableAnimations ? Duration.zero : const Duration(milliseconds: 150);

    return Wrap(
      spacing: AppSizes.p8,
      runSpacing: AppSizes.p8,
      children: options.map((option) {
        final isSelected = option == selectedValue;
        final bgColor = isSelected
            ? AppColors.primaryGreen.withValues(alpha: isDark ? 0.22 : 0.12)
            : (isDark
                  ? Colors.white.withValues(alpha: 0.06)
                  : Colors.black.withValues(alpha: 0.04));
        final borderColor = isSelected
            ? AppColors.primaryGreen.withValues(alpha: isDark ? 0.45 : 0.32)
            : (isDark
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.black.withValues(alpha: 0.09));
        final textColor = isSelected
            ? (isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen)
            : (isDark ? AppColors.darkTextPrimary : AppColors.textPrimary);

        return Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            onTap: () => onSelected(option),
            borderRadius: BorderRadius.circular(18),
            hoverColor: AppColors.primaryGreen.withValues(alpha: 0.06),
            child: AnimatedContainer(
              duration: animDuration,
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: borderColor, width: 0.5),
              ),
              child: Text(
                labelBuilder(option),
                style: TextStyle(
                  color: textColor,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}
