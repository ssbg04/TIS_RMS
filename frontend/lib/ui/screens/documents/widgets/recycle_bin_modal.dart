import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend/core/constants/app_colors.dart';
import 'package:frontend/core/utils/theme_extension.dart';
import 'package:frontend/ui/providers/document_provider.dart';
import 'package:frontend/ui/shared/dialogs/error_dialog.dart';
import 'package:frontend/ui/shared/dialogs/success_dialog.dart';
import 'package:frontend/ui/shared/inputs/app_search_bar.dart';
import 'package:frontend/ui/shared/modals/custom_modal.dart';
import 'package:frontend/ui/shared/widgets/adaptive_side_sheet.dart';
import 'package:frontend/ui/shared/widgets/app_error_state.dart';
import 'package:frontend/domain/repositories/document_repository.dart'
    show TrashDocumentModel;
import 'package:frontend/core/utils/file_icon_helper.dart';

class RecycleBinModal extends ConsumerStatefulWidget {
  const RecycleBinModal({super.key});

  @override
  ConsumerState<RecycleBinModal> createState() => _RecycleBinModalState();
}

class _RecycleBinModalState extends ConsumerState<RecycleBinModal> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  bool _isMultiSelectMode = false;
  final Set<int> _selectedTrashIds = {};
  String _selectedDocumentType = 'All Types';

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final screenW = MediaQuery.of(context).size.width;
    final isMobile = screenW < 700;
    final isSideSheet = isInsideAdaptiveSideSheet(context);
    final trashAsync = ref.watch(trashDocumentsProvider);

    final bodyColumn = Column(
      children: [
            // Top Bar: Multi-Select Header OR Search & Controls Header
            trashAsync.maybeWhen(
              data: (items) {
                final filteredItems = _getFilteredItems(items);
                if (_isMultiSelectMode) {
                  return _buildMultiSelectBar(isDark, isMobile, filteredItems);
                }
                return _buildControlsHeader(isDark, isMobile, items);
              },
              orElse: () => _buildControlsHeader(isDark, isMobile, []),
            ),

            const Divider(height: 1),

            // Content
            Expanded(
              child: trashAsync.when(
                loading: () => const Center(
                  child: CircularProgressIndicator(
                    color: AppColors.primaryGreen,
                  ),
                ),
                error: (err, _) => Center(
                  child: AppErrorState.fromError(
                    error: err,
                    onRetry: () => ref.invalidate(trashDocumentsProvider),
                  ),
                ),
                data: (items) {
                  final filteredItems = _getFilteredItems(items);

                  if (filteredItems.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32.0),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.delete_outline_rounded,
                              size: 64,
                              color: isDark ? AppColors.darkTextMuted : Colors.grey.shade300,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Recycle Bin is empty',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: isDark ? AppColors.darkTextPrimary : AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Soft-deleted documents will appear here.',
                              style: TextStyle(
                                color: isDark ? AppColors.darkTextSecondary : AppColors.textMuted,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: filteredItems.length,
                    separatorBuilder: (context, index) => Divider(
                      height: 1,
                      color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
                    ),
                    itemBuilder: (ctx, idx) {
                      final item = filteredItems[idx];
                      final isSelected = _selectedTrashIds.contains(item.id);

                      return InkWell(
                        onTap: _isMultiSelectMode
                            ? () {
                                setState(() {
                                  if (isSelected) {
                                    _selectedTrashIds.remove(item.id);
                                  } else {
                                    _selectedTrashIds.add(item.id);
                                  }
                                });
                              }
                            : null,
                        child: Container(
                          color: isSelected
                              ? Color.alphaBlend(
                                  AppColors.primaryGreen.withValues(
                                    alpha: isDark ? 0.22 : 0.12,
                                  ),
                                  isDark
                                      ? AppColors.darkSurfaceCard
                                      : AppColors.surfaceWhite,
                                )
                              : Colors.transparent,
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            leading: _isMultiSelectMode
                                ? Checkbox(
                                    value: isSelected,
                                    activeColor: AppColors.primaryGreen,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    onChanged: (val) {
                                      setState(() {
                                        if (val == true) {
                                          _selectedTrashIds.add(item.id);
                                        } else {
                                          _selectedTrashIds.remove(item.id);
                                        }
                                      });
                                    },
                                  )
                                : Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: FileIconHelper.getColor(
                                        item.fileName,
                                        docType: item.documentType,
                                      ).withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      FileIconHelper.getIcon(
                                        item.fileName,
                                        docType: item.documentType,
                                      ),
                                      color: FileIconHelper.getColor(
                                        item.fileName,
                                        docType: item.documentType,
                                      ),
                                      size: 22,
                                    ),
                                  ),
                            title: Text(
                              item.fileName,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                              ),
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4.0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (item.studentName != null &&
                                      item.studentName!.isNotEmpty)
                                    Text(
                                      'Student: ${item.studentName}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: isDark
                                            ? AppColors.darkTextSecondary
                                            : AppColors.textSecondary,
                                      ),
                                    ),
                                  const SizedBox(height: 2),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.red.withValues(
                                            alpha: isDark ? 0.2 : 0.1,
                                          ),
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(
                                            color: Colors.red.withValues(
                                              alpha: isDark ? 0.4 : 0.3,
                                            ),
                                          ),
                                        ),
                                        child: Text(
                                          '${item.daysRemaining} days remaining',
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: isDark
                                                ? Colors.redAccent.shade100
                                                : Colors.redAccent,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      if (item.documentType != null)
                                        Text(
                                          item.documentType!,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: isDark
                                                ? AppColors.darkTextMuted
                                                : AppColors.textMuted,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            trailing: isMobile
                                ? PopupMenuButton<String>(
                                    icon: Icon(
                                      Icons.more_vert,
                                      color: isDark
                                          ? AppColors.darkTextSecondary
                                          : AppColors.textSecondary,
                                    ),
                                    color: isDark ? AppColors.darkSurfaceCard : Colors.white,
                                    onSelected: (val) {
                                      if (val == 'restore') _handleRestore(item.id);
                                      if (val == 'delete') {
                                        _handlePermanentDelete(item);
                                      }
                                    },
                                    itemBuilder: (ctx) => [
                                      const PopupMenuItem(
                                        value: 'restore',
                                        child: Row(
                                          children: [
                                            Icon(
                                              Icons.restore,
                                              size: 18,
                                              color: AppColors.primaryGreen,
                                            ),
                                            SizedBox(width: 8),
                                            Text(
                                              'Restore',
                                              style: TextStyle(
                                                color: AppColors.primaryGreen,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const PopupMenuItem(
                                        value: 'delete',
                                        child: Row(
                                          children: [
                                            Icon(
                                              Icons.delete_forever,
                                              size: 18,
                                              color: AppColors.error,
                                            ),
                                            SizedBox(width: 8),
                                            Text(
                                              'DELETE',
                                              style: TextStyle(
                                                color: AppColors.error,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  )
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(
                                          Icons.restore,
                                          color: AppColors.primaryGreen,
                                        ),
                                        tooltip: 'Restore document',
                                        onPressed: () => _handleRestore(item.id),
                                      ),
                                      IconButton(
                                        icon: const Icon(
                                          Icons.delete_forever,
                                          color: AppColors.error,
                                        ),
                                        tooltip: 'Delete permanently',
                                        onPressed: () =>
                                            _handlePermanentDelete(item),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        );

    if (isSideSheet) {
      return ColoredBox(
        color: isDark ? AppColors.darkSurfaceCard : AppColors.pageBackground,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              color: AppColors.primaryGreen,
              child: Row(
                children: [
                  const Icon(
                    Icons.delete_outline,
                    color: Colors.white,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Recycle Bin',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close,
                      color: Colors.white,
                      size: 20,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(child: bodyColumn),
          ],
        ),
      );
    }

    return CustomModal(
      title: 'Recycle Bin',
      icon: Icons.delete_outline,
      maxWidth: 800,
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 800),
        child: bodyColumn,
      ),
    );
  }

  List<TrashDocumentModel> _getFilteredItems(List<TrashDocumentModel> items) {
    var filtered = items;

    if (_selectedDocumentType != 'All Types') {
      filtered = filtered
          .where(
            (i) => (i.documentType ?? 'Unknown') == _selectedDocumentType,
          )
          .toList();
    }

    if (_searchController.text.isNotEmpty) {
      final s = _searchController.text.toLowerCase();
      filtered = filtered
          .where(
            (i) =>
                i.fileName.toLowerCase().contains(s) ||
                (i.studentName ?? '').toLowerCase().contains(s),
          )
          .toList();
    }

    return filtered;
  }

  Widget _buildControlsHeader(
    bool isDark,
    bool isMobile,
    List<TrashDocumentModel> items,
  ) {
    return Container(
      color: isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Flexible(
            child: LayoutBuilder(
              builder: (context, constraints) => AppSearchBar(
                hint: 'Search recycle bin...',
                controller: _searchController,
                focusNode: _searchFocusNode,
                debounceDuration: const Duration(milliseconds: 280),
                onChanged: (v) => setState(() {}),
                maxWidth: isMobile ? constraints.maxWidth : 300,
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (!_searchFocusNode.hasFocus) ...[
            Tooltip(
              message: 'Filter by Document Type',
              child: IconButton(
                icon: Badge(
                  isLabelVisible: _selectedDocumentType != 'All Types',
                  backgroundColor: AppColors.primaryGreen,
                  child: Icon(
                    Icons.tune_rounded,
                    color: _selectedDocumentType != 'All Types'
                        ? AppColors.primaryGreen
                        : (isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.textSecondary),
                  ),
                ),
                onPressed: () {
                  final docTypes = items
                      .map((e) => e.documentType ?? 'Unknown')
                      .toSet()
                      .toList()
                    ..sort();
                  _showFilterDialog(docTypes);
                },
              ),
            ),
            const SizedBox(width: 4),
            _buildMoreOptionsDropdown(isDark),
          ],
        ],
      ),
    );
  }

  Widget _buildMoreOptionsDropdown(bool isDark) {
    return PopupMenuButton<String>(
      icon: Icon(
        Icons.more_vert,
        color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
      ),
      tooltip: 'More Options',
      position: PopupMenuPosition.under,
      color: isDark ? AppColors.darkSurfaceCard : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      onSelected: (value) {
        if (value == 'multi_select') {
          setState(() {
            _isMultiSelectMode = !_isMultiSelectMode;
            if (!_isMultiSelectMode) {
              _selectedTrashIds.clear();
            }
          });
        }
      },
      itemBuilder: (context) => [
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
                style: TextStyle(
                  fontSize: 14,
                  color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMultiSelectBar(
    bool isDark,
    bool isMobile,
    List<TrashDocumentModel> filteredItems,
  ) {
    final filteredIds = filteredItems.map((i) => i.id).toSet();
    final bool allSelected = filteredIds.isNotEmpty &&
        filteredIds.every((id) => _selectedTrashIds.contains(id));
    final count = _selectedTrashIds.length;

    return Container(
      height: 52,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceCard : AppColors.primaryGreen,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : Colors.transparent,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.close, color: Colors.white),
            tooltip: 'Exit Selection',
            onPressed: () {
              setState(() {
                _selectedTrashIds.clear();
                _isMultiSelectMode = false;
              });
            },
          ),
          const SizedBox(width: 4),
          Text(
            count == 0 ? 'Select items' : '$count selected',
            style: const TextStyle(
              fontSize: 16,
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
            onPressed: filteredItems.isEmpty
                ? null
                : () {
                    setState(() {
                      if (allSelected) {
                        _selectedTrashIds.clear();
                      } else {
                        _selectedTrashIds.addAll(filteredIds);
                      }
                    });
                  },
          ),
          if (count > 0) ...[
            IconButton(
              icon: const Icon(Icons.restore, color: Colors.white),
              tooltip: 'Restore',
              onPressed: () => _handleBulkRestore(_selectedTrashIds.toList()),
            ),
            IconButton(
              icon: const Icon(Icons.delete_forever, color: Colors.white),
              tooltip: 'Delete Forever',
              onPressed: () => _handleBulkPermanentDelete(_selectedTrashIds.toList()),
            ),
          ],
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Future<void> _handleRestore(int id) async {
    try {
      await ref.read(trashMutationProvider.notifier).restoreDocument(id);
      if (mounted) {
        showSuccessDialog(context, message: 'Document has been restored.');
      }
    } catch (e) {
      if (mounted) {
        showErrorDialog(
          context,
          'Restore Failed',
          e.toString().replaceFirst('Exception: ', ''),
        );
      }
    }
  }

  Future<void> _handleBulkRestore(List<int> ids) async {
    try {
      await ref.read(trashMutationProvider.notifier).bulkRestore(ids);
      if (mounted) {
        setState(() {
          _selectedTrashIds.clear();
        });
        showSuccessDialog(
          context,
          message: 'Selected documents restored successfully.',
        );
      }
    } catch (e) {
      if (mounted) {
        showErrorDialog(
          context,
          'Bulk Restore Failed',
          e.toString().replaceFirst('Exception: ', ''),
        );
      }
    }
  }

  Future<bool> _showFinalPermanentDeleteConfirmation({
    String? fileName,
    int? count,
  }) async {
    if (!mounted) return false;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isBulk = count != null;
    final targetSummary = isBulk
        ? 'You are about to permanently delete $count selected ${count == 1 ? 'document' : 'documents'}.'
        : 'You are about to permanently delete "${fileName ?? 'this document'}".';
    final reminderMessage = isBulk
        ? 'This action cannot be undone. Please confirm that you have the updated, correct, or replacement copies of these files ready before permanently deleting.'
        : 'This action cannot be undone. Please confirm that you have the updated, correct, or replacement copy of this file ready before permanently deleting.';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? AppColors.darkSurfaceCard : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: isDark ? 0.2 : 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.delete_forever_rounded,
                color: AppColors.error,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                'Final Confirmation',
                style: TextStyle(
                  color: isDark
                      ? AppColors.darkTextPrimary
                      : AppColors.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              targetSummary,
              style: TextStyle(
                color: isDark
                    ? AppColors.darkTextPrimary
                    : AppColors.textPrimary,
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: isDark ? 0.14 : 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.error.withValues(alpha: isDark ? 0.35 : 0.25),
                ),
              ),
              child: Text(
                reminderMessage,
                style: TextStyle(
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: TextStyle(
                color: isDark
                    ? AppColors.darkTextSecondary
                    : AppColors.textSecondary,
              ),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            child: const Text('Yes, Permanently Delete'),
          ),
        ],
      ),
    );

    return confirmed == true;
  }

  Future<void> _handlePermanentDelete(TrashDocumentModel item) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? AppColors.darkSurfaceCard : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: AppColors.error),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Confirm Permanent Deletion',
                style: TextStyle(
                  color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                  fontSize: 17,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Are you sure you want to permanently delete "${item.fileName}"? This will remove the file from the disk and cannot be undone.',
          style: TextStyle(
            color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'CANCEL',
              style: TextStyle(
                color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: const Text('DELETE'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    final finalConfirm = await _showFinalPermanentDeleteConfirmation(
      fileName: item.fileName,
    );
    if (!finalConfirm || !mounted) return;

    try {
      await ref.read(trashMutationProvider.notifier).permanentDelete(item.id);
      if (mounted) {
        showSuccessDialog(context, message: 'Document permanently deleted.');
      }
    } catch (e) {
      if (mounted) {
        showErrorDialog(
          context,
          'Deletion Failed',
          e.toString().replaceFirst('Exception: ', ''),
        );
      }
    }
  }

  Future<void> _handleBulkPermanentDelete(List<int> ids) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? AppColors.darkSurfaceCard : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: AppColors.error),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Confirm Bulk Deletion',
                style: TextStyle(
                  color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                  fontSize: 17,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Are you sure you want to permanently delete these ${ids.length} documents? This will delete the files from the disk and cannot be undone.',
          style: TextStyle(
            color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'CANCEL',
              style: TextStyle(
                color: isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: const Text('DELETE'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    final finalConfirm = await _showFinalPermanentDeleteConfirmation(
      count: ids.length,
    );
    if (!finalConfirm || !mounted) return;

    try {
      await ref.read(trashMutationProvider.notifier).bulkPermanentDelete(ids);
      if (mounted) {
        setState(() {
          _selectedTrashIds.clear();
        });
        showSuccessDialog(
          context,
          message: 'Selected documents permanently deleted.',
        );
      }
    } catch (e) {
      if (mounted) {
        showErrorDialog(
          context,
          'Bulk Deletion Failed',
          e.toString().replaceFirst('Exception: ', ''),
        );
      }
    }
  }

  void _showFilterDialog(List<String> availableDocTypes) {
    String tempType = _selectedDocumentType;
    final options = ['All Types', ...availableDocTypes];
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: isDark ? AppColors.darkSurfaceCard : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.tune_rounded, color: AppColors.primaryGreen),
              const SizedBox(width: 8),
              Text(
                'Filter Recycle Bin',
                style: TextStyle(
                  color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Document Type',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: tempType,
                dropdownColor: isDark ? AppColors.darkSurface2 : Colors.white,
                isExpanded: true,
                style: TextStyle(
                  color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                  fontSize: 14,
                ),
                decoration: InputDecoration(
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(
                      color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(
                      color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: AppColors.primaryGreen),
                  ),
                ),
                items: options
                    .map(
                      (e) => DropdownMenuItem(
                        value: e,
                        child: Text(
                          e,
                          style: TextStyle(
                            color: isDark
                                ? AppColors.darkTextPrimary
                                : AppColors.textPrimary,
                          ),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setDialogState(() => tempType = v!),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(
                'CANCEL',
                style: TextStyle(
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.textSecondary,
                ),
              ),
            ),
            TextButton(
              onPressed: () {
                setState(() => _selectedDocumentType = 'All Types');
                Navigator.of(ctx).pop();
              },
              child: const Text(
                'RESET',
                style: TextStyle(color: AppColors.error),
              ),
            ),
            FilledButton(
              onPressed: () {
                setState(() => _selectedDocumentType = tempType);
                Navigator.of(ctx).pop();
              },
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryGreen,
              ),
              child: const Text('APPLY'),
            ),
          ],
        ),
      ),
    );
  }
}
