import 'dart:ffi';

/// کلید معماری اندروید دستگاه فعلی ('arm64-v8a' / 'armeabi-v7a' / 'x86_64')
/// یا null روی سکوهای دیگر.
String? currentAbiKey() {
  switch (Abi.current()) {
    case Abi.androidArm64:
      return 'arm64-v8a';
    case Abi.androidArm:
      return 'armeabi-v7a';
    case Abi.androidX64:
      return 'x86_64';
    default:
      return null;
  }
}
