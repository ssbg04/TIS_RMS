import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/download_service.dart';
import '../../../core/utils/file_icon_helper.dart';
import '../../../domain/entities/document_requirement_model.dart';
import '../../../domain/entities/template_model.dart';
import '../../providers/document_provider.dart';
import '../../providers/template_provider.dart';
import '../../providers/auth_provider.dart';
import '../../shared/dialogs/error_dialog.dart';
import '../../shared/dialogs/success_dialog.dart';
import '../../shared/dialogs/warning_dialog.dart';
import '../../shared/inputs/app_text_field.dart';
import '../../shared/widgets/app_button_loader.dart';
import '../../shared/widgets/app_error_state.dart';
import '../../shared/widgets/app_guided_tour.dart';
import '../../shared/widgets/adaptive_side_sheet.dart';

class TemplatesModal extends ConsumerStatefulWidget {
  const TemplatesModal({super.key});

  static void open(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const TemplatesModal()),
    );
  }

  @override
  ConsumerState<TemplatesModal> createState() => _TemplatesModalState();
}

class _TemplatesModalState extends ConsumerState<TemplatesModal> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _searchDebounce;
  String _searchQuery = '';
  int _selectedFilterIndex = 0; // 0: All, 1: Active, 2: Inactive, 3: JHS, 4: SHS
  final Set<int> _downloadingIds = {};
  final GlobalKey _tourNewTemplateKey = GlobalKey();
  final GlobalKey _tourSearchFilterKey = GlobalKey();
  final GlobalKey _tourListKey = GlobalKey();

  bool get _isAdmin {
    final currentUser = ref.watch(authProvider).asData?.value;
    return currentUser?.role == 'admin' || currentUser?.role == 'superadmin';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (!mounted || GuidedTourService.isRunning) return;
      final user = ref.read(authProvider).asData?.value;
      if (user == null) return;
      final shouldStart = await GuidedTourService.shouldAutoStart(
        user.id,
        scope: 'templates',
      );
      if (!mounted || !shouldStart || GuidedTourService.isRunning) return;
      _startTemplatesTour(markUserId: user.id);
    });
  }

  void _startTemplatesTour({int? markUserId}) {
    final currentUser = ref.read(authProvider).asData?.value;
    final isAdmin =
        currentUser?.role == 'admin' || currentUser?.role == 'superadmin';

    final steps = <TourStep>[
      if (isAdmin && _tourNewTemplateKey.currentContext != null)
        TourStep(
          id: 'templates_new',
          title: 'Upload Official Templates',
          description:
              'Click New Template to upload blank .xlsx, .docx, or .pdf forms and link each to a Document Requirement.',
          icon: Icons.upload_file_rounded,
          targetKey: _tourNewTemplateKey,
        ),
      TourStep(
        id: 'templates_search_filter',
        title: 'Search & Level Filters',
        description:
            'Search templates or filter by Active, Inactive, JHS Only, or SHS Only.',
        icon: Icons.filter_list_rounded,
        targetKey: _tourSearchFilterKey,
      ),
      TourStep(
        id: 'templates_list',
        title: 'Download & Version History',
        description:
            'Download the latest official form, inspect previous versions, or edit/replace template files.',
        icon: Icons.file_download_outlined,
        targetKey: _tourListKey,
      ),
    ];

    GuidedTourService.start(
      context,
      steps: steps,
      onComplete: markUserId != null
          ? () => GuidedTourService.markCompleted(markUserId, scope: 'templates')
          : null,
    );
  }

  @override
  void dispose() {
    GuidedTourService.dismiss();
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  List<DocumentTemplateModel> _filterTemplates(List<DocumentTemplateModel> all) {
    return all.where((t) {
      if (_selectedFilterIndex == 1 && !t.isActive) return false;
      if (_selectedFilterIndex == 2 && t.isActive) return false;
      if (_selectedFilterIndex == 3 && t.requirementCategory != 'JHS') return false;
      if (_selectedFilterIndex == 4 && t.requirementCategory != 'SHS') return false;

      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final nameMatch = t.name.toLowerCase().contains(q);
        final descMatch = t.description?.toLowerCase().contains(q) ?? false;
        final reqMatch = t.requirementName?.toLowerCase().contains(q) ?? false;
        final fileMatch = t.currentFileName?.toLowerCase().contains(q) ?? false;
        if (!nameMatch && !descMatch && !reqMatch && !fileMatch) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  Future<void> _downloadTemplate(DocumentTemplateModel template) async {
    if (_downloadingIds.contains(template.id)) return;
    setState(() => _downloadingIds.add(template.id));

    try {
      final dirPath = await DownloadService.getDownloadDirectoryPath();
      final fileName = template.currentFileName ?? '${template.name}.docx';
      final savePath = '$dirPath${Platform.pathSeparator}$fileName';

      await ref
          .read(templateMutationProvider.notifier)
          .downloadTemplate(template.id, savePath);

      if (!mounted) return;
      showSuccessDialog(
        context,
        message: 'Template "${template.name}" downloaded.',
        filePath: savePath,
      );
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(
        context,
        'Download Failed',
        e.toString().replaceFirst('Exception: ', ''),
      );
    } finally {
      if (mounted) setState(() => _downloadingIds.remove(template.id));
    }
  }

  void _showCreateOrEditModal({DocumentTemplateModel? template}) {
    showAdaptiveSideSheet<void>(
      context: context,
      fallbackAsDialog: true,
      width: 460,
      builder: (_) => _TemplateFormDialog(template: template),
    );
  }

  void _showVersionHistory(DocumentTemplateModel template) {
    showAdaptiveSideSheet<void>(
      context: context,
      width: 460,
      builder: (_) => _TemplateVersionHistorySheet(templateId: template.id),
    );
  }

  void _confirmDelete(DocumentTemplateModel template) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1C1C1E) : Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.12)
                : Colors.black.withValues(alpha: 0.08),
            width: 0.5,
          ),
        ),
        title: const Text(
          'Delete Template',
          style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.error),
        ),
        content: Text(
          'Are you sure you want to delete "${template.name}"? All version files for this template will be permanently removed.',
          style: TextStyle(
            color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
          ),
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
              elevation: 0,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await ref
                    .read(templateMutationProvider.notifier)
                    .deleteTemplate(template.id);
                if (!mounted) return;
                showSuccessDialog(context, message: 'Template deleted successfully');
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

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final isWide = screenSize.width >= 720;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final templatesAsync = ref.watch(templatesListProvider);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).pop(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
      backgroundColor: isDark ? AppColors.darkPageBackground : const Color(0xFFF2F2F7),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1C1C1E) : AppColors.primaryGreen,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: isDark
            ? Border(
                bottom: BorderSide(
                  color: Colors.white.withValues(alpha: 0.12),
                  width: 0.5,
                ),
              )
            : null,
        titleSpacing: isWide ? null : 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                isWide ? 'Document Templates' : 'Templates',
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: TextStyle(
                  fontSize: isWide ? 18 : 16.5,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 8),
            templatesAsync.maybeWhen(
              data: (list) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${list.length}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
              orElse: () => const SizedBox.shrink(),
            ),
          ],
        ),
        actions: [
          GuidedTourHelpButton(
            onPressed: () => _startTemplatesTour(),
            color: Colors.white,
            tooltip: 'Templates Guide',
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            tooltip: 'Refresh',
            onPressed: () => ref.invalidate(templatesListProvider),
          ),
          if (isWide && _isAdmin)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: ElevatedButton.icon(
                key: _tourNewTemplateKey,
                onPressed: () => _showCreateOrEditModal(),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('New Template'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppColors.primaryGreen,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: templatesAsync.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: AppColors.primaryGreen),
              ),
              error: (e, _) => Center(
                child: AppErrorState.fromError(
                  error: e,
                  onRetry: () => ref.invalidate(templatesListProvider),
                ),
              ),
              data: (templates) {
                final filtered = _filterTemplates(templates);

                return LayoutBuilder(
                  builder: (context, constraints) {
                    final isDesktop = constraints.maxWidth >= 860;

                    return Column(
                      children: [
                        // Search & Filters toolbar
                        _buildControlBar(templates, isDesktop, isDark),

                        // Templates List / 2-Column Responsive Grid
                        Expanded(
                          child: RefreshIndicator(
                            key: _tourListKey,
                            color: AppColors.primaryGreen,
                            onRefresh: () =>
                                ref.refresh(templatesListProvider.future),
                            child: filtered.isEmpty
                                ? LayoutBuilder(
                                    builder: (context, emptyConstraints) =>
                                        SingleChildScrollView(
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      child: ConstrainedBox(
                                        constraints: BoxConstraints(
                                          minHeight:
                                              emptyConstraints.maxHeight,
                                        ),
                                        child: _buildEmptyState(
                                          templates.isEmpty,
                                          isDark,
                                        ),
                                      ),
                                    ),
                                  )
                                : isDesktop
                                    ? _buildDesktopGrid(filtered, isDark)
                                    : ListView.separated(
                                        physics:
                                            const AlwaysScrollableScrollPhysics(),
                                        padding: EdgeInsets.fromLTRB(
                                          16,
                                          12,
                                          16,
                                          isWide ? 16 : 84,
                                        ),
                                        itemCount: filtered.length,
                                        separatorBuilder: (_, _) =>
                                            const SizedBox(height: 12),
                                        itemBuilder: (ctx, i) =>
                                            _buildTemplateCard(
                                          filtered[i],
                                          isWide: isWide,
                                          isDark: isDark,
                                          equalHeight: false,
                                        ),
                                      ),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
      floatingActionButton: (!isWide && _isAdmin)
          ? FloatingActionButton.extended(
              key: _tourNewTemplateKey,
              backgroundColor: AppColors.primaryGreen,
              foregroundColor: Colors.white,
              elevation: 3,
              icon: const Icon(Icons.add),
              label: const Text('New Template', style: TextStyle(fontWeight: FontWeight.bold)),
              onPressed: () => _showCreateOrEditModal(),
            )
          : null,
        ),
      ),
    );
  }

  Widget _buildDesktopGrid(
    List<DocumentTemplateModel> filtered,
    bool isDark,
  ) {
    final rowCount = (filtered.length / 2).ceil();
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      itemCount: rowCount,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (ctx, rowIndex) {
        final firstIndex = rowIndex * 2;
        final secondIndex = firstIndex + 1;
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _buildTemplateCard(
                  filtered[firstIndex],
                  isWide: true,
                  isDark: isDark,
                  equalHeight: true,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: secondIndex < filtered.length
                    ? _buildTemplateCard(
                        filtered[secondIndex],
                        isWide: true,
                        isDark: isDark,
                        equalHeight: true,
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildControlBar(
    List<DocumentTemplateModel> templates,
    bool isDesktop,
    bool isDark,
  ) {
    final allCount = templates.length;
    final activeCount = templates.where((t) => t.isActive).length;
    final inactiveCount = templates.where((t) => !t.isActive).length;
    final jhsCount =
        templates.where((t) => t.requirementCategory == 'JHS').length;
    final shsCount =
        templates.where((t) => t.requirementCategory == 'SHS').length;

    final searchField = AppTextField(
      controller: _searchCtrl,
      focusNode: _searchFocusNode,
      hintText: 'Search template name, description, requirement...',
      prefixIcon: Icons.search,
      showClearButton: true,
      textInputAction: TextInputAction.search,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 9,
      ),
      onFieldSubmitted: (v) {
        _searchDebounce?.cancel();
        _searchFocusNode.unfocus();
        setState(() => _searchQuery = v);
      },
      onChanged: (v) {
        _searchDebounce?.cancel();
        if (v.isEmpty) {
          setState(() => _searchQuery = '');
        } else {
          _searchDebounce = Timer(
            const Duration(milliseconds: 200),
            () {
              if (mounted) setState(() => _searchQuery = v);
            },
          );
        }
      },
    );

    final chips = [
      _filterChip(0, 'All', allCount, isDark),
      _filterChip(1, 'Active', activeCount, isDark),
      _filterChip(2, 'Inactive', inactiveCount, isDark),
      _filterChip(3, 'JHS Only', jhsCount, isDark),
      _filterChip(4, 'SHS Only', shsCount, isDark),
    ];

    final segmentedTrack = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.04),
          width: 0.5,
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: chips,
        ),
      ),
    );

    return Container(
      key: _tourSearchFilterKey,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 2),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.08),
          width: 0.5,
        ),
      ),
      child: isDesktop
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(width: 280, child: searchField),
                const SizedBox(width: 12),
                Flexible(child: segmentedTrack),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                searchField,
                const SizedBox(height: 8),
                segmentedTrack,
              ],
            ),
    );
  }

  Widget _filterChip(int index, String label, int count, bool isDark) {
    final isSelected = _selectedFilterIndex == index;
    final activeTextColor =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;
    final inactiveTextColor =
        isDark ? const Color(0xFFAEAEB2) : const Color(0xFF636366);

    return InkWell(
      onTap: () => setState(() => _selectedFilterIndex = index),
      borderRadius: BorderRadius.circular(7.5),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark ? const Color(0xFF3A3A3C) : Colors.white)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(7.5),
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
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? activeTextColor : inactiveTextColor,
              ),
            ),
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.primaryGreen.withValues(
                        alpha: isDark ? 0.22 : 0.12,
                      )
                    : (isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.06)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: isSelected ? activeTextColor : inactiveTextColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(bool isAbsoluteEmpty, bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: AppColors.primaryGreen.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.file_present_rounded,
                size: 34,
                color: AppColors.primaryGreen,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              isAbsoluteEmpty ? 'No Document Templates' : 'No Templates Match Filter',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isAbsoluteEmpty
                  ? 'Upload official DepEd Form templates (.docx, .xlsx, .pdf) so teachers can download and use standardized forms.'
                  : 'Try clearing your search query or changing active/category filters.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: isDark ? AppColors.darkTextMuted : AppColors.textMuted,
              ),
            ),
            if (isAbsoluteEmpty && _isAdmin) ...[
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => _showCreateOrEditModal(),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Upload First Template'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryGreen,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTemplateCard(
    DocumentTemplateModel template, {
    required bool isWide,
    required bool isDark,
    required bool equalHeight,
  }) {
    final fileName = template.currentFileName ?? '${template.name}.docx';
    final fileColor = FileIconHelper.getColor(fileName);
    final fileIcon = FileIconHelper.getIcon(fileName);
    final isDownloading = _downloadingIds.contains(template.id);
    final isActive = template.isActive;
    final statusColor = isActive ? AppColors.primaryGreen : Colors.orange;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.08),
          width: 0.5,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _showVersionHistory(template),
          child: Padding(
            padding: EdgeInsets.all(isWide ? 14 : 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: equalHeight ? MainAxisSize.max : MainAxisSize.min,
              children: [
                // Header: Icon + Name + Active/Inactive status pill
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: fileColor.withValues(
                          alpha: isDark ? 0.20 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: fileColor.withValues(alpha: 0.22),
                          width: 0.5,
                        ),
                      ),
                      child: Icon(
                        fileIcon,
                        color: fileColor,
                        size: 17,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  template.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: isWide ? 14.5 : 13.5,
                                    fontWeight: FontWeight.w600,
                                    height: 1.25,
                                    color: isDark
                                        ? AppColors.darkTextPrimary
                                        : AppColors.textPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              // Subtle Active / Inactive status pill
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(
                                    alpha: isDark ? 0.16 : 0.10,
                                  ),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: statusColor.withValues(alpha: 0.25),
                                    width: 0.5,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 5.5,
                                      height: 5.5,
                                      decoration: BoxDecoration(
                                        color: statusColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 4.5),
                                    Text(
                                      isActive ? 'Active' : 'Inactive',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: statusColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (template.description != null &&
                              template.description!.trim().isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              template.description!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.35,
                                color: isDark
                                    ? AppColors.darkTextMuted
                                    : AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // Metadata chips: Requirement, Version, Filename
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (template.requirementName != null)
                      Container(
                        constraints: BoxConstraints(
                          maxWidth: isWide ? 240 : 180,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primaryGreen.withValues(
                            alpha: isDark ? 0.18 : 0.09,
                          ),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: AppColors.primaryGreen.withValues(alpha: 0.24),
                            width: 0.5,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.link_rounded,
                              size: 12,
                              color: AppColors.primaryGreen,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                template.requirementCategory != null
                                    ? '${template.requirementName!} (${template.requirementCategory})'
                                    : template.requirementName!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.primaryGreen,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    // Version metadata badge
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF2C2C2E)
                            : const Color(0xFFF2F2F7),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.10)
                              : Colors.black.withValues(alpha: 0.06),
                          width: 0.5,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.history_rounded,
                            size: 11.5,
                            color: isDark
                                ? AppColors.darkTextSecondary
                                : AppColors.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            template.currentVersionNumber != null
                                ? 'v${template.currentVersionNumber} (${template.versionCount} ver)'
                                : '${template.versionCount} ver',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? AppColors.darkTextSecondary
                                  : AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Current filename metadata badge
                    if (template.currentFileName != null)
                      Container(
                        constraints: BoxConstraints(
                          maxWidth: isWide ? 220 : 165,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF2C2C2E)
                              : const Color(0xFFF2F2F7),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.10)
                                : Colors.black.withValues(alpha: 0.06),
                            width: 0.5,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.insert_drive_file_outlined,
                              size: 11.5,
                              color: isDark
                                  ? AppColors.darkTextMuted
                                  : AppColors.textMuted,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                template.currentFileName!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w500,
                                  color: isDark
                                      ? AppColors.darkTextMuted
                                      : AppColors.textMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),

                if (equalHeight) const Spacer(),
                const SizedBox(height: 12),
                Divider(
                  height: 0.5,
                  thickness: 0.5,
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.07),
                ),
                const SizedBox(height: 10),

                // Footer Actions: Tonal Download Pill + Compact Icon Buttons
                Row(
                  children: [
                    Material(
                      color: AppColors.primaryGreen.withValues(
                        alpha: isDark ? 0.18 : 0.10,
                      ),
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        onTap: isDownloading
                            ? null
                            : () => _downloadTemplate(template),
                        borderRadius: BorderRadius.circular(20),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (isDownloading)
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.primaryGreen,
                                  ),
                                )
                              else
                                const Icon(
                                  Icons.download_rounded,
                                  size: 15.5,
                                  color: AppColors.primaryGreen,
                                ),
                              const SizedBox(width: 6),
                              Text(
                                isDownloading ? 'Downloading...' : 'Download',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.primaryGreen,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: Icon(
                        Icons.history_rounded,
                        size: 18,
                        color: isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.textSecondary,
                      ),
                      tooltip: 'Version History',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: const EdgeInsets.all(6),
                      onPressed: () => _showVersionHistory(template),
                    ),
                    if (_isAdmin) ...[
                      IconButton(
                        icon: Icon(
                          Icons.edit_outlined,
                          size: 17.5,
                          color: isDark
                              ? AppColors.darkTextSecondary
                              : AppColors.textSecondary,
                        ),
                        tooltip: 'Edit Template',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: const EdgeInsets.all(6),
                        onPressed: () =>
                            _showCreateOrEditModal(template: template),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.delete_outline,
                          size: 17.5,
                          color: AppColors.error,
                        ),
                        tooltip: 'Delete Template',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: const EdgeInsets.all(6),
                        onPressed: () => _confirmDelete(template),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// Add / Edit Template Dialog
// ─────────────────────────────────────────────────────────────
class _TemplateFormDialog extends ConsumerStatefulWidget {
  final DocumentTemplateModel? template;
  const _TemplateFormDialog({this.template});

  @override
  ConsumerState<_TemplateFormDialog> createState() => _TemplateFormDialogState();
}

class _TemplateFormDialogState extends ConsumerState<_TemplateFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  int? _selectedRequirementId;
  bool _isActive = true;
  File? _pickedFile;
  bool _isSaving = false;

  late final String _initialName;
  late final String _initialDesc;
  late final int? _initialRequirementId;
  late final bool _initialIsActive;

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  bool get _hasChanges {
    if (widget.template == null) return true;
    return _nameCtrl.text.trim() != _initialName ||
        _descCtrl.text.trim() != _initialDesc ||
        _selectedRequirementId != _initialRequirementId ||
        _isActive != _initialIsActive ||
        _pickedFile != null;
  }

  @override
  void initState() {
    super.initState();
    _initialName = (widget.template?.name ?? '').trim();
    _initialDesc = (widget.template?.description ?? '').trim();
    _initialRequirementId = widget.template?.requirementId;
    _initialIsActive = widget.template?.isActive ?? true;

    _nameCtrl = TextEditingController(text: widget.template?.name ?? '');
    _descCtrl = TextEditingController(text: widget.template?.description ?? '');
    _selectedRequirementId = widget.template?.requirementId;
    _isActive = widget.template?.isActive ?? true;

    _nameCtrl.addListener(_onFieldChanged);
    _descCtrl.addListener(_onFieldChanged);
  }

  @override
  void dispose() {
    _nameCtrl.removeListener(_onFieldChanged);
    _descCtrl.removeListener(_onFieldChanged);
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'docx', 'doc', 'xlsx', 'xls'],
      allowMultiple: false,
    );

    if (result != null && result.files.single.path != null) {
      setState(() {
        _pickedFile = File(result.files.single.path!);
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (widget.template == null && _pickedFile == null) {
      showWarningDialog(
        context,
        'Template File Required',
        'Please select a template file (.pdf, .docx, .doc, .xlsx, or .xls) to upload before creating a new template.',
      );
      return;
    }
    if (widget.template != null && !_hasChanges) {
      return;
    }

    setState(() => _isSaving = true);
    try {
      if (widget.template == null) {
        // Create
        await ref.read(templateMutationProvider.notifier).createTemplate(
              name: _nameCtrl.text.trim(),
              description: _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
              requirementId: _selectedRequirementId,
              isActive: _isActive,
              file: _pickedFile,
            );
        if (!mounted) return;
        Navigator.pop(context);
        showSuccessDialog(context, message: 'Template created successfully');
      } else {
        // Update info
        await ref.read(templateMutationProvider.notifier).updateTemplate(
              widget.template!.id,
              name: _nameCtrl.text.trim(),
              description: _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
              requirementId: _selectedRequirementId,
              isActive: _isActive,
            );
        // If a new version file was picked during edit, upload it too
        if (_pickedFile != null) {
          await ref.read(templateMutationProvider.notifier).uploadTemplateVersion(
                widget.template!.id,
                _pickedFile!,
              );
        }
        if (!mounted) return;
        Navigator.pop(context);
        showSuccessDialog(context, message: 'Template updated successfully');
      }
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(context, 'Save Failed', e.toString());
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEdit = widget.template != null;
    final reqsAsync = ref.watch(requirementsSettingsProvider);

    final seenReqIds = <int>{};
    final List<DocumentRequirementModel> allReqs = [];
    if (reqsAsync.hasValue) {
      for (final r in [...reqsAsync.value!.jhs, ...reqsAsync.value!.shs]) {
        if (seenReqIds.add(r.id)) {
          allReqs.add(r);
        }
      }
    }
    final validSelectedReqId =
        (_selectedRequirementId != null &&
            allReqs.any((r) => r.id == _selectedRequirementId))
        ? _selectedRequirementId
        : null;

    final isSideSheet = isInsideAdaptiveSideSheet(context);
    final formBody = Padding(
      padding: const EdgeInsets.all(22),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
                  // Title
                  Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: AppColors.primaryGreen.withValues(
                            alpha: isDark ? 0.20 : 0.12,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          Icons.file_present_rounded,
                          color: isDark
                              ? AppColors.primaryGreenLight
                              : AppColors.primaryGreen,
                          size: 17,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          isEdit ? 'Edit Template' : 'New Document Template',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Template Name
                  AppTextField(
                    controller: _nameCtrl,
                    label: 'Template Name',
                    isRequired: true,
                    hintText: 'e.g., SF10 JHS Official DepEd Form',
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Template name is required'
                        : null,
                  ),
                  const SizedBox(height: 14),

                  // Description
                  AppTextField(
                    controller: _descCtrl,
                    label: 'Description',
                    hintText: 'Optional notes, revision details',
                    maxLines: 2,
                  ),
                  const SizedBox(height: 14),

                  // Linked Requirement
                  AppDropdownField<int?>(
                    value: validSelectedReqId,
                    label: 'Linked Document Requirement',
                    prefixIcon: Icons.link_rounded,
                    hintText: 'None (General Template)',
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('None (General Template)'),
                      ),
                      ...allReqs.map(
                        (r) => DropdownMenuItem<int?>(
                          value: r.id,
                          child: Text(
                            '${r.name} (${r.category})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                    onChanged: (val) =>
                        setState(() => _selectedRequirementId = val),
                  ),
                  const SizedBox(height: 16),

                  // File Picker section
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF2C2C2E)
                          : const Color(0xFFF2F2F7),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.12)
                            : Colors.black.withValues(alpha: 0.08),
                        width: 0.5,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                isEdit ? 'Upload New File Version (Optional)' : 'Template File *',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: _pickFile,
                              icon: const Icon(Icons.attach_file, size: 16),
                              label: Text(_pickedFile == null ? 'Browse...' : 'Change'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.primaryGreen,
                                side: const BorderSide(color: AppColors.primaryGreen),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              ),
                            ),
                          ],
                        ),
                        if (_pickedFile != null) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              const Icon(Icons.check_circle, size: 16, color: AppColors.primaryGreen),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  _pickedFile!.path.split(Platform.pathSeparator).last,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.close, size: 16),
                                onPressed: () => setState(() => _pickedFile = null),
                              ),
                            ],
                          ),
                        ] else if (isEdit && widget.template!.currentFileName != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Current file: ${widget.template!.currentFileName} (v${widget.template!.currentVersionNumber ?? 1})',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark ? AppColors.darkTextMuted : AppColors.textMuted,
                            ),
                          ),
                        ] else ...[
                          const SizedBox(height: 4),
                          Text(
                            'Supported formats: .docx, .xlsx, .pdf, .xls, .doc',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark ? AppColors.darkTextMuted : AppColors.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Active Switch
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Active Template',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                        ),
                      ),
                      Switch(
                        value: _isActive,
                        activeThumbColor: AppColors.primaryGreen,
                        onChanged: (val) => setState(() => _isActive = val),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Actions
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        TextButton(
                          onPressed: _isSaving ? null : () => Navigator.pop(context),
                          child: const Text('CANCEL'),
                        ),
                        ElevatedButton(
                          onPressed:
                              (_isSaving || (isEdit && !_hasChanges))
                                  ? null
                                  : _save,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryGreen,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          ),
                          child: _isSaving
                              ? const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AppButtonLoader(size: 16),
                                    SizedBox(width: 8),
                                    Text('Saving...'),
                                  ],
                                )
                              : Text(isEdit ? 'SAVE CHANGES' : 'CREATE TEMPLATE'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

    if (isSideSheet) return formBody;
    return Dialog(
      backgroundColor: isDark ? const Color(0xFF1C1C1E) : Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.08),
          width: 0.5,
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: formBody,
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// Template Version History Sheet
// ─────────────────────────────────────────────────────────────
class _TemplateVersionHistorySheet extends ConsumerStatefulWidget {
  final int templateId;
  const _TemplateVersionHistorySheet({required this.templateId});

  @override
  ConsumerState<_TemplateVersionHistorySheet> createState() =>
      _TemplateVersionHistorySheetState();
}

class _TemplateVersionHistorySheetState
    extends ConsumerState<_TemplateVersionHistorySheet> {
  bool _isUploadingVersion = false;

  Future<void> _uploadNewVersion() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'docx', 'doc', 'xlsx', 'xls'],
      allowMultiple: false,
    );

    if (result == null || result.files.single.path == null) return;
    final file = File(result.files.single.path!);

    setState(() => _isUploadingVersion = true);
    try {
      final newVer = await ref
          .read(templateMutationProvider.notifier)
          .uploadTemplateVersion(widget.templateId, file);

      if (!mounted) return;
      showSuccessDialog(
        context,
        message: 'New version v$newVer uploaded successfully.',
      );
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(context, 'Upload Failed', e.toString());
    } finally {
      if (mounted) setState(() => _isUploadingVersion = false);
    }
  }

  Future<void> _downloadVersion(TemplateVersionModel version) async {
    try {
      final dirPath = await DownloadService.getDownloadDirectoryPath();
      final fileName = 'v${version.versionNumber}_${version.fileName}';
      final savePath = '$dirPath${Platform.pathSeparator}$fileName';

      await ref
          .read(templateMutationProvider.notifier)
          .downloadTemplate(widget.templateId, savePath);

      if (!mounted) return;
      showSuccessDialog(
        context,
        message: 'Version ${version.versionNumber} downloaded.',
        filePath: savePath,
      );
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(context, 'Download Failed', e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final templateAsync = ref.watch(templateDetailsProvider(widget.templateId));
    final currentUser = ref.watch(authProvider).asData?.value;
    final isAdmin = currentUser?.role == 'admin' || currentUser?.role == 'superadmin';

    final isSideSheet = isInsideAdaptiveSideSheet(context);

    Widget buildSheetBody(BuildContext ctx, ScrollController? scrollController) {
      return Container(
        decoration: isSideSheet
            ? null
            : BoxDecoration(
                color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(20)),
              ),
        child: Column(
          children: [
            if (!isSideSheet)
              // Handle
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 4),
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              )
            else
              const SizedBox(height: 10),

              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 16, 8),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: AppColors.primaryGreen.withValues(
                          alpha: isDark ? 0.20 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        Icons.history_rounded,
                        color: isDark
                            ? AppColors.primaryGreenLight
                            : AppColors.primaryGreen,
                        size: 17,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: templateAsync.maybeWhen(
                        data: (tmpl) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Template Versions',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              tmpl.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        orElse: () => const Text(
                          'Template Versions',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
              ),
              Divider(
                height: 0.5,
                thickness: 0.5,
                color: isDark
                    ? Colors.white.withValues(alpha: 0.10)
                    : Colors.black.withValues(alpha: 0.07),
              ),

              // Versions List
              Expanded(
                child: templateAsync.when(
                  loading: () => const Center(
                    child: CircularProgressIndicator(color: AppColors.primaryGreen),
                  ),
                  error: (e, _) => Center(
                    child: AppErrorState.fromError(
                      error: e,
                      onRetry: () => ref.invalidate(templateDetailsProvider(widget.templateId)),
                    ),
                  ),
                  data: (tmpl) {
                    final versions = tmpl.versions;
                    if (versions.isEmpty) {
                      return const Center(child: Text('No versions recorded yet.'));
                    }

                    return ListView.separated(
                      controller: scrollController,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      itemCount: versions.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 0.5,
                        thickness: 0.5,
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.10)
                            : Colors.black.withValues(alpha: 0.07),
                      ),
                      itemBuilder: (context, i) {
                        final v = versions[i];
                        final isLatest = v.isCurrent || i == 0;
                        final fileColor = FileIconHelper.getColor(v.fileName);
                        final fileIcon = FileIconHelper.getIcon(v.fileName);

                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          leading: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: fileColor.withValues(
                                    alpha: isDark ? 0.20 : 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: fileColor.withValues(alpha: 0.22),
                                    width: 0.5,
                                  ),
                                ),
                                child: Icon(fileIcon, color: fileColor, size: 17),
                              ),
                              if (isLatest)
                                Positioned(
                                  top: -4,
                                  right: -4,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: AppColors.primaryGreen,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      'Current',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 8,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          title: Text(
                            'Version ${v.versionNumber}',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                              color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                v.fileName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Wrap(
                                spacing: 8,
                                runSpacing: 2,
                                children: [
                                  Text(
                                    v.formattedSize,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: isDark ? AppColors.darkTextMuted : AppColors.textMuted,
                                    ),
                                  ),
                                  if (v.uploadedByName != null)
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(maxWidth: 120),
                                      child: Text(
                                        'by ${v.uploadedByName}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: isDark ? AppColors.darkTextMuted : AppColors.textMuted,
                                        ),
                                      ),
                                    ),
                                  if (v.createdAt != null)
                                    Text(
                                      '${v.createdAt!.month}/${v.createdAt!.day}/${v.createdAt!.year}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: isDark ? AppColors.darkTextMuted : AppColors.textMuted,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.download_rounded, size: 20),
                            color: AppColors.primaryGreen,
                            tooltip: 'Download Version',
                            onPressed: () => _downloadVersion(v),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),

              // Upload New Version Button at bottom (Admin only)
              if (isAdmin)
                Container(
                  padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
                  border: Border(
                    top: BorderSide(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.12)
                          : Colors.black.withValues(alpha: 0.08),
                      width: 0.5,
                    ),
                  ),
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: 42,
                  child: ElevatedButton.icon(
                    onPressed: _isUploadingVersion ? null : _uploadNewVersion,
                    icon: _isUploadingVersion
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.upload_file_rounded, size: 18),
                    label: Text(
                      _isUploadingVersion ? 'Uploading...' : 'Upload New Version',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryGreen,
                      foregroundColor: Colors.white,
                      elevation: 0,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
    }

    if (isSideSheet) {
      return buildSheetBody(context, null);
    }

    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      expand: false,
      builder: buildSheetBody,
    );
  }
}
