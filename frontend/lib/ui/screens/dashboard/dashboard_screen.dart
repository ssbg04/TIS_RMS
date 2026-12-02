import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../shared/cards/stat_card.dart';
import '../../shared/widgets/app_skeleton_loader.dart';
import '../../providers/dashboard_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/student_provider.dart';
import '../../providers/users_provider.dart';
import '../../providers/document_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/notification_provider.dart';

import '../../../domain/entities/dashboard_models.dart';
import '../../../domain/entities/user_model.dart';
import '../../shared/menus/profile_dropdown_menu.dart';
import '../../shared/inputs/app_search_bar.dart';
import '../settings/requirements_settings_screen.dart';
import '../settings/teacher_management_screen.dart';
import 'widgets/notification_dropdown.dart';
import '../../shared/modals/view_activity_modal.dart';
import 'widgets/dashboard_kpis.dart';
import 'widgets/needs_attention_card.dart';
import 'widgets/recent_activity_feed.dart';
import '../../shared/widgets/app_error_state.dart';
import 'models/dashboard_card_config.dart';
import '../../providers/dashboard_layout_provider.dart';
import 'widgets/customizable_dashboard_card.dart';
import 'widgets/dashboard_customize_banner.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  bool _setupBannerMinimized = false;
  bool _setupBannerDismissed = false;
  bool _isCustomizing = false;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final FocusNode _shortcutFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  bool _showTopFade = false;
  bool _showBottomFade = true;
  ProviderSubscription<String>? _tabListener;
  Timer? _pollingTimer;

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final offset = _scrollController.offset;
    final maxExtent = _scrollController.position.maxScrollExtent;
    final showTop = offset > 4;
    final showBottom = maxExtent > 0 && offset < (maxExtent - 8);
    if (showTop != _showTopFade || showBottom != _showBottomFade) {
      setState(() {
        _showTopFade = showTop;
        _showBottomFade = showBottom;
      });
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _pollingTimer?.cancel();
    _tabListener?.close();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _shortcutFocusNode.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);

    _searchFocusNode.addListener(() {
      if (mounted) setState(() {});
    });

    SharedPreferences.getInstance().then((prefs) {
      if (mounted) {
        setState(() {
          _setupBannerDismissed = prefs.getBool('setup_banner_dismissed') ?? false;
        });
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(notificationsProvider.notifier).refreshNotifications();

      if (ref.read(activeTabProvider) == 'Dashboard') {
        _startPolling();
        _shortcutFocusNode.requestFocus();
      }

      // Listen to tab changes outside of build() so it is properly cleaned up.
      _tabListener = ref.listenManual<String>(activeTabProvider, (
        previous,
        next,
      ) {
        if (!mounted) return;
        if (next == 'Dashboard' && previous != 'Dashboard') {
          setState(() {
            _setupBannerMinimized = true;
          });
          if (_searchFocusNode.hasFocus) _searchFocusNode.unfocus();
          _searchController.clear();
          Future.delayed(const Duration(milliseconds: 120), () {
            if (mounted) {
              _shortcutFocusNode.requestFocus();
            }
          });

          _handleRefresh();
          ref.read(authProvider.notifier).refreshUser();
          _startPolling();
        } else if (next != 'Dashboard') {
          if (_isCustomizing) {
            setState(() => _isCustomizing = false);
          }
          _stopPolling();
          if (_searchController.text.isNotEmpty) {
            _searchController.clear();
          }
        }
      });
    });
  }

  void _startPolling() {
    _pollingTimer?.cancel();
    // On Android mobile, avoid aggressive 5s background polling to save battery and eliminate UI stutter
    if (defaultTargetPlatform == TargetPlatform.android) return;
    _pollingTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted &&
          ref.read(authProvider).value != null &&
          ref.read(activeTabProvider) == 'Dashboard') {
        ref.invalidate(dashboardDataProvider);
        ref.invalidate(dashboardKpisProvider);
        ref.invalidate(dashboardNeedsAttentionProvider);
        ref.read(notificationsProvider.notifier).refreshNotifications();
      }
    });
  }

  void _stopPolling() {
    _pollingTimer?.cancel();
  }

  Future<void> _handleRefresh() async {
    if (!mounted) return;
    ref.invalidate(dashboardDataProvider);
    ref.invalidate(dashboardKpisProvider);
    ref.invalidate(dashboardNeedsAttentionProvider);
    if (!mounted) return;
    ref.read(notificationsProvider.notifier).refreshNotifications();
    if (!mounted) return;
    await ref.read(dashboardDataProvider.future);
  }


  Color _getNotificationColor(String title) {
    final t = title.toLowerCase();
    if (t.contains('student')) return Colors.blue;
    if (t.contains('document')) return const Color(0xFF1C8248);
    if (t.contains('password')) return Colors.orange;
    return Colors.grey;
  }

  IconData _getNotificationIcon(String title) {
    final t = title.toLowerCase();
    if (t.contains('student')) return Icons.person_add;
    if (t.contains('document')) return Icons.upload_file;
    if (t.contains('password')) return Icons.lock_reset;
    return Icons.notifications;
  }

  void _showNotifications(BuildContext context) {
    final notificationsAsync = ref.read(notificationsProvider);
    final list = notificationsAsync.value ?? [];

    final RenderBox? button = context.findRenderObject() as RenderBox?;
    final RenderBox? overlay =
        Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
    if (button == null || overlay == null) return;

    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(Offset.zero, ancestor: overlay),
        button.localToGlobal(
          button.size.bottomRight(Offset.zero),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );

    showMenu(
      context: context,
      position: position,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      elevation: 8,
      items: [
        // ── Header row ────────────────────────────────────────────────
        PopupMenuItem(
          enabled: false,
          child: Container(
            width: 300,
            padding: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Notifications',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (list.isNotEmpty) ...[
                      InkWell(
                        mouseCursor: SystemMouseCursors.click,
                        onTap: () {
                          Navigator.pop(context);
                          ref
                              .read(notificationsProvider.notifier)
                              .markAllAsRead();
                        },
                        child: const Text(
                          'Mark all read',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF1C8248),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      InkWell(
                        mouseCursor: SystemMouseCursors.click,
                        onTap: () {
                          Navigator.pop(context);
                          ref
                              .read(notificationsProvider.notifier)
                              .clearNotifications();
                        },
                        child: const Text(
                          'Clear',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.redAccent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
        // ── Empty state ───────────────────────────────────────────────
        if (list.isEmpty)
          PopupMenuItem(
            enabled: false,
            child: SizedBox(
              width: 300,
              height: 120,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.notifications_off_rounded,
                      size: 48,
                      color: Colors.grey,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'No new notifications',
                      style: TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          )
        // ── Notification items ────────────────────────────────────────
        else
          PopupMenuItem(
            enabled: false,
            padding: EdgeInsets.zero,
            child: NotificationDropdownWidget(
              notifications: list,
              onViewActivity: (context, title, desc, date, icon, color) {
                ViewActivityModal.show(
                  context: context,
                  title: title,
                  description: desc,
                  date: date,
                  icon: icon,
                  actionColor: color,
                );
              },
              getIcon: _getNotificationIcon,
              getColor: _getNotificationColor,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final dashboardAsync = ref.watch(dashboardDataProvider);
    final user = ref.watch(authProvider).value;
    final isAdmin = user?.role == 'admin';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final notificationsAsync = ref.watch(notificationsProvider);
    final unreadCount =
        notificationsAsync.value?.where((n) => !n.isRead).length ?? 0;

    final isMobileOrAndroid = MediaQuery.of(context).size.width < 800 ||
        defaultTargetPlatform == TargetPlatform.android;

    final layoutCards = ref.watch(dashboardLayoutProvider);
    final layoutNotifier = ref.read(dashboardLayoutProvider.notifier);
    final isTeacher = user?.role == 'teacher';
    final roleCards = isTeacher
        ? layoutCards.where((c) => !c.id.startsWith('kpi')).toList()
        : layoutCards;
    final visibleCards = roleCards.where((c) => c.isVisible).toList();
    final hiddenCards = roleCards.where((c) => !c.isVisible).toList();

    // Clean up if not used
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          _showSearchDialog(context);
        },
      },
      child: Focus(
        focusNode: _shortcutFocusNode,
        autofocus: true,
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor: Colors.transparent,
          body: SafeArea(
        child: dashboardAsync.when(
          skipLoadingOnReload: true,
          loading: () => const DashboardSkeletonLoader(),
          error: (error, _) => AppErrorState.fromError(
            error: error,
            onRetry: _handleRefresh,
          ),
          data: (data) => Stack(
            children: [
              // Scrollable Content
              Positioned.fill(
                child: RefreshIndicator(
                  onRefresh: _handleRefresh,
                  child: SingleChildScrollView(
                    controller: _scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      isMobileOrAndroid ? 16 : 24,
                      isMobileOrAndroid ? 16 : 20,
                      isMobileOrAndroid ? 16 : 24,
                      isMobileOrAndroid ? 24 : 32,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      'Dashboard Overview',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize:
                                            MediaQuery.of(context).size.width > 600
                                            ? 28
                                            : 22,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  if (isMobileOrAndroid) ...[
                                    const SizedBox(width: 6),
                                    IconButton(
                                      icon: Icon(
                                        _isCustomizing
                                            ? Icons.check_circle_rounded
                                            : Icons.tune_rounded,
                                        size: 22,
                                        color: _isCustomizing
                                            ? AppColors.primaryGreen
                                            : null,
                                      ),
                                      tooltip: _isCustomizing
                                          ? 'Done Customizing'
                                          : 'Customize Layout',
                                      onPressed: () => setState(
                                        () => _isCustomizing = !_isCustomizing,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (!isMobileOrAndroid)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Tooltip(
                                    message: _isCustomizing
                                        ? 'Done Customizing'
                                        : 'Customize Dashboard Layout',
                                    child: IconButton(
                                      icon: Icon(
                                        _isCustomizing
                                            ? Icons.check_circle_rounded
                                            : Icons.tune_rounded,
                                        size: 24,
                                        color: _isCustomizing
                                            ? AppColors.primaryGreen
                                            : null,
                                      ),
                                      onPressed: () => setState(
                                        () => _isCustomizing = !_isCustomizing,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Tooltip(
                                    richMessage: const TextSpan(
                                      text: 'Search Students ',
                                      children: [
                                        TextSpan(
                                          text: '(Ctrl+F)',
                                          style: TextStyle(fontStyle: FontStyle.italic),
                                        ),
                                      ],
                                    ),
                                    child: IconButton(
                                      icon: const Icon(Icons.search, size: 26),
                                      onPressed: () => _showSearchDialog(context),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Builder(
                                    builder: (ctx) => Stack(
                                      children: [
                                        IconButton(
                                          icon: const Icon(Icons.notifications_outlined, size: 26),
                                          onPressed: () => _showNotifications(ctx),
                                        ),
                                        if (unreadCount > 0)
                                          Positioned(
                                            right: 6,
                                            top: 6,
                                            child: Container(
                                              padding: const EdgeInsets.all(4),
                                              decoration: const BoxDecoration(
                                                color: Colors.redAccent,
                                                shape: BoxShape.circle,
                                              ),
                                              child: Text(
                                                unreadCount.toString(),
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  ProfileDropdownMenu(user: user, onRefresh: _handleRefresh),
                                ],
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        if (isAdmin && data.stats.totalStudents == 0 && !_setupBannerDismissed) ...[
                          _buildSetupGuidanceBanner(context),
                          const SizedBox(height: 24),
                        ],
                        Text(
                          'Welcome back, ${user?.firstName ?? 'Admin'}. Here is what is happening today.',
                          style: TextStyle(
                            fontSize: 16,
                            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                        const SizedBox(height: 24),
                        if (_isCustomizing) ...[
                          DashboardCustomizeBanner(
                            hiddenCards: hiddenCards,
                            onReset: () => layoutNotifier.resetToDefault(),
                            onDone: () => setState(() => _isCustomizing = false),
                            onRestoreCard: (id) =>
                                layoutNotifier.toggleCardVisibility(id, isVisible: true),
                          ),
                        ],
                        _buildCardGrid(
                          context: context,
                          cards: visibleCards,
                          data: data,
                          user: user,
                          isCustomizing: _isCustomizing,
                          layoutNotifier: layoutNotifier,
                        ),
                        const SizedBox(height: 48),
                      ],
                    ),
                  ),
                ),
              ),
              // Bottom Bar Fade Overlay (revealed when more content is scrollable below)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                height: isMobileOrAndroid ? 30 : 60,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _showBottomFade ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: isDark
                              ? [
                                  AppColors.darkPageBackground.withValues(alpha: 0.0),
                                  AppColors.darkPageBackground.withValues(alpha: 0.85),
                                ]
                              : [
                                  Colors.white.withValues(alpha: 0.0),
                                  Colors.white.withValues(alpha: 0.85),
                                ],
                        ),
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
    ),
    );
  }

  Future<void> _dismissSetupBanner() async {
    setState(() => _setupBannerDismissed = true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('setup_banner_dismissed', true);
  }

  // ── ADMIN SETUP GUIDANCE BANNER ───────────────────────────────────────────
  Widget _buildSetupGuidanceBanner(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 600;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurfaceCard : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
              width: 1.0,
            ),
          ),
          child: isMobile
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.settings_suggest_rounded,
                          color: AppColors.primaryGreen,
                          size: 22,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Setup Required',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                  color: Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                              if (!_setupBannerMinimized) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Before using the system, please configure the following sections to get started:',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => setState(
                            () =>
                                _setupBannerMinimized = !_setupBannerMinimized,
                          ),
                          tooltip: _setupBannerMinimized ? 'Expand' : 'Collapse',
                          icon: Icon(
                            _setupBannerMinimized
                                ? Icons.keyboard_arrow_down
                                : Icons.keyboard_arrow_up,
                            size: 18,
                            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.38),
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          onPressed: _dismissSetupBanner,
                          tooltip: 'Dismiss',
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.45),
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ),
                    if (!_setupBannerMinimized) ...[
                      const SizedBox(height: 16),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _setupNavButton(
                            context,
                            icon: Icons.school_outlined,
                            label: 'Academic & Class Management',
                            isMobile: true,
                            onTap: () => TeacherManagementModal.open(context),
                          ),
                          const SizedBox(height: 10),
                          _setupNavButton(
                            context,
                            icon: Icons.folder_open_outlined,
                            label: 'Document Requirements',
                            isMobile: true,
                            onTap: () => RequirementsModal.open(context),
                          ),
                        ],
                      ),
                    ],
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.settings_suggest_rounded,
                      color: AppColors.primaryGreen,
                      size: 22,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Setup Required',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                          if (!_setupBannerMinimized) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Before using the system, please configure the following sections to get started:',
                              style: TextStyle(
                                fontSize: 13,
                                color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                _setupNavButton(
                                  context,
                                  icon: Icons.school_outlined,
                                  label: 'Academic & Class Management',
                                  onTap: () =>
                                      TeacherManagementModal.open(context),
                                ),
                                _setupNavButton(
                                  context,
                                  icon: Icons.folder_open_outlined,
                                  label: 'Document Requirements',
                                  onTap: () => RequirementsModal.open(context),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          onPressed: () => setState(
                            () =>
                                _setupBannerMinimized = !_setupBannerMinimized,
                          ),
                          tooltip: _setupBannerMinimized ? 'Expand' : 'Collapse',
                          icon: Icon(
                            _setupBannerMinimized
                                ? Icons.keyboard_arrow_down
                                : Icons.keyboard_arrow_up,
                            size: 18,
                            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.38),
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                        const SizedBox(width: 10),
                        IconButton(
                          onPressed: _dismissSetupBanner,
                          tooltip: 'Dismiss',
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.45),
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _setupNavButton(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isMobile = false,
  }) {
    return InkWell(
      mouseCursor: SystemMouseCursors.click,
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface2 : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: AppColors.primaryGreen.withValues(alpha: 0.4),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: isMobile ? MainAxisSize.max : MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: AppColors.primaryGreen),
            const SizedBox(width: 6),
            if (isMobile)
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.primaryGreen,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            else
              Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.primaryGreen,
                  fontWeight: FontWeight.w600,
                ),
              ),
            const SizedBox(width: 4),
            const Icon(
              Icons.arrow_forward_ios,
              size: 12,
              color: AppColors.primaryGreen,
            ),
          ],
        ),
      ),
    );
  }

  void _showSearchDialog(BuildContext context) {
    showDialog(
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
                controller: _searchController,
                focusNode: _searchFocusNode,
                collapsible: false,
                hint: 'Search students by LRN or Name...',
                maxWidth: 600,
                onSubmitted: (value) {
                  Navigator.of(context).pop(); // Close dialog
                  final queryText = value.trim();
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
                  _searchController.clear();
                },
              ),
            ),
          ),
        );
      },
    );
    
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _searchFocusNode.requestFocus();
      }
    });
  }

  // ── STAT GRID ─────────────────────────────────────────────────────────────
  Widget _buildStatGrid(DashboardStats stats, UserModel? user) {
    final isAdmin = user?.role == 'admin';
    final isTeacher = user?.role == 'teacher';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (isTeacher && !stats.hasAssignedSections) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurfaceCard : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark
                ? AppColors.darkBorder
                : Colors.orange.shade200.withValues(alpha: 0.6),
          ),
          boxShadow: [
            BoxShadow(
              color: isDark
                  ? Colors.black.withValues(alpha: 0.2)
                  : Colors.orange.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.orange.withValues(alpha: 0.15)
                    : Colors.orange.shade50,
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
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'You have no sections assigned to your account yet.\nContact your administrator to assign sections so you can see your students here.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14,
                height: 1.5,
              ),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWindowsApp =
            Theme.of(context).platform == TargetPlatform.windows ||
            constraints.maxWidth >= 800;
        final int crossAxisCount = isWindowsApp ? (isAdmin ? 4 : 3) : 2;
        final bool isSquare = isWindowsApp;

        return GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: isWindowsApp ? 16 : 10,
            mainAxisSpacing: isWindowsApp ? 16 : 10,
            mainAxisExtent: isSquare ? 135 : 84,
          ),
          children: [
            StatCard(
              title: 'Total Students',
              value: stats.totalStudents.toString(),
              icon: Icons.school_rounded,
              isSquare: isSquare,
              onTap: () {
                ref.read(studentQueryProvider.notifier).reset();
                ref.invalidate(studentPageProvider);
                ref.read(activeTabProvider.notifier).setTab('Students');
              },
            ),
            if (isAdmin)
              StatCard(
                title: 'Active Users',
                value: stats.activeUsers.toString(),
                icon: Icons.group,
                iconColor: Colors.blue,
                isSquare: isSquare,
                onTap: () {
                  ref.invalidate(usersProvider);
                  ref.read(activeTabProvider.notifier).setTab('Users');
                },
              ),
            StatCard(
              title: 'Complete Docs',
              value: stats.completedDocuments.toString(),
              icon: Icons.fact_check_rounded,
              iconColor: AppColors.primaryGreen,
              isSquare: isSquare,
              onTap: () {
                ref.invalidate(foldersProvider);
                ref.invalidate(documentPageProvider);
                ref.read(activeTabProvider.notifier).setTab('Documents');
              },
            ),
            StatCard(
              title: 'Missing Docs',
              value: stats.missingDocuments.toString(),
              icon: Icons.assignment_late_rounded,
              iconColor: Colors.orange,
              isSquare: isSquare,
              onTap: () {
                ref.invalidate(foldersProvider);
                ref.invalidate(documentPageProvider);
                ref.read(activeTabProvider.notifier).setTab('Documents');
              },
            ),
          ],
        );
      },
    );
  }

  // ── CUSTOMIZABLE CARD GRID ───────────────────────────────────────────────
  Widget _buildCardGrid({
    required BuildContext context,
    required List<DashboardCardConfig> cards,
    required DashboardData data,
    required UserModel? user,
    required bool isCustomizing,
    required DashboardLayoutNotifier layoutNotifier,
  }) {
    if (cards.isEmpty) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(40),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurfaceCard : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
          ),
        ),
        child: Column(
          children: [
            const Icon(
              Icons.dashboard_customize_outlined,
              size: 48,
              color: Colors.grey,
            ),
            const SizedBox(height: 12),
            Text(
              'All dashboard cards are currently hidden.',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Click below to restore all cards to default layout.',
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => layoutNotifier.resetToDefault(),
              icon: const Icon(Icons.restart_alt_rounded, size: 16),
              label: const Text('Reset to Default Layout'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryGreen,
              ),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 800;
        const double spacing = 20.0;

        Widget buildWrappedCard(int index) {
          final cfg = cards[index];
          return CustomizableDashboardCard(
            config: cfg,
            isCustomizing: isCustomizing,
            isFirst: index == 0,
            isLast: index == cards.length - 1,
            onMoveUp: () => layoutNotifier.moveCard(cfg.id, -1),
            onMoveDown: () => layoutNotifier.moveCard(cfg.id, 1),
            onSpanChanged: (span) => layoutNotifier.setCardSpan(cfg.id, span),
            onHide: () => layoutNotifier.toggleCardVisibility(
              cfg.id,
              isVisible: false,
            ),
            onReorder: (draggedId, targetId) =>
                layoutNotifier.reorderCards(draggedId, targetId),
            child: _buildDashboardCard(cfg, data, user),
          );
        }

        if (!isDesktop) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (int i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(height: spacing),
                buildWrappedCard(i),
              ],
            ],
          );
        }

        final rows = <Widget>[];
        int i = 0;
        while (i < cards.length) {
          if (rows.isNotEmpty) {
            rows.add(const SizedBox(height: spacing));
          }

          if (cards[i].colSpan == 6 &&
              i + 1 < cards.length &&
              cards[i + 1].colSpan == 6) {
            rows.add(
              _EqualHeightRow(
                spacing: spacing,
                children: [
                  buildWrappedCard(i),
                  buildWrappedCard(i + 1),
                ],
              ),
            );
            i += 2;
          } else {
            rows.add(
              SizedBox(
                width: constraints.maxWidth,
                child: buildWrappedCard(i),
              ),
            );
            i += 1;
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }

  Widget _buildDashboardCard(
    DashboardCardConfig card,
    DashboardData data,
    UserModel? user,
  ) {
    switch (card.id) {
      case 'stats':
        return _buildStatGrid(data.stats, user);
      case 'needs_attention':
        return const NeedsAttentionCard();
      case 'kpi_digitalization':
        return const DigitalizationProgressKpiCard();
      case 'kpi_status':
        return const StatusDistributionKpiCard();
      case 'kpi_doc_types':
        return const DocTypeBreakdownKpiCard();
      case 'kpi_upload_trend':
        return const UploadTrendKpiCard();
      case 'kpi_storage':
        return const StorageAnalyticsKpiCard();
      case 'kpis':
        if (user?.role == 'teacher') return const SizedBox.shrink();
        return const DashboardKpisSection();
      case 'recent_activity':
        return const RecentActivityFeed();
      default:
        return const SizedBox.shrink();
    }
  }
}

/// Lays out children in equal-width columns and stretches every child to match
/// the tallest child in the row using standard two-pass layout (safe with
/// `LayoutBuilder`, `ListView`, and charts—unlike `IntrinsicHeight`).
class _EqualHeightRow extends MultiChildRenderObjectWidget {
  final double spacing;

  const _EqualHeightRow({
    required this.spacing,
    required super.children,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderEqualHeightRow(spacing: spacing);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderEqualHeightRow renderObject,
  ) {
    renderObject.spacing = spacing;
  }
}

class _EqualHeightRowParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderEqualHeightRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _EqualHeightRowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _EqualHeightRowParentData> {
  _RenderEqualHeightRow({required double spacing}) : _spacing = spacing;

  double _spacing;
  double get spacing => _spacing;
  set spacing(double value) {
    if (_spacing == value) return;
    _spacing = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _EqualHeightRowParentData) {
      child.parentData = _EqualHeightRowParentData();
    }
  }

  @override
  void performLayout() {
    final count = childCount;
    if (count == 0) {
      size = constraints.smallest;
      return;
    }

    final totalWidth = constraints.maxWidth;
    final colWidth = math.max(
      0.0,
      (totalWidth - _spacing * (count - 1)) / count,
    );
    final measureConstraints = BoxConstraints(
      minWidth: colWidth,
      maxWidth: colWidth,
      minHeight: 0,
      maxHeight: double.infinity,
    );

    // Pass 1: measure natural heights at column width
    double maxHeight = 0;
    RenderBox? child = firstChild;
    while (child != null) {
      child.layout(measureConstraints, parentUsesSize: true);
      if (child.size.height > maxHeight) {
        maxHeight = child.size.height;
      }
      child = childAfter(child);
    }

    // Pass 2: stretch shorter children to match the tallest child and position
    final tightConstraints = BoxConstraints.tightFor(
      width: colWidth,
      height: maxHeight,
    );
    double dx = 0;
    child = firstChild;
    while (child != null) {
      if ((child.size.height - maxHeight).abs() > 0.5) {
        child.layout(tightConstraints, parentUsesSize: true);
      }
      final parentData = child.parentData! as _EqualHeightRowParentData;
      parentData.offset = Offset(dx, 0);
      dx += colWidth + _spacing;
      child = childAfter(child);
    }

    size = constraints.constrain(Size(totalWidth, maxHeight));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    defaultPaint(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return defaultHitTestChildren(result, position: position);
  }
}
