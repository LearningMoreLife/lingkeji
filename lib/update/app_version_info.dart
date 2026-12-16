import 'dart:ffi';

/// 把 Dart 运行时的 ABI 翻成 Release 包里那个名字。
///
/// 设置页显示的 ABI 是给用户对暗号用的：报问题时说「我装的是 arm64-v8a 那个」，
/// 正好对上 Release 里 `lingqianji-arm64-v8a-release-v2.3.0.apk` 的文件名，
/// 比 versionCode 里的 2012 好懂。不是 Android（桌面调试、CI 测试）就返回 null，
/// 界面上少这一段，不影响版本号本身。
String? androidAbiLabel(Abi abi) {
  // Abi 没有可读的 name，toString() 是官方约定好的 `平台_架构`（等于 dart --version 的 on 部分）
  switch (abi.toString()) {
    case 'android_arm':
      return 'armeabi-v7a';
    case 'android_arm64':
      return 'arm64-v8a';
    case 'android_ia32':
      return 'x86';
    case 'android_x64':
      return 'x86_64';
    case 'android_riscv64':
      return 'riscv64';
    default:
      return null;
  }
}

/// 设置页底部那一行，例如 `版本 v2.3.0（arm64-v8a）`；不知道 ABI 时去掉括号。
String formatVersionLine(String version, String? abi) {
  return abi == null ? '版本 v$version' : '版本 v$version（$abi）';
}
