import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Drop-in replacement for [FlutterSecureStorage] that disables Apple's Data
/// Protection Keychain on macOS (`usesDataProtectionKeychain: false`) so
/// unsigned/ad-hoc macOS builds do not fail with `PlatformException(-34018)`,
/// and falls back to [SharedPreferences] if Keychain access is unavailable.
class AppSecureStorage {
  const AppSecureStorage();

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  static const String _fallbackPrefix = 'app_sec_';

  Future<String?> read({required String key}) async {
    try {
      final value = await _storage.read(key: key);
      if (value != null) return value;
    } on PlatformException {
      // Fall through to SharedPreferences fallback (e.g. macOS -34018).
    }
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_fallbackPrefix$key');
  }

  Future<void> write({required String key, required String? value}) async {
    if (value == null) {
      await delete(key: key);
      return;
    }
    try {
      await _storage.write(key: key, value: value);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_fallbackPrefix$key');
      return;
    } on PlatformException {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_fallbackPrefix$key', value);
    }
  }

  Future<void> delete({required String key}) async {
    try {
      await _storage.delete(key: key);
    } on PlatformException {
      // Ignore Keychain error and clean fallback below.
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_fallbackPrefix$key');
  }

  Future<void> deleteAll() async {
    try {
      await _storage.deleteAll();
    } on PlatformException {
      // Ignore Keychain error and clean fallback below.
    }
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs
        .getKeys()
        .where((k) => k.startsWith(_fallbackPrefix))
        .toList();
    for (final k in keys) {
      await prefs.remove(k);
    }
  }
}
