import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path_provider/path_provider.dart';

import 'full_backup_service.dart';
import 'local_backup_store.dart';

/// 恢复前副本的文件名：`guanyin-before-restore-20261208_143215.json`
String recoveryCopyFileName(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '$kRecoveryCopyFilePrefix${time.year}${two(time.month)}'
      '${two(time.day)}_${two(time.hour)}${two(time.minute)}'
      '${two(time.second)}.json';
}

/// 这份副本最后落在哪里。
enum RecoveryCopyPlace {
  /// 手机的 Download/观音备份，用户看得见、能拷走，卸载后仍在
  download,

  /// App 私有目录：只在公共目录写不进去时兜底，卸载或清除数据后消失
  appPrivate,
}

class RecoveryCopyPlacement {
  const RecoveryCopyPlacement({required this.fileName, required this.place});

  final String fileName;
  final RecoveryCopyPlace place;

  bool get isPrivate => place == RecoveryCopyPlace.appPrivate;
}

/// 两份目录都写不进去时抛出；[message] 直接给用户看
class RecoveryCopyException implements Exception {
  const RecoveryCopyException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 恢复前副本的读写。
///
/// 公共目录那份不在这里列：它和普通备份在一起，由本机列表页统一读。
/// 这里只额外负责应用内兜底那份，所以接口上只有 private 三件事。
abstract class RecoveryCopyApi {
  /// 先写公共目录，失败自动落应用私有目录
  Future<RecoveryCopyPlacement> write(String fileName, List<int> bytes);

  Future<List<LocalBackupEntry>> listPrivate();

  Future<List<int>> readPrivate(LocalBackupEntry entry);

  Future<void> deletePrivate(LocalBackupEntry entry);
}

/// 真实实现：公共目录走 [LocalBackupStore]，私有目录用 path_provider 拿位置。
class RecoveryCopyStore implements RecoveryCopyApi {
  const RecoveryCopyStore({this.localStore, this.directory});

  /// 公共目录的写入入口；测试里换成内存实现
  final LocalBackupApi? localStore;

  /// 应用私有目录；测试里换成临时目录
  final Future<Directory> Function()? directory;

  static const String _privateFolderName = 'recovery_copies';

  Future<Directory> _privateDir() async {
    final Future<Directory> Function()? custom = directory;
    final Directory base =
        custom != null ? await custom() : await getApplicationDocumentsDirectory();
    final Directory dir = Directory(
      '${base.path}${Platform.pathSeparator}$_privateFolderName',
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  @override
  Future<RecoveryCopyPlacement> write(
    String fileName,
    List<int> bytes,
  ) async {
    Object? publicError;
    try {
      await (localStore ?? const LocalBackupStore()).write(fileName, bytes);
      return RecoveryCopyPlacement(
        fileName: fileName,
        place: RecoveryCopyPlace.download,
      );
    } catch (e) {
      publicError = e;
      debugPrint('恢复前副本写入公共目录失败，改用应用内目录：$e');
    }

    try {
      final Directory dir = await _privateDir();
      final File file =
          File('${dir.path}${Platform.pathSeparator}$fileName');
      await file.writeAsBytes(bytes, flush: true);
      return RecoveryCopyPlacement(
        fileName: fileName,
        place: RecoveryCopyPlace.appPrivate,
      );
    } catch (e) {
      debugPrint('恢复前副本写入应用内目录失败：$e');
      throw RecoveryCopyException(
        publicError is LocalBackupException
            ? publicError.message
            : '没能保存当前数据的副本，请稍后再试。',
      );
    }
  }

  @override
  Future<List<LocalBackupEntry>> listPrivate() async {
    try {
      final Directory dir = await _privateDir();
      final List<FileSystemEntity> items = await dir.list().toList();
      final List<LocalBackupEntry> entries = <LocalBackupEntry>[];
      for (final FileSystemEntity item in items) {
        if (item is! File) continue;
        final String name = item.uri.pathSegments.last;
        if (!name.startsWith(kRecoveryCopyFilePrefix)) continue;
        final FileStat stat = await item.stat();
        entries.add(
          LocalBackupEntry(
            id: item.path,
            name: name,
            size: stat.size,
            modifiedAt: stat.modified,
          ),
        );
      }
      entries.sort(
        (LocalBackupEntry a, LocalBackupEntry b) =>
            (b.modifiedAt ?? DateTime(1970)).compareTo(
          a.modifiedAt ?? DateTime(1970),
        ),
      );
      return entries;
    } catch (e) {
      // 私有目录读不出来不该让整页报错：公共目录那份才是常规路径
      debugPrint('读取应用内恢复副本失败：$e');
      return const <LocalBackupEntry>[];
    }
  }

  @override
  Future<List<int>> readPrivate(LocalBackupEntry entry) async {
    try {
      return await File(entry.id).readAsBytes();
    } catch (e) {
      debugPrint('读取应用内恢复副本失败：$e');
      throw const RecoveryCopyException('读取这份副本失败，可能已经被删除了。');
    }
  }

  @override
  Future<void> deletePrivate(LocalBackupEntry entry) async {
    try {
      final File file = File(entry.id);
      if (await file.exists()) await file.delete();
    } catch (e) {
      debugPrint('删除应用内恢复副本失败：$e');
      throw const RecoveryCopyException('删除这份副本失败，请稍后再试。');
    }
  }
}
