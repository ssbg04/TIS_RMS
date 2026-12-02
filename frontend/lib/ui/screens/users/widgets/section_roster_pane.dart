import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../domain/entities/setup_models.dart';
import '../../../../domain/entities/student_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/student_provider.dart';
import '../../documents/widgets/student_profile_modal.dart';

class SectionRosterPane extends ConsumerStatefulWidget {
  final SectionModel section;
  final String teacherName;
  final VoidCallback onClose;

  const SectionRosterPane({
    super.key,
    required this.section,
    required this.teacherName,
    required this.onClose,
  });

  @override
  ConsumerState<SectionRosterPane> createState() => _SectionRosterPaneState();
}

class _SectionRosterPaneState extends ConsumerState<SectionRosterPane> {
  final TextEditingController _searchCtrl = TextEditingController();

  List<StudentModel> _students = const [];
  int _total = 0;
  bool _isLoading = true;
  String? _error;
  String _searchQuery = '';
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _loadStudents();
  }

  @override
  void didUpdateWidget(covariant SectionRosterPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.section.id != widget.section.id) {
      _searchCtrl.clear();
      _searchQuery = '';
      _loadStudents();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadStudents() async {
    final currentRequest = ++_requestId;
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      final page = await ref.read(studentRepositoryProvider).getStudents(
            gradeLevel: widget.section.gradeLevel.toString(),
            section: widget.section.name,
            schoolYear: widget.section.academicYearRange ?? '',
            limit: 100,
          );
      if (!mounted || currentRequest != _requestId) return;
      setState(() {
        _students = page.students;
        _total = page.total;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || currentRequest != _requestId) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  List<StudentModel> get _filteredStudents {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _students;
    return _students.where((s) {
      return s.listDisplayName.toLowerCase().contains(q) ||
          s.profileDisplayName.toLowerCase().contains(q) ||
          s.lrn.toLowerCase().contains(q);
    }).toList();
  }

  String _initialsFor(StudentModel student) {
    final first =
        student.firstName.trim().isNotEmpty ? student.firstName.trim()[0] : '';
    final last =
        student.lastName.trim().isNotEmpty ? student.lastName.trim()[0] : '';
    final combined = '$first$last'.toUpperCase();
    return combined.isNotEmpty ? combined : '?';
  }

  Color _statusColor(String status, bool isDark) {
    switch (status.toLowerCase()) {
      case 'enrolled':
        return isDark ? AppColors.primaryGreenLight : AppColors.success;
      case 'graduated':
        return AppColors.info;
      case 'transferred':
        return AppColors.warning;
      case 'dropped':
        return AppColors.error;
      default:
        return isDark ? AppColors.darkTextMuted : AppColors.textMuted;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor =
        isDark ? AppColors.darkPageBackground : AppColors.pageBackground;
    final headerColor =
        isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.borderLight;
    final primaryText =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final secondaryText =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;
    final mutedText = isDark ? AppColors.darkTextMuted : AppColors.textMuted;
    final accentGreen =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;

    final filtered = _filteredStudents;
    final countValue = _total > 0 ? _total : _students.length;
    final countLabel =
        countValue == 1 ? '1 Student' : '$countValue Students';

    return Material(
      color: bgColor,
      child: Column(
        children: [
          // ── Header Bar ──────────────────────────────────────────
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
            decoration: BoxDecoration(
              color: headerColor,
              border: Border(
                bottom: BorderSide(color: borderColor, width: 1),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: accentGreen.withValues(alpha: isDark ? 0.16 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.class_rounded,
                    size: 20,
                    color: accentGreen,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Grade ${widget.section.gradeLevel} — ${widget.section.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: primaryText,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.section.academicYearRange ?? 'Active Year'} • Adviser: ${widget.teacherName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: secondaryText,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (!_isLoading && _error == null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color:
                          accentGreen.withValues(alpha: isDark ? 0.16 : 0.10),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color:
                            accentGreen.withValues(alpha: isDark ? 0.35 : 0.25),
                      ),
                    ),
                    child: Text(
                      countLabel,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: accentGreen,
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Refresh roster',
                  icon: Icon(
                    Icons.refresh_rounded,
                    size: 20,
                    color: secondaryText,
                  ),
                  onPressed: _isLoading ? null : _loadStudents,
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  tooltip: 'Close roster',
                  icon: Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: secondaryText,
                  ),
                  onPressed: widget.onClose,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),

          // ── Search Bar ──────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (val) => setState(() => _searchQuery = val),
              style: TextStyle(fontSize: 13.5, color: primaryText),
              decoration: InputDecoration(
                hintText: 'Search student by name or LRN...',
                hintStyle: TextStyle(fontSize: 13.5, color: mutedText),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: 19,
                  color: mutedText,
                ),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear search',
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: mutedText,
                        ),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                isDense: true,
                filled: true,
                fillColor:
                    isDark ? AppColors.darkSurface2 : AppColors.surfaceWhite,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: borderColor),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: borderColor),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: accentGreen, width: 1.4),
                ),
              ),
            ),
          ),

          // ── Student Roster List ─────────────────────────────────
          Expanded(
            child: _buildBody(
              isDark: isDark,
              filtered: filtered,
              borderColor: borderColor,
              primaryText: primaryText,
              secondaryText: secondaryText,
              mutedText: mutedText,
              accentGreen: accentGreen,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody({
    required bool isDark,
    required List<StudentModel> filtered,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
    required Color mutedText,
    required Color accentGreen,
  }) {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(
              strokeWidth: 2.5,
              color: accentGreen,
            ),
            const SizedBox(height: 12),
            Text(
              'Loading section roster...',
              style: TextStyle(fontSize: 13, color: secondaryText),
            ),
          ],
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 40,
                color: AppColors.error,
              ),
              const SizedBox(height: 10),
              Text(
                'Failed to load students',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: primaryText,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: secondaryText),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _loadStudents,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primaryGreen,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_students.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.people_outline_rounded,
                size: 42,
                color: mutedText,
              ),
              const SizedBox(height: 10),
              Text(
                'No students enrolled in this section.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: secondaryText,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (filtered.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.search_off_rounded,
                size: 40,
                color: mutedText,
              ),
              const SizedBox(height: 10),
              Text(
                'No matching students found.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: secondaryText,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final cardColor =
        isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite;
    final hoverColor = isDark ? AppColors.hoverDark : AppColors.hoverLight;

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      itemCount: filtered.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final student = filtered[index];
        final statusColor = _statusColor(student.status, isDark);

        return Material(
          color: cardColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: borderColor, width: 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            hoverColor: hoverColor,
            onTap: () {
              final role = ref.read(authProvider).valueOrNull?.role ?? 'admin';
              showStudentProfileModal(
                context,
                studentId: student.id,
                userRole: role,
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 19,
                    backgroundColor:
                        accentGreen.withValues(alpha: isDark ? 0.18 : 0.12),
                    child: Text(
                      _initialsFor(student),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: accentGreen,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          student.listDisplayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: primaryText,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'LRN: ${student.lrn}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: mutedText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color:
                          statusColor.withValues(alpha: isDark ? 0.18 : 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      student.status,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: statusColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: mutedText,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

Future<void> showSectionRosterDialog(
  BuildContext context, {
  required SectionModel section,
  required String teacherName,
}) {
  final screenH = MediaQuery.of(context).size.height;
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: screenH * 0.85,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SectionRosterPane(
            section: section,
            teacherName: teacherName,
            onClose: () => Navigator.of(ctx).pop(),
          ),
        ),
      ),
    ),
  );
}
