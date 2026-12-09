import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_colors.dart';
import '../screens/dashboard/dashboard_screen.dart';
import '../screens/settings/settings_screen.dart';
import '../screens/students/students_screen.dart';
import '../screens/documents/documents_screen.dart';
import '../screens/archives/archives_screen.dart';
import '../screens/reports/reports_screen.dart';
import '../screens/users/users_screen.dart';
import '../screens/settings/teacher_management_screen.dart';
import '../screens/audit_trail/audit_trail_screen.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart'; // Import Riverpod
import '../providers/dashboard_provider.dart';
import '../providers/student_provider.dart' hide academicYearsProvider;
import '../providers/document_provider.dart';
import '../providers/archives_provider.dart';
import '../providers/reports_provider.dart';
import '../providers/users_provider.dart';
import '../providers/activity_provider.dart';
import '../providers/login_sessions_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/setup_provider.dart';
import '../providers/system_settings_provider.dart';
import '../shared/dialogs/logout_dialog.dart';
import '../shared/widgets/abstract_background.dart';
import '../shared/widgets/app_logo.dart';
import '../providers/navigation_provider.dart';
import '../providers/connected_users_provider.dart';
import '../screens/capstone_members/capstone_members_screen.dart';
import '../shared/dialogs/disconnected_dialog.dart';
import '../shared/inputs/app_search_bar.dart';
import '../shared/menus/profile_dropdown_menu.dart';
import '../shared/widgets/notification_icon_button.dart';
import '../screens/students/widgets/student_bulk_actions.dart';
import '../screens/documents/widgets/print_queue_modal.dart';
import '../screens/documents/widgets/upload_ocr_modal.dart';
import '../shared/widgets/server_connection_pill.dart';
import '../shared/widgets/app_guided_tour.dart';
import '../../core/services/biometric_auth_service.dart';

// Dummy screen for placeholders
class PlaceholderScreen extends StatelessWidget {
  final String title;
  const PlaceholderScreen(this.title, {super.key});
  @override
  Widget build(BuildContext context) =>
      Center(child: Text(title, style: const TextStyle(fontSize: 24)));
}

class AndroidBottomNavLayout extends ConsumerStatefulWidget {
  final String userRole;

  const AndroidBottomNavLayout({super.key, required this.userRole});

  @override
  ConsumerState<AndroidBottomNavLayout> createState() =>
      _AndroidBottomNavLayoutState();
}

