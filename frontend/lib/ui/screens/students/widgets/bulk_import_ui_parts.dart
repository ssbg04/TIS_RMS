import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';

// ============================================================================
// 1. BULK IMPORT 4-STEP HORIZONTAL STEPPER
// ============================================================================

/// Compact 4-step horizontal progress stepper for `BulkOcrImportDialog`,
/// visually aligned with `AddStudentModal`'s `_LabeledStepper`.
class BulkImportStepper extends StatelessWidget {
  final int currentStep; // 0..3
  final bool isDark;

  const BulkImportStepper({
    super.key,
    required this.currentStep,
    required this.isDark,
  });

  static const List<String> _labels = [
    'Select Files',
    'Processing',
    'Review Results',
    'Confirm Commit',
  ];

  static const List<String> _shortLabels = [
    'Select',
    'Scan',
    'Review',
    'Confirm',
  ];

  @override
  Widget build(BuildContext context) {
    final mutedBorder = isDark ? AppColors.darkBorder : Colors.grey.shade300;
    final mutedText = isDark ? AppColors.darkTextMuted : Colors.grey.shade500;
    final activeGreen =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite,
        border: Border(
          bottom: BorderSide(
            color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
            width: 1,
          ),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 540;

          if (isNarrow) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: List.generate(_shortLabels.length * 2 - 1, (index) {
                if (index.isOdd) {
                  final lineStepIndex = index ~/ 2;
                  final isDone = currentStep > lineStepIndex;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        height: 2,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: isDone ? AppColors.primaryGreen : mutedBorder,
                          borderRadius: BorderRadius.circular(1),
                        ),
                      ),
                    ),
                  );
                }

                final stepIdx = index ~/ 2;
                final isCompleted = currentStep > stepIdx;
                final isActive = currentStep == stepIdx;

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: (isCompleted || isActive)
                            ? AppColors.primaryGreen
                            : Colors.transparent,
                        border: Border.all(
                          color: (isCompleted || isActive)
                              ? AppColors.primaryGreen
                              : mutedBorder,
                          width: 1.5,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: isCompleted
                          ? const Icon(
                              Icons.check_rounded,
                              size: 13,
                              color: Colors.white,
                            )
                          : Text(
                              '${stepIdx + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: isActive ? Colors.white : mutedText,
                              ),
                            ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _shortLabels[stepIdx],
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: isActive
                            ? FontWeight.w700
                            : (isCompleted ? FontWeight.w600 : FontWeight.w500),
                        color: (isActive || isCompleted)
                            ? activeGreen
                            : mutedText,
                      ),
                    ),
                  ],
                );
              }),
            );
          }

          return Row(
            children: List.generate(_labels.length * 2 - 1, (index) {
              if (index.isOdd) {
                final lineStepIndex = index ~/ 2;
                final isDone = currentStep > lineStepIndex;
                final connector = AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  height: 2,
                  margin: EdgeInsets.symmetric(horizontal: isNarrow ? 4 : 6),
                  decoration: BoxDecoration(
                    color: isDone ? AppColors.primaryGreen : mutedBorder,
                    borderRadius: BorderRadius.circular(1),
                  ),
                );
                if (isNarrow) {
                  return SizedBox(width: 18, child: connector);
                }
                return Expanded(child: connector);
              }

              final stepIdx = index ~/ 2;
              final isCompleted = currentStep > stepIdx;
              final isActive = currentStep == stepIdx;

              final badge = AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (isCompleted || isActive)
                      ? AppColors.primaryGreen
                      : Colors.transparent,
                  border: Border.all(
                    color: (isCompleted || isActive)
                        ? AppColors.primaryGreen
                        : mutedBorder,
                    width: 1.5,
                  ),
                ),
                alignment: Alignment.center,
                child: isCompleted
                    ? const Icon(
                        Icons.check_rounded,
                        size: 13,
                        color: Colors.white,
                      )
                    : Text(
                        '${stepIdx + 1}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: isActive ? Colors.white : mutedText,
                        ),
                      ),
              );

              final label = Text(
                _labels[stepIdx],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: isNarrow ? 11 : 11.5,
                  fontWeight: isActive
                      ? FontWeight.w700
                      : (isCompleted ? FontWeight.w600 : FontWeight.w500),
                  color: isActive
                      ? activeGreen
                      : (isCompleted ? activeGreen : mutedText),
                ),
              );

              if (isNarrow) {
                return Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      badge,
                      const SizedBox(width: 5),
                      Flexible(child: label),
                    ],
                  ),
                );
              }

              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  badge,
                  const SizedBox(width: 6),
                  label,
                ],
              );
            }),
          );
        },
      ),
    );
  }
}

