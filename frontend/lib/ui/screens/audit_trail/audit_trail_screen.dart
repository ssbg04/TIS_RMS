import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/activity_formatter.dart';
import '../../../core/utils/date_utils.dart' as pht;
import '../../providers/navigation_provider.dart';
import '../../providers/dashboard_provider.dart';
import '../../providers/activity_provider.dart';
import '../../providers/login_sessions_provider.dart';
import '../../../core/utils/ip_location_helper.dart';
import '../../shared/modals/view_activity_modal.dart';
import '../../shared/widgets/app_pagination.dart';
import '../../shared/widgets/app_error_state.dart';
import '../../shared/widgets/app_skeleton_loader.dart';
import '../../shared/widgets/adaptive_side_sheet.dart';
import '../../shared/inputs/app_search_bar.dart';
import '../../shared/inputs/date_range_fields.dart';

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
              color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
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
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: AppColors.primaryGreen.withValues(
                                alpha: isDark ? 0.20 : 0.12,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              Icons.tune_rounded,
                              size: 17,
                              color: isDark
                                  ? AppColors.primaryGreenLight
                                  : AppColors.primaryGreen,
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
                      height: 0.5,
                      thickness: 0.5,
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.10)
                          : Colors.black.withValues(alpha: 0.07),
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
                            DateRangeFields(
                              fromDate: tempFrom,
                              toDate: tempTo,
                              lastDate: DateTime.now().add(const Duration(days: 1)),
                              onFromDateChanged: (date) =>
                                  setDialogState(() => tempFrom = date),
                              onToDateChanged: (date) =>
                                  setDialogState(() => tempTo = date),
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
                              Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF2C2C2E)
                                      : const Color(0xFFE5E5EA),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : Colors.black.withValues(alpha: 0.04),
                                    width: 0.5,
                                  ),
                                ),
                                child: Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: (isActivities
                                          ? ['All', 'Add', 'Update', 'Archive', 'Delete']
                                          : ['All', 'Add', 'Update', 'Deactivate', 'Activate', 'Delete'])
                                      .map((act) {
                                    final isSel = (act == 'All' && (tempAction.isEmpty || tempAction == 'All')) ||
                                        tempAction.toLowerCase() == act.toLowerCase();
                                    return _buildAppleFilterPill(
                                      label: act,
                                      isSelected: isSel,
                                      isDark: isDark,
                                      onTap: () {
                                        setDialogState(() {
                                          tempAction = (act == 'All' || isSel) ? '' : act;
                                        });
                                      },
                                    );
                                  }).toList(),
                                ),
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
                              Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF2C2C2E)
                                      : const Color(0xFFE5E5EA),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : Colors.black.withValues(alpha: 0.04),
                                    width: 0.5,
                                  ),
                                ),
                                child: Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: ['All', 'Admin', 'Teacher', 'Staff'].map((role) {
                                    final isSel = (role == 'All' && (tempRole.isEmpty || tempRole == 'All')) ||
                                        tempRole.toLowerCase() == role.toLowerCase();
                                    return _buildAppleFilterPill(
                                      label: role,
                                      isSelected: isSel,
                                      isDark: isDark,
                                      onTap: () {
                                        setDialogState(() {
                                          tempRole = (role == 'All' || isSel) ? '' : role;
                                        });
                                      },
                                    );
                                  }).toList(),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),

                    // Footer Buttons
                    Divider(
                      height: 0.5,
                      thickness: 0.5,
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.10)
                          : Colors.black.withValues(alpha: 0.07),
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
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
                  color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.12)
                        : Colors.black.withValues(alpha: 0.08),
                    width: 0.5,
                  ),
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

  Widget _buildAppleFilterPill({
    required String label,
    required bool isSelected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: isSelected
                ? (isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen)
                : (isDark ? const Color(0xFFAEAEB2) : const Color(0xFF636366)),
          ),
        ),
      ),
    );
  }

  Widget _buildTabSwitcher(bool isDark, {bool isMobile = false}) {
    return Container(
      height: isMobile ? 34 : 36,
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

  Widget _buildActiveFilterChipPill({
    required bool isDark,
    required IconData icon,
    required String label,
    required VoidCallback onDeleted,
  }) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2C2C2E) : const Color(0xFFF2F2F7),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.08),
          width: 0.5,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: onSurface.withValues(alpha: 0.7)),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: onSurface,
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: onDeleted,
            borderRadius: BorderRadius.circular(10),
            child: Icon(
              Icons.close_rounded,
              size: 13.5,
              color: onSurface.withValues(alpha: 0.6),
            ),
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
            _buildActiveFilterChipPill(
              isDark: isDark,
              icon: Icons.calendar_today_rounded,
              label: _fromDate != null && _toDate != null
                  ? '${_fromDate!.month}/${_fromDate!.day} - ${_toDate!.month}/${_toDate!.day}'
                  : _fromDate != null
                      ? 'From ${_fromDate!.month}/${_fromDate!.day}'
                      : 'To ${_toDate!.month}/${_toDate!.day}',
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
            ),
          if (currentAction.isNotEmpty && currentAction != 'All')
            _buildActiveFilterChipPill(
              isDark: isDark,
              icon: Icons.bolt_rounded,
              label: 'Action: $currentAction',
              onDeleted: () {
                if (_selectedTab == AuditTab.activities) {
                  ref.read(activityQueryProvider.notifier).setAction('');
                } else if (_selectedTab == AuditTab.users) {
                  ref.read(userHistoryQueryProvider.notifier).setAction('');
                }
              },
            ),
          if (currentRole.isNotEmpty && currentRole != 'All')
            _buildActiveFilterChipPill(
              isDark: isDark,
              icon: Icons.badge_rounded,
              label: 'Role: $currentRole',
              onDeleted: () {
                ref.read(userHistoryQueryProvider.notifier).setRole('');
              },
            ),
          if (currentSearch.isNotEmpty)
            _buildActiveFilterChipPill(
              isDark: isDark,
              icon: Icons.search,
              label: '"$currentSearch"',
              onDeleted: () {
                _searchController.clear();
                _applySearch('');
              },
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
              margin: EdgeInsets.fromLTRB(
                isMobile ? 16 : 24,
                isMobile ? 12 : 16,
                isMobile ? 16 : 24,
                0,
              ),
              padding: EdgeInsets.symmetric(
                horizontal: isMobile ? 12 : 14,
                vertical: isMobile ? 10 : 10,
              ),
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
                              ? const Color(0xFF2C2C2E)
                              : const Color(0xFFE5E5EA),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : Colors.black.withValues(alpha: 0.04),
                            width: 0.5,
                          ),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSelected = _selectedTab == tab;
    final activeColor =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;
    final inactiveColor =
        isDark ? const Color(0xFFAEAEB2) : const Color(0xFF636366);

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
          horizontal: isMobile ? 10 : 14,
          vertical: isMobile ? 4 : 5,
        ),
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
          mainAxisSize: isMobile ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: isMobile ? 15 : 16,
              color: isSelected ? activeColor : inactiveColor,
            ),
            SizedBox(width: isMobile ? 5 : 7),
            Text(
              label,
              style: TextStyle(
                fontSize: isMobile ? 12.5 : 13,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? activeColor : inactiveColor,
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
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.08);
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.07);
    final cardBg = isDark ? const Color(0xFF1C1C1E) : Colors.white;
    final itemRadius = BorderRadius.vertical(
      top: isFirst ? const Radius.circular(14) : Radius.zero,
      bottom: isLast ? const Radius.circular(14) : Radius.zero,
    );

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: itemRadius,
        child: Container(
          decoration: BoxDecoration(
            color: cardBg,
            border: Border(
              left: BorderSide(color: borderColor, width: 0.5),
              right: BorderSide(color: borderColor, width: 0.5),
              top: isFirst
                  ? BorderSide(color: borderColor, width: 0.5)
                  : BorderSide.none,
              bottom: isLast
                  ? BorderSide(color: borderColor, width: 0.5)
                  : BorderSide.none,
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
                  height: 0.5,
                  thickness: 0.5,
                  indent: 60,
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
    final cardBg = isDark ? const Color(0xFF1C1C1E) : Colors.white;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.08);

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
            const AppSkeletonLoader(width: 32, height: 32, borderRadius: 8),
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
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor, width: 0.5),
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
                  final formatted = ActivityFormatter.format(item);
                  final isFirst = index == 0;
                  final isLast = index == data.activities.length - 1;
                  final onSurface = Theme.of(context).colorScheme.onSurface;

                  void openDetails() {
                    ViewActivityModal.show(
                      context: context,
                      title: formatted.title,
                      description: formatted.details,
                      date: formatted.timestamp12H,
                      performedBy: formatted.actor,
                      action: item.action,
                      actionColor: formatted.color,
                      icon: formatted.icon,
                      entityType: item.entityType,
                      entityId: item.entityId?.toString(),
                      rawLog: item.description,
                    );
                  }

                  final rowContent = Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Action icon badge
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: formatted.color.withValues(
                            alpha: isDark ? 0.20 : 0.12,
                          ),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: formatted.color.withValues(alpha: 0.22),
                            width: 0.5,
                          ),
                        ),
                        child: Icon(
                          formatted.icon,
                          color: formatted.color,
                          size: 17,
                        ),
                      ),
                      const SizedBox(width: 14),
                      // Content
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Line 1: Short bold title + compact entity/bulk pills
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  formatted.title,
                                  style: TextStyle(
                                    fontSize: isMobile ? 13.5 : 14,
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
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : Colors.grey.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    formatted.entityLabel,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: onSurface.withValues(alpha: 0.72),
                                    ),
                                  ),
                                ),
                                if (formatted.isBulk)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: formatted.color.withValues(
                                        alpha: isDark ? 0.2 : 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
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
                                    : onSurface.withValues(alpha: 0.78),
                              ),
                            ),
                            const SizedBox(height: 8),
                            // Footer line: Actor + 12H formatted timestamp
                            Row(
                              children: [
                                Icon(
                                  Icons.person_outline_rounded,
                                  size: 13,
                                  color: onSurface.withValues(alpha: 0.5),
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
                                      color: onSurface.withValues(alpha: 0.6),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  formatted.timestamp12H,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: onSurface.withValues(alpha: 0.52),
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
                      borderRadius: BorderRadius.circular(14),
                      onTap: openDetails,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1C1C1E)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.12)
                                : Colors.black.withValues(alpha: 0.08),
                            width: 0.5,
                          ),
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
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: actionColor.withValues(
                            alpha: isDark ? 0.20 : 0.12,
                          ),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: actionColor.withValues(alpha: 0.22),
                            width: 0.5,
                          ),
                        ),
                        child: Icon(actionIcon, color: actionColor, size: 17),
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
                      borderRadius: BorderRadius.circular(14),
                      onTap: openDetails,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1C1C1E)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.12)
                                : Colors.black.withValues(alpha: 0.08),
                            width: 0.5,
                          ),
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
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: (isActive
                                  ? const Color(0xFF10B981)
                                  : Colors.grey)
                              .withValues(alpha: isDark ? 0.20 : 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: (isActive
                                    ? const Color(0xFF10B981)
                                    : Colors.grey)
                                .withValues(alpha: 0.22),
                            width: 0.5,
                          ),
                        ),
                        child: Icon(
                          platformIcon,
                          color: isActive
                              ? const Color(0xFF10B981)
                              : Colors.grey.shade600,
                          size: 17,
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
                      borderRadius: BorderRadius.circular(14),
                      onTap: openDetails,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1C1C1E)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.12)
                                : Colors.black.withValues(alpha: 0.08),
                            width: 0.5,
                          ),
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
