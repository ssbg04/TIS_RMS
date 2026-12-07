import 'dart:io' show Platform, Process;

import 'package:flutter/foundation.dart' show kIsWeb, debugPrint, ValueNotifier;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

/// Handles Windows-specific desktop integration:
/// - System tray icon & context menu (Open / Exit)
/// - Minimize-to-tray on window close
/// - Launch on Windows startup (`HKCU\...\Run`)
/// - Windows 10/11 Action Center toast notifications (with Win32 balloon fallback)
class WindowsDesktopService with WindowListener {
  WindowsDesktopService._();
  static final WindowsDesktopService instance = WindowsDesktopService._();

  static const MethodChannel _channel =
      MethodChannel('com.tisrms/windows_desktop');
  static const String _runKey =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const String _runValueName = 'TIS_RMS';

  static const String prefMinimizeToTrayKey = 'pref_windows_minimize_to_tray';
  static const String prefAutoStartupKey = 'pref_windows_auto_startup';

  bool _initialized = false;
  bool _minimizeToTray = true;
  bool _isExiting = false;

  /// True while the Windows window is hidden in the system tray.
  final ValueNotifier<bool> isHiddenInTray = ValueNotifier<bool>(false);

  bool get minimizeToTray => _minimizeToTray;

  /// Initializes tray icon and window close interception on Windows.
  Future<void> initialize({bool startMinimized = false}) async {
    if (_initialized || kIsWeb || !Platform.isWindows) return;
    _initialized = true;
    isHiddenInTray.value = startMinimized;

    try {
      final prefs = await SharedPreferences.getInstance();
      _minimizeToTray = prefs.getBool(prefMinimizeToTrayKey) ?? true;
    } catch (_) {
      _minimizeToTray = true;
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onTrayExit') {
        await exitApp();
      } else if (call.method == 'onTrayRestore') {
        isHiddenInTray.value = false;
      }
    });

    windowManager.addListener(this);
    try {
      await windowManager.setPreventClose(_minimizeToTray);
      await _channel.invokeMethod<void>('initTray');
    } catch (e) {
      debugPrint('[WindowsDesktopService] Init failed: $e');
    }
  }

  /// Updates the minimize-to-tray preference and window close interception.
  Future<void> setMinimizeToTray(bool enabled) async {
    _minimizeToTray = enabled;
    if (!kIsWeb && Platform.isWindows) {
      try {
        await windowManager.setPreventClose(enabled);
        if (enabled) {
          await _channel.invokeMethod<void>('initTray');
        }
      } catch (e) {
        debugPrint('[WindowsDesktopService] setMinimizeToTray failed: $e');
      }
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefMinimizeToTrayKey, enabled);
    } catch (_) {}
  }

  /// Reads whether TIS RMS is registered in the current user's Windows Startup Run key.
  Future<bool> isAutoStartupEnabled() async {
    if (kIsWeb || !Platform.isWindows) return false;
    try {
      final result = await Process.run(
        'reg',
        ['query', _runKey, '/v', _runValueName],
        runInShell: false,
      );
      if (result.exitCode == 0) {
        return true;
      }
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(prefAutoStartupKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Registers or removes TIS RMS from the current user's Windows Startup Run key.
  Future<bool> setAutoStartupEnabled(bool enabled) async {
    if (kIsWeb || !Platform.isWindows) return false;
    try {
      if (enabled) {
        final exePath = Platform.resolvedExecutable;
        final commandValue = '"$exePath" --minimized';
        final result = await Process.run(
          'reg',
          [
            'add',
            _runKey,
            '/v',
            _runValueName,
            '/t',
            'REG_SZ',
            '/d',
            commandValue,
            '/f',
          ],
          runInShell: false,
        );
        if (result.exitCode != 0) {
          debugPrint('[WindowsDesktopService] reg add failed: ${result.stderr}');
          return false;
        }
      } else {
        final result = await Process.run(
          'reg',
          ['delete', _runKey, '/v', _runValueName, '/f'],
          runInShell: false,
        );
        // Exit code 1 can mean the value didn't exist, which is still disabled.
        if (result.exitCode != 0 &&
            !result.stderr.toString().toLowerCase().contains('unable to find')) {
          debugPrint(
            '[WindowsDesktopService] reg delete failed: ${result.stderr}',
          );
        }
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefAutoStartupKey, enabled);
      return true;
    } catch (e) {
      debugPrint('[WindowsDesktopService] setAutoStartupEnabled failed: $e');
      return false;
    }
  }

  /// Displays a Windows notification banner via the native system tray icon.
  Future<void> showToast({
    required String title,
    required String body,
    bool sound = false,
  }) async {
    if (kIsWeb || !Platform.isWindows) return;

    try {
      await _channel.invokeMethod<void>('showBalloon', {
        'title': title.trim().isEmpty ? 'TIS RMS' : title.trim(),
        'body': body.trim(),
        'sound': sound,
      });
    } catch (e) {
      debugPrint('[WindowsDesktopService] showToast error: $e');
    }
  }

  /// Cleanly removes the tray icon and destroys the Windows window.
  Future<void> exitApp() async {
    if (_isExiting) return;
    _isExiting = true;
    try {
      await _channel.invokeMethod<void>('destroyTray');
    } catch (_) {}
    try {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    } catch (_) {}
  }

  @override
  void onWindowClose() async {
    if (_isExiting) return;
    if (_minimizeToTray) {
      isHiddenInTray.value = true;
      await windowManager.hide();
    } else {
      await exitApp();
    }
  }

  @override
  void onWindowRestore() {
    isHiddenInTray.value = false;
  }

  @override
  void onWindowFocus() {
    isHiddenInTray.value = false;
  }
}
