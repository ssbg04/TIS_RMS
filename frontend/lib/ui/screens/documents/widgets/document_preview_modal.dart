import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_constants.dart';
import '../../../../core/utils/download_service.dart';
import '../../../../domain/entities/document_model.dart';
import '../../../../domain/repositories/document_repository.dart';
import '../../../providers/document_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../shared/dialogs/error_dialog.dart';
import '../../../shared/dialogs/success_dialog.dart';
import '../../../shared/dialogs/document_properties_dialog.dart';
import '../../../shared/widgets/pdf_excel_preview_view.dart';
import 'student_profile_modal.dart';
import 'document_version_history_sheet.dart';
import 'upload_version_modal.dart';

/// Shows a fullscreen rich preview dialog for any document type:
/// • Images (jpg/jpeg/png/gif/webp/bmp) → inline image with in-viewer zoom
/// • PDF                               → file card + system PDF viewer via OpenFilex
/// • Excel / CSV                       → file card + system spreadsheet viewer via OpenFilex
/// • DOCX / others                     → file info + Open in Browser / System viewer
void showDocumentPreview({
  required BuildContext context,
  DocumentModel? document,
  File? localFile,
  String? localFileName,
  bool isArchive = false,
}) {
  assert(document != null || (localFile != null && localFileName != null));
  showDialog(
    context: context,
    useSafeArea: false,
    builder: (ctx) => _DocumentPreviewDialog(
      document: document,
      localFile: localFile,
      localFileName: localFileName,
      isArchive: isArchive,
    ),
  );
}

/// Embeddable document preview pane for side-by-side desktop inspection
/// (e.g. inside the Student Profile split side sheet).
class DocumentPreviewPane extends StatelessWidget {
  final DocumentModel? document;
  final File? localFile;
  final String? localFileName;
  final String? subtitle;
  final bool isArchive;
  final VoidCallback? onClose;
  final VoidCallback? onExpandFullscreen;
  final VoidCallback? onDocumentMutated;

  const DocumentPreviewPane({
    super.key,
    this.document,
    this.localFile,
    this.localFileName,
    this.subtitle,
    this.isArchive = false,
    this.onClose,
    this.onExpandFullscreen,
    this.onDocumentMutated,
  }) : assert(
         document != null || (localFile != null && localFileName != null),
       );

  @override
  Widget build(BuildContext context) {
    return _DocumentPreviewDialog(
      document: document,
      localFile: localFile,
      localFileName: localFileName,
      subtitle: subtitle,
      isArchive: isArchive,
      embedded: true,
      hideViewStudentAction: true,
      onClose: onClose,
      onExpandFullscreen: onExpandFullscreen,
      onDocumentMutated: onDocumentMutated,
    );
  }
}

// ──────────────────────────────────────────────────────────────
// Internal dialog widget
// ──────────────────────────────────────────────────────────────
class _DocumentPreviewDialog extends ConsumerStatefulWidget {
  final DocumentModel? document;
  final File? localFile;
  final String? localFileName;
  final String? subtitle;
  final bool isArchive;
  final bool embedded;
  final bool hideViewStudentAction;
  final VoidCallback? onClose;
  final VoidCallback? onExpandFullscreen;
  final VoidCallback? onDocumentMutated;

  const _DocumentPreviewDialog({
    this.document,
    this.localFile,
    this.localFileName,
    this.subtitle,
    this.isArchive = false,
    this.embedded = false,
    this.hideViewStudentAction = false,
    this.onClose,
    this.onExpandFullscreen,
    this.onDocumentMutated,
  });

  @override
  ConsumerState<_DocumentPreviewDialog> createState() =>
      _DocumentPreviewDialogState();
}

