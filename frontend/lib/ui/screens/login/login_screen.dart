import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:window_manager/window_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_sizes.dart';
import '../../shared/inputs/app_text_field.dart';
import '../../shared/widgets/app_button_loader.dart';
import '../../layouts/windows_sidebar_layout.dart';
import '../../layouts/android_bottom_nav_layout.dart';
import '../../providers/auth_provider.dart';
import 'package:frontend/ui/providers/navigation_provider.dart';
import 'package:dio/dio.dart';
import '../../shared/dialogs/disconnected_dialog.dart';
import '../../shared/dialogs/error_dialog.dart';
import '../../shared/dialogs/privacy_compliance_dialog.dart';
import '../../shared/dialogs/success_dialog.dart';
import '../../shared/widgets/app_logo.dart';
import '../../shared/widgets/holiday_greeting_banner.dart';
import '../../../core/utils/validators.dart';
import '../../../core/network/api_constants.dart';
import '../../../core/services/biometric_auth_service.dart';
import '../../shared/inputs/password_strength_indicator.dart';
import '../../shared/widgets/adaptive_side_sheet.dart';
import 'widgets/two_factor_verify_modal.dart';

class LoginScreen extends ConsumerStatefulWidget {
  final bool sessionExpired;
  const LoginScreen({super.key, this.sessionExpired = false});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> with SingleTickerProviderStateMixin {
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _rememberMe = false;
  bool _biometricSupported = false;
  DeviceAuthType _deviceAuthType = DeviceAuthType.none;
  IconData _deviceAuthIcon = Icons.fingerprint_rounded;
  bool _hasBiometricCredentials = false;
  List<String> _enrolledBiometricUsers = [];
  String? _biometricUsername;
  bool _isBiometricAuthenticating = false;
  String? _inlineError;
  bool _capsLockOn = false;
  bool _needsAdminSetup = false;
  int _setupCheckSeq = 0;

  final GlobalKey<FormState> _setupFormKey = GlobalKey<FormState>();
  final TextEditingController _setupFirstNameController =
      TextEditingController();
  final TextEditingController _setupLastNameController =
      TextEditingController();
  final TextEditingController _setupUsernameController =
      TextEditingController();
  final TextEditingController _setupEmailController = TextEditingController();
  final TextEditingController _setupPasswordController =
      TextEditingController();
  final TextEditingController _setupConfirmPasswordController =
      TextEditingController();
  bool _obscureSetupPassword = true;
  bool _obscureSetupConfirmPassword = true;

  final FocusNode _usernameFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();
  final FocusNode _setupFirstNameFocus = FocusNode();
  final FocusNode _setupLastNameFocus = FocusNode();
  final FocusNode _setupUsernameFocus = FocusNode();
  final FocusNode _setupEmailFocus = FocusNode();
  final FocusNode _setupPasswordFocus = FocusNode();
  final FocusNode _setupConfirmPasswordFocus = FocusNode();

  late AnimationController _animController;
  late Animation<double> _headerFade;
  late Animation<Offset> _headerSlide;
  late Animation<double> _cardFade;
  late Animation<Offset> _cardSlide;
  bool _hasStartedEntrance = false;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );
    _headerFade = CurvedAnimation(
      parent: _animController,
      curve: const Interval(0.0, 0.65, curve: Curves.easeOutCubic),
    );
    _headerSlide = Tween<Offset>(
      begin: const Offset(0, 0.04),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _animController,
      curve: const Interval(0.0, 0.65, curve: Curves.easeOutCubic),
    ));
    _cardFade = CurvedAnimation(
      parent: _animController,
      curve: const Interval(0.15, 1.0, curve: Curves.easeOutCubic),
    );
    _cardSlide = Tween<Offset>(
      begin: const Offset(0, 0.05),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _animController,
      curve: const Interval(0.15, 1.0, curve: Curves.easeOutCubic),
    ));

    _loadRememberMe(); // Load saved credentials on startup
    _loadBiometricStatus();
    _checkSetupStatus();
    _usernameController.addListener(_clearInlineError);
    _passwordController.addListener(_clearInlineError);
    _setupFirstNameController.addListener(_clearInlineError);
    _setupLastNameController.addListener(_clearInlineError);
    _setupUsernameController.addListener(_clearInlineError);
    _setupEmailController.addListener(_clearInlineError);
    _setupPasswordController.addListener(_clearInlineError);
    _setupConfirmPasswordController.addListener(_clearInlineError);
    _passwordFocus.addListener(_checkCapsLock);
    if (widget.sessionExpired) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        showDialog(
        context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: const Row(
              children: [
                Icon(Icons.info_outline, color: AppColors.primaryGreen),
                SizedBox(width: 8),
                Text(
                  'Session Expired',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
              ],
            ),
            content: const Text(
              'You have been logged out due to 10 minutes of inactivity.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_hasStartedEntrance) {
      _hasStartedEntrance = true;
      if (MediaQuery.disableAnimationsOf(context)) {
        _animController.value = 1.0;
      } else {
        _animController.forward();
      }
    }
  }

  void _clearInlineError() {
    if (_inlineError != null && mounted) {
      setState(() => _inlineError = null);
    }
    _checkCapsLock();
  }

  void _checkCapsLock() {
    if (kIsWeb || !(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return;
    }
    final isOn = HardwareKeyboard.instance.lockModesEnabled
        .contains(KeyboardLockMode.capsLock);
    if (isOn != _capsLockOn && mounted) {
      setState(() => _capsLockOn = isOn);
    }
  }

  // --- Added: Load saved username for Remember Me ---
  Future<void> _loadRememberMe() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey('saved_password')) {
      await prefs.remove('saved_password');
    }
    final isRemembered = prefs.getBool('rememberMe') ?? false;

    if (isRemembered && mounted) {
      setState(() {
        _rememberMe = true;
        _usernameController.text = prefs.getString('saved_username') ?? '';
      });
    }
  }

  @override
  void dispose() {
    _usernameController.removeListener(_clearInlineError);
    _passwordController.removeListener(_clearInlineError);
    _setupFirstNameController.removeListener(_clearInlineError);
    _setupLastNameController.removeListener(_clearInlineError);
    _setupUsernameController.removeListener(_clearInlineError);
    _setupEmailController.removeListener(_clearInlineError);
    _setupPasswordController.removeListener(_clearInlineError);
    _setupConfirmPasswordController.removeListener(_clearInlineError);
    _passwordFocus.removeListener(_checkCapsLock);
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    _setupFirstNameFocus.dispose();
    _setupLastNameFocus.dispose();
    _setupUsernameFocus.dispose();
    _setupEmailFocus.dispose();
    _setupPasswordFocus.dispose();
    _setupConfirmPasswordFocus.dispose();
    _animController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _setupFirstNameController.dispose();
    _setupLastNameController.dispose();
    _setupUsernameController.dispose();
    _setupEmailController.dispose();
    _setupPasswordController.dispose();
    _setupConfirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _checkSetupStatus() async {
    final seq = ++_setupCheckSeq;
    final needsSetup =
        await ref.read(authRepositoryProvider).checkNeedsAdminSetup();
    if (!mounted || seq != _setupCheckSeq) return;
    if (needsSetup != _needsAdminSetup) {
      setState(() {
        _needsAdminSetup = needsSetup;
        _inlineError = null;
      });
    }
  }

  Future<void> _handleCreateInitialAdmin() async {
    if (ref.read(authProvider).isLoading) return;
    if (!(_setupFormKey.currentState?.validate() ?? false)) return;

    if (_inlineError != null) {
      setState(() => _inlineError = null);
    }

    final firstName = _setupFirstNameController.text.trim();
    final lastName = _setupLastNameController.text.trim();
    final username = _setupUsernameController.text.trim();
    final email = _setupEmailController.text.trim();
    final password = _setupPasswordController.text;

    try {
      await ref.read(authProvider.notifier).createInitialAdmin(
            firstName: firstName,
            lastName: lastName,
            username: username,
            email: email.isEmpty ? null : email,
            password: password,
          );

      if (!mounted) return;
      TextInput.finishAutofillContext(shouldSave: true);
      FocusScope.of(context).unfocus();

      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('rememberMe', true);
      await prefs.setString('saved_username', username);

      ref.read(pendingBiometricPromptUsernameProvider.notifier).state =
          username;
      if (mounted) _navigateToHome();
    } catch (_) {
      if (!mounted) return;
      FocusScope.of(context).unfocus();
      _showLoginError();
    }
  }

  Future<void> _loadBiometricStatus() async {
    final authType = await BiometricAuthService.getAuthType();
    if (authType == DeviceAuthType.none || !mounted) return;
    final authIcon = await BiometricAuthService.getAuthIcon();
    final enrolled = await BiometricAuthService.getEnrolledUsernames();
    final lastUser = await BiometricAuthService.getLastUsername();
    if (!mounted) return;
    setState(() {
      _biometricSupported = true;
      _deviceAuthType = authType;
      _deviceAuthIcon = authIcon;
      _enrolledBiometricUsers = enrolled;
      _hasBiometricCredentials = enrolled.isNotEmpty;
      _biometricUsername = (lastUser != null && enrolled.contains(lastUser))
          ? lastUser
          : (enrolled.isNotEmpty ? enrolled.first : null);
    });
  }

  void _navigateToHome() {
    if (!mounted) return;
    final user = ref.read(authProvider).value;
    final isDesktop = MediaQuery.of(context).size.width >= 800;
    ref.read(activeTabProvider.notifier).setTab('Dashboard');

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => isDesktop
            ? WindowsSidebarLayout(userRole: user!.role)
            : AndroidBottomNavLayout(userRole: user!.role),
      ),
    );
  }

  void _showLoginError() {
    final rawError = ref.read(authProvider).error;
    final errorStr = rawError?.toString().toLowerCase() ?? '';
    final isConnectionIssue = (rawError is DioException &&
            (rawError.type == DioExceptionType.connectionError ||
                rawError.type == DioExceptionType.connectionTimeout ||
                rawError.type == DioExceptionType.receiveTimeout)) ||
        errorStr.contains('socketexception') ||
        errorStr.contains('connection refused') ||
        errorStr.contains('network is unreachable') ||
        errorStr.contains('failed host lookup') ||
        errorStr.contains('connection closed') ||
        errorStr.contains('handshake');

    if (isConnectionIssue) {
      DisconnectedDialog.show(context);
      return;
    }
    final cleanMessage = ApiConstants.extractErrorMessage(
      rawError,
      'Failed to log in. Please check your credentials.',
    );
    if (mounted) {
      setState(() => _inlineError = cleanMessage);
    }
  }

  Future<void> _handleBiometricLogin() async {
    if (_isBiometricAuthenticating) return;

    final typedUser = _usernameController.text.trim();
    String? targetUser;

    if (typedUser.isNotEmpty) {
      final hasCreds =
          await BiometricAuthService.hasSavedCredentialsFor(typedUser);
      if (!hasCreds) {
        final isBio = _deviceAuthType == DeviceAuthType.biometric;
        setState(() {
          _inlineError = isBio
              ? '@$typedUser has not enabled biometric sign-in on this device. Please enter your password.'
              : '@$typedUser has not enabled Device Lock sign-in on this device. Please enter your password.';
        });
        return;
      }
      targetUser = typedUser;
    } else if (_enrolledBiometricUsers.length > 1) {
      targetUser = await _showAccountPickerModal(_enrolledBiometricUsers);
      if (targetUser == null || !mounted) return;
    } else if (_enrolledBiometricUsers.isNotEmpty) {
      targetUser = _enrolledBiometricUsers.first;
    } else {
      return;
    }

    setState(() => _isBiometricAuthenticating = true);

    try {
      final bioData = await BiometricAuthService.authenticateAndGetToken(
        requestedUsername: targetUser,
      );
      if (!mounted || bioData == null) {
        if (mounted) setState(() => _isBiometricAuthenticating = false);
        return;
      }

      final success = await ref
          .read(authProvider.notifier)
          .loginWithBiometrics(bioData.token);

      if (!mounted) return;
      setState(() => _isBiometricAuthenticating = false);

      if (success) {
        _navigateToHome();
      } else {
        await BiometricAuthService.clearCredentialsFor(bioData.username);
        _loadBiometricStatus();
        if (mounted) {
          final isBio = _deviceAuthType == DeviceAuthType.biometric;
          showErrorDialog(
            context,
            isBio ? 'Biometric Sign-In Expired' : 'Device Lock Sign-In Expired',
            isBio
                ? 'Your biometric session has expired or was revoked. Please log in with your password to re-enable biometrics.'
                : 'Your Device Lock session has expired or was revoked. Please log in with your password to re-enable Device Lock sign-in.',
          );
        }
      }
    } catch (_) {
      if (mounted) setState(() => _isBiometricAuthenticating = false);
    }
  }

  Future<String?> _showAccountPickerModal(List<String> users) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSideSheet = useWindowsRightSideSheet(context);
    final surfaceColor =
        isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
    final hairlineBorder = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.08);
    final accentColor =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;

    return showAdaptiveSideSheet<String>(
      context: context,
      width: 400,
      builder: (ctx) => Container(
        decoration: isSideSheet
            ? null
            : BoxDecoration(
                color: surfaceColor,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(20)),
                border: Border.all(color: hairlineBorder, width: 0.5),
              ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            child: Column(
              mainAxisSize: isSideSheet ? MainAxisSize.max : MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: AppColors.primaryGreen.withValues(
                          alpha: isDark ? 0.22 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        _deviceAuthIcon,
                        color: accentColor,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Select Account to Unlock',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: isDark
                            ? const Color(0xFFFFFFFF)
                            : const Color(0xFF1C1C1E),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ...users.map(
                  (u) => ListTile(
                    leading: Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.primaryGreen.withValues(
                          alpha: isDark ? 0.22 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        u.isNotEmpty ? u[0].toUpperCase() : '?',
                        style: TextStyle(
                          color: accentColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    title: Text(
                      u,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    onTap: () => Navigator.of(ctx).pop(u),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _finalizePasswordLogin(String username) async {
    // Commit autofill context BEFORE unfocusing so Android Google Password Manager
    // receives the active field values and prompts to save the password.
    TextInput.finishAutofillContext(shouldSave: true);
    FocusScope.of(context).unfocus();

    final prefs = await SharedPreferences.getInstance();
    if (_rememberMe) {
      await prefs.setBool('rememberMe', true);
      await prefs.setString('saved_username', username);
    } else {
      await prefs.remove('rememberMe');
      await prefs.remove('saved_username');
      await prefs.remove('saved_password');
    }

    ref.read(pendingBiometricPromptUsernameProvider.notifier).state = username;
    if (mounted) _navigateToHome();
  }

  void _handleLogin() async {
    if (_usernameController.text.trim().isEmpty ||
        _passwordController.text.isEmpty) {
      setState(() {
        _inlineError = 'Please enter both your username and password.';
      });
      return;
    }
    if (_inlineError != null) {
      setState(() => _inlineError = null);
    }

    final username = _usernameController.text.trim();
    final password = _passwordController.text;

    final success = await ref
        .read(authProvider.notifier)
        .login(
          username,
          password,
          rememberMe: _rememberMe,
        );

    if (!mounted) return;

    if (success) {
      await _finalizePasswordLogin(username);
      return;
    }

    final challenge = ref.read(authProvider.notifier).pendingTwoFactorChallenge;
    if (challenge != null) {
      final verified = await TwoFactorVerifyModal.show(
        context,
        challenge: challenge,
      );
      ref.read(authProvider.notifier).clearPendingTwoFactorChallenge();
      if (verified == true && mounted) {
        await _finalizePasswordLogin(username);
      }
      return;
    }

    FocusScope.of(context).unfocus();
    _showLoginError();
  }

  void _showForgotPasswordDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _ForgotPasswordDialog(
        initialUsername: _usernameController.text,
        onSuccess: (msg) {
          showSuccessDialog(
            context,
            title: 'Success',
            message: msg,
          );
        },
      ),
    );
  }

  Future<void> _handleLoginScreenBack() async {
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

    if (_isBiometricAuthenticating || ref.read(authProvider).isLoading) {
      return;
    }

    final shouldExit = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.error),
            SizedBox(width: 10),
            Text(
              'Confirm Exit',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
          ],
        ),
        content: const Text('Are you sure you want to exit the app?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: const Text('Exit'),
          ),
        ],
      ),
    );

    if (shouldExit == true && mounted) {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isDesktopWindow =
        !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

    final groupedBg =
        isDark ? const Color(0xFF000000) : const Color(0xFFF2F2F7);
    final cardSurface =
        isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
    final cardHairline = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.08);
    final primaryText =
        isDark ? const Color(0xFFFFFFFF) : const Color(0xFF1C1C1E);
    final secondaryText =
        isDark ? const Color(0xFF8E8E93) : const Color(0xFF6E6E73);
    final accentColor =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleLoginScreenBack();
      },
      child: GestureDetector(
        onTap: () {
          FocusScope.of(context).unfocus();
        },
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor: groupedBg,
          body: Column(
            children: [
              if (isDesktopWindow)
                SizedBox(
                  height: 32,
                  child: WindowCaption(
                    brightness: Brightness.dark,
                    backgroundColor: AppColors.primaryGreen,
                    title: const Text(
                      'TIS RMS',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth >= 800) {
                      // Desktop: Clean Apple Split Layout
                      final headerColumn = Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const AppLogo(
                            width: 92,
                            height: 92,
                          ),
                          const SizedBox(height: AppSizes.p24),
                          Text(
                            'TIS RMS',
                            style: TextStyle(
                              fontSize: 36,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                              height: 1.1,
                              color: primaryText,
                            ),
                          ),
                          const SizedBox(height: AppSizes.p8),
                          Text(
                            'Talisay Integrated School • Tiaong, Quezon',
                            style: TextStyle(
                              fontSize: 14.5,
                              letterSpacing: -0.15,
                              color: secondaryText,
                            ),
                          ),
                          const SizedBox(height: AppSizes.p16),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primaryGreen.withValues(
                                alpha: isDark ? 0.18 : 0.10,
                              ),
                              borderRadius: BorderRadius.circular(100),
                              border: Border.all(
                                color: AppColors.primaryGreen.withValues(
                                  alpha: isDark ? 0.30 : 0.20,
                                ),
                                width: 0.5,
                              ),
                            ),
                            child: Text(
                              'Records Management System',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.1,
                                color: accentColor,
                              ),
                            ),
                          ),
                          const HolidayGreetingPill(),
                        ],
                      );

                      final cardWidget = _buildAppleCard(
                        cardColor: cardSurface,
                        cardBorder: cardHairline,
                        padding: const EdgeInsets.all(32),
                        child: SingleChildScrollView(
                          child: _needsAdminSetup
                              ? _buildInitialAdminSetupForm()
                              : _buildLoginForm(),
                        ),
                      );

                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1000),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSizes.p32,
                              vertical: AppSizes.p24,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: disableAnimations
                                      ? headerColumn
                                      : FadeTransition(
                                          opacity: _headerFade,
                                          child: SlideTransition(
                                            position: _headerSlide,
                                            child: headerColumn,
                                          ),
                                        ),
                                ),
                                const SizedBox(width: AppSizes.p48),
                                SizedBox(
                                  width: _needsAdminSetup ? 460 : 408,
                                  child: disableAnimations
                                      ? cardWidget
                                      : FadeTransition(
                                          opacity: _cardFade,
                                          child: SlideTransition(
                                            position: _cardSlide,
                                            child: cardWidget,
                                          ),
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }

                    // Mobile: Centered Apple Grouped Layout
                    final mobileHeader = Column(
                      children: [
                        const AppLogo(
                          width: 68,
                          height: 68,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'TIS RMS',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            color: primaryText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Talisay Integrated School • Tiaong, Quezon',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            letterSpacing: -0.1,
                            color: secondaryText,
                          ),
                        ),
                        const HolidayGreetingPill(compact: true),
                      ],
                    );

                    final mobileCard = _buildAppleCard(
                      cardColor: cardSurface,
                      cardBorder: cardHairline,
                      padding: const EdgeInsets.all(24),
                      child: _needsAdminSetup
                          ? _buildInitialAdminSetupForm()
                          : _buildLoginForm(),
                    );

                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: MediaQuery.viewInsetsOf(context).bottom,
                      ),
                      child: SafeArea(
                        top: !isDesktopWindow,
                        child: Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 24,
                            ),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: _needsAdminSetup ? 440 : 400,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  disableAnimations
                                      ? mobileHeader
                                      : FadeTransition(
                                          opacity: _headerFade,
                                          child: SlideTransition(
                                            position: _headerSlide,
                                            child: mobileHeader,
                                          ),
                                        ),
                                  const SizedBox(height: 24),
                                  disableAnimations
                                      ? mobileCard
                                      : FadeTransition(
                                          opacity: _cardFade,
                                          child: SlideTransition(
                                            position: _cardSlide,
                                            child: mobileCard,
                                          ),
                                        ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAppleCard({
    required Color cardColor,
    required Color cardBorder,
    required EdgeInsets padding,
    required Widget child,
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cardBorder, width: 0.5),
      ),
      child: child,
    );
  }

  Widget _buildPrimaryActionButton({
    required String label,
    required bool isLoading,
    required VoidCallback? onPressed,
    double height = 48,
  }) {
    return SizedBox(
      width: double.infinity,
      height: height,
      child: ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primaryGreen,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppColors.primaryGreen.withValues(alpha: 0.6),
          disabledForegroundColor: Colors.white70,
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: isLoading
            ? const AppButtonLoader(
                color: Colors.white,
                size: 20,
                strokeWidth: 2.2,
              )
            : Text(
                label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                  color: Colors.white,
                ),
              ),
      ),
    );
  }

  Widget _buildInitialAdminSetupForm() {
    final authState = ref.watch(authProvider);
    final isLoading = authState.isLoading;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryText =
        isDark ? const Color(0xFFFFFFFF) : const Color(0xFF1C1C1E);
    final secondaryText =
        isDark ? const Color(0xFF8E8E93) : const Color(0xFF6E6E73);
    final accentColor =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter):
            _handleCreateInitialAdmin,
        const SingleActivator(LogicalKeyboardKey.numpadEnter):
            _handleCreateInitialAdmin,
      },
      child: AutofillGroup(
        child: Form(
          key: _setupFormKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primaryGreen.withValues(
                      alpha: isDark ? 0.18 : 0.10,
                    ),
                    borderRadius: BorderRadius.circular(100),
                    border: Border.all(
                      color: AppColors.primaryGreen.withValues(
                        alpha: isDark ? 0.30 : 0.20,
                      ),
                      width: 0.5,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.admin_panel_settings_outlined,
                        size: 14,
                        color: accentColor,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'First-Run Setup',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.1,
                          color: accentColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Create Administrator Account',
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: primaryText,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Set up the initial administrator to start using TIS RMS.',
                style: TextStyle(
                  fontSize: 13.5,
                  letterSpacing: -0.15,
                  color: secondaryText,
                ),
              ),
              const SizedBox(height: AppSizes.p20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: AppTextField(
                      label: 'First Name',
                      isRequired: true,
                      hintText: 'e.g. Juan',
                      controller: _setupFirstNameController,
                      focusNode: _setupFirstNameFocus,
                      textCapitalization: TextCapitalization.words,
                      autofillHints: const [AutofillHints.givenName],
                      textInputAction: TextInputAction.next,
                      onFieldSubmitted: (_) => FocusScope.of(context)
                          .requestFocus(_setupLastNameFocus),
                      validator: (v) =>
                          AppValidators.validateRequired(v, 'First Name'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AppTextField(
                      label: 'Last Name',
                      isRequired: true,
                      hintText: 'e.g. Dela Cruz',
                      controller: _setupLastNameController,
                      focusNode: _setupLastNameFocus,
                      textCapitalization: TextCapitalization.words,
                      autofillHints: const [AutofillHints.familyName],
                      textInputAction: TextInputAction.next,
                      onFieldSubmitted: (_) => FocusScope.of(context)
                          .requestFocus(_setupUsernameFocus),
                      validator: (v) =>
                          AppValidators.validateRequired(v, 'Last Name'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              AppTextField(
                label: 'Username',
                isRequired: true,
                hintText: 'e.g. admin',
                prefixIcon: Icons.person_outline,
                controller: _setupUsernameController,
                focusNode: _setupUsernameFocus,
                autofillHints: const [AutofillHints.newUsername],
                textInputAction: TextInputAction.next,
                onFieldSubmitted: (_) =>
                    FocusScope.of(context).requestFocus(_setupEmailFocus),
                validator: (v) => AppValidators.validateRequired(v, 'Username'),
              ),
              const SizedBox(height: 14),
              AppTextField(
                label: 'Email Address',
                hintText: 'Optional (for account recovery)',
                prefixIcon: Icons.email_outlined,
                controller: _setupEmailController,
                focusNode: _setupEmailFocus,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.next,
                onFieldSubmitted: (_) =>
                    FocusScope.of(context).requestFocus(_setupPasswordFocus),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return null;
                  return AppValidators.validateEmail(v.trim());
                },
              ),
              const SizedBox(height: 14),
              AppTextField(
                label: 'Password',
                isRequired: true,
                hintText: 'Create a strong password',
                prefixIcon: Icons.lock_outline,
                controller: _setupPasswordController,
                focusNode: _setupPasswordFocus,
                autofillHints: const [AutofillHints.newPassword],
                isPassword: true,
                obscureText: _obscureSetupPassword,
                onToggleVisibility: () => setState(
                  () => _obscureSetupPassword = !_obscureSetupPassword,
                ),
                textInputAction: TextInputAction.next,
                onFieldSubmitted: (_) => FocusScope.of(context)
                    .requestFocus(_setupConfirmPasswordFocus),
                validator: AppValidators.validatePasswordComplexity,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                onChanged: (_) => setState(() {}),
              ),
              if (_setupPasswordController.text.isNotEmpty) ...[
                const SizedBox(height: 6),
                PasswordStrengthIndicator(
                  password: _setupPasswordController.text,
                ),
              ],
              const SizedBox(height: 14),
              AppTextField(
                label: 'Confirm Password',
                isRequired: true,
                hintText: 'Re-enter your password',
                prefixIcon: Icons.lock_outline,
                controller: _setupConfirmPasswordController,
                focusNode: _setupConfirmPasswordFocus,
                autofillHints: const [AutofillHints.newPassword],
                isPassword: true,
                obscureText: _obscureSetupConfirmPassword,
                onToggleVisibility: () => setState(
                  () => _obscureSetupConfirmPassword =
                      !_obscureSetupConfirmPassword,
                ),
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _handleCreateInitialAdmin(),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (v) {
                  if (v == null || v.isEmpty) {
                    return 'Confirm Password is required';
                  }
                  if (v != _setupPasswordController.text) {
                    return 'Passwords do not match';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSizes.p20),
              if (_inlineError != null) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: isDark ? 0.16 : 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.red.withValues(alpha: 0.30),
                      width: 0.5,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 17,
                        color: Colors.red,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _inlineError!,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Colors.red,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () => setState(() => _inlineError = null),
                        child: const Icon(
                          Icons.close,
                          size: 16,
                          color: Colors.red,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              _buildPrimaryActionButton(
                label: 'Create Admin & Sign In',
                isLoading: isLoading,
                onPressed: _handleCreateInitialAdmin,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoginForm() {
    final authState = ref.watch(authProvider);
    final isLoading = authState.isLoading;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final primaryText =
        isDark ? const Color(0xFFFFFFFF) : const Color(0xFF1C1C1E);
    final secondaryText =
        isDark ? const Color(0xFF8E8E93) : const Color(0xFF6E6E73);
    final accentColor =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): _handleLogin,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): _handleLogin,
      },
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Sign In',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: primaryText,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Access your school records account',
              style: TextStyle(
                fontSize: 13.5,
                letterSpacing: -0.15,
                color: secondaryText,
              ),
            ),
            const SizedBox(height: AppSizes.p24),
            AppTextField(
              hintText: 'Username',
              prefixIcon: Icons.person_outline,
              controller: _usernameController,
              focusNode: _usernameFocus,
              autofillHints: const [
                AutofillHints.username,
                AutofillHints.email,
              ],
              textInputAction: TextInputAction.next,
              onFieldSubmitted: (_) =>
                  FocusScope.of(context).requestFocus(_passwordFocus),
            ),
            const SizedBox(height: AppSizes.p16),
            AppTextField(
              hintText: 'Password',
              prefixIcon: Icons.lock_outline,
              controller: _passwordController,
              focusNode: _passwordFocus,
              autofillHints: const [AutofillHints.password],
              isPassword: true,
              obscureText: _obscurePassword,
              onToggleVisibility: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _handleLogin(),
            ),
            const SizedBox(height: AppSizes.p8),

            // Remember Me + Forgot Password row
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _rememberMe = !_rememberMe),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 22,
                          height: 22,
                          child: Checkbox(
                            value: _rememberMe,
                            activeColor: AppColors.primaryGreen,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(5),
                            ),
                            side: BorderSide(
                              color: isDark
                                  ? const Color(0xFF636366)
                                  : const Color(0xFFC7C7CC),
                              width: 1.2,
                            ),
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            onChanged: (val) =>
                                setState(() => _rememberMe = val ?? false),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Remember me',
                          style: TextStyle(
                            fontSize: 13,
                            letterSpacing: -0.1,
                            color: secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _showForgotPasswordDialog,
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Text(
                    'Forgot password?',
                    style: TextStyle(
                      fontSize: 13,
                      letterSpacing: -0.1,
                      color: accentColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: AppSizes.p20),
            if (_capsLockOn) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Icon(
                      Icons.keyboard_capslock_rounded,
                      size: 15,
                      color: Colors.amber.shade700,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Caps Lock is on',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.1,
                        color: Colors.amber.shade700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_inlineError != null) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: isDark ? 0.16 : 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.red.withValues(alpha: 0.30),
                    width: 0.5,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 17,
                      color: Colors.red,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _inlineError!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Colors.red,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () => setState(() => _inlineError = null),
                      child: const Icon(
                        Icons.close,
                        size: 16,
                        color: Colors.red,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            _buildPrimaryActionButton(
              label: 'Sign In',
              isLoading: isLoading,
              onPressed: _handleLogin,
            ),
            if (_biometricSupported && _hasBiometricCredentials) ...[
              const SizedBox(height: 10),
              Builder(
                builder: (context) {
                  final typed = _usernameController.text.trim();
                  final isBio = _deviceAuthType == DeviceAuthType.biometric;
                  final authShort =
                      BiometricAuthService.shortLabelFor(_deviceAuthType);
                  final String caption;
                  final bool isWarning;

                  if (typed.isNotEmpty) {
                    final hasCreds = _enrolledBiometricUsers
                        .any((u) => u.toLowerCase() == typed.toLowerCase());
                    if (hasCreds) {
                      caption = '$authShort unlock ready for @$typed';
                      isWarning = false;
                    } else {
                      caption = isBio
                          ? '@$typed has not enabled biometrics'
                          : '@$typed has not enabled Device Lock';
                      isWarning = true;
                    }
                  } else if (_enrolledBiometricUsers.length > 1) {
                    caption = isBio
                        ? 'Tap to select account to unlock'
                        : 'Tap Device Lock to select account to unlock';
                    isWarning = false;
                  } else if (_enrolledBiometricUsers.isNotEmpty) {
                    caption =
                        '$authShort unlock ready for @${_enrolledBiometricUsers.first}';
                    isWarning = false;
                  } else {
                    caption = '';
                    isWarning = false;
                  }

                  final bioSurface = isDark
                      ? const Color(0xFF2C2C2E)
                      : const Color(0xFFF2F2F7);
                  final bioHairline = isDark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.08);

                  return Tooltip(
                    message: _biometricUsername != null &&
                            _biometricUsername!.isNotEmpty
                        ? 'Sign in with $authShort ($_biometricUsername)'
                        : 'Sign in with $authShort',
                    child: OutlinedButton(
                      onPressed: (isLoading || _isBiometricAuthenticating)
                          ? null
                          : _handleBiometricLogin,
                      style: OutlinedButton.styleFrom(
                        elevation: 0,
                        shadowColor: Colors.transparent,
                        backgroundColor: bioSurface,
                        foregroundColor: primaryText,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        minimumSize: const Size(double.infinity, 52),
                        side: BorderSide(color: bioHairline, width: 0.5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: AppColors.primaryGreen.withValues(
                                alpha: isDark ? 0.22 : 0.12,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Center(
                              child: AnimatedSwitcher(
                                duration: disableAnimations
                                    ? Duration.zero
                                    : const Duration(milliseconds: 180),
                                child: _isBiometricAuthenticating
                                    ? SizedBox(
                                        key: const ValueKey('bio-loading'),
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: accentColor,
                                        ),
                                      )
                                    : Icon(
                                        _deviceAuthIcon,
                                        key: const ValueKey('bio-icon'),
                                        color: accentColor,
                                        size: 19,
                                      ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Quick Unlock with $authShort',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.2,
                                    color: primaryText,
                                  ),
                                ),
                                if (caption.isNotEmpty) ...[
                                  const SizedBox(height: 1),
                                  Text(
                                    caption,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: isWarning
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: isWarning
                                          ? (isDark
                                              ? Colors.amber.shade300
                                              : Colors.orange.shade700)
                                          : secondaryText,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: secondaryText,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
            const SizedBox(height: AppSizes.p12),
            Center(
              child: TextButton.icon(
                onPressed: () => PrivacyComplianceDialog.show(context),
                icon: Icon(
                  Icons.verified_user_outlined,
                  size: AppSizes.iconSmall,
                  color: accentColor,
                ),
                label: Text(
                  'Privacy Notice & Compliance (R.A. 10173 · ISO)',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.1,
                    color: secondaryText,
                  ),
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSizes.p12,
                    vertical: AppSizes.p8,
                  ),
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ================================================================
// FORGOT PASSWORD OTP DIALOG (EMAIL & PHONE SMS MULTI-STEP)
// ================================================================
// ================================================================
// FORGOT PASSWORD DIALOG (EMAIL OTP VERIFICATION)
// ================================================================
class _ForgotPasswordDialog extends ConsumerStatefulWidget {
  final void Function(String message) onSuccess;
  final String? initialUsername;
  const _ForgotPasswordDialog({required this.onSuccess, this.initialUsername});

  @override
  ConsumerState<_ForgotPasswordDialog> createState() =>
      _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends ConsumerState<_ForgotPasswordDialog> {
  final _usernameFormKey = GlobalKey<FormState>();
  final _resetFormKey = GlobalKey<FormState>();

  final _usernameCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();

  int _currentStep = 0; // 0: Enter Username, 1: Enter OTP & Set New Password
  bool _isLoading = false;
  bool _obscurePasswords = true;
  String? _maskedEmail;

  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialUsername != null &&
        widget.initialUsername!.trim().isNotEmpty) {
      _usernameCtrl.text = widget.initialUsername!.trim();
    }
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _usernameCtrl.dispose();
    _otpCtrl.dispose();
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    super.dispose();
  }

  void _startCooldown([int seconds = 60]) {
    _cooldownTimer?.cancel();
    setState(() => _cooldownSeconds = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds--);
      }
    });
  }

  // ── Step 0: Find Account & Send Email OTP ─────────────────────────────────
  Future<void> _handleSendEmailOtp() async {
    if (!_usernameFormKey.currentState!.validate()) return;
    final username = _usernameCtrl.text.trim();

    setState(() => _isLoading = true);
    try {
      final repo = ref.read(authRepositoryProvider);
      
      // 1. Lookup account to verify email exists & get masked email
      final lookup = await repo.lookupResetOptions(username);
      _maskedEmail = lookup['maskedEmail'] as String?;

      // 2. Dispatch OTP to email
      await repo.sendEmailOtp(username);

      if (!mounted) return;
      _startCooldown(60);
      setState(() {
        _otpCtrl.clear();
        _currentStep = 1;
      });
    } catch (e) {
      if (mounted) {
        showErrorDialog(
          context,
          'Error',
          e.toString().replaceAll('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ── Step 1: Verify OTP & Reset Password ───────────────────────────────────
  Future<void> _handleResetPassword() async {
    if (!_resetFormKey.currentState!.validate()) return;

    final username = _usernameCtrl.text.trim();
    final otp = _otpCtrl.text.trim();
    final newPass = _newPassCtrl.text;
    final confirmPass = _confirmPassCtrl.text;

    if (newPass != confirmPass) {
      showErrorDialog(context, 'Error', 'Passwords do not match.');
      return;
    }

    setState(() => _isLoading = true);

    try {
      final repo = ref.read(authRepositoryProvider);
      final message = await repo.resetPasswordEmailOtp(
        username: username,
        otp: otp,
        newPassword: newPass,
        confirmPassword: confirmPass,
      );

      if (mounted) {
        Navigator.pop(context);
        widget.onSuccess(message);
      }
    } catch (e) {
      if (mounted) {
        showErrorDialog(
          context,
          'Error',
          e.toString().replaceAll('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  bool get _hasResetProgress =>
      _otpCtrl.text.trim().isNotEmpty ||
      _newPassCtrl.text.isNotEmpty ||
      _confirmPassCtrl.text.isNotEmpty;

  Future<bool> _confirmDiscard({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
        ),
        title: Text(
          title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
        content: Text(message, style: const TextStyle(fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Stay'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _handleBackStep() async {
    if (_isLoading) return;
    final ok = await _confirmDiscard(
      title: 'Go Back?',
      message: _hasResetProgress
          ? 'Your entered verification code and password fields will be cleared.'
          : 'You already requested a verification code. Go back to the username step?',
      confirmLabel: 'Go Back',
    );
    if (!ok || !mounted) return;
    setState(() {
      _otpCtrl.clear();
      _newPassCtrl.clear();
      _confirmPassCtrl.clear();
      _currentStep = 0;
    });
  }

  Future<void> _handleClose() async {
    if (_isLoading) return;
    final ok = await _confirmDiscard(
      title: 'Cancel Recovery?',
      message: _currentStep == 1
          ? 'Exit password recovery? You will need to request a new code if you leave.'
          : 'Are you sure you want to exit account recovery?',
      confirmLabel: 'Exit',
    );
    if (!ok || !mounted) return;
    Navigator.pop(context);
  }

  Widget _buildDialogPrimaryButton({
    required String label,
    required VoidCallback? onPressed,
  }) {
    return SizedBox(
      height: 46,
      child: ElevatedButton(
        onPressed: _isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primaryGreen,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppColors.primaryGreen.withValues(alpha: 0.6),
          disabledForegroundColor: Colors.white70,
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: _isLoading
            ? const AppButtonLoader(
                color: Colors.white,
                size: 18,
                strokeWidth: 2.2,
              )
            : Text(
                label,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                  color: Colors.white,
                ),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 600;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor =
        isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
    final hairlineColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.08);
    final primaryText =
        isDark ? const Color(0xFFFFFFFF) : const Color(0xFF1C1C1E);
    final secondaryText =
        isDark ? const Color(0xFF8E8E93) : const Color(0xFF6E6E73);
    final accentColor =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _isLoading) return;
        if (_currentStep == 1) {
          _handleBackStep();
        } else {
          _handleClose();
        }
      },
      child: Dialog(
        elevation: 0,
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: hairlineColor, width: 0.5),
        ),
        insetPadding: EdgeInsets.symmetric(
          horizontal: isMobile ? 16 : 24,
          vertical: 24,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            padding: EdgeInsets.all(isMobile ? 20 : 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (_currentStep > 0) ...[
                      IconButton(
                        icon: const Icon(Icons.arrow_back_rounded, size: 20),
                        tooltip: 'Back',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        onPressed: _isLoading ? null : _handleBackStep,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primaryGreen.withValues(
                          alpha: isDark ? 0.22 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        _currentStep == 0
                            ? Icons.mark_email_unread_outlined
                            : Icons.lock_reset_rounded,
                        color: accentColor,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _currentStep == 0
                                ? 'Account Recovery'
                                : 'Reset Password',
                            style: TextStyle(
                              fontSize: isMobile ? 17 : 19,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                              color: primaryText,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _currentStep == 0
                                ? 'Verify via registered email'
                                : 'Enter code & choose new password',
                            style: TextStyle(
                              fontSize: 12,
                              letterSpacing: -0.1,
                              color: secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      tooltip: 'Close',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      onPressed: _isLoading ? null : _handleClose,
                    ),
                  ],
                ),

                const SizedBox(height: 16),
                Divider(height: 0.5, thickness: 0.5, color: hairlineColor),
                const SizedBox(height: 18),

                // ── STEP 0: Enter Username & Send Email OTP ─────────────────
                if (_currentStep == 0) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF2C2C2E)
                          : const Color(0xFFF2F2F7),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: hairlineColor, width: 0.5),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 18,
                          color: accentColor,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Enter your username to receive a 6-digit verification code on your registered email address.',
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: secondaryText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Form(
                    key: _usernameFormKey,
                    child: AppTextField(
                      hintText: 'Username',
                      prefixIcon: Icons.person_outline,
                      controller: _usernameCtrl,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _handleSendEmailOtp(),
                      validator: (v) =>
                          AppValidators.validateRequired(v, 'Username'),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: OutlinedButton(
                            onPressed: _isLoading ? null : _handleClose,
                            style: OutlinedButton.styleFrom(
                              elevation: 0,
                              shadowColor: Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              side: BorderSide(color: hairlineColor, width: 0.5),
                            ),
                            child: const Text('Cancel'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: _buildDialogPrimaryButton(
                          label: 'Send Code',
                          onPressed: _handleSendEmailOtp,
                        ),
                      ),
                    ],
                  ),
                ],

                // ── STEP 1: Enter OTP & Set New Password ────────────────────
                if (_currentStep == 1) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primaryGreen.withValues(
                        alpha: isDark ? 0.16 : 0.08,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.primaryGreen.withValues(alpha: 0.25),
                        width: 0.5,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.mark_email_read_outlined,
                          color: accentColor,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Code sent to ${_maskedEmail ?? "your registered email"}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: primaryText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  Form(
                    key: _resetFormKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Verification Code',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: secondaryText,
                              ),
                            ),
                            TextButton(
                              onPressed: (_cooldownSeconds == 0 && !_isLoading)
                                  ? _handleSendEmailOtp
                                  : null,
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(
                                _cooldownSeconds > 0
                                    ? 'Resend (${_cooldownSeconds}s)'
                                    : 'Resend Code',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        AppTextField(
                          hintText: '6-digit code',
                          prefixIcon: Icons.pin_outlined,
                          controller: _otpCtrl,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.next,
                          maxLength: 6,
                          counterText: '',
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          validator: (v) {
                            if (v == null || v.trim().length != 6) {
                              return 'Enter full 6-digit code';
                            }
                            return null;
                          },
                        ),

                        const SizedBox(height: 14),

                        AppTextField(
                          hintText: 'New Password',
                          prefixIcon: Icons.lock_outline,
                          controller: _newPassCtrl,
                          isPassword: true,
                          obscureText: _obscurePasswords,
                          textInputAction: TextInputAction.next,
                          onToggleVisibility: () => setState(
                              () => _obscurePasswords = !_obscurePasswords),
                          validator: AppValidators.validatePasswordComplexity,
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          onChanged: (_) => setState(() {}),
                        ),

                        if (_newPassCtrl.text.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          PasswordStrengthIndicator(
                            password: _newPassCtrl.text,
                          ),
                        ],

                        const SizedBox(height: 14),

                        AppTextField(
                          hintText: 'Confirm New Password',
                          prefixIcon: Icons.lock_outline,
                          controller: _confirmPassCtrl,
                          isPassword: true,
                          obscureText: _obscurePasswords,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _handleResetPassword(),
                          onToggleVisibility: () => setState(
                              () => _obscurePasswords = !_obscurePasswords),
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          validator: (v) {
                            if (v == null || v.isEmpty) {
                              return 'Confirm Password is required';
                            }
                            if (v != _newPassCtrl.text) {
                              return 'Passwords do not match';
                            }
                            return null;
                          },
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 22),

                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: OutlinedButton(
                            onPressed: _isLoading ? null : _handleBackStep,
                            style: OutlinedButton.styleFrom(
                              elevation: 0,
                              shadowColor: Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              side: BorderSide(color: hairlineColor, width: 0.5),
                            ),
                            child: const Text('Back'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: _buildDialogPrimaryButton(
                          label: 'Reset Password',
                          onPressed: _handleResetPassword,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
