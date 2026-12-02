import 'dart:async';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../domain/entities/document_model.dart';
import '../../../domain/entities/folder_model.dart';
import '../../../domain/repositories/document_repository.dart'
    show DocumentPage;
import '../../shared/inputs/app_search_bar.dart';
import '../../shared/widgets/app_pagination.dart';
import '../../shared/widgets/app_error_state.dart';
import '../../shared/widgets/app_skeleton_loader.dart';
import '../../shared/widgets/adaptive_side_sheet.dart';
import '../../providers/archives_provider.dart';
import '../../providers/document_provider.dart';
import '../../shared/dialogs/success_dialog.dart';
import '../../shared/dialogs/error_dialog.dart';
import '../../providers/auth_provider.dart';
import '../../providers/navigation_provider.dart';
import '../documents/widgets/bulk_operations_bar.dart';
import '../documents/widgets/document_preview_modal.dart';
import '../documents/widgets/document_version_history_sheet.dart';
import '../documents/widgets/document_type_filter_dialog.dart';
import '../documents/widgets/file_folder_card.dart';
import '../documents/widgets/styled_folder_icon.dart';
import '../documents/widgets/print_queue_modal.dart';
import '../documents/widgets/student_profile_modal.dart';
import '../documents/widgets/download_guide_dialog.dart';
import '../../shared/dialogs/document_properties_dialog.dart';
import '../../../core/utils/download_service.dart';
import '../../../core/network/api_constants.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class ArchivesScreen extends ConsumerStatefulWidget {
  final String userRole;

  const ArchivesScreen({super.key, required this.userRole});

  @override
  ConsumerState<ArchivesScreen> createState() => _ArchivesScreenState();
}

