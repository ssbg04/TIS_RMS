import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/services/haptic_service.dart';
import '../../../../core/utils/validators.dart';
import '../../../../domain/entities/dashboard_models.dart';
import '../../../../domain/entities/setup_models.dart';
import '../../../../domain/entities/system_user.dart';
import '../../../providers/activity_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/setup_provider.dart';
import '../../../providers/users_provider.dart';
import '../../../shared/dialogs/confirm_dialog.dart';
import '../../../shared/dialogs/error_dialog.dart';
import '../../../shared/dialogs/success_dialog.dart';
import '../../../shared/inputs/app_text_field.dart';
import '../../../shared/widgets/adaptive_side_sheet.dart';
import '../../../shared/widgets/app_button_loader.dart';
import '../../../shared/widgets/user_avatar.dart';
import 'section_roster_pane.dart';

class UserProfileSheet extends ConsumerStatefulWidget {
  final SystemUser user;
  final bool initialEditMode;
  final void Function(SystemUser)? onResetPassword;
  final void Function(SystemUser)? onToggleStatus;

  const UserProfileSheet({
    super.key,
    required this.user,
    this.initialEditMode = false,
    this.onResetPassword,
    this.onToggleStatus,
  });

  @override
  ConsumerState<UserProfileSheet> createState() => _UserProfileSheetState();
}

class _UserProfileSheetState extends ConsumerState<UserProfileSheet> {
  late SystemUser _currentUser;
  late bool _isEditing;
  int _activeTab = 0; // 0 = Profile, 1 = Activity

  late final TextEditingController _firstNameCtrl;
  late final TextEditingController _middleNameCtrl;
  late final TextEditingController _lastNameCtrl;
  late final TextEditingController _extCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _phoneCtrl;
  late String _selectedRole;

  final _formKey = GlobalKey<FormState>();
  bool _isSaving = false;
  SectionModel? _selectedSection;

  final Map<int, Future<PaginatedUserHistory>> _activityFutures = {};
  OverlayEntry? _copyToastEntry;
  Timer? _copyToastTimer;

  @override
  void initState() {
    super.initState();
    _currentUser = widget.user;
    _isEditing = widget.initialEditMode;
    _firstNameCtrl = TextEditingController(text: _currentUser.firstName);
    _middleNameCtrl =
        TextEditingController(text: _currentUser.middleName ?? '');
    _lastNameCtrl = TextEditingController(text: _currentUser.lastName);
    _extCtrl = TextEditingController(text: _currentUser.extension ?? '');
    _emailCtrl = TextEditingController(text: _currentUser.email ?? '');
    _phoneCtrl = TextEditingController(text: _currentUser.phone ?? '');
    _selectedRole = _currentUser.role;

    for (final ctrl in [
      _firstNameCtrl,
      _middleNameCtrl,
      _lastNameCtrl,
      _extCtrl,
      _emailCtrl,
      _phoneCtrl,
    ]) {
      ctrl.addListener(_onFormFieldChanged);
    }
  }

  @override
  void dispose() {
    _removeCopyToast();
    for (final ctrl in [
      _firstNameCtrl,
      _middleNameCtrl,
      _lastNameCtrl,
      _extCtrl,
      _emailCtrl,
      _phoneCtrl,
    ]) {
      ctrl.removeListener(_onFormFieldChanged);
      ctrl.dispose();
    }
    super.dispose();
  }

  void _onFormFieldChanged() {
    if (_isEditing && mounted) {
      setState(() {});
    }
  }

  bool get _isDirty {
    return _firstNameCtrl.text.trim() != _currentUser.firstName.trim() ||
        _middleNameCtrl.text.trim() != (_currentUser.middleName ?? '').trim() ||
        _lastNameCtrl.text.trim() != _currentUser.lastName.trim() ||
        _extCtrl.text.trim() != (_currentUser.extension ?? '').trim() ||
        _emailCtrl.text.trim() != (_currentUser.email ?? '').trim() ||
        _phoneCtrl.text.trim() != (_currentUser.phone ?? '').trim() ||
        _selectedRole != _currentUser.role;
  }

  void _resetFormValues() {
    _firstNameCtrl.text = _currentUser.firstName;
    _middleNameCtrl.text = _currentUser.middleName ?? '';
    _lastNameCtrl.text = _currentUser.lastName;
    _extCtrl.text = _currentUser.extension ?? '';
    _emailCtrl.text = _currentUser.email ?? '';
    _phoneCtrl.text = _currentUser.phone ?? '';
    _selectedRole = _currentUser.role;
  }

  Future<PaginatedUserHistory> _getActivityFuture(SystemUser user) {
    return _activityFutures.putIfAbsent(
      user.id,
      () => ref.read(activityRepositoryProvider).getUserHistory(
            page: 1,
            limit: 10,
            search: user.username,
          ),
    );
  }

  void _refreshActivity() {
    setState(() {
      _activityFutures.remove(_currentUser.id);
    });
  }

  void _openSectionPane(SectionModel section) {
    HapticService.light();
    final canSplit = isInsideAdaptiveSideSheet(context) &&
        MediaQuery.sizeOf(context).width >= 960;
    if (!canSplit) {
      showSectionRosterDialog(
        context,
        section: section,
        teacherName: _currentUser.fullName,
      );
      return;
    }

    if (_selectedSection?.id == section.id) {
      _closeSectionPane();
      return;
    }

    setState(() => _selectedSection = section);
    setAdaptiveSideSheetWidth(
      context,
      (MediaQuery.sizeOf(context).width - 72.0).clamp(900.0, 1080.0),
    );
  }