// ============================================================================
// 2. DOCUMENT TYPE PROMPT DIALOG (SF9 / SF10)
// ============================================================================

/// Result returned by [showBulkDocTypePromptDialog].
class BulkDocTypePromptResult {
  final String? docType; // 'SF9' | 'SF10' | null
  final bool applyToAll;
  final bool skipped;

  const BulkDocTypePromptResult({
    this.docType,
    this.applyToAll = false,
    this.skipped = false,
  });
}

/// Prompts the user to classify an auto-detection-unknown document as SF9 or
/// SF10, with optional batch-apply for remaining unknown files or skipping.
Future<BulkDocTypePromptResult?> showBulkDocTypePromptDialog(
  BuildContext context, {
  required String fileName,
  int remainingUnknownCount = 0,
}) {
  return showDialog<BulkDocTypePromptResult>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _BulkDocTypePromptDialog(
      fileName: fileName,
      remainingUnknownCount: remainingUnknownCount,
    ),
  );
}

class _BulkDocTypePromptDialog extends StatefulWidget {
  final String fileName;
  final int remainingUnknownCount;

  const _BulkDocTypePromptDialog({
    required this.fileName,
    required this.remainingUnknownCount,
  });

  @override
  State<_BulkDocTypePromptDialog> createState() =>
      _BulkDocTypePromptDialogState();
}

class _BulkDocTypePromptDialogState extends State<_BulkDocTypePromptDialog> {
  bool _applyToAll = false;

  void _selectDocType(String docType) {
    Navigator.of(context).pop(
      BulkDocTypePromptResult(
        docType: docType,
        applyToAll: _applyToAll,
      ),
    );
  }

