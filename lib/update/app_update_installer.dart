import 'dart:io';

import 'package:flutter/services.dart';

/// 和 MainActivity 里那个 MethodChannel 说话：安装包、权限、通知。
///
/// Dart 侧没法自己拉起系统安装器（需要 FileProvider 给的 content:// 和
/// 「安装未知应用」的授权判断），所以这几件必须落到原生代码。
class UpdateInstaller {
  UpdateInstaller._();

  static const MethodChannel _channel = MethodChannel(
    'com.zhanbu.lingqianji/update',
  );

  /// 是否已经允许本应用安装其他应用（Android 8 起按应用单独授权）
  static Future<bool> canInstall() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('canInstall') ?? false;
    } on MissingPluginException {
      // 单元测试、桌面调试：没有原生实现，按「装不了」处理
      return false;
    } catch (_) {
      return false;
    }
  }

  /// 打开「安装未知应用」的系统设置页；用户回来后再点一次安装即可
  static Future<void> openInstallSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openInstallSettings');
    } catch (_) {
      // 打不开设置就只能提示用户自己去系统设置里找
    }
  }

  /// 拉起系统安装器。调用之后 App 进程随时会被系统杀掉，不要在这里做收尾。
  static Future<InstallResult> install(String path) async {
    if (!Platform.isAndroid) return InstallResult.failed;
    try {
      final String? result = await _channel.invokeMethod<String>(
        'install',
        <String, Object?>{'path': path},
      );
      switch (result) {
        case 'ok':
          return InstallResult.ok;
        case 'no_permission':
          return InstallResult.noPermission;
        case 'no_handler':
          return InstallResult.noHandler;
        default:
          return InstallResult.failed;
      }
    } on MissingPluginException {
      return InstallResult.failed;
    } catch (_) {
      return InstallResult.failed;
    }
  }

  /// 通知权限是否已经给了。没给的话下载完成就只能等用户自己回来。
  static Future<bool> canNotify() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('canNotify') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 申请通知权限。只在用户真的点了「更新」之后调用一次，
  /// 不然一个计数器 App 一启动就要通知权限，很容易被当成流氓软件。
  static Future<void> requestNotificationPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('requestNotification');
    } catch (_) {
      // 系统不让申请就算了，安装流程不依赖它
    }
  }

  /// 包已经下好、但用户切到别的应用去了：发一条通知，点回来接着装。
  /// 系统不允许后台直接拉起安装页面，通知是唯一合法的路径。
  static Future<void> notifyDownloaded({
    required String version,
    required String path,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('notifyDownloaded', <String, Object?>{
        'version': version,
        'path': path,
      });
    } catch (_) {
      // 通知发不出去不影响下次打开时提示安装
    }
  }
}

/// 拉起安装器的几种结果
enum InstallResult {
  /// 系统安装页面已经起来了
  ok,

  /// 还没给「安装未知应用」权限
  noPermission,

  /// 系统里没有能处理安装的应用（极少见，一般是被 ROM 裁掉了）
  noHandler,

  /// 其它失败，比如签名不一致——需要提示用户卸载重装
  failed,
}
