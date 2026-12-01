import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:calendar_date_picker2/calendar_date_picker2.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/date_utils.dart' as pht;
import '../../providers/navigation_provider.dart';
import '../../providers/dashboard_provider.dart';
import '../../../domain/entities/dashboard_models.dart';
import '../../providers/activity_provider.dart';
import '../../providers/login_sessions_provider.dart';
import '../../../core/utils/ip_location_helper.dart';
import '../../shared/modals/view_activity_modal.dart';
import '../../shared/widgets/app_pagination.dart';
import '../../shared/widgets/app_error_state.dart';
import '../../shared/widgets/app_skeleton_loader.dart';
import '../../shared/widgets/adaptive_side_sheet.dart';
import '../../shared/inputs/app_search_bar.dart';

enum AuditTab { activities, users, sessions }

class AuditTrailScreen extends ConsumerStatefulWidget {
  final String userRole;
  final AuditTab initialTab;

  const AuditTrailScreen({
    super.key,
    required this.userRole,
    this.initialTab = AuditTab.activities,
  });

  @override
  ConsumerState<AuditTrailScreen> createState() => _AuditTrailScreenState();
}

class _AuditTrailScreenState extends ConsumerState<AuditTrailScreen> {
  late AuditTab _selectedTab;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final FocusNode _shortcutFocusNode = FocusNode();
  ProviderSubscription<String>? _tabListener;

  DateTime? _fromDate;
  DateTime? _toDate;


