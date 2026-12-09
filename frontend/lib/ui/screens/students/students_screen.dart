import 'dart:async';
import 'dart:io';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_sizes.dart';
import '../../../core/services/haptic_service.dart';
import '../../../domain/entities/student_model.dart';
import '../../../domain/entities/setup_models.dart';
import '../../shared/buttons/primary_button.dart';
import '../../providers/student_provider.dart';
import '../documents/widgets/student_profile_modal.dart';
import 'widgets/add_student_modal.dart';
import 'widgets/edit_student_modal.dart';
import 'widgets/bulk_ocr_import_dialog.dart';
import 'widgets/student_filter_dialog.dart';
import 'widgets/student_bulk_actions.dart';
import 'widgets/edit_enrollment_modal.dart';
import '../../providers/auth_provider.dart';
import '../../providers/setup_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/document_provider.dart';
import '../../providers/archives_provider.dart';
import '../settings/teacher_management_screen.dart';

import '../../shared/dialogs/error_dialog.dart';
import '../../shared/dialogs/success_dialog.dart';
import '../../shared/widgets/app_pagination.dart';
import '../../shared/widgets/app_error_state.dart';
import '../../shared/widgets/app_empty_state.dart';
import '../../shared/widgets/app_skeleton_loader.dart';
import '../../shared/widgets/adaptive_side_sheet.dart';
import '../../shared/widgets/app_guided_tour.dart';
import '../../shared/inputs/app_text_field.dart';

class StudentsScreen extends ConsumerStatefulWidget {
  final String userRole;
  const StudentsScreen({super.key, this.userRole = 'teacher'});

  @override
  ConsumerState<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends ConsumerState<StudentsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _horizontalScrollController = ScrollController();
  final FocusNode _searchFocusNode = FocusNode();
  final FocusNode _shortcutFocusNode = FocusNode();
  Timer? _debounce;

  final List<int> _selectedStudentIds = [];
  bool _showMultiSelect = false;
  bool _isDragOver = false;
  Timer? _dragResetTimer;
  ProviderSubscription<String>? _tabListener;

  /// Whether the screen is showing enrolled-only (current year) or all students.
  StudentViewTab _viewTab = StudentViewTab.enrolled;
  bool _isSwitchingTabs = false;

  final ScrollController _scrollController = ScrollController();
  int _lastTotalPages = 1;

  // Interactive mini-tour targets
  final GlobalKey _tourFiltersKey = GlobalKey();
  final GlobalKey _tourAddStudentKey = GlobalKey();
  final GlobalKey _tourBulkImportKey = GlobalKey();
  final GlobalKey _tourGraduationKey = GlobalKey();
  final GlobalKey _tourListKey = GlobalKey();

  void _updateSelection(void Function() updateFn) {
    setState(updateFn);
    ref.read(studentSelectedIdsProvider.notifier).state =
        List.from(_selectedStudentIds);
  }

