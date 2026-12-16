import 'full_backup_service.dart';

/// 备份列表的显示口径：本机和云端共用，同一个文件在两处看起来才一样。

/// 大小按 B / KB / MB 分档：备份文件从几 KB 到几 MB 都有
String formatBackupSize(int? bytes) {
  if (bytes == null) return '大小未知';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// 兼容旧版（灵签记、观音灵课时期）留下的备份文件名
const List<String> _autoBackupPrefixes = <String>[
  kAutoBackupFilePrefix,
  'lingqianji-auto-',
  'guanyin-auto-',
];
const List<String> _recoveryCopyPrefixes = <String>[
  kRecoveryCopyFilePrefix,
  'lingqianji-before-restore-',
  'guanyin-before-restore-',
];

/// 这份文件是谁写的：自动备份、恢复前副本，还是用户自己存的
String backupKindLabel(String name) {
  if (_autoBackupPrefixes.any(name.startsWith)) return '自动';
  if (_recoveryCopyPrefixes.any(name.startsWith)) return '恢复前副本';
  return '手动';
}

String _two(int value) => value.toString().padLeft(2, '0');

/// 备份时间精确到秒：同一分钟内可能存了两份，列表里要分得开
String formatBackupStamp(DateTime at) =>
    '${at.year}-${_two(at.month)}-${_two(at.day)} '
    '${_two(at.hour)}:${_two(at.minute)}:${_two(at.second)}';

/// 列表主标题：可读时间 + 类型。
///
/// 时间取文件名里的备份时间，取不到才退回文件修改时间——同步或拷贝会改掉
/// 修改时间，用它排序会让「哪份更新」看起来是错的。
String backupEntryTitle(String name, DateTime? modifiedAt) {
  final DateTime? at = backupFileTimeFromName(name) ?? modifiedAt;
  final String kind = backupKindLabel(name);
  return at == null ? '$kind · 时间未知' : '${formatBackupStamp(at)} · $kind';
}