  void _skip() {
    Navigator.of(context).pop(
      const BulkDocTypePromptResult(skipped: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite;
    final surface2 = isDark ? AppColors.darkSurface2 : const Color(0xFFF3F5F4);
    final border = isDark ? AppColors.darkBorder : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;
    final textMuted = isDark ? AppColors.darkTextMuted : AppColors.textMuted;
    final accentGreen =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;

    final applyLabel = widget.remainingUnknownCount > 0
        ? 'Apply to all remaining unknown files (${widget.remainingUnknownCount} remaining)'
        : 'Apply to all remaining unknown files';

    return Dialog(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: border.withValues(alpha: isDark ? 0.8 : 0.6)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header icon + title
              Center(
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.primaryGreen
                        .withValues(alpha: isDark ? 0.22 : 0.12),
                  ),
                  child: Icon(
                    Icons.description_outlined,
                    size: 24,
                    color: accentGreen,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Select Document Type',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Could not auto-detect the document form for this file.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: textSecondary,
                ),
              ),
              const SizedBox(height: 12),

              // Filename pill
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: surface2,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: border.withValues(alpha: isDark ? 0.7 : 0.8),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.insert_drive_file_outlined,
                      size: 16,
                      color: textMuted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.fileName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Spacious choice cards
              _DocTypeChoiceCard(
                icon: Icons.assignment_outlined,
                title: 'SF9 — Report Card',
                subtitle: 'Student Report Card (Form 138)',
                isDark: isDark,
                onTap: () => _selectDocType('SF9'),
              ),
              const SizedBox(height: 10),
              _DocTypeChoiceCard(
                icon: Icons.folder_shared_outlined,
                title: 'SF10 — Permanent Record',
                subtitle: "Learner's Permanent Academic Record (Form 137)",
                isDark: isDark,
                onTap: () => _selectDocType('SF10'),
              ),
              const SizedBox(height: 12),

              // Apply-to-all checkbox
              InkWell(
                onTap: () => setState(() => _applyToAll = !_applyToAll),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: Checkbox(
                          value: _applyToAll,
                          onChanged: (v) =>
                              setState(() => _applyToAll = v ?? false),
                          activeColor: AppColors.primaryGreen,
                          checkColor: Colors.white,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                          side: BorderSide(
                            color: isDark
                                ? AppColors.darkBorder
                                : Colors.grey.shade400,
                            width: 1.5,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          applyLabel,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // Bottom subtle skip row
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _skip,
                    style: TextButton.styleFrom(
                      foregroundColor: textMuted,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text(
                      'Skip this file',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DocTypeChoiceCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool isDark;
  final VoidCallback onTap;

  const _DocTypeChoiceCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? AppColors.darkSurface2 : const Color(0xFFF9FBF9);
    final borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.primaryGreen.withValues(alpha: 0.28);
    final accentGreen =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;
    final titleColor =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final subtitleColor =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        hoverColor: AppColors.primaryGreen
            .withValues(alpha: isDark ? 0.14 : 0.06),
        splashColor: AppColors.primaryGreen
            .withValues(alpha: isDark ? 0.22 : 0.12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor, width: 1.2),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.primaryGreen
                      .withValues(alpha: isDark ? 0.22 : 0.11),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 21, color: accentGreen),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: subtitleColor,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: accentGreen,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 3. COLLAPSIBLE CSV FORMAT GUIDE CARD
// ============================================================================

/// Collapsible CSV format guide card for `BulkOcrImportDialog`.
/// Starts collapsed as a slim single-row header with quick actions.
class BulkCollapsibleCsvGuide extends StatefulWidget {
  final bool isDark;
  final VoidCallback onFillExample;
  final VoidCallback onCopyTemplate;
  final String sampleCsv;

  const BulkCollapsibleCsvGuide({
    super.key,
    required this.isDark,
    required this.onFillExample,
    required this.onCopyTemplate,
    required this.sampleCsv,
  });

  @override
  State<BulkCollapsibleCsvGuide> createState() =>
      _BulkCollapsibleCsvGuideState();
}

class _BulkCollapsibleCsvGuideState extends State<BulkCollapsibleCsvGuide> {
  bool _expanded = false;

  static const List<({String title, String subtitle, bool required})>
      _columns = [
    (title: '1. LRN', subtitle: '12 Digits (Req.)', required: true),
    (title: '2. First Name', subtitle: 'Required', required: true),
    (title: '3. Middle Name', subtitle: 'Optional', required: false),
    (title: '4. Last Name', subtitle: 'Required', required: true),
    (title: '5. Extension', subtitle: 'Jr, Sr, III (Opt.)', required: false),
    (title: '6. Sex', subtitle: 'Male / Female (Req.)', required: true),
    (title: '7. Birth Date', subtitle: 'YYYY-MM-DD (Opt.)', required: false),
    (title: '8. 4Ps', subtitle: 'Yes / No (Opt.)', required: false),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final cardBg = isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite;
    final border = isDark ? AppColors.darkBorder : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final accentGreen =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Slim 1-line header bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = constraints.maxWidth < 520;

                final leftHeader = InkWell(
                  onTap: () => setState(() => _expanded = !_expanded),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Icon(
                          Icons.table_chart_outlined,
                          size: 18,
                          color: accentGreen,
                        ),
                        Text(
                          'CSV Format (8 columns)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.primaryGreen
                                .withValues(alpha: isDark ? 0.18 : 0.08),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _expanded ? 'Hide Format ▴' : 'Show Format ▾',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: accentGreen,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );

                final actionButtons = Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: widget.onFillExample,
                      icon: const Icon(Icons.flash_on_rounded, size: 15),
                      label: const Text(
                        'Fill Example',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: accentGreen,
                        side: BorderSide(
                          color: accentGreen.withValues(alpha: 0.5),
                        ),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: widget.onCopyTemplate,
                      icon: const Icon(Icons.copy_rounded, size: 15),
                      label: const Text(
                        'Copy Template',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primaryGreen,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ],
                );

                if (isNarrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      leftHeader,
                      const SizedBox(height: 8),
                      actionButtons,
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: leftHeader),
                    const SizedBox(width: 12),
                    actionButtons,
                  ],
                );
              },
            ),
          ),

          // Expandable column badges + sample CSV box
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 200),
            crossFadeState: _expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: const SizedBox.shrink(),
            secondChild: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Divider(height: 1, thickness: 1, color: border),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _columns
                            .map(
                              (col) => _buildColumnBadge(
                                col.title,
                                col.subtitle,
                                col.required,
                                isDark,
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.darkSurface2
                              : const Color(0xFFF8F9FA),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isDark
                                ? AppColors.darkBorder
                                : Colors.grey.shade300,
                          ),
                        ),
                        child: SelectableText(
                          widget.sampleCsv,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            height: 1.5,
                            color: isDark
                                ? AppColors.primaryGreenLight
                                : const Color(0xFF2E7D32),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildColumnBadge(
    String title,
    String subtitle,
    bool isRequired,
    bool isDark,
  ) {
    final badgeColor = isRequired
        ? (isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen)
        : (isDark ? AppColors.darkTextMuted : Colors.blueGrey);
    final fillBase = isRequired ? AppColors.primaryGreen : Colors.blueGrey;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: fillBase.withValues(alpha: isDark ? 0.18 : 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: fillBase.withValues(alpha: isDark ? 0.4 : 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
              color:
                  isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
            ),
          ),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 10,
              fontWeight: isRequired ? FontWeight.w600 : FontWeight.normal,
              color: badgeColor,
            ),
          ),
        ],
      ),
    );
  }
}