class _ArchivesScreenState extends ConsumerState<ArchivesScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final FocusNode _shortcutFocusNode = FocusNode();
  Timer? _debounce;
  Timer? _pollingTimer;
  late final TabController _tabController;
  bool _isGridView = false;

  // Folder open state
  int? _openedFolderStudentId;
  String? _openedFolderName;
  int? _lastLoadedArchiveStudentId;

  // Folder pagination
  int _foldersPage = 1;
  final int _foldersPerPage = 20;

  // Track document pagination so bar stays permanently visible while switching pages
  int _lastDocTotalPages = 1;

  // Filter values
  String _selectedStatus = 'All Statuses';
  String _selectedDocumentType = 'All Types';
  String _selectedGradeLevel = 'All Grades';
  String _selectedSchoolYear = 'All Years';

  int _getActiveFilterCount() {
    int count = 0;
    if (_selectedDocumentType != 'All Types') count++;
    return count;
  }

  // Cached doc type lists for filter expansion
  List<String> _jhsItems = [];
  List<String> _shsItems = [];

  // Multi-select
  bool _isMultiSelectMode = false;
  final Set<int> _selectedDocumentIds = {};

  ProviderSubscription<String>? _tabListener;
  ProviderSubscription<OpenedArchiveFolderData?>? _folderListener;
  ProviderSubscription<String>? _searchListener;

  bool get _isAdmin => widget.userRole == 'admin';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);

    _pollingTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted &&
          ref.read(authProvider).valueOrNull != null &&
          ref.read(activeTabProvider) == 'Archives') {
        ref.invalidate(archiveStudentFoldersProvider);
        ref.invalidate(archiveDocumentPageProvider);
      }
    });

    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        setState(() {
          _isMultiSelectMode = false;
          _selectedDocumentIds.clear();
        });
        _clearFilters();
        ref.invalidate(archiveDocumentPageProvider);
        ref.invalidate(archiveStudentFoldersProvider);

        if (_tabController.index != 0 && _openedFolderStudentId != null) {
          setState(() {
            _openedFolderStudentId = null;
            _openedFolderName = null;
          });
          ref.read(archiveDocumentQueryProvider.notifier).setStudentId(null);
        }
      }
    });

    final initialArchiveFolder = ref.read(openedArchiveFolderProvider);
    if (initialArchiveFolder != null) {
      _openedFolderStudentId = initialArchiveFolder.id;
      _openedFolderName = initialArchiveFolder.name;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref
            .read(archiveDocumentQueryProvider.notifier)
            .setStudentId(initialArchiveFolder.id);
      });
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(archiveDocumentQueryProvider.notifier).setPage(1);

      _folderListener = ref.listenManual<OpenedArchiveFolderData?>(
        openedArchiveFolderProvider,
        (previous, current) {
          if (!mounted) return;
          if (current != null && current.id != _openedFolderStudentId) {
            setState(() {
              _openedFolderStudentId = current.id;
              _openedFolderName = current.name;
              if (_searchController.text.isNotEmpty) _searchController.clear();
            });
            if (mounted && _tabController.index != 0) {
              _tabController.index = 0;
            }
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              ref.read(archiveDocumentQueryProvider.notifier).setSearch('');
              // Trigger refresh/fetch if needed, or query updates
              ref
                  .read(archiveDocumentQueryProvider.notifier)
                  .setStudentId(current.id);
            });
          }
        },
      );

      if (ref.read(activeTabProvider) == 'Archives') {
        _shortcutFocusNode.requestFocus();
      }

      _searchListener = ref.listenManual<String>(
        archiveDocumentQueryProvider.select((q) => q.search),
        (previous, current) {
          if (!mounted) return;
          if (_searchController.text != current) {
            _searchController.text = current;
          }
        },
      );

      _tabListener = ref.listenManual<String>(activeTabProvider, (
        previous,
        next,
      ) {
        if (!mounted) return;
        if (next != 'Archives') {
          ref.read(openedArchiveFolderProvider.notifier).setFolder(null);
          setState(() {
            _openedFolderStudentId = null;
            _openedFolderName = null;
            _isMultiSelectMode = false;
            if (_searchController.text.isNotEmpty) _searchController.clear();
            _selectedDocumentIds.clear();
          });
          ref.read(archiveDocumentQueryProvider.notifier).reset();
          if (mounted && _tabController.index != 0) {
            _tabController.index = 0;
          }
        } else {
          Future.delayed(const Duration(milliseconds: 120), () {
            if (mounted) {
              _shortcutFocusNode.requestFocus();
            }
          });
        }
      });
      ref.read(tabBackRegistryProvider).register('Archives', _handleTabBack);
    });
  }

  bool _handleTabBack() {
    if (!mounted) return false;
    if (_isMultiSelectMode) {
      setState(() {
        _isMultiSelectMode = false;
        _selectedDocumentIds.clear();
        if (_openedFolderStudentId != null) {
          _openedFolderStudentId = null;
          _openedFolderName = null;
          if (_tabController.index != 0) {
            _tabController.index = 0;
          }
        }
      });
      ref.read(openedArchiveFolderProvider.notifier).setFolder(null);
      ref.read(archiveDocumentQueryProvider.notifier).setStudentId(null);
      return true;
    }
    if (_openedFolderStudentId != null) {
      setState(() {
        _openedFolderStudentId = null;
        _openedFolderName = null;
        if (_tabController.index != 0) {
          _tabController.index = 0;
        }
      });
      ref.read(openedArchiveFolderProvider.notifier).setFolder(null);
      ref.read(archiveDocumentQueryProvider.notifier).setStudentId(null);
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    try {
      ref.read(tabBackRegistryProvider).unregister('Archives');
    } catch (_) {}
    _searchListener?.close();
    _folderListener?.close();
    _tabListener?.close();
    _pollingTimer?.cancel();
    _tabController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _shortcutFocusNode.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      ref.read(archiveDocumentQueryProvider.notifier).setSearch(query);
    });
  }

  void _onSearchSubmitted(String query) {
    _debounce?.cancel();
    ref.read(archiveDocumentQueryProvider.notifier).setSearch(query);
  }

  void _applyFilters() {
    setState(() {
      _lastDocTotalPages = 1;
    });
    final n = ref.read(archiveDocumentQueryProvider.notifier);
    n.setStatus(_selectedStatus);

    String docTypeFilter = '';
    if (_selectedDocumentType == 'All JHS') {
      docTypeFilter = _jhsItems.join(',');
    } else if (_selectedDocumentType == 'All SHS') {
      docTypeFilter = _shsItems.join(',');
    } else if (_selectedDocumentType != 'All Types') {
      docTypeFilter = _selectedDocumentType;
    }
    n.setDocumentType(docTypeFilter);

    n.setGradeLevel(
      _selectedGradeLevel == 'All Grades' ? '' : _selectedGradeLevel,
    );
    n.setSchoolYear(
      _selectedSchoolYear == 'All Years' ? '' : _selectedSchoolYear,
    );
  }

  void _clearFilters() {
    setState(() {
      _lastDocTotalPages = 1;
      _selectedStatus = 'All Statuses';
      _selectedDocumentType = 'All Types';
      _selectedGradeLevel = 'All Grades';
      _selectedSchoolYear = 'All Years';
      _searchController.clear();
    });
    ref.read(archiveDocumentQueryProvider.notifier).reset();
  }

  // ── Preview document ────────────────────────────────────────────
  void _handlePreview(DocumentModel doc) {
    showDocumentPreview(context: context, document: doc, isArchive: true);
  }

  // ── Document file menu (print, download, preview) ──────────────
  Future<void> _handleDocumentAction(String action, DocumentModel doc) async {
    if (action == 'preview' || action == 'open_with') {
      _handlePreview(doc);
    } else if (action == 'version_history') {
      showDocumentVersionHistory(context, document: doc);
    } else if (action == 'properties') {
      DocumentPropertiesDialog.show(context, document: doc);
    } else if (action == 'select') {
      setState(() {
        _isMultiSelectMode = true;
        _selectedDocumentIds.add(doc.id);
      });
    } else if (action == 'queue' || action == 'print') {
      try {
        await ref.read(printQueueMutationProvider.notifier).addToQueue(doc.id);
      } catch (_) {
        // Already in the print list - still open the queue.
      }
      if (!mounted) return;
      PrintQueueModal.show(context);
    } else if (action == 'download') {
      try {
        final token =
            await const FlutterSecureStorage().read(key: 'jwt_token');
        if (token == null) return;
        final url =
            '${ApiConstants.baseUrl}/documents/${doc.id}/view?token=$token&download=true';

        final savedPath = await DownloadService.downloadFile(
          url: url,
          fileName: doc.fileName,
        );
        if (!mounted) return;
        showSuccessDialog(
          context,
          message: 'Document downloaded successfully.',
          filePath: savedPath,
          notes: 'Saved to your device Downloads folder.',
        );
      } catch (e) {
        if (!mounted) return;
        showErrorDialog(context, 'Download Failed', e.toString());
      }

    } else if (action == 'view_profile' && doc.studentId != null) {
      showStudentProfileModal(
        context,
        studentId: doc.studentId!,
        userRole: widget.userRole,
        hideEnrollmentActions: true,
      );
    }
  }

  Future<void> _handleBatchPrint() async {
    try {
      await ref
          .read(documentMutationProvider.notifier)
          .bulkAddToPrintQueue(_selectedDocumentIds.toList());
      setState(() {
        _selectedDocumentIds.clear();
        _isMultiSelectMode = false;
      });
      if (!mounted) return;
      showSuccessDialog(
        context,
        message: 'Selected documents added to Print List.',
      );
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(
        context,
        'Print Queue Failed',
        e.toString().replaceFirst('Exception: ', ''),
      );
    }
  }

  Future<void> _handleBatchDownload() async {
    try {
      final token = await const FlutterSecureStorage().read(key: 'jwt_token');
      if (token == null) return;

      final docs = ref.read(archiveDocumentPageProvider).valueOrNull?.documents ?? [];
      int successCount = 0;
      String? lastSavedPath;
      final dirPath = await DownloadService.getDownloadDirectoryPath();

      for (final docId in _selectedDocumentIds) {
        final doc = docs.where((d) => d.id == docId).firstOrNull;
        if (doc == null) continue;
        final url =
            '${ApiConstants.baseUrl}/documents/${doc.id}/view?token=$token&download=true';
        lastSavedPath = await DownloadService.downloadFile(url: url, fileName: doc.fileName);
        successCount++;
      }

      setState(() {
        _selectedDocumentIds.clear();
        _isMultiSelectMode = false;
      });
      if (!mounted) return;
      showSuccessDialog(
        context,
        message: 'Successfully downloaded $successCount document${successCount == 1 ? '' : 's'}.',
        filePath: successCount == 1 ? lastSavedPath : dirPath,
        notes: 'Saved to your device Downloads folder.',
      );
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(
        context,
        'Download Failed',
        e.toString().replaceFirst('Exception: ', ''),
      );
    }
  }

  Future<void> _handleBatchStatus(String status) async {
    try {
      await ref
          .read(documentMutationProvider.notifier)
          .bulkUpdateStatus(_selectedDocumentIds.toList(), status);
      setState(() {
        _selectedDocumentIds.clear();
        _isMultiSelectMode = false;
      });
      if (!mounted) return;
      showSuccessDialog(
        context,
        message: 'Status updated to "$status" for selected documents.',
      );
      ref.invalidate(archiveDocumentPageProvider);
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(
        context,
        'Status Update Failed',
        e.toString().replaceFirst('Exception: ', ''),
      );
    }
  }

  Widget _buildInlineMultiSelectHeader() {
    final pageDocs = ref.watch(archiveDocumentPageProvider).valueOrNull?.documents ?? [];
    final pageIds = pageDocs.map((d) => d.id).toSet();
    final bool allSelected = pageIds.isNotEmpty && pageIds.every((id) => _selectedDocumentIds.contains(id));

    return BulkOperationsBar(
      selectedCount: _selectedDocumentIds.length,
      allSelected: allSelected,
      isAdmin: widget.userRole != 'teacher',
      onCancel: () => setState(() {
        _selectedDocumentIds.clear();
        _isMultiSelectMode = false;
      }),
      onToggleSelectAll: pageDocs.isEmpty
          ? () {}
          : () {
              setState(() {
                if (allSelected) {
                  _selectedDocumentIds.clear();
                } else {
                  _selectedDocumentIds.addAll(pageIds);
                }
              });
            },
      onBatchPrint: _handleBatchPrint,
      onBatchDownload: _handleBatchDownload,
      onBatchStatus: _handleBatchStatus,
      onBatchArchive: () => _handleBatchStatus('Archived'),
      isArchiveScreen: true,
    );
  }

  Widget _buildPrintQueueButton({bool compact = false}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final queueAsync = ref.watch(printQueueProvider);
    final count = queueAsync.maybeWhen(
      data: (items) => items.length,
      orElse: () => 0,
    );

    return Tooltip(
      message: 'Print List',
      child: OutlinedButton.icon(
        onPressed: () => PrintQueueModal.show(context),
        icon: Badge(
          isLabelVisible: count > 0,
          label: Text(count.toString()),
          child: const Icon(Icons.print_outlined, size: 16),
        ),
        label: compact
            ? const SizedBox.shrink()
            : Text(
                count > 0 ? 'Print List ($count)' : 'Print List',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
        style: OutlinedButton.styleFrom(
          foregroundColor: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
          side: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.grey.shade300,
          ),
          padding: compact
              ? const EdgeInsets.all(10)
              : const EdgeInsets.symmetric(horizontal: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(archiveDocumentQueryProvider);
    final docState = ref.watch(archiveDocumentPageProvider);
    final foldersAsync = ref.watch(archiveStudentFoldersProvider);
    final screenW = MediaQuery.of(context).size.width;
    final isMobile = screenW < 700;
    final isFolderOpened = _openedFolderStudentId != null;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          _showSearchDialog(context);
        },
        const SingleActivator(LogicalKeyboardKey.keyP, control: true): () {
          PrintQueueModal.show(context);
        },
      },
      child: Focus(
        focusNode: _shortcutFocusNode,
        autofocus: true,
        child: KeyedSubtree(
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor: Colors.transparent,
          floatingActionButton: null,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Top Header or Inline Multi-Select Header ──
              if (_isMultiSelectMode)
                _buildInlineMultiSelectHeader()
              else
                _buildTopHeader(isMobile, isFolderOpened, query, docState),

              // ── Tab Body ──
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    // Tab 0: Student Folders
                    _buildFoldersTab(foldersAsync, docState, query, isMobile),
                    // Tab 1: All Archived Docs
                    _buildDocumentsTab(docState, query, isMobile),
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

  Future<void> _showSearchDialog(BuildContext context) async {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _searchFocusNode.requestFocus();
      }
    });

    await showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (context) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, kToolbarHeight + 24, 16, 0),
            child: Material(
              color: isDark ? AppColors.darkSurfaceCard : Colors.white,
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              child: AppSearchBar(
                hint: 'Search by name, LRN, file…',
                controller: _searchController,
                focusNode: _searchFocusNode,
                collapsible: false,
                maxWidth: 600,
                onChanged: _onSearchChanged,
                onSubmitted: (value) {
                  Navigator.of(context).pop();
                  _onSearchSubmitted(value);
                },
              ),
            ),
          ),
        );
      },
    );

    if (mounted) {
      _shortcutFocusNode.requestFocus();
    }
  }

  // ════════════════════════════════════════════════════════════════
  // TOP HEADER (Unified with Segmented Tabs, styled like Multi-Select)
  // ════════════════════════════════════════════════════════════════
  void _closeFolder() {
    setState(() {
      _openedFolderStudentId = null;
      _openedFolderName = null;
      _isMultiSelectMode = false;
      _selectedDocumentIds.clear();
    });
    ref.read(openedArchiveFolderProvider.notifier).setFolder(null);
    ref.read(archiveDocumentQueryProvider.notifier).setStudentId(null);
    _clearFilters();
    ref.invalidate(archiveDocumentPageProvider);
    ref.invalidate(archiveStudentFoldersProvider);
  }

  Widget _buildSegmentedTabSwitcher(
    bool isDark,
    bool isMobile,
    bool isMobileOrAndroid,
  ) {
    final activeIndex = _tabController.index;
    return Container(
      height: 36,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface2 : const Color(0xFFF1F3F5),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : const Color(0xFFE9ECEF),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSegmentedTabItem(
            index: 0,
            icon: Icons.folder_outlined,
            activeIcon: Icons.folder_rounded,
            label: isMobile ? 'Folders' : 'Student Folders',
            isSelected: activeIndex == 0,
            isDark: isDark,
            isMobile: isMobile,
            isMobileOrAndroid: isMobileOrAndroid,
          ),
          const SizedBox(width: 2),
          _buildSegmentedTabItem(
            index: 1,
            icon: Icons.inventory_2_outlined,
            activeIcon: Icons.inventory_2_rounded,
            label: isMobile ? 'Archived' : 'All Archived Docs',
            isSelected: activeIndex == 1,
            isDark: isDark,
            isMobile: isMobile,
            isMobileOrAndroid: isMobileOrAndroid,
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentedTabItem({
    required int index,
    required IconData icon,
    required IconData activeIcon,
    required String label,
    required bool isSelected,
    required bool isDark,
    required bool isMobile,
    required bool isMobileOrAndroid,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: () {
          if (_tabController.index == index) {
            if (index == 0 && _openedFolderStudentId != null) {
              _closeFolder();
            }
          } else {
            _tabController.animateTo(index);
          }
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeInOut,
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 8 : 13,
            vertical: 4,
          ),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primaryGreen : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            boxShadow: isSelected && !isDark && !isMobileOrAndroid
                ? [
                    BoxShadow(
                      color: AppColors.primaryGreen.withValues(alpha: 0.25),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isSelected ? activeIcon : icon,
                size: 15,
                color: isSelected
                    ? Colors.white
                    : (isDark
                        ? AppColors.darkTextSecondary
                        : AppColors.textSecondary),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: isMobile ? 12 : 12.5,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected
                      ? Colors.white
                      : (isDark
                          ? AppColors.darkTextSecondary
                          : AppColors.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _navigateToStudentFolderFromDoc(DocumentModel doc) {
    if (doc.studentId == null) return;
    final rawName = doc.studentName?.trim();
    final name =
        (rawName != null && rawName.isNotEmpty) ? rawName : 'Student Archives';
    setState(() {
      _openedFolderStudentId = doc.studentId;
      _openedFolderName = name;
      _isMultiSelectMode = false;
      _selectedDocumentIds.clear();
    });
    _tabController.animateTo(0);
    ref.read(archiveDocumentQueryProvider.notifier).setStudentId(doc.studentId);
    ref.read(openedArchiveFolderProvider.notifier).setFolder(
          OpenedArchiveFolderData(id: doc.studentId!, name: name),
        );
  }

  Widget _buildTopHeader(
    bool isMobile,
    bool isFolderOpened,
    ArchiveDocumentQueryParams query,
    AsyncValue<DocumentPage> docState,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobileOrAndroid =
        isMobile || defaultTargetPlatform == TargetPlatform.android;

    return RepaintBoundary(
      child: Container(
        height: 52,
        margin: EdgeInsets.symmetric(
          horizontal: isMobile ? 12 : 16,
          vertical: 8,
        ),
        padding: EdgeInsets.symmetric(horizontal: isMobile ? 0 : 12),
        decoration: isMobile
            ? null
            : BoxDecoration(
                color: isDark ? AppColors.darkSurfaceCard : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : AppColors.borderLight,
                  width: 1.0,
                ),
                boxShadow: isMobileOrAndroid
                    ? null
                    : [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.05),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
              ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Left side: Folder breadcrumb or Segmented Tabs
            if (isFolderOpened) ...[
              IconButton(
                icon: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  size: 18,
                ),
                color: AppColors.primaryGreen,
                tooltip: 'Back to Folders',
                padding: const EdgeInsets.all(8),
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                onPressed: _closeFolder,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Row(
                  children: [
                    if (!isMobile) ...[
                      InkWell(
                        onTap: _closeFolder,
                        child: Text(
                          'Student Folders',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: isDark
                                ? AppColors.darkTextSecondary
                                : AppColors.textSecondary,
                          ),
                        ),
                      ),
                      Text(
                        ' / ',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: isDark
                                ? AppColors.darkTextSecondary
                                : AppColors.textSecondary,
                        ),
                      ),
                    ],
                    Flexible(
                      child: Text(
                        _openedFolderName!,
                        style: TextStyle(
                          fontSize: isMobile ? 14.5 : 15,
                          fontWeight: FontWeight.bold,
                          color: isDark
                              ? AppColors.darkTextPrimary
                              : AppColors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (!docState.isLoading &&
                        docState.valueOrNull != null &&
                        query.studentId == _openedFolderStudentId) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primaryGreen.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '${docState.valueOrNull!.total} ${docState.valueOrNull!.total == 1 ? 'item' : 'items'}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primaryGreen,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                icon: Icon(
                  Icons.person_outline_rounded,
                  size: 20,
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.textSecondary,
                ),
                tooltip: 'View Student Profile',
                padding: const EdgeInsets.all(8),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                onPressed: () {
                  showStudentProfileModal(
                    context,
                    studentId: _openedFolderStudentId!,
                    userRole: widget.userRole,
                    hideEnrollmentActions: true,
                  );
                },
              ),
              const SizedBox(width: 2),
            ] else ...[
              _buildSegmentedTabSwitcher(isDark, isMobile, isMobileOrAndroid),
              const Spacer(),
            ],

            // Action buttons (Hide search on mobile as it is moved to Android AppBar)
            if (!isMobile && !isFolderOpened) ...[
              Tooltip(
                richMessage: (_searchController.text.isNotEmpty ||
                        query.search.isNotEmpty)
                    ? const TextSpan(text: 'Clear Search')
                    : const TextSpan(
                        text: 'Search Archives ',
                        children: [
                          TextSpan(
                            text: '(Ctrl+F)',
                            style: TextStyle(fontStyle: FontStyle.italic),
                          ),
                        ],
                      ),
                child: IconButton(
                  icon: Icon(
                    (_searchController.text.isNotEmpty ||
                            query.search.isNotEmpty)
                        ? Icons.close
                        : Icons.search,
                    size: 20,
                    color: isDark ? AppColors.darkTextPrimary : Colors.black87,
                  ),
                  padding: const EdgeInsets.all(8),
                  constraints:
                      const BoxConstraints(minWidth: 36, minHeight: 36),
                  onPressed: () {
                    if (_searchController.text.isNotEmpty ||
                        query.search.isNotEmpty) {
                      _searchController.clear();
                      ref
                          .read(archiveDocumentQueryProvider.notifier)
                          .setSearch('');
                      setState(() => _foldersPage = 1);
                      ref.invalidate(archiveStudentFoldersProvider);
                      ref.invalidate(archiveDocumentPageProvider);
                    } else {
                      _showSearchDialog(context);
                    }
                  },
                ),
              ),
            ],

            const SizedBox(width: 2),

            // Multi-Select Toggle (Desktop, icon only)
            if (!isMobile &&
                widget.userRole != 'teacher' &&
                (_tabController.index == 1 || isFolderOpened)) ...[
              Tooltip(
                message: _isMultiSelectMode
                    ? 'Exit Multi-Select'
                    : 'Multi-Select',
                child: IconButton(
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    side: BorderSide.none,
                    shadowColor: Colors.transparent,
                    padding: const EdgeInsets.all(8),
                  ),
                  constraints:
                      const BoxConstraints(minWidth: 36, minHeight: 36),
                  onPressed: () {
                    setState(() {
                      _isMultiSelectMode = !_isMultiSelectMode;
                      if (!_isMultiSelectMode) _selectedDocumentIds.clear();
                    });
                  },
                  icon: Icon(
                    Icons.checklist_rounded,
                    size: 20,
                    color: _isMultiSelectMode
                        ? AppColors.primaryGreen
                        : (isDark
                            ? AppColors.darkTextPrimary
                            : AppColors.textSecondary),
                  ),
                ),
              ),
              const SizedBox(width: 2),
            ],

            // Filter button (Dropdown only for Document Type, between Search and Print)
            if (_tabController.index == 1 || isFolderOpened) ...[
              Tooltip(
                message: 'Filter by Document Type',
                child: IconButton(
                  padding: const EdgeInsets.all(8),
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  icon: Badge(
                    isLabelVisible: _getActiveFilterCount() > 0,
                    label: Text(_getActiveFilterCount().toString()),
                    child: Icon(
                      Icons.tune_rounded,
                      size: 20,
                      color: _getActiveFilterCount() > 0
                          ? AppColors.primaryGreen
                          : (isDark
                              ? AppColors.darkTextPrimary
                              : Colors.black87),
                    ),
                  ),
                  onPressed: () async {
                    final result = await DocumentTypeFilterDialog.show(
                      context,
                      selectedDocumentType: _selectedDocumentType,
                    );
                    if (result == null || !mounted) return;
                    setState(() {
                      if (result.jhsItems.isNotEmpty) _jhsItems = result.jhsItems;
                      if (result.shsItems.isNotEmpty) _shsItems = result.shsItems;
                      _selectedDocumentType = result.selectedType;
                    });
                    _applyFilters();
                  },
                ),
              ),
              const SizedBox(width: 2),
            ],

            // Print List Button (Desktop non-mobile)
            if (defaultTargetPlatform != TargetPlatform.android &&
                !isMobile &&
                widget.userRole != 'teacher') ...[
              SizedBox(
                height: 36,
                child: _buildPrintQueueButton(compact: false),
              ),
              const SizedBox(width: 6),
            ],

            // Explicit Grid / List View Toggle
            Tooltip(
              message: _isGridView ? 'Switch to List' : 'Switch to Grid',
              child: IconButton(
                icon: Icon(
                  _isGridView
                      ? Icons.view_list_rounded
                      : Icons.grid_view_rounded,
                  size: 20,
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.textSecondary,
                ),
                padding: const EdgeInsets.all(8),
                constraints:
                    const BoxConstraints(minWidth: 36, minHeight: 36),
                onPressed: () => setState(() => _isGridView = !_isGridView),
              ),
            ),

            const SizedBox(width: 2),

            // Info Button for Download Guide
            IconButton(
              icon: const Icon(
                Icons.info_outline,
                color: AppColors.primaryGreen,
                size: 20,
              ),
              padding: const EdgeInsets.all(8),
              constraints:
                  const BoxConstraints(minWidth: 36, minHeight: 36),
              tooltip: 'Download Guide',
              onPressed: () {
                showAdaptiveSideSheet<void>(
                  context: context,
                  fallbackAsDialog: true,
                  width: 420,
                  builder: (_) => const DownloadGuideDialog(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // ════════════════════════════════════════════════════════════════
  // CARD CONTAINER WRAPPER
  // ════════════════════════════════════════════════════════════════
  Widget _buildCardContainer({
    required Widget child,
    required bool isMobile,
    required bool isDark,
    double? topMargin,
    double? bottomMargin,
  }) {
    return Container(
      margin: EdgeInsets.only(
        left: isMobile ? 12 : 16,
        right: isMobile ? 12 : 16,
        top: topMargin ?? (isMobile ? 12 : 16),
        bottom: bottomMargin ?? (isMobile ? 6 : 16),
      ),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(12),
        border: isMobile
            ? Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.grey.shade200,
              )
            : null,
        boxShadow: isMobile
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: child,
      ),
    );
  }

  ({String title, String subtitle}) _formatFolderDisplay(FolderModel folder) {
    final itemCount = folder.documentCount ?? 0;
    final itemsLabel = '$itemCount ${itemCount == 1 ? 'item' : 'items'}';

    final parts = folder.name.split('_');
    if (parts.length == 3 && RegExp(r'^\d{12}$').hasMatch(parts[2])) {
      return (
        title: '${parts[0]}, ${parts[1]}',
        subtitle: '${parts[2]} • $itemsLabel',
      );
    }

    final last = folder.studentLastName?.trim();
    final first = folder.studentFirstName?.trim();
    final lrn = folder.studentLrn?.trim();
    if (last != null && last.isNotEmpty && first != null && first.isNotEmpty) {
      return (
        title: '$last, $first',
        subtitle: (lrn != null && lrn.isNotEmpty)
            ? '$lrn • $itemsLabel'
            : itemsLabel,
      );
    }

    return (title: folder.name, subtitle: itemsLabel);
  }

  // ════════════════════════════════════════════════════════════════
  // STUDENT FOLDERS TAB
  // ════════════════════════════════════════════════════════════════
  Widget _buildFoldersTab(
    AsyncValue<List<FolderModel>> foldersAsync,
    AsyncValue<DocumentPage> docState,
    ArchiveDocumentQueryParams query,
    bool isMobile,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // If a folder is opened, show that student's documents
    if (_openedFolderStudentId != null) {
      return _buildArchiveDocumentsView(
        docState: docState,
        query: query,
        isMobile: isMobile,
        isFolderMode: true,
      );
    }

    return foldersAsync.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      loading: () => _isGridView
          ? _buildCardContainer(
              child: const FolderSkeletonLoader(count: 8),
              isMobile: isMobile,
              isDark: isDark,
            )
          : const DocumentListSkeletonLoader(count: 8, isFolder: true),
      error: (e, _) => Column(
        children: [
          Expanded(
            child: _buildCardContainer(
              child: _buildErrorState(e.toString()),
              isMobile: isMobile,
              isDark: isDark,
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
      data: (folders) {
        if (folders.isEmpty) {
          return Column(
            children: [
              Expanded(
                child: _buildCardContainer(
                  child: _buildEmptyState(
                    'No archived student folders found.\nFolders of students marked as graduated, transferred, dropped, or inactive are archived here.',
                  ),
                  isMobile: isMobile,
                  isDark: isDark,
                ),
              ),
              const SizedBox(height: 16),
            ],
          );
        }

        final totalRows = folders.length;
        final totalPages = totalRows > 0
            ? (totalRows / _foldersPerPage).ceil()
            : 1;

        // Ensure current page is valid
        if (_foldersPage > totalPages) {
          _foldersPage = totalPages;
        } else if (_foldersPage < 1) {
          _foldersPage = 1;
        }

        final startIndex = (_foldersPage - 1) * _foldersPerPage;
        final endIndex = (startIndex + _foldersPerPage > totalRows)
            ? totalRows
            : startIndex + _foldersPerPage;
        final paginatedFolders = folders.sublist(startIndex, endIndex);

        if (!_isGridView) {
          final borderColor = isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.grey.shade200;
          final dividerColor = isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.grey.shade100;

          return Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(archiveStudentFoldersProvider);
                    ref.invalidate(archiveDocumentPageProvider);
                  },
                  child: ListView.builder(
                    padding: EdgeInsets.only(
                      left: isMobile ? 12 : 16,
                      right: isMobile ? 12 : 16,
                      top: isMobile ? 8 : 16,
                      bottom: 16,
                    ),
                    itemCount: paginatedFolders.length,
                    itemBuilder: (ctx, i) {
                      final folder = paginatedFolders[i];
                      final display = _formatFolderDisplay(folder);
                      final isFirst = i == 0;
                      final isLast = i == paginatedFolders.length - 1;
                      final itemRadius = BorderRadius.vertical(
                        top: isFirst ? const Radius.circular(12) : Radius.zero,
                        bottom: isLast
                            ? const Radius.circular(12)
                            : Radius.zero,
                      );
                      final iconColor = _archiveStatusIconColor(
                        folder.studentStatus,
                        isDark,
                      );

                      return RepaintBoundary(
                        child: ClipRRect(
                          borderRadius: itemRadius,
                          child: Container(
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.darkSurfaceCard
                                  : AppColors.surfaceWhite,
                              border: Border(
                                left: BorderSide(color: borderColor),
                                right: BorderSide(color: borderColor),
                                top: isFirst
                                    ? BorderSide(color: borderColor)
                                    : BorderSide.none,
                                bottom: isLast
                                    ? BorderSide(color: borderColor)
                                    : BorderSide.none,
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                GestureDetector(
                                  onSecondaryTapDown: (details) =>
                                      _showFolderContextMenu(
                                        details.globalPosition,
                                        folder,
                                      ),
                                  onLongPressStart: (details) =>
                                      _showFolderContextMenu(
                                        details.globalPosition,
                                        folder,
                                      ),
                                  child: InkWell(
                                    onTap: () {
                                      if (folder.studentId != null) {
                                        setState(() {
                                          _openedFolderStudentId =
                                              folder.studentId;
                                          _openedFolderName = display.title;
                                        });
                                        ref
                                            .read(
                                              archiveDocumentQueryProvider
                                                  .notifier,
                                            )
                                            .setStudentId(folder.studentId);
                                      }
                                    },
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: isMobile ? 12 : 16,
                                        vertical: isMobile ? 10 : 12,
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              color: iconColor.withValues(
                                                alpha: isDark ? 0.16 : 0.10,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: Center(
                                              child: Icon(
                                                Icons.folder_rounded,
                                                size: 22,
                                                color: iconColor,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  display.title,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 13,
                                                    color: isDark
                                                        ? AppColors
                                                              .darkTextPrimary
                                                        : AppColors.textPrimary,
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                                const SizedBox(height: 3),
                                                Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Flexible(
                                                      child: Text(
                                                        display.subtitle,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          color: isDark
                                                              ? AppColors
                                                                    .darkTextSecondary
                                                              : AppColors
                                                                    .textSecondary,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    _buildStudentStatusChip(
                                                      folder.studentStatus ??
                                                          'Archived',
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (_isAdmin)
                                            _buildFolderActionMenu(
                                              folder.studentId!,
                                              display.title,
                                            )
                                          else
                                            Icon(
                                              Icons.chevron_right,
                                              size: 18,
                                              color: isDark
                                                  ? AppColors.darkTextMuted
                                                  : AppColors.textMuted,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                if (!isLast)
                                  Divider(
                                    height: 1,
                                    thickness: 1,
                                    color: dividerColor,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              if (totalPages > 1 && !_searchFocusNode.hasFocus)
                _buildFoldersPagination(totalPages, _foldersPage),
            ],
          );
        }

        // Grid view
        Widget gridView = LayoutBuilder(
          builder: (ctx, c) {
            final cols = isMobile
                ? 2
                : (c.maxWidth / 160.0).floor().clamp(2, 6);
            return GridView.builder(
              padding: EdgeInsets.only(
                left: isMobile ? 10 : 16,
                right: isMobile ? 10 : 16,
                top: isMobile ? 14 : 16,
                bottom: isMobile ? 6 : 16,
              ),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: isMobile ? 10 : 14,
                mainAxisSpacing: isMobile ? 10 : 14,
                mainAxisExtent: isMobile ? 172 : 186,
              ),
              itemCount: paginatedFolders.length,
              itemBuilder: (ctx, i) {
                final folder = paginatedFolders[i];
                final display = _formatFolderDisplay(folder);
                return RepaintBoundary(
                  child: GestureDetector(
                    onSecondaryTapDown: (details) => _showFolderContextMenu(
                      details.globalPosition,
                      folder,
                    ),
                    onLongPressStart: (details) => _showFolderContextMenu(
                      details.globalPosition,
                      folder,
                    ),
                    child: InkWell(
                      onTap: () {
                        if (folder.studentId != null) {
                          setState(() {
                            _openedFolderStudentId = folder.studentId;
                            _openedFolderName = display.title;
                          });
                          ref
                              .read(archiveDocumentQueryProvider.notifier)
                              .setStudentId(folder.studentId);
                        }
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            StyledFolderIcon(
                              jhsCompleted: 0,
                              jhsTotal: 0,
                              shsCompleted: 0,
                              shsTotal: 0,
                              isMobile: isMobile,
                              isArchived: true,
                            ),
                            SizedBox(height: isMobile ? 8 : 10),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Text(
                                display.title,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: isMobile ? 12 : 13,
                                  height: 1.2,
                                  color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              display.subtitle,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );

        return Column(
          children: [
            Expanded(
              child: _buildCardContainer(
                child: gridView,
                isMobile: isMobile,
                isDark: isDark,
              ),
            ),
            if (totalPages > 1 && !_searchFocusNode.hasFocus)
              _buildFoldersPagination(totalPages, _foldersPage),
          ],
        );
      },
    );
  }

  Widget _buildFoldersPagination(int totalPages, int currentPage) {
    if (_searchFocusNode.hasFocus) return const SizedBox.shrink();
    return AppPagination(
      currentPage: currentPage,
      totalPages: totalPages,
      onPageChanged: (p) => setState(() => _foldersPage = p),
    );
  }

  Future<void> _showFolderContextMenu(
    Offset position,
    dynamic folder,
  ) async {
    if (folder.studentId == null) return;
    final studentName =
        '${folder.studentLastName ?? ''}, ${folder.studentFirstName ?? ''}';

    final RenderBox? overlay =
        Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final value = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        position & const Size(40, 40),
        Offset.zero & overlay.size,
      ),
      items: [
        const PopupMenuItem(
          value: 'open',
          child: Row(
            children: [
              Icon(Icons.folder_open, size: 18, color: AppColors.primaryGreen),
              SizedBox(width: 12),
              Text('Open Folder', style: TextStyle(fontSize: 14)),
            ],
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'view_profile',
          child: Row(
            children: [
              Icon(Icons.person, size: 18, color: AppColors.primaryGreen),
              SizedBox(width: 12),
              Text('View Student Profile', style: TextStyle(fontSize: 14)),
            ],
          ),
        ),
      ],
    );

    if (!mounted || value == null) return;
    if (value == 'open') {
      setState(() {
        _openedFolderStudentId = folder.studentId;
        _openedFolderName = studentName;
      });
      ref
          .read(archiveDocumentQueryProvider.notifier)
          .setStudentId(folder.studentId);
    } else if (value == 'view_profile') {
      showStudentProfileModal(
        context,
        studentId: folder.studentId!,
        userRole: widget.userRole,
        hideEnrollmentActions: true,
      );
    }
  }

  Widget _buildFolderActionMenu(int studentId, String studentName) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return PopupMenuButton<String>(
      icon: Icon(Icons.more_vert, size: 18, color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary),
      tooltip: 'Actions',
      onSelected: (val) {
        if (val == 'view_profile') {
          showStudentProfileModal(
            context,
            studentId: studentId,
            userRole: widget.userRole,
            hideEnrollmentActions: true,
          );
        }
      },
      itemBuilder: (ctx) => [
        const PopupMenuItem(
          value: 'view_profile',
          child: Row(
            children: [
              Icon(Icons.person, color: AppColors.primaryGreen, size: 18),
              SizedBox(width: 8),
              Text(
                'View Profile',
                style: TextStyle(fontSize: 14),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ════════════════════════════════════════════════════════════════
  // ALL ARCHIVED DOCS TAB
  // ════════════════════════════════════════════════════════════════
  Widget _buildDocumentsTab(
    AsyncValue<DocumentPage> docState,
    ArchiveDocumentQueryParams query,
    bool isMobile,
  ) {
    return _buildArchiveDocumentsView(
      docState: docState,
      query: query,
      isMobile: isMobile,
      isFolderMode: false,
    );
  }

  // ════════════════════════════════════════════════════════════════
  // ARCHIVE LIST VIEW
  // ════════════════════════════════════════════════════════════════
  Widget _buildArchiveDocumentsView({
    required AsyncValue<DocumentPage> docState,
    required ArchiveDocumentQueryParams query,
    required bool isMobile,
    bool isFolderMode = false,
  }) {
    final DocumentPage? pageData = docState.valueOrNull;
    final bool isLoading = docState.isLoading;
    final bool hasError = docState.hasError && !isLoading;

    if (!isLoading && pageData != null) {
      _lastLoadedArchiveStudentId = query.studentId;
    }

    if (pageData != null && pageData.totalPages > 0) {
      _lastDocTotalPages = pageData.totalPages;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bool showSkeleton = isLoading &&
        (pageData == null ||
            (isFolderMode && _lastLoadedArchiveStudentId != query.studentId) ||
            (!isFolderMode &&
                _lastLoadedArchiveStudentId != null &&
                query.studentId == null));

    Widget content;
    if (showSkeleton) {
      // Use list skeleton loader when in list mode, grid skeleton loader in grid mode
      content = _isGridView
          ? _buildCardContainer(
              child: const FolderSkeletonLoader(count: 6),
              isMobile: isMobile,
              isDark: isDark,
            )
          : const DocumentListSkeletonLoader(count: 8, isFolder: false);
    } else if (hasError) {
      content = _buildCardContainer(
        child: _buildErrorState(docState.error.toString()),
        isMobile: isMobile,
        isDark: isDark,
      );
    } else if (pageData == null) {
      content = _isGridView
          ? _buildCardContainer(
              child: const FolderSkeletonLoader(count: 6),
              isMobile: isMobile,
              isDark: isDark,
            )
          : const DocumentListSkeletonLoader(count: 8, isFolder: false);
    } else {
      final List<DocumentModel> documents =
          (isFolderMode && _openedFolderStudentId != null)
              ? pageData.documents
                  .where((d) => d.studentId == _openedFolderStudentId)
                  .toList()
              : pageData.documents;
      if (documents.isEmpty) {
        content = _buildCardContainer(
          child: _buildEmptyState(
            isFolderMode
                ? 'No archived documents for this student.'
                : 'No archived documents found.\nAdjust filters or search terms.',
          ),
          isMobile: isMobile,
          isDark: isDark,
        );
      } else {
        content = _isGridView
            ? _buildCardContainer(
                child: _buildArchiveGridView(
                  documents,
                  isMobile,
                  isFolderMode: isFolderMode,
                ),
                isMobile: isMobile,
                isDark: isDark,
              )
            : _buildArchiveListView(
                documents,
                isMobile,
                isFolderMode: isFolderMode,
              );
      }
    }

    final bool showPagination = !hasError && _lastDocTotalPages > 1 && !_searchFocusNode.hasFocus;

    return Column(
      children: [
        Expanded(child: content),
        if (showPagination)
          _buildPagination(_lastDocTotalPages, query.page)
        else if (isFolderMode)
          SizedBox(height: isMobile ? 76 : 16)
        else
          const SizedBox(height: 16),
      ],
    );
  }

  // ════════════════════════════════════════════════════════════════
  // ARCHIVE LIST VIEW
  // ════════════════════════════════════════════════════════════════
  Widget _buildArchiveListView(
    List<DocumentModel> documents,
    bool isMobile, {
    bool isFolderMode = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.grey.shade200;
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.grey.shade100;

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(archiveDocumentPageProvider);
      },
      child: ListView.builder(
        padding: EdgeInsets.only(
          left: isMobile ? 12 : 16,
          right: isMobile ? 12 : 16,
          top: isMobile ? 8 : 16,
          bottom: 16,
        ),
        itemCount: documents.length,
        itemBuilder: (ctx, i) {
          final doc = documents[i];
          final isFirst = i == 0;
          final isLast = i == documents.length - 1;
          final itemRadius = BorderRadius.vertical(
            top: isFirst ? const Radius.circular(12) : Radius.zero,
            bottom: isLast ? const Radius.circular(12) : Radius.zero,
          );

          return RepaintBoundary(
            child: ClipRRect(
              borderRadius: itemRadius,
              child: Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.darkSurfaceCard
                      : AppColors.surfaceWhite,
                  border: Border(
                    left: BorderSide(color: borderColor),
                    right: BorderSide(color: borderColor),
                    top: isFirst
                        ? BorderSide(color: borderColor)
                        : BorderSide.none,
                    bottom: isLast
                        ? BorderSide(color: borderColor)
                        : BorderSide.none,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FileFolderCard(
                      document: doc,
                      isGrid: false,
                      userRole: widget.userRole,
                      isArchiveScreen: true,
                      showStudentName: !isFolderMode,
                      isMultiSelectMode: _isMultiSelectMode,
                      isSelected: _selectedDocumentIds.contains(doc.id),
                      onIconTap: () {
                        setState(() {
                          if (!_isMultiSelectMode) {
                            _isMultiSelectMode = true;
                            _selectedDocumentIds.add(doc.id);
                          } else {
                            if (_selectedDocumentIds.contains(doc.id)) {
                              _selectedDocumentIds.remove(doc.id);
                            } else {
                              _selectedDocumentIds.add(doc.id);
                            }
                          }
                        });
                      },
                      onSelectedChanged: (val) {
                        setState(() {
                          if (val == true) {
                            _selectedDocumentIds.add(doc.id);
                          } else {
                            _selectedDocumentIds.remove(doc.id);
                          }
                        });
                      },
                      onTap: () {
                        if (_isMultiSelectMode) {
                          setState(() {
                            if (_selectedDocumentIds.contains(doc.id)) {
                              _selectedDocumentIds.remove(doc.id);
                            } else {
                              _selectedDocumentIds.add(doc.id);
                            }
                          });
                        } else {
                          _handlePreview(doc);
                        }
                      },
                      onActionSelected: (a) => _handleDocumentAction(a, doc),
                      onOpenFolder: (!isFolderMode && doc.studentId != null)
                          ? () => _navigateToStudentFolderFromDoc(doc)
                          : null,
                      onViewProfile: (sid) => showStudentProfileModal(
                        context,
                        studentId: sid,
                        userRole: widget.userRole,
                        hideEnrollmentActions: true,
                      ),
                    ),
                    if (!isLast)
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: dividerColor,
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // ════════════════════════════════════════════════════════════════
  // ARCHIVE GRID VIEW
  // ════════════════════════════════════════════════════════════════
  Widget _buildArchiveGridView(
    List<DocumentModel> documents,
    bool isMobile, {
    bool isFolderMode = false,
  }) {
    return LayoutBuilder(
      builder: (ctx, c) {
        final isMobileGrid = isMobile;
        final cols = isMobileGrid
            ? 2
            : (c.maxWidth / 160.0).floor().clamp(2, 6);
        final aspect = isMobileGrid ? 0.82 : 0.95;
        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(archiveDocumentPageProvider);
          },
          child: GridView.builder(
            padding: EdgeInsets.only(
              left: isMobileGrid ? 10 : 16,
              right: isMobileGrid ? 10 : 16,
              top: isMobileGrid ? 12 : 16,
              bottom: isMobileGrid ? 6 : 16,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: isMobileGrid ? 10 : 12,
              mainAxisSpacing: isMobileGrid ? 10 : 12,
              childAspectRatio: aspect,
            ),
            itemCount: documents.length,
            itemBuilder: (ctx, i) => FileFolderCard(
              document: documents[i],
              isGrid: true,
              userRole: widget.userRole,
              isArchiveScreen: true,
              isMultiSelectMode: _isMultiSelectMode,
              isSelected: _selectedDocumentIds.contains(documents[i].id),
              onIconTap: () {
                setState(() {
                  if (!_isMultiSelectMode) {
                    _isMultiSelectMode = true;
                    _selectedDocumentIds.add(documents[i].id);
                  } else {
                    if (_selectedDocumentIds.contains(documents[i].id)) {
                      _selectedDocumentIds.remove(documents[i].id);
                    } else {
                      _selectedDocumentIds.add(documents[i].id);
                    }
                  }
                });
              },
              onSelectedChanged: (val) {
                setState(() {
                  if (val == true) {
                    _selectedDocumentIds.add(documents[i].id);
                    _isMultiSelectMode = true;
                  } else {
                    _selectedDocumentIds.remove(documents[i].id);
                  }
                });
              },
              onTap: () {
                if (_isMultiSelectMode) {
                  setState(() {
                    if (_selectedDocumentIds.contains(documents[i].id)) {
                      _selectedDocumentIds.remove(documents[i].id);
                    } else {
                      _selectedDocumentIds.add(documents[i].id);
                    }
                  });
                } else {
                  _handlePreview(documents[i]);
                }
              },
              onActionSelected: (a) => _handleDocumentAction(a, documents[i]),
              onOpenFolder: (!isFolderMode && documents[i].studentId != null)
                  ? () => _navigateToStudentFolderFromDoc(documents[i])
                  : null,
              onViewProfile: (sid) => showStudentProfileModal(
                context,
                studentId: sid,
                userRole: widget.userRole,
                hideEnrollmentActions: true,
              ),
            ),
          ),
        );
      },
    );
  }
  // ════════════════════════════════════════════════════════════════
  // PAGINATION
  // ════════════════════════════════════════════════════════════════
  Widget _buildPagination(int totalPages, int currentPage) {
    if (_searchFocusNode.hasFocus) return const SizedBox.shrink();
    return AppPagination(
      currentPage: currentPage,
      totalPages: totalPages,
      onPageChanged: (p) =>
          ref.read(archiveDocumentQueryProvider.notifier).setPage(p),
    );
  }

  // ════════════════════════════════════════════════════════════════
  // HELPERS
  // ════════════════════════════════════════════════════════════════
  Widget _buildEmptyState(String message) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.inventory_2_outlined,
            size: 64,
            color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(String error) {
    return AppErrorState.fromError(
      error: error,
      onRetry: () {
        ref.invalidate(archiveDocumentPageProvider);
        ref.invalidate(archiveStudentFoldersProvider);
      },
    );
  }

  Color _archiveStatusIconColor(String? status, bool isDark) {
    return switch (status) {
      'Transferred' => isDark ? Colors.amber.shade300 : Colors.amber.shade700,
      'Graduated' => isDark ? const Color(0xFF34D399) : AppColors.primaryGreen,
      _ => isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
    };
  }

  Widget _buildStudentStatusChip(String status) {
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

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: fg.withValues(alpha: 0.3)),
          ),
          child: Text(
            status,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ),
      ],
    );
  }
}