class _AndroidBottomNavLayoutState extends ConsumerState<AndroidBottomNavLayout>
    with TickerProviderStateMixin {
  final Set<int> _visitedIndices = {};
  Timer? _holdTimer;
  Timer? _drawerCloseTimer;
  bool _isDragging = false;
  bool _isExitDialogOpen = false;
  late final AnimationController _drawerController;
  late final AnimationController _pageTransitionController;
  late final CurvedAnimation _pageFadeCurve;
  late final CurvedAnimation _pageSlideCurve;
  late final Animation<Offset> _pageSlideAnimation;

  List<Map<String, dynamic>> _tabs = [];
  List<Map<String, dynamic>> _allowedPrimary = [];
  List<Map<String, dynamic>> _allowedSecondary = [];
  final Map<String, GlobalKey> _tourNavKeys = {};

  GlobalKey _navKeyFor(String label) =>
      _tourNavKeys.putIfAbsent(label, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    _drawerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _pageTransitionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      value: 1.0,
    );
    _pageFadeCurve = CurvedAnimation(
      parent: _pageTransitionController,
      curve: const Interval(0.0, 0.80, curve: Curves.easeOut),
    );
    _pageSlideCurve = CurvedAnimation(
      parent: _pageTransitionController,
      curve: Curves.easeOutCubic,
    );
    _pageSlideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.015),
      end: Offset.zero,
    ).animate(_pageSlideCurve);
    _initTabs();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      ref.read(heartbeatServiceProvider).onConnectionLost = () {
        if (mounted) {
          DisconnectedDialog.show(
            context,
            onReconnected: () {
              final label = ref.read(activeTabProvider);
              _reloadTabContent(label);
            },
          );
        }
      };

      final pendingBioUser = ref.read(pendingBiometricPromptUsernameProvider);
      if (pendingBioUser != null) {
        ref.read(pendingBiometricPromptUsernameProvider.notifier).state = null;
        await Future.delayed(const Duration(milliseconds: 350));
        if (!mounted) return;
        await BiometricAuthService.promptEnableIfEligible(
          context,
          ref,
          pendingBioUser,
        );
        if (!mounted) return;
        await Future.delayed(const Duration(milliseconds: 300));
      } else {
        await Future.delayed(const Duration(milliseconds: 700));
      }

      if (!mounted) return;
      final user = ref.read(authProvider).valueOrNull;
      if (user != null &&
          await GuidedTourService.shouldAutoStart(user.id) &&
          mounted) {
        _startGuidedTour(markUserId: user.id);
      }
    });
  }

  void _showStudentSearchDialog(
    BuildContext context,
    WidgetRef ref, {
    bool navigateToStudents = false,
  }) {
    final currentSearch = ref.read(studentQueryProvider).search;
    final searchController = TextEditingController(text: currentSearch);
    final searchFocusNode = FocusNode();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      searchFocusNode.requestFocus();
    });

    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, kToolbarHeight + 24, 16, 0),
            child: Material(
              color: isDark ? AppColors.darkSurfaceCard : Colors.white,
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              child: AppSearchBar(
                controller: searchController,
                focusNode: searchFocusNode,
                collapsible: false,
                hint: 'Search by LRN or name...',
                maxWidth: 600,
                onSubmitted: (value) {
                  Navigator.of(ctx).pop();
                  final queryText = value.trim();
                  if (navigateToStudents) {
                    ref.read(studentViewTabProvider.notifier).state = StudentViewTab.all;
                    ref.read(studentAllSearchProvider.notifier).state = queryText;
                    ref.read(studentQueryProvider.notifier).setFilters(
                      status: '',
                      schoolYear: '',
                      gradeLevel: '',
                      section: '',
                    );
                    ref.read(studentQueryProvider.notifier).setSearch(queryText);
                    ref.invalidate(studentPageProvider);
                    ref.read(activeTabProvider.notifier).setTab('Students');
                  } else {
                    final currentTab = ref.read(studentViewTabProvider);
                    if (currentTab == StudentViewTab.enrolled) {
                      ref.read(studentEnrolledSearchProvider.notifier).state = queryText;
                    } else {
                      ref.read(studentAllSearchProvider.notifier).state = queryText;
                    }
                    ref.read(studentQueryProvider.notifier).setSearch(queryText);
                  }
                },
              ),
            ),
          ),
        );
      },
    );
  }

  void _showDocumentSearchDialog(
    BuildContext context,
    WidgetRef ref,
  ) {
    final currentSearch = ref.read(documentQueryProvider).search;
    final searchController = TextEditingController(text: currentSearch);
    final searchFocusNode = FocusNode();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      searchFocusNode.requestFocus();
    });

    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, kToolbarHeight + 24, 16, 0),
            child: Material(
              color: isDark ? AppColors.darkSurfaceCard : Colors.white,
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              child: AppSearchBar(
                controller: searchController,
                focusNode: searchFocusNode,
                collapsible: false,
                hint: 'Search by name, LRN, file…',
                maxWidth: 600,
                onSubmitted: (value) {
                  Navigator.of(ctx).pop();
                  ref.read(documentQueryProvider.notifier).setSearch(value);
                  ref.invalidate(foldersProvider);
                  ref.invalidate(studentFoldersProvider);
                  ref.invalidate(documentPageProvider);
                },
              ),
            ),
          ),
        );
      },
    );
  }

  void _showArchiveSearchDialog(
    BuildContext context,
    WidgetRef ref,
  ) {
    final currentSearch = ref.read(archiveDocumentQueryProvider).search;
    final searchController = TextEditingController(text: currentSearch);
    final searchFocusNode = FocusNode();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      searchFocusNode.requestFocus();
    });

    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, kToolbarHeight + 24, 16, 0),
            child: Material(
              color: isDark ? AppColors.darkSurfaceCard : Colors.white,
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              child: AppSearchBar(
                controller: searchController,
                focusNode: searchFocusNode,
                collapsible: false,
                hint: 'Search archives by name, LRN, file…',
                maxWidth: 600,
                onSubmitted: (value) {
                  Navigator.of(ctx).pop();
                  ref
                      .read(archiveDocumentQueryProvider.notifier)
                      .setSearch(value);
                  ref.invalidate(archiveStudentFoldersProvider);
                  ref.invalidate(archiveDocumentPageProvider);
                },
              ),
            ),
          ),
        );
      },
    );
  }

  void _showUserSearchDialog(
    BuildContext context,
    WidgetRef ref,
  ) {
    final currentSearch = ref.read(userSearchQueryProvider);
    final searchController = TextEditingController(text: currentSearch);
    final searchFocusNode = FocusNode();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      searchFocusNode.requestFocus();
    });

    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, kToolbarHeight + 24, 16, 0),
            child: Material(
              color: isDark ? AppColors.darkSurfaceCard : Colors.white,
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              child: AppSearchBar(
                controller: searchController,
                focusNode: searchFocusNode,
                collapsible: false,
                hint: 'Search by username, name, email or role...',
                maxWidth: 600,
                onChanged: (value) {
                  ref.read(userSearchQueryProvider.notifier).state = value;
                },
                onSubmitted: (value) {
                  Navigator.of(ctx).pop();
                  ref.read(userSearchQueryProvider.notifier).state = value;
                },
              ),
            ),
          ),
        );
      },
    );
  }

  void _showActivitySearchDialog(
    BuildContext context,
    WidgetRef ref,
  ) {
    final tabIndex = ref.read(auditTrailActiveTabProvider);
    final currentSearch = tabIndex == 0
        ? ref.read(activityQueryProvider).search
        : tabIndex == 1
            ? ref.read(userHistoryQueryProvider).search
            : ref.read(loginSessionsQueryProvider).search;
    final hint = tabIndex == 0
        ? 'Search description or user...'
        : tabIndex == 1
            ? 'Search user or admin...'
            : 'Search username or name...';
    final searchController = TextEditingController(text: currentSearch);
    final searchFocusNode = FocusNode();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      searchFocusNode.requestFocus();
    });

    void applySearch(String value) {
      if (tabIndex == 0) {
        ref.read(activityQueryProvider.notifier).setSearch(value);
      } else if (tabIndex == 1) {
        ref.read(userHistoryQueryProvider.notifier).setSearch(value);
      } else {
        ref.read(loginSessionsQueryProvider.notifier).setSearch(value);
      }
    }

    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, kToolbarHeight + 24, 16, 0),
            child: Material(
              color: isDark ? AppColors.darkSurfaceCard : Colors.white,
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              child: AppSearchBar(
                controller: searchController,
                focusNode: searchFocusNode,
                collapsible: false,
                hint: hint,
                maxWidth: 600,
                debounceDuration: const Duration(milliseconds: 280),
                onChanged: applySearch,
                onSubmitted: (value) {
                  Navigator.of(ctx).pop();
                  applySearch(value);
                },
              ),
            ),
          ),
        );
      },
    );
  }

  void _initTabs() {
    final primaryTabsConfig = [
      {
        'label': 'Dashboard',
        'icon': Icons.dashboard_outlined,
        'activeIcon': Icons.dashboard,
        'screen': const DashboardScreen(),
        'roles': ['admin', 'teacher'],
      },
      {
        'label': 'Students',
        'icon': Icons.people_outline,
        'activeIcon': Icons.people,
        'screen': StudentsScreen(userRole: widget.userRole),
        'roles': ['admin', 'teacher'],
      },
      {
        'label': 'Documents',
        'icon': Icons.folder_outlined,
        'activeIcon': Icons.folder,
        'screen': DocumentsScreen(userRole: widget.userRole),
        'roles': ['admin', 'teacher'],
      },
      {
        'label': 'Archives',
        'icon': Icons.archive_outlined,
        'activeIcon': Icons.archive,
        'screen': ArchivesScreen(userRole: widget.userRole),
        'roles': ['admin'],
      },
    ];
    final secondaryTabsConfig = [
      {
        'label': 'Reports',
        'icon': Icons.bar_chart,
        'activeIcon': Icons.bar_chart,
        'screen': ReportsScreen(userRole: widget.userRole),
        'roles': ['admin'],
      },
      {
        'label': 'Users',
        'icon': Icons.manage_accounts_outlined,
        'activeIcon': Icons.manage_accounts,
        'screen': const UsersScreen(),
        'roles': ['admin'],
      },
      {
        'label': 'Activity History',
        'icon': Icons.manage_history_outlined,
        'activeIcon': Icons.manage_history_rounded,
        'screen': AuditTrailScreen(userRole: widget.userRole),
        'roles': ['admin'],
      },
      {
        'label': 'Settings',
        'icon': Icons.settings_outlined,
        'activeIcon': Icons.settings,
        'screen': SettingsScreen(userRole: widget.userRole),
        'roles': ['admin', 'teacher'],
      },
    ];
    _allowedPrimary = primaryTabsConfig
        .where((t) => (t['roles'] as List<String>).contains(widget.userRole))
        .toList();
    _allowedSecondary = secondaryTabsConfig
        .where((t) => (t['roles'] as List<String>).contains(widget.userRole))
        .toList();
    _tabs = [..._allowedPrimary, ..._allowedSecondary];
  }

  @override
  void dispose() {
    GuidedTourService.dismiss();
    _drawerController.dispose();
    _pageFadeCurve.dispose();
    _pageSlideCurve.dispose();
    _pageTransitionController.dispose();
    _holdTimer?.cancel();
    _drawerCloseTimer?.cancel();
    super.dispose();
  }

  bool get _isDrawerOpen => _drawerController.value > 0.01;

  void _openDrawer() {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.lightImpact();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    _drawerController.animateTo(
      1.0,
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 240),
      curve: Curves.easeOutQuart,
    );
  }

  void _closeDrawer() {
    _drawerCloseTimer?.cancel();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    _drawerController.animateTo(
      0.0,
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: Curves.easeInOutCubic,
    );
  }

  void _toggleDrawer() {
    if (_isDrawerOpen) {
      _closeDrawer();
    } else {
      _openDrawer();
    }
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    _drawerCloseTimer?.cancel();
    _isDragging = true;
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details, double slideWidth) {
    final delta = details.primaryDelta ?? 0.0;
    _drawerController.value =
        (_drawerController.value + delta / slideWidth).clamp(0.0, 1.0);
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    _isDragging = false;
    final velocity = details.primaryVelocity ?? 0.0;
    if (velocity > 300) {
      final ms =
          ((1.0 - _drawerController.value) * 280).round().clamp(120, 280);
      _drawerController.animateTo(
        1.0,
        duration: Duration(milliseconds: ms),
        curve: Curves.easeOutCubic,
      );
    } else if (velocity < -300) {
      final ms = (_drawerController.value * 250).round().clamp(120, 250);
      _drawerController.animateTo(
        0.0,
        duration: Duration(milliseconds: ms),
        curve: Curves.easeOutCubic,
      );
    } else if (_drawerController.value >= 0.35) {
      final ms =
          ((1.0 - _drawerController.value) * 280).round().clamp(120, 280);
      _drawerController.animateTo(
        1.0,
        duration: Duration(milliseconds: ms),
        curve: Curves.easeOutCubic,
      );
    } else {
      final ms = (_drawerController.value * 250).round().clamp(120, 250);
      _drawerController.animateTo(
        0.0,
        duration: Duration(milliseconds: ms),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _onHorizontalDragCancel() {
    _isDragging = false;
    if (_drawerController.value < 0.35) {
      _closeDrawer();
    } else {
      _openDrawer();
    }
  }

  void _reloadTabContent(String label) {
    switch (label) {
      case 'Dashboard':
        ref.invalidate(dashboardDataProvider);
        break;
      case 'Students':
        ref.read(studentViewTabProvider.notifier).state = StudentViewTab.enrolled;
        ref.read(studentEnrolledSearchProvider.notifier).state = '';
        ref.read(studentAllSearchProvider.notifier).state = '';
        ref.read(studentQueryProvider.notifier).reset();
        ref.invalidate(studentPageProvider);
        break;
      case 'Documents':
        ref.invalidate(foldersProvider);
        ref.invalidate(documentPageProvider);
        break;
      case 'Archives':
        ref.invalidate(archivePageProvider);
        break;
      case 'Reports':
        ref.invalidate(reportStatsProvider);
        ref.invalidate(academicYearsProvider);
        ref.invalidate(yearlyComparisonProvider);
        break;
      case 'Users':
        ref.read(userSearchQueryProvider.notifier).state = '';
        ref.invalidate(usersProvider);
        break;
      case 'History':
      case 'Activity History':
        ref.invalidate(activityQueryProvider);
        ref.invalidate(recentActivitiesPageProvider);
        ref.invalidate(userHistoryQueryProvider);
        ref.invalidate(userHistoryPageProvider);
        break;
      case 'Settings':
        ref.invalidate(academicYearsListProvider);
        ref.invalidate(sectionsListProvider);
        ref.invalidate(gradeLevelsListProvider);
        ref.invalidate(systemSettingsProvider);
        ref.invalidate(profileProvider);
        ref.invalidate(requirementsSettingsProvider);
        break;
    }
  }

  void _onNavTapped(String label) {
    if (ref.read(studentMultiSelectProvider)) {
      ref.read(studentMultiSelectProvider.notifier).state = false;
      ref.read(studentSelectedIdsProvider.notifier).state = [];
    }
    ref.read(activeTabProvider.notifier).setTab(label);
    _reloadTabContent(label);
  }

  void _selectTab(String label) => _onNavTapped(label);

  List<TourStep> _buildTourSteps(bool isAdmin) {
    return [
      const TourStep(
        id: 'welcome',
        title: 'Welcome to TIS RMS',
        description:
            'Take a quick tour of the main sections. Swipe from the left edge or tap the menu icon anytime to open navigation.',
        icon: Icons.waving_hand_rounded,
      ),
      TourStep(
        id: 'dashboard',
        title: 'Dashboard',
        description:
            'View live KPIs, the active school year summary, recent activity, and quick actions at a glance.',
        icon: Icons.dashboard_rounded,
        targetKey: _navKeyFor('Dashboard'),
        onBeforeStep: () => _selectTab('Dashboard'),
      ),
      TourStep(
        id: 'students',
        title: 'Students',
        description:
            'Add students manually or with OCR scanning, run bulk CSV imports, and manage grade-level enrollments.',
        icon: Icons.people_rounded,
        targetKey: _navKeyFor('Students'),
        onBeforeStep: () => _selectTab('Students'),
      ),
      TourStep(
        id: 'documents',
        title: 'Documents',
        description:
            'Browse student folders, upload with 1 Type → Auto-Match, manage the print queue, and recover files from the recycle bin.',
        icon: Icons.folder_rounded,
        targetKey: _navKeyFor('Documents'),
        onBeforeStep: () => _selectTab('Documents'),
      ),
      if (isAdmin) ...[
        TourStep(
          id: 'archives',
          title: 'Archives',
          description:
              'Access graduated and archived student records along with their historical documents.',
          icon: Icons.archive_rounded,
          targetKey: _navKeyFor('Archives'),
          onBeforeStep: () => _selectTab('Archives'),
        ),
        TourStep(
          id: 'users',
          title: 'Users',
          description:
              'Manage teacher and admin accounts, assign roles, and review activity history.',
          icon: Icons.manage_accounts_rounded,
          targetKey: _navKeyFor('Users'),
          onBeforeStep: () => _selectTab('Users'),
        ),
      ],
      TourStep(
        id: 'settings',
        title: 'Settings',
        description:
            'Customize your profile avatar, configure 2FA and session security, manage academic years, sections, and requirements, or replay this tour anytime.',
        icon: Icons.settings_rounded,
        targetKey: _navKeyFor('Settings'),
        onBeforeStep: () => _selectTab('Settings'),
      ),
    ];
  }

  Future<void> _startGuidedTour({int? markUserId}) async {
    if (!mounted) return;
    if (!_isDrawerOpen) {
      _openDrawer();
      await Future.delayed(const Duration(milliseconds: 350));
      if (!mounted) return;
    }
    final isAdmin = widget.userRole == 'admin';
    GuidedTourService.start(
      context,
      steps: _buildTourSteps(isAdmin),
      onComplete: () {
        if (mounted && _isDrawerOpen) {
          _closeDrawer();
        }
        if (markUserId != null) {
          GuidedTourService.markCompleted(markUserId);
        }
      },
    );
  }

  void _selectDrawerTab(String label, {required bool isSelected}) {
    HapticFeedback.selectionClick();
    if (!isSelected) {
      _onNavTapped(label);
      _drawerCloseTimer?.cancel();
      _drawerCloseTimer = Timer(const Duration(milliseconds: 40), () {
        if (mounted) _closeDrawer();
      });
    } else {
      _closeDrawer();
    }
  }

  void _showCapstoneMembers(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const CapstoneMembersScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String>(activeTabProvider, (prev, next) {
      if (prev != next) {
        _pageTransitionController.forward(from: 0.0);
      }
    });

    ref.listen<int>(guidedTourTriggerProvider, (prev, next) {
      if (prev != null && next != prev && mounted) {
        final user = ref.read(authProvider).valueOrNull;
        _startGuidedTour(markUserId: user?.id);
      }
    });

    final activeTab = ref.watch(activeTabProvider);

    int currentIndex = _tabs.indexWhere((t) => t['label'] == activeTab);
    if (currentIndex == -1) currentIndex = 0; // Fallback to Dashboard

    _visitedIndices.add(currentIndex);

    final navPrimary = _allowedPrimary;
    final navSecondary =
        _allowedSecondary.where((t) => t['label'] != 'Settings').toList();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;

        if (_isDrawerOpen) {
          _closeDrawer();
          return;
        }

        // If an editable text input has focus, unfocus it first before navigating
        final primaryFocus = FocusManager.instance.primaryFocus;
        if (primaryFocus != null &&
            primaryFocus.hasFocus &&
            primaryFocus.context != null) {
          final isEditable = primaryFocus.context!.widget is EditableText ||
              primaryFocus.context!
                      .findAncestorWidgetOfExactType<EditableText>() !=
                  null;
          if (isEditable) {
            primaryFocus.unfocus();
            return;
          }
        }

        if (activeTab != 'Dashboard') {
          if (ref.read(tabBackRegistryProvider).tryHandle(activeTab)) {
            return;
          }
          if (activeTab == 'Students') {
            if (ref.read(studentMultiSelectProvider)) {
              ref.read(studentMultiSelectProvider.notifier).state = false;
              ref.read(studentSelectedIdsProvider.notifier).state = [];
              return;
            }
          } else if (activeTab == 'Documents') {
            if (ref.read(openedFolderProvider) != null) {
              ref.read(openedFolderProvider.notifier).setFolder(null);
              return;
            }
          } else if (activeTab == 'Archives') {
            if (ref.read(openedArchiveFolderProvider) != null) {
              ref.read(openedArchiveFolderProvider.notifier).setFolder(null);
              return;
            }
          }
          _onNavTapped('Dashboard');
          return;
        }

        if (_isExitDialogOpen) return;
        _isExitDialogOpen = true;
        try {
          final shouldExit = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              title: const Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: Colors.redAccent),
                  SizedBox(width: 10),
                  Text('Confirm Exit'),
                ],
              ),
              content: const Text('Are you sure you want to exit the app?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text(
                    'CANCEL',
                    style: TextStyle(color: Colors.grey),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text(
                    'EXIT',
                    style: TextStyle(
                      color: Colors.redAccent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          );

          if (shouldExit == true) {
            SystemNavigator.pop();
          }
        } finally {
          if (mounted) {
            _isExitDialogOpen = false;
          }
        }
      },
      child: Builder(
        builder: (context) {
          final mediaQuery = MediaQuery.of(context);
          final lockedMediaQuery = mediaQuery.copyWith(
            viewInsets: EdgeInsets.zero,
            padding: mediaQuery.viewPadding,
          );
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final double screenWidth = mediaQuery.size.width;
          final double drawerWidth = (screenWidth * 0.78).clamp(264.0, 304.0);

          final overlayStyle = SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness:
                isDark ? Brightness.light : Brightness.dark,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness:
                isDark ? Brightness.light : Brightness.dark,
            systemNavigationBarDividerColor: Colors.transparent,
          );
          final isStudentMultiSelect = (activeTab == 'Students') &&
              ref.watch(studentMultiSelectProvider);

          if (isStudentMultiSelect && _isDrawerOpen) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _isDrawerOpen) _closeDrawer();
            });
          }

          final mainScaffold = Scaffold(
            resizeToAvoidBottomInset: false,
            backgroundColor: Colors.transparent,
            appBar: isStudentMultiSelect
                    ? AppBar(
                        systemOverlayStyle: SystemUiOverlayStyle.light,
                        backgroundColor: isDark
                            ? AppColors.darkSurfaceCard
                            : AppColors.primaryGreen,
                        foregroundColor: Colors.white,
                        elevation: 1,
                        leading: IconButton(
                          icon: const Icon(Icons.close, color: Colors.white),
                          tooltip: 'Exit Selection',
                          onPressed: () {
                            ref.read(studentMultiSelectProvider.notifier).state = false;
                            ref.read(studentSelectedIdsProvider.notifier).state = [];
                          },
                        ),
                        title: Consumer(
                          builder: (context, ref, _) {
                            final selectedCount = ref.watch(
                              studentSelectedIdsProvider
                                  .select((ids) => ids.length),
                            );
                            return Text(
                              '$selectedCount selected',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            );
                          },
                        ),
                        actions: [
                          Consumer(
                            builder: (context, ref, _) {
                              final selectedIds = ref.watch(studentSelectedIdsProvider);
                              final pageAsync = ref.watch(studentPageProvider);
                              final currentStudents = pageAsync.value?.students ?? [];
                              final allSelected = currentStudents.isNotEmpty &&
                                  currentStudents.every((s) => selectedIds.contains(s.id));

                              return IconButton(
                                icon: Icon(
                                  allSelected ? Icons.deselect : Icons.select_all,
                                  color: Colors.white,
                                ),
                                tooltip: allSelected ? 'Unselect All' : 'Select All',
                                onPressed: () {
                                  if (allSelected) {
                                    ref.read(studentSelectedIdsProvider.notifier).state = [];
                                  } else {
                                    ref.read(studentSelectedIdsProvider.notifier).state =
                                        currentStudents.map((s) => s.id).toList();
                                  }
                                },
                              );
                            },
                          ),
                          if (widget.userRole != 'teacher')
                            Consumer(
                              builder: (context, ref, _) {
                                final hasSelected = ref.watch(
                                  studentSelectedIdsProvider
                                      .select((ids) => ids.isNotEmpty),
                                );
                                if (!hasSelected) return const SizedBox(width: 4);

                                return Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.group_add_rounded, color: Colors.white),
                                      tooltip: 'Enroll',
                                      onPressed: () => StudentBulkActions.bulkEnroll(context, ref),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.school_rounded, color: Colors.white),
                                      tooltip: 'Graduate',
                                      onPressed: () => StudentBulkActions.bulkGraduate(context, ref),
                                    ),
                                    PopupMenuButton<String>(
                                      icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
                                      tooltip: 'More Actions',
                                      onSelected: (action) {
                                        if (action == 'Transferred' || action == 'Dropped' || action == 'Inactive') {
                                          StudentBulkActions.bulkChangeStatus(context, ref, action);
                                        }
                                      },
                                      itemBuilder: (context) => [
                                        const PopupMenuItem(
                                          value: 'Transferred',
                                          child: Row(
                                            children: [
                                              Icon(Icons.transfer_within_a_station_rounded, size: 20, color: AppColors.primaryGreen),
                                              SizedBox(width: 10),
                                              Text('Transfer'),
                                            ],
                                          ),
                                        ),
                                        const PopupMenuItem(
                                          value: 'Dropped',
                                          child: Row(
                                            children: [
                                              Icon(Icons.person_off_rounded, size: 20, color: Colors.redAccent),
                                              SizedBox(width: 10),
                                              Text('Drop'),
                                            ],
                                          ),
                                        ),
                                        const PopupMenuItem(
                                          value: 'Inactive',
                                          child: Row(
                                            children: [
                                              Icon(Icons.do_not_disturb_on_total_silence_rounded, size: 20, color: Colors.orangeAccent),
                                              SizedBox(width: 10),
                                              Text('Set Inactive'),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                );
                              },
                            ),
                        ],
                      )
                    : AppBar(
                        toolbarHeight: 58,
                        titleSpacing: 4,
                        systemOverlayStyle: overlayStyle,
                        backgroundColor: Colors.transparent,
                        foregroundColor: Theme.of(context).colorScheme.onSurface,
                        iconTheme: IconThemeData(color: Theme.of(context).colorScheme.onSurface),
                        elevation: 0,
                        scrolledUnderElevation: 0,
                        surfaceTintColor: Colors.transparent,
                        leadingWidth: 52,
                        leading: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onHorizontalDragStart: _onHorizontalDragStart,
                          onHorizontalDragUpdate: (details) =>
                              _onHorizontalDragUpdate(details, drawerWidth),
                          onHorizontalDragEnd: _onHorizontalDragEnd,
                          onHorizontalDragCancel: _onHorizontalDragCancel,
                          child: Center(
                            child: Tooltip(
                              message: 'Toggle navigation menu',
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: _toggleDrawer,
                                child: SizedBox(
                                  width: 40,
                                  height: 40,
                                  child: Center(
                                    child: AnimatedIcon(
                                      icon: AnimatedIcons.menu_close,
                                      progress: _drawerController,
                                      size: 22,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        title: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                activeTab,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                  color: Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                            ),
                            const ServerConnectionPill(compact: true),
                          ],
                        ),
                        actions: [
                          if (activeTab == 'Dashboard') ...[
                            _headerIconBtn(
                              isDark: isDark,
                              tooltip: 'Search Students',
                              icon: Icons.search_rounded,
                              onTap: () => _showStudentSearchDialog(
                                context,
                                ref,
                                navigateToStudents: true,
                              ),
                            ),
                            const SizedBox(width: 2),
                            const SizedBox(
                              width: 40,
                              height: 40,
                              child: Center(
                                child: NotificationIconButton(iconSize: 21),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Consumer(
                              builder: (context, ref, _) {
                                final user = ref.watch(authProvider).valueOrNull;
                                return Padding(
                                  padding: const EdgeInsets.only(right: 12),
                                  child: ProfileDropdownMenu(
                                    user: user,
                                    onRefresh: () =>
                                        ref.read(authProvider.notifier).refreshUser(),
                                  ),
                                );
                              },
                            ),
                          ],

                          if (activeTab == 'Documents') ...[
                            _headerIconBtn(
                              isDark: isDark,
                              tooltip: 'Search Documents',
                              icon: Icons.search_rounded,
                              onTap: () => _showDocumentSearchDialog(context, ref),
                            ),
                            if (widget.userRole != 'teacher') ...[
                              const SizedBox(width: 6),
                              Consumer(
                                builder: (context, ref, _) {
                                  final count = ref.watch(
                                    printQueueProvider.select(
                                      (a) => a.valueOrNull?.length ?? 0,
                                    ),
                                  );
                                  return KeyedSubtree(
                                    key: DocumentsScreen.mobilePrintQueueTourKey,
                                    child: _headerIconBtn(
                                      isDark: isDark,
                                      tooltip: 'Print List',
                                      icon: Icons.print_rounded,
                                      badgeCount: count,
                                      onTap: () => PrintQueueModal.show(context),
                                    ),
                                  );
                                },
                              ),
                            ],
                            const SizedBox(width: 8),
                            KeyedSubtree(
                              key: DocumentsScreen.mobileUploadTourKey,
                              child: _headerPrimaryCta(
                                tooltip: 'Upload Document',
                                icon: Icons.cloud_upload_rounded,
                                onTap: () {
                                  final openedFolder = ref.read(openedFolderProvider);
                                  final studentId = openedFolder?.id ??
                                      ref.read(documentQueryProvider).studentId;
                                  UploadOcrModal.show(
                                    context,
                                    prefilledStudentId: studentId,
                                    prefilledLrn: openedFolder?.lrn,
                                  );
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                          ],
                          if (activeTab == 'Archives') ...[
                            _headerIconBtn(
                              isDark: isDark,
                              tooltip: 'Search Archives',
                              icon: Icons.search_rounded,
                              onTap: () => _showArchiveSearchDialog(context, ref),
                            ),
                            if (widget.userRole != 'teacher') ...[
                              const SizedBox(width: 6),
                              Consumer(
                                builder: (context, ref, _) {
                                  final count = ref.watch(
                                    printQueueProvider.select(
                                      (a) => a.valueOrNull?.length ?? 0,
                                    ),
                                  );
                                  return _headerIconBtn(
                                    isDark: isDark,
                                    tooltip: 'Print List',
                                    icon: Icons.print_rounded,
                                    badgeCount: count,
                                    onTap: () => PrintQueueModal.show(context),
                                  );
                                },
                              ),
                            ],
                            const SizedBox(width: 12),
                          ],
                          if (activeTab == 'Users') ...[
                            Consumer(
                              builder: (context, ref, _) {
                                final hasQuery = ref.watch(
                                  userSearchQueryProvider
                                      .select((q) => q.isNotEmpty),
                                );
                                return _headerIconBtn(
                                  isDark: isDark,
                                  tooltip: hasQuery
                                      ? 'Clear Search'
                                      : 'Search Users',
                                  icon: hasQuery
                                      ? Icons.close_rounded
                                      : Icons.search_rounded,
                                  onTap: () {
                                    if (hasQuery) {
                                      ref.read(userSearchQueryProvider.notifier).state = '';
                                    } else {
                                      _showUserSearchDialog(context, ref);
                                    }
                                  },
                                );
                              },
                            ),
                            if (widget.userRole == 'admin') ...[
                              const SizedBox(width: 6),
                              _headerIconBtn(
                                isDark: isDark,
                                tooltip: 'Academic & Class Management',
                                icon: Icons.school_outlined,
                                onTap: () => TeacherManagementModal.open(context),
                              ),
                            ],
                            const SizedBox(width: 8),
                            _headerPrimaryCta(
                              tooltip: 'Add User',
                              icon: Icons.person_add_rounded,
                              onTap: () => AddEditUserModal.show(context),
                            ),
                            const SizedBox(width: 12),
                          ],
                          if (activeTab == 'Activity History') ...[
                            Consumer(
                              builder: (context, ref, _) {
                                final tabIndex =
                                    ref.watch(auditTrailActiveTabProvider);
                                final hasQuery = tabIndex == 0
                                    ? ref.watch(activityQueryProvider
                                        .select((q) => q.search.isNotEmpty))
                                    : tabIndex == 1
                                        ? ref.watch(userHistoryQueryProvider
                                            .select((q) => q.search.isNotEmpty))
                                        : ref.watch(loginSessionsQueryProvider
                                            .select((q) => q.search.isNotEmpty));
                                return _headerIconBtn(
                                  isDark: isDark,
                                  tooltip: hasQuery
                                      ? 'Clear Search'
                                      : 'Search Activity History',
                                  icon: hasQuery
                                      ? Icons.close_rounded
                                      : Icons.search_rounded,
                                  onTap: () {
                                    if (hasQuery) {
                                      if (tabIndex == 0) {
                                        ref
                                            .read(activityQueryProvider.notifier)
                                            .setSearch('');
                                      } else if (tabIndex == 1) {
                                        ref
                                            .read(userHistoryQueryProvider
                                                .notifier)
                                            .setSearch('');
                                      } else {
                                        ref
                                            .read(loginSessionsQueryProvider
                                                .notifier)
                                            .setSearch('');
                                      }
                                    } else {
                                      _showActivitySearchDialog(context, ref);
                                    }
                                  },
                                );
                              },
                            ),
                            const SizedBox(width: 12),
                          ],
                        ],
                      ),
            body: FadeTransition(
              opacity: _pageFadeCurve,
              child: SlideTransition(
                position: _pageSlideAnimation,
                child: RepaintBoundary(
                  child: IndexedStack(
                    index: currentIndex,
                    children: _tabs.asMap().entries.map((entry) {
                      return _visitedIndices.contains(entry.key)
                          ? entry.value['screen'] as Widget
                          : const SizedBox.shrink();
                    }).toList(),
                  ),
                ),
              ),
            ),
          );

          final Widget cachedDrawer = RepaintBoundary(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: _onHorizontalDragStart,
              onHorizontalDragUpdate: (d) {
                if ((d.primaryDelta ?? 0) < 0) {
                  _onHorizontalDragUpdate(d, drawerWidth);
                }
              },
              onHorizontalDragEnd: _onHorizontalDragEnd,
              onHorizontalDragCancel: _onHorizontalDragCancel,
              child: _buildMinimalistDrawer(
                context,
                activeTab,
                navPrimary,
                navSecondary,
              ),
            ),
          );

          return AnnotatedRegion<SystemUiOverlayStyle>(
            value:
                isStudentMultiSelect ? SystemUiOverlayStyle.light : overlayStyle,
            child: MediaQuery(
              data: lockedMediaQuery,
              child: AnimatedBuilder(
                animation: _drawerController,
                child: RepaintBoundary(
                  child: AbstractBackground(child: mainScaffold),
                ),
                builder: (context, child) {
                  final double t = _drawerController.value;
                  final bool drawerVisible = t > 0.001;

                  return Stack(
                    children: [
                      // Main screen stays 100% stationary — zero Transform/ClipRRect GPU overhead
                      child!,
                      // Flat dimmed scrim
                      if (drawerVisible)
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _closeDrawer,
                            onHorizontalDragStart: _onHorizontalDragStart,
                            onHorizontalDragUpdate: (d) =>
                                _onHorizontalDragUpdate(d, drawerWidth),
                            onHorizontalDragEnd: _onHorizontalDragEnd,
                            onHorizontalDragCancel: _onHorizontalDragCancel,
                            child: ColoredBox(
                              color: Colors.black.withValues(
                                alpha: (isDark ? 0.48 : 0.30) * t,
                              ),
                            ),
                          ),
                        ),
                      // Pre-cached RepaintBoundary drawer slides in via pure compositor translation
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: drawerWidth,
                        child: Offstage(
                          offstage: !drawerVisible,
                          child: Transform.translate(
                            offset: Offset(-drawerWidth * (1.0 - t), 0),
                            child: cachedDrawer,
                          ),
                        ),
                      ),
                      // Left-edge swipe gesture target when closed
                      if ((t <= 0.05 || _isDragging) && !isStudentMultiSelect)
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: 32.0,
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onHorizontalDragStart: _onHorizontalDragStart,
                            onHorizontalDragUpdate: (d) =>
                                _onHorizontalDragUpdate(d, drawerWidth),
                            onHorizontalDragEnd: _onHorizontalDragEnd,
                            onHorizontalDragCancel: _onHorizontalDragCancel,
                            child: const SizedBox.expand(),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _headerIconBtn({
    required bool isDark,
    required String tooltip,
    required IconData icon,
    required VoidCallback onTap,
    int badgeCount = 0,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Center(
            child: badgeCount > 0
                ? Badge(
                    label: Text(badgeCount.toString()),
                    child: Icon(icon, size: 21),
                  )
                : Icon(icon, size: 21),
          ),
        ),
      ),
    );
  }

  Widget _headerPrimaryCta({
    required String tooltip,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [
              Color(0xFF00B074),
              AppColors.primaryGreen,
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(11),
          boxShadow: [
            BoxShadow(
              color: AppColors.primaryGreen.withValues(alpha: 0.35),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: onTap,
            child: Center(
              child: Icon(icon, size: 20, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMinimalistDrawer(
    BuildContext context,
    String activeTab,
    List<Map<String, dynamic>> navPrimary,
    List<Map<String, dynamic>> navSecondary,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final onSurface = theme.colorScheme.onSurface;
    final primaryColor = theme.colorScheme.primary;
    final isSettingsActive = activeTab == 'Settings';

    // iOS Grouped Inset palette (zero blur, zero BoxShadow)
    final groupedBg = isDark ? const Color(0xFF000000) : const Color(0xFFF2F2F7);
    final cardBg = isDark ? const Color(0xFF1C1C1E) : Colors.white;
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.08);
    final sectionLabelColor = onSurface.withValues(alpha: 0.54);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: groupedBg,
        border: Border(right: BorderSide(color: hairline, width: 0.5)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          right: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Compact iOS-style header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: Row(
                  children: [
                    GestureDetector(
                      onLongPressStart: (_) {
                        _holdTimer = Timer(const Duration(seconds: 2), () {
                          _showCapstoneMembers(context);
                        });
                      },
                      onLongPressEnd: (_) => _holdTimer?.cancel(),
                      onLongPressCancel: () => _holdTimer?.cancel(),
                      child: const AppLogo(
                        width: 34,
                        height: 34,
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'TIS RMS',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 17,
                              letterSpacing: -0.2,
                              color: onSurface,
                            ),
                          ),
                          Text(
                            'Records Management',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: sectionLabelColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Grouped Inset Navigation Lists
              Expanded(
                child: ListView(
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                  children: [
                    if (navPrimary.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                        child: Text(
                          'MAIN',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.6,
                            color: sectionLabelColor,
                          ),
                        ),
                      ),
                      _buildIosGroupedCard(
                        cardBg: cardBg,
                        hairline: hairline,
                        items: navPrimary,
                        activeTab: activeTab,
                      ),
                    ],
                    if (navSecondary.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 18, 8, 6),
                        child: Text(
                          'ADMINISTRATION',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.6,
                            color: sectionLabelColor,
                          ),
                        ),
                      ),
                      _buildIosGroupedCard(
                        cardBg: cardBg,
                        hairline: hairline,
                        items: navSecondary,
                        activeTab: activeTab,
                      ),
                    ],
                  ],
                ),
              ),

              // Grouped Bottom Profile & Actions Card
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: hairline, width: 0.5),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              ref
                                  .read(pendingSettingsCategoryProvider.notifier)
                                  .state = 'profile';
                              _selectDrawerTab(
                                'Settings',
                                isSelected: isSettingsActive,
                              );
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 4,
                              ),
                              child: Consumer(
                                builder: (context, ref, _) {
                                  final user =
                                      ref.watch(authProvider).valueOrNull;
                                  final initials = user != null &&
                                          user.firstName.isNotEmpty &&
                                          user.lastName.isNotEmpty
                                      ? '${user.firstName[0]}${user.lastName[0]}'
                                          .toUpperCase()
                                      : 'SA';
                                  return Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 17,
                                        backgroundColor: AppColors.primaryGreen,
                                        child: Text(
                                          initials,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              user?.fullName ?? 'Unknown User',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13.5,
                                                color: onSurface,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const SizedBox(height: 2),
                                            const ServerConnectionInline(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Tooltip(
                          message: 'Settings',
                          child: Material(
                            key: _navKeyFor('Settings'),
                            color: isSettingsActive
                                ? AppColors.primaryGreen
                                    .withValues(alpha: isDark ? 0.22 : 0.14)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => _selectDrawerTab(
                                'Settings',
                                isSelected: isSettingsActive,
                              ),
                              child: SizedBox(
                                width: 34,
                                height: 34,
                                child: Icon(
                                  isSettingsActive
                                      ? Icons.settings_rounded
                                      : Icons.settings_outlined,
                                  size: 19,
                                  color: isSettingsActive
                                      ? primaryColor
                                      : onSurface.withValues(alpha: 0.6),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Tooltip(
                          message: 'Logout',
                          child: Material(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                _closeDrawer();
                                showLogoutConfirmationDialog(context);
                              },
                              child: SizedBox(
                                width: 34,
                                height: 34,
                                child: Icon(
                                  Icons.logout_rounded,
                                  size: 19,
                                  color: onSurface.withValues(alpha: 0.6),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildIosGroupedCard({
    required Color cardBg,
    required Color hairline,
    required List<Map<String, dynamic>> items,
    required String activeTab,
  }) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: hairline, width: 0.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < items.length; i++) ...[
              _buildDrawerItem(items[i], activeTab),
              if (i < items.length - 1)
                Padding(
                  padding: const EdgeInsets.only(left: 52),
                  child: Divider(height: 0.5, thickness: 0.5, color: hairline),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDrawerItem(Map<String, dynamic> tab, String activeTab) {
    final label = tab['label'] as String;
    final icon = tab['icon'] as IconData;
    final activeIcon = tab['activeIcon'] as IconData? ?? icon;
    final isSelected = label == activeTab;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final onSurface = theme.colorScheme.onSurface;
    final primaryColor = theme.colorScheme.primary;

    return Material(
      key: _navKeyFor(label),
      color: isSelected
          ? AppColors.primaryGreen.withValues(alpha: isDark ? 0.16 : 0.08)
          : Colors.transparent,
      child: InkWell(
        onTap: () => _selectDrawerTab(label, isSelected: isSelected),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                // iOS-style 28x28 rounded-square icon badge
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppColors.primaryGreen
                        : onSurface.withValues(alpha: isDark ? 0.10 : 0.06),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(
                    isSelected ? activeIcon : icon,
                    color: isSelected
                        ? Colors.white
                        : onSurface.withValues(alpha: 0.72),
                    size: 16.5,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight:
                          isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: isSelected ? primaryColor : onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(
                  isSelected
                      ? Icons.check_rounded
                      : Icons.chevron_right_rounded,
                  size: isSelected ? 18 : 19,
                  color: isSelected
                      ? primaryColor
                      : onSurface.withValues(alpha: 0.28),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
