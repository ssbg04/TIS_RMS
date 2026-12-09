import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:window_manager/window_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/server_discovery.dart';
import '../login/login_screen.dart';
import '../../layouts/windows_sidebar_layout.dart';
import '../../layouts/android_bottom_nav_layout.dart';
import '../../providers/auth_provider.dart';
import '../../shared/widgets/app_logo.dart';
import '../../shared/dialogs/disconnected_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/services/app_update_service.dart';
import '../setup/setup_wizard_screen.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _logoAnimController;
  late Animation<double> _logoScaleAnimation;

  Timer? _quoteTimer;
  int _quoteIndex = 0;

  static const List<String> _entertainingPhrases = [
    'Sharpening digital pencils…',
    'Organizing Form 10 envelopes…',
    'Checking student masterlists…',
    'Polishing the school seal…',
    'Dusting off the record archives…',
    'Reviewing academic credentials…',
    'Brewing coffee for the faculty…',
    'Securing student database…',
    'Preparing SF9 and SF10 documents…',
    'Almost ready for class…',
  ];

  @override
  void initState() {
    super.initState();
    _logoAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );

    _logoScaleAnimation = Tween<double>(begin: 0.97, end: 1.02).animate(
      CurvedAnimation(parent: _logoAnimController, curve: Curves.easeInOut),
    );

    _quoteTimer = Timer.periodic(const Duration(milliseconds: 1600), (_) {
      if (!mounted) return;
      setState(() {
        _quoteIndex = (_quoteIndex + 1) % _entertainingPhrases.length;
      });
    });

    _initializeApp();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      if (_logoAnimController.isAnimating) {
        _logoAnimController.stop();
      }
      _logoAnimController.value = 1.0;
    } else if (!_logoAnimController.isAnimating) {
      _logoAnimController.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _quoteTimer?.cancel();
    _logoAnimController.dispose();
    super.dispose();
  }

  Future<void> _initializeApp({bool isRetry = false}) async {
    await Future.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;

    // ── Auto-clear installer cache if app was just updated or leftovers exist ──
    try {
      await AppUpdateService.autoClearInstallerCacheOnStartup();
    } catch (_) {}

    // ── Step 1: Resolve server URL silently in background ───────────────────
    final resolved = await _resolveServer(isRetry: isRetry);
    if (!resolved || !mounted) return; // Do NOT proceed to login if not connected!

    // ── Step 2: Try auto-login ─────────────────────────────────────────────
    final user = await ref.read(authProvider.notifier).tryAutoLogin();
    if (!mounted) return;

    // ── Step 3: Check Setup Wizard (Permissions on Android) ────────────────
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final wizardCompleted = prefs.getBool('setup_wizard_completed') ?? false;

    final isDesktop = MediaQuery.of(context).size.width >= 800;
    final targetScreen = user != null
        ? (isDesktop
            ? WindowsSidebarLayout(userRole: user.role)
            : AndroidBottomNavLayout(userRole: user.role))
        : const LoginScreen();

    if (!kIsWeb && Platform.isAndroid && !wizardCompleted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => SetupWizardScreen(
            isFirstTime: true,
            nextScreen: targetScreen,
          ),
        ),
      );
      return;
    }

    _navigateToNext(user);
  }

  void _navigateToNext(dynamic user) {
    if (!mounted) return;
    if (user != null) {
      final isDesktop = MediaQuery.of(context).size.width >= 800;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => isDesktop
              ? WindowsSidebarLayout(userRole: user.role)
              : AndroidBottomNavLayout(userRole: user.role),
        ),
      );
    } else {
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
    }
  }

  // ── Server resolution logic ────────────────────────────────────────────────

  Future<bool> _resolveServer({bool isRetry = false}) async {
    try {
      final found = await ServerDiscoveryService.resolveServerWithFallback()
          .timeout(
        const Duration(seconds: 10),
        onTimeout: () => null,
      );

      if (found != null) {
        await Future.delayed(const Duration(milliseconds: 300));
        return true;
      }
    } catch (_) {}

    // If all connection attempts fail, show the dialog
    if (!mounted) return false;
    await _showConnectionFailedDialog(isRetry: isRetry);
    return false;
  }

  Future<void> _showConnectionFailedDialog({bool isRetry = false}) async {
    if (!mounted) return;

    await DisconnectedDialog.show(
      context,
      onReconnected: () {
        _initializeApp(isRetry: true);
      },
    );
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isDesktop =
        !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

    final bgColor =
        isDark ? const Color(0xFF000000) : const Color(0xFFF2F2F7);
    final titleColor =
        isDark ? const Color(0xFFFFFFFF) : const Color(0xFF1C1C1E);
    final subtitleColor =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;
    final mutedColor =
        isDark ? const Color(0xFF8E8E93) : const Color(0xFF6E6E73);
    final trackColor =
        isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA);

    const logoWidget = AppLogo(
      width: 112,
      height: 112,
      showTooltip: false,
    );

    return Scaffold(
      backgroundColor: bgColor,
      body: Column(
        children: [
          if (isDesktop)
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
            child: SafeArea(
              top: !isDesktop,
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 32,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (disableAnimations)
                        logoWidget
                      else
                        ScaleTransition(
                          scale: _logoScaleAnimation,
                          child: logoWidget,
                        ),
                      const SizedBox(height: 24),
                      Text(
                        'Talisay Integrated School',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                          letterSpacing: -0.3,
                          height: 1.2,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Records Management System',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: subtitleColor,
                          letterSpacing: -0.1,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Tiaong, Quezon',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w400,
                          color: mutedColor,
                          letterSpacing: -0.1,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 36),

                      // Subtle thin Apple progress indicator
                      SizedBox(
                        width: 144,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            minHeight: 2.5,
                            backgroundColor: trackColor,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              subtitleColor,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Status phrase with reduced-motion support
                      AnimatedSwitcher(
                        duration: disableAnimations
                            ? Duration.zero
                            : const Duration(milliseconds: 280),
                        transitionBuilder: (child, animation) {
                          if (disableAnimations) return child;
                          return FadeTransition(
                            opacity: animation,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(0.0, 0.15),
                                end: Offset.zero,
                              ).animate(animation),
                              child: child,
                            ),
                          );
                        },
                        child: Text(
                          _entertainingPhrases[_quoteIndex],
                          key: ValueKey<int>(_quoteIndex),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w400,
                            color: mutedColor,
                            letterSpacing: -0.1,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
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
