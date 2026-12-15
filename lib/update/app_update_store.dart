import 'package:flutter/foundation.dart';

import '../data/app_settings_db.dart';

/// 更新机制自己的小状态：上次检查时间、跳过了哪个版本、下载好的包在哪。
///
/// 都存在设置表里，和别的开关同一张 key/value 表：加一个键不用改表结构，
/// 老库升级上来直接能用，也不用为了几个字段再开一个文件或者再建一张表。
class UpdateStore {
  UpdateStore._();

  static final UpdateStore instance = UpdateStore._();

  static const String _lastCheckKey = 'update_last_check_ms';
  static const String _lastCheckOkKey = 'update_last_check_ok';
  static const String _skippedCodeKey = 'update_skipped_code';
  static const String _highestCodeKey = 'update_highest_code';
  static const String _pendingPathKey = 'update_pending_path';
  static const String _pendingCodeKey = 'update_pending_code';
  static const String _pendingVersionKey = 'update_pending_version';
  static const String _notifyAskedKey = 'update_notify_asked';

  /// 上次检查的时间；没查过是 null
  Future<DateTime?> lastCheckAt() async {
    final int? ms = await _readInt(_lastCheckKey);
    if (ms == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// 上次检查是否真的拿到了清单。失败的话缩短重试间隔，别让用户白等一小时。
  Future<bool> lastCheckSucceeded() async =>
      await _readInt(_lastCheckOkKey) == 1;

  Future<void> setLastCheck(DateTime at, {required bool succeeded}) async {
    await _write(_lastCheckKey, '${at.millisecondsSinceEpoch}');
    await _write(_lastCheckOkKey, succeeded ? '1' : '0');
  }

  /// 用户点过「跳过此版本」的 versionCode；只在遇到更新的版本时才会重新提示
  Future<int?> skippedCode() => _readInt(_skippedCodeKey);

  Future<void> setSkippedCode(int code) => _write(_skippedCodeKey, '$code');

  /// 见过的最高 versionCode，用来挡「被推回旧版本」；
  /// 真正的回滚靠清单里的 rollback 标记放行。
  Future<int?> highestCode() => _readInt(_highestCodeKey);

  Future<void> setHighestCode(int code) => _write(_highestCodeKey, '$code');

  /// 已经下好、还没装的包
  Future<String?> pendingPath() => _read(_pendingPathKey);

  Future<int?> pendingCode() => _readInt(_pendingCodeKey);

  Future<String?> pendingVersion() => _read(_pendingVersionKey);

  Future<void> setPending({
    required String path,
    required int code,
    required String version,
  }) async {
    await _write(_pendingPathKey, path);
    await _write(_pendingCodeKey, '$code');
    await _write(_pendingVersionKey, version);
  }

  Future<void> clearPending() async {
    await _write(_pendingPathKey, '');
    await _write(_pendingCodeKey, '');
    await _write(_pendingVersionKey, '');
  }

  /// 是否已经问过通知权限。只问一次：用户拒绝以后就别再烦他，
  /// 安装流程本来也不依赖通知。
  Future<bool> notifyAsked() async => await _readInt(_notifyAskedKey) == 1;

  Future<void> setNotifyAsked() => _write(_notifyAskedKey, '1');

  Future<int?> _readInt(String key) async {
    final String? value = await _read(key);
    if (value == null || value.isEmpty) return null;
    return int.tryParse(value);
  }

  Future<String?> _read(String key) async {
    try {
      final String? value = await AppSettingsDb.instance.getString(key);
      if (value == null || value.isEmpty) return null;
      return value;
    } catch (e) {
      // 库读不出来就当作「没有这个状态」，更新机制退化成每次都查，
      // 不影响 App 其它功能
      debugPrint('读取更新状态失败（$key）：$e');
      return null;
    }
  }

  Future<void> _write(String key, String value) async {
    try {
      await AppSettingsDb.instance.setString(key, value);
    } catch (e) {
      // 写不进去只影响节流和续装，不值得打断用户
      debugPrint('保存更新状态失败（$key）：$e');
    }
  }
}
