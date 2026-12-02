import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/activity_formatter.dart';
import '../../shared/inputs/date_range_fields.dart';
import '../../shared/widgets/app_pagination.dart';
import '../../shared/widgets/app_error_state.dart';
import '../../../domain/entities/dashboard_models.dart';
import '../../providers/dashboard_provider.dart';
import '../../providers/auth_provider.dart';
import '../../shared/modals/view_activity_modal.dart';

class RecentActivitiesScreen extends ConsumerStatefulWidget {
  const RecentActivitiesScreen({super.key});

  @override
  ConsumerState<RecentActivitiesScreen> createState() =>
      _RecentActivitiesScreenState();
}

class _RecentActivitiesScreenState
    extends ConsumerState<RecentActivitiesScreen> {
  DateTime? _fromDate;
  DateTime? _toDate;

  void _clearFilters() {
    setState(() {
      _fromDate = null;
      _toDate = null;
    });
    ref.read(activityQueryProvider.notifier).reset();
  }

  void _showFilterDialog(ActivityQueryParams query, bool isTeacher) {
    String pendingAction = query.action.isEmpty ? 'All Actions' : query.action;
    String pendingEntity =
        query.entityTypes.isEmpty ? 'All Entities' : query.entityTypes;
    DateTime? tempFrom = _fromDate;
    DateTime? tempTo = _toDate;
    int pendingLimit = query.limit;

    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: EdgeInsets.symmetric(
              horizontal: 20,
              vertical: MediaQuery.of(context).size.height < 600 ? 16 : 40,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 460,
                maxHeight: MediaQuery.of(context).size.height * 0.88,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurfaceCard : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.15),
                      blurRadius: 10,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Header ──
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 16, 14),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.primaryGreen.withValues(
                                alpha: 0.1,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.tune_rounded,
                              size: 20,
                              color: AppColors.primaryGreen,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Filter Recent Activities',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? AppColors.darkTextPrimary
                                        : AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Narrow down activity logs',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isDark
                                        ? AppColors.darkTextSecondary
                                        : AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 20),
                            onPressed: () => Navigator.of(ctx).pop(),
                            color: isDark
                                ? AppColors.darkTextSecondary
                                : Colors.grey.shade500,
                          ),
                        ],
                      ),
                    ),

                    Divider(
                      height: 1,
                      thickness: 1,
                      color: isDark
                          ? AppColors.darkBorder
                          : Colors.grey.shade200,
                    ),

                    // ── Scrollable Body ──
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 16,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 1. Date Range Section
                            _buildSectionHeader(
                              context,
                              label: 'Date Range',
                              hasActiveFilter:
                                  tempFrom != null || tempTo != null,
                              onReset: () => setDialogState(() {
                                tempFrom = null;
                                tempTo = null;
                              }),
                            ),
                            const SizedBox(height: 8),
                            DateRangeFields(
                              fromDate: tempFrom,
                              toDate: tempTo,
                              onFromDateChanged: (date) =>
                                  setDialogState(() => tempFrom = date),
                              onToDateChanged: (date) =>
                                  setDialogState(() => tempTo = date),
                            ),

                            _buildDivider(isDark),

                            // 2. Action Filter
                            _buildSectionHeader(
                              context,
                              label: 'Action',
                              hasActiveFilter: pendingAction != 'All Actions',
                              onReset: () => setDialogState(
                                () => pendingAction = 'All Actions',
                              ),
                            ),
                            const SizedBox(height: 8),
                            _buildChipGroup(
                              context,
                              items: const [
                                'All Actions',
                                'CREATE',
                                'UPDATE',
                                'DELETE',
                              ],
                              selectedValue: pendingAction,
                              onSelected: (v) =>
                                  setDialogState(() => pendingAction = v),
                            ),

                            if (!isTeacher) ...[
                              _buildDivider(isDark),

                              // 3. Entity Type Filter
                              _buildSectionHeader(
                                context,
                                label: 'Entity Type',
                                hasActiveFilter:
                                    pendingEntity != 'All Entities',
                                onReset: () => setDialogState(
                                  () => pendingEntity = 'All Entities',
                                ),
                              ),
                              const SizedBox(height: 8),
                              _buildChipGroup(
                                context,
                                items: const [
                                  'All Entities',
                                  'student',
                                  'enrollment',
                                  'document',
                                  'user',
                                ],
                                labelBuilder: (s) => s == 'All Entities'
                                    ? 'All Entities'
                                    : s.toUpperCase(),
                                selectedValue: pendingEntity,
                                onSelected: (v) =>
                                    setDialogState(() => pendingEntity = v),
                              ),
                            ],

                            _buildDivider(isDark),

                            // 4. Page Size
                            _buildSectionHeader(
                              context,
                              label: 'Activities per Page',
                              hasActiveFilter: pendingLimit != 15,
                              onReset: () =>
                                  setDialogState(() => pendingLimit = 15),
                            ),
                            const SizedBox(height: 8),
                            _buildChipGroup(
                              context,
                              items: const ['10', '15', '20', '50'],
                              labelBuilder: (s) => '$s per page',
                              selectedValue: pendingLimit.toString(),
                              onSelected: (v) => setDialogState(
                                () => pendingLimit = int.tryParse(v) ?? 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    Divider(
                      height: 1,
                      thickness: 1,
                      color: isDark
                          ? AppColors.darkBorder
                          : Colors.grey.shade200,
                    ),

                    // ── Footer Buttons ──
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 1,
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: isDark
                                    ? AppColors.darkTextSecondary
                                    : AppColors.textSecondary,
                                side: BorderSide(
                                  color: isDark
                                      ? AppColors.darkBorder
                                      : Colors.grey.shade300,
                                ),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: () {
                                setDialogState(() {
                                  tempFrom = null;
                                  tempTo = null;
                                  pendingAction = 'All Actions';
                                  pendingEntity = 'All Entities';
                                  pendingLimit = 15;
                                });
                              },
                              child: const Text(
                                'Reset all',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryGreen,
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: () {
                                setState(() {
                                  _fromDate = tempFrom;
                                  _toDate = tempTo;
                                });
                                final notifier = ref.read(
                                  activityQueryProvider.notifier,
                                );
                                if (tempFrom != null) {
                                  notifier.setDateFrom(
                                    '${tempFrom!.year}-${tempFrom!.month.toString().padLeft(2, '0')}-${tempFrom!.day.toString().padLeft(2, '0')}',
                                  );
                                } else {
                                  notifier.setDateFrom('');
                                }
                                if (tempTo != null) {
                                  notifier.setDateTo(
                                    '${tempTo!.year}-${tempTo!.month.toString().padLeft(2, '0')}-${tempTo!.day.toString().padLeft(2, '0')}',
                                  );
                                } else {
                                  notifier.setDateTo('');
                                }
                                notifier.setAction(
                                  pendingAction == 'All Actions'
                                      ? ''
                                      : pendingAction,
                                );
                                notifier.setEntityTypes(
                                  pendingEntity == 'All Entities'
                                      ? ''
                                      : pendingEntity,
                                );
                                notifier.setLimit(pendingLimit);
                                Navigator.of(ctx).pop();
                              },
                              child: const Text(
                                'Apply Filters',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          ),
                        ],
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
  }

  Widget _buildSectionHeader(
    BuildContext context, {
    required String label,
    required bool hasActiveFilter,
    required VoidCallback onReset,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: isDark
                ? AppColors.darkTextSecondary
                : AppColors.textSecondary,
          ),
        ),
        if (hasActiveFilter)
          InkWell(
            onTap: onReset,
            borderRadius: BorderRadius.circular(4),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Text(
                'Clear',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primaryGreen,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildDivider(bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Divider(
        height: 1,
        thickness: 1,
        color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
      ),
    );
  }

  Widget _buildChipGroup(
    BuildContext context, {
    required List<String> items,
    required String selectedValue,
    required ValueChanged<String> onSelected,
    String Function(String)? labelBuilder,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: items.map((item) {
        final isSelected = item == selectedValue;
        final display = labelBuilder != null ? labelBuilder(item) : item;
        return ChoiceChip(
          label: Text(
            display,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
              color: isSelected
                  ? AppColors.primaryGreen
                  : (isDark
                      ? AppColors.darkTextPrimary
                      : AppColors.textPrimary),
            ),
          ),
          selected: isSelected,
          onSelected: (selected) {
            if (selected) {
              onSelected(item);
            }
          },
          selectedColor: AppColors.primaryGreen.withValues(alpha: 0.12),
          backgroundColor:
              isDark ? AppColors.darkSurface2 : Colors.grey.shade100,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
              color: isSelected
                  ? AppColors.primaryGreen
                  : (isDark ? AppColors.darkBorder : Colors.grey.shade300),
              width: 1,
            ),
          ),
          showCheckmark: false,
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activitiesAsync = ref.watch(recentActivitiesPageProvider);
    final query = ref.watch(activityQueryProvider);
    final isTeacher = ref.watch(authProvider).value?.role == 'teacher';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final hasActiveFilter =
        _fromDate != null ||
        _toDate != null ||
        query.action.isNotEmpty ||
        query.entityTypes.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Recent Activities',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        ),
        backgroundColor: AppColors.primaryGreen,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Column(
        children: [
          // ── Filter Top Bar ───────────────────────────────────────────────
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurfaceCard : Colors.white,
              border: Border(
                bottom: BorderSide(
                  color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
                ),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Row(
              children: [
                OutlinedButton.icon(
                  onPressed: () => _showFilterDialog(query, isTeacher),
                  icon: const Icon(
                    Icons.tune_rounded,
                    size: 16,
                  ),
                  label: Text(
                    hasActiveFilter ? 'Filtered' : 'Filter',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: hasActiveFilter
                        ? AppColors.primaryGreen.withValues(alpha: 0.1)
                        : (isDark ? AppColors.darkSurface2 : Colors.grey.shade50),
                    foregroundColor: hasActiveFilter
                        ? AppColors.primaryGreen
                        : (isDark
                            ? AppColors.darkTextPrimary
                            : AppColors.textPrimary),
                    side: BorderSide(
                      color: hasActiveFilter
                          ? AppColors.primaryGreen
                          : (isDark
                              ? AppColors.darkBorder
                              : Colors.grey.shade300),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                if (hasActiveFilter) ...[
                  const SizedBox(width: 10),
                  TextButton.icon(
                    onPressed: _clearFilters,
                    icon: const Icon(Icons.clear_rounded, size: 16),
                    label: const Text(
                      'Clear Filters',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: isDark ? Colors.red.shade300 : Colors.red.shade700,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // ── Content ──────────────────────────────────────────────────────
          Expanded(
            child: activitiesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: AppErrorState.fromError(
                  error: e,
                  onRetry: () => ref.invalidate(recentActivitiesPageProvider),
                ),
              ),
              data: (data) => data.activities.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.history_rounded,
                            size: 48,
                            color: isDark
                                ? AppColors.darkTextSecondary.withValues(
                                    alpha: 0.5,
                                  )
                                : Colors.grey.shade400,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No recent activities found.',
                            style: TextStyle(
                              fontSize: 14,
                              color: isDark
                                  ? AppColors.darkTextSecondary
                                  : Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      children: [
                        Expanded(child: _buildList(data.activities)),
                        if (data.totalPages > 1)
                          _buildPagination(data, query.page),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildList(List<RecentActivity> activities) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor = isDark ? AppColors.darkBorder : Colors.grey.shade200;
    final cardColor = isDark ? AppColors.darkSurfaceCard : Colors.white;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          itemCount: activities.length,
          itemBuilder: (context, index) {
            final a = activities[index];
            final formatted = ActivityFormatter.format(a);
            final isFirst = index == 0;
            final isLast = index == activities.length - 1;
            final onSurface = Theme.of(context).colorScheme.onSurface;
            final itemRadius = BorderRadius.vertical(
              top: isFirst ? const Radius.circular(12) : Radius.zero,
              bottom: isLast ? const Radius.circular(12) : Radius.zero,
            );

            return RepaintBoundary(
              child: ClipRRect(
                borderRadius: itemRadius,
                child: Container(
                  decoration: BoxDecoration(
                    color: cardColor,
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
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          mouseCursor: SystemMouseCursors.click,
                          onTap: () => ViewActivityModal.show(
                            context: context,
                            title: formatted.title,
                            description: formatted.details,
                            date: formatted.timestamp12H,
                            performedBy: formatted.actor,
                            action: a.action,
                            actionColor: formatted.color,
                            icon: formatted.icon,
                            entityType: a.entityType,
                            entityId: a.entityId?.toString(),
                            rawLog: a.description,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Action icon badge
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: formatted.color.withValues(
                                      alpha: isDark ? 0.18 : 0.12,
                                    ),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    formatted.icon,
                                    color: formatted.color,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                // Content
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      // Line 1: Short bold title + compact entity/bulk pills
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            formatted.title,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: onSurface,
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: isDark
                                                  ? Colors.white.withValues(
                                                      alpha: 0.08,
                                                    )
                                                  : Colors.grey.withValues(
                                                      alpha: 0.14,
                                                    ),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              formatted.entityLabel,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w600,
                                                color: onSurface.withValues(
                                                  alpha: 0.72,
                                                ),
                                              ),
                                            ),
                                          ),
                                          if (formatted.isBulk)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: formatted.color
                                                    .withValues(
                                                      alpha: isDark
                                                          ? 0.2
                                                          : 0.12,
                                                    ),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                'Bulk',
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: formatted.color,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 5),
                                      // Line 2+: Detailed description (up to 3 lines; full view on tap)
                                      Text(
                                        formatted.details,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          height: 1.4,
                                          color: isDark
                                              ? AppColors.darkTextSecondary
                                              : onSurface.withValues(
                                                  alpha: 0.78,
                                                ),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      // Footer line: Actor + 12H formatted timestamp
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.person_outline_rounded,
                                            size: 13,
                                            color: onSurface.withValues(
                                              alpha: 0.5,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                              'Action by: ${formatted.actor}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w500,
                                                color: isDark
                                                    ? AppColors
                                                          .darkTextSecondary
                                                    : Colors.grey.shade600,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Text(
                                            formatted.timestamp12H,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: isDark
                                                  ? AppColors.darkTextSecondary
                                                  : Colors.grey.shade600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Icon(
                                    Icons.chevron_right_rounded,
                                    size: 20,
                                    color: isDark
                                        ? AppColors.darkTextSecondary
                                              .withValues(alpha: 0.5)
                                        : Colors.grey.shade400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (!isLast) Divider(height: 1, color: borderColor),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildPagination(PaginatedActivities data, int current) {
    return AppPagination(
      currentPage: current,
      totalPages: data.totalPages,
      onPageChanged: (p) =>
          ref.read(activityQueryProvider.notifier).setPage(p),
    );
  }
}
