import 'dart:async';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/external_document_service.dart';
import '../../../domain/entities/folder_model.dart';
import '../../shared/inputs/app_search_bar.dart';
import '../../providers/archives_provider.dart';
import '../../providers/document_provider.dart';
import '../../providers/student_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/setup_provider.dart';
import '../../../domain/entities/setup_models.dart';
import '../../shared/dialogs/document_properties_dialog.dart';
import '../../shared/widgets/adaptive_side_sheet.dart';
import '../../shared/widgets/app_pagination.dart';
import '../../shared/widgets/app_error_state.dart';
import '../../shared/widgets/app_empty_state.dart';
import '../../shared/widgets/app_guided_tour.dart';
import '../../shared/widgets/app_skeleton_loader.dart';
import '../../providers/navigation_provider.dart';

import '../../shared/dialogs/success_dialog.dart';
import '../../shared/dialogs/error_dialog.dart';
import 'widgets/file_folder_card.dart';
import 'widgets/upload_ocr_modal.dart';
import 'widgets/print_queue_modal.dart';
import 'widgets/student_profile_modal.dart';
import 'widgets/document_preview_modal.dart';
import 'widgets/document_version_history_sheet.dart';
import 'widgets/upload_version_modal.dart';
import 'widgets/download_guide_dialog.dart';
import '../../../core/utils/download_service.dart';
import '../../../core/network/api_constants.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'widgets/recycle_bin_modal.dart';
import 'widgets/student_archives_modal.dart';
import 'widgets/bulk_operations_bar.dart';
import 'widgets/styled_folder_icon.dart';
import '../../../domain/entities/document_model.dart';
import 'widgets/folder_filter_dialog.dart';
import 'widgets/document_type_filter_dialog.dart';
import 'widgets/document_requirements_view.dart';
import 'widgets/requirements_settings_modal.dart';
import '../templates/templates_screen.dart';

class DocumentsScreen extends ConsumerStatefulWidget {
  /// Tour key attached to the mobile/Android header Upload CTA in
  /// `AndroidBottomNavLayout` (where the desktop Upload button is hidden).
  static final GlobalKey mobileUploadTourKey = GlobalKey();
  static final GlobalKey mobilePrintQueueTourKey = GlobalKey();

  final String userRole;

  /// When set, the screen auto-filters to this student's documents
  final int? initialStudentId;

  const DocumentsScreen({
    super.key,
    this.userRole = 'teacher',
    this.initialStudentId,
  });

  @override
  ConsumerState<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends ConsumerState<DocumentsScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final FocusNode _shortcutFocusNode = FocusNode();
  final GlobalKey _searchBarKey = GlobalKey();
  final GlobalKey _tourUploadKey = GlobalKey();
  final GlobalKey _tourFilterKey = GlobalKey();
  final GlobalKey _tourQueueBinKey = GlobalKey();
  final GlobalKey _tourContentKey = GlobalKey();
  bool _tourAutoCheckInProgress = false;
  Timer? _debounce;
  bool _isGridView = false;
  late final TabController _tabController;
  bool _skipFilterClearOnNextTabChange = false;

  // --- Windows Explorer State Variables ---
  int? _openedFolderStudentId;
  String? _openedFolderName;
  int? _lastLoadedDocStudentId;

  // Filter values — kept in sync with provider
  String _selectedStatus = 'All Statuses';
  String _selectedDocumentType = 'All Types';
  String _selectedGradeLevel = 'All Grades';
  String _selectedSection = 'All Sections';

  // Cached doc type lists for filter expansion
  List<String> _jhsItems = [];
  List<String> _shsItems = [];

  // Selection states
  bool _isMultiSelectMode = false;
  final Set<int> _selectedDocumentIds = {};

  Timer? _pollingTimer;
  ProviderSubscription<String>? _tabListener;
  ProviderSubscription<OpenedFolderData?>? _folderListener;

  // Pagination for folders
  int _foldersPage = 1;
  final int _foldersPerPage = 20;

  // Track document pagination so bar stays permanently visible while switching pages
  int _lastDocTotalPages = 1;