  void _closeSectionPane() {
    if (_selectedSection == null) return;
    setState(() => _selectedSection = null);
    setAdaptiveSideSheetWidth(context, null);
  }

  Future<void> _openAvatarPicker() async {
    HapticService.light();
    final userId = _currentUser.id;
    final result = await AvatarPickerDialog.show(
      context,
      initials: _currentUser.initials,
      currentAvatarUrl: _currentUser.avatarUrl,
      onUploadFile: (file) => ref
          .read(usersProvider.notifier)
          .updateUserAvatarFile(userId, file),
      onSelectPreset: (presetId) => ref
          .read(usersProvider.notifier)
          .setUserAvatarPreset(userId, presetId),
      onRemove: () =>
          ref.read(usersProvider.notifier).removeUserAvatar(userId),
    );
    if (!mounted || result == null) return;

    final newUrl = result.trim().isEmpty ? null : result;
    setState(() {
      _currentUser = _currentUser.copyWith(
        avatarUrl: newUrl,
        clearAvatar: newUrl == null,
      );
    });
    _refreshActivity();

    if (userId == ref.read(authProvider).valueOrNull?.id) {
      await ref.read(authProvider.notifier).refreshUser();
      ref.invalidate(profileProvider);
    }
  }

  void _startEditing() {
    HapticService.light();
    _closeSectionPane();
    setState(() {
      _resetFormValues();
      _isEditing = true;
    });
  }

