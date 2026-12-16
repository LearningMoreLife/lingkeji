import 'dart:ffi';

import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/update/app_version_info.dart';

void main() {
  test('Android 的 ABI 名字和 Release 文件名里那个一致', () {
    expect(androidAbiLabel(Abi.androidArm), 'armeabi-v7a');
    expect(androidAbiLabel(Abi.androidArm64), 'arm64-v8a');
    expect(androidAbiLabel(Abi.androidIA32), 'x86');
    expect(androidAbiLabel(Abi.androidX64), 'x86_64');
    expect(androidAbiLabel(Abi.androidRiscv64), 'riscv64');
  });

  test('非 Android 时不猜 ABI，免得版本行显示一个假名字', () {
    expect(androidAbiLabel(Abi.windowsX64), isNull);
    expect(androidAbiLabel(Abi.linuxX64), isNull);
  });

  test('版本行格式固定，知道 ABI 才带括号', () {
    expect(formatVersionLine('1.0.0', 'arm64-v8a'), '版本 v1.0.0（arm64-v8a）');
    expect(formatVersionLine('1.0.0', null), '版本 v1.0.0');
  });
}