  @override
  void initState() {
    super.initState();
    // 3 tabs: 0=Folders, 1=Documents, 2=Requirements
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _searchFocusNode.addListener(_onSearchFocusChanged);

    if (!kIsWeb) {
      _pollingTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted &&
            ref.read(authProvider).valueOrNull != null &&
            ref.read(activeTabProvider) == 'Documents') {
          if (_tabController.index == 0) {
            ref.invalidate(foldersProvider);
            ref.invalidate(studentFoldersProvider);
          } else if (_tabController.index == 1) {
            ref.invalidate(documentPageProvider);
          } else if (_tabController.index == 2) {
            ref.invalidate(requirementsSettingsProvider);
          }
        }
      });
    }

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // Initialize active academic year in background for folder filtering
      if (ref.read(documentQueryProvider).schoolYear.isEmpty) {
        List<AcademicYearModel> years =
            ref.read(academicYearsListProvider).asData?.value ?? [];
        if (years.isEmpty) {
          try {
            years = await ref.read(academicYearsListProvider.future);
          } catch (_) {}
        }
        final active = years.cast<AcademicYearModel?>().firstWhere(
          (y) => y?.status.toLowerCase() == 'active',
          orElse: () => null,
        );
        if (active != null && active.yearRange.isNotEmpty && mounted) {
          ref.read(documentQueryProvider.notifier).setSchoolYear(active.yearRange);
        }
      }

      // If a specific student was passed, jump to Folders tab and open that folder
      final initialFolder = ref.read(openedFolderProvider);
      if (initialFolder != null) {
        setState(() {
          _openedFolderStudentId = initialFolder.id;
          _openedFolderName = initialFolder.name;
        });
        ref.read(documentQueryProvider.notifier).setStudentId(initialFolder.id);
      } else if (widget.initialStudentId != null) {
        setState(() {
          _openedFolderStudentId = widget.initialStudentId;
          _openedFolderName = 'Student Documents';
        });
        ref
            .read(documentQueryProvider.notifier)
            .setStudentId(widget.initialStudentId);
      }
    });

    _tabController.addListener(() {
      setState(() {}); // Ensure header title updates immediately on tab change
      // Refresh and reset states strictly when the tab transition has completed
      if (!_tabController.indexIsChanging) {
        setState(() {
          _isMultiSelectMode = false;
          _selectedDocumentIds.clear();
        });

        if (_skipFilterClearOnNextTabChange) {
          _skipFilterClearOnNextTabChange = false;
        } else {
          _clearFilters();
        }

        // Refresh data to keep UI real-time
        ref.invalidate(documentPageProvider);
        ref.invalidate(foldersProvider);
        ref.invalidate(studentFoldersProvider);
        ref.invalidate(trashDocumentsProvider);
        if (_tabController.index == 2) {
          ref.invalidate(requirementsSettingsProvider);
        }

        if (_tabController.index != 0 && _openedFolderStudentId != null) {
          setState(() {
            _openedFolderStudentId = null;
            _openedFolderName = null;
          });
          ref.read(openedFolderProvider.notifier).setFolder(null);
          ref.read(documentQueryProvider.notifier).setStudentId(null);
        }
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(activeTabProvider) == 'Documents') {
        _shortcutFocusNode.requestFocus();
      }
      ref.read(documentQueryProvider.notifier).setPage(1);

      _tabListener = ref.listenManual<String>(activeTabProvider, (
        previous,
        next,
      ) {
        if (!mounted) return;
        if (next != 'Documents') {
          ref.read(openedFolderProvider.notifier).setFolder(null);
          setState(() {
            _openedFolderStudentId = null;
            _openedFolderName = null;
            _isMultiSelectMode = false;
            if (_searchController.text.isNotEmpty) _searchController.clear();
            _selectedDocumentIds.clear();
          });
          ref.read(documentQueryProvider.notifier).reset();
          if (mounted && _tabController.index != 0) {
            _tabController.index = 0;
          }
        } else {
          Future.delayed(const Duration(milliseconds: 120), () {
            if (mounted) {
              _shortcutFocusNode.requestFocus();
            }
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _maybeAutoStartDocumentsTour();
          });
        }
      });

      _folderListener = ref.listenManual<OpenedFolderData?>(
        openedFolderProvider,
        (previous, current) {
          if (!mounted) return;
          if (current != null && current.id != _openedFolderStudentId) {
            setState(() {
              _openedFolderStudentId = current.id;
              _openedFolderName = current.name;
            });
            if (mounted && _tabController.index != 0) {
              _tabController.index = 0;
            }
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              ref.read(documentQueryProvider.notifier).setStudentId(current.id);
            });
          }
        },
      );
      ref.read(tabBackRegistryProvider).register('Documents', _handleTabBack);
      _maybeAutoStartDocumentsTour();
    });
  }

  Future<void> _maybeAutoStartDocumentsTour() async {
    if (_tourAutoCheckInProgress) return;
    _tourAutoCheckInProgress = true;
    try {
      await Future.delayed(const Duration(milliseconds: 800));
      if (!mounted ||
          GuidedTourService.isRunning ||
          ref.read(activeTabProvider) != 'Documents') {
        return;
      }
      final user = ref.read(authProvider).valueOrNull;
      if (user == null) return;
      final shouldStart = await GuidedTourService.shouldAutoStart(
        user.id,
        scope: 'documents',
      );
      if (!mounted ||
          !shouldStart ||
          GuidedTourService.isRunning ||
          ref.read(activeTabProvider) != 'Documents') {
        return;
      }
      _startDocumentsTour(markUserId: user.id);
    } finally {
      _tourAutoCheckInProgress = false;
    }
  }

  void _startDocumentsTour({int? markUserId}) {
    if (!mounted) return;
    final hasMobilePrintBtn =
        DocumentsScreen.mobilePrintQueueTourKey.currentContext != null;
    GuidedTourService.start(
      context,
      steps: [
        TourStep(
          id: 'docs_upload',
          title: 'Upload & 1 Type → Auto-Match',
          description:
              'Upload a single file or batch-upload one document type and let TIS RMS auto-match files to students by LRN/name.',
          icon: Icons.cloud_upload_outlined,
          targetKey: _tourUploadKey.currentContext != null
              ? _tourUploadKey
              : DocumentsScreen.mobileUploadTourKey,
        ),
        TourStep(
          id: 'docs_filter',
          title: 'Search & Filter Folders',
          description:
              'Search by student or filename, filter by document type, or switch between Student Folders and All Documents.',
          icon: Icons.manage_search_rounded,
          targetKey: _tourFilterKey,
          onBeforeStep: () {
            if (_tabController.index != 0) _tabController.animateTo(0);
          },
        ),
        if (hasMobilePrintBtn) ...[
          TourStep(
            id: 'docs_print_queue',
            title: 'Print Queue',
            description:
                'Queue multiple documents for batch printing and manage your print list.',
            icon: Icons.print_outlined,
            targetKey: DocumentsScreen.mobilePrintQueueTourKey,
          ),
          TourStep(
            id: 'docs_more_options',
            title: 'More Options & Recycle Bin',
            description:
                'Switch between List and Grid view, open Document Templates, restore deleted files from the Recycle Bin, or view the Download Guide.',
            icon: Icons.more_vert_rounded,
            targetKey: _tourQueueBinKey,
          ),
        ] else
          TourStep(
            id: 'docs_queue_bin',
            title: 'Print Queue & More Options',
            description:
                'Queue multiple documents for batch printing, or open More Options (⋮) for Grid view, Document Templates, Recycle Bin, and Download Guide.',
            icon: Icons.print_outlined,
            targetKey: _tourQueueBinKey,
          ),
        TourStep(
          id: 'docs_actions',
          title: 'File Actions (⋯)',
          description:
              'In All Documents, open any file menu (⋯) to Preview, Open With, Edit in your default app, Upload New Version, or check Version History.',
          icon: Icons.more_horiz_rounded,
          targetKey: _tourContentKey,
          onBeforeStep: () {
            if (_tabController.index != 1) _tabController.animateTo(1);
          },
        ),
      ],
      onComplete: () {
        if (markUserId != null) {
          GuidedTourService.markCompleted(markUserId, scope: 'documents');
        }
      },
    );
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
      ref.read(openedFolderProvider.notifier).setFolder(null);
      ref.read(documentQueryProvider.notifier).setStudentId(null);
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
      ref.read(openedFolderProvider.notifier).setFolder(null);
      ref.read(documentQueryProvider.notifier).setStudentId(null);
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    try {
      ref.read(tabBackRegistryProvider).unregister('Documents');
    } catch (_) {}
    _tabListener?.close();
    _folderListener?.close();
    _pollingTimer?.cancel();
    _tabController.dispose();
    _searchController.dispose();
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _searchFocusNode.dispose();
    _shortcutFocusNode.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearchFocusChanged() {
    if (mounted) setState(() {});
  }

  void _onSearchChanged(String query) {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      setState(() => _foldersPage = 1);
      ref.read(documentQueryProvider.notifier).setSearch(query);
    });
  }

  void _onSearchSubmitted(String query) {
    _debounce?.cancel();
    setState(() => _foldersPage = 1);
    ref.read(documentQueryProvider.notifier).setSearch(query);
  }

  void _applyFilters() {
    setState(() {
      _foldersPage = 1;
      _lastDocTotalPages = 1;
    });
    final n = ref.read(documentQueryProvider.notifier);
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
    n.setSection(
      _selectedSection == 'All Sections' ? '' : _selectedSection,
    );
  }

  void _clearFilters() {
    final activeYear = ref.read(academicYearsListProvider).asData?.value.cast<AcademicYearModel?>().firstWhere(
      (y) => y?.status.toLowerCase() == 'active',
      orElse: () => null,
    );
    final activeYearRange = activeYear?.yearRange ?? '';

    setState(() {
      _foldersPage = 1;
      _lastDocTotalPages = 1;
      _selectedStatus = 'All Statuses';
      _selectedDocumentType = 'All Types';
      _selectedGradeLevel = 'All Grades';
      _selectedSection = 'All Sections';
      _searchController.clear();
    });
    ref.read(documentQueryProvider.notifier).reset();
    if (activeYearRange.isNotEmpty) {
      ref.read(documentQueryProvider.notifier).setSchoolYear(activeYearRange);
    }
    _applyFilters();
  }

  void _showFolderFilterDialog(BuildContext context) {
    final currentQuery = ref.read(documentQueryProvider);
    FolderFilterDialog.show(context, query: currentQuery).then((_) {
      if (!mounted) return;
      // Re-read query in case it was updated by the dialog
      final updatedQuery = ref.read(documentQueryProvider);
      setState(() {
        _selectedGradeLevel = updatedQuery.gradeLevel.isEmpty ? 'All Grades' : updatedQuery.gradeLevel;
        _selectedSection = updatedQuery.section.isEmpty ? 'All Sections' : updatedQuery.section;
      });
      // The dialog already updates the notifier, so we just invalidate the providers
      ref.invalidate(foldersProvider);
      ref.invalidate(studentFoldersProvider);
    });
  }

  void _handleAction(String action, DocumentModel document) async {
    final documentId = document.id;
    final studentId = document.studentId;

    if (action == 'select') {
      setState(() {
        _isMultiSelectMode = true;
        _selectedDocumentIds.add(documentId);
      });
    } else if (action == 'properties') {
      DocumentPropertiesDialog.show(context, document: document);
    } else if (action == 'view_profile' && studentId != null) {
      showStudentProfileModal(
        context,
        studentId: studentId,
        userRole: widget.userRole,
        hideEnrollmentActions: true,
      );
    } else if (action == 'delete') {
      _confirmDelete(documentId);
    } else if (action == 'queue') {
      try {
        await ref
            .read(printQueueMutationProvider.notifier)
            .addToQueue(documentId);
        if (!mounted) return;
        showSuccessDialog(context, message: 'Added to Print List.');
      } catch (e) {
        if (!mounted) return;
        final msg = e.toString().replaceFirst('Exception: ', '');
        showErrorDialog(context, 'Failed to Add', msg);
      }
    } else if (action == 'copy') {
      try {
        await ref
            .read(documentMutationProvider.notifier)
            .copyDocument(documentId);
        if (!mounted) return;
        showSuccessDialog(context, message: 'Document copied.');
      } catch (e) {
        if (!mounted) return;
        showErrorDialog(context, 'Copy Failed', e.toString());
      }
    } else if (action == 'preview') {
      showDocumentPreview(context: context, document: document);
    } else if (action == 'download') {
      try {
        final token = await const FlutterSecureStorage().read(key: 'jwt_token');
        if (token == null) return;
        final url =
            '${ApiConstants.baseUrl}/documents/${document.id}/view?token=$token&download=true';

        final savedPath = await DownloadService.downloadFile(
          url: url,
          fileName: document.fileName,
        );
        if (!mounted) return;
        showSuccessDialog(
          context,
          message: 'Document downloaded successfully.',
          filePath: savedPath,
          notes: 'The document has been saved to your downloads folder.',
        );
      } catch (e) {
        if (!mounted) return;
        showErrorDialog(context, 'Download Failed', e.toString());
      }
    } else if (action == 'archive') {
      _confirmArchive(document);

    } else if (action == 'open_with') {
      await ExternalDocumentService.openWith(context, document: document);
    } else if (action == 'edit') {
      await ExternalDocumentService.editInDefaultApp(
        context,
        document: document,
      );
    } else if (action == 'upload_version') {
      await UploadVersionModal.show(context, document: document);
    } else if (action == 'version_history') {
      showDocumentVersionHistory(context, document: document);
    } else if (action == 'restore') {
      try {
        await ref
            .read(documentMutationProvider.notifier)
            .updateStatus(documentId, 'Completed');
        if (!mounted) return;
        showSuccessDialog(context, message: 'Document restored to active documents.');
        ref.invalidate(documentPageProvider);
      } catch (e) {
        if (!mounted) return;
        showErrorDialog(context, 'Restore Failed', e.toString());
      }
    }
  }

  void _confirmArchive(DocumentModel document) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.archive_outlined, color: AppColors.primaryGreen),
            SizedBox(width: 8),
            Text('Archive Document'),
          ],
        ),
        content: Text(
          'Are you sure you want to archive "${document.fileName}"?\n\nIt will be moved to the Archive Screen and hidden from active documents.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CANCEL'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryGreen,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await ref
                    .read(documentMutationProvider.notifier)
                    .updateStatus(document.id, 'Archived');
                if (!mounted) return;
                showSuccessDialog(
                  context,
                  message: 'Document moved to Archive Screen.',
                );
              } catch (e) {
                if (!mounted) return;
                showErrorDialog(context, 'Archive Failed', e.toString());
              }
            },
            child: const Text('ARCHIVE'),
          ),
        ],
      ),
    );
  }

  void _confirmDelete(int id) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.error),
            SizedBox(width: 8),
            Text('Delete Document', style: TextStyle(color: AppColors.error)),
          ],
        ),
        content: const Text(
          'Are you sure you want to move this document to the Recycle Bin?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CANCEL'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await ref
                    .read(documentMutationProvider.notifier)
                    .deleteDocument(id);
                if (!mounted) return;
                showSuccessDialog(
                  context,
                  message: 'Document moved to Recycle Bin.',
                );
              } catch (e) {
                if (!mounted) return;
                showErrorDialog(context, 'Delete Failed', e.toString());
              }
            },
            child: const Text('DELETE'),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // NEW FOLDER & BATCH ACTIONS HELPERS
  // ══════════════════════════════════════════════════════════════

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

  Future<void> _handleBatchCopy() async {
    try {
      await ref
          .read(documentMutationProvider.notifier)
          .bulkCopy(_selectedDocumentIds.toList());
      setState(() {
        _selectedDocumentIds.clear();
        _isMultiSelectMode = false;
      });
      if (!mounted) return;
      showSuccessDialog(
        context,
        message: 'Selected documents copied successfully.',
      );
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(
        context,
        'Copy Failed',
        e.toString().replaceFirst('Exception: ', ''),
      );
    }
  }

  Future<void> _handleBatchDownload() async {
    try {
      final token = await const FlutterSecureStorage().read(key: 'jwt_token');
      if (token == null) return;

      final docs = ref.read(documentPageProvider).valueOrNull?.documents ?? [];
      int successCount = 0;

      for (final docId in _selectedDocumentIds) {
        final doc = docs.where((d) => d.id == docId).firstOrNull;
        if (doc == null) continue;
        final url =
            '${ApiConstants.baseUrl}/documents/${doc.id}/view?token=$token&download=true';
        await DownloadService.downloadFile(url: url, fileName: doc.fileName);
        successCount++;
      }

      setState(() {
        _selectedDocumentIds.clear();
        _isMultiSelectMode = false;
      });
      if (!mounted) return;
      showSuccessDialog(
        context,
        message: 'Successfully downloaded $successCount documents.',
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
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(
        context,
        'Status Update Failed',
        e.toString().replaceFirst('Exception: ', ''),
      );
    }
  }

  Future<void> _handleBatchDelete() async {
    final count = _selectedDocumentIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.error),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'Delete Documents',
                style: TextStyle(color: AppColors.error, fontSize: 17),
              ),
            ),
          ],
        ),
        content: Text(
          'Are you sure you want to move $count document${count > 1 ? 's' : ''} to the Recycle Bin?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('CANCEL'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('DELETE'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref
          .read(documentMutationProvider.notifier)
          .bulkDelete(_selectedDocumentIds.toList());
      setState(() {
        _selectedDocumentIds.clear();
        _isMultiSelectMode = false;
      });
      if (!mounted) return;
      showSuccessDialog(
        context,
        message: 'Moved $count document${count > 1 ? 's' : ''} to Recycle Bin.',
      );
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(
        context,
        'Delete Failed',
        e.toString().replaceFirst('Exception: ', ''),
      );
    }
  }

  Widget _buildInlineMultiSelectHeader(List<DocumentModel> pageDocs) {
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
      onBatchCopy: _handleBatchCopy,
      onBatchDownload: _handleBatchDownload,
      onBatchStatus: _handleBatchStatus,
      onBatchArchive: () => _handleBatchStatus('Archived'),
      onBatchDelete: _handleBatchDelete,
    );
  }

  @override
  Widget build(BuildContext context) {
    final docState = ref.watch(documentPageProvider);
    final query = ref.watch(documentQueryProvider);
    final requirementsAsync = ref.watch(documentRequirementsProvider);
    final academicYearsAsync = ref.watch(academicYearsProvider);
    final statusesAsync = ref.watch(documentStatusesProvider);
    final screenW = MediaQuery.of(context).size.width;
    final isMobile = screenW < 700;
    final isStudentFiltered = query.studentId != null;
    final isFolderOpened = _openedFolderStudentId != null;

    ref.listen<DocumentQueryParams>(documentQueryProvider, (previous, next) {
      if (_searchController.text != next.search) {
        _searchController.text = next.search;
      }
    });

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          _showSearchDialog(context);
        },
        const SingleActivator(LogicalKeyboardKey.keyU, control: true): () {
          UploadOcrModal.show(
            context,
            prefilledStudentId:
                _openedFolderStudentId ?? widget.initialStudentId,
            prefilledLrn: ref.read(openedFolderProvider)?.lrn,
          );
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
        behavior: HitTestBehavior.translucent,
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor: Colors.transparent,
          floatingActionButton: null,
        bottomNavigationBar: null,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Top Header or Inline Multi-Select Header ──
              if (_isMultiSelectMode)
                _buildInlineMultiSelectHeader(
                  docState.valueOrNull?.documents ?? const <DocumentModel>[],
                )
              else
                _buildTopHeader(
                  isMobile,
                  isStudentFiltered,
                  query,
                  isFolderOpened,
                  docState,
                  requirementsAsync,
                  academicYearsAsync,
                  statusesAsync,
                ),

              // ── Tab Body ──
              Expanded(
                child: Stack(
                  key: _tourContentKey,
                  children: [
                    Positioned.fill(
                      child: TabBarView(
                        controller: _tabController,
                        physics: const NeverScrollableScrollPhysics(),
                        children: [
                          // Tab 0: Student Folders
                          _buildFoldersTab(
                            docState,
                            query,
                            isMobile,
                            screenW,
                          ),

                          // Tab 1: All Documents
                          _buildDocumentsView(
                            docState: docState,
                            query: query,
                            isMobile: isMobile,
                            isFolderMode: false,
                          ),

                          // Tab 2: Document Requirements Workflow
                          DocumentRequirementsView(
                            userRole: widget.userRole,
                            onFilterByDocumentType: (type) {
                              _skipFilterClearOnNextTabChange = true;
                              setState(() {
                                _selectedDocumentType = type;
                              });
                              _tabController.animateTo(1);
                              _applyFilters();
                            },
                            onSwitchToDocumentsTab: () {
                              _tabController.animateTo(1);
                            },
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
      ),
      ),
    );
  }

  Future<void> _showSearchDialog(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _searchFocusNode.requestFocus();
      }
    });

    await showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (context) {
        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, kToolbarHeight + 24, 16, 0),
            child: Material(
              color: isDark ? AppColors.darkSurfaceCard : Colors.white,
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              child: AppSearchBar(
                key: _searchBarKey,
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

  void _openFolder(dynamic folder) {
    final sId = folder.studentId as int?;
    if (sId == null) return;
    final String name = folder is FolderModel
        ? _formatFolderDisplay(folder).title
        : (folder.name as String? ?? 'Student');
    final String? lrn = (folder is FolderModel ? folder.studentLrn : null);

    setState(() {
      _openedFolderStudentId = sId;
      _openedFolderName = name;
    });
    ref.read(documentQueryProvider.notifier).setStudentId(sId);
    ref.read(openedFolderProvider.notifier).setFolder(
      OpenedFolderData(id: sId, name: name, lrn: lrn),
    );
    _searchFocusNode.unfocus();
    _searchController.clear();
    ref.read(documentQueryProvider.notifier).setSearch('');
  }

  void _navigateToStudentFolderFromDoc(DocumentModel doc) {
    if (doc.studentId == null) return;
    final trimmedName = doc.studentName?.trim();
    final name = (trimmedName != null && trimmedName.isNotEmpty)
        ? trimmedName
        : 'Student Documents';
    _skipFilterClearOnNextTabChange = true;
    setState(() {
      _openedFolderStudentId = doc.studentId;
      _openedFolderName = name;
    });
    _tabController.animateTo(0);
    ref.read(documentQueryProvider.notifier).setStudentId(doc.studentId);
    ref.read(openedFolderProvider.notifier).setFolder(
      OpenedFolderData(
        id: doc.studentId!,
        name: name,
        lrn: doc.studentLrn,
      ),
    );
    _searchFocusNode.unfocus();
    _searchController.clear();
    ref.read(documentQueryProvider.notifier).setSearch('');
  }

  void _closeFolder() {
    setState(() {
      _openedFolderStudentId = null;
      _openedFolderName = null;
    });
    ref.read(openedFolderProvider.notifier).setFolder(null);
    ref.read(documentQueryProvider.notifier).setStudentId(null);
    _clearFilters();
    ref.invalidate(documentPageProvider);
    ref.invalidate(foldersProvider);
    ref.invalidate(studentFoldersProvider);
  }

  Widget _buildSegmentedTabSwitcher(bool isDark, bool isMobile, bool isMobileOrAndroid) {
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
            icon: Icons.description_outlined,
            activeIcon: Icons.description_rounded,
            label: isMobile ? 'Documents' : 'All Documents',
            isSelected: activeIndex == 1,
            isDark: isDark,
            isMobile: isMobile,
            isMobileOrAndroid: isMobileOrAndroid,
          ),
          const SizedBox(width: 2),
          _buildSegmentedTabItem(
            index: 2,
            icon: Icons.assignment_outlined,
            activeIcon: Icons.assignment_rounded,
            label: isMobile ? 'Reqs' : 'Requirements',
            isSelected: activeIndex == 2,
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
            horizontal: isMobile ? 5 : 13,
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
                size: isMobile ? 14 : 15,
                color: isSelected
                    ? Colors.white
                    : (isDark
                        ? AppColors.darkTextSecondary
                        : AppColors.textSecondary),
              ),
              SizedBox(width: isMobile ? 3 : 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: isMobile ? 11.5 : 12.5,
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

  Widget _buildTopHeader(
    bool isMobile,
    bool isStudentFiltered,
    DocumentQueryParams query,
    bool isFolderOpened,
    AsyncValue<dynamic> docState,
    AsyncValue<List<dynamic>> requirementsAsync,
    AsyncValue<List<dynamic>> academicYearsAsync,
    AsyncValue<List<String>> statusesAsync,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobileOrAndroid = isMobile || defaultTargetPlatform == TargetPlatform.android;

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
                  color: isDark ? AppColors.darkBorder : AppColors.borderLight,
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
                    if (docState.valueOrNull != null &&
                        _lastLoadedDocStudentId == _openedFolderStudentId) ...[
                      const SizedBox(width: 8),
                      Builder(
                        builder: (context) {
                          final rawDocs =
                              docState.valueOrNull!.documents ?? const [];
                          final int fileCount = rawDocs
                              .where(
                                (d) =>
                                    (d as DocumentModel).status != 'Archived' &&
                                    d.studentId == _openedFolderStudentId,
                              )
                              .length;
                          final int totalCount =
                              (docState.valueOrNull!.total as int?) ?? fileCount;
                          final int displayCount =
                              totalCount > rawDocs.length ? totalCount : fileCount;
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.darkSurface2
                                  : const Color(0xFFF1F3F5),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : const Color(0xFFE9ECEF),
                              ),
                            ),
                            child: Text(
                              '$displayCount ${displayCount == 1 ? 'file' : 'files'}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: isDark
                                    ? AppColors.darkTextSecondary
                                    : AppColors.textSecondary,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                    if (_openedFolderStudentId != null) ...[
                      const SizedBox(width: 4),
                      IconButton(
                        icon: const Icon(
                          Icons.person_outline_rounded,
                          size: 19,
                        ),
                        color: isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.textSecondary,
                        tooltip: 'View Student Profile',
                        padding: const EdgeInsets.all(6),
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        onPressed: () => showStudentProfileModal(
                          context,
                          studentId: _openedFolderStudentId!,
                          userRole: widget.userRole,
                          hideEnrollmentActions: true,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ] else ...[
              _buildSegmentedTabSwitcher(isDark, isMobile, isMobileOrAndroid),
              // Clear student filter chip (compact)
              if (isStudentFiltered) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: TextButton.icon(
                    onPressed: () => ref
                        .read(documentQueryProvider.notifier)
                        .setStudentId(null),
                    icon: const Icon(Icons.close, size: 14),
                    label: const Text(
                      'All Students',
                      style: TextStyle(fontSize: 12),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primaryGreen,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ),
              ],
              const Spacer(),
            ],

            // Action buttons (Search & Filters)
            Row(
              key: _tourFilterKey,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isMobile && !isFolderOpened && _tabController.index != 2) ...[
                  Tooltip(
                    richMessage: (_searchController.text.isNotEmpty || query.search.isNotEmpty)
                        ? const TextSpan(text: 'Clear Search')
                        : const TextSpan(
                            text: 'Search Documents ',
                            children: [
                              TextSpan(
                                text: '(Ctrl+F)',
                                style: TextStyle(fontStyle: FontStyle.italic),
                              ),
                            ],
                          ),
                    child: IconButton(
                      icon: Icon(
                        (_searchController.text.isNotEmpty || query.search.isNotEmpty)
                            ? Icons.close
                            : Icons.search,
                        size: 20,
                        color: isDark ? AppColors.darkTextPrimary : Colors.black87,
                      ),
                      padding: const EdgeInsets.all(8),
                      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                      onPressed: () {
                        if (_searchController.text.isNotEmpty ||
                            query.search.isNotEmpty) {
                          _searchController.clear();
                          ref.read(documentQueryProvider.notifier).setSearch('');
                          setState(() => _foldersPage = 1);
                          ref.invalidate(foldersProvider);
                          ref.invalidate(studentFoldersProvider);
                          ref.invalidate(documentPageProvider);
                        } else {
                          _showSearchDialog(context);
                        }
                      },
                    ),
                  ),
                ],

                const SizedBox(width: 2),

                // Multi-Select Toggle (Desktop non-Windows only, icon only, no background, no border)
                if (!isMobile && defaultTargetPlatform != TargetPlatform.windows && widget.userRole != 'teacher' && (_tabController.index == 1 || isFolderOpened)) ...[
                  Tooltip(
                    message: _isMultiSelectMode ? 'Exit Multi-Select' : 'Multi-Select',
                    child: IconButton(
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        side: BorderSide.none,
                        shadowColor: Colors.transparent,
                        padding: const EdgeInsets.all(8),
                      ),
                      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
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
                            : (isDark ? AppColors.darkTextPrimary : AppColors.textSecondary),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                ],

                // Folder Filters (Academic Year, Grade Level, Section)
                if (_tabController.index == 0 && !isFolderOpened) ...[
                  Tooltip(
                    message: 'Folder Filters',
                    child: IconButton(
                      onPressed: () {
                        _showFolderFilterDialog(context);
                      },
                      icon: Badge(
                        isLabelVisible: _getFolderFilterCount() > 0,
                        label: Text(_getFolderFilterCount().toString()),
                        child: Icon(
                          Icons.filter_list_rounded,
                          size: 20,
                          color: _getFolderFilterCount() > 0
                              ? AppColors.primaryGreen
                              : (isDark ? AppColors.darkTextPrimary : Colors.black87),
                        ),
                      ),
                      padding: const EdgeInsets.all(8),
                      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                    ),
                  ),
                  const SizedBox(width: 2),
                ],

                // Filter button (Modal/BottomSheet for Document Type, between Search and Upload/Bulk Add)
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
                              : (isDark ? AppColors.darkTextPrimary : Colors.black87),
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
              ],
            ),


            // Desktop action buttons (Upload available to admins and teachers)
            if (!isMobile && _tabController.index != 2) ...[
              SizedBox(
                key: _tourUploadKey,
                height: 36,
                child: ElevatedButton.icon(
                  onPressed: () => UploadOcrModal.show(
                    context,
                    prefilledStudentId:
                        _openedFolderStudentId ?? widget.initialStudentId,
                    prefilledLrn: ref.read(openedFolderProvider)?.lrn,
                  ),
                  icon: const Icon(Icons.cloud_upload_outlined, size: 16),
                  label: const Text(
                    'Upload',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryGreen,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8.0),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],



            Row(
              key: _tourQueueBinKey,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (defaultTargetPlatform != TargetPlatform.android && !isMobile && widget.userRole != 'teacher') ...[
                  SizedBox(
                    height: 36,
                    child: _buildPrintQueueButton(compact: false),
                  ),
                  const SizedBox(width: 6),
                ],

                // Dropdown Menu
                SizedBox(
                  height: 36,
                  width: 36,
                  child: _buildMoreOptionsDropdown(isMobile),
                ),
              ],
            ),

            const SizedBox(width: 2),
            GuidedTourHelpButton(
              onPressed: () => _startDocumentsTour(),
              tooltip: 'Documents Guide',
            ),

            if (!isMobile) ...[
              const SizedBox(width: 2),
              // Info Button for Download Guide (Desktop)
              IconButton(
                icon: const Icon(
                  Icons.info_outline,
                  color: AppColors.primaryGreen,
                  size: 20,
                ),
                padding: const EdgeInsets.all(8),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                tooltip: 'Download Guide',
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (_) => const DownloadGuideDialog(),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  int _getFolderFilterCount() {
    int count = 0;
    if (_selectedGradeLevel != 'All Grades' && _selectedGradeLevel.isNotEmpty) count++;
    if (_selectedSection != 'All Sections' && _selectedSection.isNotEmpty) count++;
    return count;
  }

  int _getActiveFilterCount() {
    int count = 0;
    if (_selectedDocumentType != 'All Types') count++;
    if (_selectedGradeLevel != 'All Grades') count++;
    return count;
  }

  Widget _buildMoreOptionsDropdown(bool isMobile) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isFolderOpened = _openedFolderStudentId != null;

    return PopupMenuButton<String>(
      icon: Icon(
        Icons.more_vert,
        color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
      ),
      tooltip: 'More Options',
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      onSelected: (value) {
        if (value == 'multi_select') {
          setState(() {
            _isMultiSelectMode = !_isMultiSelectMode;
            if (!_isMultiSelectMode) {
              _selectedDocumentIds.clear();
            }
          });
        } else if (value == 'grid_list') {
          setState(() => _isGridView = !_isGridView);
        } else if (value == 'archives') {
          if (_openedFolderStudentId != null) {
            StudentArchivesModal.show(
              context,
              studentId: _openedFolderStudentId!,
              studentName: _openedFolderName ?? 'Student',
              userRole: widget.userRole,
            );
          }
        } else if (value == 'configure_requirements') {
          RequirementsSettingsModal.show(context);
        } else if (value == 'manage_templates') {
          TemplatesModal.open(context);
        } else if (value == 'recycle_bin') {
          showAdaptiveSideSheet(
            context: context,
            width: 520,
            fallbackAsDialog: true,
            builder: (_) => const RecycleBinModal(),
          );
        } else if (value == 'download_guide') {
          showDialog(
            context: context,
            builder: (_) => const DownloadGuideDialog(),
          );
        }
      },
      itemBuilder: (context) => [
        if (!isMobile &&
            widget.userRole != 'teacher' &&
            (_tabController.index == 1 || isFolderOpened)) ...[
          PopupMenuItem(
            value: 'multi_select',
            child: Row(
              children: [
                Icon(
                  Icons.checklist_rounded,
                  size: 20,
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.textSecondary,
                ),
                const SizedBox(width: 8),
                Text(
                  _isMultiSelectMode ? 'Exit Multi-Select' : 'Select Multiple',
                  style: const TextStyle(fontSize: 14),
                ),
              ],
            ),
          ),
          const PopupMenuDivider(),
        ],
        PopupMenuItem(
          value: 'grid_list',
          child: Row(
            children: [
              Icon(
                _isGridView ? Icons.view_list_rounded : Icons.grid_view_rounded,
                size: 20,
                color: isDark
                    ? AppColors.darkTextSecondary
                    : AppColors.textSecondary,
              ),
              const SizedBox(width: 8),
              Text(
                _isGridView ? 'Switch to List' : 'Switch to Grid',
                style: const TextStyle(fontSize: 14),
              ),
            ],
          ),
        ),
        if (isFolderOpened) ...[
          const PopupMenuDivider(),
          PopupMenuItem(
            value: 'archives',
            child: Row(
              children: [
                Icon(
                  Icons.inventory_2_outlined,
                  size: 20,
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.textSecondary,
                ),
                const SizedBox(width: 8),
                const Text('Archives', style: TextStyle(fontSize: 14)),
              ],
            ),
          ),
        ],
        if (_tabController.index != 2) ...[
          const PopupMenuDivider(),
          PopupMenuItem(
            value: 'manage_templates',
            child: Row(
              children: [
                Icon(
                  Icons.file_present_rounded,
                  size: 20,
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.textSecondary,
                ),
                const SizedBox(width: 8),
                const Text('Document Templates', style: TextStyle(fontSize: 14)),
              ],
            ),
          ),
        ],
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'recycle_bin',
          child: Row(
            children: [
              Icon(
                Icons.delete_sweep,
                size: 20,
                color: isDark
                    ? AppColors.darkTextSecondary
                    : AppColors.textSecondary,
              ),
              const SizedBox(width: 8),
              const Text('Recycle Bin', style: TextStyle(fontSize: 14)),
            ],
          ),
        ),
        if (isMobile) ...[
          const PopupMenuDivider(),
          PopupMenuItem(
            value: 'download_guide',
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline,
                  size: 20,
                  color: AppColors.primaryGreen,
                ),
                const SizedBox(width: 8),
                Text(
                  'Download Guide',
                  style: TextStyle(
                    fontSize: 14,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPrintQueueButton({bool compact = false}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Consumer(
      builder: (context, ref, _) {
        final count = ref.watch(
          printQueueProvider.select((a) => a.valueOrNull?.length ?? 0),
        );

        if (compact) {
          return Tooltip(
            message: 'Print List',
            child: IconButton(
              padding: const EdgeInsets.all(8),
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              onPressed: () => PrintQueueModal.show(context),
              icon: Badge(
                isLabelVisible: count > 0,
                label: Text(count.toString()),
                child: Icon(
                  Icons.print_rounded,
                  size: 20,
                  color: isDark ? AppColors.darkTextPrimary : Colors.black87,
                ),
              ),
            ),
          );
        }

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
              side: BorderSide(color: isDark ? AppColors.darkBorder : Colors.grey.shade300),
              padding: compact
                  ? const EdgeInsets.all(10)
                  : const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
        );
      },
    );
  }

  // ══════════════════════════════════════════════════════════════
  // CARD CONTAINER WRAPPER
  // ══════════════════════════════════════════════════════════════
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
        top: topMargin ?? (isMobile ? 8 : 16),
        bottom: bottomMargin ?? (isMobile ? 6 : 16),
      ),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(12),
        border: isMobile
            ? Border.all(
                color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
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

  // ══════════════════════════════════════════════════════════════
  // FOLDERS TAB
  // ══════════════════════════════════════════════════════════════
  Widget _buildFoldersTab(
    AsyncValue<dynamic> docState,
    DocumentQueryParams query,
    bool isMobile,
    double screenW,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // If a folder is opened, show documents inline in this same tab
    if (_openedFolderStudentId != null) {
      return _buildDocumentsView(
        docState: docState,
        query: query,
        isMobile: isMobile,
        isFolderMode: true,
      );
    }

    return Consumer(
      builder: (context, ref, _) {
        final foldersAsync = ref.watch(studentFoldersProvider);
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
        bool isFuzzyMatch(String text, String search) {
          if (search.isEmpty) return true;
          int j = 0;
          for (int i = 0; i < text.length && j < search.length; i++) {
            if (text[i].toLowerCase() == search[j].toLowerCase()) {
              j++;
            }
          }
          return j == search.length;
        }

        final filteredFolders = query.search.isEmpty
            ? folders
            : folders.where((f) => isFuzzyMatch(f.name, query.search)).toList();

        if (filteredFolders.isEmpty) {
          final hasActiveFilter =
              query.search.isNotEmpty ||
              (query.status.isNotEmpty && query.status != 'All Statuses') ||
              (query.documentType.isNotEmpty &&
                  query.documentType != 'All Types') ||
              (query.gradeLevel.isNotEmpty &&
                  query.gradeLevel != 'All Grades') ||
              (query.section.isNotEmpty && query.section != 'All Sections') ||
              (query.schoolYear.isNotEmpty && query.schoolYear != 'All Years');

          final hasNoSections =
              widget.userRole == 'teacher' && !hasActiveFilter;

          final Widget emptyWidget;
          if (hasNoSections) {
            emptyWidget = Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.darkSurface2 : Colors.orange.shade50,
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
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24.0),
                    child: Text(
                      'You have no sections assigned to your account yet.\nContact your administrator to assign sections.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            );
          } else {
            final canCheckArchives = widget.userRole != 'teacher';
            emptyWidget = Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.folder_off_outlined,
                      size: 64,
                      color: isDark
                          ? AppColors.darkTextMuted
                          : Colors.grey.shade400,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      hasActiveFilter
                          ? 'No Matching Folders'
                          : 'No Student Folders',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: isDark
                            ? AppColors.darkTextPrimary
                            : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Text(
                        hasActiveFilter
                            ? 'No student folders match the current search or filters.\nIf the student is not currently enrolled (Graduated, Transferred, Dropped, or Inactive), check the Archives screen.'
                            : 'No student folders are currently available.\nIf the student is not currently enrolled (Graduated, Transferred, Dropped, or Inactive), check the Archives screen.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.5,
                          color: isDark
                              ? AppColors.darkTextSecondary
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                    if (hasActiveFilter || canCheckArchives) ...[
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: [
                          if (hasActiveFilter)
                            OutlinedButton.icon(
                              onPressed: _clearFilters,
                              icon: const Icon(
                                Icons.filter_alt_off_outlined,
                                size: 18,
                              ),
                              label: const Text('Clear Filters'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: isDark
                                    ? AppColors.darkTextPrimary
                                    : AppColors.textPrimary,
                                side: BorderSide(
                                  color: isDark
                                      ? AppColors.darkBorder
                                      : Colors.grey.shade300,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 11,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          if (canCheckArchives)
                            ElevatedButton.icon(
                              onPressed: () {
                                if (query.search.isNotEmpty) {
                                  ref
                                      .read(
                                        archiveDocumentQueryProvider.notifier,
                                      )
                                      .setSearch(query.search);
                                }
                                ref
                                    .read(activeTabProvider.notifier)
                                    .setTab('Archives');
                              },
                              icon: const Icon(
                                Icons.inventory_2_outlined,
                                size: 18,
                              ),
                              label: const Text('Check Archives'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryGreen,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 11,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          }

          return Column(
            children: [
              Expanded(
                child: _buildCardContainer(
                  child: emptyWidget,
                  isMobile: isMobile,
                  isDark: isDark,
                ),
              ),
              const SizedBox(height: 16),
            ],
          );
        }

        final int totalPages = (filteredFolders.length / _foldersPerPage)
            .ceil();
        final int startIndex = (_foldersPage - 1) * _foldersPerPage;
        final int endIndex =
            (startIndex + _foldersPerPage > filteredFolders.length)
            ? filteredFolders.length
            : startIndex + _foldersPerPage;
        final List<dynamic> paginatedFolders = filteredFolders.isEmpty
            ? []
            : filteredFolders.sublist(startIndex, endIndex);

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
                child: ListView.builder(
                  padding: EdgeInsets.only(
                    left: isMobile ? 12 : 16,
                    right: isMobile ? 12 : 16,
                    top: isMobile ? 8 : 16,
                    bottom: isMobile ? 16 : 16,
                  ),
                  itemCount: paginatedFolders.length,
                  itemBuilder: (ctx, i) {
                    final folder = paginatedFolders[i] as FolderModel;
                    final display = _formatFolderDisplay(folder);
                    final isFirst = i == 0;
                    final isLast = i == paginatedFolders.length - 1;
                    final itemRadius = BorderRadius.vertical(
                      top: isFirst
                          ? const Radius.circular(12)
                          : Radius.zero,
                      bottom: isLast
                          ? const Radius.circular(12)
                          : Radius.zero,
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
                                onSecondaryTapDown: widget.userRole == 'teacher'
                                    ? null
                                    : (details) => _showFolderContextMenu(
                                        details.globalPosition,
                                        folder,
                                      ),
                                onLongPressStart: widget.userRole == 'teacher'
                                    ? null
                                    : (details) => _showFolderContextMenu(
                                        details.globalPosition,
                                        folder,
                                      ),
                                child: InkWell(
                                  onTap: () => _openFolder(folder),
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
                                            color: AppColors.primaryGreen.withValues(
                                              alpha: isDark ? 0.18 : 0.10,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                          child: Center(
                                            child: Icon(
                                              Icons.folder_rounded,
                                              size: 22,
                                              color: isDark
                                                  ? const Color(0xFF34D399)
                                                  : AppColors.primaryGreen,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        // Column: name + LRN/count + JHS/SHS badges
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                display.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13,
                                                  color: isDark
                                                      ? AppColors.darkTextPrimary
                                                      : AppColors.textPrimary,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                display.subtitle,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: isDark
                                                      ? AppColors
                                                          .darkTextSecondary
                                                      : AppColors.textSecondary,
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              _buildFolderCompletionBadge(
                                                folder,
                                              ),
                                            ],
                                          ),
                                        ),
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
              if (totalPages > 1 && !_searchFocusNode.hasFocus)
                _buildFoldersPagination(totalPages, _foldersPage),
            ],
          );
        }

        return LayoutBuilder(
          builder: (ctx, c) {
            // On mobile use 2 columns; on desktop derive from comfortable tile width
            int cols = isMobile
                ? 2
                : (c.maxWidth / 160.0).floor().clamp(2, 6);
            final grid = GridView.builder(
              padding: EdgeInsets.only(
                left: isMobile ? 10 : 16,
                right: isMobile ? 10 : 16,
                top: isMobile ? 14 : 16,
                bottom: isMobile ? 24 : 16,
              ),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: isMobile ? 10 : 14,
                mainAxisSpacing: isMobile ? 10 : 14,
                mainAxisExtent: isMobile ? 172 : 186,
              ),
              itemCount: paginatedFolders.length,
              itemBuilder: (ctx, i) {
                final folder = paginatedFolders[i] as FolderModel;
                final display = _formatFolderDisplay(folder);
                return RepaintBoundary(
                  child: GestureDetector(
                    onSecondaryTapDown: widget.userRole == 'teacher'
                        ? null
                        : (details) => _showFolderContextMenu(
                            details.globalPosition,
                            folder,
                          ),
                    onLongPressStart: widget.userRole == 'teacher'
                        ? null
                        : (details) => _showFolderContextMenu(
                            details.globalPosition,
                            folder,
                          ),
                    child: InkWell(
                      onTap: () => _openFolder(folder),
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            StyledFolderIcon(
                              jhsCompleted: folder.jhsCompleted,
                              jhsTotal: folder.jhsTotal,
                              shsCompleted: folder.shsCompleted,
                              shsTotal: folder.shsTotal,
                              isMobile: isMobile,
                              showBadges: false,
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
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            _buildFolderCompletionBadge(folder),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
            return Column(
              children: [
                Expanded(
                  child: _buildCardContainer(
                    child: grid,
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
      },
    );
      },
    );
  }

  Widget _buildFolderCompletionBadge(dynamic folder) {
    final FolderModel f = folder as FolderModel;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pills = <Widget>[];

    // JHS Pill
    final jhsTotal = f.jhsTotal;
    final jhsDone = f.jhsCompleted;
    final jhsComplete = jhsTotal > 0 && jhsDone >= jhsTotal;
    final jhsColor = jhsComplete
        ? (isDark ? Colors.green.shade300 : Colors.green)
        : (isDark ? Colors.orange.shade300 : Colors.orange);
    pills.add(
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: jhsColor.withValues(alpha: isDark ? 0.20 : 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: jhsColor.withValues(alpha: isDark ? 0.45 : 0.35)),
        ),
        child: Text(
          'JHS $jhsDone/$jhsTotal',
          style: TextStyle(
            fontSize: 10,
            color: jhsColor,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );

    // SHS Pill
    final shsTotal = f.shsTotal;
    final shsDone = f.shsCompleted;
    final shsComplete = shsTotal > 0 && shsDone >= shsTotal;
    final shsColor = shsComplete
        ? (isDark ? Colors.green.shade300 : Colors.green)
        : (isDark ? Colors.blue.shade300 : Colors.blue.shade700);
    pills.add(
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: shsColor.withValues(alpha: isDark ? 0.20 : 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: shsColor.withValues(alpha: isDark ? 0.45 : 0.35)),
        ),
        child: Text(
          'SHS $shsDone/$shsTotal',
          style: TextStyle(
            fontSize: 10,
            color: shsColor,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );

    if (pills.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 4,
      runSpacing: 3,
      alignment: WrapAlignment.center,
      children: pills,
    );
  }

  Widget _buildDocumentsView({
    required AsyncValue<dynamic> docState,
    required DocumentQueryParams query,
    required bool isMobile,
    bool isFolderMode = false,
  }) {
    // Preserve and update last known total pages so pagination stays steady during page switching
    final dynamic pageData = docState.valueOrNull;
    if (pageData != null && (pageData.totalPages ?? 0) > 0) {
      _lastDocTotalPages = pageData.totalPages;
    }

    final bool isLoading = docState.isLoading;
    final bool hasError = docState.hasError && !isLoading;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (!isLoading && pageData != null) {
      _lastLoadedDocStudentId = query.studentId;
    }

    final bool showSkeleton = isLoading &&
        (pageData == null ||
            (isFolderMode && _lastLoadedDocStudentId != query.studentId) ||
            (!isFolderMode &&
                _lastLoadedDocStudentId != null &&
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
      final List rawDocs = pageData.documents ?? [];
      final activeDocuments = isFolderMode
          ? rawDocs.where((d) {
              final doc = d as DocumentModel;
              if (doc.status == 'Archived') return false;
              if (_openedFolderStudentId != null &&
                  doc.studentId != _openedFolderStudentId) {
                return false;
              }
              return true;
            }).toList()
          : rawDocs;

      if (activeDocuments.isEmpty) {
        final hasNoSections = isFolderMode &&
            widget.userRole == 'teacher' &&
            query.search.isEmpty &&
            query.status.isEmpty &&
            query.documentType.isEmpty &&
            query.gradeLevel.isEmpty &&
            query.schoolYear.isEmpty &&
            pageData.total == 0;
        content = _buildCardContainer(
          child: _buildEmptyState(noSections: hasNoSections),
          isMobile: isMobile,
          isDark: isDark,
        );
      } else {
        content = _isGridView
            ? _buildCardContainer(
                child: _buildGridView(
                  activeDocuments,
                  isFolderMode: isFolderMode,
                ),
                isMobile: isMobile,
                isDark: isDark,
              )
            : _buildListView(
                activeDocuments,
                showStudentName: !isFolderMode,
                isFolderMode: isFolderMode,
              );
      }
    }

    // Keep pagination visible whenever there are multiple pages, even while loading a new page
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

  Widget _buildGridView(List documents, {bool isFolderMode = false}) {
    final screenW = MediaQuery.of(context).size.width;
    final isMobileGrid = screenW < 700;
    return LayoutBuilder(
      builder: (ctx, c) {
        int cols = isMobileGrid
            ? 2
            : (c.maxWidth / 160.0).floor().clamp(2, 6);
        final aspect = isMobileGrid ? 0.82 : 0.95;
        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(documentPageProvider);
          },
          child: GridView.builder(
            padding: EdgeInsets.only(
              left: isMobileGrid ? 10 : 16,
              right: isMobileGrid ? 10 : 16,
              top: isMobileGrid ? 12 : 16,
              bottom: isMobileGrid ? 24 : 16,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: isMobileGrid ? 10 : 12,
              mainAxisSpacing: isMobileGrid ? 10 : 12,
              childAspectRatio: aspect,
            ),
            itemCount: documents.length,
            itemBuilder: (ctx, i) {
              final doc = documents[i] as DocumentModel;
              return RepaintBoundary(
                child: FileFolderCard(
                  document: doc,
                  isGrid: true,
                  userRole: widget.userRole,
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
                        _isMultiSelectMode = true;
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
                      showDocumentPreview(
                        context: context,
                        document: doc,
                      );
                    }
                  },
                  onActionSelected: (a) => _handleAction(a, doc),
                  onViewProfile: (sid) => showStudentProfileModal(
                    context,
                    studentId: sid,
                    userRole: widget.userRole,
                    hideEnrollmentActions: true,
                  ),
                  onOpenFolder: (!isFolderMode && doc.studentId != null)
                      ? () => _navigateToStudentFolderFromDoc(doc)
                      : null,
                ),
              );
            },
          ),
        );
      },
    );
  }

  // ══════════════════════════════════════════════════════════════
  // LIST VIEW
  // ══════════════════════════════════════════════════════════════
  Widget _buildListView(
    List documents, {
    bool showStudentName = true,
    bool isFolderMode = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenW = MediaQuery.of(context).size.width;
    final isMobileList = screenW < 700;
    return Container(
      margin: EdgeInsets.only(
        left: isMobileList ? 12 : 16,
        right: isMobileList ? 12 : 16,
        top: isMobileList ? 8 : 16,
        bottom: isMobileList ? 6 : 16,
      ),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(12),
        border: isMobileList
            ? Border.all(
                color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
              )
            : null,
        boxShadow: isMobileList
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
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(documentPageProvider);
          },
          child: ListView.separated(
            padding: EdgeInsets.zero,
            itemCount: documents.length,
            separatorBuilder: (ctx, i) =>
                Divider(height: 1, color: isDark ? AppColors.darkBorder : Colors.grey.shade100),
            itemBuilder: (ctx, i) {
              final doc = documents[i] as DocumentModel;
              return RepaintBoundary(
                child: FileFolderCard(
                  document: doc,
                  isGrid: false,
                  userRole: widget.userRole,
                  showStudentName: showStudentName,
                  isMultiSelectMode: _isMultiSelectMode,
                  isSelected: _selectedDocumentIds.contains(doc.id),
                  onIconTap: () {
                    setState(() {
                      _isMultiSelectMode = true;
                      _selectedDocumentIds.add(doc.id);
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
                      showDocumentPreview(
                        context: context,
                        document: doc,
                      );
                    }
                  },
                  onActionSelected: (a) => _handleAction(a, doc),
                  onViewProfile: (sid) => showStudentProfileModal(
                    context,
                    studentId: sid,
                    userRole: widget.userRole,
                    hideEnrollmentActions: true,
                  ),
                  onOpenFolder: (!isFolderMode && doc.studentId != null)
                      ? () => _navigateToStudentFolderFromDoc(doc)
                      : null,
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // EMPTY / ERROR STATES
  // ══════════════════════════════════════════════════════════════
  Widget _buildEmptyState({bool noSections = false}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (noSections) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.orange.shade50,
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: Text(
                'You have no sections assigned to your account yet.\nContact your administrator to assign sections.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
      );
    }
    final hasActiveFilter = _selectedDocumentType != 'All Types' ||
        _selectedGradeLevel != 'All Grades' ||
        _searchController.text.isNotEmpty;

    return AppEmptyState(
      icon: Icons.folder_open_rounded,
      title: hasActiveFilter ? 'No Matching Documents' : 'No Documents Found',
      subtitle: hasActiveFilter
          ? 'No documents match the current filter criteria. Clear filters to see all student documents.'
          : 'Upload a document or create student records to get started.',
      actionLabel: hasActiveFilter ? 'Clear Filters' : null,
      onAction: hasActiveFilter ? _clearFilters : null,
    );
  }

  Widget _buildErrorState(String message) {
    return AppErrorState.fromError(
      error: message,
      onRetry: () {
        ref.invalidate(documentPageProvider);
        ref.invalidate(foldersProvider);
        ref.invalidate(studentFoldersProvider);
      },
    );
  }

  // ══════════════════════════════════════════════════════════════
  // PAGINATION
  // ══════════════════════════════════════════════════════════════
  Widget _buildPagination(int totalPages, int currentPage) {
    if (_searchFocusNode.hasFocus) return const SizedBox.shrink();
    return AppPagination(
      currentPage: currentPage,
      totalPages: totalPages,
      onPageChanged: (p) =>
          ref.read(documentQueryProvider.notifier).setPage(p),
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
              Icon(Icons.folder_open, size: 18, color: Colors.orange),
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
      _openFolder(folder);
    } else if (value == 'view_profile') {
      showStudentProfileModal(
        context,
        studentId: folder.studentId!,
        userRole: widget.userRole,
        hideEnrollmentActions: true,
      );
    }
  }
}
