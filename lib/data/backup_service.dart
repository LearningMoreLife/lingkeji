import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../models/lesson_record.dart';
import '../models/verification_status.dart';
import 'lesson_repository.dart';
import 'record_db.dart';

const String kBackupKind = 'lingkeji.backup';

/// 旧版（灵签记、观音灵课时期）导出的备份类型，仅用于兼容读取，不再写出。
const List<String> kLegacyBackupKinds = <String>[
  'lingqianji.backup',
  'guanyinLingke.backup',
];
const int kBackupFormatVersion = 1;

/// 可接受的时间戳范围，与求课时间选择器的范围保持一致，
/// 避免 1970 年或超出 DateTime 范围的值进入数据库。
final int kMinRecordTimestampMs = DateTime(2000).millisecondsSinceEpoch;
final int kMaxRecordTimestampMs = DateTime(
  2100,
  12,
  31,
  23,
  59,
  59,
  999,
).millisecondsSinceEpoch;

/// 备份相关错误：文件损坏、非本应用备份、版本不支持等。
class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 一份已通过完整校验的备份数据。
class BackupData {
  const BackupData({
    required this.exportedAt,
    required this.records,
    required this.edition,
  });

  final DateTime exportedAt;
  final List<LessonRecord> records;
  final String edition;
}

/// 备份导出文件名：lingkeji-backup-20261215_153000.json
String backupFileName(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return 'lingkeji-backup-${time.year.toString().padLeft(4, '0')}'
      '${two(time.month)}${two(time.day)}_'
      '${two(time.hour)}${two(time.minute)}${two(time.second)}.json';
}

/// 带本地时区偏移的 ISO8601 时间，例如 2026-12-15T15:30:00+08:00。
String formatBackupTimestamp(DateTime time) {
  final DateTime local = time.isUtc ? time.toLocal() : time;
  String two(int value) => value.toString().padLeft(2, '0');
  final Duration offset = local.timeZoneOffset;
  final String sign = offset.isNegative ? '-' : '+';
  final int minutes = offset.inMinutes.abs();
  final String offsetText =
      '$sign${two(minutes ~/ 60)}:${two(minutes.remainder(60))}';
  return '${local.year.toString().padLeft(4, '0')}-'
      '${two(local.month)}-${two(local.day)}T'
      '${two(local.hour)}:${two(local.minute)}:${two(local.second)}'
      '$offsetText';
}

class BackupService {
  BackupService({RecordStore? store, DateTime Function()? clock})
    : _store = store ?? RecordDb.instance,
      _clock = clock ?? DateTime.now;

  final RecordStore _store;
  final DateTime Function() _clock;