  Future<bool> _confirmDiscardChanges() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Discard Unsaved Changes?',
      message:
          'You have unsaved edits to ${_currentUser.fullName}\'s profile. Discard them?',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep Editing',
      isDanger: true,
    );
    return confirmed == true;
  }

  Future<void> _handleClose() async {
    if (_isEditing && _isDirty) {
      final discard = await _confirmDiscardChanges();
      if (!discard || !mounted) return;
    }
    if (mounted) {
      Navigator.of(context).pop(false);
    }
  }

  Future<void> _cancelEditing() async {
    HapticService.light();
    if (_isDirty) {
      final discard = await _confirmDiscardChanges();
      if (!discard || !mounted) return;
    }
    if (widget.initialEditMode) {
      if (mounted) Navigator.of(context).pop(false);
    } else {
      setState(() {
        _resetFormValues();
        _isEditing = false;
      });
    }
  }

  void _switchUser(SystemUser nextUser) {
    HapticService.light();
    _closeSectionPane();
    setState(() {
      _currentUser = nextUser;
      _resetFormValues();
    });
  }

  void _removeCopyToast() {
    _copyToastTimer?.cancel();
    _copyToastTimer = null;
    if (_copyToastEntry != null) {
      if (_copyToastEntry!.mounted) {
        _copyToastEntry!.remove();
      }
      _copyToastEntry = null;
    }
  }

  Future<void> _copyToClipboard(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    HapticService.light();
    if (!mounted) return;

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _removeCopyToast();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    _copyToastEntry = OverlayEntry(
      builder: (ctx) => Positioned(
        left: 20,
        right: 20,
        bottom: MediaQuery.of(ctx).padding.bottom + 24,
        child: IgnorePointer(
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.darkSurfaceCard
                      : const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isDark
                        ? AppColors.darkBorder
                        : Colors.white.withValues(alpha: 0.12),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 16,
                      color: AppColors.primaryGreen,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '$label copied to clipboard',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: Colors.white,
                        ),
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

    overlay.insert(_copyToastEntry!);
    _copyToastTimer = Timer(const Duration(milliseconds: 1600), () {
      _removeCopyToast();
    });
  }

  Future<void> _handleSave() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _isSaving = true);

    try {
      final email = _emailCtrl.text.trim();
      if (email.isNotEmpty && email != _currentUser.email) {
        final validation =
            await ref.read(usersProvider.notifier).validateEmail(email);
        if (validation['valid'] == false) {
          final reason = validation['reason']?.toString() ??
              'Invalid or undeliverable email address';
          if (!mounted) return;
          showErrorDialog(
            context,
            'Invalid Email Address',
            'The email address "$email" failed verification: $reason.\nPlease enter a valid, active email address.',
          );
          return;
        }
      }

      final notifier = ref.read(usersProvider.notifier);
      await notifier.updateUser(
        id: _currentUser.id,
        firstName: _firstNameCtrl.text.trim(),
        middleName: _middleNameCtrl.text.trim(),
        lastName: _lastNameCtrl.text.trim(),
        extension: _extCtrl.text.trim(),
        role: _selectedRole,
        email: _emailCtrl.text.trim(),
        phone: _phoneCtrl.text.trim(),
      );

      if (!mounted) return;

      final updatedUser = _currentUser.copyWith(
        firstName: _firstNameCtrl.text.trim(),
        middleName: _middleNameCtrl.text.trim(),
        lastName: _lastNameCtrl.text.trim(),
        extension: _extCtrl.text.trim(),
        role: _selectedRole,
        email: _emailCtrl.text.trim(),
        phone: _phoneCtrl.text.trim(),
      );

      setState(() {
        _currentUser = updatedUser;
        _isEditing = false;
        _activityFutures.remove(_currentUser.id);
      });

      HapticService.success();
      showSuccessDialog(
        context,
        title: 'User Updated',
        message: 'User updated successfully!',
      );

      if (widget.initialEditMode) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(
        context,
        'Update Failed',
        e.toString().replaceAll('Exception: ', ''),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  // ── Formatting helpers ─────────────────────────────────────────────────────

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  String _formatTimestamp12H(String? raw, {String emptyFallback = '—'}) {
    if (raw == null || raw.trim().isEmpty) return emptyFallback;
    final trimmed = raw.trim();
    // Normalize SQLite "YYYY-MM-DD HH:MM:SS" to ISO-8601 for DateTime.tryParse
    final normalized = trimmed.contains('T')
        ? trimmed
        : trimmed.replaceFirst(' ', 'T');
    final parsed = DateTime.tryParse(normalized);
    if (parsed == null) return trimmed;
    final local = parsed.isUtc ? parsed.toLocal() : parsed;
    final month = _months[local.month - 1];
    final day = local.day;
    final year = local.year;
    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '$month $day, $year • $hour12:$minute $period';
  }

  Color _roleColor(String role) {
    if (role.toLowerCase() == 'admin') return Colors.blue;
    return AppColors.primaryGreen;
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceBg =
        isDark ? AppColors.darkSurfaceCard : AppColors.surfaceWhite;
    final inSideSheet = isInsideAdaptiveSideSheet(context);

    final authUser = ref.watch(authProvider).valueOrNull;
    final usersList = ref.watch(usersProvider).valueOrNull ?? const <SystemUser>[];
    final isSelf = _currentUser.id == authUser?.id;
    final canToggle = !isSelf;

    // Keep _currentUser fresh if the usersProvider list refreshes while viewing
    if (!_isEditing && usersList.isNotEmpty) {
      final match = usersList.where((u) => u.id == _currentUser.id);
      if (match.isNotEmpty) {
        _currentUser = match.first;
      }
    }

    final sheetContent = Column(
      mainAxisSize: MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(isDark),
        if (!_isEditing) _buildTabBar(isDark),
        Expanded(
          child: _isEditing
              ? _buildEditBody(isDark, isSelf)
              : (_activeTab == 0
                  ? _buildProfileTab(isDark, canToggle)
                  : _buildActivityTab(isDark)),
        ),
        _isEditing
            ? _buildEditFooter(isDark)
            : _buildViewFooter(isDark, usersList),
      ],
    );

    if (inSideSheet) {
      final showSplitPane = _selectedSection != null &&
          MediaQuery.sizeOf(context).width >= 960 &&
          !_isEditing;
      if (showSplitPane) {
        final dividerCol =
            isDark ? AppColors.darkBorder : const Color(0xFFE5E7EB);
        return ColoredBox(
          color: surfaceBg,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SectionRosterPane(
                  key: ValueKey(_selectedSection!.id),
                  section: _selectedSection!,
                  teacherName: _currentUser.fullName,
                  onClose: _closeSectionPane,
                ),
              ),
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: dividerCol,
              ),
              SizedBox(
                width: 480,
                child: sheetContent,
              ),
            ],
          ),
        );
      }

      return ColoredBox(
        color: surfaceBg,
        child: sheetContent,
      );
    }

    final screenH = MediaQuery.sizeOf(context).height;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: screenH * 0.90,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Material(
            color: surfaceBg,
            child: sheetContent,
          ),
        ),
      ),
    );
  }

  // ── 1. Green Header ────────────────────────────────────────────────────────

  Widget _buildHeader(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      color: AppColors.primaryGreen,
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(
              _isEditing ? Icons.edit_outlined : Icons.person_outline,
              color: Colors.white,
              size: 19,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _isEditing ? 'Edit User Profile' : 'User Profile',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          ),
          IconButton(
            onPressed: _handleClose,
            tooltip: 'Close',
            visualDensity: VisualDensity.compact,
            splashRadius: 18,
            icon: const Icon(
              Icons.close_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }

  // ── 2. Segmented 2-Tab Switcher (View Mode) ────────────────────────────────

  Widget _buildTabBar(bool isDark) {
    final bg = isDark ? AppColors.darkPageBackground : const Color(0xFFF3F5F4);
    final pillTrack = isDark ? AppColors.darkSurface2 : const Color(0xFFE5EAE7);
    final activeBg = isDark ? AppColors.darkSurfaceCard : Colors.white;
    final activeText =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final inactiveText =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;
    final borderCol = isDark ? AppColors.darkBorder : Colors.grey.shade200;

    Widget tabButton({
      required int index,
      required IconData icon,
      required String label,
    }) {
      final selected = _activeTab == index;
      return Expanded(
        child: GestureDetector(
          onTap: () {
            if (_activeTab != index) {
              HapticService.light();
              setState(() => _activeTab = index);
            }
          },
          child: AnimatedContainer(
            duration: AppSizes.durationFast,
            curve: Curves.easeOut,
            height: 34,
            decoration: BoxDecoration(
              color: selected ? activeBg : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: selected
                  ? Border.all(
                      color: isDark
                          ? AppColors.darkBorder
                          : Colors.black.withValues(alpha: 0.06),
                    )
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 15,
                  color: selected
                      ? (isDark
                          ? AppColors.primaryGreenLight
                          : AppColors.primaryGreen)
                      : inactiveText,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? activeText : inactiveText,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: bg,
        border: Border(bottom: BorderSide(color: borderCol)),
      ),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: pillTrack,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            tabButton(index: 0, icon: Icons.badge_outlined, label: 'Profile'),
            const SizedBox(width: 4),
            tabButton(
              index: 1,
              icon: Icons.history_rounded,
              label: 'Activity',
            ),
          ],
        ),
      ),
    );
  }

  // ── 3. Profile Tab (View Mode) ─────────────────────────────────────────────

  Widget _buildProfileTab(bool isDark, bool canToggle) {
    final isTeacher = _currentUser.role.toLowerCase() == 'teacher';
    final hasReset = widget.onResetPassword != null;
    final hasToggle = widget.onToggleStatus != null && canToggle;

    return SelectionArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeroIdentityCard(isDark),
            const SizedBox(height: 14),
            _buildContactCard(isDark),
            if (isTeacher) ...[
              const SizedBox(height: 14),
              _buildAssignedSectionsCard(isDark),
            ],
            const SizedBox(height: 14),
            _buildAccountSecurityCard(isDark),
            if (hasReset || hasToggle) ...[
              const SizedBox(height: 14),
              _buildSecurityActionsRow(
                isDark: isDark,
                showReset: hasReset,
                showToggle: hasToggle,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionCard({
    required bool isDark,
    String? title,
    IconData? titleIcon,
    Widget? trailing,
    required Widget child,
  }) {
    final cardBg = isDark ? AppColors.darkSurface2 : Colors.white;
    final borderCol = isDark ? AppColors.darkBorder : const Color(0xFFE5E7EB);
    final titleColor =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderCol),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Row(
              children: [
                if (titleIcon != null) ...[
                  Icon(titleIcon, size: 15, color: titleColor),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    title.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: titleColor,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 10),
          ],
          child,
        ],
      ),
    );
  }

  Widget _buildHeroIdentityCard(bool isDark) {
    final roleCol = _roleColor(_currentUser.role);
    final cardBg = isDark ? AppColors.darkSurface2 : const Color(0xFFF9FBFA);
    final borderCol = isDark ? AppColors.darkBorder : const Color(0xFFE5E7EB);
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderCol),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Tooltip(
            message: 'Change profile picture',
            child: UserAvatar(
              avatarUrl: _currentUser.avatarUrl,
              initials: _currentUser.initials,
              radius: 28,
              backgroundColor: roleCol.withValues(alpha: isDark ? 0.22 : 0.14),
              textColor: isDark && _currentUser.role.toLowerCase() != 'admin'
                  ? AppColors.primaryGreenLight
                  : roleCol,
              showEditBadge: true,
              onTap: _openAvatarPicker,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _currentUser.fullName,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    // 1-click copyable @username chip
                    Tooltip(
                      message: 'Copy username',
                      child: InkWell(
                        onTap: () =>
                            _copyToClipboard('Username', _currentUser.username),
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.darkSurfaceCard
                                : Colors.white,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: borderCol),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '@${_currentUser.username}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: textSecondary,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.copy_rounded,
                                size: 12,
                                color: textSecondary.withValues(alpha: 0.75),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // Role badge
                    _buildBadgePill(
                      label:
                          _currentUser.role.toUpperCase().replaceAll('_', ' '),
                      color: isDark && _currentUser.role.toLowerCase() != 'admin'
                          ? AppColors.primaryGreenLight
                          : roleCol,
                    ),
                    // Active/Inactive pill
                    _buildBadgePill(
                      label: _currentUser.isActive ? 'Active' : 'Inactive',
                      color: _currentUser.isActive
                          ? (isDark
                              ? AppColors.primaryGreenLight
                              : Colors.green.shade700)
                          : (isDark
                              ? AppColors.darkTextMuted
                              : Colors.grey.shade600),
                      showDot: true,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBadgePill({
    required String label,
    required Color color,
    bool showDot = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContactCard(bool isDark) {
    final email = _currentUser.email?.trim() ?? '';
    final phone = _currentUser.phone?.trim() ?? '';

    return _sectionCard(
      isDark: isDark,
      title: 'Contact Information',
      titleIcon: Icons.contact_mail_outlined,
      child: Column(
        children: [
          _buildCopyableRow(
            isDark: isDark,
            icon: Icons.email_outlined,
            label: 'Email Address',
            value: email.isNotEmpty ? email : '-',
            copyValue: email.isNotEmpty ? email : null,
            copyLabel: 'Email',
          ),
          Divider(
            height: 18,
            color: isDark ? AppColors.darkBorder : const Color(0xFFECEFF1),
          ),
          _buildCopyableRow(
            isDark: isDark,
            icon: Icons.phone_outlined,
            label: 'Phone Number',
            value: phone.isNotEmpty ? phone : '-',
            copyValue: phone.isNotEmpty ? phone : null,
            copyLabel: 'Phone number',
          ),
        ],
      ),
    );
  }

  Widget _buildCopyableRow({
    required bool isDark,
    required IconData icon,
    required String label,
    required String value,
    required String? copyValue,
    required String copyLabel,
  }) {
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;

    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: (isDark ? AppColors.darkSurfaceCard : const Color(0xFFF3F4F6)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 16, color: textSecondary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: textSecondary,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                value,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: copyValue != null
                      ? textPrimary
                      : textSecondary.withValues(alpha: 0.7),
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        if (copyValue != null)
          Tooltip(
            message: 'Copy $copyLabel',
            child: InkWell(
              onTap: () => _copyToClipboard(copyLabel, copyValue),
              borderRadius: BorderRadius.circular(7),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.darkSurfaceCard
                      : const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: isDark ? AppColors.darkBorder : Colors.grey.shade300,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.copy_rounded, size: 13, color: textSecondary),
                    const SizedBox(width: 4),
                    Text(
                      'Copy',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildAssignedSectionsCard(bool isDark) {
    final sectionsAsync = ref.watch(teacherSectionsProvider(_currentUser.id));
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;
    final green =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;

    return _sectionCard(
      isDark: isDark,
      title: 'Assigned Sections',
      titleIcon: Icons.class_outlined,
      child: sectionsAsync.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 8),
              Text('Loading sections...', style: TextStyle(fontSize: 12.5)),
            ],
          ),
        ),
        error: (_, _) => Text(
          'Unable to load assigned sections',
          style: TextStyle(
            fontSize: 12.5,
            color: isDark ? Colors.red.shade300 : Colors.red.shade700,
          ),
        ),
        data: (List<SectionModel> sections) {
          if (sections.isEmpty) {
            return Text(
              'No sections assigned',
              style: TextStyle(
                fontSize: 13,
                fontStyle: FontStyle.italic,
                color: textSecondary,
              ),
            );
          }
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: sections.map((section) {
              final isSelected = _selectedSection?.id == section.id;
              final bgColor = isSelected
                  ? AppColors.primaryGreen
                  : green.withValues(alpha: isDark ? 0.16 : 0.10);
              final fgColor = isSelected ? Colors.white : green;
              final borderColor = isSelected
                  ? AppColors.primaryGreen
                  : green.withValues(alpha: 0.30);

              return Tooltip(
                message: 'View section roster',
                child: Material(
                  color: bgColor,
                  shape: StadiumBorder(
                    side: BorderSide(color: borderColor),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _openSectionPane(section),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.school_outlined,
                            size: 13,
                            color: fgColor,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Grade ${section.gradeLevel} - ${section.name}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: fgColor,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            isSelected
                                ? Icons.chevron_left_rounded
                                : Icons.open_in_new_rounded,
                            size: isSelected ? 15 : 12,
                            color: fgColor.withValues(
                              alpha: isSelected ? 1.0 : 0.8,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          );
        },
      ),
    );
  }

  Widget _buildAccountSecurityCard(bool isDark) {
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;
    final dividerCol = isDark ? AppColors.darkBorder : const Color(0xFFECEFF1);

    final twoFactorEnabled = _currentUser.twoFactorEnabled;
    final twoFactorMethod = _currentUser.twoFactorMethod?.toLowerCase();
    final String twoFaLabel;
    final Color twoFaColor;
    if (twoFactorEnabled || twoFactorMethod != null) {
      if (twoFactorMethod == 'totp') {
        twoFaLabel = 'Enabled (Authenticator)';
      } else if (twoFactorMethod == 'email') {
        twoFaLabel = 'Enabled (Email OTP)';
      } else {
        twoFaLabel = 'Enabled';
      }
      twoFaColor =
          isDark ? AppColors.primaryGreenLight : Colors.green.shade700;
    } else {
      twoFaLabel = 'Off';
      twoFaColor = isDark ? AppColors.darkTextMuted : Colors.grey.shade600;
    }

    final addedByText = (_currentUser.addedByName != null &&
            _currentUser.addedByName!.trim().isNotEmpty)
        ? (_currentUser.addedByUsername != null &&
                _currentUser.addedByUsername!.trim().isNotEmpty
            ? '${_currentUser.addedByName} (@${_currentUser.addedByUsername})'
            : _currentUser.addedByName!)
        : 'System';

    Widget infoRow({
      required String label,
      required Widget trailing,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: textSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: trailing,
              ),
            ),
          ],
        ),
      );
    }

    return _sectionCard(
      isDark: isDark,
      title: 'Account & Security',
      titleIcon: Icons.shield_outlined,
      child: Column(
        children: [
          infoRow(
            label: 'Date Joined',
            trailing: Text(
              _formatTimestamp12H(_currentUser.createdAt),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: textPrimary,
              ),
              textAlign: TextAlign.right,
            ),
          ),
          Divider(height: 8, color: dividerCol),
          infoRow(
            label: 'Last Active',
            trailing: Text(
              _formatTimestamp12H(
                _currentUser.lastLoginAt,
                emptyFallback: 'Never',
              ),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: (_currentUser.lastLoginAt?.isNotEmpty == true)
                    ? textPrimary
                    : textSecondary,
              ),
              textAlign: TextAlign.right,
            ),
          ),
          Divider(height: 8, color: dividerCol),
          infoRow(
            label: '2FA Security',
            trailing: _buildBadgePill(
              label: twoFaLabel,
              color: twoFaColor,
              showDot: twoFactorEnabled || twoFactorMethod != null,
            ),
          ),
          Divider(height: 8, color: dividerCol),
          infoRow(
            label: 'Login Access',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: _currentUser.isActive
                        ? (isDark
                            ? AppColors.primaryGreenLight
                            : AppColors.success)
                        : (isDark ? Colors.red.shade300 : Colors.red.shade600),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  _currentUser.isActive ? 'Enabled' : 'Disabled',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _currentUser.isActive
                        ? (isDark
                            ? AppColors.primaryGreenLight
                            : Colors.green.shade700)
                        : (isDark ? Colors.red.shade300 : Colors.red.shade700),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 8, color: dividerCol),
          infoRow(
            label: 'Added By',
            trailing: Text(
              addedByText,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: textPrimary,
              ),
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSecurityActionsRow({
    required bool isDark,
    required bool showReset,
    required bool showToggle,
  }) {
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final cardBg = isDark ? AppColors.darkSurface2 : Colors.white;
    final defaultBorder =
        isDark ? AppColors.darkBorder : const Color(0xFFD1D5DB);

    Widget actionTile({
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      bool isDestructive = false,
      bool isPositive = false,
    }) {
      final fg = isDestructive
          ? (isDark ? Colors.red.shade300 : Colors.red.shade700)
          : (isPositive
              ? (isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen)
              : textPrimary);
      final border = isDestructive
          ? (isDark
              ? Colors.red.withValues(alpha: 0.35)
              : Colors.red.shade200)
          : (isPositive
              ? AppColors.primaryGreen.withValues(alpha: 0.40)
              : defaultBorder);

      return Material(
        color: cardBg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: border),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        if (showReset)
          Expanded(
            child: actionTile(
              icon: Icons.lock_reset_rounded,
              label: 'Reset Password',
              onTap: () {
                HapticService.light();
                Navigator.of(context, rootNavigator: true).pop();
                widget.onResetPassword?.call(_currentUser);
              },
            ),
          ),
        if (showReset && showToggle) const SizedBox(width: 10),
        if (showToggle)
          Expanded(
            child: actionTile(
              icon: _currentUser.isActive
                  ? Icons.block_rounded
                  : Icons.check_circle_outline_rounded,
              label: _currentUser.isActive ? 'Deactivate' : 'Activate',
              isDestructive: _currentUser.isActive,
              isPositive: !_currentUser.isActive,
              onTap: () {
                HapticService.light();
                Navigator.of(context, rootNavigator: true).pop();
                widget.onToggleStatus?.call(_currentUser);
              },
            ),
          ),
      ],
    );
  }

  // ── 4. Activity Tab (View Mode) ────────────────────────────────────────────

  Widget _buildActivityTab(bool isDark) {
    final future = _getActivityFuture(_currentUser);
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;

    return SelectionArea(
      child: FutureBuilder<PaginatedUserHistory>(
        future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: AppColors.primaryGreen,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Loading recent activity...',
                  style: TextStyle(fontSize: 13, color: textSecondary),
                ),
              ],
            ),
          );
        }

        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 36,
                    color: isDark ? Colors.red.shade300 : Colors.red.shade600,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Failed to load activity',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    snapshot.error
                        .toString()
                        .replaceAll('Exception: ', ''),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: textSecondary),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _refreshActivity,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Retry'),
                  ),
                ],
              ),
            ),
          );
        }

        final entries = snapshot.data?.history ?? const <UserHistoryEntry>[];
        if (entries.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppColors.darkSurface2
                          : const Color(0xFFF3F4F6),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.history_toggle_off_rounded,
                      size: 24,
                      color: textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'No recent activity',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Account events for @${_currentUser.username} will appear here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: textSecondary),
                  ),
                ],
              ),
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: entries.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            if (index == 0) {
              return Row(
                children: [
                  Text(
                    'RECENT ACCOUNT HISTORY (${entries.length})',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: textSecondary,
                    ),
                  ),
                  const Spacer(),
                  Tooltip(
                    message: 'Refresh activity',
                    child: Semantics(
                      button: true,
                      label: 'Refresh activity',
                      child: InkWell(
                        onTap: _refreshActivity,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.refresh_rounded,
                            size: 15,
                            color: textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }
            return _buildActivityCard(isDark, entries[index - 1]);
          },
        );
      },
      ),
    );
  }

  Widget _buildActivityCard(bool isDark, UserHistoryEntry entry) {
    final cardBg = isDark ? AppColors.darkSurface2 : Colors.white;
    final borderCol = isDark ? AppColors.darkBorder : const Color(0xFFE5E7EB);
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;

    final actionLower = entry.action.toLowerCase();
    final Color badgeColor;
    final String description;
    if (actionLower.contains('creat')) {
      badgeColor =
          isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;
      description = 'Account created (${entry.role.toUpperCase()})';
    } else if (actionLower.contains('delet') ||
        actionLower.contains('deactiv')) {
      badgeColor = isDark ? Colors.red.shade300 : Colors.red.shade700;
      description = actionLower.contains('deactiv')
          ? 'Account deactivated'
          : 'Account deleted';
    } else if (actionLower.contains('activ')) {
      badgeColor =
          isDark ? AppColors.primaryGreenLight : Colors.green.shade700;
      description = 'Account activated';
    } else if (actionLower.contains('avatar')) {
      badgeColor = isDark ? Colors.purple.shade300 : Colors.purple.shade700;
      description = actionLower.contains('remov')
          ? 'Profile picture removed'
          : 'Profile picture updated';
    } else if (actionLower.contains('reset') ||
        actionLower.contains('password')) {
      badgeColor = Colors.orange;
      description = actionLower.contains('reset')
          ? 'Password reset triggered'
          : 'Password changed';
    } else if (actionLower.contains('updat') || actionLower.contains('edit')) {
      badgeColor = Colors.blue;
      description = 'Profile details updated';
    } else {
      badgeColor = isDark ? AppColors.darkTextSecondary : Colors.blueGrey;
      description =
          'Account ${entry.action.replaceAll('_', ' ').toLowerCase()}';
    }

    final detailsText = entry.details?.trim() ?? '';
    final actor = (entry.performedByName != null &&
            entry.performedByName!.trim().isNotEmpty)
        ? '${entry.performedByName} (@${entry.performedByUsername ?? ''})'
        : (entry.performedByUsername != null &&
                entry.performedByUsername!.trim().isNotEmpty
            ? '@${entry.performedByUsername}'
            : null);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderCol),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _buildBadgePill(
                label: entry.action.toUpperCase().replaceAll('_', ' '),
                color: badgeColor,
              ),
              const Spacer(),
              Text(
                _formatTimestamp12H(entry.createdAt),
                style: TextStyle(
                  fontSize: 11,
                  color: textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: textPrimary,
            ),
          ),
          if (detailsText.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              detailsText,
              style: TextStyle(
                fontSize: 12,
                color: textSecondary,
                height: 1.35,
              ),
            ),
          ],
          if (actor != null) ...[
            const SizedBox(height: 4),
            Text(
              'Performed by $actor',
              style: TextStyle(
                fontSize: 11.5,
                color: textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ── 5. Sticky Footer (View Mode) ───────────────────────────────────────────

  Widget _buildViewFooter(bool isDark, List<SystemUser> usersList) {
    final bg = isDark ? AppColors.darkPageBackground : const Color(0xFFF9FAFB);
    final borderCol = isDark ? AppColors.darkBorder : const Color(0xFFE5E7EB);
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;

    final currentIdx = usersList.indexWhere((u) => u.id == _currentUser.id);
    final total = usersList.length;
    final hasSwitcher = currentIdx >= 0 && total > 1;
    final canPrev = hasSwitcher && currentIdx > 0;
    final canNext = hasSwitcher && currentIdx < total - 1;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: borderCol)),
      ),
      child: Row(
        children: [
          if (currentIdx >= 0 && total > 0)
            Container(
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurfaceCard : Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: borderCol),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    onPressed: canPrev
                        ? () => _switchUser(usersList[currentIdx - 1])
                        : null,
                    tooltip: 'Previous user',
                    visualDensity: VisualDensity.compact,
                    constraints:
                        const BoxConstraints(minWidth: 32, minHeight: 34),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.chevron_left_rounded,
                      size: 19,
                      color: canPrev
                          ? textPrimary
                          : textSecondary.withValues(alpha: 0.35),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      '${currentIdx + 1} / $total',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: textSecondary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: canNext
                        ? () => _switchUser(usersList[currentIdx + 1])
                        : null,
                    tooltip: 'Next user',
                    visualDensity: VisualDensity.compact,
                    constraints:
                        const BoxConstraints(minWidth: 32, minHeight: 34),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.chevron_right_rounded,
                      size: 19,
                      color: canNext
                          ? textPrimary
                          : textSecondary.withValues(alpha: 0.35),
                    ),
                  ),
                ],
              ),
            ),
          const Spacer(),
          ElevatedButton.icon(
            onPressed: _startEditing,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryGreen,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: const Text(
              'Edit Profile',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  // ── 6. Edit Mode Body ──────────────────────────────────────────────────────

  Widget _buildEditBody(bool isDark, bool isSelf) {
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;
    final dirty = _isDirty;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Compact context strip
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: AppColors.primaryGreen
                    .withValues(alpha: isDark ? 0.14 : 0.08),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: AppColors.primaryGreen.withValues(alpha: 0.28),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.edit_note_rounded,
                    size: 18,
                    color: isDark
                        ? AppColors.primaryGreenLight
                        : AppColors.primaryGreen,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Editing ${_currentUser.fullName}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? AppColors.darkTextPrimary
                            : AppColors.darkGreen,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (dirty) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.amber.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        'Unsaved',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? Colors.amber.shade300
                              : Colors.amber.shade900,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Personal Information
            Text(
              'PERSONAL INFORMATION',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final stackFields = constraints.maxWidth < 340;
                final firstNameField = AppTextField(
                  label: 'First Name',
                  isRequired: true,
                  controller: _firstNameCtrl,
                  hintText: 'e.g., Juan',
                  textCapitalization: TextCapitalization.words,
                  inputFormatters: [_TitleCaseTextInputFormatter()],
                  showClearButton: true,
                  validator: (v) =>
                      AppValidators.validateRequired(v, 'First Name'),
                );
                final middleNameField = AppTextField(
                  label: 'Middle Name',
                  controller: _middleNameCtrl,
                  hintText: 'Optional',
                  textCapitalization: TextCapitalization.words,
                  inputFormatters: [_TitleCaseTextInputFormatter()],
                  showClearButton: true,
                );
                final lastNameField = AppTextField(
                  label: 'Last Name',
                  isRequired: true,
                  controller: _lastNameCtrl,
                  hintText: 'e.g., Dela Cruz',
                  textCapitalization: TextCapitalization.words,
                  inputFormatters: [_TitleCaseTextInputFormatter()],
                  showClearButton: true,
                  validator: (v) =>
                      AppValidators.validateRequired(v, 'Last Name'),
                );
                final suffixField = AppTextField(
                  label: 'Suffix',
                  controller: _extCtrl,
                  hintText: 'Jr, Sr, III',
                  textCapitalization: TextCapitalization.words,
                  inputFormatters: [_TitleCaseTextInputFormatter()],
                  showClearButton: true,
                );

                if (stackFields) {
                  return Column(
                    children: [
                      firstNameField,
                      const SizedBox(height: 12),
                      middleNameField,
                      const SizedBox(height: 12),
                      lastNameField,
                      const SizedBox(height: 12),
                      suffixField,
                    ],
                  );
                }

                return Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 3, child: firstNameField),
                        const SizedBox(width: 12),
                        Expanded(flex: 2, child: middleNameField),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 3, child: lastNameField),
                        const SizedBox(width: 12),
                        Expanded(flex: 2, child: suffixField),
                      ],
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),

            // Contact Information
            Text(
              'CONTACT INFORMATION',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            AppTextField(
              label: 'Email Address',
              isRequired: true,
              controller: _emailCtrl,
              hintText: 'name@example.com',
              prefixIcon: Icons.email_outlined,
              keyboardType: TextInputType.emailAddress,
              showClearButton: true,
              validator: (v) => AppValidators.validateEmail(v?.trim()),
            ),
            _buildEmailDomainSuggestions(),
            const SizedBox(height: 12),
            AppTextField(
              label: 'Phone Number (Optional)',
              controller: _phoneCtrl,
              hintText: '09123456789',
              prefixIcon: Icons.phone_outlined,
              keyboardType: TextInputType.phone,
              maxLength: 11,
              counterText: '',
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              showClearButton: true,
              validator: (v) => AppValidators.validatePhone(v?.trim()),
            ),
            const SizedBox(height: 18),

            // Access Role (2-card selector)
            Row(
              children: [
                Text(
                  'ACCESS ROLE',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: textSecondary,
                  ),
                ),
                if (isSelf) ...[
                  const SizedBox(width: 8),
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 13,
                    color: textSecondary,
                  ),
                  const SizedBox(width: 3),
                  Flexible(
                    child: Text(
                      'Your own role cannot be changed',
                      style: TextStyle(
                        fontSize: 11,
                        color: textSecondary,
                        fontStyle: FontStyle.italic,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            _buildRoleSelectorCards(isDark: isDark, isSelf: isSelf),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _buildEmailDomainSuggestions() {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _emailCtrl,
      builder: (context, value, _) {
        final text = value.text;
        if (!text.contains('@')) return const SizedBox.shrink();

        final parts = text.split('@');
        final domainPart = parts.length > 1 ? parts[1].toLowerCase() : '';
        const commonDomains = [
          'gmail.com',
          'yahoo.com',
          'outlook.com',
          'hotmail.com',
          'deped.gov.ph',
        ];
        final suggestions = commonDomains
            .where((d) => d.startsWith(domainPart) && d != domainPart)
            .toList();

        if (suggestions.isEmpty) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: suggestions.map((domain) {
              return ActionChip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(
                  Icons.alternate_email,
                  size: 13,
                  color: AppColors.primaryGreen,
                ),
                label: Text('@$domain', style: const TextStyle(fontSize: 11.5)),
                onPressed: () {
                  _emailCtrl.text = '${parts[0]}@$domain';
                  _emailCtrl.selection = TextSelection.fromPosition(
                    TextPosition(offset: _emailCtrl.text.length),
                  );
                },
              );
            }).toList(),
          ),
        );
      },
    );
  }

  Widget _buildRoleSelectorCards({
    required bool isDark,
    required bool isSelf,
  }) {
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;
    final idleBg = isDark ? AppColors.darkSurface2 : Colors.white;
    final idleBorder = isDark ? AppColors.darkBorder : const Color(0xFFD1D5DB);

    Widget roleCard({
      required String roleValue,
      required String title,
      required String subtitle,
      required IconData icon,
      required Color accent,
    }) {
      final selected = _selectedRole.toLowerCase() == roleValue;
      final effectiveAccent =
          isDark && roleValue == 'teacher' ? AppColors.primaryGreenLight : accent;
      final bg = selected
          ? effectiveAccent.withValues(alpha: isDark ? 0.16 : 0.08)
          : idleBg;
      final border = selected ? effectiveAccent : idleBorder;

      return Expanded(
        child: Opacity(
          opacity: isSelf && !selected ? 0.5 : 1.0,
          child: InkWell(
            onTap: isSelf
                ? null
                : () {
                    if (_selectedRole != roleValue) {
                      HapticService.light();
                      setState(() => _selectedRole = roleValue);
                    }
                  },
            borderRadius: BorderRadius.circular(10),
            child: AnimatedContainer(
              duration: AppSizes.durationFast,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: border,
                  width: selected ? 1.5 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: effectiveAccent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Icon(icon, size: 16, color: effectiveAccent),
                      ),
                      const Spacer(),
                      Icon(
                        selected
                            ? (isSelf
                                ? Icons.lock_rounded
                                : Icons.check_circle_rounded)
                            : Icons.radio_button_unchecked_rounded,
                        size: 18,
                        color: selected
                            ? effectiveAccent
                            : textSecondary.withValues(alpha: 0.45),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? effectiveAccent : textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: textSecondary,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        roleCard(
          roleValue: 'admin',
          title: 'Admin',
          subtitle: 'Full system & user access',
          icon: Icons.admin_panel_settings_outlined,
          accent: Colors.blue,
        ),
        const SizedBox(width: 10),
        roleCard(
          roleValue: 'teacher',
          title: 'Teacher',
          subtitle: 'Assigned sections only',
          icon: Icons.school_outlined,
          accent: AppColors.primaryGreen,
        ),
      ],
    );
  }

  // ── 7. Sticky Footer (Edit Mode) ───────────────────────────────────────────

  Widget _buildEditFooter(bool isDark) {
    final bg = isDark ? AppColors.darkPageBackground : const Color(0xFFF9FAFB);
    final borderCol = isDark ? AppColors.darkBorder : const Color(0xFFE5E7EB);
    final canSave = _isDirty && !_isSaving;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: borderCol)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 42,
              child: OutlinedButton(
                onPressed: _isSaving ? null : _cancelEditing,
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDark
                      ? AppColors.darkTextPrimary
                      : AppColors.textPrimary,
                  side: BorderSide(
                    color: isDark
                        ? AppColors.darkBorder
                        : const Color(0xFFCBD5E1),
                    width: 1.1,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text(
                  'Cancel',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: SizedBox(
              height: 42,
              child: ElevatedButton(
                onPressed: canSave ? _handleSave : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryGreen,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: isDark
                      ? AppColors.darkSurface2
                      : Colors.grey.shade300,
                  disabledForegroundColor: isDark
                      ? AppColors.darkTextMuted
                      : Colors.grey.shade500,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: _isSaving
                    ? const AppButtonLoader(
                        color: Colors.white,
                        size: 18,
                        strokeWidth: 2.2,
                      )
                    : const Text(
                        'Save Changes',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TitleCaseTextInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) {
      return newValue;
    }

    final text = newValue.text;
    final buffer = StringBuffer();
    bool capitalizeNext = true;

    for (int i = 0; i < text.length; i++) {
      final char = text[i];
      if (char == ' ' || char == '-' || char == '.') {
        buffer.write(char);
        capitalizeNext = true;
      } else {
        if (capitalizeNext) {
          buffer.write(char.toUpperCase());
          capitalizeNext = false;
        } else {
          buffer.write(char);
        }
      }
    }

    return TextEditingValue(
      text: buffer.toString(),
      selection: newValue.selection,
    );
  }
}