  @override
  void initState() {
    super.initState();
    _selectedTab = widget.userRole == 'teacher'
        ? AuditTab.activities
        : widget.initialTab;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(auditTrailActiveTabProvider.notifier).state = _selectedTab.index;
      final currentTab = ref.read(activeTabProvider);
      if (currentTab == 'History' || currentTab == 'Activity History') {
        _shortcutFocusNode.requestFocus();
      }

      _tabListener = ref.listenManual<String>(activeTabProvider, (
        previous,
        next,
      ) {
        if (!mounted) return;
        if (next == 'History' || next == 'Activity History') {
          Future.delayed(const Duration(milliseconds: 120), () {
            if (mounted) {
              _shortcutFocusNode.requestFocus();
            }
          });
        } else {
          _clearFilters();
        }
      });
    });
  }

  @override
  void dispose() {
    _tabListener?.close();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _shortcutFocusNode.dispose();
    super.dispose();
  }

  void _clearFilters() {
    if (!mounted) return;
    setState(() {
      _fromDate = null;
      _toDate = null;
      _searchController.clear();
    });
    ref.read(activityQueryProvider.notifier).reset();
    ref.read(userHistoryQueryProvider.notifier).reset();
    ref.read(loginSessionsQueryProvider.notifier).reset();
  }


  Color _getActionColor(String action) {
    final act = action.toUpperCase();
    if (act.contains('CREATE') || act.contains('ADD')) {
      return const Color(0xFF10B981); // Emerald Green
    }
    if (act.contains('UPDATE')) {
      return const Color(0xFF3B82F6); // Blue
    }
    if (act.contains('ARCHIVE') || act.contains('INACTIVE')) {
      return const Color(0xFFF59E0B); // Amber / Orange
    }
    if (act.contains('DELETE') || act.contains('DROP') || act.contains('FAILED_LOGIN')) {
      return const Color(0xFFEF4444); // Red
    }
    return AppColors.primaryGreen;
  }

  IconData _getActionIcon(String action) {
    final act = action.toUpperCase();
    if (act.contains('CREATE') || act.contains('ADD')) {
      return Icons.add_circle_outline_rounded;
    }
    if (act.contains('UPDATE')) {
      return Icons.edit_note_rounded;
    }
    if (act.contains('ARCHIVE') || act.contains('INACTIVE')) {
      return Icons.archive_outlined;
    }
    if (act.contains('FAILED_LOGIN')) {
      return Icons.gpp_bad_outlined;
    }
    if (act.contains('DELETE')) {
      return Icons.delete_outline_rounded;
    }
    return Icons.history_rounded;
  }

  String _getBasicActionTitle(String action) {
    final act = action.toLowerCase();
    if (act.contains('create') || act.contains('add')) {
      return 'Added user';
    }
    if (act.contains('update') || act.contains('edit')) {
      return 'Updated user';
    }
    if (act.contains('deactivate')) {
      return 'Deactivated user';
    }
    if (act.contains('activate')) {
      return 'Activated user';
    }
    if (act.contains('delete')) {
      return 'Deleted user';
    }
    if (act.contains('reset')) {
      return 'Reset user password';
    }
    return '$action user';
  }

  Map<String, String> _formatHumanReadableActivity(RecentActivity item) {
    final actor = item.performedBy ?? item.username ?? 'System';
    final act = item.action.toUpperCase();
    final type = item.entityType.toLowerCase();
    String desc = item.description.trim();

    String plainAction = '';
    String target = '';

    if (desc.startsWith('BULK OCR CREATE student')) {
      plainAction = 'enrolled student via Bulk OCR';
      target = desc.substring(24).trim();
    } else if (desc.startsWith('DELETE student:')) {
      plainAction = 'deleted student record';
      target = desc.substring(15).trim();
    } else if (desc.startsWith('Created student')) {
      plainAction = 'created student record';
      target = desc.substring(15).trim();
    } else if (desc.startsWith('Updated student')) {
      plainAction = 'updated student record';
      target = desc.substring(15).trim();
    } else if (desc.startsWith('Enrolled student:')) {
      plainAction = 'enrolled student';
      target = desc.substring(17).trim();
    } else if (desc.startsWith('UPDATE enrollment')) {
      plainAction = 'updated enrollment details';
      target = desc.replaceAll(RegExp(r'UPDATE enrollment \d+ student'), 'Student').trim();
    } else if (act == 'FAILED_LOGIN' || desc.startsWith('Failed login lockout')) {
      plainAction = 'locked out after failed logins';
      target = desc;
    } else if (desc.startsWith('Password reset completed')) {
      plainAction = 'completed password reset';
      target = desc.contains('for') ? desc.split('for').last.trim() : '';
    } else if (desc.contains('permanently self-deleted')) {
      plainAction = 'deleted account permanently';
      target = actor;
    } else if (act == 'CREATE' && type == 'student') {
      plainAction = 'created new student';
      target = desc.isNotEmpty ? desc : 'Student #${item.entityId ?? ''}';
    } else if (act == 'UPDATE' && type == 'student') {
      plainAction = 'updated student record';
      target = desc.isNotEmpty ? desc : 'Student #${item.entityId ?? ''}';
    } else if (act == 'DELETE' && type == 'student') {
      plainAction = 'deleted student record';
      target = desc.isNotEmpty ? desc : 'Student #${item.entityId ?? ''}';
    } else if (type == 'document') {
      if (act.contains('UPLOAD') || desc.toLowerCase().contains('upload')) {
        plainAction = 'uploaded document';
      } else if (act.contains('VERIF') || desc.toLowerCase().contains('verif')) {
        plainAction = 'verified document';
      } else if (act.contains('DELETE') || desc.toLowerCase().contains('delet')) {
        plainAction = 'deleted document';
      } else {
        plainAction = 'updated document';
      }
      target = desc.isNotEmpty ? desc : 'Document #${item.entityId ?? ''}';
    } else {
      plainAction = '${act.toLowerCase()} $type';
      target = desc;
    }

    if (target.toLowerCase() == plainAction.toLowerCase() || target.isEmpty) {
      target = item.entityId != null ? '${type.toUpperCase()} #${item.entityId}' : '';
    }

    // Capitalize first letter of action for display
    final capitalizedAction = plainAction.isNotEmpty
        ? '${plainAction[0].toUpperCase()}${plainAction.substring(1)}'
        : plainAction;

    final headline = target.isNotEmpty && !target.startsWith(actor)
        ? '$actor $plainAction for $target'
        : '$actor $plainAction';

    return {
      'actor': actor,
      'action': capitalizedAction,
      'target': target,
      'headline': headline,
      'description': desc.isNotEmpty ? desc : headline,
    };
  }

  void _applySearch(String val) {
    if (_selectedTab == AuditTab.activities) {
      ref.read(activityQueryProvider.notifier).setSearch(val);
    } else if (_selectedTab == AuditTab.users) {
      ref.read(userHistoryQueryProvider.notifier).setSearch(val);
    } else {
      ref.read(loginSessionsQueryProvider.notifier).setSearch(val);
    }
  }

  void _refreshCurrentTab() {
    if (_selectedTab == AuditTab.activities) {
      ref.invalidate(recentActivitiesPageProvider);
    } else if (_selectedTab == AuditTab.users) {
      ref.invalidate(userHistoryPageProvider);
    } else {
      ref.invalidate(loginSessionsPageProvider);
    }
  }

  Future<void> _showSearchDialog(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hint = _selectedTab == AuditTab.activities
        ? 'Search description or user...'
        : _selectedTab == AuditTab.users
            ? 'Search user or admin...'
            : 'Search username or name...';

    if (_searchController.text.isNotEmpty) {
      _searchController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _searchController.text.length,
      );
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _searchFocusNode.requestFocus();
      }
    });

    await showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (ctx) {
        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, kToolbarHeight + 24, 16, 0),
            child: Material(
              color: isDark ? AppColors.darkSurfaceCard : Colors.white,
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              child: AppSearchBar(
                hint: hint,
                controller: _searchController,
                focusNode: _searchFocusNode,
                autofocus: true,
                collapsible: false,
                maxWidth: 600,
                debounceDuration: const Duration(milliseconds: 280),
                onSubmitted: (val) {
                  Navigator.of(ctx).pop();
                  _applySearch(val);
                },
                onChanged: (val) {
                  _applySearch(val);
                },
              ),
            ),
          ),
        );
      },
    );
    if (mounted) {
      _searchFocusNode.unfocus();
      _shortcutFocusNode.requestFocus();
      setState(() {});
    }
  }

  Future<void> _showFilterDialog(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final actQuery = ref.read(activityQueryProvider);
    final usrQuery = ref.read(userHistoryQueryProvider);

    DateTime? tempFrom = _fromDate;
    DateTime? tempTo = _toDate;
    String tempAction = _selectedTab == AuditTab.activities
        ? actQuery.action
        : _selectedTab == AuditTab.users
            ? usrQuery.action
            : '';
    String tempRole = _selectedTab == AuditTab.users ? usrQuery.role : '';

    final isSideSheet = useWindowsRightSideSheet(context);
    await showAdaptiveSideSheet<void>(
      context: context,
      fallbackAsDialog: true,
      width: 440,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isActivities = _selectedTab == AuditTab.activities;
          final isUsers = _selectedTab == AuditTab.users;

          final content = Column(
            mainAxisSize: isSideSheet ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
                    // Header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.primaryGreen.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.tune_rounded,
                              size: 18,
                              color: AppColors.primaryGreen,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              isActivities
                                  ? 'Filter Activities'
                                  : isUsers
                                      ? 'Filter User Events'
                                      : 'Filter Login Sessions',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 20),
                            onPressed: () => Navigator.of(ctx).pop(),
                          ),
                        ],
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.grey.shade200,
                    ),

                    // Body
                    Flexible(
                      fit: isSideSheet ? FlexFit.tight : FlexFit.loose,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Date Range Picker
                            Text(
                              'Date Range',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 8),
                            InkWell(
                              onTap: () async {
                                final values = await showCalendarDatePicker2Dialog(
                                  context: ctx,
                                  config: CalendarDatePicker2WithActionButtonsConfig(
                                    calendarType: CalendarDatePicker2Type.range,
                                    firstDate: DateTime(2020),
                                    lastDate: DateTime.now().add(const Duration(days: 1)),
                                    selectedDayHighlightColor: AppColors.primaryGreen,
                                  ),
                                  dialogSize: const Size(325, 400),
                                  value: [?tempFrom, ?tempTo],
                                  borderRadius: BorderRadius.circular(16),
                                );
                                if (values != null && values.isNotEmpty) {
                                  setDialogState(() {
                                    tempFrom = values[0];
                                    tempTo = values.length > 1 ? values[1] : values[0];
                                  });
                                }
                              },
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: (tempFrom != null || tempTo != null)
                                        ? AppColors.primaryGreen
                                        : (isDark
                                            ? Colors.white.withValues(alpha: 0.08)
                                            : Theme.of(context).dividerColor.withValues(alpha: 0.3)),
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                  color: (tempFrom != null || tempTo != null)
                                      ? AppColors.primaryGreen.withValues(alpha: 0.06)
                                      : (isDark ? AppColors.darkSurface2 : Colors.grey.shade50),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.calendar_today_rounded,
                                      size: 16,
                                      color: (tempFrom != null || tempTo != null)
                                          ? AppColors.primaryGreen
                                          : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        tempFrom != null && tempTo != null
                                            ? '${tempFrom!.month}/${tempFrom!.day}/${tempFrom!.year} - ${tempTo!.month}/${tempTo!.day}/${tempTo!.year}'
                                            : tempFrom != null
                                                ? 'From ${tempFrom!.month}/${tempFrom!.day}/${tempFrom!.year}'
                                                : 'Select date range...',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: (tempFrom != null || tempTo != null)
                                              ? FontWeight.bold
                                              : FontWeight.normal,
                                          color: (tempFrom != null || tempTo != null)
                                              ? AppColors.primaryGreen
                                              : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                                        ),
                                      ),
                                    ),
                                    if (tempFrom != null || tempTo != null)
                                      GestureDetector(
                                        onTap: () {
                                          setDialogState(() {
                                            tempFrom = null;
                                            tempTo = null;
                                          });
                                        },
                                        child: const Icon(Icons.close_rounded, size: 16),
                                      ),
                                  ],
                                ),
                              ),
                            ),

                            // Action Filter Section (Activities and Users)
                            if (isActivities || isUsers) ...[
                              const SizedBox(height: 18),
                              Text(
                                'Action',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: (isActivities
                                        ? ['All', 'Add', 'Update', 'Archive', 'Delete']
                                        : ['All', 'Add', 'Update', 'Deactivate', 'Activate', 'Delete'])
                                    .map((act) {
                                  final isSel = (act == 'All' && (tempAction.isEmpty || tempAction == 'All')) ||
                                      tempAction.toLowerCase() == act.toLowerCase();
                                  return ChoiceChip(
                                    label: Text(act),
                                    selected: isSel,
                                    showCheckmark: false,
                                    selectedColor: AppColors.primaryGreen.withValues(alpha: 0.18),
                                    backgroundColor: isDark
                                        ? AppColors.darkSurface2
                                        : Colors.grey.shade100,
                                    side: BorderSide(
                                      color: isSel
                                          ? AppColors.primaryGreen
                                          : (isDark
                                              ? Colors.white.withValues(alpha: 0.08)
                                              : Theme.of(context).dividerColor.withValues(alpha: 0.2)),
                                    ),
                                    labelStyle: TextStyle(
                                      fontSize: 12,
                                      fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                                      color: isSel
                                          ? AppColors.primaryGreen
                                          : Theme.of(context).colorScheme.onSurface,
                                    ),
                                    onSelected: (selected) {
                                      setDialogState(() {
                                        tempAction = (act == 'All' || !selected) ? '' : act;
                                      });
                                    },
                                  );
                                }).toList(),
                              ),
                            ],

                            // Role Filter Section (Users tab only)
                            if (isUsers) ...[
                              const SizedBox(height: 18),
                              Text(
                                'User Role',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: ['All', 'Admin', 'Teacher', 'Staff'].map((role) {
                                  final isSel = (role == 'All' && (tempRole.isEmpty || tempRole == 'All')) ||
                                      tempRole.toLowerCase() == role.toLowerCase();
                                  return ChoiceChip(
                                    label: Text(role),
                                    selected: isSel,
                                    showCheckmark: false,
                                    selectedColor: AppColors.primaryGreen.withValues(alpha: 0.18),
                                    backgroundColor: isDark
                                        ? AppColors.darkSurface2
                                        : Colors.grey.shade100,
                                    side: BorderSide(
                                      color: isSel
                                          ? AppColors.primaryGreen
                                          : (isDark
                                              ? Colors.white.withValues(alpha: 0.08)
                                              : Theme.of(context).dividerColor.withValues(alpha: 0.2)),
                                    ),
                                    labelStyle: TextStyle(
                                      fontSize: 12,
                                      fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                                      color: isSel
                                          ? AppColors.primaryGreen
                                          : Theme.of(context).colorScheme.onSurface,
                                    ),
                                    onSelected: (selected) {
                                      setDialogState(() {
                                        tempRole = (role == 'All' || !selected) ? '' : role;
                                      });
                                    },
                                  );
                                }).toList(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),

                    // Footer Buttons
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.grey.shade200,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () {
                              setDialogState(() {
                                tempFrom = null;
                                tempTo = null;
                                tempAction = '';
                                tempRole = '';
                              });
                            },
                            child: const Text('Reset', style: TextStyle(color: Colors.redAccent)),
                          ),
                          const SizedBox(width: 10),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryGreen,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                            ),
                            onPressed: () {
                              setState(() {
                                _fromDate = tempFrom;
                                _toDate = tempTo;
                              });

                              final fromStr = tempFrom != null
                                  ? "${tempFrom!.year}-${tempFrom!.month.toString().padLeft(2, '0')}-${tempFrom!.day.toString().padLeft(2, '0')}"
                                  : '';
                              final toStr = tempTo != null
                                  ? "${tempTo!.year}-${tempTo!.month.toString().padLeft(2, '0')}-${tempTo!.day.toString().padLeft(2, '0')}"
                                  : '';

                              if (isActivities) {
                                ref.read(activityQueryProvider.notifier).setDateFrom(fromStr);
                                ref.read(activityQueryProvider.notifier).setDateTo(toStr);
                                ref.read(activityQueryProvider.notifier).setAction(tempAction);
                              } else if (isUsers) {
                                ref.read(userHistoryQueryProvider.notifier).setDateFrom(fromStr);
                                ref.read(userHistoryQueryProvider.notifier).setDateTo(toStr);
                                ref.read(userHistoryQueryProvider.notifier).setAction(tempAction);
                                ref.read(userHistoryQueryProvider.notifier).setRole(tempRole);
                              } else {
                                ref.read(loginSessionsQueryProvider.notifier).setDateFrom(fromStr);
                                ref.read(loginSessionsQueryProvider.notifier).setDateTo(toStr);
                              }

                              Navigator.of(ctx).pop();
                            },
                            child: const Text('Apply Filters'),
                          ),
                        ],
                      ),
                    ),
                  ],
                );

          if (isSideSheet) return content;

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: EdgeInsets.symmetric(
              horizontal: 20,
              vertical: MediaQuery.of(context).size.height < 600 ? 16 : 40,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurfaceCard : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.grey.shade200,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.15),
                      blurRadius: 10,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: content,
              ),
            ),
          );
        },
      ),
    );
    if (mounted) {
      _shortcutFocusNode.requestFocus();
    }
  }

  Widget _buildTabSwitcher(bool isDark, {bool isMobile = false}) {
    return Container(
      height: isMobile ? 34 : 36,
      decoration: BoxDecoration(
        color: isDark
            ? Colors.black.withValues(alpha: 0.25)
            : Colors.grey.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.all(3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildTabItem(
            label: 'Activities',
            icon: Icons.list_alt_rounded,
            tab: AuditTab.activities,
            isMobile: isMobile,
          ),
          _buildTabItem(
            label: 'Users',
            icon: Icons.account_circle_outlined,
            tab: AuditTab.users,
            isMobile: isMobile,
          ),
          _buildTabItem(
            label: 'Sessions',
            icon: Icons.devices_rounded,
            tab: AuditTab.sessions,
            isMobile: isMobile,
          ),
        ],
      ),
    );
  }

  Widget _buildActiveFiltersStrip(BuildContext context, bool isDark) {
    final actQuery = ref.watch(activityQueryProvider);
    final usrQuery = ref.watch(userHistoryQueryProvider);
    final sesQuery = ref.watch(loginSessionsQueryProvider);

    final currentSearch = _selectedTab == AuditTab.activities
        ? actQuery.search
        : _selectedTab == AuditTab.users
            ? usrQuery.search
            : sesQuery.search;

    final currentAction = _selectedTab == AuditTab.activities
        ? actQuery.action
        : _selectedTab == AuditTab.users
            ? usrQuery.action
            : '';

    final currentRole = _selectedTab == AuditTab.users ? usrQuery.role : '';

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          if (_fromDate != null || _toDate != null)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Chip(
                avatar: const Icon(Icons.calendar_today_rounded, size: 13),
                label: Text(
                  _fromDate != null && _toDate != null
                      ? '${_fromDate!.month}/${_fromDate!.day} - ${_toDate!.month}/${_toDate!.day}'
                      : 'From ${_fromDate!.month}/${_fromDate!.day}',
                  style: const TextStyle(fontSize: 11),
                ),
                deleteIcon: const Icon(Icons.close, size: 14),
                onDeleted: () {
                  setState(() {
                    _fromDate = null;
                    _toDate = null;
                  });
                  if (_selectedTab == AuditTab.activities) {
                    ref.read(activityQueryProvider.notifier).setDateFrom('');
                    ref.read(activityQueryProvider.notifier).setDateTo('');
                  } else if (_selectedTab == AuditTab.users) {
                    ref.read(userHistoryQueryProvider.notifier).setDateFrom('');
                    ref.read(userHistoryQueryProvider.notifier).setDateTo('');
                  } else {
                    ref.read(loginSessionsQueryProvider.notifier).setDateFrom('');
                    ref.read(loginSessionsQueryProvider.notifier).setDateTo('');
                  }
                },
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              ),
            ),
          if (currentAction.isNotEmpty && currentAction != 'All')
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Chip(
                avatar: const Icon(Icons.bolt_rounded, size: 13),
                label: Text(
                  'Action: $currentAction',
                  style: const TextStyle(fontSize: 11),
                ),
                deleteIcon: const Icon(Icons.close, size: 14),
                onDeleted: () {
                  if (_selectedTab == AuditTab.activities) {
                    ref.read(activityQueryProvider.notifier).setAction('');
                  } else if (_selectedTab == AuditTab.users) {
                    ref.read(userHistoryQueryProvider.notifier).setAction('');
                  }
                },
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              ),
            ),
          if (currentRole.isNotEmpty && currentRole != 'All')
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Chip(
                avatar: const Icon(Icons.badge_rounded, size: 13),
                label: Text(
                  'Role: $currentRole',
                  style: const TextStyle(fontSize: 11),
                ),
                deleteIcon: const Icon(Icons.close, size: 14),
                onDeleted: () {
                  ref.read(userHistoryQueryProvider.notifier).setRole('');
                },
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              ),
            ),
          if (currentSearch.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Chip(
                avatar: const Icon(Icons.search, size: 13),
                label: Text(
                  '"$currentSearch"',
                  style: const TextStyle(fontSize: 11),
                ),
                deleteIcon: const Icon(Icons.close, size: 14),
                onDeleted: () {
                  _searchController.clear();
                  _applySearch('');
                },
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              ),
            ),
          if (_fromDate != null ||
              _toDate != null ||
              (currentAction.isNotEmpty && currentAction != 'All') ||
              (currentRole.isNotEmpty && currentRole != 'All'))
            TextButton(
              onPressed: _clearFilters,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                foregroundColor: Colors.redAccent,
              ),
              child: const Text('Reset', style: TextStyle(fontSize: 11)),
            ),
        ],
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobile = MediaQuery.of(context).size.width < 768;
    final isAndroid = Theme.of(context).platform == TargetPlatform.android;
    final isAdmin = widget.userRole == 'admin';

    final actQuery = ref.watch(activityQueryProvider);
    final usrQuery = ref.watch(userHistoryQueryProvider);
    final sesQuery = ref.watch(loginSessionsQueryProvider);

    final currentTotal = _selectedTab == AuditTab.activities
        ? ref.watch(recentActivitiesPageProvider.select((a) => a.valueOrNull?.total))
        : _selectedTab == AuditTab.users
            ? ref.watch(userHistoryPageProvider.select((a) => a.valueOrNull?.total))
            : ref.watch(loginSessionsPageProvider.select((a) => a.valueOrNull?.total));

    final currentSearch = _selectedTab == AuditTab.activities
        ? actQuery.search
        : _selectedTab == AuditTab.users
            ? usrQuery.search
            : sesQuery.search;

    final currentAction = _selectedTab == AuditTab.activities
        ? actQuery.action
        : _selectedTab == AuditTab.users
            ? usrQuery.action
            : '';

    final currentRole = _selectedTab == AuditTab.users ? usrQuery.role : '';

    int activeFilterCount = 0;
    if (_fromDate != null || _toDate != null) activeFilterCount++;
    if (currentAction.isNotEmpty && currentAction != 'All') activeFilterCount++;
    if (currentRole.isNotEmpty && currentRole != 'All') activeFilterCount++;
    if (currentSearch.isNotEmpty) activeFilterCount++;

    final hasActiveFilters = activeFilterCount > 0;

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
        child: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
              _showSearchDialog(context);
            },
          },
          child: Focus(
            focusNode: _shortcutFocusNode,
            autofocus: true,
            child: Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: SafeArea(
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Compact Header & Controls ─────────────────────────────
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: isMobile ? 12 : 20,
                vertical: isMobile ? 8 : 10,
              ),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(
                  bottom: BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Theme.of(context).dividerColor.withValues(alpha: 0.1),
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isMobile) ...[
                    // Mobile Layout: Full-width segmented tab switcher
                    if (isAdmin)
                      Container(
                        width: double.infinity,
                        height: 38,
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.black.withValues(alpha: 0.25)
                              : Colors.grey.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.all(3),
                        child: Row(
                          children: [
                            Expanded(
                              child: _buildTabItem(
                                label: 'Activities',
                                icon: Icons.list_alt_rounded,
                                tab: AuditTab.activities,
                                isMobile: true,
                              ),
                            ),
                            Expanded(
                              child: _buildTabItem(
                                label: 'Users',
                                icon: Icons.account_circle_outlined,
                                tab: AuditTab.users,
                                isMobile: true,
                              ),
                            ),
                            Expanded(
                              child: _buildTabItem(
                                label: 'Sessions',
                                icon: Icons.devices_rounded,
                                tab: AuditTab.sessions,
                                isMobile: true,
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Text(
                        'Activities',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    const SizedBox(height: 6),

                    // Sub-row: Section title or filter chips on left, Filter/Refresh (and Search on non-Android) on right
                    Row(
                      children: [
                        if (hasActiveFilters)
                          Expanded(
                            child: _buildActiveFiltersStrip(context, isDark),
                          )
                        else
                          Expanded(
                            child: Text(
                              '${_selectedTab == AuditTab.activities ? 'Recent Activity Logs' : _selectedTab == AuditTab.users ? 'User Event Logs' : 'Login & Session Logs'}${currentTotal != null ? ' ($currentTotal)' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurface
                                    .withValues(alpha: 0.55),
                              ),
                            ),
                          ),

                        if (!isAndroid) ...[
                          // Search Icon (Android moves this to top AppBar)
                          Tooltip(
                            message: 'Search',
                            child: IconButton(
                              icon: Icon(
                                Icons.search,
                                size: 20,
                                color: isDark ? AppColors.darkTextPrimary : Colors.black87,
                              ),
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.all(6),
                              constraints: const BoxConstraints(),
                              onPressed: () => _showSearchDialog(context),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],

                        // Filter Icon
                        Tooltip(
                          message: 'Filter History',
                          child: IconButton(
                            onPressed: () => _showFilterDialog(context),
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.all(6),
                            constraints: const BoxConstraints(),
                            icon: Badge(
                              isLabelVisible: activeFilterCount > 0,
                              label: Text(activeFilterCount.toString()),
                              child: Icon(
                                Icons.tune_rounded,
                                size: 20,
                                color: activeFilterCount > 0
                                    ? AppColors.primaryGreen
                                    : (isDark ? AppColors.darkTextPrimary : Colors.black87),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),

                        // Refresh Icon
                        Tooltip(
                          message: 'Refresh',
                          child: IconButton(
                            icon: const Icon(Icons.refresh_rounded, size: 20),
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.all(6),
                            constraints: const BoxConstraints(),
                            onPressed: _refreshCurrentTab,
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    // Desktop Layout: Single row with tabs on left and controls on right
                    Row(
                      children: [
                        if (isAdmin)
                          _buildTabSwitcher(isDark, isMobile: false)
                        else
                          Text(
                            'Activities',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        const Spacer(),

                        // Search Icon (same as other screens)
                        Tooltip(
                          message: 'Search (Ctrl+F)',
                          child: IconButton(
                            icon: Icon(
                              Icons.search,
                              size: 22,
                              color: isDark
                                  ? AppColors.darkTextPrimary
                                  : Colors.black87,
                            ),
                            onPressed: () => _showSearchDialog(context),
                          ),
                        ),

                        // Filter Icon (same as other screens)
                        Tooltip(
                          message: 'Filter History',
                          child: IconButton(
                            onPressed: () => _showFilterDialog(context),
                            icon: Badge(
                              isLabelVisible: activeFilterCount > 0,
                              label: Text(activeFilterCount.toString()),
                              child: Icon(
                                Icons.tune_rounded,
                                size: 21,
                                color: activeFilterCount > 0
                                    ? AppColors.primaryGreen
                                    : (isDark
                                        ? AppColors.darkTextPrimary
                                        : Colors.black87),
                              ),
                            ),
                          ),
                        ),

                        // Refresh Icon
                        Tooltip(
                          message: 'Refresh',
                          child: IconButton(
                            icon: const Icon(Icons.refresh_rounded, size: 21),
                            onPressed: _refreshCurrentTab,
                          ),
                        ),
                      ],
                    ),

                    // Active Filter Chips Strip (compact)
                    if (hasActiveFilters) ...[
                      const SizedBox(height: 6),
                      _buildActiveFiltersStrip(context, isDark),
                    ],
                  ],
                ],
              ),
            ),

            // ── Main Content Area ─────────────────────────────────────
            Expanded(
              child: _selectedTab == AuditTab.activities
                  ? _buildRecentActivitiesTab(isDark, isMobile)
                  : _selectedTab == AuditTab.users
                      ? _buildUserHistoryTab(isDark, isMobile)
                      : _buildSessionsTab(isDark, isMobile),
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

  Widget _buildTabItem({
    required String label,
    required IconData icon,
    required AuditTab tab,
    bool isMobile = false,
  }) {
    final isSelected = _selectedTab == tab;
    return GestureDetector(
      onTap: () {
        if (_selectedTab != tab) {
          setState(() {
            _selectedTab = tab;
          });
          ref.read(auditTrailActiveTabProvider.notifier).state = tab.index;
          _clearFilters();
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: EdgeInsets.symmetric(
          horizontal: isMobile ? 10 : 16,
          vertical: isMobile ? 4 : 6,
        ),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryGreen : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: AppColors.primaryGreen.withValues(alpha: 0.3),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: isMobile ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: isMobile ? 15 : 16,
              color: isSelected
                  ? Colors.white
                  : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
            ),
            SizedBox(width: isMobile ? 5 : 8),
            Text(
              label,
              style: TextStyle(
                fontSize: isMobile ? 12.5 : 13,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected
                    ? Colors.white
                    : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════
  // TAB 1: RECENT ACTIVITIES
  // ══════════════════════════════════════════════════════════════════
  Widget _buildGroupedMobileRow({
    required bool isDark,
    required bool isFirst,
    required bool isLast,
    VoidCallback? onTap,
    required Widget child,
  }) {
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.grey.shade200;
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.grey.shade100;
    final cardBg = isDark ? AppColors.darkSurfaceCard : Colors.white;
    final itemRadius = BorderRadius.vertical(
      top: isFirst ? const Radius.circular(12) : Radius.zero,
      bottom: isLast ? const Radius.circular(12) : Radius.zero,
    );

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: itemRadius,
        child: Container(
          decoration: BoxDecoration(
            color: cardBg,
            border: Border(
              left: BorderSide(color: borderColor),
              right: BorderSide(color: borderColor),
              top: isFirst ? BorderSide(color: borderColor) : BorderSide.none,
              bottom: isLast ? BorderSide(color: borderColor) : BorderSide.none,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: child,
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
  }

  Widget _buildAuditSkeletonLoader(bool isMobile, bool isDark) {
    final itemCount = isMobile ? 7 : 6;
    final cardBg = isDark ? AppColors.darkSurfaceCard : Colors.white;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.grey.shade200;

    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 16 : 24,
        vertical: 16,
      ),
      itemCount: itemCount,
      separatorBuilder: (_, _) => SizedBox(height: isMobile ? 0 : 10),
      itemBuilder: (context, index) {
        final isFirst = index == 0;
        final isLast = index == itemCount - 1;

        final rowContent = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AppSkeletonLoader(width: 40, height: 40, borderRadius: 10),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const AppSkeletonLoader(
                        width: 68,
                        height: 18,
                        borderRadius: 6,
                      ),
                      const SizedBox(width: 8),
                      AppSkeletonLoader(
                        width: isMobile ? 84 : 120,
                        height: 12,
                        borderRadius: 4,
                      ),
                      const Spacer(),
                      AppSkeletonLoader(
                        width: isMobile ? 60 : 110,
                        height: 11,
                        borderRadius: 4,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  AppSkeletonLoader(
                    width: index.isEven ? 220 : 170,
                    height: 13,
                    borderRadius: 4,
                  ),
                  const SizedBox(height: 6),
                  const AppSkeletonLoader(
                    width: double.infinity,
                    height: 11,
                    borderRadius: 4,
                  ),
                ],
              ),
            ),
          ],
        );

        if (isMobile) {
          return _buildGroupedMobileRow(
            isDark: isDark,
            isFirst: isFirst,
            isLast: isLast,
            child: rowContent,
          );
        }

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor),
          ),
          child: rowContent,
        );
      },
    );
  }

  Widget _buildRecentActivitiesTab(bool isDark, bool isMobile) {
    final activitiesAsync = ref.watch(recentActivitiesPageProvider);

    return activitiesAsync.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      loading: () => _buildAuditSkeletonLoader(isMobile, isDark),
      error: (err, _) => Center(
        child: AppErrorState.fromError(
          error: err,
          onRetry: () => ref.invalidate(recentActivitiesPageProvider),
        ),
      ),
      data: (data) {
        if (data.activities.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.history_toggle_off_rounded,
                  size: 64,
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.3),
                ),
                const SizedBox(height: 16),
                Text(
                  'No matching activity logs found',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Try adjusting your search, action, or date filters.',
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5),
                  ),
                ),
              ],
            ),
          );
        }

        return Column(
          children: [
            Expanded(
              child: ListView.separated(
                padding: EdgeInsets.symmetric(
                  horizontal: isMobile ? 16 : 24,
                  vertical: 16,
                ),
                itemCount: data.activities.length,
                separatorBuilder: (_, _) =>
                    SizedBox(height: isMobile ? 0 : 10),
                itemBuilder: (context, index) {
                  final item = data.activities[index];
                  final actionColor = _getActionColor(item.action);
                  final actionIcon = _getActionIcon(item.action);
                  final formatted = _formatHumanReadableActivity(item);
                  final isFirst = index == 0;
                  final isLast = index == data.activities.length - 1;

                  void openDetails() {
                    ViewActivityModal.show(
                      context: context,
                      title: formatted['headline'] ??
                          '${item.entityType.toUpperCase()} - ${item.action}',
                      description: formatted['description'] ?? item.description,
                      date: pht.formatDateTime12H(item.createdAt),
                      performedBy: formatted['actor'],
                      action: item.action,
                      actionColor: actionColor,
                      icon: actionIcon,
                      entityType: item.entityType,
                      entityId: item.entityId?.toString(),
                      rawLog: item.description,
                    );
                  }

                  final rowContent = Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Action icon avatar
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: actionColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(actionIcon, color: actionColor, size: 20),
                      ),
                      const SizedBox(width: 14),
                      // Content
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (isMobile)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        // Action Badge
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: actionColor.withValues(
                                              alpha: 0.12,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            item.action.toUpperCase(),
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: actionColor,
                                            ),
                                          ),
                                        ),
                                        // Entity Type Badge
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? Colors.white.withValues(
                                                    alpha: 0.08,
                                                  )
                                                : Colors.grey.withValues(
                                                    alpha: 0.15,
                                                  ),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            item.entityType
                                                .replaceAll('_', ' ')
                                                .toUpperCase(),
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurface
                                                  .withValues(alpha: 0.7),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    pht.formatDateTime12H(item.createdAt),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.5),
                                    ),
                                  ),
                                ],
                              )
                            else
                              SizedBox(
                                width: double.infinity,
                                child: Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        // Action Badge
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: actionColor.withValues(
                                              alpha: 0.12,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            item.action.toUpperCase(),
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: actionColor,
                                            ),
                                          ),
                                        ),
                                        // Entity Type Badge
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? Colors.white.withValues(
                                                    alpha: 0.08,
                                                  )
                                                : Colors.grey.withValues(
                                                    alpha: 0.15,
                                                  ),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            item.entityType
                                                .replaceAll('_', ' ')
                                                .toUpperCase(),
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurface
                                                  .withValues(alpha: 0.7),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    // Timestamp
                                    Text(
                                      pht.formatDateTime12H(item.createdAt),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurface
                                            .withValues(alpha: 0.5),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            SizedBox(height: isMobile ? 6 : 8),
                            // Plain English Narrative Headline
                            Text(
                              formatted['headline'] ?? item.description,
                              maxLines: isMobile ? 3 : null,
                              overflow: isMobile
                                  ? TextOverflow.ellipsis
                                  : null,
                              style: TextStyle(
                                fontSize: isMobile ? 13 : 13.5,
                                fontWeight: isMobile
                                    ? FontWeight.w500
                                    : FontWeight.w600,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 4),
                            // Plain English Summary Subtitle
                            Row(
                              children: [
                                Icon(
                                  Icons.person_outline_rounded,
                                  size: 13,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface
                                      .withValues(alpha: 0.5),
                                ),
                                const SizedBox(width: 4),
                                if (isMobile)
                                  Expanded(
                                    child: Text(
                                      formatted['actor'] ?? 'System',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurface
                                            .withValues(alpha: 0.6),
                                      ),
                                    ),
                                  )
                                else ...[
                                  Text(
                                    'By: ${formatted['actor']}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.6),
                                    ),
                                  ),
                                  if (formatted['target']!.isNotEmpty) ...[
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '• Target: ${formatted['target']}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: isDark
                                              ? AppColors.primaryGreen
                                                  .withValues(alpha: 0.9)
                                              : AppColors.primaryGreen,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  );

                  if (isMobile) {
                    return _buildGroupedMobileRow(
                      isDark: isDark,
                      isFirst: isFirst,
                      isLast: isLast,
                      onTap: openDetails,
                      child: rowContent,
                    );
                  }

                  return Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: openDetails,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.darkSurfaceCard
                              : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : Theme.of(context)
                                    .dividerColor
                                    .withValues(alpha: 0.12),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.02),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: rowContent,
                      ),
                    ),
                  );
                },
              ),
            ),
            // Pagination Footer
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isMobile ? 12 : 20,
                vertical: isMobile ? 8 : 12,
              ),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(
                  top: BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Theme.of(context).dividerColor.withValues(alpha: 0.1),
                  ),
                ),
              ),
              child: isMobile
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (data.totalPages > 1)
                          AppPagination(
                            currentPage: data.page,
                            totalPages: data.totalPages,
                            onPageChanged: (newPage) {
                              ref
                                  .read(activityQueryProvider.notifier)
                                  .setPage(newPage);
                            },
                          ),
                        const SizedBox(height: 4),
                        Text(
                          'Total: ${data.total} activities',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.6),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Total: ${data.total} activities',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.6),
                          ),
                        ),
                        if (data.totalPages > 1)
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: AppPagination(
                                currentPage: data.page,
                                totalPages: data.totalPages,
                                onPageChanged: (newPage) {
                                  ref
                                      .read(activityQueryProvider.notifier)
                                      .setPage(newPage);
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }

  // ══════════════════════════════════════════════════════════════════
  // TAB 2: USER HISTORY
  // ══════════════════════════════════════════════════════════════════
  Widget _buildUserHistoryTab(bool isDark, bool isMobile) {
    final historyAsync = ref.watch(userHistoryPageProvider);

    return historyAsync.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      loading: () => _buildAuditSkeletonLoader(isMobile, isDark),
      error: (err, _) => Center(
        child: AppErrorState.fromError(
          error: err,
          onRetry: () => ref.invalidate(userHistoryPageProvider),
        ),
      ),
      data: (data) {
        if (data.history.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.person_search_rounded,
                  size: 64,
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.3),
                ),
                const SizedBox(height: 16),
                Text(
                  'No matching user history records',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Try adjusting your search, action, or date filters.',
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5),
                  ),
                ),
              ],
            ),
          );
        }

        return Column(
          children: [
            Expanded(
              child: ListView.separated(
                padding: EdgeInsets.symmetric(
                  horizontal: isMobile ? 16 : 24,
                  vertical: 16,
                ),
                itemCount: data.history.length,
                separatorBuilder: (_, _) =>
                    SizedBox(height: isMobile ? 0 : 10),
                itemBuilder: (context, index) {
                  final item = data.history[index];
                  final actionColor = _getActionColor(item.action);
                  final actionIcon = _getActionIcon(item.action);
                  final isFirst = index == 0;
                  final isLast = index == data.history.length - 1;

                  void openDetails() {
                    ViewActivityModal.show(
                      context: context,
                      title: _getBasicActionTitle(item.action),
                      description:
                          'User @${item.username} (${item.fullName.isNotEmpty ? item.fullName : 'No Name'}) with role "${item.role}" was ${item.action}.',
                      date: pht.formatDateTime12H(item.createdAt),
                      performedBy: item.performedByName ??
                          item.performedByUsername ??
                          'System',
                      action: item.action,
                      actionColor: actionColor,
                      icon: actionIcon,
                      entityType: 'user',
                      entityId: item.id.toString(),
                      rawLog:
                          'User @${item.username} (${item.fullName}) role: ${item.role} action: ${item.action}',
                    );
                  }

                  final rowContent = Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Action Avatar
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: actionColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(actionIcon, color: actionColor, size: 20),
                      ),
                      const SizedBox(width: 14),
                      // Content
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (isMobile)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        // Action Badge
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: actionColor.withValues(
                                              alpha: 0.12,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            item.action.toUpperCase(),
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: actionColor,
                                            ),
                                          ),
                                        ),
                                        // Role Badge
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? Colors.white.withValues(
                                                    alpha: 0.08,
                                                  )
                                                : Colors.grey.withValues(
                                                    alpha: 0.15,
                                                  ),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            item.role.toUpperCase(),
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurface
                                                  .withValues(alpha: 0.7),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    pht.formatDateTime12H(item.createdAt),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.5),
                                    ),
                                  ),
                                ],
                              )
                            else
                              SizedBox(
                                width: double.infinity,
                                child: Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        // Action Badge
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: actionColor.withValues(
                                              alpha: 0.12,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            item.action.toUpperCase(),
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: actionColor,
                                            ),
                                          ),
                                        ),
                                        // Role Badge
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? Colors.white.withValues(
                                                    alpha: 0.08,
                                                  )
                                                : Colors.grey.withValues(
                                                    alpha: 0.15,
                                                  ),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            item.role.toUpperCase(),
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurface
                                                  .withValues(alpha: 0.7),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    // Timestamp
                                    Text(
                                      pht.formatDateTime12H(item.createdAt),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurface
                                            .withValues(alpha: 0.5),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            SizedBox(height: isMobile ? 6 : 8),
                            // Action Title in basic words
                            Text(
                              _getBasicActionTitle(item.action),
                              style: TextStyle(
                                fontSize: isMobile ? 13 : 14,
                                fontWeight: isMobile
                                    ? FontWeight.w600
                                    : FontWeight.bold,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 3),
                            // Target user info (sub-description)
                            Text(
                              item.fullName.isNotEmpty
                                  ? '${item.fullName} (@${item.username})'
                                  : '@${item.username}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurface
                                    .withValues(alpha: 0.8),
                              ),
                            ),
                            const SizedBox(height: 5),
                            // Action by (sub-sub-description)
                            Row(
                              children: [
                                Icon(
                                  Icons.person_outline_rounded,
                                  size: 13,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface
                                      .withValues(alpha: 0.5),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    isMobile
                                        ? (item.performedByName ??
                                            item.performedByUsername ??
                                            'System')
                                        : 'Action by: ${item.performedByName ?? item.performedByUsername ?? 'System'}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.6),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  );

                  if (isMobile) {
                    return _buildGroupedMobileRow(
                      isDark: isDark,
                      isFirst: isFirst,
                      isLast: isLast,
                      onTap: openDetails,
                      child: rowContent,
                    );
                  }

                  return Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: openDetails,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.darkSurfaceCard
                              : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : Theme.of(context)
                                    .dividerColor
                                    .withValues(alpha: 0.12),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.02),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: rowContent,
                      ),
                    ),
                  );
                },
              ),
            ),
            // Pagination Footer
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isMobile ? 12 : 20,
                vertical: isMobile ? 8 : 12,
              ),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(
                  top: BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Theme.of(context).dividerColor.withValues(alpha: 0.1),
                  ),
                ),
              ),
              child: isMobile
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (data.totalPages > 1)
                          AppPagination(
                            currentPage: data.page,
                            totalPages: data.totalPages,
                            onPageChanged: (newPage) {
                              ref
                                  .read(userHistoryQueryProvider.notifier)
                                  .setPage(newPage);
                            },
                          ),
                        const SizedBox(height: 4),
                        Text(
                          'Total: ${data.total} entries',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.6),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Total: ${data.total} entries',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.6),
                          ),
                        ),
                        if (data.totalPages > 1)
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: AppPagination(
                                currentPage: data.page,
                                totalPages: data.totalPages,
                                onPageChanged: (newPage) {
                                  ref
                                      .read(userHistoryQueryProvider.notifier)
                                      .setPage(newPage);
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }

  // ══════════════════════════════════════════════════════════════════
  // TAB 3: SESSIONS (LOGIN / LOGOUT LOGS)
  // ══════════════════════════════════════════════════════════════════
  Widget _buildSessionsTab(bool isDark, bool isMobile) {
    final sessionsAsync = ref.watch(loginSessionsPageProvider);

    return sessionsAsync.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      loading: () => _buildAuditSkeletonLoader(isMobile, isDark),
      error: (err, _) => Center(
        child: AppErrorState.fromError(
          error: err,
          onRetry: () => ref.invalidate(loginSessionsPageProvider),
        ),
      ),
      data: (data) {
        if (data.logs.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.devices_other_rounded,
                  size: 64,
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.3),
                ),
                const SizedBox(height: 16),
                Text(
                  'No matching session logs found',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Try adjusting your search or date range filters.',
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5),
                  ),
                ),
              ],
            ),
          );
        }

        return Column(
          children: [
            Expanded(
              child: ListView.separated(
                padding: EdgeInsets.symmetric(
                  horizontal: isMobile ? 16 : 24,
                  vertical: 16,
                ),
                itemCount: data.logs.length,
                separatorBuilder: (_, _) =>
                    SizedBox(height: isMobile ? 0 : 10),
                itemBuilder: (context, index) {
                  final log = data.logs[index];
                  final isActive = log.isActive;
                  final isFirst = index == 0;
                  final isLast = index == data.logs.length - 1;
                  final rawPlatform = log.platform.trim();
                  final platformLower = (rawPlatform.isEmpty ||
                          rawPlatform.toLowerCase() == 'unknown')
                      ? 'windows'
                      : rawPlatform.toLowerCase();
                  final String platformDisplay = platformLower.toUpperCase();
                  final IconData platformIcon = platformLower.contains('android')
                      ? Icons.android_rounded
                      : platformLower.contains('ios') ||
                              platformLower.contains('iphone')
                          ? Icons.phone_iphone_rounded
                          : platformLower.contains('win')
                              ? Icons.laptop_windows_rounded
                              : platformLower.contains('mac')
                                  ? Icons.laptop_mac_rounded
                                  : platformLower.contains('web')
                                      ? Icons.web_rounded
                                      : Icons.laptop_windows_rounded;

                  Future<void> openDetails() async {
                    String? ipLoc = IpLocationHelper.getFastLocation(log.ipAddress);
                    if (ipLoc == null &&
                        log.ipAddress != null &&
                        log.ipAddress!.isNotEmpty) {
                      ipLoc = await IpLocationHelper.resolveLocation(log.ipAddress);
                    }
                    if (!context.mounted) return;
                    final ipDesc = log.ipAddress != null
                        ? (ipLoc != null ? '${log.ipAddress} ($ipLoc)' : log.ipAddress!)
                        : 'Unknown IP';
                    ViewActivityModal.show(
                      context: context,
                      title: isActive ? 'Logged In Session' : 'Logged Out Session',
                      description:
                          'User @${log.username} (${log.fullName.isNotEmpty ? log.fullName : 'No Name'}) logged in via $platformDisplay ($ipDesc).\n\n'
                          'Time In: ${pht.formatDateTime12H(log.loginAt)}\n'
                          '${log.logoutAt != null ? 'Time Out: ${pht.formatDateTime12H(log.logoutAt!)}' : 'Status: Logged In'}',
                      date: pht.formatDateTime12H(log.loginAt),
                      performedBy:
                          log.fullName.isNotEmpty ? log.fullName : log.username,
                      action: isActive ? 'LOGGED IN' : 'LOGGED OUT',
                      actionColor:
                          isActive ? const Color(0xFF10B981) : Colors.grey,
                      icon: platformIcon,
                    );
                  }

                  final statusBadge = Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: (isActive
                              ? const Color(0xFF10B981)
                              : Colors.grey)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isActive) ...[
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: Color(0xFF10B981),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          isActive ? 'LOGGED IN' : 'LOGGED OUT',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: isActive
                                ? const Color(0xFF10B981)
                                : Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  );

                  final roleBadge = Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.grey.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      log.role.toUpperCase(),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.7),
                      ),
                    ),
                  );

                  final rowContent = Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Platform Avatar
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: (isActive
                                  ? const Color(0xFF10B981)
                                  : Colors.grey)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          platformIcon,
                          color: isActive
                              ? const Color(0xFF10B981)
                              : Colors.grey.shade600,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 14),
                      // Content
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (isMobile)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [statusBadge, roleBadge],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    pht.formatDateTime12H(log.loginAt),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.5),
                                    ),
                                  ),
                                ],
                              )
                            else
                              SizedBox(
                                width: double.infinity,
                                child: Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [statusBadge, roleBadge],
                                    ),
                                    // Time In Timestamp
                                    Text(
                                      'Time In: ${pht.formatDateTime12H(log.loginAt)}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurface
                                            .withValues(alpha: 0.5),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            SizedBox(height: isMobile ? 6 : 8),
                            // User name & username
                            Text(
                              log.fullName.isNotEmpty
                                  ? '${log.fullName} (@${log.username})'
                                  : '@${log.username}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: isMobile ? 13 : 14,
                                fontWeight: isMobile
                                    ? FontWeight.w600
                                    : FontWeight.bold,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 6),
                            // Platform & IP & Logout info
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 12,
                              runSpacing: 6,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      platformIcon,
                                      size: 13,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.5),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      platformDisplay,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurface
                                            .withValues(alpha: 0.6),
                                      ),
                                    ),
                                  ],
                                ),
                                if (log.ipAddress != null &&
                                    log.ipAddress!.isNotEmpty) ...[
                                  ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 320),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.lan_outlined,
                                          size: 13,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface
                                              .withValues(alpha: 0.5),
                                        ),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Tooltip(
                                            message: log.ipAddress!,
                                            child: Text(
                                              log.ipAddress!,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontFamily: 'monospace',
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onSurface
                                                    .withValues(alpha: 0.6),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  FutureBuilder<String>(
                                    future: IpLocationHelper.resolveLocation(
                                      log.ipAddress!,
                                    ),
                                    initialData:
                                        IpLocationHelper.getFastLocation(
                                      log.ipAddress!,
                                    ),
                                    builder: (context, snapshot) {
                                      final loc = snapshot.data;
                                      if (loc == null || loc.isEmpty) {
                                        return const SizedBox.shrink();
                                      }
                                      return ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 240,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.location_on_outlined,
                                              size: 12,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurface
                                                  .withValues(alpha: 0.5),
                                            ),
                                            const SizedBox(width: 3),
                                            Flexible(
                                              child: Tooltip(
                                                message: loc,
                                                child: Text(
                                                  loc,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .onSurface
                                                        .withValues(
                                                          alpha: 0.65,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                ],
                                if (log.logoutAt != null)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.logout_rounded,
                                        size: 13,
                                        color: Colors.grey.shade500,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        'Time Out: ${pht.formatDateTime12H(log.logoutAt!)}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface
                                              .withValues(alpha: 0.55),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  );

                  if (isMobile) {
                    return _buildGroupedMobileRow(
                      isDark: isDark,
                      isFirst: isFirst,
                      isLast: isLast,
                      onTap: openDetails,
                      child: rowContent,
                    );
                  }

                  return Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: openDetails,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.darkSurfaceCard
                              : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : Theme.of(context)
                                    .dividerColor
                                    .withValues(alpha: 0.12),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.02),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: rowContent,
                      ),
                    ),
                  );
                },
              ),
            ),
            // Pagination Footer
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isMobile ? 12 : 20,
                vertical: isMobile ? 8 : 12,
              ),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(
                  top: BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Theme.of(context).dividerColor.withValues(alpha: 0.1),
                  ),
                ),
              ),
              child: isMobile
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (data.totalPages > 1)
                          AppPagination(
                            currentPage: data.page,
                            totalPages: data.totalPages,
                            onPageChanged: (newPage) {
                              ref
                                  .read(loginSessionsQueryProvider.notifier)
                                  .setPage(newPage);
                            },
                          ),
                        const SizedBox(height: 4),
                        Text(
                          'Total: ${data.total} sessions',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.6),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Total: ${data.total} sessions',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.6),
                          ),
                        ),
                        if (data.totalPages > 1)
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: AppPagination(
                                currentPage: data.page,
                                totalPages: data.totalPages,
                                onPageChanged: (newPage) {
                                  ref
                                      .read(loginSessionsQueryProvider.notifier)
                                      .setPage(newPage);
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}