class _DocumentPreviewDialogState
    extends ConsumerState<_DocumentPreviewDialog> {
  bool _imageError = false;
  String? _token;
  bool _isOpeningExternal = false;
  bool _isUploadingVersion = false;
  File? _editTempFile; // Tracked for cleanup after edit-upload cycle
  Future<Uint8List>? _previewPdfFuture;

  final _docRepo = DocumentRepository();

  final TransformationController _imageTransformationController =
      TransformationController();

  void _zoomImageIn() {
    final matrix = _imageTransformationController.value.clone();
    matrix.scaleByDouble(1.25, 1.25, 1.0, 1.0);
    _imageTransformationController.value = matrix;
  }

  void _zoomImageOut() {
    final matrix = _imageTransformationController.value.clone();
    matrix.scaleByDouble(1 / 1.25, 1 / 1.25, 1.0, 1.0);
    _imageTransformationController.value = matrix;
  }

  @override
  void initState() {
    super.initState();
    _loadToken();
    if (widget.localFile != null && (_isPdf || _isExcel)) {
      _previewPdfFuture = _loadInlinePdfBytes();
    }
  }

  @override
  void didUpdateWidget(covariant _DocumentPreviewDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document?.id != widget.document?.id ||
        oldWidget.localFile?.path != widget.localFile?.path) {
      _imageError = false;
      _imageTransformationController.value = Matrix4.identity();
      if ((_isPdf || _isExcel) && (widget.localFile != null || _token != null)) {
        _previewPdfFuture = _loadInlinePdfBytes();
      } else {
        _previewPdfFuture = null;
      }
    }
  }

  @override
  void dispose() {
    _imageTransformationController.dispose();
    super.dispose();
  }

  Future<void> _loadToken() async {
    final token = await const FlutterSecureStorage().read(key: 'jwt_token');
    if (mounted) {
      setState(() {
        _token = token;
        if (_previewPdfFuture == null && (_isPdf || _isExcel) && token != null) {
          _previewPdfFuture = _loadInlinePdfBytes();
        }
      });
    }
  }

  Future<Uint8List> _loadInlinePdfBytes() async {
    late final Uint8List rawBytes;
    if (widget.localFile != null) {
      rawBytes = await widget.localFile!.readAsBytes();
    } else {
      final resp = await Dio().get<List<int>>(
        _fileUrl,
        options: Options(responseType: ResponseType.bytes),
      );
      rawBytes = Uint8List.fromList(resp.data ?? const []);
    }
    if (rawBytes.isEmpty) {
      throw Exception('Empty file');
    }
    if (_isExcel) {
      final result = await buildPdfFromSpreadsheetBytes(rawBytes);
      return result.pdfBytes;
    }
    return rawBytes;
  }

  // ── Helpers ────────────────────────────────────────────────
  String get _fileUrl {
    if (widget.document == null || _token == null) return '';
    return '${ApiConstants.baseUrl}/documents/${widget.document!.id}/view?token=$_token';
  }

  String get _fileName => widget.document?.fileName ?? widget.localFileName!;

  String get _ext => _fileName.toLowerCase().split('.').last;

  bool get _isImage =>
      const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}.contains(_ext);

  bool get _isPdf => _ext == 'pdf';

  bool get _isExcel =>
      const {'xls', 'xlsx', 'csv'}.contains(_ext);

  bool get _isOffice =>
      const {'doc', 'docx', 'ppt', 'pptx'}.contains(_ext);

  Color get _typeColor {
    if (_isPdf) return Colors.redAccent;
    if (_isImage) return Colors.blueAccent;
    if (const {'xls', 'xlsx', 'csv'}.contains(_ext)) return Colors.green.shade700;
    if (const {'doc', 'docx'}.contains(_ext)) return Colors.blue.shade700;
    if (const {'ppt', 'pptx'}.contains(_ext)) return Colors.orange;
    return AppColors.primaryGreen;
  }

  IconData get _typeIcon {
    if (_isPdf) return Icons.picture_as_pdf_rounded;
    if (_isImage) return Icons.image_rounded;
    if (const {'xls', 'xlsx', 'csv'}.contains(_ext)) return Icons.table_chart_rounded;
    if (const {'doc', 'docx'}.contains(_ext)) return Icons.description_rounded;
    return Icons.insert_drive_file_rounded;
  }

  String get _typeLabel {
    if (_isPdf) return 'PDF Document';
    if (_isImage) return 'Image File';
    if (const {'xls', 'xlsx', 'csv'}.contains(_ext)) return 'Excel Spreadsheet';
    if (const {'doc', 'docx'}.contains(_ext)) return 'Word Document';
    if (const {'ppt', 'pptx'}.contains(_ext)) return 'PowerPoint';
    return 'Document';
  }

  String get _downloadUrl {
    if (widget.document == null || _token == null) return '';
    return '${ApiConstants.baseUrl}/documents/${widget.document!.id}/view?token=$_token&download=true';
  }

  Future<void> _downloadFile() async {
    try {
      final savedPath = await DownloadService.downloadFile(
        url: _downloadUrl,
        fileName: _fileName,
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
  }

  Future<void> _addToPrintList() async {
    if (widget.document == null) return;
    try {
      await ref
          .read(printQueueMutationProvider.notifier)
          .addToQueue(widget.document!.id);
      if (!mounted) return;
      showSuccessDialog(context, message: 'Added to Print List.');
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      showErrorDialog(context, 'Failed to Add', msg);
    }
  }

  Future<void> _copyDocument() async {
    if (widget.document == null) return;
    try {
      await ref
          .read(documentMutationProvider.notifier)
          .copyDocument(widget.document!.id);
      if (!mounted) return;
      showSuccessDialog(context, message: 'Document copied.');
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(context, 'Copy Failed', e.toString());
    }
  }

  void _showProperties() {
    if (widget.document == null) return;
    DocumentPropertiesDialog.show(context, document: widget.document!);
  }

  void _viewStudentProfile() {
    final sId = widget.document?.studentId;
    if (sId == null) return;
    final userRole = ref.read(authProvider).value?.role ?? 'teacher';
    showStudentProfileModal(
      context,
      studentId: sId,
      userRole: userRole,
      hideEnrollmentActions: true,
    );
  }

  Future<void> _deleteDocument() async {
    if (widget.document == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.error),
            SizedBox(width: 8),
            Text(
              'Delete Document',
              style: TextStyle(color: AppColors.error, fontSize: 17),
            ),
          ],
        ),
        content: Text('Are you sure you want to move "$_fileName" to the Recycle Bin?'),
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
      await ref.read(documentMutationProvider.notifier).deleteDocument(widget.document!.id);
      if (!mounted) return;
      widget.onDocumentMutated?.call();
      if (widget.embedded && widget.onClose != null) {
        widget.onClose!();
      } else {
        Navigator.of(context).pop();
      }
      showSuccessDialog(context, message: 'Document moved to Recycle Bin.');
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(context, 'Delete Failed', e.toString());
    }
  }

  Future<void> _openExternalExcel() async {
    await _openInDefaultApp(openWith: false);
  }

  /// Open the file in the OS default app, or show the Windows "Open With" dialog.
  Future<void> _openInDefaultApp({bool openWith = false}) async {
    if (_isOpeningExternal) return;
    setState(() => _isOpeningExternal = true);
    try {
      String? filePath;

      if (widget.localFile != null) {
        filePath = widget.localFile!.path;
      } else {
        if (_token == null || widget.document == null) return;
        final tempDir = await DownloadService.getDocumentTempDirectory();
        final safeName = _fileName.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
        filePath = '${tempDir.path}${Platform.pathSeparator}$safeName';
        final file = File(filePath);
        if (!await file.exists()) {
          final dio = Dio();
          await dio.download(_downloadUrl, filePath);
        }
      }

      if (Platform.isWindows && openWith) {
        // Use openwith.exe directly (runInShell: false) to avoid cmd.exe shell injection
        final result = await Process.run(
          'openwith.exe',
          [filePath],
          runInShell: false,
        );
        if (result.exitCode != 0) {
          await Process.run(
            'rundll32.exe',
            ['shell32.dll,OpenAs_RunDLL', filePath],
            runInShell: false,
          );
        }
      } else {
        // Uses native ShellExecuteW on Windows and FileProvider on Android/iOS (no cmd.exe)
        final result = await OpenFilex.open(filePath);
        if (result.type == ResultType.noAppToOpen) {
          throw Exception('No application installed on your device to open this file.');
        } else if (result.type == ResultType.fileNotFound) {
          throw Exception('File not found: $filePath');
        } else if (result.type == ResultType.permissionDenied) {
          throw Exception('Permission denied to open file.');
        } else if (result.type == ResultType.error) {
          throw Exception(result.message);
        }
      }
    } catch (e) {
      if (mounted) {
        showErrorDialog(context, 'Launch Failed', 'Could not open external viewer: $e');
      }
    } finally {
      if (mounted) setState(() => _isOpeningExternal = false);
    }
  }

  /// Download temp copy, open in default app, then prompt to upload as a new version.
  Future<void> _editInExternalApp() async {
    if (widget.document == null || _isOpeningExternal) return;
    setState(() => _isOpeningExternal = true);
    try {
      final tempDir = await DownloadService.getDocumentTempDirectory();
      final safeName = _fileName.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
      final tempPath = '${tempDir.path}${Platform.pathSeparator}$safeName';
      _editTempFile = File(tempPath);
      if (!await _editTempFile!.exists()) {
        final dio = Dio();
        await dio.download(_downloadUrl, tempPath);
      }

      final result = await OpenFilex.open(tempPath);
      if (result.type == ResultType.noAppToOpen) {
        throw Exception('No application installed on your device to edit this file.');
      } else if (result.type == ResultType.fileNotFound) {
        throw Exception('File not found: $tempPath');
      } else if (result.type == ResultType.permissionDenied) {
        throw Exception('Permission denied to open file.');
      } else if (result.type == ResultType.error) {
        throw Exception(result.message);
      }

      // Prompt user to upload the edited file as a new version
      if (!mounted) return;
      final shouldUpload = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.upload_file_rounded, color: AppColors.primaryGreen),
              SizedBox(width: 8),
              Text('Upload Edited Version?', style: TextStyle(fontSize: 16)),
            ],
          ),
          content: const Text(
            'Once you\'re done editing, you can upload the file as a new version. '
            'Do you want to upload your changes now?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Later'),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.upload_rounded, size: 16),
              label: const Text('Upload Now'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryGreen,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      );

      if (shouldUpload == true && mounted) {
        await _uploadNewVersion(prePickedPath: tempPath);
      }
    } catch (e) {
      if (mounted) {
        showErrorDialog(context, 'Edit Failed', e.toString());
      }
    } finally {
      if (mounted) setState(() => _isOpeningExternal = false);
    }
  }

  /// Open UploadVersionModal when no [prePickedPath] is supplied, or directly
  /// upload an externally edited file with canonical document-type renaming.
  Future<void> _uploadNewVersion({String? prePickedPath}) async {
    final doc = widget.document;
    if (doc == null) return;

    if (prePickedPath == null) {
      final uploaded = await UploadVersionModal.show(context, document: doc);
      if (uploaded == true && mounted) {
        widget.onDocumentMutated?.call();
        if (widget.embedded && widget.onClose != null) {
          widget.onClose!();
        } else {
          Navigator.of(context).pop();
        }
      }
      return;
    }

    if (!mounted) return;
    setState(() => _isUploadingVersion = true);
    try {
      final pickedName = prePickedPath.split(RegExp(r'[\\/]')).last;
      final renamedFileName = computeNormalizedVersionFileName(doc, pickedName);
      final nextVersion = await _docRepo.uploadDocumentVersion(
        doc.id,
        prePickedPath,
        customFileName: renamedFileName,
        studentId: doc.studentId,
        documentType: doc.documentType,
        requirementId: doc.requirementId,
      );
      // Invalidate provider so the documents list refreshes
      ref.invalidate(documentPageProvider);
      if (!mounted) return;
      showSuccessDialog(
        context,
        message: 'Version $nextVersion uploaded successfully.',
        notes: 'Saved as "$renamedFileName".',
      );
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(
        context,
        'Upload Failed',
        e.toString().replaceFirst('Exception: ', ''),
      );
    } finally {
      if (mounted) setState(() => _isUploadingVersion = false);
    }
  }

  void _showVersionHistory() {
    if (widget.document == null) return;
    showDocumentVersionHistory(context, document: widget.document!);
  }

  Future<void> _openInGoogleDocs() async {
    final encodedUrl = Uri.encodeComponent(_fileUrl);
    final gdocUrl =
        'https://docs.google.com/viewer?url=$encodedUrl&embedded=true';
    final uri = Uri.parse(gdocUrl);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      if (!mounted) return;
      showErrorDialog(
        context,
        'Launch Failed',
        'Could not open Google Docs viewer.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.of(context).size.width;
    final isMobile = screenW < 700;
    final isSmallScreen = screenW < 400;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final List<_PreviewActionItem> directActions = [];
    final List<_PreviewActionItem> menuActions = [];
    if (_isExcel || _isPdf || _isOffice || _isImage) {
      // Open in default app
      directActions.add(_PreviewActionItem(
        id: 'open_external',
        label: 'Open',
        iconData: Icons.open_in_new_rounded,
        onTap: _isOpeningExternal ? null : _openExternalExcel,
        isLoading: _isOpeningExternal,
      ));
      // Open With (Windows chooser / Android chooser)
      if (widget.document != null) {
        directActions.add(_PreviewActionItem(
          id: 'open_with',
          label: 'Open With',
          iconData: Icons.apps_rounded,
          onTap: _isOpeningExternal ? null : () => _openInDefaultApp(openWith: true),
          isLoading: _isOpeningExternal,
        ));
      }
    }
    if (widget.document != null) {
      final isArchivedDoc = widget.isArchive || widget.document?.status == 'Archived';
      // Edit action for editable file types
      if (!isArchivedDoc && (_isExcel || _isOffice)) {
        directActions.add(_PreviewActionItem(
          id: 'edit',
          label: 'Edit',
          iconData: Icons.edit_document,
          onTap: (_isOpeningExternal || _isUploadingVersion) ? null : _editInExternalApp,
          isLoading: _isOpeningExternal || _isUploadingVersion,
          color: Colors.orange.shade700,
        ));
      }
      // Upload New Version (hidden for archived documents)
      if (!isArchivedDoc) {
        directActions.add(_PreviewActionItem(
          id: 'upload_version',
          label: 'Upload New Version',
          iconData: Icons.upload_file_rounded,
          onTap: _isUploadingVersion ? null : _uploadNewVersion,
          isLoading: _isUploadingVersion,
          color: AppColors.primaryGreen,
        ));
      }
      directActions.add(_PreviewActionItem(
        id: 'print_list',
        label: 'Add to Print List',
        iconData: Icons.print_outlined,
        onTap: _addToPrintList,
      ));
      directActions.add(_PreviewActionItem(
        id: 'download',
        label: 'Download',
        iconData: Icons.download_rounded,
        onTap: _downloadFile,
      ));
      directActions.add(_PreviewActionItem(
        id: 'history',
        label: 'Version History',
        iconData: Icons.history_rounded,
        onTap: _showVersionHistory,
      ));
      directActions.add(_PreviewActionItem(
        id: 'properties',
        label: 'Properties',
        iconData: Icons.info_outline_rounded,
        onTap: _showProperties,
      ));
      if (widget.document!.studentId != null && !widget.hideViewStudentAction) {
        directActions.add(_PreviewActionItem(
          id: 'view_student',
          label: 'View Student Profile',
          iconData: Icons.person_outline_rounded,
          onTap: _viewStudentProfile,
        ));
      }

      // More menu: Copy and Delete (both hidden for archived documents)
      if (!isArchivedDoc) {
        menuActions.add(_PreviewActionItem(
          id: 'copy',
          label: 'Copy',
          iconData: Icons.copy_rounded,
          onTap: _copyDocument,
        ));
      }
      if (!isArchivedDoc && ref.watch(authProvider).value?.role != 'teacher') {
        menuActions.add(_PreviewActionItem(
          id: 'delete',
          label: 'Delete',
          iconData: Icons.delete_outline_rounded,
          onTap: _deleteDocument,
          color: Colors.redAccent,
        ));
      }
    }

    final List<_PreviewActionItem> shownDirectActions = [];
    final List<_PreviewActionItem> allMenuActions = [];

    if (isSmallScreen) {
      allMenuActions.addAll(directActions);
      allMenuActions.addAll(menuActions);
    } else {
      const int maxDirect = 4;
      shownDirectActions.addAll(directActions.take(maxDirect));
      allMenuActions.addAll(directActions.skip(maxDirect));
      allMenuActions.addAll(menuActions);
    }

    if (widget.document != null && _token == null) {
      if (widget.embedded) {
        return const Center(
          child: CircularProgressIndicator(color: AppColors.primaryGreen),
        );
      }
      return const Dialog.fullscreen(
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (widget.embedded) {
      final effectiveSubtitle = widget.subtitle ?? widget.document?.documentType;
      final embeddedDirect = directActions.take(3).toList();
      final embeddedMenu = [
        ...directActions.skip(3),
        ...menuActions,
      ];
      return Container(
        color: isDark ? AppColors.darkPageBackground : AppColors.pageBackground,
        child: Column(
          children: [
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.darkSurfaceCard
                    : AppColors.surfaceWhite,
                border: Border(
                  bottom: BorderSide(
                    color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Icon(_typeIcon, color: AppColors.primaryGreen, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? AppColors.darkTextPrimary
                                : AppColors.textPrimary,
                          ),
                        ),
                        if (effectiveSubtitle != null &&
                            effectiveSubtitle.isNotEmpty)
                          Text(
                            effectiveSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: isDark
                                  ? AppColors.darkTextSecondary
                                  : AppColors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  ...embeddedDirect.map(
                    (action) => IconButton(
                      icon: action.isLoading
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                color: AppColors.primaryGreen,
                                strokeWidth: 2,
                              ),
                            )
                          : Icon(
                              action.iconData,
                              size: 18,
                              color: action.color ??
                                  (isDark
                                      ? AppColors.darkTextSecondary
                                      : AppColors.textSecondary),
                            ),
                      tooltip: action.label,
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 30, minHeight: 30),
                      padding: EdgeInsets.zero,
                      onPressed: action.onTap,
                    ),
                  ),
                  if (embeddedMenu.isNotEmpty)
                    PopupMenuButton<String>(
                      icon: Icon(
                        Icons.more_vert_rounded,
                        size: 18,
                        color: isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.textSecondary,
                      ),
                      tooltip: 'More Actions',
                      padding: EdgeInsets.zero,
                      onSelected: (id) {
                        final action =
                            embeddedMenu.firstWhere((a) => a.id == id);
                        action.onTap?.call();
                      },
                      itemBuilder: (context) => embeddedMenu.map((action) {
                        return PopupMenuItem<String>(
                          value: action.id,
                          child: Row(
                            children: [
                              if (action.isLoading)
                                const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2),
                                )
                              else
                                Icon(
                                  action.iconData,
                                  size: 18,
                                  color: action.color ??
                                      (isDark
                                          ? Colors.white70
                                          : Colors.black87),
                                ),
                              const SizedBox(width: 10),
                              Text(
                                action.label,
                                style: TextStyle(
                                  color: action.color,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  if (widget.onExpandFullscreen != null)
                    IconButton(
                      icon: Icon(
                        Icons.open_in_full_rounded,
                        size: 17,
                        color: isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.textSecondary,
                      ),
                      tooltip: 'Open Fullscreen',
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 30, minHeight: 30),
                      padding: EdgeInsets.zero,
                      onPressed: widget.onExpandFullscreen,
                    ),
                  if (widget.onClose != null)
                    IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.textSecondary,
                      ),
                      tooltip: 'Close Preview',
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 30, minHeight: 30),
                      padding: EdgeInsets.zero,
                      onPressed: widget.onClose,
                    ),
                ],
              ),
            ),
            Expanded(child: _buildContent(false)),
          ],
        ),
      );
    }

    return Dialog.fullscreen(
      child: Scaffold(
        backgroundColor: isDark ? AppColors.darkSurfaceCard : AppColors.pageBackground,
        appBar: AppBar(
          backgroundColor: AppColors.primaryGreen,
          foregroundColor: Colors.white,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.close, color: Colors.white),
            onPressed: () => Navigator.of(context).pop(),
            tooltip: 'Close',
          ),
          titleSpacing: 0,
          title: Row(
            children: [
              Icon(_typeIcon, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            ...shownDirectActions.map(
              (action) => IconButton(
                icon: action.isLoading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : Icon(action.iconData, color: Colors.white),
                tooltip: action.label,
                onPressed: action.onTap,
              ),
            ),
            if (allMenuActions.isNotEmpty)
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
                tooltip: 'More Actions',
                onSelected: (id) {
                  final action = allMenuActions.firstWhere((a) => a.id == id);
                  action.onTap?.call();
                },
                itemBuilder: (context) => allMenuActions.map((action) {
                  return PopupMenuItem<String>(
                    value: action.id,
                    child: Row(
                      children: [
                        if (action.isLoading)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          Icon(
                            action.iconData,
                            size: 20,
                            color: action.color ??
                                (isDark ? Colors.white70 : Colors.black87),
                          ),
                        const SizedBox(width: 12),
                        Text(
                          action.label,
                          style: TextStyle(
                            color: action.color,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            const SizedBox(width: 8),
          ],
        ),
        body: _buildContent(isMobile),
      ),
    );
  }

  Widget _buildContent(bool isMobile) {
    Widget content;
    if (_isImage) {
      content = _buildImagePreview();
    } else if (_isPdf || _isExcel) {
      content = _buildInlinePdfOrExcelPreview(isMobile);
    } else if (_isOffice) {
      content = _buildOfficeInfo(isMobile);
    } else {
      content = _buildGenericInfo(isMobile);
    }

    return content;
  }

  // ── Floating Zoom Overlay Controls ────────────────────────
  Widget _buildZoomControls({
    required VoidCallback onZoomIn,
    required VoidCallback onZoomOut,
    VoidCallback? onReset,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.zoom_out, color: Colors.white, size: 20),
            onPressed: onZoomOut,
            tooltip: 'Zoom Out',
            splashRadius: 18,
            padding: const EdgeInsets.all(8),
            constraints: const BoxConstraints(),
          ),
          if (onReset != null)
            IconButton(
              icon: const Icon(Icons.restart_alt, color: Colors.white, size: 18),
              onPressed: onReset,
              tooltip: 'Reset Zoom',
              splashRadius: 18,
              padding: const EdgeInsets.all(8),
              constraints: const BoxConstraints(),
            ),
          IconButton(
            icon: const Icon(Icons.zoom_in, color: Colors.white, size: 20),
            onPressed: onZoomIn,
            tooltip: 'Zoom In',
            splashRadius: 18,
            padding: const EdgeInsets.all(8),
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }

  // ── Inline PDF / Excel preview (matches Reports Screen) ──
  Widget _buildInlinePdfOrExcelPreview(bool isMobile) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final future = _previewPdfFuture;
    if (future == null) {
      return _isPdf ? _buildPdfInfo(isMobile) : _buildExcelInfo(isMobile);
    }

    return FutureBuilder<Uint8List>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            color: isDark ? AppColors.darkPageBackground : const Color(0xFFF3F4F6),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(
                    color: AppColors.primaryGreen,
                    strokeWidth: 2.4,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _isExcel ? 'Preparing spreadsheet preview…' : 'Loading PDF preview…',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return _isPdf ? _buildPdfInfo(isMobile) : _buildExcelInfo(isMobile);
        }
        final pdfBytes = snapshot.data!;
        final preview = MinimalPdfPreviewView(
          buildPdf: (_) async => pdfBytes,
          isDark: isDark,
          errorFallback: _isPdf ? _buildPdfInfo(isMobile) : _buildExcelInfo(isMobile),
        );
        if (_isExcel) {
          return Column(
            children: [
              ExcelPreviewNoticeBanner(
                isDark: isDark,
                onOpenExternal: _isOpeningExternal ? null : _openExternalExcel,
              ),
              Expanded(child: preview),
            ],
          );
        }
        return preview;
      },
    );
  }

  // ── Excel info panel ─────────────────────────────────────
  Widget _buildExcelInfo(bool isMobile) {
    return _buildDocInfoPanel(
      icon: _typeIcon,
      iconColor: _typeColor,
      title: _typeLabel,
      subtitle: _fileName,
      detail: widget.document?.size ??
          (widget.localFile != null
              ? '${(widget.localFile!.lengthSync() / 1024).toStringAsFixed(1)} KB'
              : 'Size unknown'),
      actions: [
        _actionButton(
          icon: Icons.open_in_new_rounded,
          label: 'OPEN SPREADSHEET',
          color: _typeColor,
          onTap: _isOpeningExternal ? () {} : _openExternalExcel,
        ),
        _actionButton(
          icon: Icons.download_rounded,
          label: 'DOWNLOAD',
          color: AppColors.primaryGreen,
          onTap: _downloadFile,
        ),
      ],
    );
  }

  // ── Image preview ─────────────────────────────────────────
  Widget _buildImagePreview() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      height: double.infinity,
      color: isDark ? AppColors.darkSurface2 : Colors.grey.shade100,
      child: _imageError
          ? _buildImageError()
          : Stack(
              alignment: Alignment.center,
              children: [
                // Main image
                InteractiveViewer(
                  transformationController: _imageTransformationController,
                  minScale: 0.5,
                  maxScale: 5.0,
                  constrained: true,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: widget.localFile != null
                          ? Image.file(
                              widget.localFile!,
                              fit: BoxFit.contain,
                              cacheWidth: 1600,
                            )
                          : Image.network(
                              _fileUrl,
                              fit: BoxFit.contain,
                              cacheWidth: 1600,
                              loadingBuilder: (ctx, child, progress) {
                                if (progress == null) return child;
                                return Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      CircularProgressIndicator(
                                        value: progress.expectedTotalBytes != null
                                            ? progress.cumulativeBytesLoaded /
                                                  progress.expectedTotalBytes!
                                            : null,
                                        color: AppColors.primaryGreen,
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        'Loading image…',
                                        style: TextStyle(
                                          color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                              errorBuilder: (context, error, stackTrace) {
                                WidgetsBinding.instance.addPostFrameCallback((_) {
                                  if (mounted) setState(() => _imageError = true);
                                });
                                return _buildImageError();
                              },
                            ),
                    ),
                  ),
                ),
                // Floating Zoom Controls
                Positioned(
                  bottom: 24,
                  right: 24,
                  child: _buildZoomControls(
                    onZoomIn: _zoomImageIn,
                    onZoomOut: _zoomImageOut,
                    onReset: () {
                      _imageTransformationController.value = Matrix4.identity();
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildImageError() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.broken_image_rounded,
            size: 64,
            color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
          ),
          const SizedBox(height: 12),
          Text(
            'Could not load image',
            style: TextStyle(color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary, fontSize: 14),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _downloadFile,
            icon: const Icon(Icons.download_rounded, size: 16),
            label: const Text('Download File'),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primaryGreen,
            ),
          ),
        ],
      ),
    );
  }

  // ── PDF info panel ────────────────────────────────────────
  Widget _buildPdfInfo(bool isMobile) {
    return _buildDocInfoPanel(
      icon: _typeIcon,
      iconColor: _typeColor,
      title: _typeLabel,
      subtitle: _fileName,
      detail: widget.document?.size ??
          (widget.localFile != null
              ? '${(widget.localFile!.lengthSync() / 1024).toStringAsFixed(1)} KB'
              : 'Size unknown'),
      actions: [
        _actionButton(
          icon: Icons.open_in_new_rounded,
          label: 'OPEN VIEWER',
          color: _typeColor,
          onTap: _isOpeningExternal ? () {} : _openInDefaultApp,
        ),
        _actionButton(
          icon: Icons.download_rounded,
          label: 'DOWNLOAD',
          color: AppColors.primaryGreen,
          onTap: _downloadFile,
        ),
      ],
    );
  }

  // ── Office doc info panel ─────────────────────────────────
  Widget _buildOfficeInfo(bool isMobile) {
    return _buildDocInfoPanel(
      icon: _typeIcon,
      iconColor: _typeColor,
      title: _typeLabel,
      subtitle: _fileName,
      detail: widget.document?.size ?? 'Size unknown',
      actions: [
        _actionButton(
          icon: Icons.download_rounded,
          label: 'DOWNLOAD',
          color: _typeColor,
          onTap: _downloadFile,
        ),
        _actionButton(
          icon: Icons.view_in_ar_rounded,
          label: 'VIEWER',
          color: AppColors.primaryGreen,
          onTap: _openInGoogleDocs,
        ),
      ],
    );
  }

  // ── Generic info panel ────────────────────────────────────
  Widget _buildGenericInfo(bool isMobile) {
    return _buildDocInfoPanel(
      icon: Icons.insert_drive_file_rounded,
      iconColor: AppColors.primaryGreen,
      title: 'Document File',
      subtitle: _fileName,
      detail: widget.document?.size ?? 'Size unknown',
      actions: [
        _actionButton(
          icon: Icons.download_rounded,
          label: 'DOWNLOAD',
          color: AppColors.primaryGreen,
          onTap: _downloadFile,
        ),
      ],
    );
  }

  Widget _buildDocInfoPanel({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required String detail,
    required List<Widget> actions,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      color: isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Big icon
              Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: iconColor.withValues(alpha: 0.2)),
                ),
                child: Icon(icon, size: 52, color: iconColor),
              ),
              const SizedBox(height: 20),
              Text(
                title,
                style: TextStyle(
                  color: iconColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (detail.isNotEmpty && detail != 'Size unknown') ...[
                const SizedBox(height: 6),
                Text(
                  detail,
                  style: TextStyle(
                    color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
              const SizedBox(height: 32),
              // Info note
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.blue.withValues(alpha: isDark ? 0.15 : 0.05),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.blue.withValues(alpha: isDark ? 0.3 : 0.15),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: Colors.blue,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'This file type cannot be previewed inline. '
                        'Use the buttons below to view or download it.',
                        style: TextStyle(
                          color: isDark ? Colors.blue.shade300 : Colors.blue,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              // Action buttons
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: actions,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return ElevatedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        elevation: 0,
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
    );
  }
}

class _PreviewActionItem {
  final String id;
  final String label;
  final IconData iconData;
  final VoidCallback? onTap;
  final Color? color;
  final bool isLoading;

  const _PreviewActionItem({
    required this.id,
    required this.label,
    required this.iconData,
    required this.onTap,
    this.color,
    this.isLoading = false,
  });
}

