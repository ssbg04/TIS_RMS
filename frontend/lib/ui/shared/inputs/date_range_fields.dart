import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';

/// Two separate standard date picker fields (`From Date` and `To Date`)
/// displayed side-by-side in a [Row], wrapping vertically on very narrow widths.
///
/// Opens Flutter's standard [showDatePicker] themed with [AppColors.primaryGreen]
/// and automatically keeps `fromDate <= toDate` valid.
class DateRangeFields extends StatelessWidget {
  final DateTime? fromDate;
  final DateTime? toDate;
  final ValueChanged<DateTime?> onFromDateChanged;
  final ValueChanged<DateTime?> onToDateChanged;
  final DateTime? firstDate;
  final DateTime? lastDate;

  const DateRangeFields({
    super.key,
    required this.fromDate,
    required this.toDate,
    required this.onFromDateChanged,
    required this.onToDateChanged,
    this.firstDate,
    this.lastDate,
  });

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  static String _formatDate(DateTime d) =>
      '${_months[d.month - 1]} ${d.day}, ${d.year}';

  static DateTime _clampDate(DateTime value, DateTime min, DateTime max) {
    if (value.isBefore(min)) return min;
    if (value.isAfter(max)) return max;
    return value;
  }

  Future<DateTime?> _openDatePicker(
    BuildContext context, {
    required DateTime initialDate,
    required DateTime firstDate,
    required DateTime lastDate,
    required String helpText,
  }) {
    return showDatePicker(
      context: context,
      initialDate: _clampDate(initialDate, firstDate, lastDate),
      firstDate: firstDate,
      lastDate: lastDate,
      helpText: helpText,
      builder: (context, child) {
        final baseTheme = Theme.of(context);
        final isDark = baseTheme.brightness == Brightness.dark;
        return Theme(
          data: baseTheme.copyWith(
            colorScheme: isDark
                ? baseTheme.colorScheme.copyWith(
                    primary: AppColors.primaryGreen,
                    onPrimary: Colors.white,
                    surface: AppColors.darkSurfaceCard,
                    onSurface: AppColors.darkTextPrimary,
                  )
                : baseTheme.colorScheme.copyWith(
                    primary: AppColors.primaryGreen,
                    onPrimary: Colors.white,
                    surface: Colors.white,
                    onSurface: AppColors.textPrimary,
                  ),
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primaryGreen,
              ),
            ),
          ),
          child: child!,
        );
      },
    );
  }

  Future<void> _pickFromDate(BuildContext context) async {
    final now = _dateOnly(DateTime.now());
    final effectiveFirst = _dateOnly(firstDate ?? DateTime(2020));
    final effectiveLast = _dateOnly(lastDate ?? now);

    final picked = await _openDatePicker(
      context,
      initialDate: fromDate != null
          ? _dateOnly(fromDate!)
          : (toDate != null ? _dateOnly(toDate!) : effectiveLast),
      firstDate: effectiveFirst,
      lastDate: effectiveLast,
      helpText: 'SELECT FROM DATE',
    );
    if (picked == null) return;

    final normalized = _dateOnly(picked);
    onFromDateChanged(normalized);
    if (toDate != null && normalized.isAfter(_dateOnly(toDate!))) {
      onToDateChanged(normalized);
    }
  }

  Future<void> _pickToDate(BuildContext context) async {
    final now = _dateOnly(DateTime.now());
    final effectiveFirst = _dateOnly(firstDate ?? DateTime(2020));
    final effectiveLast = _dateOnly(lastDate ?? now);

    final minTo = fromDate != null
        ? _clampDate(_dateOnly(fromDate!), effectiveFirst, effectiveLast)
        : effectiveFirst;

    final picked = await _openDatePicker(
      context,
      initialDate: toDate != null
          ? _dateOnly(toDate!)
          : (fromDate != null ? _dateOnly(fromDate!) : effectiveLast),
      firstDate: minTo,
      lastDate: effectiveLast,
      helpText: 'SELECT TO DATE',
    );
    if (picked == null) return;

    final normalized = _dateOnly(picked);
    onToDateChanged(normalized);
    if (fromDate != null && normalized.isBefore(_dateOnly(fromDate!))) {
      onFromDateChanged(normalized);
    }
  }

  Widget _buildPickerField(
    BuildContext context, {
    required String label,
    required String placeholder,
    required DateTime? value,
    required VoidCallback onTap,
    required VoidCallback onClear,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasValue = value != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: isDark
                ? AppColors.darkTextSecondary
                : AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 5),
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                color: hasValue
                    ? AppColors.primaryGreen.withValues(
                        alpha: isDark ? 0.12 : 0.06,
                      )
                    : (isDark ? AppColors.darkSurface2 : Colors.grey.shade50),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: hasValue
                      ? AppColors.primaryGreen
                      : (isDark ? AppColors.darkBorder : Colors.grey.shade300),
                  width: hasValue ? 1.25 : 1,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.calendar_today_rounded,
                    size: 15,
                    color: hasValue
                        ? AppColors.primaryGreen
                        : (isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.textSecondary),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      hasValue ? _formatDate(value) : placeholder,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight:
                            hasValue ? FontWeight.w600 : FontWeight.normal,
                        color: hasValue
                            ? (isDark
                                ? AppColors.darkTextPrimary
                                : AppColors.textPrimary)
                            : (isDark
                                ? AppColors.darkTextSecondary
                                : AppColors.textSecondary),
                      ),
                    ),
                  ),
                  if (hasValue) ...[
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Clear $label',
                      child: InkWell(
                        onTap: onClear,
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Icon(
                            Icons.close_rounded,
                            size: 15,
                            color: isDark
                                ? AppColors.darkTextSecondary
                                : Colors.grey.shade600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final fromField = _buildPickerField(
      context,
      label: 'From',
      placeholder: 'From Date',
      value: fromDate,
      onTap: () => _pickFromDate(context),
      onClear: () => onFromDateChanged(null),
    );

    final toField = _buildPickerField(
      context,
      label: 'To',
      placeholder: 'To Date',
      value: toDate,
      onTap: () => _pickToDate(context),
      onClear: () => onToDateChanged(null),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 290) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              fromField,
              const SizedBox(height: 10),
              toField,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: fromField),
            const SizedBox(width: 10),
            Expanded(child: toField),
          ],
        );
      },
    );
  }
}