  @override
  void initState() {
    super.initState();

    _showMultiSelect = ref.read(studentMultiSelectProvider);
    _selectedStudentIds.addAll(ref.read(studentSelectedIdsProvider));

    _searchController.addListener(_onSearchChanged);
    _searchFocusNode.addListener(_onSearchFocusChanged);
    HardwareKeyboard.instance.addHandler(_handleGlobalShortcut);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final currentTab = ref.read(studentViewTabProvider);
      if (_viewTab != currentTab) {
        setState(() => _viewTab = currentTab);
      }
      final currentSearch = (currentTab == StudentViewTab.enrolled)
          ? ref.read(studentEnrolledSearchProvider)
          : ref.read(studentAllSearchProvider);

      _isSwitchingTabs = true;
      try {
        if (currentSearch.isNotEmpty) {
          _searchController.text = currentSearch;
        }
      } finally {
        _isSwitchingTabs = false;
      }

      _applyViewTab(currentTab, clearSearch: currentSearch.isEmpty);

      if (ref.read(activeTabProvider) == 'Students') {
        _shortcutFocusNode.requestFocus();
      }
      _tabListener = ref.listenManual<String>(activeTabProvider, (
        previous,
        next,
      ) {
        if (!mounted) return;
        if (next != 'Students') {
          if (_showMultiSelect || _selectedStudentIds.isNotEmpty) {
            _updateSelection(() {
              _showMultiSelect = false;
              _selectedStudentIds.clear();
            });
            ref.read(studentMultiSelectProvider.notifier).state = false;
          }
        } else {
          Future.delayed(const Duration(milliseconds: 120), () {
            if (mounted) {
              _shortcutFocusNode.requestFocus();
            }
          });
          // Invalidate setup providers so dropdowns and filters always have fresh data
          ref.invalidate(academicYearsListProvider);
          ref.invalidate(gradeLevelsListProvider);
          ref.invalidate(sectionsListProvider);

          final targetTab = ref.read(studentViewTabProvider);
          if (mounted && _viewTab != targetTab) {
            setState(() => _viewTab = targetTab);
          }
          final targetSearch = (targetTab == StudentViewTab.enrolled)
              ? ref.read(studentEnrolledSearchProvider)
              : ref.read(studentAllSearchProvider);

          _isSwitchingTabs = true;
          try {
            if (_searchController.text != targetSearch) {
              _searchController.text = targetSearch;
              if (mounted) setState(() {});
            }
          } finally {
            _isSwitchingTabs = false;
          }

          _applyViewTab(targetTab, clearSearch: targetSearch.isEmpty);
          _maybeAutoStartTour();
        }
      });
      ref.read(tabBackRegistryProvider).register('Students', _handleTabBack);
      _maybeAutoStartTour();
    });
  }

  void _maybeAutoStartTour() {
    Future.delayed(const Duration(milliseconds: 800), () async {
      if (!mounted ||
          GuidedTourService.isRunning ||
          ref.read(activeTabProvider) != 'Students') {
        return;
      }
      final user = ref.read(authProvider).valueOrNull;
      if (user == null) return;
      final shouldStart = await GuidedTourService.shouldAutoStart(
        user.id,
        scope: 'students',
      );
      if (!mounted ||
          GuidedTourService.isRunning ||
          ref.read(activeTabProvider) != 'Students' ||
          !shouldStart) {
        return;
      }
      _startStudentsTour(markUserId: user.id);
    });
  }

  void _startStudentsTour({int? markUserId}) {
    if (!mounted) return;
    final hasStandaloneBulk = _tourBulkImportKey.currentContext != null;
    final isAdmin = widget.userRole == 'admin';

    GuidedTourService.start(
      context,
      steps: [
        TourStep(
          id: 'students_filters',
          title: 'School Year & Search',
          description:
              'Filter students by School Year, Grade, Section, or search by 12-digit LRN / name.',
          icon: Icons.filter_list_rounded,
          targetKey: _tourFiltersKey,
        ),
        TourStep(
          id: 'students_add',
          title: 'Add Student, OCR & Bulk Import',
          description:
              'Open Add Student to add manually, scan an SF9/SF10 with OCR, or launch Bulk Import (CSV & multi-file OCR).',
          icon: Icons.person_add_rounded,
          targetKey: _tourAddStudentKey,
        ),
        if (hasStandaloneBulk)
          TourStep(
            id: 'students_bulk_import',
            title: 'Bulk Import',
            description:
                'Enroll an entire class at once using CSV or multi-file OCR scanning.',
            icon: Icons.group_add_outlined,
            targetKey: _tourBulkImportKey,
          )
        else if (isAdmin)
          TourStep(
            id: 'students_graduation',
            title: 'Graduation & Archiving',
            description:
                'Promote or graduate Grade 10 & Grade 12 classes and archive completed student records.',
            icon: Icons.school_outlined,
            targetKey: _tourGraduationKey,
          ),
        TourStep(
          id: 'students_list',
          title: 'Student Profiles & Checklists',
          description:
              'Click any student row to view their Profile, document requirements checklist, and enrollment history.',
          icon: Icons.badge_outlined,
          targetKey: _tourListKey,
          highlightPadding: const EdgeInsets.all(2),
        ),
      ],
      onComplete: () {
        if (markUserId != null) {
          GuidedTourService.markCompleted(markUserId, scope: 'students');
        }
      },
    );
  }

  bool _handleTabBack() {
    if (!mounted) return false;
    if (_searchFocusNode.hasFocus) {
      _searchFocusNode.unfocus();
      return true;
    }
    if (_showMultiSelect || _selectedStudentIds.isNotEmpty) {
      _updateSelection(() {
        _showMultiSelect = false;
        _selectedStudentIds.clear();
      });
      ref.read(studentMultiSelectProvider.notifier).state = false;
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    try {
      ref.read(tabBackRegistryProvider).unregister('Students');
    } catch (_) {}
    _scrollController.dispose();
    _dragResetTimer?.cancel();
    _tabListener?.close();
    _debounce?.cancel();
    HardwareKeyboard.instance.removeHandler(_handleGlobalShortcut);
    _searchController.removeListener(_onSearchChanged);
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    _shortcutFocusNode.dispose();
    _horizontalScrollController.dispose();
    ref.read(studentQueryProvider.notifier).reset();
    super.dispose();
  }

  bool _handleGlobalShortcut(KeyEvent event) {
    if (!mounted) return false;
    if (event is! KeyDownEvent) return false;
    if (ref.read(activeTabProvider) != 'Students') return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;

    if (HardwareKeyboard.instance.isControlPressed) {
      if (event.logicalKey == LogicalKeyboardKey.keyF) {
        _searchFocusNode.requestFocus();
        return true;
      }
      if (event.logicalKey == LogicalKeyboardKey.keyN) {
        _openModal();
        return true;
      }
    }
    return false;
  }

  void _onSearchChanged() {
    if (_isSwitchingTabs) return;
    _debounce?.cancel();
    final text = _searchController.text;
    if (_viewTab == StudentViewTab.enrolled) {
      ref.read(studentEnrolledSearchProvider.notifier).state = text;
    } else {
      ref.read(studentAllSearchProvider.notifier).state = text;
    }
    _debounce = Timer(const Duration(milliseconds: 400), () {
      ref.read(studentQueryProvider.notifier).setSearch(text);
    });
  }

  // ----------------------------------------------------------------
  // VIEW TAB: Enrolled (current year) vs All Students
  // ----------------------------------------------------------------
  Future<void> _applyViewTab(StudentViewTab tab, {bool clearSearch = true}) async {
    if (!mounted) return;
    _isSwitchingTabs = true;
    try {
      setState(() => _viewTab = tab);
      ref.read(studentViewTabProvider.notifier).state = tab;

      if (clearSearch) {
        if (_searchController.text.isNotEmpty) {
          _searchController.clear();
        }
        ref.read(studentEnrolledSearchProvider.notifier).state = '';
        ref.read(studentAllSearchProvider.notifier).state = '';
        ref.read(studentQueryProvider.notifier).setSearch('');
      }

      if (tab == StudentViewTab.enrolled) {
        List<AcademicYearModel> years = ref.read(academicYearsListProvider).asData?.value ?? [];
        if (years.isEmpty) {
          try {
            years = await ref.read(academicYearsListProvider.future);
          } catch (_) {}
        }
        if (!mounted) return;
        final active = years.firstWhere(
          (y) => y.status.toLowerCase() == 'active',
          orElse: () => years.isNotEmpty ? years.first : AcademicYearModel(id: 0, yearRange: '', status: ''),
        );

        ref.read(studentQueryProvider.notifier).setFilters(
          status: '',
          schoolYear: active.yearRange.isNotEmpty ? active.yearRange : '',
          gradeLevel: '',
          section: '',
        );
      } else {
        ref.read(studentQueryProvider.notifier).setFilters(
          status: '',
          schoolYear: '',
          gradeLevel: '',
          section: '',
        );
      }
    } finally {
      _isSwitchingTabs = false;
    }
  }

  void _onSearchSubmitted(String query) {
    _debounce?.cancel();
    if (_viewTab == StudentViewTab.enrolled) {
      ref.read(studentEnrolledSearchProvider.notifier).state = query;
    } else {
      ref.read(studentAllSearchProvider.notifier).state = query;
    }
    ref.read(studentQueryProvider.notifier).setSearch(query);
  }

  void _onSearchFocusChanged() {
    if (mounted) setState(() {});
  }

  // ----------------------------------------------------------------
  // SHOW ADD / EDIT MODAL
  // ----------------------------------------------------------------
  Future<bool?> _openModal({StudentModel? student, int initialTabIndex = 0}) async {
    final isWindows = defaultTargetPlatform == TargetPlatform.windows;
    final bool? result;
    if (isWindows) {
      final size = MediaQuery.of(context).size;
      final dialogWidth = (size.width * 0.85).clamp(600.0, 840.0);
      final dialogHeight = (size.height * 0.88).clamp(550.0, 880.0);

      result = await showAdaptiveSideSheet<bool>(
        context: context,
        width: 480,
        isDismissible: false,
        fallbackAsDialog: true,
        barrierColor: Colors.black.withValues(alpha: 0.45),
        builder: (ctx) {
          final modal = student == null
              ? const AddStudentModal(isDialog: true)
              : EditStudentModal(
                  student: student,
                  isDialog: true,
                  initialTabIndex: initialTabIndex,
                  userRole: widget.userRole,
                );
          if (isInsideAdaptiveSideSheet(ctx)) {
            return modal;
          }
          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: SizedBox(
              width: dialogWidth,
              height: dialogHeight,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: modal,
              ),
            ),
          );
        },
      );
    } else {
      result = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => student == null
              ? const AddStudentModal()
              : EditStudentModal(
                  student: student,
                  initialTabIndex: initialTabIndex,
                  userRole: widget.userRole,
                ),
        ),
      );
    }
    // For add: show success dialog here on students screen.
    // For edit: success dialog is shown inside EditStudentModal before popping,
    //           so we just return the result and let _viewProfile re-open the profile.
    if (result == true && mounted && student == null) {
      await showSuccessDialog(
        context,
        message: 'Student added successfully!',
      );
    }
    return result;
  }

  // ----------------------------------------------------------------
  // SHOW BULK OCR IMPORT DIALOG
  // ----------------------------------------------------------------
  Future<void> _openBulkOcrImport({List<File>? preloadedFiles}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BulkOcrImportDialog(preloadedFiles: preloadedFiles),
      ),
    );
  }

  void _showAddStudentOptionsBottomSheet(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showAdaptiveSideSheet(
      context: context,
      width: 420,
      builder: (ctx) {
        final isSideSheet = isInsideAdaptiveSideSheet(ctx);
        final header = Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Add Student Record',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Select how you would like to register students into the system:',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (isSideSheet)
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(ctx).pop(),
                color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
              ),
          ],
        );

        final optionsList = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primaryGreen.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.person_add_rounded, color: AppColors.primaryGreen),
              ),
              title: const Text('Add Single Student',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              subtitle: const Text('Fill out step-by-step form or scan single document'),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              tileColor: isDark ? AppColors.darkSurface2 : const Color(0xFFF8F9FA),
              onTap: () {
                Navigator.of(ctx).pop();
                _openModal();
              },
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.darkGreen.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.group_add_outlined, color: AppColors.darkGreen),
              ),
              title: const Text('Bulk Student Import',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              subtitle: const Text('Import multiple students via CSV paste or file upload'),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              tileColor: isDark ? AppColors.darkSurface2 : const Color(0xFFF8F9FA),
              onTap: () {
                Navigator.of(ctx).pop();
                _openBulkOcrImport();
              },
            ),
          ],
        );

        if (isSideSheet) {
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                header,
                const SizedBox(height: 20),
                Expanded(
                  child: SingleChildScrollView(
                    child: optionsList,
                  ),
                ),
              ],
            ),
          );
        }

        return Container(
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurfaceCard : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: isDark ? Colors.grey.shade700 : Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  header,
                  const SizedBox(height: 20),
                  optionsList,
                  const SizedBox(height: 10),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ── DRAG AND DROP WRAPPER (Windows only) ──────────────────────────────────
  Widget _buildDragDropWrapper(BuildContext context, {required Widget child}) {
    final isWindows = defaultTargetPlatform == TargetPlatform.windows;
    if (!isWindows) return child;

    // Reset drag overlay if screen is no longer current active route or active tab
    final isActiveTab = ref.read(activeTabProvider) == 'Students';
    if (_isDragOver && (!isActiveTab || ModalRoute.of(context)?.isCurrent != true)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isDragOver) {
          setState(() => _isDragOver = false);
        }
      });
    }

    return DropTarget(
      onDragEntered: (details) {
        _dragResetTimer?.cancel();
        if (ref.read(activeTabProvider) != 'Students') return;
        if (ModalRoute.of(context)?.isCurrent == true) {
          setState(() => _isDragOver = true);
        }
        // Safety auto-reset timer in case Windows OS swallows dragExit event
        _dragResetTimer = Timer(const Duration(seconds: 3), () {
          if (mounted && _isDragOver) {
            setState(() => _isDragOver = false);
          }
        });
      },
      onDragExited: (details) {
        _dragResetTimer?.cancel();
        if (mounted) {
          setState(() => _isDragOver = false);
        }
      },
      onDragDone: (details) {
        _dragResetTimer?.cancel();
        if (mounted) {
          setState(() => _isDragOver = false);
        }
        if (ref.read(activeTabProvider) != 'Students') return;
        if (ModalRoute.of(context)?.isCurrent != true) return;
        final validFiles = details.files.where((xfile) {
          final ext = xfile.path.toLowerCase();
          return ext.endsWith('.pdf') ||
              ext.endsWith('.jpg') ||
              ext.endsWith('.jpeg') ||
              ext.endsWith('.png') ||
              ext.endsWith('.xlsx') ||
              ext.endsWith('.xls') ||
              ext.endsWith('.csv');
        }).map((x) => File(x.path)).toList();

        if (validFiles.isNotEmpty) {
          _openBulkOcrImport(preloadedFiles: validFiles);
        }
      },
      child: Stack(
        children: [
          child,
          if (_isDragOver)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  decoration: BoxDecoration(
                    color: AppColors.primaryGreen.withValues(alpha: 0.08),
                    border: Border.all(
                      color: AppColors.primaryGreen,
                      width: 2.5,
                      strokeAlign: BorderSide.strokeAlignInside,
                    ),
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.cloud_upload_outlined,
                          size: 64,
                          color: AppColors.primaryGreen.withValues(alpha: 0.8),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Drop files to import students',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primaryGreen.withValues(alpha: 0.9),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'PDF, JPG, PNG, XLSX supported',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.primaryGreen.withValues(alpha: 0.6),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------------
  // RIGHT-CLICK CONTEXT MENU (Windows) & LONG-PRESS (Android)
  // ----------------------------------------------------------------
  Future<void> _showStudentContextMenu(
    BuildContext ctx,
    Offset globalPosition,
    StudentModel student,
  ) async {
    final RenderBox? overlay =
        Overlay.maybeOf(ctx)?.context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final RelativeRect position = RelativeRect.fromRect(
      Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
      Offset.zero & overlay.size,
    );

    final isEnrolled = student.status == 'Enrolled';

    final choice = await showMenu<String>(
      context: ctx,
      position: position,
      items: [
        const PopupMenuItem<String>(
          value: 'view',
          child: Row(
            children: [
              Icon(Icons.visibility_outlined, size: 18, color: AppColors.primaryGreen),
              SizedBox(width: 10),
              Text('View Profile'),
            ],
          ),
        ),
        const PopupMenuItem<String>(
          value: 'edit',
          child: Row(
            children: [
              Icon(Icons.edit_outlined, size: 18, color: AppColors.primaryGreen),
              SizedBox(width: 10),
              Text('Edit Details'),
            ],
          ),
        ),
        if (widget.userRole.toLowerCase() != 'teacher')
          const PopupMenuItem<String>(
            value: 'enroll',
            child: Row(
              children: [
                Icon(Icons.person_add_alt_1_outlined, size: 18, color: AppColors.primaryGreen),
                SizedBox(width: 10),
                Text('Add Enrollment'),
              ],
            ),
          ),
        PopupMenuItem<String>(
          value: 'docs',
          child: Row(
            children: [
              Icon(
                isEnrolled ? Icons.folder_open_outlined : Icons.archive_outlined,
                size: 18,
                color: AppColors.primaryGreen,
              ),
              const SizedBox(width: 10),
              Text(isEnrolled ? 'View Documents' : 'View Archives'),
            ],
          ),
        ),
        if (widget.userRole.toLowerCase() != 'teacher') ...[
          const PopupMenuDivider(),
          const PopupMenuItem<String>(
            value: 'status_graduate',
            child: Row(
              children: [
                Icon(Icons.school_outlined, size: 18, color: Colors.indigo),
                SizedBox(width: 10),
                Text('Status: Graduate'),
              ],
            ),
          ),
          const PopupMenuItem<String>(
            value: 'status_transfer',
            child: Row(
              children: [
                Icon(Icons.swap_horiz_rounded, size: 18, color: Colors.orange),
                SizedBox(width: 10),
                Text('Status: Transfer'),
              ],
            ),
          ),
          const PopupMenuItem<String>(
            value: 'status_drop',
            child: Row(
              children: [
                Icon(Icons.person_off_outlined, size: 18, color: AppColors.error),
                SizedBox(width: 10),
                Text('Status: Drop'),
              ],
            ),
          ),
        ],
      ],
    );
    if (!mounted) return;
    switch (choice) {
      case 'view':
        _viewProfile(student);
        break;
      case 'edit':
        await _openModal(student: student, initialTabIndex: 0);
        break;
      case 'enroll':
        await showAdaptiveSideSheet(
          context: context,
          width: 480,
          fallbackAsDialog: true,
          barrierColor: Colors.black.withValues(alpha: 0.45),
          builder: (ctx) => EditEnrollmentModal(
            studentId: student.id,
            enrollment: null,
          ),
        );
        if (mounted) {
          ref.invalidate(studentDetailProvider(student.id));
          ref.invalidate(studentPageProvider);
        }
        break;
      case 'docs':
        _openDocumentsFolder(student);
        break;
      case 'status_graduate':
        _confirmChangeStatus(student, 'Graduated');
        break;
      case 'status_transfer':
        _confirmChangeStatus(student, 'Transferred');
        break;
      case 'status_drop':
        _confirmChangeStatus(student, 'Dropped');
        break;
    }
  }

  Future<void> _confirmChangeStatus(StudentModel student, String newStatus) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text('Change Status to $newStatus?'),
        content: Text(
          'Are you sure you want to change ${student.fullName}\'s status to "$newStatus"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryGreen,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        if (newStatus == 'Graduated') {
          await ref.read(studentMutationProvider.notifier).bulkGraduate([student.id]);
        } else {
          await ref
              .read(studentMutationProvider.notifier)
              .bulkChangeStatus([student], newStatus);
        }
        if (mounted) {
          showSuccessDialog(
            context,
            message: 'Status updated to $newStatus.',
          );
        }
      } catch (e) {
        if (mounted) {
          showErrorDialog(
            context,
            'Failed to Update Status',
            e.toString().replaceFirst('Exception: ', ''),
          );
        }
      }
    }
  }

  void _toggleSelectAll(List<StudentModel> students) {
    _updateSelection(() {
      if (_selectedStudentIds.length == students.length) {
        _selectedStudentIds.clear();
      } else {
        _selectedStudentIds.clear();
        _selectedStudentIds.addAll(students.map((e) => e.id));
      }
    });
  }

  Widget _buildInlineMultiSelectHeader(List<StudentModel> allStudents) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobileOrAndroid = MediaQuery.of(context).size.width < 800 ||
        defaultTargetPlatform == TargetPlatform.android;
    final count = _selectedStudentIds.length;
    final allSelected = allStudents.isNotEmpty && count == allStudents.length;

    return RepaintBoundary(
      child: Container(
        height: 52,
        margin: EdgeInsets.symmetric(
          horizontal: isMobileOrAndroid ? 16 : AppSizes.p24,
          vertical: 8,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1C1C1E) : AppColors.primaryGreen,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.10)
                : AppColors.primaryGreen,
            width: 0.5,
          ),
        ),
        child: Row(
          children: [
          IconButton(
            icon: const Icon(Icons.close, color: Colors.white),
            tooltip: 'Exit Selection',
            onPressed: () {
              _updateSelection(() {
                _selectedStudentIds.clear();
                _showMultiSelect = false;
              });
              ref.read(studentMultiSelectProvider.notifier).state = false;
            },
          ),
          const SizedBox(width: 8),
          Text(
            '$count selected',
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const Spacer(),
          IconButton(
            icon: Icon(
              allSelected ? Icons.deselect : Icons.select_all,
              color: Colors.white,
            ),
            tooltip: allSelected ? 'Unselect All' : 'Select All',
            onPressed: () => _toggleSelectAll(allStudents),
          ),
          if (count > 0 && widget.userRole != 'teacher') ...[
            IconButton(
              icon: const Icon(Icons.group_add_rounded, color: Colors.white),
              tooltip: 'Bulk Enroll',
              onPressed: () => StudentBulkActions.bulkEnroll(context, ref),
            ),
            IconButton(
              icon: const Icon(Icons.school_rounded, color: Colors.white),
              tooltip: 'Bulk Graduate',
              onPressed: () => StudentBulkActions.bulkGraduate(context, ref),
            ),
            IconButton(
              icon: const Icon(Icons.transfer_within_a_station_rounded, color: Colors.white),
              tooltip: 'Transfer',
              onPressed: () => StudentBulkActions.bulkChangeStatus(context, ref, 'Transferred'),
            ),
            IconButton(
              icon: const Icon(Icons.person_off_rounded, color: Colors.white),
              tooltip: 'Drop',
              onPressed: () => StudentBulkActions.bulkChangeStatus(context, ref, 'Dropped'),
            ),
          ],
          const SizedBox(width: 4),
        ],
      ),
    ),
    );
  }


  // ----------------------------------------------------------------
  // DELETE CONFIRM
  // ----------------------------------------------------------------
  Future<void> _confirmDelete(StudentModel student) async {
    final confirmController = TextEditingController();
    String? errorMessage;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('Delete Student?'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Are you sure you want to delete '
                    '"${student.listDisplayName}"? The student will be marked as inactive and securely stored.',
                  ),
                  const SizedBox(height: 16),
                  const Text('Please type "confirm" to delete:'),
                  const SizedBox(height: 8),
                  AppTextField(
                    controller: confirmController,
                    hintText: 'Type confirm',
                    errorText: errorMessage,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('CANCEL'),
                ),
                TextButton(
                  onPressed: () {
                    final text = confirmController.text.trim();
                    if (text.isEmpty) {
                      setState(() => errorMessage = 'Input is required');
                      return;
                    }
                    if (text.toLowerCase() != 'confirm') {
                      setState(
                        () => errorMessage = 'Please type "confirm"',
                      );
                      return;
                    }
                    Navigator.of(ctx).pop(true);
                  },
                  style: TextButton.styleFrom(foregroundColor: AppColors.error),
                  child: const Text('DELETE'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed == true && mounted) {
      try {
        await ref
            .read(studentMutationProvider.notifier)
            .setStudentInactive(student.id, student);
        if (mounted) {
          showSuccessDialog(
            context,
            message: 'Student deleted but still stored and marked as inactive.',
          );
        }
      } catch (e) {
        if (mounted) {
          final raw = e.toString();
          final msg = raw.startsWith('Exception: ') ? raw.substring(11) : raw;
          showErrorDialog(context, 'Error', msg);
        }
      }
    }
  }

  // ----------------------------------------------------------------
  // NAVIGATION HELPERS
  // ----------------------------------------------------------------
  void _viewProfile(StudentModel student) {
    showStudentProfileModal(
      context,
      studentId: student.id,
      userRole: widget.userRole,
      onEditDetailsById: (currentId) async {
        Navigator.pop(context);
        final pageState = ref.read(studentPageProvider);
        final students = pageState.value?.students ?? [];
        final targetStudent = students.firstWhere(
          (s) => s.id == currentId,
          orElse: () => student,
        );
        await _openModal(student: targetStudent, initialTabIndex: 0);
        if (mounted) {
          final updatedPageState = ref.read(studentPageProvider);
          final updatedStudents = updatedPageState.value?.students ?? [];
          final freshStudent = updatedStudents.firstWhere(
            (s) => s.id == currentId,
            orElse: () => targetStudent,
          );
          _viewProfile(freshStudent);
        }
      },
      onEditEnrollmentById: widget.userRole.toLowerCase() == 'teacher'
          ? null
          : (currentId) async {
              Navigator.pop(context);
              final pageState = ref.read(studentPageProvider);
              final students = pageState.value?.students ?? [];
              final targetStudent = students.firstWhere(
                (s) => s.id == currentId,
                orElse: () => student,
              );
              await _openModal(student: targetStudent, initialTabIndex: 1);
              if (mounted) {
                final updatedPageState = ref.read(studentPageProvider);
                final updatedStudents = updatedPageState.value?.students ?? [];
                final freshStudent = updatedStudents.firstWhere(
                  (s) => s.id == currentId,
                  orElse: () => targetStudent,
                );
                _viewProfile(freshStudent);
              }
            },
      onDeleteById: (currentId) {
        Navigator.pop(context);
        final pageState = ref.read(studentPageProvider);
        final students = pageState.value?.students ?? [];
        final targetStudent = students.firstWhere(
          (s) => s.id == currentId,
          orElse: () => student,
        );
        _confirmDelete(targetStudent);
      },
    );
  }

  void _openDocumentsFolder(StudentModel student) {
    if (student.status != 'Enrolled') {
      if (widget.userRole == 'teacher') {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Inactive Record'),
            content: Text(
              '${student.listDisplayName} is currently marked as ${student.status}. Archived records are only accessible by Administrators.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        );
        return;
      }
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Student Not Enrolled'),
          content: Text(
            '${student.listDisplayName} is currently marked as ${student.status}. Would you like to navigate to the Archives screen to view their documents?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('CANCEL'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                ref.read(activeTabProvider.notifier).setTab('Archives');
                Future.microtask(() {
                  if (mounted) {
                    ref
                        .read(openedArchiveFolderProvider.notifier)
                        .setFolder(
                          OpenedArchiveFolderData(
                            id: student.id,
                            name: student.listDisplayName,
                          ),
                        );
                  }
                });
              },
              child: const Text('PROCEED'),
            ),
          ],
        ),
      );
    } else {
      ref.read(activeTabProvider.notifier).setTab('Documents');
      Future.microtask(() {
        if (mounted) {
          ref
              .read(openedFolderProvider.notifier)
              .setFolder(
                OpenedFolderData(
                  id: student.id,
                  name: student.listDisplayName,
                  lrn: student.lrn,
                ),
              );
        }
      });
    }
  }

  // ================================================================
  // BUILD
  // ================================================================
  @override
  Widget build(BuildContext context) {
    final query = ref.watch(studentQueryProvider);
    final pageAsync = ref.watch(studentPageProvider);
    final activeCount = ref.watch(studentActiveFilterCountProvider);

    ref.listen<bool>(studentMultiSelectProvider, (previous, next) {
      if (_showMultiSelect != next) {
        setState(() {
          _showMultiSelect = next;
          if (!next) _selectedStudentIds.clear();
        });
      }
    });

    ref.listen<List<int>>(studentSelectedIdsProvider, (previous, next) {
      if (!listEquals(_selectedStudentIds, next)) {
        setState(() {
          _selectedStudentIds.clear();
          _selectedStudentIds.addAll(next);
        });
      }
    });

    ref.listen<StudentViewTab>(studentViewTabProvider, (previous, next) {
      if (mounted && _viewTab != next) {
        _applyViewTab(next);
      }
    });

    ref.listen<StudentQueryParams>(studentQueryProvider, (previous, next) {
      if (next.search.isEmpty && _searchController.text.isNotEmpty && !_isSwitchingTabs) {
        _searchController.clear();
      }
      if (previous != null &&
          (previous.search != next.search ||
           previous.gradeLevel != next.gradeLevel ||
           previous.section != next.section ||
           previous.status != next.status ||
           previous.schoolYear != next.schoolYear ||
           previous.is4Ps != next.is4Ps)) {
        _lastTotalPages = 1;
      }
    });

    ref.listen<AsyncValue<List<AcademicYearModel>>>(academicYearsListProvider, (prev, next) {
      if (!mounted) return;
      final years = next.asData?.value;
      if (years != null && years.isNotEmpty && _viewTab == StudentViewTab.enrolled) {
        final currentQuery = ref.read(studentQueryProvider);
        final active = years.firstWhere(
          (y) => y.status.toLowerCase() == 'active',
          orElse: () => years.first,
        );
        if (active.yearRange.isNotEmpty && currentQuery.schoolYear != active.yearRange) {
          ref.read(studentQueryProvider.notifier).setFilters(
            status: currentQuery.status,
            schoolYear: active.yearRange,
          );
        }
      }
    });

    final isAndroid = defaultTargetPlatform == TargetPlatform.android;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          _searchFocusNode.requestFocus();
        },
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () {
          _openModal();
        },
      },
      child: Focus(
        focusNode: _shortcutFocusNode,
        autofocus: true,
        child: KeyedSubtree(
      child: _buildDragDropWrapper(
        context,
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor: Colors.transparent,
          floatingActionButton: null,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          _searchFocusNode.unfocus();
          FocusManager.instance.primaryFocus?.unfocus();
        },
        child: Stack(
        children: [
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ── Top Header or Inline Multi-Select Header ──
                      if (_showMultiSelect && !isAndroid)
                        _buildInlineMultiSelectHeader(
                          pageAsync.value?.students ?? [],
                        )
                      else
                        _buildTopHeader(
                          context,
                          query,
                          ref,
                          activeCount,
                          isAndroid,
                        ),
                      // ── Search & Filter Bar (mobile/Android) + Active Filter Chips ──
                      if (!_showMultiSelect) ...[
                        if (isAndroid ||
                            MediaQuery.of(context).size.width < 800) ...[
                          const SizedBox(height: 6),
                          _buildSearchAndFilterBar(
                            context: context,
                            query: query,
                            activeCount: activeCount,
                            isAndroid: isAndroid,
                            totalStudents: pageAsync.value?.total ?? 0,
                          ),
                          const SizedBox(height: 12),
                        ] else ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSizes.p24,
                            ),
                            child: _buildActiveFilterChips(
                              context: context,
                              query: query,
                              isDark:
                                  Theme.of(context).brightness == Brightness.dark,
                            ),
                          ),
                          const SizedBox(height: 4),
                        ],
                      ] else
                        const SizedBox(height: 6),

                      // ── Data Table / Cards ──
                      Expanded(
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: Padding(
                                key: _tourListKey,
                                padding: EdgeInsets.symmetric(
                                  horizontal: isAndroid ? 16 : AppSizes.p24,
                                ),
                                child: pageAsync.when(
                                  skipLoadingOnReload: true,
                                  loading: () => const SingleChildScrollView(
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(vertical: 8),
                                      child: CardSkeletonLoader(count: 6),
                                    ),
                                  ),
                                  error: (err, _) =>
                                      _buildError(err.toString()),
                                  data: (page) {
                                    // Teacher with no active filters and 0 total means no sections assigned
                                    final hasNoSections =
                                        widget.userRole == 'teacher' &&
                                        query.search.isEmpty &&
                                        query.gradeLevel.isEmpty &&
                                        query.section.isEmpty &&
                                        query.status.isEmpty &&
                                        query.schoolYear.isEmpty &&
                                        page.total == 0;
                                    final sortedStudents = _sortStudents(
                                      page.students,
                                      query,
                                    );
                                    return LayoutBuilder(
                                      builder: (ctx, c) {
                                        final isDesktop = c.maxWidth > 800;
                                        return _buildStudentCardList(
                                          sortedStudents,
                                          isDesktop: isDesktop,
                                          noSections: hasNoSections,
                                        );
                                      },
                                    );
                                  },
                                ),
                              ),
                            ),

                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Pagination ──
                Builder(
                  builder: (context) {
                    final page = pageAsync.valueOrNull;
                    if (page != null) {
                      _lastTotalPages = page.totalPages;
                    }
                    final totalPages = page?.totalPages ?? _lastTotalPages;
                    if (totalPages > 1) {
                      return _buildPagination(query, totalPages);
                    }
                    return SizedBox(
                      height: (MediaQuery.of(context).size.width < 700 ||
                              defaultTargetPlatform ==
                                  TargetPlatform.android)
                          ? 0
                          : 16,
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    ),
    ),
    ),
    ),
    );
  }

  // ================================================================
  // TOP HEADER (Segmented Tabs + Actions)
  // ================================================================
  Widget _buildTopHeader(
    BuildContext context,
    StudentQueryParams query,
    WidgetRef ref,
    int activeCount,
    bool isAndroid,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobile = MediaQuery.of(context).size.width < 800;
    final isMobileOrAndroid = isMobile || isAndroid;
    final isDesktop = MediaQuery.of(context).size.width > 800;
    final isWindows = defaultTargetPlatform == TargetPlatform.windows;

    final actionButtons = <Widget>[
      if (widget.userRole != 'teacher')
        SizedBox(
          key: _tourAddStudentKey,
          height: 36,
          child: ElevatedButton.icon(
            onPressed: () {
              if (!isDesktop && widget.userRole != 'teacher') {
                _showAddStudentOptionsBottomSheet(context);
              } else {
                _openModal();
              }
            },
            icon: const Icon(Icons.person_add_rounded, size: 16),
            label: Text(
              isDesktop ? 'Add Student' : 'Add',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryGreen,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: EdgeInsets.symmetric(
                horizontal: isDesktop ? 14 : 10,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10.0),
              ),
            ),
          ),
        ),

      // Bulk Import button (hidden on Windows, desktop only)
      if (isDesktop && !isWindows && widget.userRole != 'teacher') ...[
        const SizedBox(width: 6),
        Tooltip(
          message: 'Bulk Import Students (OCR & CSV)',
          child: SizedBox(
            key: _tourBulkImportKey,
            height: 36,
            child: OutlinedButton.icon(
              onPressed: _openBulkOcrImport,
              icon: const Icon(Icons.group_add_outlined, size: 16),
              label: const Text(
                'Bulk Import',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: isDark ? Colors.white : AppColors.darkGreen,
                side: BorderSide(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.07),
                  width: 0.5,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10.0),
                ),
              ),
            ),
          ),
        ),
      ],

      // Graduation & Academic Settings quick-access (Admin only)
      if (widget.userRole == 'admin') ...[
        const SizedBox(width: 6),
        if (isDesktop)
          Tooltip(
            message: 'Graduation & Academic Settings',
            child: SizedBox(
              key: _tourGraduationKey,
              height: 36,
              child: OutlinedButton.icon(
                onPressed: () => TeacherManagementModal.open(
                  context,
                  initialTabIndex: 2,
                ),
                icon: const Icon(Icons.school_outlined, size: 16),
                label: const Text(
                  'Graduation',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDark
                      ? AppColors.darkTextPrimary
                      : AppColors.primaryGreen,
                  side: BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.10)
                        : AppColors.primaryGreen.withValues(alpha: 0.35),
                    width: 0.5,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10.0),
                  ),
                ),
              ),
            ),
          )
        else
          Tooltip(
            message: 'Graduation & Academic Settings',
            child: SizedBox(
              key: _tourGraduationKey,
              width: 36,
              height: 36,
              child: OutlinedButton(
                onPressed: () => TeacherManagementModal.open(
                  context,
                  initialTabIndex: 2,
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDark
                      ? AppColors.darkTextPrimary
                      : AppColors.primaryGreen,
                  side: BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.10)
                        : AppColors.primaryGreen.withValues(alpha: 0.35),
                    width: 0.5,
                  ),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(36, 36),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10.0),
                  ),
                ),
                child: const Icon(Icons.school_outlined, size: 18),
              ),
            ),
          ),
      ],
    ];

    if (actionButtons.isNotEmpty) {
      actionButtons.add(const SizedBox(width: 4));
    }
    actionButtons.add(
      GuidedTourHelpButton(
        onPressed: () => _startStudentsTour(),
        tooltip: 'Students Guide',
      ),
    );

    if (isMobileOrAndroid) {
      return RepaintBoundary(
        child: Container(
          height: 40,
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: _buildViewTabSwitcher(context),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ...actionButtons,
            ],
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: Container(
        key: _tourFiltersKey,
        margin: const EdgeInsets.symmetric(
          horizontal: AppSizes.p24,
          vertical: 8,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.10)
                : Colors.black.withValues(alpha: 0.07),
            width: 0.5,
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final singleRow = constraints.maxWidth >= 860;
            if (singleRow) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    fit: FlexFit.loose,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: _buildViewTabSwitcher(context),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 280),
                        child: _buildSearchField(
                          isDark: isDark,
                          height: 36,
                          borderRadius: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _buildFilterButton(
                    isDark: isDark,
                    query: query,
                    activeCount: activeCount,
                    isMobile: false,
                    height: 36,
                    borderRadius: 10,
                  ),
                  if (actionButtons.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    ...actionButtons,
                  ],
                ],
              );
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: _buildViewTabSwitcher(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ...actionButtons,
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _buildSearchField(
                        isDark: isDark,
                        height: 36,
                        borderRadius: 8,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _buildFilterButton(
                      isDark: isDark,
                      query: query,
                      activeCount: activeCount,
                      isMobile: false,
                      height: 36,
                      borderRadius: 8,
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSearchField({
    required bool isDark,
    double height = 42,
    double borderRadius = 10,
  }) {
    return SizedBox(
      height: height,
      child: TapRegion(
        onTapOutside: (_) => _searchFocusNode.unfocus(),
        child: AppTextField(
          controller: _searchController,
          focusNode: _searchFocusNode,
          hintText: 'Search by LRN or name...',
          prefixIcon: Icons.search_rounded,
          prefixIconColor: isDark
              ? AppColors.darkTextSecondary
              : AppColors.textSecondary,
          contentPadding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: height <= 38 ? 8 : 10,
          ),
          style: TextStyle(
            fontSize: 13.5,
            color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
          ),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _searchController,
            builder: (ctx, value, _) {
              if (value.text.isEmpty) return const SizedBox.shrink();
              return IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                color: isDark
                    ? AppColors.darkTextSecondary
                    : AppColors.textSecondary,
                splashRadius: 16,
                onPressed: () {
                  _searchController.clear();
                  _searchFocusNode.unfocus();
                  if (_viewTab == StudentViewTab.enrolled) {
                    ref.read(studentEnrolledSearchProvider.notifier).state = '';
                  } else {
                    ref.read(studentAllSearchProvider.notifier).state = '';
                  }
                  ref.read(studentQueryProvider.notifier).setSearch('');
                },
              );
            },
          ),
          onFieldSubmitted: _onSearchSubmitted,
        ),
      ),
    );
  }

  Widget _buildFilterButton({
    required bool isDark,
    required StudentQueryParams query,
    required int activeCount,
    required bool isMobile,
    double height = 42,
    double borderRadius = 10,
  }) {
    return InkWell(
      onTap: () => StudentFilterDialog.show(
        context,
        query: query,
        isEnrolledTab: _viewTab == StudentViewTab.enrolled,
      ),
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        height: height,
        padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 14),
        decoration: BoxDecoration(
          color: activeCount > 0
              ? AppColors.primaryGreen.withValues(alpha: isDark ? 0.2 : 0.1)
              : (isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF)),
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(
            color: activeCount > 0
                ? AppColors.primaryGreen
                : (isDark
                    ? Colors.white.withValues(alpha: 0.10)
                    : Colors.black.withValues(alpha: 0.07)),
            width: activeCount > 0 ? 1.0 : 0.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.tune_rounded,
              size: 18,
              color: activeCount > 0
                  ? AppColors.primaryGreen
                  : (isDark ? AppColors.darkTextPrimary : Colors.black87),
            ),
            if (!isMobile) ...[
              const SizedBox(width: 6),
              Text(
                'Filter',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: activeCount > 0
                      ? AppColors.primaryGreen
                      : (isDark
                          ? AppColors.darkTextPrimary
                          : AppColors.textPrimary),
                ),
              ),
            ],
            if (activeCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.primaryGreen,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$activeCount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ================================================================
  // SEARCH & FILTER BAR + ACTIVE FILTER CHIPS
  // ================================================================
  Widget _buildSearchAndFilterBar({
    required BuildContext context,
    required StudentQueryParams query,
    required int activeCount,
    required bool isAndroid,
    required int totalStudents,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobile = MediaQuery.of(context).size.width < 800 || isAndroid;

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 16 : AppSizes.p24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            key: _tourFiltersKey,
            children: [
              // Search text field
              Expanded(
                child: _buildSearchField(isDark: isDark),
              ),
              const SizedBox(width: 8),

              // Filter button
              _buildFilterButton(
                isDark: isDark,
                query: query,
                activeCount: activeCount,
                isMobile: isMobile,
              ),
            ],
          ),

          // Active filter chips (if any)
          _buildActiveFilterChips(
            context: context,
            query: query,
            isDark: isDark,
          ),
        ],
      ),
    );
  }

  Widget _buildActiveFilterChips({
    required BuildContext context,
    required StudentQueryParams query,
    required bool isDark,
  }) {
    final chips = <Widget>[];

    if (query.search.isNotEmpty) {
      chips.add(_buildFilterChip(
        label: 'Search: "${query.search}"',
        onDeleted: () {
          _searchController.clear();
          if (_viewTab == StudentViewTab.enrolled) {
            ref.read(studentEnrolledSearchProvider.notifier).state = '';
          } else {
            ref.read(studentAllSearchProvider.notifier).state = '';
          }
          ref.read(studentQueryProvider.notifier).setSearch('');
        },
        isDark: isDark,
      ));
    }

    if (query.gradeLevel.isNotEmpty) {
      chips.add(_buildFilterChip(
        label: query.gradeLevel.toLowerCase().startsWith('grade')
            ? query.gradeLevel
            : 'Grade ${query.gradeLevel}',
        onDeleted: () => ref.read(studentQueryProvider.notifier).setGradeLevel(''),
        isDark: isDark,
      ));
    }

    if (query.section.isNotEmpty) {
      chips.add(_buildFilterChip(
        label: 'Section: ${query.section}',
        onDeleted: () => ref.read(studentQueryProvider.notifier).setSection(''),
        isDark: isDark,
      ));
    }

    if (query.status.isNotEmpty) {
      chips.add(_buildFilterChip(
        label: 'Status: ${query.status}',
        onDeleted: () => ref.read(studentQueryProvider.notifier).setStatus(''),
        isDark: isDark,
      ));
    }

    if (_viewTab == StudentViewTab.all && query.schoolYear.isNotEmpty) {
      chips.add(_buildFilterChip(
        label: 'SY: ${query.schoolYear}',
        onDeleted: () => ref.read(studentQueryProvider.notifier).setSchoolYear(''),
        isDark: isDark,
      ));
    }

    if (query.is4Ps.isNotEmpty) {
      chips.add(_buildFilterChip(
        label: '4Ps: ${query.is4Ps == 'true' ? 'Yes' : 'No'}',
        onDeleted: () => ref.read(studentQueryProvider.notifier).setIs4Ps(''),
        isDark: isDark,
      ));
    }

    if (chips.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ...chips,
            const SizedBox(width: 4),
            TextButton(
              onPressed: () {
                _searchController.clear();
                if (_viewTab == StudentViewTab.enrolled) {
                  ref.read(studentEnrolledSearchProvider.notifier).state = '';
                } else {
                  ref.read(studentAllSearchProvider.notifier).state = '';
                }
                ref.read(studentQueryProvider.notifier).setFilters(
                  schoolYear: _viewTab == StudentViewTab.enrolled ? null : '',
                  gradeLevel: '',
                  section: '',
                  status: _viewTab == StudentViewTab.enrolled ? null : '',
                  is4Ps: '',
                );
                ref.read(studentQueryProvider.notifier).setSearch('');
              },
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              ),
              child: const Text(
                'Clear all',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primaryGreen,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required VoidCallback onDeleted,
    required bool isDark,
  }) {
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
      decoration: BoxDecoration(
        color: AppColors.primaryGreen.withValues(alpha: isDark ? 0.18 : 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.primaryGreen.withValues(alpha: isDark ? 0.4 : 0.25),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: onDeleted,
            borderRadius: BorderRadius.circular(10),
            child: Icon(
              Icons.close_rounded,
              size: 14,
              color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }


  // ================================================================
  // VIEW TAB SWITCHER (Enrolled/Current Year vs All Students)
  // ================================================================
  Widget _buildViewTabSwitcher(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobile = MediaQuery.of(context).size.width < 800;

    final isEnrolled = _viewTab == StudentViewTab.enrolled;

    return Container(
      height: 36,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Consumer(
            builder: (context, ref, _) {
              final activeYearRange = ref.watch(
                academicYearsListProvider.select((async) {
                  final years = async.asData?.value ?? [];
                  if (years.isEmpty) return '';
                  for (final y in years) {
                    if (y.status.toLowerCase() == 'active') return y.yearRange;
                  }
                  return years.first.yearRange;
                }),
              );
              final tabLabel = activeYearRange.isNotEmpty
                  ? (isMobile ? activeYearRange : 'S.Y. $activeYearRange')
                  : (isMobile ? 'Active S.Y.' : 'Active School Year');
              return _buildSegmentedTabItem(
                icon: Icons.school_outlined,
                activeIcon: Icons.school_rounded,
                label: tabLabel,
                isSelected: isEnrolled,
                isDark: isDark,
                isMobile: isMobile,
                onTap: () => _applyViewTab(StudentViewTab.enrolled),
              );
            },
          ),
          const SizedBox(width: 2),
          _buildSegmentedTabItem(
            icon: Icons.people_outline_rounded,
            activeIcon: Icons.people_alt_rounded,
            label: widget.userRole == 'teacher'
                ? (isMobile ? 'Assigned' : 'All Assigned')
                : (isMobile ? 'All' : 'All Students'),
            isSelected: !isEnrolled,
            isDark: isDark,
            isMobile: isMobile,
            onTap: () => _applyViewTab(StudentViewTab.all),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentedTabItem({
    required IconData icon,
    required IconData activeIcon,
    required String label,
    required bool isSelected,
    required bool isDark,
    required bool isMobile,
    required VoidCallback onTap,
  }) {
    final activeFg =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;
    final inactiveFg =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeInOut,
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 8 : 13,
            vertical: 4,
          ),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: isSelected
                ? Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.10)
                        : Colors.black.withValues(alpha: 0.06),
                    width: 0.5,
                  )
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isSelected ? activeIcon : icon,
                size: 15,
                color: isSelected ? activeFg : inactiveFg,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: isMobile ? 12 : 12.5,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected ? activeFg : inactiveFg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<StudentModel> _sortStudents(
    List<StudentModel> rawStudents,
    StudentQueryParams query,
  ) {
    if (rawStudents.isEmpty || query.sortBy.isEmpty) {
      return List<StudentModel>.from(rawStudents);
    }
    final students = List<StudentModel>.from(rawStudents);
    if (query.sortBy == 'lrn') {
      students.sort((a, b) {
        final comp = a.lrn.compareTo(b.lrn);
        return query.sortOrder == 'desc' ? -comp : comp;
      });
    } else if (query.sortBy == 'name') {
      students.sort((a, b) {
        final compA = '${a.lastName} ${a.firstName}'.toLowerCase();
        final compB = '${b.lastName} ${b.firstName}'.toLowerCase();
        final comp = compA.compareTo(compB);
        return query.sortOrder == 'desc' ? -comp : comp;
      });
    } else if (query.sortBy == 'grade_section') {
      students.sort((a, b) {
        final gComp = (a.latestGradeLevel ?? 0).compareTo(
          b.latestGradeLevel ?? 0,
        );
        if (gComp != 0) {
          return query.sortOrder == 'desc' ? -gComp : gComp;
        }
        final sComp = (a.latestSection ?? '').toLowerCase().compareTo(
              (b.latestSection ?? '').toLowerCase(),
            );
        return query.sortOrder == 'desc' ? -sComp : sComp;
      });
    } else if (query.sortBy == '4ps' || query.sortBy == 'is_4ps') {
      students.sort((a, b) {
        final aVal = a.is4ps ? 1 : 0;
        final bVal = b.is4ps ? 1 : 0;
        final comp = aVal.compareTo(bVal);
        return query.sortOrder == 'desc' ? -comp : comp;
      });
    } else if (query.sortBy == 'doc_status') {
      students.sort((a, b) {
        final comp = a.missingDocumentsCount.compareTo(
          b.missingDocumentsCount,
        );
        return query.sortOrder == 'desc' ? -comp : comp;
      });
    }
    return students;
  }

  // ================================================================
  // STUDENT CARDS (WINDOWS & MOBILE)
  // ================================================================
  Widget _buildStudentCardList(
    List<StudentModel> students, {
    required bool isDesktop,
    bool noSections = false,
  }) {
    if (students.isEmpty) return _buildEmptyState(noSections: noSections);

    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (isDesktop) {
      final borderColor = isDark
          ? Colors.white.withValues(alpha: 0.10)
          : Colors.black.withValues(alpha: 0.07);
      final dividerColor = isDark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.black.withValues(alpha: 0.06);
      return RefreshIndicator(
        color: AppColors.primaryGreen,
        onRefresh: () async {
          ref.invalidate(studentPageProvider);
          ref.invalidate(academicYearsListProvider);
          ref.invalidate(gradeLevelsListProvider);
          ref.invalidate(sectionsListProvider);
          await ref.read(studentPageProvider.future);
        },
        child: SingleChildScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: 10, bottom: 20),
          child: Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor, width: 0.5),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildDesktopTableHeader(isDark),
                  Divider(height: 0.5, thickness: 0.5, color: dividerColor),
                  for (int i = 0; i < students.length; i++) ...[
                    if (i > 0)
                      Divider(height: 0.5, thickness: 0.5, color: dividerColor),
                    _buildDesktopCard(
                      context,
                      students[i],
                      _selectedStudentIds.contains(students[i].id),
                      isDark,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: AppColors.primaryGreen,
      onRefresh: () async {
        ref.invalidate(studentPageProvider);
        ref.invalidate(academicYearsListProvider);
        ref.invalidate(gradeLevelsListProvider);
        ref.invalidate(sectionsListProvider);
        await ref.read(studentPageProvider.future);
      },
      child: ListView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(
          top: 14,
          bottom: defaultTargetPlatform == TargetPlatform.android ? 8 : 16,
        ),
        itemCount: students.length,
        itemBuilder: (context, i) {
          final s = students[i];
          final isSelected = _selectedStudentIds.contains(s.id);
          return _buildMobileCard(
            context,
            s,
            isSelected,
            isDark,
            isFirst: i == 0,
            isLast: i == students.length - 1,
          );
        },
      ),
    );
  }

  Widget _buildDesktopTableHeader(bool isDark) {
    final headerStyle = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.6,
      color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
    );

    return Container(
      color: isDark ? Colors.white.withValues(alpha: 0.03) : const Color(0xFFF9F9FB),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text('STUDENT', style: headerStyle),
          ),
          const SizedBox(width: 16),
          SizedBox(
            width: 170,
            child: Text('GRADE & SECTION', style: headerStyle),
          ),
          const SizedBox(width: 16),
          SizedBox(
            width: 205,
            child: Text('REQUIREMENTS', style: headerStyle),
          ),
          const SizedBox(width: 14),
          SizedBox(
            width: 110,
            child: Text('STATUS', style: headerStyle),
          ),
          const SizedBox(width: 8),
          const SizedBox(width: 28),
        ],
      ),
    );
  }

  Widget _buildDesktopCard(
    BuildContext context,
    StudentModel s,
    bool isSelected,
    bool isDark,
  ) {
    final rowBg = (_showMultiSelect && isSelected)
        ? AppColors.primaryGreen.withValues(alpha: isDark ? 0.16 : 0.08)
        : Colors.transparent;

    return RepaintBoundary(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: (details) => _showStudentContextMenu(
          context,
          details.globalPosition,
          s,
        ),
        onLongPressStart: (details) => _showStudentContextMenu(
          context,
          details.globalPosition,
          s,
        ),
        child: Material(
          color: rowBg,
          child: InkWell(
            onTap: () {
              if (_showMultiSelect || _selectedStudentIds.isNotEmpty) {
                _updateSelection(() {
                  if (_selectedStudentIds.contains(s.id)) {
                    _selectedStudentIds.remove(s.id);
                  } else {
                    _selectedStudentIds.add(s.id);
                  }
                });
              } else {
                _viewProfile(s);
              }
            },
            hoverColor: AppColors.primaryGreen.withValues(alpha: 0.04),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  // Student column (Avatar + Name + LRN + 4Ps)
                  Expanded(
                    child: Row(
                      children: [
                        // Avatar with selection toggle
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: widget.userRole != 'teacher'
                              ? () {
                                  HapticService.selection();
                                  _updateSelection(() {
                                    if (!_showMultiSelect) {
                                      _showMultiSelect = true;
                                      _selectedStudentIds.add(s.id);
                                      ref
                                          .read(
                                              studentMultiSelectProvider.notifier)
                                          .state = true;
                                    } else {
                                      if (_selectedStudentIds.contains(s.id)) {
                                        _selectedStudentIds.remove(s.id);
                                      } else {
                                        _selectedStudentIds.add(s.id);
                                      }
                                    }
                                  });
                                }
                              : null,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            transitionBuilder: (child, animation) =>
                                ScaleTransition(
                              scale: animation,
                              child: child,
                            ),
                            child: (_showMultiSelect && isSelected)
                                ? Container(
                                    key: const ValueKey('student_checked_d'),
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: AppColors.primaryGreen,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Center(
                                      child: Icon(
                                        Icons.check_rounded,
                                        color: Colors.white,
                                        size: 18,
                                      ),
                                    ),
                                  )
                                : Container(
                                    key: const ValueKey('student_initials_d'),
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: AppColors.primaryGreen.withValues(
                                        alpha: isDark ? 0.18 : 0.11,
                                      ),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: AppColors.primaryGreen.withValues(
                                          alpha: isDark ? 0.28 : 0.18,
                                        ),
                                        width: 0.5,
                                      ),
                                    ),
                                    child: Center(
                                      child: Text(
                                        '${s.firstName.isNotEmpty ? s.firstName[0] : ''}${s.lastName.isNotEmpty ? s.lastName[0] : ''}',
                                        style: TextStyle(
                                          color: isDark
                                              ? AppColors.primaryGreenLight
                                              : AppColors.primaryGreen,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 14),

                        // Name & LRN + 4Ps
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Tooltip(
                                message: s.listDisplayName,
                                waitDuration: const Duration(milliseconds: 400),
                                child: Text(
                                  s.listDisplayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? AppColors.darkTextPrimary
                                        : AppColors.textPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      'LRN: ${s.lrn.isNotEmpty ? s.lrn : "N/A"}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: isDark
                                            ? AppColors.darkTextSecondary
                                            : AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                  if (s.is4ps) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: (isDark
                                                ? const Color(0xFF8B8ED8)
                                                : AppColors.fourPs)
                                            .withValues(
                                                alpha: isDark ? 0.2 : 0.08),
                                        borderRadius: BorderRadius.circular(5),
                                        border: Border.all(
                                          color: (isDark
                                                  ? const Color(0xFF8B8ED8)
                                                  : AppColors.fourPs)
                                              .withValues(
                                                  alpha: isDark ? 0.6 : 0.35),
                                        ),
                                      ),
                                      child: Text(
                                        '4Ps',
                                        style: TextStyle(
                                          color: isDark
                                              ? const Color(0xFF8B8ED8)
                                              : AppColors.fourPs,
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),

                  // Grade & Section (aligned fixed-width column)
                  SizedBox(
                    width: 170,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.school_outlined,
                          size: 15,
                          color: isDark
                              ? AppColors.darkTextSecondary
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            s.gradeSection,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: isDark
                                  ? AppColors.darkTextPrimary
                                  : AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),

                  // Document completion counter (aligned fixed-width column)
                  SizedBox(
                    width: 205,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _buildMissingDocsBadge(
                        context,
                        s,
                        isDark: isDark,
                        isMobile: false,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),

                  // Status (aligned fixed-width column)
                  SizedBox(
                    width: 110,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _StatusChip(status: s.status),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Open Profile chevron / more options
                  SizedBox(
                    width: 28,
                    child: Tooltip(
                      message: 'View Profile',
                      child: IconButton(
                        icon: const Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                        ),
                        color: isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.textSecondary,
                        padding: const EdgeInsets.all(4),
                        constraints:
                            const BoxConstraints(minWidth: 28, minHeight: 28),
                        onPressed: () => _viewProfile(s),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMobileCard(
    BuildContext context,
    StudentModel s,
    bool isSelected,
    bool isDark, {
    required bool isFirst,
    required bool isLast,
  }) {
    final isRowSelected = _showMultiSelect && isSelected;
    final cardBg = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
    final cardColor = isRowSelected
        ? Color.alphaBlend(
            AppColors.primaryGreen.withValues(alpha: isDark ? 0.22 : 0.10),
            cardBg,
          )
        : cardBg;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.07);
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);
    final activeBorderColor =
        isRowSelected ? AppColors.primaryGreen : borderColor;
    final activeBorderWidth = isRowSelected ? 1.5 : 0.5;
    final itemRadius = BorderRadius.vertical(
      top: isFirst ? const Radius.circular(14) : Radius.zero,
      bottom: isLast ? const Radius.circular(14) : Radius.zero,
    );

    return RepaintBoundary(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: (details) => _showStudentContextMenu(
          context,
          details.globalPosition,
          s,
        ),
        onLongPressStart: (details) => _showStudentContextMenu(
          context,
          details.globalPosition,
          s,
        ),
        child: ClipRRect(
          borderRadius: itemRadius,
          child: Container(
            decoration: BoxDecoration(
              color: cardColor,
              border: Border(
                left: BorderSide(
                  color: activeBorderColor,
                  width: activeBorderWidth,
                ),
                right: BorderSide(
                  color: activeBorderColor,
                  width: activeBorderWidth,
                ),
                top: (isFirst || isRowSelected)
                    ? BorderSide(
                        color: activeBorderColor,
                        width: activeBorderWidth,
                      )
                    : BorderSide.none,
                bottom: (isLast || isRowSelected)
                    ? BorderSide(
                        color: activeBorderColor,
                        width: activeBorderWidth,
                      )
                    : BorderSide.none,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      if (_showMultiSelect || _selectedStudentIds.isNotEmpty) {
                        _updateSelection(() {
                          if (_selectedStudentIds.contains(s.id)) {
                            _selectedStudentIds.remove(s.id);
                          } else {
                            _selectedStudentIds.add(s.id);
                          }
                        });
                      } else {
                        _viewProfile(s);
                      }
                    },
                    borderRadius: itemRadius,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Avatar
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (_showMultiSelect) {
                        if (widget.userRole != 'teacher') {
                          HapticService.selection();
                          _updateSelection(() {
                            if (_selectedStudentIds.contains(s.id)) {
                              _selectedStudentIds.remove(s.id);
                            } else {
                              _selectedStudentIds.add(s.id);
                            }
                          });
                        }
                      } else {
                        _viewProfile(s);
                      }
                    },
                    onLongPress: widget.userRole != 'teacher'
                        ? () {
                            HapticService.selection();
                            _updateSelection(() {
                              if (!_showMultiSelect) {
                                _showMultiSelect = true;
                                _selectedStudentIds.add(s.id);
                                ref
                                    .read(studentMultiSelectProvider.notifier)
                                    .state = true;
                              }
                            });
                          }
                        : null,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      transitionBuilder: (child, animation) => ScaleTransition(
                        scale: CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutBack,
                        ),
                        child: child,
                      ),
                      child: (_showMultiSelect && isSelected)
                          ? Container(
                              key: const ValueKey('student_checked_m'),
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: AppColors.primaryGreen,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Center(
                                child: Icon(
                                  Icons.check_rounded,
                                  color: Colors.white,
                                  size: 19,
                                ),
                              ),
                            )
                          : Container(
                              key: const ValueKey('student_initials_m'),
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: AppColors.primaryGreen.withValues(
                                  alpha: isDark ? 0.18 : 0.11,
                                ),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: AppColors.primaryGreen.withValues(
                                    alpha: isDark ? 0.28 : 0.18,
                                  ),
                                  width: 0.5,
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  '${s.firstName.isNotEmpty ? s.firstName[0] : ''}${s.lastName.isNotEmpty ? s.lastName[0] : ''}',
                                  style: TextStyle(
                                    color: isDark
                                        ? AppColors.primaryGreenLight
                                        : AppColors.primaryGreen,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 10),

                  // Info block
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Row 1: Full student name + subtle chevron
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                s.listDisplayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: isDark
                                      ? AppColors.darkTextPrimary
                                      : AppColors.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: isDark
                                  ? AppColors.darkTextSecondary
                                  : AppColors.textSecondary,
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),

                        // Row 2: Compact LRN • GradeSection
                        Text(
                          '${s.lrn.isNotEmpty ? s.lrn : "N/A"} • ${s.gradeSection}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark
                                ? AppColors.darkTextSecondary
                                : AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),

                        // Row 3: Compliance pill on left, Status + 4Ps chips on right
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              _buildMissingDocsBadge(
                                context,
                                s,
                                isDark: isDark,
                                isMobile: true,
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (s.is4ps) ...[
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: (isDark
                                                ? const Color(0xFF8B8ED8)
                                                : AppColors.fourPs)
                                            .withValues(
                                              alpha: isDark ? 0.2 : 0.08,
                                            ),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: (isDark
                                                  ? const Color(0xFF8B8ED8)
                                                  : AppColors.fourPs)
                                              .withValues(
                                                alpha: isDark ? 0.6 : 0.35,
                                              ),
                                        ),
                                      ),
                                      child: Text(
                                        '4Ps',
                                        style: TextStyle(
                                          color: isDark
                                              ? const Color(0xFF8B8ED8)
                                              : AppColors.fourPs,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  _StatusChip(status: s.status),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (!isLast)
          Divider(height: 0.5, thickness: 0.5, color: dividerColor),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMissingDocsTooltipWidget({
    required BuildContext context,
    required StudentModel student,
    required Widget child,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final InlineSpan richMessage;

    if (student.totalDocumentsCount == 0) {
      richMessage = TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(
                Icons.info_outline_rounded,
                size: 15,
                color: isDark ? AppColors.darkTextSecondary : Colors.grey.shade600,
              ),
            ),
          ),
          TextSpan(
            text: 'No document requirements for this student',
            style: TextStyle(
              color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
              fontWeight: FontWeight.w500,
              fontSize: 12,
            ),
          ),
        ],
      );
    } else if (student.missingDocumentsCount == 0) {
      richMessage = TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(
                Icons.check_circle_rounded,
                size: 15,
                color: isDark ? const Color(0xFF76BA8A) : Colors.green.shade700,
              ),
            ),
          ),
          TextSpan(
            text:
                'All documents completed (${student.totalDocumentsCount}/${student.totalDocumentsCount})',
            style: TextStyle(
              color: isDark ? const Color(0xFF76BA8A) : Colors.green.shade700,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ],
      );
    } else {
      final jhsDocs = student.missingDocuments
          .where((d) => d.toUpperCase().startsWith('[JHS]'))
          .map(
            (d) => d
                .replaceFirst(RegExp(r'^\[JHS\]\s*', caseSensitive: false), '')
                .trim(),
          )
          .toList();
      final shsDocs = student.missingDocuments
          .where((d) => d.toUpperCase().startsWith('[SHS]'))
          .map(
            (d) => d
                .replaceFirst(RegExp(r'^\[SHS\]\s*', caseSensitive: false), '')
                .trim(),
          )
          .toList();
      final otherDocs = student.missingDocuments
          .where(
            (d) =>
                !d.toUpperCase().startsWith('[JHS]') &&
                !d.toUpperCase().startsWith('[SHS]'),
          )
          .map((d) => d.trim())
          .where((d) => d.isNotEmpty)
          .toList();

      final spanChildren = <InlineSpan>[
        TextSpan(
          text: 'Missing Documents (${student.missingDocumentsCount}):\n',
          style: TextStyle(
            color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 12.5,
          ),
        ),
      ];

      if (jhsDocs.isNotEmpty) {
        spanChildren.add(
          TextSpan(
            text: '\nJHS Requirements:\n',
            style: TextStyle(
              color: isDark ? const Color(0xFF80CBC4) : const Color(0xFF00796B),
              fontWeight: FontWeight.bold,
              fontSize: 11.5,
            ),
          ),
        );
        for (final doc in jhsDocs) {
          spanChildren.add(
            TextSpan(
              text: '  • $doc\n',
              style: TextStyle(
                color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          );
        }
      }

      if (shsDocs.isNotEmpty) {
        spanChildren.add(
          TextSpan(
            text: '\nSHS Requirements:\n',
            style: TextStyle(
              color: isDark ? const Color(0xFFB39DDB) : const Color(0xFF6A1B9A),
              fontWeight: FontWeight.bold,
              fontSize: 11.5,
            ),
          ),
        );
        for (final doc in shsDocs) {
          spanChildren.add(
            TextSpan(
              text: '  • $doc\n',
              style: TextStyle(
                color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          );
        }
      }

      if (otherDocs.isNotEmpty) {
        if (jhsDocs.isNotEmpty || shsDocs.isNotEmpty) {
          spanChildren.add(
            TextSpan(
              text: '\nOther Requirements:\n',
              style: TextStyle(
                color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 11.5,
              ),
            ),
          );
        }
        for (final doc in otherDocs) {
          spanChildren.add(
            TextSpan(
              text: '  • $doc\n',
              style: TextStyle(
                color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          );
        }
      } else if (jhsDocs.isEmpty && shsDocs.isEmpty) {
        spanChildren.add(
          TextSpan(
            text: '  • ${student.missingDocumentsCount} document(s) pending',
            style: TextStyle(
              color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
              fontSize: 12,
              height: 1.35,
            ),
          ),
        );
      }

      richMessage = TextSpan(children: spanChildren);
    }

    return Tooltip(
      richMessage: richMessage,
      waitDuration: const Duration(milliseconds: 250),
      showDuration: const Duration(seconds: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.black.withValues(alpha: 0.07),
          width: 0.5,
        ),
      ),
      preferBelow: false,
      child: child,
    );
  }

  Widget _buildMissingDocsBadge(
    BuildContext context,
    StudentModel s, {
    required bool isDark,
    required bool isMobile,
  }) {
    final int completedCount = (s.totalDocumentsCount - s.missingDocumentsCount)
        .clamp(0, s.totalDocumentsCount);
    final bool hasRequirements = s.totalDocumentsCount > 0;
    final bool isComplete = s.missingDocumentsCount == 0 && hasRequirements;

    final IconData iconData = !hasRequirements
        ? Icons.info_outline_rounded
        : (isComplete
              ? Icons.check_circle_outline_rounded
              : Icons.info_outline_rounded);

    final Color iconColor = !hasRequirements
        ? (isDark ? AppColors.darkTextSecondary : Colors.grey.shade600)
        : (isComplete
              ? (isDark ? const Color(0xFF76BA8A) : AppColors.primaryGreen)
              : (isDark ? AppColors.darkTextSecondary : Colors.grey.shade700));

    final Color labelColor = !hasRequirements
        ? (isDark ? AppColors.darkTextSecondary : AppColors.textSecondary)
        : (isComplete
              ? (isDark ? const Color(0xFF76BA8A) : AppColors.primaryGreen)
              : (isDark ? AppColors.darkTextPrimary : AppColors.textPrimary));

    final String labelText;
    if (!hasRequirements) {
      labelText = isMobile ? 'No Document Requirements' : 'No Requirements';
    } else if (isComplete) {
      labelText = '$completedCount/${s.totalDocumentsCount} Complete';
    } else {
      labelText =
          '$completedCount/${s.totalDocumentsCount} (${s.missingDocumentsCount} Missing)';
    }

    return _buildMissingDocsTooltipWidget(
      context: context,
      student: s,
      child: InkWell(
        onTap: () => _showDocumentStatusSheet(context, s),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withValues(alpha: 0.06)
                : const Color(0xFFF2F2F7),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.07),
              width: 0.5,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(iconData, size: 13, color: iconColor),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  labelText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: labelColor,
                    fontWeight: FontWeight.w600,
                    fontSize: 11.5,
                  ),
                ),
              ),
              if (hasRequirements) ...[
                const SizedBox(width: 2),
                Icon(
                  Icons.arrow_drop_down_rounded,
                  size: 16,
                  color: isDark ? AppColors.darkTextSecondary : Colors.grey.shade600,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _showDocumentStatusSheet(BuildContext context, StudentModel s) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final missingCount = s.missingDocumentsCount;
    final totalCount = s.totalDocumentsCount;
    final completedCount = (totalCount - missingCount).clamp(0, totalCount);
    final double progress = totalCount == 0 ? 1.0 : completedCount / totalCount;
    final bool isComplete = missingCount == 0 && totalCount > 0;

    final jhsDocs = s.missingDocuments
        .where((d) => d.toUpperCase().startsWith('[JHS]'))
        .map((d) => d.replaceFirst(RegExp(r'^\[JHS\]\s*', caseSensitive: false), '').trim())
        .toList();
    final shsDocs = s.missingDocuments
        .where((d) => d.toUpperCase().startsWith('[SHS]'))
        .map((d) => d.replaceFirst(RegExp(r'^\[SHS\]\s*', caseSensitive: false), '').trim())
        .toList();
    final otherDocs = s.missingDocuments
        .where((d) =>
            !d.toUpperCase().startsWith('[JHS]') &&
            !d.toUpperCase().startsWith('[SHS]'))
        .map((d) => d.trim())
        .toList();

    showAdaptiveSideSheet(
      context: context,
      width: 460,
      builder: (ctx) {
        final isSideSheet = isInsideAdaptiveSideSheet(ctx);
        final bottomInset = MediaQuery.of(ctx).viewPadding.bottom;

        final header = Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.fullName,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'LRN: ${s.lrn.isNotEmpty ? s.lrn : "N/A"} • ${s.gradeSection}',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.of(ctx).pop(),
              color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
            ),
          ],
        );

        final missingDocWidgets = <Widget>[
          if (jhsDocs.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 2),
              child: Text(
                'Junior High School',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: isDark ? const Color(0xFF80CBC4) : const Color(0xFF00796B),
                ),
              ),
            ),
            ...jhsDocs.map((d) => _buildMissingDocItem(d, isDark)),
          ],
          if (shsDocs.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 2),
              child: Text(
                'Senior High School',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: isDark ? const Color(0xFFB39DDB) : const Color(0xFF6A1B9A),
                ),
              ),
            ),
            ...shsDocs.map((d) => _buildMissingDocItem(d, isDark)),
          ],
          if (otherDocs.isNotEmpty) ...[
            if (jhsDocs.isNotEmpty || shsDocs.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 2),
                child: Text(
                  'General Requirements',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                  ),
                ),
              ),
            ...otherDocs.map((d) => _buildMissingDocItem(d, isDark)),
          ],
        ];

        final missingDocsList = isSideSheet
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: missingDocWidgets,
              )
            : ListView(
                shrinkWrap: true,
                children: missingDocWidgets,
              );

        final bodyContent = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (s.status != 'Enrolled') ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: (isDark ? Colors.blueGrey : Colors.blueGrey.shade50).withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: (isDark ? Colors.blueGrey : Colors.blueGrey.shade300).withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.archive_outlined,
                      size: 16,
                      color: isDark ? Colors.blueGrey.shade200 : Colors.blueGrey.shade700,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Student is currently marked as ${s.status}. Documents are retained under the Archives repository.',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.blueGrey.shade100 : Colors.blueGrey.shade800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurface2 : AppColors.pageBackground,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Document Requirements',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        '$completedCount / $totalCount Completed',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: isComplete
                              ? AppColors.primaryGreen
                              : (isDark ? AppColors.darkTextPrimary : AppColors.textPrimary),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 6,
                      backgroundColor: isDark ? AppColors.darkBorder : Colors.grey.shade200,
                      color: isComplete ? AppColors.primaryGreen : Colors.orange,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (isComplete)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.primaryGreen.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.primaryGreen.withValues(alpha: 0.3),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.check_circle_rounded, color: AppColors.primaryGreen, size: 20),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'All document requirements are submitted.',
                        style: TextStyle(
                          color: AppColors.primaryGreen,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              Text(
                'Missing Documents ($missingCount)',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              if (isSideSheet)
                missingDocsList
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: missingDocsList,
                ),
            ],
          ],
        );

        final footer = SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton.icon(
            onPressed: () {
              Navigator.of(ctx).pop();
              _openDocumentsFolder(s);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryGreen,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.folder_open_rounded, size: 20),
            label: Text(
              s.status == 'Enrolled' ? 'View Documents Folder' : 'View Archive Folder',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
        );

        if (isSideSheet) {
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                header,
                const SizedBox(height: 12),
                Expanded(
                  child: SingleChildScrollView(
                    child: bodyContent,
                  ),
                ),
                const SizedBox(height: 16),
                footer,
              ],
            ),
          );
        }

        return Container(
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.borderLight,
            ),
          ),
          padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + (bottomInset > 0 ? bottomInset : 8)),
          child: SafeArea(
            top: false,
            bottom: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                header,
                const SizedBox(height: 12),
                bodyContent,
                const SizedBox(height: 16),
                footer,
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMissingDocItem(String name, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, size: 16, color: Colors.orange),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              style: TextStyle(
                fontSize: 12.5,
                color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ================================================================
  // PAGINATION CONTROLS
  // ================================================================
  Widget _buildPagination(StudentQueryParams query, int totalPages) {
    if (_searchFocusNode.hasFocus) return const SizedBox.shrink();
    return AppPagination(
      currentPage: query.page,
      totalPages: totalPages,
      onPageChanged: (p) {
        ref.read(studentQueryProvider.notifier).setPage(p);
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            0,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      },
    );
  }

  Widget _buildEmptyState({bool noSections = false}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (noSections) {
      // Teacher has no sections assigned at all
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isDark ? Colors.orange.withValues(alpha: 0.15) : Colors.orange.shade50,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.class_outlined,
                size: 56,
                color: isDark ? Colors.orangeAccent : Colors.orange.shade400,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'No sections assigned',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'You have no sections assigned to your account yet.\nContact your administrator to assign sections.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                fontSize: 13,
                height: 1.5,
              ),
            ),
        ],
      ),
    );
  }
    final query = ref.watch(studentQueryProvider);
    final isEnrolledTab = _viewTab == StudentViewTab.enrolled;

    if (isEnrolledTab) {
      return Consumer(
        builder: (context, ref, _) {
          final activeYearRange = ref.watch(
            academicYearsListProvider.select((async) {
              final years = async.asData?.value ?? [];
              if (years.isEmpty) return '';
              for (final y in years) {
                if (y.status.toLowerCase() == 'active') return y.yearRange;
              }
              return years.first.yearRange;
            }),
          );
          final syTitle = activeYearRange.isNotEmpty
              ? 'S.Y. $activeYearRange'
              : 'Active School Year';

          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.darkSurface2 : const Color(0xFFF1F5F9),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.school_outlined,
                      size: 48,
                      color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No Students in $syTitle',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    query.status.isNotEmpty || query.gradeLevel.isNotEmpty || query.section.isNotEmpty || query.search.isNotEmpty
                        ? 'No students match your selected filters in $syTitle.'
                        : 'There are no students enrolled in $syTitle yet.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                  if (widget.userRole != 'teacher') ...[
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _openModal(),
                          icon: const Icon(Icons.person_add_rounded, size: 18),
                          label: const Text('Add Student'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primaryGreen,
                            side: const BorderSide(color: AppColors.primaryGreen),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed: () => _applyViewTab(StudentViewTab.all),
                          icon: const Icon(Icons.people_alt_rounded, size: 18),
                          label: const Text('Enroll Existing Student (All Students)'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryGreen,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );
    }

    final hasActiveFilter = query.search.isNotEmpty ||
        query.gradeLevel.isNotEmpty ||
        query.section.isNotEmpty ||
        query.status.isNotEmpty ||
        query.schoolYear.isNotEmpty;

    return AppEmptyState(
      icon: Icons.person_search_rounded,
      title: hasActiveFilter ? 'No Matching Students' : 'No Students Found',
      subtitle: hasActiveFilter
          ? 'No student records match your selected filters. Try clearing filters or refining your search.'
          : 'No student records have been created yet.',
      actionLabel: hasActiveFilter ? 'Clear Filters' : null,
      onAction: hasActiveFilter
          ? () {
              _searchController.clear();
              if (_viewTab == StudentViewTab.enrolled) {
                ref.read(studentEnrolledSearchProvider.notifier).state = '';
              } else {
                ref.read(studentAllSearchProvider.notifier).state = '';
              }
              ref.read(studentQueryProvider.notifier).reset();
            }
          : null,
    );
  }

  Widget _buildError(String message) {
    return RefreshIndicator(
      color: AppColors.primaryGreen,
      onRefresh: () async {
        ref.invalidate(studentPageProvider);
        ref.invalidate(academicYearsListProvider);
        ref.invalidate(gradeLevelsListProvider);
        ref.invalidate(sectionsListProvider);
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight > 0 ? constraints.maxHeight : 300,
              ),
              child: AppErrorState.fromError(
                error: message,
                onRetry: () {
                  ref.invalidate(studentPageProvider);
                  ref.invalidate(academicYearsListProvider);
                  ref.invalidate(gradeLevelsListProvider);
                  ref.invalidate(sectionsListProvider);
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

// ================================================================
// EXTRACTED COMPONENTS
// ================================================================

class _StatusChip extends StatelessWidget {
  final String status;
  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bg = switch (status) {
      'Enrolled' => AppColors.primaryGreen.withValues(alpha: isDark ? 0.25 : 0.10),
      'Graduated' => Colors.blue.withValues(alpha: isDark ? 0.25 : 0.10),
      'Transferred' => Colors.orange.withValues(alpha: isDark ? 0.25 : 0.10),
      'Dropped' => Colors.red.withValues(alpha: isDark ? 0.25 : 0.10),
      _ => isDark ? AppColors.darkSurface2 : Colors.grey.shade200,
    };

    final fg = switch (status) {
      'Enrolled' => isDark ? Colors.green.shade300 : AppColors.primaryGreen,
      'Graduated' => isDark ? Colors.blue.shade300 : Colors.blue.shade700,
      'Transferred' => isDark ? Colors.orange.shade300 : Colors.orange.shade800,
      'Dropped' => isDark ? Colors.red.shade300 : Colors.red.shade700,
      _ => isDark ? AppColors.darkTextPrimary : Colors.grey.shade700,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          status,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            color: fg,
            fontWeight: FontWeight.w600,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}



// ============================================================
// BULK ENROLLMENT MODAL DIALOG
// ============================================================
class BulkEnrollDialog extends ConsumerStatefulWidget {
  final List<int> studentIds;
  final VoidCallback onSuccess;

  const BulkEnrollDialog({
    super.key,
    required this.studentIds,
    required this.onSuccess,
  });

  @override
  ConsumerState<BulkEnrollDialog> createState() => _BulkEnrollDialogState();
}

class _BulkEnrollDialogState extends ConsumerState<BulkEnrollDialog> {
  final _formKey = GlobalKey<FormState>();
  int? _selectedAcademicYearId;
  int? _selectedGradeLevel;
  int? _selectedSectionId;
  String? _trackStrand;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.invalidate(academicYearsListProvider);
        ref.invalidate(gradeLevelsListProvider);
        ref.invalidate(sectionsListProvider);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final yearsAsync = ref.watch(academicYearsListProvider);
    final gradeLevelsAsync = ref.watch(gradeLevelsListProvider);
    final sectionsAsync = ref.watch(sectionsListProvider);

    final years = yearsAsync.value ?? [];
    final allGrades =
        List<GradeLevelModel>.from(gradeLevelsAsync.value ?? [])
          ..sort((a, b) => a.level.compareTo(b.level));
    final allSections = sectionsAsync.value ?? [];

    // 1. Determine active/effective Academic Year
    final activeYears =
        years.where((y) => y.status.toLowerCase() == 'active').toList();
    final defaultYearId = (activeYears.isNotEmpty
        ? activeYears.last
        : (years.isNotEmpty ? years.last : null))?.id;

    final effectiveYearId = _selectedAcademicYearId != null &&
            years.any((y) => y.id == _selectedAcademicYearId)
        ? _selectedAcademicYearId
        : defaultYearId;

    if (_selectedAcademicYearId != effectiveYearId && effectiveYearId != null) {
      _selectedAcademicYearId = effectiveYearId;
    }

    // 2. Determine available Grade Levels for the selected Academic Year
    final sectionsInYear = effectiveYearId != null
        ? allSections.where((s) => s.academicYearId == effectiveYearId).toList()
        : <SectionModel>[];

    List<GradeLevelModel> availableGrades;
    if (sectionsInYear.isNotEmpty) {
      final gradesInYear = sectionsInYear.map((s) => s.gradeLevel).toSet();
      availableGrades =
          allGrades.where((g) => gradesInYear.contains(g.level)).toList();
      if (availableGrades.isEmpty) {
        availableGrades = allGrades;
      }
    } else {
      availableGrades = allGrades;
    }

    // 3. Determine effective Grade Level
    int? effectiveGradeLevel;
    if (_selectedGradeLevel != null &&
        availableGrades.any((g) => g.level == _selectedGradeLevel)) {
      effectiveGradeLevel = _selectedGradeLevel;
    } else {
      effectiveGradeLevel = availableGrades.any((g) => g.level == 7)
          ? 7
          : (availableGrades.isNotEmpty ? availableGrades.first.level : null);
      _selectedGradeLevel = effectiveGradeLevel;
    }

    // 4. Determine available Sections
    final filteredSections =
        (effectiveYearId != null && effectiveGradeLevel != null)
            ? allSections
                .where((sec) =>
                    sec.academicYearId == effectiveYearId &&
                    sec.gradeLevel == effectiveGradeLevel)
                .toList()
            : <SectionModel>[];
    filteredSections.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );

    // 5. Determine effective Section
    int? effectiveSectionId;
    if (_selectedSectionId != null &&
        filteredSections.any((s) => s.id == _selectedSectionId)) {
      effectiveSectionId = _selectedSectionId;
    } else {
      effectiveSectionId = null;
      _selectedSectionId = null;
    }

    return AlertDialog(
      title: Text('Bulk Enroll ${widget.studentIds.length} Students'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          child: (yearsAsync.isLoading ||
                  gradeLevelsAsync.isLoading ||
                  sectionsAsync.isLoading)
              ? const Padding(
                  padding: EdgeInsets.all(AppSizes.p24),
                  child: Center(child: CircularProgressIndicator()),
                )
              : Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Academic Year
                      DropdownButtonFormField<int>(
                        key: ValueKey('bulk_enroll_ay_$effectiveYearId'),
                        initialValue: effectiveYearId,
                        decoration: const InputDecoration(
                          labelText: 'Academic Year',
                          prefixIcon: Icon(Icons.calendar_today),
                          border: OutlineInputBorder(),
                        ),
                        items: years
                            .map(
                              (y) => DropdownMenuItem<int>(
                                value: y.id,
                                child: Text(y.yearRange),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          ref.invalidate(academicYearsListProvider);
                          ref.invalidate(sectionsListProvider);
                          ref.invalidate(gradeLevelsListProvider);
                          setState(() {
                            _selectedAcademicYearId = val;
                            final yearSecs = val != null
                                ? allSections.where((s) => s.academicYearId == val).toList()
                                : <SectionModel>[];
                            final validGrades = yearSecs.isNotEmpty
                                ? allGrades
                                    .where((g) => yearSecs.any((s) => s.gradeLevel == g.level))
                                    .toList()
                                : allGrades;
                            if (!validGrades.any((g) => g.level == _selectedGradeLevel)) {
                              _selectedGradeLevel = validGrades.any((g) => g.level == 7)
                                  ? 7
                                  : (validGrades.isNotEmpty ? validGrades.first.level : null);
                            }
                            _selectedSectionId = null;
                            if (_selectedGradeLevel != null && _selectedGradeLevel! < 11) {
                              _trackStrand = null;
                            }
                          });
                        },
                        validator: (v) => (v == null && effectiveYearId == null)
                            ? 'Academic year is required.'
                            : null,
                      ),
                      const SizedBox(height: AppSizes.p16),

                      // Grade Level
                      DropdownButtonFormField<int>(
                        key: ValueKey('bulk_enroll_grade_${effectiveYearId}_$effectiveGradeLevel'),
                        initialValue: effectiveGradeLevel,
                        decoration: const InputDecoration(
                          labelText: 'Grade Level',
                          prefixIcon: Icon(Icons.grade),
                          border: OutlineInputBorder(),
                        ),
                        items: availableGrades
                            .map(
                              (g) => DropdownMenuItem<int>(
                                value: g.level,
                                child: Text(g.name),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          setState(() {
                            _selectedGradeLevel = val;
                            _selectedSectionId = null;
                            if (val != null && val < 11) {
                              _trackStrand = null;
                            }
                          });
                        },
                        validator: (v) => (v == null && effectiveGradeLevel == null)
                            ? 'Grade level is required.'
                            : null,
                      ),
                      const SizedBox(height: AppSizes.p16),

                      // Section
                      DropdownButtonFormField<int>(
                        key: ValueKey(
                            'bulk_enroll_sec_${effectiveYearId}_${effectiveGradeLevel}_$effectiveSectionId'),
                        initialValue: effectiveSectionId,
                        decoration: InputDecoration(
                          labelText: 'Section',
                          prefixIcon: const Icon(Icons.segment),
                          border: const OutlineInputBorder(),
                          hintText: filteredSections.isEmpty
                              ? 'No sections available'
                              : 'Select section',
                        ),
                        items: filteredSections
                            .map(
                              (s) => DropdownMenuItem<int>(
                                value: s.id,
                                child: Text(s.name),
                              ),
                            )
                            .toList(),
                        onChanged: filteredSections.isEmpty
                            ? null
                            : (val) =>
                                setState(() => _selectedSectionId = val),
                        validator: (v) => (v == null && effectiveSectionId == null)
                            ? 'Section is required.'
                            : null,
                      ),

                      // Track & Strand for SHS
                      if (effectiveGradeLevel != null &&
                          effectiveGradeLevel >= 11) ...[
                        const SizedBox(height: AppSizes.p16),
                        AppTextField(
                          key: ValueKey('bulk_enroll_strand_$effectiveGradeLevel'),
                          initialValue: _trackStrand,
                          label: 'Track & Strand (for SHS)',
                          prefixIcon: Icons.school_outlined,
                          onChanged: (val) =>
                              _trackStrand = val.trim().isEmpty ? null : val.trim(),
                        ),
                      ],
                    ],
                  ),
                ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(
            'CANCEL',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        SizedBox(
          width: 150,
          child: PrimaryButton(
            label: 'ENROLL',
            isLoading: _isLoading,
            onPressed: _handleSubmit,
          ),
        ),
      ],
    );
  }

  Future<void> _handleSubmit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      await ref
          .read(studentMutationProvider.notifier)
          .bulkEnroll(
            studentIds: widget.studentIds,
            academicYearId: _selectedAcademicYearId!,
            gradeLevel: _selectedGradeLevel!,
            sectionId: _selectedSectionId!,
            trackStrand: _trackStrand,
          );
      if (!mounted) return;
      Navigator.pop(context);
      widget.onSuccess();
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(
        context,
        'Bulk Enrollment Failed',
        'Failed to bulk enroll: $e',
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }
}
