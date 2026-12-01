import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_sizes.dart';
import '../../../core/utils/download_service.dart';
import '../../../domain/entities/report_models.dart';
import '../../shared/buttons/primary_button.dart';
import '../../providers/reports_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/auth_provider.dart';
import '../../shared/dialogs/file_save_preview_dialog.dart';
import '../../shared/dialogs/success_dialog.dart';
import '../../shared/dialogs/error_dialog.dart';
import '../documents/widgets/student_profile_modal.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../shared/widgets/app_skeleton_loader.dart';
import '../../shared/widgets/app_error_state.dart';
import '../../shared/widgets/adaptive_side_sheet.dart';
import 'widgets/reports_skeleton_loader.dart';
import 'widgets/transparency_board_section.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  final String userRole;
  const ReportsScreen({super.key, required this.userRole});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  bool _isExporting = false;
  final ScrollController _scrollController = ScrollController();
  final ScrollController _tableHorizontalScrollController = ScrollController();
  final ScrollController _chartHorizontalScrollController = ScrollController();
  final ScrollController _gradeComplianceScrollController = ScrollController();
  final ScrollController _missingDocsScrollController = ScrollController();
  ProviderSubscription<String>? _tabListener;
  Timer? _pollingTimer;

  int _currentPage = 0;
  int _rowsPerPage = 10;
  int _selectedViewMode = 0; // 0: DepEd Transparency Board, 1: Document Compliance

  // Floating view mode toggle state
  final GlobalKey _toggleKey = GlobalKey();
  bool _isTabToggleVisible = true;
  double _lastScrollOffset = 0.0;
  double _toggleHeight = 48.0;
  double? _lastMeasuredToggleViewportWidth;

  // Search FocusNode for tap-outside unfocus
  final FocusNode _searchFocusNode = FocusNode();

  // Table search & sort state
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _sortColumn;
  bool _sortAscending = true;

  // Performance cache for compliance table to avoid re-filtering & re-sorting on every frame
  List<ReportStudent> _cachedFilteredStudents = const [];
  String _lastFilterCacheKey = '';


  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      // Initial fetch
      _refreshData();

      // Setup tab listener
      _tabListener = ref.listenManual<String>(activeTabProvider, (
        previous,
        next,
      ) {
        if (!mounted) return;
        if (previous == 'Reports' || next == 'Reports') {
          if (_scrollController.hasClients) {
            _scrollController.jumpTo(0.0);
          }
          setState(() {
            _isTabToggleVisible = true;
            _lastScrollOffset = 0.0;
            _rowsPerPage = 10;
            _currentPage = 0;
            _searchQuery = '';
            _searchController.clear();
          });
        }
      });

      // Polling every 5 seconds
      _pollingTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (mounted &&
            ref.read(authProvider).value != null &&
            ref.read(activeTabProvider) == 'Reports') {
          _refreshData();
        }
      });
    });
  }

  void _refreshData() {
    ref.invalidate(reportStatsProvider);
    ref.invalidate(academicYearsProvider);
    ref.invalidate(yearlyComparisonProvider);
    ref.invalidate(storageStatsProvider);
    ref.invalidate(transparencyBoardProvider);
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    _tabListener?.close();
    _scrollController.dispose();
    _tableHorizontalScrollController.dispose();
    _chartHorizontalScrollController.dispose();
    _gradeComplianceScrollController.dispose();
    _missingDocsScrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  // â”€â”€ Excel Export â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  Future<void> _handleExportExcel(ReportStats data) async {
    setState(() => _isExporting = true);
    try {
      final yearId = ref.read(selectedAcademicYearIdProvider);
      final years = ref.read(academicYearsProvider).asData?.value ?? [];
      final yearLabel = yearId != null
          ? years
                .firstWhere(
                  (y) => y.id == yearId,
                  orElse: () =>
                      AcademicYear(id: 0, yearRange: 'Selected', status: ''),
                )
                .yearRange
          : 'All Years';

      final gradeLevel = ref.read(selectedGradeLevelProvider);
      final sectionId = ref.read(selectedSectionIdProvider);
      final status = ref.read(selectedStatusFilterProvider);

      // Fetch backend-generated Excel (.xlsx) bytes
      final bytes = await ref
          .read(reportRepositoryProvider)
          .downloadComplianceReportExcel(
            academicYearId: yearId,
            gradeLevel: gradeLevel,
            sectionId: sectionId,
            status: status,
          );
      final defaultFileName =
          'TIS_RMS_Report_${yearLabel.replaceAll('-', '_')}_${DateTime.now().millisecondsSinceEpoch}.xlsx';

      if (!mounted) return;
      setState(() => _isExporting = false);

      // Construct the sheets for the preview
      final summarySheet = SheetPreviewData(
        sheetName: 'Summary',
        headers: ['', ''],
        rows: [
          ['STUDENT STATISTICS', ''],
          ['Student Status', 'Total Count'],
          ['Active (Enrolled)', data.studentCounts.active.toString()],
          ['Dropouts (Dropped)', data.studentCounts.dropped.toString()],
          [
            'Transferees (Transferred)',
            data.studentCounts.transferee.toString(),
          ],
          ['Graduated', data.studentCounts.graduated.toString()],
          ['', ''],
          ['MISSING DOCUMENTS PER REQUIREMENT TYPE', ''],
          ['Document Type', 'Missing Count'],
          ...data.missingDocsBreakdown.map((e) => [e.name, e.count.toString()]),
        ],
      );

      final masterlistSheet = SheetPreviewData(
        sheetName: 'Student Compliance List',
        headers: [
          '#',
          'LRN',
          'Name',
          'Grade & Section',
          'Status',
          'Missing Count',
        ],
        maxPreviewRows: 30,
        rows: data.students.asMap().entries.map((e) {
          final i = e.key;
          final s = e.value;
          final grSec = [
            if (s.gradeLevel != null) 'Grade ${s.gradeLevel}',
            if (s.sectionName != null && s.sectionName!.isNotEmpty) s.sectionName!,
          ].join(' - ');
          return [
            '${i + 1}',
            s.lrn,
            s.fullName,
            grSec.isNotEmpty ? grSec : 'N/A',
            s.status,
            s.missingCount.toString(),
          ];
        }).toList(),
      );

      // Show preview dialog before actual save
      String? savedPath;
      final saved = await showFileSavePreviewDialog(
        context,
        fileName: defaultFileName,
        fileType: SaveFileType.excel,
        fileBytes: bytes,
        previewRows: [
          FilePreviewRow('School Year', yearLabel),
          FilePreviewRow('Students', data.students.length.toString()),
        ],
        sheets: [summarySheet, masterlistSheet],
        onSave: (resolvedName) async {
          savedPath = await _saveExcelFile(bytes, resolvedName);
        },
      );

      if (saved == true && savedPath != null && mounted) {
        showSuccessDialog(
          context,
          title: 'Export Successful',
          message: 'Report has been exported to Excel (.xlsx) successfully.',
          filePath: savedPath,
        );
      }
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(
        context,
        'Export Failed',
        e.toString().replaceFirst('Exception: ', ''),
      );
      setState(() => _isExporting = false);
    }
  }

  Future<String?> _saveExcelFile(List<int> bytes, String fileName) async {
    if (Platform.isWindows) {
      final savePath = await FilePicker.saveFile(
        dialogTitle: 'Save Report As Excel...',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'xls'],
      );
      if (savePath == null) return null;
      final file = File(savePath);
      await file.writeAsBytes(bytes);
      return file.path;
    } else {
      return await DownloadService.saveBytes(
        bytes: bytes,
        fileName: fileName,
      );
    }
  }

  // â”€â”€ Print Compliance Report Dialog â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  @override
  Widget build(BuildContext context) {
    final statsAsync = ref.watch(reportStatsProvider);

    final isAndroid = Theme.of(context).platform == TargetPlatform.android || (!kIsWeb && Platform.isAndroid);

    final viewportWidth = MediaQuery.sizeOf(context).width;
    if (_toggleHeight <= 0 || _lastMeasuredToggleViewportWidth != viewportWidth) {
      _lastMeasuredToggleViewportWidth = viewportWidth;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final renderBox = _toggleKey.currentContext?.findRenderObject() as RenderBox?;
        if (renderBox != null && renderBox.hasSize) {
          final height = renderBox.size.height;
          if (height > 0 && (_toggleHeight - height).abs() > 1.0) {
            setState(() {
              _toggleHeight = height;
            });
          }
        }
      });
    }

    return KeyedSubtree(
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          if (_searchFocusNode.hasFocus) {
            _searchFocusNode.unfocus();
          } else {
            FocusScope.of(context).unfocus();
          }
        },
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor: Colors.transparent,
          body: SafeArea(
            child: NotificationListener<ScrollNotification>(
              onNotification: (ScrollNotification notification) {
                if (notification.depth != 0) return false;
                if (notification.metrics.axis != Axis.vertical) return false;

                final currentOffset = notification.metrics.pixels;
                final delta = currentOffset - _lastScrollOffset;

                // Always show at top of scroll view
                if (currentOffset <= 10) {
                  if (!_isTabToggleVisible) {
                    setState(() => _isTabToggleVisible = true);
                  }
                } else if (delta > 8) {
                  // Scrolling down: hide toggle
                  if (_isTabToggleVisible) {
                    setState(() => _isTabToggleVisible = false);
                  }
                } else if (delta < -8) {
                  // Scrolling up a little: show toggle
                  if (!_isTabToggleVisible) {
                    setState(() => _isTabToggleVisible = true);
                  }
                }

                _lastScrollOffset = currentOffset;
                return false;
              },
              child: Stack(
                children: [
                  Positioned.fill(
                    child: RefreshIndicator(
                      edgeOffset: _toggleHeight + (isAndroid ? 14 : 16),
                      onRefresh: () async {
                        ref.invalidate(reportStatsProvider);
                        ref.invalidate(academicYearsProvider);
                        ref.invalidate(yearlyComparisonProvider);
                        ref.invalidate(storageStatsProvider);
                        ref.invalidate(transparencyBoardProvider);
                      },
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        physics: const AlwaysScrollableScrollPhysics(),
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: EdgeInsets.fromLTRB(
                          isAndroid ? 14 : 16,
                          _toggleHeight + (isAndroid ? 18 : 20),
                          isAndroid ? 14 : 16,
                          isAndroid ? 14 : 16,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [

                if (_selectedViewMode == 0) ...[
                  const TransparencyBoardSection(),
                  const SizedBox(height: 14),
                ],

                if (_selectedViewMode == 1) ...[
                  statsAsync.when(
                    skipLoadingOnReload: true,
                    loading: () => const ReportsComplianceSkeletonLoader(),
                    error: (err, st) => Center(
                      child: AppErrorState.fromError(
                        error: err,
                        onRetry: () => ref.invalidate(reportStatsProvider),
                      ),
                    ),
                    data: (data) => LayoutBuilder(
                      builder: (context, constraints) {
                        final isWindowsApp =
                            Theme.of(context).platform == TargetPlatform.windows
                                ? constraints.maxWidth >= 720
                                : (!isAndroid && constraints.maxWidth >= 850);

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildComplianceHeader(context, data),
                            const SizedBox(height: 10),

                            // 1. Filter Panel (collapsible) - hidden on Android
                            if (!isAndroid) ...[
                              _buildFilterPanel(context),
                              const SizedBox(height: 10),
                            ],

                            // 2. Focused Compliance KPI Cards (Bento on Windows, normal responsive grid on mobile)
                            _buildMetricsGrid(data, isWindowsApp: isWindowsApp),
                            const SizedBox(height: 12),

                            // 3. Analytics Bento Block 1: Grade Compliance & Missing Requirements Breakdown
                            if (isWindowsApp)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    flex: 5,
                                    child: _buildGradeComplianceChart(
                                      data.students,
                                      isDesktop: true,
                                    ),
                                  ),
                                  const SizedBox(width: AppSizes.p20),
                                  Expanded(
                                    flex: 5,
                                    child: _buildMissingDocsChart(
                                      data.missingDocsBreakdown,
                                      isDesktop: true,
                                    ),
                                  ),
                                ],
                              )
                            else
                              Column(
                                children: [
                                  _buildGradeComplianceChart(
                                    data.students,
                                    isDesktop: false,
                                  ),
                                  const SizedBox(height: AppSizes.p16),
                                  _buildMissingDocsChart(
                                    data.missingDocsBreakdown,
                                    isDesktop: false,
                                  ),
                                ],
                              ),
                            const SizedBox(height: 14),

                            // 4. Analytics Bento Block 2: Status Breakdown & Historical Trends
                            if (isWindowsApp)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    flex: 4,
                                    child: _buildStatusDonutChart(
                                      data.studentCounts,
                                      isDesktop: true,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    flex: 6,
                                    child: _buildYearlyComparisonChart(
                                      isDesktop: true,
                                    ),
                                  ),
                                ],
                              )
                            else
                              Column(
                                children: [
                                  _buildStatusDonutChart(
                                    data.studentCounts,
                                    isDesktop: false,
                                  ),
                                  const SizedBox(height: 12),
                                  _buildYearlyComparisonChart(isDesktop: false),
                                ],
                              ),
                            const SizedBox(height: 14),

                            // 5. Interactive Student Compliance Table (Full Width)
                            _buildComplianceTable(data),
                          ],
                        );
                      },
                    ),
                  ),
                ],
                const SizedBox(height: AppSizes.p48),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Floating View Mode Toggle (DepEd Board / Compliance)
                  Positioned(
                    top: isAndroid ? 8 : 10,
                    left: isAndroid ? 14 : 16,
                    right: isAndroid ? 14 : 16,
                    child: AnimatedSlide(
                      offset: _isTabToggleVisible ? Offset.zero : const Offset(0, -1.4),
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeInOutCubic,
                      child: AnimatedOpacity(
                        opacity: _isTabToggleVisible ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeInOut,
                        child: IgnorePointer(
                          ignoring: !_isTabToggleVisible,
                          child: _buildViewModeToggle(),
                        ),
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


  Widget _buildViewModeToggle() {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final tabs = [
      (
        index: 0,
        title: 'DepEd Transparency Board',
        shortTitle: 'DepEd Board',
        subtitle: 'Enrollment, Dropouts & 4Ps Equity',
        icon: Icons.account_balance_rounded,
        accentColor: AppColors.primaryGreen,
      ),
      (
        index: 1,
        title: 'Document Compliance',
        shortTitle: 'Compliance',
        subtitle: 'Student Records & Requirements',
        icon: Icons.fact_check_rounded,
        accentColor: const Color(0xFF0284C7),
      ),
    ];

    void onSelectTab(int index) {
      if (_selectedViewMode == index) return;
      HapticFeedback.selectionClick();
      setState(() {
        _selectedViewMode = index;
        _rowsPerPage = 10;
        _currentPage = 0;
        _isTabToggleVisible = true;
      });
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0.0);
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 780;
        final isMobile = constraints.maxWidth < 560;

        return Container(
          key: _toggleKey,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurfaceCard : Colors.white,
            borderRadius: BorderRadius.circular(AppSizes.radiusLarge),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: tabs.map((tab) {
              final isSelected = _selectedViewMode == tab.index;

              return Expanded(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => onSelectTab(tab.index),
                    borderRadius: BorderRadius.circular(10),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeInOut,
                      padding: EdgeInsets.symmetric(
                        horizontal: isCompact ? 6 : 14,
                        vertical: isCompact ? 7 : 7,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected ? tab.accentColor : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: isSelected
                            ? [
                                BoxShadow(
                                  color: tab.accentColor.withValues(alpha: 0.32),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            tab.icon,
                            size: isCompact ? 18 : 20,
                            color: isSelected
                                ? Colors.white
                                : (isDark
                                    ? AppColors.darkTextSecondary
                                    : AppColors.textSecondary),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: isCompact
                                  ? CrossAxisAlignment.center
                                  : CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  isMobile
                                      ? tab.shortTitle
                                      : (isCompact ? tab.shortTitle : tab.title),
                                  style: TextStyle(
                                    fontSize: isMobile ? 12 : (isCompact ? 13 : 13.5),
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                    color: isSelected
                                        ? Colors.white
                                        : (isDark
                                            ? AppColors.darkTextPrimary
                                            : AppColors.textPrimary),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (!isCompact) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    tab.subtitle,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.normal,
                                      color: isSelected
                                          ? Colors.white.withValues(alpha: 0.88)
                                          : (isDark
                                              ? AppColors.darkTextSecondary
                                              : AppColors.textSecondary),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        );
      },
    );
  }

  Widget _buildExportExcelButton(ReportStats data, {bool isCompact = false}) {
    return Tooltip(
      message: 'Download full compliance summary & student masterlist (.xlsx)',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _isExporting ? null : () => _handleExportExcel(data),
          borderRadius: BorderRadius.circular(8),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: isCompact ? 40 : null,
            padding: EdgeInsets.symmetric(
              horizontal: isCompact ? 12 : 16,
              vertical: isCompact ? 0 : 9,
            ),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  Color(0xFF166534), // Forest green
                  Color(0xFF15803D), // Emerald green
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF166534).withValues(alpha: 0.28),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_isExporting)
                  const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                else
                  const Icon(
                    Icons.table_view_rounded,
                    color: Colors.white,
                    size: 17,
                  ),
                const SizedBox(width: 8),
                Text(
                  _isExporting
                      ? 'Exporting...'
                      : (isCompact ? 'Export Excel' : 'Export Excel (.xlsx)'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildComplianceHeader(BuildContext context, ReportStats data) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isAndroid = Theme.of(context).platform == TargetPlatform.android || (!kIsWeb && Platform.isAndroid);
    final isDesktop = !isAndroid && MediaQuery.of(context).size.width > 900;

    final selectedYearId = ref.watch(selectedAcademicYearIdProvider);
    final yearsAsync = ref.watch(academicYearsProvider);
    String? currentYearLabel;
    if (selectedYearId != null) {
      final years = yearsAsync.asData?.value ?? [];
      final yr = years.firstWhere(
        (y) => y.id == selectedYearId,
        orElse: () => AcademicYear(id: 0, yearRange: '', status: ''),
      );
      if (yr.yearRange.isNotEmpty) currentYearLabel = yr.yearRange;
    }

    if (isDesktop) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0284C7).withValues(alpha: isDark ? 0.2 : 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.fact_check_rounded,
                    color: Color(0xFF0284C7),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              'Student Document Compliance & Analytics',
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                                color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (currentYearLabel != null) ...[
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: AppColors.primaryGreen.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: AppColors.primaryGreen.withValues(alpha: 0.3),
                                ),
                              ),
                              child: Text(
                                currentYearLabel,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primaryGreen,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Track document requirements, submission compliance, and export official reports',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: isDark ? AppColors.darkTextSecondary : Colors.grey.shade600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          _buildExportExcelButton(data),
        ],
      );
    }

    final selectedGrade = ref.watch(selectedGradeLevelProvider);
    final selectedSection = ref.watch(selectedSectionIdProvider);
    final selectedStatus = ref.watch(selectedStatusFilterProvider);
    final showOnlyMissingDocs = ref.watch(showOnlyMissingDocsProvider);

    int activeFilterCount = 0;
    if (selectedYearId != null) activeFilterCount++;
    if (selectedGrade != null) activeFilterCount++;
    if (selectedSection != null) activeFilterCount++;
    if (selectedStatus != null) activeFilterCount++;
    if (showOnlyMissingDocs) activeFilterCount++;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF0284C7).withValues(alpha: isDark ? 0.2 : 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.fact_check_rounded,
                color: Color(0xFF0284C7),
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Document Compliance',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    'Student requirements & submissions',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: isDark ? AppColors.darkTextSecondary : Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSizes.p12),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 40,
                child: OutlinedButton.icon(
                  onPressed: () => _showComplianceFilterModal(context),
                  icon: const Icon(Icons.filter_list_rounded, size: 16),
                  label: Text(
                    activeFilterCount > 0 ? 'Filter ($activeFilterCount)' : 'Filter',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                    visualDensity: VisualDensity.compact,
                    alignment: Alignment.center,
                    foregroundColor: activeFilterCount > 0
                        ? AppColors.primaryGreen
                        : (isDark ? AppColors.darkTextPrimary : AppColors.textPrimary),
                    side: BorderSide(
                      color: activeFilterCount > 0
                          ? AppColors.primaryGreen
                          : (isDark ? AppColors.darkBorder : Colors.grey.shade300),
                      width: activeFilterCount > 0 ? 1.5 : 1,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildExportExcelButton(data, isCompact: true),
            ),
          ],
        ),
      ],
    );
  }

  // â”€â”€ Filter Panel (collapsible) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  Widget _buildFilterPanel(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final yearsAsync = ref.watch(academicYearsProvider);
        final selectedYearId = ref.watch(selectedAcademicYearIdProvider);

        final selectedGrade = ref.watch(selectedGradeLevelProvider);
        final selectedSection = ref.watch(selectedSectionIdProvider);
        final selectedStatus = ref.watch(selectedStatusFilterProvider);
        final sections = ref.watch(filteredSectionsProvider);
        final showOnlyMissingDocs = ref.watch(showOnlyMissingDocsProvider);
        final isExpanded = ref.watch(filterPanelExpandedProvider);

    void resetAllFilters() {
      HapticFeedback.lightImpact();
      ref.read(selectedAcademicYearIdProvider.notifier).select(null);
      ref.read(selectedGradeLevelProvider.notifier).state = null;
      ref.read(selectedSectionIdProvider.notifier).state = null;
      ref.read(selectedStatusFilterProvider.notifier).state = null;
      ref.read(showOnlyMissingDocsProvider.notifier).state = false;
      setState(() => _currentPage = 0);
    }

    // Build active filter summary chips with 1-click onClear callbacks
    final List<({String label, VoidCallback onClear})> activeFilterItems = [];
    if (selectedYearId != null) {
      final years = yearsAsync.asData?.value ?? [];
      final yr = years.firstWhere(
        (y) => y.id == selectedYearId,
        orElse: () => AcademicYear(id: 0, yearRange: 'S.Y.', status: ''),
      );
      activeFilterItems.add((
        label: yr.yearRange,
        onClear: () {
          ref.read(selectedAcademicYearIdProvider.notifier).select(null);
          ref.read(selectedSectionIdProvider.notifier).state = null;
          setState(() => _currentPage = 0);
        },
      ));
    }
    if (selectedGrade != null) {
      activeFilterItems.add((
        label: 'Grade $selectedGrade',
        onClear: () {
          ref.read(selectedGradeLevelProvider.notifier).state = null;
          ref.read(selectedSectionIdProvider.notifier).state = null;
          setState(() => _currentPage = 0);
        },
      ));
    }
    if (selectedSection != null) {
      if (sections.isNotEmpty) {
        final sec = sections.firstWhere(
          (s) => (s['id'] as num).toInt() == selectedSection,
          orElse: () => {},
        );
        if (sec.isNotEmpty) {
          activeFilterItems.add((
            label: sec['name'] as String,
            onClear: () {
              ref.read(selectedSectionIdProvider.notifier).state = null;
              setState(() => _currentPage = 0);
            },
          ));
        }
      }
    }
    if (selectedStatus != null) {
      activeFilterItems.add((
        label: selectedStatus,
        onClear: () {
          ref.read(selectedStatusFilterProvider.notifier).state = null;
          setState(() => _currentPage = 0);
        },
      ));
    }
    if (showOnlyMissingDocs) {
      activeFilterItems.add((
        label: 'Missing Only',
        onClear: () {
          ref.read(showOnlyMissingDocsProvider.notifier).state = false;
          setState(() => _currentPage = 0);
        },
      ));
    }

    final hasActiveFilters = activeFilterItems.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(AppSizes.radiusLarge),
        border: Border.all(
          color: hasActiveFilters
              ? AppColors.primaryGreen.withValues(alpha: isDark ? 0.4 : 0.3)
              : (isDark ? AppColors.darkBorder : Colors.grey.shade200),
          width: hasActiveFilters ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Collapsible Header ──
          InkWell(
            borderRadius: isExpanded
                ? const BorderRadius.vertical(
                    top: Radius.circular(AppSizes.radiusLarge),
                  )
                : BorderRadius.circular(AppSizes.radiusLarge),
            onTap: () {
              if (MediaQuery.of(context).size.width <= 900) {
                _showComplianceFilterModal(context);
              } else {
                ref.read(filterPanelExpandedProvider.notifier).state = !isExpanded;
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSizes.p16,
                vertical: 12,
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: (hasActiveFilters ? AppColors.primaryGreen : Colors.grey)
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.filter_list_rounded,
                      color: hasActiveFilters
                          ? AppColors.primaryGreen
                          : (isDark ? Colors.white70 : Colors.grey.shade700),
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Filters',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14.5,
                      color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                    ),
                  ),
                  if (hasActiveFilters) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.primaryGreen.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '\${activeFilterItems.length} active',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primaryGreen,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 12),
                  // Active filter chips (shown when collapsed) with 1-click removal
                  if (!isExpanded && hasActiveFilters) ...[
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: activeFilterItems.map((item) {
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Chip(
                                label: Text(item.label, style: const TextStyle(fontSize: 11.5)),
                                onDeleted: item.onClear,
                                deleteIcon: const Icon(Icons.close_rounded, size: 14),
                                deleteIconColor: AppColors.primaryGreen,
                                backgroundColor: AppColors.primaryGreen.withValues(alpha: 0.1),
                                labelStyle: const TextStyle(
                                  color: AppColors.primaryGreen,
                                  fontWeight: FontWeight.w600,
                                ),
                                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  ] else if (!isExpanded && !hasActiveFilters) ...[
                    Text(
                      'No filters applied (showing all students)',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? AppColors.darkTextSecondary : Colors.grey.shade500,
                      ),
                    ),
                    const Spacer(),
                  ] else
                    const Spacer(),

                  if (hasActiveFilters) ...[
                    TextButton.icon(
                      onPressed: resetAllFilters,
                      icon: const Icon(Icons.restart_alt_rounded, size: 15),
                      label: const Text('Reset', style: TextStyle(fontSize: 12)),
                      style: TextButton.styleFrom(
                        foregroundColor: isDark ? Colors.red.shade300 : Colors.red.shade700,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],

                  Icon(
                    isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                    color: isDark ? AppColors.darkTextSecondary : Colors.grey.shade600,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),

          // ── Expandable Body ──
          AnimatedCrossFade(
            firstChild: const SizedBox.shrink(),
            secondChild: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Divider(
                  height: 1,
                  color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
                ),
                Padding(
                  padding: const EdgeInsets.all(AppSizes.p16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final wide = constraints.maxWidth > 800;
                          const spacing = AppSizes.p12;

                          final filterWidgets = [
                            // Dropdown 1: Academic Year
                            yearsAsync.when(
                              skipLoadingOnReload: true,
                              loading: () => const AppSkeletonLoader(height: 48, borderRadius: 8),
                              error: (e, st) => const SizedBox.shrink(),
                              data: (yearsList) {
                                final sortedYears = List<AcademicYear>.from(yearsList)
                                  ..sort((a, b) => b.yearRange.compareTo(a.yearRange));
                                return DropdownButtonFormField<int?>(
                                  isExpanded: true,
                                  initialValue: selectedYearId,
                                  decoration: _filterDecoration(
                                    'School Year',
                                    prefixIcon: Icons.calendar_month_rounded,
                                  ),
                                  items: [
                                    const DropdownMenuItem<int?>(
                                      value: null,
                                      child: Text('All Years'),
                                    ),
                                    ...sortedYears.map(
                                      (y) => DropdownMenuItem<int?>(
                                        value: y.id,
                                        child: Text(y.yearRange),
                                      ),
                                    ),
                                  ],
                                  onChanged: (val) {
                                    ref
                                        .read(
                                          selectedAcademicYearIdProvider
                                              .notifier,
                                        )
                                        .select(val);
                                    // Reset section
                                    ref
                                            .read(
                                              selectedSectionIdProvider
                                                  .notifier,
                                            )
                                            .state =
                                        null;
                                    setState(() => _currentPage = 0);
                                  },
                                );
                              },
                            ),
                            // Dropdown 2: Grade Level
                            DropdownButtonFormField<int?>(
                              isExpanded: true,
                              initialValue: selectedGrade,
                              decoration: _filterDecoration(
                                'Grade Level',
                                prefixIcon: Icons.school_rounded,
                              ),
                              items: const [
                                DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text('All Grades'),
                                ),
                                DropdownMenuItem<int?>(
                                  value: 7,
                                  child: Text('Grade 7'),
                                ),
                                DropdownMenuItem<int?>(
                                  value: 8,
                                  child: Text('Grade 8'),
                                ),
                                DropdownMenuItem<int?>(
                                  value: 9,
                                  child: Text('Grade 9'),
                                ),
                                DropdownMenuItem<int?>(
                                  value: 10,
                                  child: Text('Grade 10'),
                                ),
                                DropdownMenuItem<int?>(
                                  value: 11,
                                  child: Text('Grade 11'),
                                ),
                                DropdownMenuItem<int?>(
                                  value: 12,
                                  child: Text('Grade 12'),
                                ),
                              ],
                              onChanged: (val) {
                                ref
                                        .read(
                                          selectedGradeLevelProvider.notifier,
                                        )
                                        .state =
                                    val;
                                // Reset section
                                ref
                                        .read(
                                          selectedSectionIdProvider.notifier,
                                        )
                                        .state =
                                    null;
                                setState(() => _currentPage = 0);
                              },
                            ),
                            // Dropdown 3: Section (Dependent on selected year and optionally grade)
                            DropdownButtonFormField<int?>(
                              isExpanded: true,
                              initialValue: selectedSection,
                              decoration: _filterDecoration(
                                'Section',
                                prefixIcon: Icons.meeting_room_rounded,
                              ),
                              disabledHint: const Text('Pick a year first'),
                              items: selectedYearId == null
                                  ? null
                                  : [
                                      const DropdownMenuItem<int?>(
                                        value: null,
                                        child: Text('All Sections'),
                                      ),
                                      ...sections.map(
                                        (sec) => DropdownMenuItem<int?>(
                                          value: (sec['id'] as num).toInt(),
                                          child: Text(sec['name'] as String),
                                        ),
                                      ),
                                    ],
                              onChanged: selectedYearId == null
                                  ? null
                                  : (val) {
                                      ref
                                              .read(
                                                selectedSectionIdProvider
                                                    .notifier,
                                              )
                                              .state =
                                          val;
                                      setState(() => _currentPage = 0);
                                    },
                            ),
                            // Dropdown 4: Student Status
                            DropdownButtonFormField<String?>(
                              isExpanded: true,
                              initialValue: selectedStatus,
                              decoration: _filterDecoration(
                                'Status',
                                prefixIcon: Icons.badge_rounded,
                              ),
                              items: const [
                                DropdownMenuItem<String?>(
                                  value: null,
                                  child: Text('All Statuses'),
                                ),
                                DropdownMenuItem<String?>(
                                  value: 'Enrolled',
                                  child: Text('Active (Enrolled)'),
                                ),
                                DropdownMenuItem<String?>(
                                  value: 'Dropped',
                                  child: Text('Dropout (Dropped)'),
                                ),
                                DropdownMenuItem<String?>(
                                  value: 'Transferred',
                                  child: Text('Transferee'),
                                ),
                                DropdownMenuItem<String?>(
                                  value: 'Graduated',
                                  child: Text('Graduated'),
                                ),
                              ],
                              onChanged: (val) {
                                ref
                                        .read(
                                          selectedStatusFilterProvider.notifier,
                                        )
                                        .state =
                                    val;
                                setState(() => _currentPage = 0);
                              },
                            ),
                          ];

                          if (wide) {
                            final items = filterWidgets
                                .map((w) => Expanded(child: w))
                                .toList();
                            return Row(
                              children:
                                  items
                                      .expand(
                                        (w) => [
                                          w,
                                          const SizedBox(width: spacing),
                                        ],
                                      )
                                      .toList()
                                    ..removeLast(),
                            );
                          } else {
                            final items = filterWidgets
                                .map((w) => SizedBox(width: 170, child: w))
                                .toList();
                            return SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children:
                                    items
                                        .expand(
                                          (w) => [
                                            w,
                                            const SizedBox(width: spacing),
                                          ],
                                        )
                                        .toList()
                                      ..removeLast(),
                              ),
                            );
                          }
                        },
                      ),
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Switch(
                            value: showOnlyMissingDocs,
                            onChanged: (val) {
                              ref
                                  .read(
                                    showOnlyMissingDocsProvider.notifier,
                                  )
                                  .state =
                                  val;
                              setState(() => _currentPage = 0);
                            },
                            activeTrackColor: AppColors.primaryGreen,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Show only students who have missing documents',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                              ),
                            ),
                          ),
                          if (hasActiveFilters) ...[
                            OutlinedButton.icon(
                              onPressed: resetAllFilters,
                              icon: const Icon(Icons.restart_alt_rounded, size: 15),
                              label: const Text('Reset All', style: TextStyle(fontSize: 12.5)),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: isDark ? Colors.red.shade300 : Colors.red.shade700,
                                side: BorderSide(
                                  color: (isDark ? Colors.red.shade300 : Colors.red.shade700)
                                      .withValues(alpha: 0.4),
                                ),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          TextButton(
                            onPressed: () {
                              ref.read(filterPanelExpandedProvider.notifier).state = false;
                            },
                            child: const Text('Hide', style: TextStyle(fontSize: 12.5)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            crossFadeState: isExpanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 250),
          ),
        ],
      ),
    );
      },
    );
  }

  InputDecoration _filterDecoration(String label, {IconData? prefixIcon}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(
        fontSize: 12.5,
        color: isDark ? AppColors.darkTextSecondary : Colors.grey.shade700,
      ),
      prefixIcon: prefixIcon != null
          ? Icon(
              prefixIcon,
              size: 17,
              color: isDark ? AppColors.darkTextSecondary : Colors.grey.shade600,
            )
          : null,
      filled: true,
      fillColor: isDark ? AppColors.darkSurface2 : Colors.grey.shade50,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
        ),
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(10)),
        borderSide: BorderSide(color: AppColors.primaryGreen, width: 1.8),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    );
  }

  // ── KPI Cards: 4 Focused Compliance Metrics ─────────────────────────────
  Widget _buildMetricsGrid(ReportStats reportData, {required bool isWindowsApp}) {
    final students = reportData.students;
    final breakdown = reportData.missingDocsBreakdown;

    final compliantCount = students.where((s) => s.missingCount == 0).length;
    final withIssuesCount = students.where((s) => s.missingCount > 0).length;
    final totalMissing = breakdown.fold<int>(0, (a, b) => a + b.count);
    final complianceRate =
        students.isNotEmpty ? (compliantCount / students.length * 100) : 0.0;

    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (isWindowsApp) {
      // Bento Grid row for Windows Desktop App (Hero card + 3 supporting metric cards)
      return SizedBox(
        height: 156,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 3,
              child: _buildHeroComplianceCard(
                complianceRate: complianceRate,
                compliantCount: compliantCount,
                totalStudents: students.length,
                isDark: isDark,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              flex: 2,
              child: _buildPrimaryKpiCard(
                title: 'Complete Records',
                value: '$compliantCount',
                subtitle: 'All documents submitted',
                icon: Icons.check_circle_outline_rounded,
                color: AppColors.primaryGreen,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              flex: 2,
              child: _buildPrimaryKpiCard(
                title: 'Needs Follow-up',
                value: '$withIssuesCount',
                subtitle: 'Missing 1+ documents',
                icon: Icons.warning_amber_rounded,
                color: withIssuesCount == 0
                    ? AppColors.primaryGreen
                    : (isDark ? const Color(0xFFE5A663) : Colors.orange.shade800),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              flex: 2,
              child: _buildPrimaryKpiCard(
                title: 'Pending Docs',
                value: '$totalMissing',
                subtitle: 'Across ${breakdown.length} types',
                icon: Icons.description_outlined,
                color: totalMissing == 0
                    ? AppColors.primaryGreen
                    : (isDark ? const Color(0xFF90A4AE) : Colors.blueGrey.shade700),
              ),
            ),
          ],
        ),
      );
    } else {
      // Normal responsive grid for mobile (2 columns)
      return LayoutBuilder(
        builder: (ctx, constraints) {
          final isVeryNarrow = constraints.maxWidth < 340;
          return GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: isVeryNarrow ? 1.25 : 1.45,
            children: [
              _buildPrimaryKpiCard(
                title: 'Compliance Rate',
                value: '${complianceRate.toStringAsFixed(1)}%',
                subtitle: '$compliantCount / ${students.length} complete',
                icon: Icons.verified_outlined,
                color: complianceRate >= 80
                    ? AppColors.primaryGreen
                    : complianceRate >= 50
                        ? Colors.orange.shade700
                        : (isDark ? const Color(0xFFD67878) : Colors.red.shade700),
                progress: complianceRate / 100,
                isMobile: true,
              ),
              _buildPrimaryKpiCard(
                title: 'Complete',
                value: '$compliantCount',
                subtitle: 'All documents in',
                icon: Icons.check_circle_outline_rounded,
                color: AppColors.primaryGreen,
                isMobile: true,
              ),
              _buildPrimaryKpiCard(
                title: 'Needs Follow-up',
                value: '$withIssuesCount',
                subtitle: 'Missing documents',
                icon: Icons.warning_amber_rounded,
                color: withIssuesCount == 0
                    ? AppColors.primaryGreen
                    : (isDark ? const Color(0xFFE5A663) : Colors.orange.shade800),
                isMobile: true,
              ),
              _buildPrimaryKpiCard(
                title: 'Pending Docs',
                value: '$totalMissing',
                subtitle: '${breakdown.length} requirement types',
                icon: Icons.description_outlined,
                color: totalMissing == 0
                    ? AppColors.primaryGreen
                    : (isDark ? const Color(0xFF90A4AE) : Colors.blueGrey.shade700),
                isMobile: true,
              ),
            ],
          );
        },
      );
    }
  }

  /// Hero Bento KPI Card for Windows App
  Widget _buildHeroComplianceCard({
    required double complianceRate,
    required int compliantCount,
    required int totalStudents,
    required bool isDark,
  }) {
    final Color effectiveColor = complianceRate >= 80
        ? (isDark ? const Color(0xFF76BA8A) : AppColors.primaryGreen)
        : complianceRate >= 50
            ? (isDark ? const Color(0xFFE5A663) : Colors.orange.shade700)
            : (isDark ? const Color(0xFFD67878) : Colors.redAccent);

    final String statusLabel = complianceRate >= 80
        ? 'High'
        : complianceRate >= 50
            ? 'Moderate'
            : 'Action Needed';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceCard : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.darkSurface2
                      : AppColors.primaryGreen.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.verified_rounded,
                  size: 18,
                  color: effectiveColor,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Overall Compliance',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? AppColors.darkTextPrimary
                        : AppColors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurface2 : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
                    width: 0.8,
                  ),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: effectiveColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '${complianceRate.toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    color: effectiveColor,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (complianceRate / 100).clamp(0.0, 1.0),
                  minHeight: 6,
                  backgroundColor: isDark
                      ? AppColors.darkSurface2
                      : Colors.grey.shade100,
                  valueColor: AlwaysStoppedAnimation<Color>(effectiveColor),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$compliantCount of $totalStudents students complete',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Primary KPI card with neutral border and restrained accent color.
  Widget _buildPrimaryKpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    double? progress,
    bool isMobile = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Softer tones for dark mode
    final effectiveColor = isDark
        ? (color == AppColors.primaryGreen
            ? const Color(0xFF76BA8A)
            : color == Colors.orange || color == Colors.orange.shade700
                ? const Color(0xFFE5A663)
                : color == Colors.redAccent || color == Colors.red || color == Colors.red.shade600
                    ? const Color(0xFFD67878)
                    : color == Colors.blue
                        ? const Color(0xFF7EAAD8)
                        : color)
        : color;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 10 : 14,
        vertical: isMobile ? 10 : 12,
      ),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceCard : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(isMobile ? 5 : 6),
                decoration: BoxDecoration(
                  color: effectiveColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: isMobile ? 16 : 18, color: effectiveColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: isMobile ? 12 : 13,
                    fontWeight: FontWeight.w600,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: isMobile ? 22 : 28,
                    fontWeight: FontWeight.w800,
                    color: effectiveColor,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              if (progress != null) ...[
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress.clamp(0.0, 1.0),
                    minHeight: isMobile ? 4 : 5,
                    backgroundColor: isDark
                        ? AppColors.darkSurface2
                        : Colors.grey.shade100,
                    valueColor: AlwaysStoppedAnimation<Color>(effectiveColor),
                  ),
                ),
                const SizedBox(height: 3),
              ] else ...[
                const SizedBox(height: 2),
              ],
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: isMobile ? 10.5 : 11.5,
                  fontWeight: FontWeight.w500,
                  color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Missing Documents Breakdown Card ──────────────────────────────────────
  Widget _buildMissingDocsChart(
    List<MissingDocBreakdown> breakdown, {
    required bool isDesktop,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final totalMissingAll = breakdown.fold<int>(0, (sum, item) => sum + item.count);

    // Categorize by SHS (grade 11-12) vs JHS (grade 7-10)
    // The requirement name may contain grade info – we rely on the name for best-effort.
    // Since the backend doesn't yet return grade_level per requirement, we detect via
    // common keywords or a "SHS"/"JHS" prefix approach. Fall back to showing both tags.
    Widget levelBadge(String level, Color bg, Color fg) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        level,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: fg),
      ),
    );

    // Heuristic: if name contains 'Grade 11' or 'Grade 12' or 'SHS' → SHS; 'Grade 7–10' or 'JHS' → JHS; else both
    String detectLevel(String name) {
      final upper = name.toUpperCase();
      if (upper.contains('SHS') ||
          upper.contains('GRADE 11') ||
          upper.contains('GRADE 12')) {
        return 'SHS';
      }
      if (upper.contains('JHS') ||
          upper.contains('GRADE 7') ||
          upper.contains('GRADE 8') ||
          upper.contains('GRADE 9') ||
          upper.contains('GRADE 10')) {
        return 'JHS';
      }
      return 'ALL';
    }

    Widget buildMissingDocRow(MissingDocBreakdown item) {
      final pct = totalMissingAll > 0 ? (item.count / totalMissingAll).clamp(0.0, 1.0) : 0.0;
      final level = detectLevel(item.name);

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Level badge
              SizedBox(
                width: 36,
                child: level == 'SHS'
                    ? levelBadge(
                        'SHS',
                        isDark
                            ? AppColors.darkSurface2
                            : Colors.grey.shade100,
                        isDark ? AppColors.darkTextPrimary : Colors.grey.shade800,
                      )
                    : level == 'JHS'
                    ? levelBadge(
                        'JHS',
                        isDark
                            ? AppColors.darkSurface2
                            : Colors.grey.shade100,
                        isDark ? AppColors.darkTextPrimary : Colors.grey.shade800,
                      )
                    : levelBadge(
                        'ALL',
                        isDark ? AppColors.darkSurface2 : Colors.grey.shade100,
                        isDark
                            ? AppColors.darkTextSecondary
                            : Colors.grey.shade600,
                      ),
              ),
              const SizedBox(width: 8),
              // Name
              Expanded(
                child: Text(
                  item.name,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                  ),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
              const SizedBox(width: 8),
              // Count: (count of missing documents / overall total missing documents)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.darkSurface2
                      : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isDark
                        ? AppColors.darkBorder
                        : Colors.grey.shade300,
                    width: 0.8,
                  ),
                ),
                child: Text(
                  '${item.count} / $totalMissingAll',
                  style: TextStyle(
                    color: isDark
                        ? AppColors.darkTextSecondary
                        : AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // Slim underline progress bar
          LayoutBuilder(
            builder: (context, bc) => Stack(
              children: [
                Container(
                  height: 3.5,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkSurface2 : Colors.grey.shade200,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 600),
                  curve: Curves.easeOut,
                  height: 3.5,
                  width: bc.maxWidth * pct,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF76BA8A)
                        : AppColors.primaryGreen,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return Consumer(
      builder: (context, ref, _) {
        final isFilterExpanded =
            !isDesktop && ref.watch(missingDocsFilterExpandedProvider);

        return Container(
          width: double.infinity,
          height: isDesktop ? 300 : null,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: _cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
          // ── Section Header with show/hide ─────────────────────────────────
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Missing Documents',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'How many documents are missing from each requirement type.',
                      style: TextStyle(
                        color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // Show/Hide toggle
              if (!isDesktop)
                TextButton.icon(
                  onPressed: () =>
                      ref
                              .read(missingDocsFilterExpandedProvider.notifier)
                              .state =
                          !isFilterExpanded,
                  icon: Icon(
                    isFilterExpanded
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 16,
                    color: AppColors.primaryGreen,
                  ),
                  label: Text(
                    isFilterExpanded ? 'Hide' : 'Show',
                    style: const TextStyle(
                      color: AppColors.primaryGreen,
                      fontSize: 13,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: const BorderSide(
                        color: AppColors.primaryGreen,
                        width: 0.8,
                      ),
                    ),
                  ),
                ),
            ],
          ),

          if (isDesktop) const SizedBox(height: AppSizes.p24),

          // ── Expandable content ─────────────────────────────────────────────
          if (isDesktop)
            Expanded(
              child: breakdown.isEmpty
                  ? _emptyWidget(
                      'No missing document requirements found. Compliance is 100%!',
                    )
                  : ListView.separated(
                      controller: _missingDocsScrollController,
                      shrinkWrap: false,
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: breakdown.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 14),
                      itemBuilder: (context, index) =>
                          buildMissingDocRow(breakdown[index]),
                    ),
            )
          else
            AnimatedCrossFade(
              firstChild: const SizedBox.shrink(),
              secondChild: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: AppSizes.p24),
                  if (breakdown.isEmpty)
                    _emptyWidget(
                      'No missing document requirements found. Compliance is 100%!',
                    )
                  else
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: breakdown.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 14),
                      itemBuilder: (context, index) =>
                          buildMissingDocRow(breakdown[index]),
                    ),
                ],
              ),
              crossFadeState: isFilterExpanded
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              duration: const Duration(milliseconds: 250),
            ),
        ],
      ),
        );
      },
    );
  }

  // ── Missing Documents Hover Tooltip (Theme Responsive) ──────────────────────
  Widget _buildMissingDocsTooltip({
    required BuildContext context,
    required int missingCount,
    required String? missingRequirementsStr,
    required Widget child,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    InlineSpan richMessage;

    if (missingCount == 0 ||
        missingRequirementsStr == null ||
        missingRequirementsStr.trim().isEmpty) {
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
            text: 'All documents completed',
            style: TextStyle(
              color: isDark ? const Color(0xFF76BA8A) : Colors.green.shade700,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ],
      );
    } else {
      final rawList = missingRequirementsStr
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();

      final jhsDocs = rawList
          .where((d) => d.toUpperCase().startsWith('[JHS]'))
          .map((d) => d.replaceFirst(RegExp(r'^\[JHS\]\s*', caseSensitive: false), '').trim())
          .toList();
      final shsDocs = rawList
          .where((d) => d.toUpperCase().startsWith('[SHS]'))
          .map((d) => d.replaceFirst(RegExp(r'^\[SHS\]\s*', caseSensitive: false), '').trim())
          .toList();
      final otherDocs = rawList
          .where((d) =>
              !d.toUpperCase().startsWith('[JHS]') &&
              !d.toUpperCase().startsWith('[SHS]'))
          .map((d) => d.trim())
          .toList();

      final spanChildren = <InlineSpan>[
        TextSpan(
          text: 'Missing Documents ($missingCount):\n',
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
      }

      richMessage = TextSpan(children: spanChildren);
    }

    return Tooltip(
      richMessage: richMessage,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: isDark ? Colors.black45 : Colors.black.withValues(alpha: 0.12),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      preferBelow: false,
      child: child,
    );
  }

  Widget _buildRequirementGroupHeader(String title, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 6),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: isDark ? AppColors.darkTextSecondary : Colors.grey.shade700,
          letterSpacing: 0.3,
        ),
      ),
    );
  }

  Widget _buildMissingRequirementItem(String doc, bool isDark) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface2 : Colors.grey.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.cancel_outlined,
            size: 16,
            color: isDark ? const Color(0xFFD67878) : Colors.red.shade600,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              doc,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              'MISSING',
              style: TextStyle(
                color: Colors.red,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showMissingDocsBottomSheet(BuildContext context, ReportStudent student) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final missingCount = student.missingCount;
    final rawStr = student.missingRequirements ?? '';
    final rawList = rawStr
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final jhsDocs = rawList
        .where((d) => d.toUpperCase().startsWith('[JHS]'))
        .map((d) => d.replaceFirst(RegExp(r'^\[JHS\]\s*', caseSensitive: false), '').trim())
        .toList();
    final shsDocs = rawList
        .where((d) => d.toUpperCase().startsWith('[SHS]'))
        .map((d) => d.replaceFirst(RegExp(r'^\[SHS\]\s*', caseSensitive: false), '').trim())
        .toList();
    final otherDocs = rawList
        .where((d) =>
            !d.toUpperCase().startsWith('[JHS]') &&
            !d.toUpperCase().startsWith('[SHS]'))
        .toList();

    final isSideSheet = useWindowsRightSideSheet(context);
    showAdaptiveSideSheet<void>(
      context: context,
      width: 460,
      builder: (ctx) {
        return Container(
          constraints: isSideSheet
              ? null
              : BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.8,
                ),
          decoration: isSideSheet
              ? null
              : BoxDecoration(
                  color: isDark ? AppColors.darkSurfaceCard : Colors.white,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(20)),
                ),
          child: Column(
            mainAxisSize: isSideSheet ? MainAxisSize.max : MainAxisSize.min,
            children: [
              if (!isSideSheet)
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(top: 12, bottom: 8),
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white24 : Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                )
              else
                const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            student.fullName,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'LRN: ${student.lrn}  •  Grade ${student.gradeLevel ?? "N/A"} - ${student.sectionName ?? "N/A"}',
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                fit: isSideSheet ? FlexFit.tight : FlexFit.loose,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: missingCount == 0
                              ? (isDark ? const Color(0xFF76BA8A).withValues(alpha: 0.15) : Colors.green.shade50)
                              : (isDark ? const Color(0xFFD67878).withValues(alpha: 0.15) : Colors.red.shade50),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: missingCount == 0
                                ? (isDark ? const Color(0xFF76BA8A).withValues(alpha: 0.4) : Colors.green.shade200)
                                : (isDark ? const Color(0xFFD67878).withValues(alpha: 0.4) : Colors.red.shade200),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              missingCount == 0 ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
                              color: missingCount == 0 ? Colors.green.shade700 : Colors.red.shade700,
                              size: 24,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    missingCount == 0
                                        ? 'All Documents Completed'
                                        : '$missingCount Missing Mandatory Document${missingCount > 1 ? "s" : ""}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                      color: missingCount == 0 ? Colors.green.shade700 : Colors.red.shade700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    missingCount == 0
                                        ? 'All mandatory requirements for this student are complete.'
                                        : 'Required documents pending submission or verification.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (missingCount > 0) ...[
                        Text(
                          'MISSING REQUIREMENTS',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                            color: isDark ? AppColors.darkTextSecondary : Colors.grey.shade600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (jhsDocs.isNotEmpty) ...[
                          _buildRequirementGroupHeader('Junior High School (JHS)', isDark),
                          ...jhsDocs.map((doc) => _buildMissingRequirementItem(doc, isDark)),
                        ],
                        if (shsDocs.isNotEmpty) ...[
                          _buildRequirementGroupHeader('Senior High School (SHS)', isDark),
                          ...shsDocs.map((doc) => _buildMissingRequirementItem(doc, isDark)),
                        ],
                        if (otherDocs.isNotEmpty) ...[
                          _buildRequirementGroupHeader('General Requirements', isDark),
                          ...otherDocs.map((doc) => _buildMissingRequirementItem(doc, isDark)),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: SizedBox(
                    width: double.infinity,
                    child: PrimaryButton(
                      label: 'VIEW STUDENT PROFILE',
                      onPressed: () {
                        Navigator.pop(ctx);
                        showStudentProfileModal(
                          context,
                          studentId: student.id,
                          userRole: widget.userRole,
                          hideEnrollmentActions: true,
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showComplianceFilterModal(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSideSheet = useWindowsRightSideSheet(context);
    showAdaptiveSideSheet<void>(
      context: context,
      width: 460,
      builder: (ctx) {
        return Consumer(
          builder: (modalCtx, ref, _) {
            final yearsAsync = ref.watch(academicYearsProvider);
            final selectedYearId = ref.watch(selectedAcademicYearIdProvider);
            final selectedGrade = ref.watch(selectedGradeLevelProvider);
            final selectedSection = ref.watch(selectedSectionIdProvider);
            final selectedStatus = ref.watch(selectedStatusFilterProvider);
            final sections = ref.watch(filteredSectionsProvider);
            final showOnlyMissingDocs = ref.watch(showOnlyMissingDocsProvider);

            int activeCount = 0;
            if (selectedYearId != null) activeCount++;
            if (selectedGrade != null) activeCount++;
            if (selectedSection != null) activeCount++;
            if (selectedStatus != null) activeCount++;
            if (showOnlyMissingDocs) activeCount++;

            void resetAllFilters() {
              HapticFeedback.lightImpact();
              ref.read(selectedAcademicYearIdProvider.notifier).select(null);
              ref.read(selectedGradeLevelProvider.notifier).state = null;
              ref.read(selectedSectionIdProvider.notifier).state = null;
              ref.read(selectedStatusFilterProvider.notifier).state = null;
              ref.read(showOnlyMissingDocsProvider.notifier).state = false;
              setState(() => _currentPage = 0);
            }

            return Container(
              constraints: isSideSheet
                  ? null
                  : BoxConstraints(
                      maxHeight: MediaQuery.of(context).size.height * 0.85,
                    ),
              decoration: isSideSheet
                  ? null
                  : BoxDecoration(
                      color: isDark ? AppColors.darkSurfaceCard : Colors.white,
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(20)),
                    ),
              child: Column(
                mainAxisSize: isSideSheet ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  if (!isSideSheet)
                    Center(
                      child: Container(
                        margin: const EdgeInsets.only(top: 12, bottom: 8),
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white24 : Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    )
                  else
                    const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 12, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    'Filter Compliance',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                                    ),
                                  ),
                                  if (activeCount > 0) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.primaryGreen.withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        '$activeCount active',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.primaryGreen,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Filter students by school year, grade, section, or status',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (activeCount > 0)
                          TextButton(
                            onPressed: resetAllFilters,
                            style: TextButton.styleFrom(
                              foregroundColor: isDark ? Colors.red.shade300 : Colors.red.shade700,
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            ),
                            child: const Text('Reset All', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                          ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    fit: isSideSheet ? FlexFit.tight : FlexFit.loose,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          yearsAsync.when(
                            skipLoadingOnReload: true,
                            loading: () => const AppSkeletonLoader(height: 48, borderRadius: 8),
                            error: (_, _) => const SizedBox.shrink(),
                            data: (yearsList) {
                              final sortedYears = List<AcademicYear>.from(yearsList)
                                ..sort((a, b) => b.yearRange.compareTo(a.yearRange));
                              return DropdownButtonFormField<int?>(
                                isExpanded: true,
                                initialValue: selectedYearId,
                                decoration: _filterDecoration(
                                  'School Year',
                                  prefixIcon: Icons.calendar_month_rounded,
                                ),
                                items: [
                                  const DropdownMenuItem<int?>(
                                    value: null,
                                    child: Text('All Years'),
                                  ),
                                  ...sortedYears.map(
                                    (y) => DropdownMenuItem<int?>(
                                      value: y.id,
                                      child: Text(y.yearRange),
                                    ),
                                  ),
                                ],
                                onChanged: (val) {
                                  ref.read(selectedAcademicYearIdProvider.notifier).select(val);
                                  ref.read(selectedSectionIdProvider.notifier).state = null;
                                  setState(() => _currentPage = 0);
                                },
                              );
                            },
                          ),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<int?>(
                            isExpanded: true,
                            initialValue: selectedGrade,
                            decoration: _filterDecoration(
                              'Grade Level',
                              prefixIcon: Icons.school_rounded,
                            ),
                            items: [
                              const DropdownMenuItem<int?>(
                                value: null,
                                child: Text('All Grades'),
                              ),
                              ...[7, 8, 9, 10, 11, 12].map(
                                (g) => DropdownMenuItem<int?>(
                                  value: g,
                                  child: Text('Grade $g'),
                                ),
                              ),
                            ],
                            onChanged: (val) {
                              ref.read(selectedGradeLevelProvider.notifier).state = val;
                              ref.read(selectedSectionIdProvider.notifier).state = null;
                              setState(() => _currentPage = 0);
                            },
                          ),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<int?>(
                            isExpanded: true,
                            initialValue: selectedSection,
                            decoration: _filterDecoration(
                              'Section',
                              prefixIcon: Icons.meeting_room_rounded,
                            ),
                            disabledHint: const Text('Pick a year first'),
                            items: selectedYearId == null
                                ? null
                                : [
                                    const DropdownMenuItem<int?>(
                                      value: null,
                                      child: Text('All Sections'),
                                    ),
                                    ...sections.map(
                                      (sec) => DropdownMenuItem<int?>(
                                        value: (sec['id'] as num).toInt(),
                                        child: Text(sec['name'] as String),
                                      ),
                                    ),
                                  ],
                            onChanged: selectedYearId == null
                                ? null
                                : (val) {
                                    ref.read(selectedSectionIdProvider.notifier).state = val;
                                    setState(() => _currentPage = 0);
                                  },
                          ),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<String?>(
                            isExpanded: true,
                            initialValue: selectedStatus,
                            decoration: _filterDecoration(
                              'Student Status',
                              prefixIcon: Icons.badge_rounded,
                            ),
                            items: const [
                              DropdownMenuItem<String?>(
                                value: null,
                                child: Text('All Statuses'),
                              ),
                              DropdownMenuItem(value: 'Enrolled', child: Text('Active (Enrolled)')),
                              DropdownMenuItem(value: 'Dropped', child: Text('Dropout (Dropped)')),
                              DropdownMenuItem(value: 'Transferred', child: Text('Transferee')),
                              DropdownMenuItem(value: 'Graduated', child: Text('Graduated')),
                              DropdownMenuItem(value: 'Inactive', child: Text('Inactive')),
                            ],
                            onChanged: (val) {
                              ref.read(selectedStatusFilterProvider.notifier).state = val;
                              setState(() => _currentPage = 0);
                            },
                          ),
                          const SizedBox(height: 16),
                          Container(
                            decoration: BoxDecoration(
                              color: isDark ? AppColors.darkSurface2 : Colors.grey.shade50,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
                              ),
                            ),
                            child: SwitchListTile(
                              title: const Text(
                                'Missing Documents Only',
                                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                              ),
                              subtitle: const Text(
                                'Filter to only show students who have unsubmitted mandatory documents',
                                style: TextStyle(fontSize: 12),
                              ),
                              value: showOnlyMissingDocs,
                              activeTrackColor: AppColors.primaryGreen,
                              onChanged: (val) {
                                ref.read(showOnlyMissingDocsProvider.notifier).state = val;
                                setState(() => _currentPage = 0);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                      child: Row(
                        children: [
                          if (activeCount > 0) ...[
                            Expanded(
                              flex: 1,
                              child: OutlinedButton.icon(
                                onPressed: resetAllFilters,
                                icon: const Icon(Icons.restart_alt_rounded, size: 16),
                                label: const Text('Reset'),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  foregroundColor: isDark ? Colors.red.shade300 : Colors.red.shade700,
                                  side: BorderSide(
                                    color: (isDark ? Colors.red.shade300 : Colors.red.shade700).withValues(alpha: 0.4),
                                  ),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            flex: 2,
                            child: PrimaryButton(
                              label: activeCount > 0 ? 'Apply ($activeCount Active)' : 'Apply Filters',
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildHorizontalScrollHint(BuildContext context, {String text = 'Scroll horizontally to view more'}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hintColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final bgColor = isDark
        ? AppColors.darkSurface2
        : const Color(0xFFF1F5F9);
    final borderColor = isDark
        ? AppColors.darkBorder
        : const Color(0xFFCBD5E1);

    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: borderColor,
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.swap_horiz_rounded,
                size: 14,
                color: hintColor,
              ),
              const SizedBox(width: 5),
              Text(
                text,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: hintColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Interactive Compliance Table ──────────────────────────────────────────
  Widget _buildComplianceTable(ReportStats data) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final showOnlyMissing = ref.watch(showOnlyMissingDocsProvider);
    final activeYearId = ref.watch(selectedAcademicYearIdProvider);
    final activeGrade = ref.watch(selectedGradeLevelProvider);
    final activeSection = ref.watch(selectedSectionIdProvider);
    final activeStatus = ref.watch(selectedStatusFilterProvider);
    final hasActiveFilters = activeYearId != null ||
        activeGrade != null ||
        activeSection != null ||
        activeStatus != null ||
        showOnlyMissing;

    // Filter & Sort students (memoized to eliminate frame lag during scrolling)
    final currentFilterKey = '${data.students.length}_${showOnlyMissing}_${_searchQuery}_${_sortColumn}_$_sortAscending';
    if (_lastFilterCacheKey != currentFilterKey || _cachedFilteredStudents.isEmpty && data.students.isNotEmpty) {
      _lastFilterCacheKey = currentFilterKey;
      final list = data.students.where((student) {
        if (showOnlyMissing && student.missingCount == 0) return false;
        if (_searchQuery.isNotEmpty) {
          final q = _searchQuery.toLowerCase();
          final matchLrn = student.lrn.toLowerCase().contains(q);
          final matchName = student.fullName.toLowerCase().contains(q);
          if (!matchLrn && !matchName) return false;
        }
        return true;
      }).toList();

      if (_sortColumn != null) {
        list.sort((a, b) {
          int comparison = 0;
          switch (_sortColumn) {
            case 'lrn':
              comparison = a.lrn.compareTo(b.lrn);
              break;
            case 'name':
              comparison = a.fullName.compareTo(b.fullName);
              break;
            case 'missing':
              comparison = a.missingCount.compareTo(b.missingCount);
              break;
          }
          return _sortAscending ? comparison : -comparison;
        });
      }
      _cachedFilteredStudents = list;
    }
    final filteredStudents = _cachedFilteredStudents;

    final totalRows = filteredStudents.length;
    final totalPages = (totalRows / _rowsPerPage).ceil().clamp(1, 99999);
    final startIndex = (_currentPage * _rowsPerPage).clamp(0, totalRows);
    final endIndex = (startIndex + _rowsPerPage).clamp(0, totalRows);
    final paginatedStudents = totalRows == 0
        ? <ReportStudent>[]
        : filteredStudents.sublist(startIndex, endIndex);

    Widget sortableHeader(String label, String columnKey) {
      final isSelected = _sortColumn == columnKey;
      return InkWell(
        onTap: () {
          setState(() {
            if (_sortColumn == columnKey) {
              _sortAscending = !_sortAscending;
            } else {
              _sortColumn = columnKey;
              _sortAscending = true;
            }
          });
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(width: 4),
            Icon(
              isSelected
                  ? (_sortAscending
                      ? Icons.arrow_upward
                      : Icons.arrow_downward)
                  : Icons.unfold_more,
              size: 14,
              color: isSelected
                  ? AppColors.primaryGreen
                  : (isDark ? AppColors.darkTextMuted : Colors.grey.shade400),
            ),
          ],
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        if (_searchFocusNode.hasFocus) {
          _searchFocusNode.unfocus();
        } else {
          FocusScope.of(context).unfocus();
        }
      },
      child: Container(
        width: double.infinity,
        decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Student Document Compliance',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'List of students with their document compliance status.',
                            style: TextStyle(
                              color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primaryGreen.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'Total: $totalRows',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primaryGreen,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // ── Search Field (High-visibility for all themes) ───────────
                Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkSurfaceCard : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isDark
                          ? AppColors.darkBorder
                          : const Color(0xFFCBD5E1),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.25 : 0.05,
                        ),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    onChanged: (val) => setState(() {
                      _searchQuery = val;
                      _currentPage = 0;
                    }),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: isDark
                          ? AppColors.darkTextPrimary
                          : AppColors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Search by student name or LRN...',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.textSecondary,
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 20,
                        color: AppColors.primaryGreen,
                      ),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: isDark
                                    ? AppColors.darkTextSecondary
                                    : AppColors.textSecondary,
                              ),
                              splashRadius: 16,
                              onPressed: () => setState(() {
                                _searchController.clear();
                                _searchQuery = '';
                                _currentPage = 0;
                              }),
                            )
                          : null,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
                // ── Clear All Chip ─────────────────────────────────────────
                if (hasActiveFilters || _searchQuery.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ActionChip(
                    label: const Text(
                      'Clear filters & search',
                      style: TextStyle(fontSize: 12),
                    ),
                    avatar: Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: isDark ? AppColors.darkTextSecondary : Colors.grey.shade600,
                    ),
                    backgroundColor: isDark ? AppColors.darkSurface2 : Colors.grey.shade100,
                    side: BorderSide(
                      color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
                    ),
                    onPressed: () {
                      _searchController.clear();
                      setState(() {
                        _searchQuery = '';
                        _sortColumn = null;
                        _currentPage = 0;
                      });
                      ref
                          .read(selectedAcademicYearIdProvider.notifier)
                          .select(null);
                      ref.read(selectedGradeLevelProvider.notifier).state =
                          null;
                      ref.read(selectedSectionIdProvider.notifier).state =
                          null;
                      ref.read(selectedStatusFilterProvider.notifier).state =
                          null;
                      ref.read(showOnlyMissingDocsProvider.notifier).state =
                          false;
                    },
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                ],
              ],
            ),
          ),
          Divider(
            height: 1,
            color: isDark ? AppColors.darkBorder : null,
          ),
          ClipRRect(
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(AppSizes.radiusLarge),
            ),
            child: LayoutBuilder(
              builder: (context, tableConstraints) {
                // On wide screens let the table fill naturally.
                // On narrow screens allow horizontal scroll.
                final isWideTable = tableConstraints.maxWidth >= 700;
                if (isWideTable) {
                  return SizedBox(
                    width: tableConstraints.maxWidth,
                    child: DataTable(
                      showCheckboxColumn: false,
                      headingRowHeight: 40,
                      dataRowMinHeight: 38,
                      dataRowMaxHeight: 42,
                      horizontalMargin: 14,
                      headingRowColor: WidgetStateProperty.all(
                        AppColors.primaryGreen.withValues(alpha: 0.04),
                      ),
                      columnSpacing: ((tableConstraints.maxWidth - 480) / 6).clamp(16.0, 56.0),
                      columns: [
                        DataColumn(label: sortableHeader('Name', 'name')),
                        DataColumn(label: sortableHeader('LRN', 'lrn')),
                        const DataColumn(
                          label: Text(
                            'Sex',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        const DataColumn(
                          label: Text(
                            'Status',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        const DataColumn(
                          label: Text(
                            'Grade/Sec',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        DataColumn(label: sortableHeader('Missing', 'missing')),
                      ],
                      rows: paginatedStudents.isEmpty
                          ? <DataRow>[
                              const DataRow(
                                cells: [
                                  DataCell(
                                    Text(
                                      'No students found for these filters.',
                                    ),
                                  ),
                                  DataCell(Text('')),
                                  DataCell(Text('')),
                                  DataCell(Text('')),
                                  DataCell(Text('')),
                                  DataCell(Text('')),
                                ],
                              ),
                            ]
                          : paginatedStudents.map((student) {
                              return DataRow(
                                onSelectChanged: (_) {
                                  showStudentProfileModal(
                                    context,
                                    studentId: student.id,
                                    userRole: widget.userRole,
                                    hideEnrollmentActions: true,
                                  );
                                },
                                cells: [
                                  DataCell(
                                    Text(
                                      student.fullName,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      student.lrn,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w500,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      student.sex,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  ),
                                  DataCell(
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isDark ? AppColors.darkSurface2 : Colors.grey.shade100,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
                                          width: 0.8,
                                        ),
                                      ),
                                      child: Text(
                                        student.status == 'Enrolled'
                                            ? 'Active'
                                            : student.status,
                                        style: TextStyle(
                                          color: student.status == 'Enrolled'
                                              ? (isDark ? const Color(0xFF76BA8A) : AppColors.primaryGreen)
                                              : student.status == 'Graduated'
                                              ? (isDark ? const Color(0xFF7EAAD8) : Colors.blue.shade700)
                                              : (isDark ? const Color(0xFFE5A663) : Colors.orange.shade800),
                                          fontWeight: FontWeight.w600,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      '${student.gradeLevel ?? 'N/A'}/${student.sectionName ?? 'N/A'}',
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  ),
                                  DataCell(
                                    _buildMissingDocsTooltip(
                                      context: context,
                                      missingCount: student.missingCount,
                                      missingRequirementsStr: student.missingRequirements,
                                      child: InkWell(
                                        onTap: () => _showMissingDocsBottomSheet(context, student),
                                        borderRadius: BorderRadius.circular(12),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isDark ? AppColors.darkSurface2 : Colors.grey.shade100,
                                            borderRadius: BorderRadius.circular(12),
                                            border: Border.all(
                                              color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
                                              width: 0.8,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                student.missingCount > 0
                                                    ? Icons.info_outline_rounded
                                                    : Icons.check_circle_outline_rounded,
                                                size: 13,
                                                color: student.missingCount > 0
                                                    ? (isDark
                                                        ? AppColors.darkTextSecondary
                                                        : Colors.grey.shade700)
                                                    : (isDark
                                                        ? const Color(0xFF76BA8A)
                                                        : AppColors.primaryGreen),
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                student.missingCount.toString(),
                                                style: TextStyle(
                                                  color: student.missingCount > 0
                                                      ? (isDark
                                                          ? AppColors.darkTextPrimary
                                                          : AppColors.textPrimary)
                                                      : (isDark
                                                          ? const Color(0xFF76BA8A)
                                                          : AppColors.primaryGreen),
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 12,
                                                ),
                                              ),
                                              const SizedBox(width: 2),
                                              Icon(
                                                Icons.arrow_drop_down_rounded,
                                                size: 18,
                                                color: isDark
                                                    ? AppColors.darkTextSecondary
                                                    : Colors.grey.shade600,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            }).toList(),
                    ),
                  );
                }

                // Narrow / Mobile View: High-performance Sticky Name Column + Native Scrollbar
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RepaintBoundary(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Sticky Name column (lightweight direct layout, zero Table multi-pass overhead)
                          Container(
                            width: 135,
                            decoration: BoxDecoration(
                              color: isDark ? AppColors.darkSurfaceCard : Colors.white,
                              border: Border(
                                right: BorderSide(
                                  color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
                                  width: 1.5,
                                ),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Container(
                                  height: 40,
                                  alignment: Alignment.centerLeft,
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  decoration: BoxDecoration(
                                    color: AppColors.primaryGreen.withValues(alpha: 0.04),
                                    border: Border(
                                      bottom: BorderSide(
                                        color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
                                        width: 1.0,
                                      ),
                                    ),
                                  ),
                                  child: sortableHeader('Name', 'name'),
                                ),
                                if (paginatedStudents.isEmpty)
                                  Container(
                                    height: 42,
                                    alignment: Alignment.centerLeft,
                                    padding: const EdgeInsets.symmetric(horizontal: 12),
                                    child: const Text('No students', style: TextStyle(fontSize: 13)),
                                  )
                                else
                                  ...paginatedStudents.map((student) {
                                    return InkWell(
                                      onTap: () {
                                        showStudentProfileModal(
                                          context,
                                          studentId: student.id,
                                          userRole: widget.userRole,
                                          hideEnrollmentActions: true,
                                        );
                                      },
                                      child: Container(
                                        height: 42,
                                        alignment: Alignment.centerLeft,
                                        padding: const EdgeInsets.symmetric(horizontal: 12),
                                        decoration: BoxDecoration(
                                          border: Border(
                                            bottom: BorderSide(
                                              color: isDark ? AppColors.darkBorder : Colors.grey.shade100,
                                              width: 1.0,
                                            ),
                                          ),
                                        ),
                                        child: Tooltip(
                                          message: student.fullName,
                                          child: Text(
                                            student.fullName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                    );
                                  }),
                              ],
                            ),
                          ),
                          // Horizontally scrollable data columns with hardware-accelerated Scrollbar
                          Expanded(
                            child: Scrollbar(
                              controller: _tableHorizontalScrollController,
                              thumbVisibility: true,
                              thickness: 3.5,
                              radius: const Radius.circular(3),
                              child: SingleChildScrollView(
                                controller: _tableHorizontalScrollController,
                                scrollDirection: Axis.horizontal,
                                physics: const ClampingScrollPhysics(),
                                child: DataTable(
                                  showCheckboxColumn: false,
                                  headingRowHeight: 40,
                                  dataRowMinHeight: 38,
                                  dataRowMaxHeight: 42,
                                  horizontalMargin: 12,
                                  columnSpacing: 16,
                                  headingRowColor: WidgetStateProperty.all(
                                    AppColors.primaryGreen.withValues(alpha: 0.04),
                                  ),
                                  columns: [
                                    DataColumn(label: sortableHeader('LRN', 'lrn')),
                                    const DataColumn(
                                      label: Text(
                                        'Sex',
                                        style: TextStyle(fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                    const DataColumn(
                                      label: Text(
                                        'Status',
                                        style: TextStyle(fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                    const DataColumn(
                                      label: Text(
                                        'Grade/Sec',
                                        style: TextStyle(fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                    DataColumn(label: sortableHeader('Missing', 'missing')),
                                  ],
                                  rows: paginatedStudents.isEmpty
                                      ? const <DataRow>[
                                          DataRow(
                                            cells: [
                                              DataCell(Text('')),
                                              DataCell(Text('')),
                                              DataCell(Text('')),
                                              DataCell(Text('')),
                                              DataCell(Text('')),
                                            ],
                                          ),
                                        ]
                                      : paginatedStudents.map((student) {
                                          return DataRow(
                                            onSelectChanged: (_) {
                                              showStudentProfileModal(
                                                context,
                                                studentId: student.id,
                                                userRole: widget.userRole,
                                                hideEnrollmentActions: true,
                                              );
                                            },
                                            cells: [
                                              DataCell(
                                                Text(
                                                  student.lrn,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w500,
                                                    fontSize: 13,
                                                  ),
                                                ),
                                              ),
                                              DataCell(
                                                Text(
                                                  student.sex,
                                                  style: const TextStyle(fontSize: 13),
                                                ),
                                              ),
                                              DataCell(
                                                Container(
                                                  padding: const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 3,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: isDark ? AppColors.darkSurface2 : Colors.grey.shade100,
                                                    borderRadius: BorderRadius.circular(12),
                                                    border: Border.all(
                                                      color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
                                                      width: 0.8,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    student.status == 'Enrolled'
                                                        ? 'Active'
                                                        : student.status,
                                                    style: TextStyle(
                                                      color: student.status == 'Enrolled'
                                                          ? (isDark ? const Color(0xFF76BA8A) : AppColors.primaryGreen)
                                                          : student.status == 'Graduated'
                                                          ? (isDark ? const Color(0xFF7EAAD8) : Colors.blue.shade700)
                                                          : (isDark ? const Color(0xFFE5A663) : Colors.orange.shade800),
                                                      fontWeight: FontWeight.w600,
                                                      fontSize: 11,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              DataCell(
                                                Text(
                                                  '${student.gradeLevel ?? 'N/A'}/${student.sectionName ?? 'N/A'}',
                                                  style: const TextStyle(fontSize: 13),
                                                ),
                                              ),
                                              DataCell(
                                                _buildMissingDocsTooltip(
                                                  context: context,
                                                  missingCount: student.missingCount,
                                                  missingRequirementsStr: student.missingRequirements,
                                                  child: InkWell(
                                                    onTap: () => _showMissingDocsBottomSheet(context, student),
                                                    borderRadius: BorderRadius.circular(12),
                                                    child: Container(
                                                      padding: const EdgeInsets.symmetric(
                                                        horizontal: 8,
                                                        vertical: 3,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: isDark ? AppColors.darkSurface2 : Colors.grey.shade100,
                                                        borderRadius: BorderRadius.circular(12),
                                                        border: Border.all(
                                                          color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
                                                          width: 0.8,
                                                        ),
                                                      ),
                                                      child: Row(
                                                        mainAxisSize: MainAxisSize.min,
                                                        children: [
                                                          Icon(
                                                            student.missingCount > 0
                                                                ? Icons.info_outline_rounded
                                                                : Icons.check_circle_outline_rounded,
                                                            size: 13,
                                                            color: student.missingCount > 0
                                                                ? (isDark
                                                                    ? AppColors.darkTextSecondary
                                                                    : Colors.grey.shade700)
                                                                : (isDark
                                                                    ? const Color(0xFF76BA8A)
                                                                    : AppColors.primaryGreen),
                                                          ),
                                                          const SizedBox(width: 4),
                                                          Text(
                                                            student.missingCount.toString(),
                                                            style: TextStyle(
                                                              color: student.missingCount > 0
                                                                  ? (isDark
                                                                      ? AppColors.darkTextPrimary
                                                                      : AppColors.textPrimary)
                                                                  : (isDark
                                                                      ? const Color(0xFF76BA8A)
                                                                      : AppColors.primaryGreen),
                                                              fontWeight: FontWeight.w600,
                                                              fontSize: 12,
                                                            ),
                                                          ),
                                                          const SizedBox(width: 2),
                                                          Icon(
                                                            Icons.arrow_drop_down_rounded,
                                                            size: 18,
                                                            color: isDark
                                                                ? AppColors.darkTextSecondary
                                                                : Colors.grey.shade600,
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          );
                                        }).toList(),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    _buildHorizontalScrollHint(
                      context,
                      text: 'Scroll horizontally to view full table',
                    ),
                  ],
                );
              },
            ),
          ),
          if (totalRows > 0) ...[
            Divider(
              height: 1,
              color: isDark ? AppColors.darkBorder : null,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSizes.p24,
                vertical: 12,
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: 10,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Rows per page:',
                        style: TextStyle(
                          color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: isDark ? AppColors.darkSurface2 : Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
                          ),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            value: _rowsPerPage,
                            isDense: true,
                            dropdownColor: isDark ? AppColors.darkSurfaceCard : Colors.white,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                            ),
                            items: const [10, 25, 50, 100].map((count) {
                              return DropdownMenuItem<int>(
                                value: count,
                                child: Text('$count'),
                              );
                            }).toList(),
                            onChanged: (newCount) {
                              if (newCount != null) {
                                setState(() {
                                  _rowsPerPage = newCount;
                                  _currentPage = 0;
                                });
                              }
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Text(
                        totalRows == 0
                            ? 'Showing 0 of 0'
                            : 'Showing ${startIndex + 1} - $endIndex of $totalRows',
                        style: TextStyle(
                          color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  if (totalPages > 1)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.chevron_left, size: 20),
                          onPressed: _currentPage > 0
                              ? () => setState(() => _currentPage--)
                              : null,
                        ),
                        ..._buildReportPageList(_currentPage + 1, totalPages).map((p) {
                          if (p is int) {
                            final pageZero = p - 1;
                            final isActive = pageZero == _currentPage;
                            return GestureDetector(
                              onTap: () => setState(() => _currentPage = pageZero),
                              child: Container(
                                width: 32,
                                height: 32,
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 2),
                                decoration: BoxDecoration(
                                  color: isActive
                                      ? AppColors.primaryGreen
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(6),
                                  border: isActive
                                      ? null
                                      : Border.all(
                                          color: isDark
                                              ? AppColors.darkBorder
                                              : Colors.grey.shade300,
                                        ),
                                ),
                                child: Center(
                                  child: Text(
                                    '$p',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: isActive
                                          ? Colors.white
                                          : (isDark
                                              ? AppColors.darkTextSecondary
                                              : AppColors.textSecondary),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          } else {
                            return Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Text(
                                '...',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: isDark
                                      ? AppColors.darkTextSecondary
                                      : AppColors.textSecondary,
                                ),
                              ),
                            );
                          }
                        }),
                        IconButton(
                          icon: const Icon(Icons.chevron_right, size: 20),
                          onPressed: _currentPage < totalPages - 1
                              ? () => setState(() => _currentPage++)
                              : null,
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

  List<dynamic> _buildReportPageList(int cur, int total) {
    if (total <= 1) return [];
    if (total <= 3) {
      return List.generate(total, (i) => i + 1);
    }
    final safe = cur.clamp(1, total);
    final pages = <dynamic>[];
    pages.add(1);
    if (safe == 1) {
      pages.add('...');
      pages.add(total);
    } else if (safe == total) {
      pages.add('...');
      pages.add(total);
    } else {
      if (safe > 2) pages.add('...');
      pages.add(safe);
      if (safe < total - 1) pages.add('...');
      pages.add(total);
    }
    return pages;
  }

  // ── Status Donut Chart ───────────────────────────────────────────────────
  Widget _buildStatusDonutChart(StudentCounts counts, {required bool isDesktop}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selectedStatus = ref.watch(selectedStatusFilterProvider);
    final total = counts.active +
        counts.inactive +
        counts.dropped +
        counts.transferee +
        counts.graduated;

    final allStatuses = [
      (
        statusValue: 'Enrolled',
        label: 'Active',
        count: counts.active,
        color: isDark ? const Color(0xFF76BA8A) : AppColors.primaryGreen,
      ),
      (
        statusValue: 'Inactive',
        label: 'Inactive',
        count: counts.inactive,
        color: isDark ? const Color(0xFF78909C) : Colors.blueGrey.shade400,
      ),
      (
        statusValue: 'Dropped',
        label: 'Dropped',
        count: counts.dropped,
        color: isDark ? const Color(0xFFD67878) : Colors.red.shade400,
      ),
      (
        statusValue: 'Graduated',
        label: 'Graduated',
        count: counts.graduated,
        color: isDark ? const Color(0xFF7EAAD8) : const Color(0xFF1E88E5),
      ),
      (
        statusValue: 'Transferred',
        label: 'Transferred',
        count: counts.transferee,
        color: isDark ? const Color(0xFFE5A663) : Colors.amber.shade700,
      ),
    ];

    final pieSegments = allStatuses.where((s) => s.count > 0).toList();
    final visibleLegends = allStatuses
        .where((s) =>
            s.statusValue != 'Inactive' ||
            s.count > 0 ||
            selectedStatus == 'Inactive')
        .toList();

    void toggleStatus(String statusVal) {
      HapticFeedback.selectionClick();
      final current = ref.read(selectedStatusFilterProvider);
      ref.read(selectedStatusFilterProvider.notifier).state =
          current == statusVal ? null : statusVal;
      setState(() => _currentPage = 0);
    }

    final selectedSegment = selectedStatus != null
        ? allStatuses.where((s) => s.statusValue == selectedStatus).firstOrNull
        : null;

    final Widget donutWidget = SizedBox(
      height: isDesktop ? 175 : 190,
      child: Stack(
        alignment: Alignment.center,
        children: [
          PieChart(
            PieChartData(
              sections: pieSegments.map((seg) {
                final isSelected = selectedStatus == seg.statusValue;
                final isDimmed = selectedStatus != null && !isSelected;
                return PieChartSectionData(
                  color: isDimmed ? seg.color.withValues(alpha: 0.32) : seg.color,
                  value: seg.count.toDouble(),
                  title: '${(seg.count / total * 100).toStringAsFixed(0)}%',
                  radius: isSelected ? 54 : (isDimmed ? 42 : 48),
                  titleStyle: TextStyle(
                    fontSize: isSelected ? 12 : 11,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                );
              }).toList(),
              centerSpaceRadius: 55,
              sectionsSpace: 3,
              pieTouchData: PieTouchData(
                enabled: true,
                touchCallback: (event, response) {
                  if (event is FlTapUpEvent && response?.touchedSection != null) {
                    final idx = response!.touchedSection!.touchedSectionIndex;
                    if (idx >= 0 && idx < pieSegments.length) {
                      toggleStatus(pieSegments[idx].statusValue);
                    }
                  }
                },
              ),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                selectedSegment != null ? '${selectedSegment.count}' : '$total',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  color: selectedSegment != null
                      ? selectedSegment.color
                      : (isDark ? AppColors.darkTextPrimary : AppColors.textPrimary),
                ),
              ),
              Text(
                selectedSegment != null ? selectedSegment.label : 'Students',
                style: TextStyle(
                  fontSize: 11,
                  color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return RepaintBoundary(
      child: Container(
        width: double.infinity,
        height: isDesktop ? 385 : null,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: _cardDecoration(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Student Status Breakdown',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'How students are grouped by their current status.',
              style: TextStyle(
                color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: AppSizes.p16),
            if (total == 0)
              isDesktop
                  ? Expanded(
                      child: Center(
                        child: _emptyWidget('No student data for current filters.'),
                      ),
                    )
                  : SizedBox(
                      height: 220,
                      child: Center(
                        child: _emptyWidget('No student data for current filters.'),
                      ),
                    )
            else ...[
              if (isDesktop)
                Expanded(
                  child: Center(
                    child: donutWidget,
                  ),
                )
              else
                donutWidget,
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: visibleLegends.map((seg) {
                  final isSelected = selectedStatus == seg.statusValue;
                  final isDimmed = selectedStatus != null && !isSelected;
                  return _buildInteractiveLegendChip(
                    color: seg.color,
                    text: '${seg.label} (${seg.count})',
                    isActive: isSelected,
                    isDimmed: isDimmed,
                    tooltip: isSelected
                        ? 'Tap to show all statuses'
                        : 'Tap to filter by ${seg.label}',
                    onTap: () => toggleStatus(seg.statusValue),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ── Grade Compliance Chart ──────────────────────────────────────────
  Widget _buildGradeComplianceChart(List<ReportStudent> students, {required bool isDesktop}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gradeMap = <int, _GradeCompliance>{};
    for (final s in students) {
      if (s.gradeLevel == null) continue;
      final g = s.gradeLevel!;
      gradeMap.putIfAbsent(g, () => _GradeCompliance(g));
      gradeMap[g]!.total++;
      if (s.missingCount == 0) gradeMap[g]!.compliant++;
    }
    final grades = gradeMap.values.toList()
      ..sort((a, b) => a.grade.compareTo(b.grade));

    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
        final double minChartWidth = (grades.length * 64.0).clamp(320.0, 1000.0);
        final bool isNarrow = constraints.maxWidth < minChartWidth;
        final double chartWidth = isNarrow ? minChartWidth : constraints.maxWidth;

        final Widget chartWidget = SizedBox(
          width: chartWidth,
          height: isDesktop ? 175 : 200,
          child: BarChart(
            BarChartData(
              maxY: 140,
              barGroups: grades.asMap().entries.map((entry) {
                final g = entry.value;
                final pct = g.total > 0
                    ? g.compliant / g.total * 100
                    : 0.0;
                final barColor = isDark
                    ? (pct >= 80
                        ? const Color(0xFF76BA8A)
                        : pct >= 50
                            ? const Color(0xFF81C784)
                            : const Color(0xFFA5D6A7))
                    : (pct >= 80
                        ? AppColors.primaryGreen
                        : pct >= 50
                            ? const Color(0xFF2E7D32)
                            : const Color(0xFF43A047));
                return BarChartGroupData(
                  x: entry.key,
                  barRods: [
                    BarChartRodData(
                      toY: pct,
                      color: barColor,
                      width: grades.length <= 6 ? 36 : 22,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(6),
                      ),
                      backDrawRodData: BackgroundBarChartRodData(
                        show: true,
                        toY: 100,
                        color: isDark ? AppColors.darkSurface2 : Colors.grey.shade100,
                      ),
                    ),
                  ],
                );
              }).toList(),
              titlesData: FlTitlesData(
                show: true,
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 32,
                    getTitlesWidget: (value, meta) {
                      final idx = value.toInt();
                      if (idx >= grades.length) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'G${grades[idx].grade}',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 40,
                    getTitlesWidget: (value, meta) {
                      if (value % 25 != 0) return const SizedBox.shrink();
                      return Text(
                        '${value.toInt()}%',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                        ),
                      );
                    },
                  ),
                ),
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false, reservedSize: 32),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
              ),
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: 25,
                getDrawingHorizontalLine: (value) => FlLine(
                  color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
                  strokeWidth: 1,
                ),
              ),
              borderData: FlBorderData(show: false),
              barTouchData: BarTouchData(
                enabled: true,
                handleBuiltInTouches: true,
                touchTooltipData: BarTouchTooltipData(
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  tooltipMargin: 12,
                  tooltipPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  getTooltipColor: (group) => isDark
                      ? AppColors.darkSurface2
                      : Colors.blueGrey.shade800,
                  getTooltipItem: (group, groupIndex, rod, rodIndex) {
                    if (groupIndex >= grades.length) return null;
                    final g = grades[groupIndex];
                    return BarTooltipItem(
                      'Grade ${g.grade}\n',
                      const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                      children: [
                        TextSpan(
                          text:
                              '${g.compliant}/${g.total} complete (${rod.toY.toStringAsFixed(1)}%)',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.normal,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );

        return Container(
          width: double.infinity,
          height: isDesktop ? 300 : null,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: _cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Document Completion by Grade',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'How many students per grade have all their documents.',
                style: TextStyle(
                  color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: AppSizes.p24),
              if (grades.isEmpty)
                isDesktop
                    ? Expanded(child: _emptyWidget('No grade data for current filters.'))
                    : _emptyWidget('No grade data for current filters.')
              else if (!isNarrow)
                isDesktop ? Expanded(child: Center(child: chartWidget)) : chartWidget
              else ...[
                isDesktop
                    ? Expanded(
                        child: SingleChildScrollView(
                          controller: _gradeComplianceScrollController,
                          scrollDirection: Axis.horizontal,
                          child: chartWidget,
                        ),
                      )
                    : SingleChildScrollView(
                        controller: _gradeComplianceScrollController,
                        scrollDirection: Axis.horizontal,
                        child: chartWidget,
                      ),
                const SizedBox(height: 6),
                _CustomHorizontalScrollBar(
                  controller: _gradeComplianceScrollController,
                  isDark: isDark,
                ),
                _buildHorizontalScrollHint(
                  context,
                  text: 'Scroll horizontally to view all grades',
                ),
              ],
              const SizedBox(height: 16),
                Row(
                  children: [
                    _buildLegendItem(
                      isDark ? const Color(0xFF76BA8A) : AppColors.primaryGreen,
                      'Compliance Rate (%)',
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _emptyWidget(String msg) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.bar_chart,
              size: 48,
              color: isDark ? AppColors.darkTextMuted : Colors.grey.shade400,
            ),
            const SizedBox(height: 12),
            Text(
              msg,
              style: TextStyle(
                color: isDark ? AppColors.darkTextSecondary : Colors.grey.shade500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  BoxDecoration _cardDecoration() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return BoxDecoration(
      color: isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite,
      borderRadius: BorderRadius.circular(AppSizes.radiusLarge),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.02),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ],
      border: Border.all(
        color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
      ),
    );
  }

  // â”€â”€ Yearly Comparison Chart â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  Widget _buildYearlyComparisonChart({required bool isDesktop}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final yearlyAsync = ref.watch(yearlyComparisonProvider);
    final selectedYears = ref.watch(yearlyComparisonSelectedYearsProvider);
    final selectedStatuses = ref.watch(
      yearlyComparisonSelectedStatusesProvider,
    );

    // Available status options for yearly comparison
    const allStatusOptions = [
      _StatusOption(
        key: 'enrolled',
        label: 'Active',
        color: AppColors.primaryGreen,
      ),
      _StatusOption(
        key: 'inactive',
        label: 'Inactive',
        color: Colors.blueGrey,
      ),
      _StatusOption(key: 'dropped', label: 'Dropped', color: Colors.red),
      _StatusOption(key: 'graduated', label: 'Graduated', color: Colors.blue),
      _StatusOption(
        key: 'transferred',
        label: 'Transferee',
        color: Colors.orange,
      ),
    ];

    return RepaintBoundary(
      child: Container(
        width: double.infinity,
        height: isDesktop ? 385 : null,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: _cardDecoration(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Students Per Year',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'How student numbers changed each school year.',
                      style: TextStyle(
                        color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // ── Underline Filter Dropdown Row ──────────────────────────────────────────
          yearlyAsync.when(
            skipLoadingOnReload: true,
            loading: () => const SizedBox.shrink(),
            error: (_, e) => const SizedBox.shrink(),
            data: (allData) {
              // Combine all available academic years from setup and data
              final allSysYears = (ref.watch(academicYearsProvider).asData?.value ?? [])
                  .map((y) => y.yearRange)
                  .toSet();
              final allDataYears = allData.map((d) => d.year).toSet();
              final allYearStrings = {...allSysYears, ...allDataYears}.toList()
                ..sort();

              final default4 = allYearStrings.length <= 4
                  ? allYearStrings
                  : allYearStrings.sublist(allYearStrings.length - 4);

              return Wrap(
                spacing: 20,
                runSpacing: 12,
                children: [
                  // Year multi-select dropdown
                  _buildUnderlineDropdown(
                    label: selectedYears.isEmpty
                        ? (default4.length > 1
                            ? '${default4.first} – ${default4.last}'
                            : 'Latest 4 Years')
                        : selectedYears.length == 1
                        ? selectedYears.first
                        : selectedYears.length == allYearStrings.length
                        ? 'All Years'
                        : '${selectedYears.length} Years',
                    icon: Icons.calendar_today_outlined,
                    onTap: (btnCtx) => _showYearMultiSelectModal(
                      context,
                      allYearStrings,
                      selectedYears,
                    ),
                  ),
                  // Status multi-select dropdown
                  _buildUnderlineDropdown(
                    label: selectedStatuses.length == allStatusOptions.length
                        ? 'All Statuses'
                        : selectedStatuses.isEmpty
                        ? 'No Status'
                        : selectedStatuses.length == 1
                        ? allStatusOptions
                              .firstWhere(
                                (o) => o.key == selectedStatuses.first,
                                orElse: () => const _StatusOption(
                                  key: '',
                                  label: '',
                                  color: Colors.grey,
                                ),
                              )
                              .label
                        : '${selectedStatuses.length} Statuses',
                    icon: Icons.people_alt_outlined,
                    onTap: (btnCtx) => _showStatusMultiSelectModal(
                      context,
                      allStatusOptions,
                      selectedStatuses,
                    ),
                  ),
                ],
              );
            },
          ),

          const SizedBox(height: 14),

          // ── Chart ──────────────────────────────────────────────────────────
          yearlyAsync.when(
            skipLoadingOnReload: true,
            loading: () => isDesktop
                ? const Expanded(
                    child: ReportsChartSkeletonLoader(height: 240),
                  )
                : const ReportsChartSkeletonLoader(height: 200),
            error: (e, st) => isDesktop
                ? Expanded(
                    child: Center(
                      child: AppErrorState.fromError(
                        error: e,
                        onRetry: () => ref.invalidate(yearlyComparisonProvider),
                      ),
                    ),
                  )
                : Center(
                    child: AppErrorState.fromError(
                      error: e,
                      onRetry: () => ref.invalidate(yearlyComparisonProvider),
                    ),
                  ),
            data: (rawData) {
              if (rawData.isEmpty) {
                return isDesktop
                    ? Expanded(child: Center(child: _emptyWidget('No academic years data found.')))
                    : _emptyWidget('No academic years data found.');
              }

              // Filter by selected years (ascending sort)
              var data = List<YearlyComparisonData>.from(rawData)
                ..sort((a, b) => a.year.compareTo(b.year));
              if (selectedYears.isNotEmpty) {
                data = data
                    .where((d) => selectedYears.contains(d.year))
                    .toList();
              } else {
                if (data.length > 4) {
                  data = data.sublist(data.length - 4);
                }
              }
              if (data.isEmpty) {
                return isDesktop
                    ? Expanded(child: Center(child: _emptyWidget('No data for selected years.')))
                    : _emptyWidget('No data for selected years.');
              }

              // Build bar rods only for selected statuses
              final activeOptions = allStatusOptions
                  .where((o) => selectedStatuses.contains(o.key))
                  .toList();

              // Find max Y
              double maxY = 0;
              for (var y in data) {
                for (var opt in activeOptions) {
                  final val = _getStatusValue(y, opt.key).toDouble();
                  if (val > maxY) maxY = val;
                }
              }
              maxY = (maxY * 1.55).ceilToDouble();
              if (maxY == 0) maxY = 10;

              final chartContent = LayoutBuilder(
                builder: (context, constraints) {
                  final double minYearWidth = isDesktop ? 100.0 : 130.0;
                  final double requiredWidth = data.length * minYearWidth;
                  final bool hasScroll = constraints.maxWidth < requiredWidth;
                  final double chartWidth = hasScroll
                      ? requiredWidth
                      : constraints.maxWidth;
                  final double scrollExtras = hasScroll ? 36.0 : 0.0;
                  final double chartHeight = isDesktop
                      ? (constraints.maxHeight - scrollExtras).clamp(80.0, 220.0)
                      : 250;
                  final Widget chartWidget = SizedBox(
                    width: chartWidth,
                    height: chartHeight,
                    child: BarChart(
                      BarChartData(
                        alignment: BarChartAlignment.spaceAround,
                        maxY: maxY,
                        barTouchData: BarTouchData(
                          enabled: true,
                          handleBuiltInTouches: true,
                          touchTooltipData: BarTouchTooltipData(
                            fitInsideHorizontally: true,
                            fitInsideVertically: true,
                            tooltipMargin: 12,
                            tooltipPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            getTooltipColor: (group) => isDark
                                ? AppColors.darkSurface2
                                : Colors.blueGrey.shade800,
                            getTooltipItem:
                                (group, groupIndex, rod, rodIndex) {
                                  if (groupIndex >= data.length) return null;
                                  final yearData = data[groupIndex];
                                  final opt = rodIndex < activeOptions.length
                                      ? activeOptions[rodIndex]
                                      : null;
                                  if (opt == null) return null;
                                  final val = _getStatusValue(
                                    yearData,
                                    opt.key,
                                  );
                                  return BarTooltipItem(
                                    '${opt.label}\n',
                                    const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                    children: [
                                      TextSpan(
                                        text: val.toString(),
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 13,
                                          fontWeight: FontWeight.normal,
                                        ),
                                      ),
                                    ],
                                  );
                                },
                          ),
                        ),
                        titlesData: FlTitlesData(
                          show: true,
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              getTitlesWidget: (value, meta) {
                                if (value.toInt() >= data.length) {
                                  return const SizedBox.shrink();
                                }
                                return Padding(
                                  padding: const EdgeInsets.only(top: 8.0),
                                  child: Text(
                                    data[value.toInt()].year,
                                    style: TextStyle(
                                      color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                );
                              },
                              reservedSize: 32,
                            ),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 40,
                              getTitlesWidget: (value, meta) {
                                if (value % (maxY / 5).ceil() != 0) {
                                  return const SizedBox.shrink();
                                }
                                return Text(
                                  value.toInt().toString(),
                                  style: TextStyle(
                                    color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                                    fontSize: 12,
                                  ),
                                );
                              },
                            ),
                          ),
                          topTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          rightTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                        ),
                        gridData: FlGridData(
                          show: true,
                          drawVerticalLine: false,
                          horizontalInterval: (maxY / 5) > 0 ? (maxY / 5) : 1,
                          getDrawingHorizontalLine: (value) => FlLine(
                            color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
                            strokeWidth: 1,
                          ),
                        ),
                        borderData: FlBorderData(show: false),
                        barGroups: data.asMap().entries.map((entry) {
                          final i = entry.key;
                          final d = entry.value;
                          return BarChartGroupData(
                            x: i,
                            barsSpace: 4,
                            barRods: activeOptions
                                .map(
                                  (opt) => BarChartRodData(
                                    toY: _getStatusValue(
                                      d,
                                      opt.key,
                                    ).toDouble(),
                                    color: opt.color,
                                    width: activeOptions.length > 2 ? 12 : 16,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                )
                                .toList(),
                          );
                        }).toList(),
                      ),
                    ),
                  );

                  if (!hasScroll) {
                    return Center(child: chartWidget);
                  }

                  final scrollableChart = SingleChildScrollView(
                    controller: _chartHorizontalScrollController,
                    scrollDirection: Axis.horizontal,
                    child: chartWidget,
                  );

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isDesktop)
                        Expanded(child: scrollableChart)
                      else
                        scrollableChart,
                      const SizedBox(height: 4),
                      _CustomHorizontalScrollBar(
                        controller: _chartHorizontalScrollController,
                        isDark: isDark,
                      ),
                      _buildHorizontalScrollHint(
                        context,
                        text: 'Scroll horizontally to view all years',
                      ),
                    ],
                  );
                },
              );

              return isDesktop ? Expanded(child: chartContent) : chartContent;
            },
          ),
          const SizedBox(height: 14),
          // ── Legend (dynamic based on selected statuses) ─────────────────────
          Consumer(
            builder: (context, ref, _) {
              final statuses = ref.watch(
                yearlyComparisonSelectedStatusesProvider,
              );
              const allStatusOptions = [
                _StatusOption(
                  key: 'enrolled',
                  label: 'Active',
                  color: AppColors.primaryGreen,
                ),
                _StatusOption(
                  key: 'inactive',
                  label: 'Inactive',
                  color: Colors.blueGrey,
                ),
                _StatusOption(
                  key: 'dropped',
                  label: 'Dropped',
                  color: Colors.red,
                ),
                _StatusOption(
                  key: 'graduated',
                  label: 'Graduated',
                  color: Colors.blue,
                ),
                _StatusOption(
                  key: 'transferred',
                  label: 'Transferee',
                  color: Colors.orange,
                ),
              ];
              return Wrap(
                spacing: 8,
                runSpacing: 6,
                children: allStatusOptions.map((o) {
                  final isEnabled = statuses.contains(o.key);
                  return _buildInteractiveLegendChip(
                    color: o.color,
                    text: o.label,
                    isActive: isEnabled,
                    isDimmed: !isEnabled,
                    strikeThrough: !isEnabled,
                    tooltip: isEnabled
                        ? 'Tap to hide ${o.label}'
                        : 'Tap to show ${o.label}',
                    onTap: () {
                      if (isEnabled && statuses.length <= 1) return;
                      HapticFeedback.selectionClick();
                      ref
                          .read(
                            yearlyComparisonSelectedStatusesProvider.notifier,
                          )
                          .toggle(o.key);
                    },
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
      ),
    );
  }

  int _getStatusValue(YearlyComparisonData data, String key) {
    switch (key) {
      case 'enrolled':
        return data.enrolled;
      case 'inactive':
        return data.inactive;
      case 'dropped':
        return data.dropped;
      case 'graduated':
        return data.graduated;
      case 'transferred':
        return data.transferred;
      default:
        return 0;
    }
  }

  /// Builds an underline-style dropdown button
  Widget _buildUnderlineDropdown({
    required String label,
    required IconData icon,
    required void Function(BuildContext) onTap,
  }) {
    return Builder(
      builder: (btnCtx) => InkWell(
        onTap: () => onTap(btnCtx),
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          decoration: const BoxDecoration(
            border: Border(
              bottom: BorderSide(color: AppColors.primaryGreen, width: 2),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: AppColors.primaryGreen),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primaryGreen,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.arrow_drop_down,
                size: 16,
                color: AppColors.primaryGreen,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Shows a modal bottom sheet checklist for academic years
  void _showYearMultiSelectModal(
    BuildContext context,
    List<String> allYears,
    Set<String> selected,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSideSheet = useWindowsRightSideSheet(context);
    showAdaptiveSideSheet<void>(
      context: context,
      width: 460,
      builder: (ctx) {
        return Consumer(
          builder: (bottomSheetCtx, ref, _) {
            final currentSelected = ref.watch(yearlyComparisonSelectedYearsProvider);
            final default4 = allYears.length <= 4
                ? allYears.toSet()
                : allYears.sublist(allYears.length - 4).toSet();
            final activeYearsList = ref.watch(academicYearsProvider).asData?.value ?? [];
            final activeYearObj = activeYearsList.firstWhere(
              (y) => y.status == 'active',
              orElse: () => AcademicYear(id: 0, yearRange: '', status: ''),
            );

            return Container(
              constraints: isSideSheet
                  ? null
                  : BoxConstraints(
                      maxHeight: MediaQuery.of(context).size.height * 0.75,
                    ),
              decoration: isSideSheet
                  ? null
                  : BoxDecoration(
                      color: isDark ? AppColors.darkSurfaceCard : Colors.white,
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(20)),
                    ),
              child: Column(
                mainAxisSize: isSideSheet ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  if (!isSideSheet)
                    Center(
                      child: Container(
                        margin: const EdgeInsets.only(top: 12, bottom: 8),
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white24 : Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    )
                  else
                    const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 12, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Filter Academic Years',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Choose school years to include in comparison',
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
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                    child: Row(
                      children: [
                        ActionChip(
                          label: const Text('Latest 4 Years', style: TextStyle(fontSize: 12)),
                          backgroundColor: AppColors.primaryGreen.withValues(alpha: 0.1),
                          labelStyle: const TextStyle(color: AppColors.primaryGreen, fontWeight: FontWeight.w600),
                          side: BorderSide(color: AppColors.primaryGreen.withValues(alpha: 0.3)),
                          onPressed: () {
                            ref.read(yearlyComparisonSelectedYearsProvider.notifier).setYears(default4);
                          },
                        ),
                        const SizedBox(width: 8),
                        ActionChip(
                          label: const Text('All Years', style: TextStyle(fontSize: 12)),
                          onPressed: () {
                            ref.read(yearlyComparisonSelectedYearsProvider.notifier).setYears(allYears.toSet());
                          },
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () {
                            ref.read(yearlyComparisonSelectedYearsProvider.notifier).clear();
                          },
                          child: const Text('Clear', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    fit: isSideSheet ? FlexFit.tight : FlexFit.loose,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: allYears.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        color: isDark ? AppColors.darkBorder.withValues(alpha: 0.5) : Colors.grey.shade100,
                      ),
                      itemBuilder: (context, idx) {
                        final year = allYears[idx];
                        final isChecked = currentSelected.isEmpty
                            ? default4.contains(year)
                            : currentSelected.contains(year);
                        final isActiveSY = year == activeYearObj.yearRange;

                        return CheckboxListTile(
                          value: isChecked,
                          activeColor: AppColors.primaryGreen,
                          title: Row(
                            children: [
                              Text(
                                year,
                                style: TextStyle(
                                  fontWeight: isChecked ? FontWeight.bold : FontWeight.w500,
                                  fontSize: 14,
                                ),
                              ),
                              if (isActiveSY) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.primaryGreen.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text(
                                    'ACTIVE',
                                    style: TextStyle(
                                      color: AppColors.primaryGreen,
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          onChanged: (val) {
                            if (currentSelected.isEmpty) {
                              final updated = Set<String>.from(default4);
                              if (updated.contains(year)) {
                                updated.remove(year);
                              } else {
                                updated.add(year);
                              }
                              ref.read(yearlyComparisonSelectedYearsProvider.notifier).setYears(updated);
                            } else {
                              ref.read(yearlyComparisonSelectedYearsProvider.notifier).toggle(year);
                            }
                          },
                        );
                      },
                    ),
                  ),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                      child: SizedBox(
                        width: double.infinity,
                        child: PrimaryButton(
                          label: 'APPLY FILTER',
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// Shows a modal bottom sheet checklist for statuses
  void _showStatusMultiSelectModal(
    BuildContext context,
    List<_StatusOption> options,
    Set<String> selected,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSideSheet = useWindowsRightSideSheet(context);
    showAdaptiveSideSheet<void>(
      context: context,
      width: 460,
      builder: (ctx) {
        return Consumer(
          builder: (bottomSheetCtx, ref, _) {
            final currentSelected = ref.watch(yearlyComparisonSelectedStatusesProvider);

            return Container(
              constraints: isSideSheet
                  ? null
                  : BoxConstraints(
                      maxHeight: MediaQuery.of(context).size.height * 0.7,
                    ),
              decoration: isSideSheet
                  ? null
                  : BoxDecoration(
                      color: isDark ? AppColors.darkSurfaceCard : Colors.white,
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(20)),
                    ),
              child: Column(
                mainAxisSize: isSideSheet ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  if (!isSideSheet)
                    Center(
                      child: Container(
                        margin: const EdgeInsets.only(top: 12, bottom: 8),
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white24 : Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    )
                  else
                    const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 12, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Filter Student Statuses',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Choose which student enrollment statuses to display in comparison chart',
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
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                    child: Row(
                      children: [
                        ActionChip(
                          label: const Text('All Statuses', style: TextStyle(fontSize: 12)),
                          backgroundColor: AppColors.primaryGreen.withValues(alpha: 0.1),
                          labelStyle: const TextStyle(color: AppColors.primaryGreen, fontWeight: FontWeight.w600),
                          side: BorderSide(color: AppColors.primaryGreen.withValues(alpha: 0.3)),
                          onPressed: () {
                            ref.read(yearlyComparisonSelectedStatusesProvider.notifier).setStatuses(options.map((o) => o.key).toSet());
                          },
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () {
                            ref.read(yearlyComparisonSelectedStatusesProvider.notifier).clear();
                          },
                          child: const Text('Clear', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    fit: isSideSheet ? FlexFit.tight : FlexFit.loose,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: options.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        color: isDark ? AppColors.darkBorder.withValues(alpha: 0.5) : Colors.grey.shade100,
                      ),
                      itemBuilder: (context, idx) {
                        final opt = options[idx];
                        final isChecked = currentSelected.contains(opt.key);

                        return CheckboxListTile(
                          value: isChecked,
                          activeColor: AppColors.primaryGreen,
                          title: Row(
                            children: [
                              Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: opt.color,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                opt.label,
                                style: TextStyle(
                                  fontWeight: isChecked ? FontWeight.bold : FontWeight.w500,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                          onChanged: (val) {
                            ref.read(yearlyComparisonSelectedStatusesProvider.notifier).toggle(opt.key);
                          },
                        );
                      },
                    ),
                  ),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                      child: SizedBox(
                        width: double.infinity,
                        child: PrimaryButton(
                          label: 'APPLY FILTER',
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildLegendItem(Color color, String text) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          text,
          style: TextStyle(
            fontSize: 12,
            color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildInteractiveLegendChip({
    required Color color,
    required String text,
    required bool isActive,
    required bool isDimmed,
    bool strikeThrough = false,
    String? tooltip,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: tooltip ?? text,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(20),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 160),
              opacity: isDimmed ? 0.45 : 1.0,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: isActive
                      ? color.withValues(alpha: isDark ? 0.22 : 0.13)
                      : (isDark
                            ? Colors.white.withValues(alpha: 0.04)
                            : Colors.grey.shade100),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isActive
                        ? color
                        : (isDark
                              ? AppColors.darkBorder
                              : Colors.grey.shade300),
                    width: isActive ? 1.2 : 0.8,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: strikeThrough ? Colors.transparent : color,
                        borderRadius: BorderRadius.circular(3),
                        border: strikeThrough
                            ? Border.all(
                                color: color.withValues(alpha: 0.75),
                                width: 1.5,
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      text,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight:
                            isActive ? FontWeight.w600 : FontWeight.w500,
                        decoration: strikeThrough
                            ? TextDecoration.lineThrough
                            : null,
                        color: isActive
                            ? (isDark
                                  ? AppColors.darkTextPrimary
                                  : AppColors.textPrimary)
                            : (isDark
                                  ? AppColors.darkTextSecondary
                                  : AppColors.textSecondary),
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
}

// â”€â”€ Helper data class for grade compliance â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
class _GradeCompliance {
  final int grade;
  int total = 0;
  int compliant = 0;
  _GradeCompliance(this.grade);
}

// â”€â”€ Helper data class for status options â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
class _StatusOption {
  final String key;
  final String label;
  final Color color;
  const _StatusOption({
    required this.key,
    required this.label,
    required this.color,
  });
}

// ── Custom Dedicated Horizontal Scrollbar Under Graphs & Tables ──────────────
class _CustomHorizontalScrollBar extends StatefulWidget {
  final ScrollController controller;
  final bool isDark;

  const _CustomHorizontalScrollBar({
    required this.controller,
    required this.isDark,
  });

  @override
  State<_CustomHorizontalScrollBar> createState() =>
      _CustomHorizontalScrollBarState();
}

class _CustomHorizontalScrollBarState
    extends State<_CustomHorizontalScrollBar> {
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final hasClients = widget.controller.hasClients &&
            widget.controller.position.hasContentDimensions;

        final pos = hasClients ? widget.controller.position : null;
        final maxScroll = pos?.maxScrollExtent ?? 0.0;
        final currentScroll = (pos?.pixels ?? 0.0).clamp(
          0.0,
          maxScroll > 0 ? maxScroll : 1.0,
        );
        final progress = maxScroll > 0 ? currentScroll / maxScroll : 0.0;
        final viewportFraction = hasClients && maxScroll > 0
            ? (pos!.viewportDimension /
                    (pos.maxScrollExtent + pos.viewportDimension))
                .clamp(0.15, 0.85)
            : 0.35;

        final trackColor = widget.isDark
            ? AppColors.darkBorder.withValues(alpha: 0.7)
            : const Color(0xFFCBD5E1);
        final thumbColor = AppColors.primaryGreen;

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final trackWidth = constraints.maxWidth;
              final thumbWidth =
                  (trackWidth * viewportFraction).clamp(36.0, trackWidth);
              final maxThumbOffset =
                  (trackWidth - thumbWidth).clamp(0.0, trackWidth);
              final thumbOffset = maxThumbOffset * progress;

              return MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: (details) {
                    if (!hasClients || maxThumbOffset <= 0 || maxScroll <= 0) return;
                    final deltaFraction =
                        details.primaryDelta! / maxThumbOffset;
                    final newScroll = (widget.controller.offset +
                            deltaFraction * maxScroll)
                        .clamp(0.0, maxScroll);
                    widget.controller.jumpTo(newScroll);
                  },
                  onTapDown: (details) {
                    if (!hasClients || maxThumbOffset <= 0 || maxScroll <= 0) return;
                    final localX = details.localPosition.dx;
                    final targetProgress = (localX / trackWidth).clamp(0.0, 1.0);
                    final newScroll =
                        (targetProgress * maxScroll).clamp(0.0, maxScroll);
                    widget.controller.animateTo(
                      newScroll,
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOut,
                    );
                  },
                  child: Container(
                    height: 16,
                    width: double.infinity,
                    alignment: Alignment.centerLeft,
                    child: Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        // Track
                        Container(
                          height: 4.5,
                          width: trackWidth,
                          decoration: BoxDecoration(
                            color: trackColor,
                            borderRadius: BorderRadius.circular(2.25),
                          ),
                        ),
                        // Thumb
                        Positioned(
                          left: thumbOffset,
                          child: Container(
                            height: 4.5,
                            width: thumbWidth,
                            decoration: BoxDecoration(
                              color: thumbColor,
                              borderRadius: BorderRadius.circular(2.25),
                              boxShadow: [
                                BoxShadow(
                                  color: thumbColor.withValues(alpha: 0.3),
                                  blurRadius: 3,
                                  offset: const Offset(0, 1),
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
            },
          ),
        );
      },
    );
  }
}