  /// 导出全部记录。内置灵课资料不写入备份。
  String buildJson(List<LessonRecord> records, {DateTime? exportedAt}) {
    final DateTime time = exportedAt ?? _clock();
    final List<Map<String, Object?>> rows = <Map<String, Object?>>[];
    for (final LessonRecord record in records) {
      final int? id = record.id;
      if (id == null) {
        throw const BackupException('存在没有主键的记录，无法导出备份。');
      }
      rows.add(<String, Object?>{
        'id': id,
        'lesson_id': record.lessonId,
        'question': record.question,
        'divined_at': record.divinedAt.millisecondsSinceEpoch,
        'verification': record.verification.code,
        'note': record.note,
        'created_at': record.createdAt.millisecondsSinceEpoch,
        'updated_at': record.updatedAt.millisecondsSinceEpoch,
      });
    }
    final Map<String, Object?> payload = <String, Object?>{
      'kind': kBackupKind,
      'formatVersion': kBackupFormatVersion,
      'edition': kLessonEdition,
      'exportedAt': formatBackupTimestamp(time),
      'records': rows,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<String> exportJson() async {
    final List<LessonRecord> records = await _store.queryAll();
    return buildJson(records);
  }

  /// 完整校验备份内容，全部通过后才返回数据；任何错误都抛 [BackupException]。
  BackupData parseJson(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const BackupException('备份文件损坏或不是有效的 JSON，无法恢复。');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const BackupException('备份文件格式不正确，无法恢复。');
    }
    final Object? kind = decoded['kind'];
    if (kind != kBackupKind && !kLegacyBackupKinds.contains(kind)) {
      if (kind is String && kind.isNotEmpty) {
        throw const BackupException('这不是灵课记的备份文件，无法恢复。');
      }
      throw const BackupException('备份文件格式不正确，无法恢复。');
    }
    final Object? formatVersion = decoded['formatVersion'];
    if (formatVersion is! int) {
      throw const BackupException('备份文件格式不正确，无法恢复。');
    }
    if (formatVersion != kBackupFormatVersion) {
      throw BackupException('不支持的备份版本（$formatVersion），无法恢复。');
    }
    final Object? edition = decoded['edition'];
    if (edition != kLessonEdition) {
      throw const BackupException('备份文件的课本版本与当前应用不一致，无法恢复。');
    }
    final Object? rawExportedAt = decoded['exportedAt'];
    final DateTime? exportedAt = rawExportedAt is String
        ? DateTime.tryParse(rawExportedAt)
        : null;
    if (exportedAt == null) {
      throw const BackupException('备份文件缺少有效的导出时间，无法恢复。');
    }
    final Object? rawRecords = decoded['records'];
    if (rawRecords is! List) {
      throw const BackupException('备份文件缺少记录列表，无法恢复。');
    }

    final List<LessonRecord> records = <LessonRecord>[];
    final Set<int> ids = <int>{};
    for (int index = 0; index < rawRecords.length; index++) {
      final Object? item = rawRecords[index];
      if (item is! Map<String, dynamic>) {
        throw const BackupException('备份文件中的记录数据有误，无法恢复。');
      }
      final Object? id = item['id'];
      final Object? lessonId = item['lesson_id'];
      final Object? question = item['question'];
      final Object? divinedAt = item['divined_at'];
      final Object? verification = item['verification'];
      final Object? note = item['note'];
      final Object? createdAt = item['created_at'];
      final Object? updatedAt = item['updated_at'];

      if (id is! int || id <= 0 || !ids.add(id)) {
        throw const BackupException('备份文件中的记录主键有误，无法恢复。');
      }
      if (lessonId is! int || lessonId < 1 || lessonId > 32) {
        throw const BackupException('备份文件中的课号超出 1–32 范围，无法恢复。');
      }
      if (question is! String || note is! String) {
        throw const BackupException('备份文件中的记录字段有误，无法恢复。');
      }
      bool validTimestamp(int value) =>
          value >= kMinRecordTimestampMs && value <= kMaxRecordTimestampMs;
      if (divinedAt is! int ||
          !validTimestamp(divinedAt) ||
          createdAt is! int ||
          !validTimestamp(createdAt) ||
          updatedAt is! int ||
          !validTimestamp(updatedAt)) {
        throw const BackupException('备份文件中的时间字段有误，无法恢复。');
      }
      final VerificationStatus? status = VerificationStatus.tryFromCode(
        verification,
      );
      if (status == null) {
        throw const BackupException('备份文件中的应验状态有误，无法恢复。');
      }

      records.add(
        LessonRecord(
          id: id,
          lessonId: lessonId,
          question: question,
          divinedAt: DateTime.fromMillisecondsSinceEpoch(divinedAt),
          verification: status,
          note: note,
          createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedAt),
        ),
      );
    }

    return BackupData(
      exportedAt: exportedAt.toLocal(),
      records: List<LessonRecord>.unmodifiable(records),
      edition: edition as String,
    );
  }

  /// 清空本机记录并写入备份记录；失败时事务回滚，本机数据保持原样。
  Future<int> restore(BackupData data) async {
    try {
      await _store.replaceAll(data.records);
      return data.records.length;
    } on BackupException {
      rethrow;
    } catch (_) {
      throw const BackupException('恢复失败，本机记录没有任何改动。');
    }
  }
}

/// 文件选择/读取/保存的抽象，方便测试替换；运行时使用系统文件选择器。
abstract class BackupFileIo {
  /// 让用户选择保存位置并写入 JSON；返回是否已保存（取消时返回 false）。
  Future<bool> saveJson(String fileName, String content);

  /// 让用户选择 JSON 文件并读出文本；取消时返回 null。
  Future<String?> pickJsonText();
}

class SystemBackupFileIo implements BackupFileIo {
  const SystemBackupFileIo();

  @override
  Future<bool> saveJson(String fileName, String content) async {
    final Uint8List bytes = Uint8List.fromList(utf8.encode(content));
    final Uri? result = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/json',
      dialogTitle: '保存灵课备份',
    );
    return result != null;
  }

  @override
  Future<String?> pickJsonText() async {
    // 不用扩展名/MIME 过滤：部分 Android 文件提供方会把 .json 标成
    // application/octet-stream 导致文件变灰无法选择。内容由 parseJson 完整校验。
    final PlatformFile? file = await FilePicker.pickFile(
      dialogTitle: '选择灵课备份文件',
      type: FileType.any,
    );
    if (file == null) return null;
    final Uint8List bytes = await file.readAsBytes();
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw const BackupException('备份文件损坏或不是有效的文本文件，无法恢复。');
    }
  }
}
