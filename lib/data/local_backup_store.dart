import 'package:flutter/services.dart';

/// 本机备份文件读写失败，[message] 直接给用户看
class LocalBackupException implements Exception {
  const LocalBackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Download/灵签记备份 里的一个备份文件
class LocalBackupEntry {
  const LocalBackupEntry({
    required this.id,
    required this.name,
    this.size,
    this.modifiedAt,
  });

  /// 删除时要用的地址：Android 10 以上是 content://，更老的系统是文件路径
  final String id;

  final String name;
  final int? size;
  final DateTime? modifiedAt;
}

/// 页面需要的本机备份能力。
///
/// 和 [WebDavApi] 一样抽成接口：页面测试换成本地假实现，
/// 运行时只有 [LocalBackupStore] 这一个真实实现。
abstract class LocalBackupApi {
  /// 按文件名写入；同名文件会被替换
  Future<void> write(String fileName, List<int> bytes);

  /// 目录里的备份文件，新的在前
  Future<List<LocalBackupEntry>> list();

  Future<void> delete(LocalBackupEntry entry);

  /// 读出一个备份文件的原始字节
  Future<List<int>> read(LocalBackupEntry entry);

  /// 给用户看的目录位置，例如 `Download/灵签记备份`
  Future<String> folderLabel();

  /// 是否已经拿到备份文件夹的读取授权。
  ///
  /// Android 10 起，卸载重装后（或系统把旧文件的归属清空时）MediaStore
  /// 会把旧备份藏起来：文件还在 Download 里，但不再归属本 App。这时需要
  /// 用户在系统里选一次文件夹、把访问权交给 App，列表才读得到它们。
  Future<bool> hasFolderAccess();

  /// 打开系统的文件夹选择器让用户授权；用户取消时返回 false
  Future<bool> requestFolderAccess();

  /// Android 9 及以下按路径直写才需要存储权限
  Future<bool> needsStoragePermission();

  /// 申请存储权限；返回用户是否同意
  Future<bool> requestStoragePermission();
}

/// 通过原生通道读写 Download/灵签记备份
class LocalBackupStore implements LocalBackupApi {
  const LocalBackupStore({
    this.channel = const MethodChannel('com.zhanbu.lingqianji/local_backup'),
  });

  final MethodChannel channel;

  /// 原生侧的中文提示原样转出来；没有消息时给一句兜底
  LocalBackupException _failure(PlatformException e, String fallback) {
    final String? message = e.message;
    return LocalBackupException(
      message == null || message.trim().isEmpty ? fallback : message,
    );
  }

  @override
  Future<void> write(String fileName, List<int> bytes) async {
    try {
      await channel.invokeMethod<void>('write', <String, Object?>{
        'name': fileName,
        'bytes': Uint8List.fromList(bytes),
      });
    } on PlatformException catch (e) {
      throw _failure(e, '写入备份文件失败，请稍后再试。');
    }
  }

  @override
  Future<List<LocalBackupEntry>> list() async {
    final List<Object?>? rows;
    try {
      rows = await channel.invokeMethod<List<Object?>>('list');
    } on PlatformException catch (e) {
      throw _failure(e, '读取本机备份列表失败，请重试。');
    }
    return <LocalBackupEntry>[
      for (final Object? row in rows ?? const <Object?>[])
        if (row is Map)
          LocalBackupEntry(
            id: (row['id'] as String?) ?? '',
            name: (row['name'] as String?) ?? '',
            size: (row['size'] as num?)?.toInt(),
            modifiedAt: switch (row['modified']) {
              final num millis => DateTime.fromMillisecondsSinceEpoch(
                millis.toInt(),
              ),
              _ => null,
            },
          ),
    ];
  }

  @override
  Future<void> delete(LocalBackupEntry entry) async {
    try {
      await channel.invokeMethod<void>('delete', <String, Object?>{
        'id': entry.id,
      });
    } on PlatformException catch (e) {
      throw _failure(e, '删除这份备份失败，请稍后再试。');
    }
  }

  @override
  Future<List<int>> read(LocalBackupEntry entry) async {
    try {
      final List<int>? bytes = await channel.invokeMethod<List<int>>(
        'read',
        <String, Object?>{'id': entry.id},
      );
      return bytes ?? const <int>[];
    } on PlatformException catch (e) {
      throw _failure(e, '读取备份文件失败，请稍后再试。');
    }
  }

  @override
  Future<String> folderLabel() async {
    try {
      final String? label = await channel.invokeMethod<String>('folderLabel');
      return (label == null || label.isEmpty) ? 'Download/灵签记备份' : label;
    } on PlatformException {
      // 位置只是给用户看的说明，读不到也别把整页弄成错误
      return 'Download/灵签记备份';
    }
  }

  @override
  Future<bool> hasFolderAccess() async {
    try {
      return await channel.invokeMethod<bool>('hasFolderAccess') ?? false;
    } catch (_) {
      // 旧安装包没有这个方法，或者平台不支持：当作没授权
      return false;
    }
  }

  @override
  Future<bool> requestFolderAccess() async {
    try {
      return await channel.invokeMethod<bool>('requestFolderAccess') ?? false;
    } on PlatformException catch (e) {
      throw _failure(e, '打不开系统的文件夹选择器，请稍后再试。');
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> needsStoragePermission() async {
    try {
      return await channel.invokeMethod<bool>('needsStoragePermission') ??
          false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> requestStoragePermission() async {
    try {
      return await channel.invokeMethod<bool>('requestStoragePermission') ??
          false;
    } on PlatformException {
      return false;
    }
  }
}
