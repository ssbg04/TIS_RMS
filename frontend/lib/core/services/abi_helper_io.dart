import 'dart:ffi' show Abi;

/// Detects Android CPU architecture via `dart:ffi` on native platforms.
String? detectAndroidAbiFromFfi() {
  try {
    final currentAbi = Abi.current();
    if (currentAbi == Abi.androidArm64) return 'arm64';
    if (currentAbi == Abi.androidArm) return 'arm32';
    if (currentAbi == Abi.androidX64) return 'x86_64';
    if (currentAbi == Abi.androidIA32) return 'x86';
  } catch (_) {}
  return null;
}
