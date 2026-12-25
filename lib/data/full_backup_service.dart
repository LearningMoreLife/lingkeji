import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:sqflite/sqflite.dart';

import '../models/lesson_record.dart';
import '../models/record_event.dart';
import '../models/record_tag.dart';
import '../models/verification_status.dart';
import 'ai_analysis_store.dart';
import 'app_settings_db.dart';
import 'backup_settings.dart';
import 'backup_service.dart' as legacy;
import 'record_db.dart';

/// 备份文件的类型标记，恢复时先认这个，免得把旧格式或别的 App 的 JSON 当备份。
const String kFullBackupKind = 'lingkeji.fullBackup';

/// 旧版（灵签记、观音灵课时期）整份备份类型，仅用于兼容读取。
const List<String> kLegacyFullBackupKinds = <String>[
  'lingqianji.fullBackup',
  'guanyinLingke.fullBackup',
];

/// 当前快照格式版本。字段名和表结构变了才需要加，读到更大的版本拒绝恢复。
const int kFullBackupFormatVersion = 1;

/// 备份里包含的表，顺序固定：导出、解析、覆盖恢复都按它走。
/// 新增表一律追加到末尾，旧备份文件里没有该表时按空表处理。
const List<String> kFullBackupTables = <String>[
  RecordDb.tableName,
  kTagTable,
  kRecordTagTable,
  kEventTable,
  kAppSettingTable,
  kAiAnalysisTable,
];

const Map<String, String> _tableOrderBy = <String, String>{
  RecordDb.tableName: 'id ASC',
  kTagTable: 'id ASC',
  kRecordTagTable: 'record_id ASC, tag_id ASC',
  kEventTable: 'id ASC',
  kAppSettingTable: 'key ASC',
  kAiAnalysisTable: 'record_id ASC',
};

const List<String> _restoreClearOrder = <String>[
  kRecordTagTable,
  kAiAnalysisTable,
  RecordDb.tableName,
  kTagTable,
  kEventTable,
  kAppSettingTable,
];

const List<String> _restoreInsertOrder = <String>[
  kAppSettingTable,
  kTagTable,
  kEventTable,
  RecordDb.tableName,
  kRecordTagTable,
  kAiAnalysisTable,
];

const String kManualBackupFilePrefix = 'lingkeji-backup-';
const String kAutoBackupFilePrefix = 'lingkeji-auto-';
const String kRecoveryCopyFilePrefix = 'lingkeji-before-restore-';

String backupFileName(DateTime time) =>
    '$kManualBackupFilePrefix${_backupFileStamp(time)}.json';

String autoBackupFileName(DateTime time) =>
    '$kAutoBackupFilePrefix${_backupFileStamp(time)}.json';

String _backupFileStamp(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${time.year}${two(time.month)}${two(time.day)}'
      '_${two(time.hour)}${two(time.minute)}${two(time.second)}';
}

DateTime? backupFileTimeFromName(String name) {
  final RegExpMatch? match = RegExp(
    r'^(?:lingkeji-backup-|lingkeji-auto-|lingkeji-before-restore-|'
    r'lingqianji-backup-|lingqianji-auto-|lingqianji-before-restore-|'
    r'guanyin-backup-|guanyin-auto-|guanyin-before-restore-)'
    r'(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})\.json$',
  ).firstMatch(name);
  if (match == null) return null;
  int part(int index) => int.tryParse(match.group(index) ?? '') ?? -1;
  final int year = part(1);
  final int month = part(2);
  final int day = part(3);
  final int hour = part(4);
  final int minute = part(5);
  final int second = part(6);
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  if (hour > 23 || minute > 59 || second > 59) return null;
  final DateTime parsed = DateTime(year, month, day, hour, minute, second);
  if (parsed.month != month || parsed.day != day) return null;
  return parsed;
}

/// 读取任意一份本应用的备份：新整份格式或旧 v1 记录格式。
FullBackupData parseBackupText(String content) {
  Object? decoded;
  try {
    decoded = jsonDecode(content);
  } catch (_) {
    throw const FullBackupException('备份文件内容已损坏，无法读取。');
  }
  if (decoded is Map &&
      (decoded['kind'] == legacy.kBackupKind ||
          legacy.kLegacyBackupKinds.contains(decoded['kind']))) {
    try {
      return FullBackupData.fromLegacy(
        legacy.BackupService().parseJson(content),
      );
    } on legacy.BackupException catch (e) {
      throw FullBackupException(e.message);
    }
  }
  return FullBackupData.fromJson(content);
}

List<Map<String, Object?>> withoutDeviceLocalSettings(
  List<Map<String, Object?>> rows,
) {
  return rows.where((Map<String, Object?> row) {
    final String key = (row['key'] as String?) ?? '';
    return !isDeviceLocalSettingKey(key);
  }).toList();
}

/// 一次备份里有什么，给页面写「12 条记录、3 个标签」这类说明用。
class BackupSummary {
  const BackupSummary({
    required this.exportedAt,
    required this.appVersion,
    required this.formatVersion,
    required this.records,
    required this.tags,
    required this.events,
  });

  final DateTime exportedAt;
  final String appVersion;
  final int formatVersion;
  final int records;
  final int tags;
  final int events;

  int get totalRows => records + tags + events;

  String get exportedAtLabel {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${exportedAt.year}-${two(exportedAt.month)}-${two(exportedAt.day)} '
        '${two(exportedAt.hour)}:${two(exportedAt.minute)}'
        ':${two(exportedAt.second)}';
  }

  String get contentLabel {
    final List<String> parts = <String>[
      if (records > 0) '$records 条记录',
      if (tags > 0) '$tags 个标签',
      if (events > 0) '$events 个事件',
    ];
    return parts.isEmpty ? '没有数据' : parts.join(' · ');
  }

  String get fullContentLabel => '$records 条记录 · $tags 个标签 · $events 个事件';
}

class FullBackupException implements Exception {
  const FullBackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

class BackupMergeResult {
  const BackupMergeResult({
    required this.imported,
    required this.duplicates,
    required this.createdTags,
    required this.createdEvents,
  });

  final int imported;
  final int duplicates;
  final int createdTags;
  final int createdEvents;
}

class RestoreResult {
  const RestoreResult({
    required this.records,
    required this.tags,
    required this.events,
  });

  final int records;
  final int tags;
  final int events;
}

/// 一份完整快照。行是数据库原始列的 map，id 原样保留。
class FullBackupData {
  FullBackupData({
    required Map<String, List<Map<String, Object?>>> tables,
    required this.exportedAt,
    this.appVersion = '',
    this.formatVersion = kFullBackupFormatVersion,
  }) : tables = Map<String, List<Map<String, Object?>>>.unmodifiable(
         tables.map(
           (String key, List<Map<String, Object?>> value) =>
               MapEntry<String, List<Map<String, Object?>>>(
                 key,
                 List<Map<String, Object?>>.unmodifiable(value),
               ),
         ),
       );

  final Map<String, List<Map<String, Object?>>> tables;
  final DateTime exportedAt;
  final String appVersion;
  final int formatVersion;

  List<Map<String, Object?>> tableRows(String table) =>
      tables[table] ?? const <Map<String, Object?>>[];

  BackupSummary get summary => BackupSummary(
    exportedAt: exportedAt,
    appVersion: appVersion,
    formatVersion: formatVersion,
    records: tableRows(RecordDb.tableName).length,
    tags: tableRows(kTagTable).length,
    events: tableRows(kEventTable).length,
  );

  String toJson() {
    return jsonEncode(<String, Object?>{
      'kind': kFullBackupKind,
      'formatVersion': formatVersion,
      'appVersion': appVersion,
      'exportedAt': exportedAt.toIso8601String(),
      'tables': _contentTables,
    });
  }

  String tablesFingerprintSource() => jsonEncode(_contentTables);

  Map<String, Object?> get _contentTables => <String, Object?>{
    for (final String table in kFullBackupTables)
      table: table == kAppSettingTable
          ? withoutDeviceLocalSettings(tableRows(table))
          : tableRows(table),
  };

  static FullBackupData fromJson(String source) {
    Object? decoded;
    try {
      decoded = jsonDecode(source);
    } catch (_) {
      throw const FullBackupException('备份文件内容已损坏，无法读取。');
    }
    if (decoded is! Map) {
      throw const FullBackupException('这份文件不是本 App 的完整备份。');
    }
    final Map<String, Object?> root = <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in decoded.entries)
        entry.key.toString(): entry.value,
    };

    if (root['kind'] != kFullBackupKind &&
        !kLegacyFullBackupKinds.contains(root['kind'])) {
      throw const FullBackupException('这份文件不是本 App 的完整备份。');
    }

    final Object? rawVersion = root['formatVersion'];
    if (rawVersion is! int) {
      throw const FullBackupException('这份文件不是本 App 的完整备份。');
    }
    if (rawVersion > kFullBackupFormatVersion) {
      throw const FullBackupException('这份备份来自更新的版本，请先升级 App 再恢复。');
    }
    if (rawVersion != kFullBackupFormatVersion) {
      throw const FullBackupException('这份文件不是本 App 的完整备份。');
    }

    final Object? rawTables = root['tables'];
    if (rawTables is! Map) {
      throw const FullBackupException('这份文件不是本 App 的完整备份。');
    }
    final Map<String, Object?> tableMap = <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in rawTables.entries)
        entry.key.toString(): entry.value,
    };

    final Map<String, List<Map<String, Object?>>> tables =
        <String, List<Map<String, Object?>>>{};
    for (final String table in kFullBackupTables) {
      final Object? rawRows = tableMap[table];
      if (rawRows == null) continue;
      if (rawRows is! List) {
        throw FullBackupException('备份文件内容已损坏，无法读取「$table」表。');
      }
      tables[table] = <Map<String, Object?>>[
        for (final Object? row in rawRows) _readRow(row),
      ];
    }

    final Object? rawExportedAt = root['exportedAt'];
    final DateTime? exportedAt = rawExportedAt is String
        ? DateTime.tryParse(rawExportedAt)
        : null;
    if (exportedAt == null) {
      throw const FullBackupException('这份文件不是本 App 的完整备份。');
    }

    final String appVersion = root['appVersion'] is String
        ? root['appVersion']! as String
        : '';

    return FullBackupData(
      tables: tables,
      exportedAt: exportedAt,
      appVersion: appVersion,
      formatVersion: rawVersion,
    );
  }

  /// 旧版 v1 记录备份（`lingqianji.backup`、`guanyinLingke.backup`）只有记录，
  /// 转换成完整快照后走同一套恢复流程。
  static FullBackupData fromLegacy(legacy.BackupData data) {
    final List<Map<String, Object?>> records = <Map<String, Object?>>[];
    for (final LessonRecord record in data.records) {
      records.add(record.toDbMap(includeId: true));
    }
    return FullBackupData(
      tables: <String, List<Map<String, Object?>>>{RecordDb.tableName: records},
      exportedAt: data.exportedAt,
    );
  }

  static Map<String, Object?> _readRow(Object? row) {
    if (row is! Map) {
      throw const FullBackupException('备份文件内容已损坏，无法读取。');
    }
    final Map<String, Object?> values = <String, Object?>{};
    for (final MapEntry<Object?, Object?> entry in row.entries) {
      final Object? value = entry.value;
      if (value != null && value is! num && value is! String) {
        throw const FullBackupException('备份文件内容已损坏，无法读取。');
      }
      values[entry.key.toString()] = value;
    }
    return values;
  }
}

abstract class FullBackupApi {
  Future<BackupSummary> currentSummary();
  Future<FullBackupData> collect({String appVersion = ''});
  Future<RestoreResult> restoreReplace(FullBackupData data);
  Future<BackupMergeResult> mergeRecords(FullBackupData data);
}

class FullBackupService implements FullBackupApi {
  FullBackupService({Future<Database> Function()? database})
    : _database = database ?? (() => RecordDb.instance.database);

  static final FullBackupService instance = FullBackupService();

  final Future<Database> Function() _database;

  Future<Database> get _db => _database();

  @override
  Future<BackupSummary> currentSummary() async {
    try {
      final Database db = await _db;
      return BackupSummary(
        exportedAt: DateTime.now(),
        appVersion: '',
        formatVersion: kFullBackupFormatVersion,
        records: await _count(db, RecordDb.tableName),
        tags: await _count(db, kTagTable),
        events: await _count(db, kEventTable),
      );
    } catch (e, stack) {
      debugPrint('读取备份概况失败：$e\n$stack');
      throw const FullBackupException('读取本机数据失败，请稍后再试。');
    }
  }

  @override
  Future<FullBackupData> collect({String appVersion = ''}) async {
    try {
      final Database db = await _db;
      final DateTime exportedAt = DateTime.now();
      final Map<String, List<Map<String, Object?>>> tables = await db
          .transaction((Transaction txn) async {
            final Map<String, List<Map<String, Object?>>> result =
                <String, List<Map<String, Object?>>>{};
            for (final String table in kFullBackupTables) {
              final List<Map<String, Object?>> rows = await txn.query(
                table,
                orderBy: _tableOrderBy[table],
              );
              result[table] = table == kAppSettingTable
                  ? withoutDeviceLocalSettings(rows)
                  : rows;
            }
            return result;
          });
      return FullBackupData(
        tables: tables,
        exportedAt: exportedAt,
        appVersion: appVersion.trim(),
      );
    } catch (e, stack) {
      debugPrint('导出完整备份失败：$e\n$stack');
      throw const FullBackupException('读取本机数据失败，请稍后再试。');
    }
  }

  @override
  Future<RestoreResult> restoreReplace(FullBackupData data) async {
    try {
      final Database db = await _db;
      return await db.transaction((Transaction txn) async {
        final List<Map<String, Object?>> localSettings =
            (await txn.query(kAppSettingTable))
                .where(
                  (Map<String, Object?> row) =>
                      isDeviceLocalSettingKey((row['key'] as String?) ?? ''),
                )
                .toList();

        for (final String table in _restoreClearOrder) {
          await txn.delete(table);
        }

        final Map<String, int> counts = <String, int>{};
        for (final String table in _restoreInsertOrder) {
          final List<Map<String, Object?>> rows = table == kAppSettingTable
              ? withoutDeviceLocalSettings(data.tableRows(table))
              : data.tableRows(table);
          for (final Map<String, Object?> row in rows) {
            await txn.insert(table, row);
          }
          counts[table] = rows.length;
        }
        for (final Map<String, Object?> row in localSettings) {
          await txn.insert(kAppSettingTable, row);
        }

        return RestoreResult(
          records: counts[RecordDb.tableName] ?? 0,
          tags: counts[kTagTable] ?? 0,
          events: counts[kEventTable] ?? 0,
        );
      });
    } catch (e, stack) {
      if (e is DatabaseException) {
        debugPrint('覆盖恢复失败：SQLite ${e.getResultCode()}\n$stack');
        if (e.isNoSuchTableError() ||
            e.toString().contains('has no column named ')) {
          throw const FullBackupException('这份备份与当前版本的数据结构不兼容，本机数据没有改动。');
        }
      } else {
        debugPrint('覆盖恢复失败：$e\n$stack');
      }
      throw const FullBackupException('恢复失败，本机数据没有改动。');
    }
  }

  @override
  Future<BackupMergeResult> mergeRecords(FullBackupData data) async {
    try {
      final Database db = await _db;
      return await db.transaction((Transaction txn) async {
        final Map<int, String> backupTagNames = <int, String>{};
        for (final Map<String, Object?> row in data.tableRows(kTagTable)) {
          final int? id = _readIntOrNull(row['id']);
          final String name = (row['name'] as String? ?? '').trim();
          if (id != null && name.isNotEmpty) backupTagNames[id] = name;
        }
        final Map<int, List<int>> backupRecordTags = <int, List<int>>{};
        for (final Map<String, Object?> row in data.tableRows(
          kRecordTagTable,
        )) {
          final int? recordId = _readIntOrNull(row['record_id']);
          final int? tagId = _readIntOrNull(row['tag_id']);
          if (recordId == null || tagId == null) continue;
          backupRecordTags.putIfAbsent(recordId, () => <int>[]).add(tagId);
        }
        final Map<int, Map<String, Object?>> backupEvents =
            <int, Map<String, Object?>>{};
        for (final Map<String, Object?> row in data.tableRows(kEventTable)) {
          final int? id = _readIntOrNull(row['id']);
          if (id != null) backupEvents[id] = row;
        }

        final Map<String, int> localTagIds = <String, int>{};
        for (final Map<String, Object?> row in await txn.query(kTagTable)) {
          final RecordTag tag = RecordTag.fromMap(row);
          localTagIds.putIfAbsent(tag.name, () => tag.id);
        }
        final Map<String, Map<String, Object?>> localEvents =
            <String, Map<String, Object?>>{};
        for (final Map<String, Object?> row in await txn.query(kEventTable)) {
          final String name = (row['name'] as String? ?? '').trim();
          if (name.isEmpty) continue;
          localEvents.putIfAbsent(name, () => row);
        }

        final Set<String> existingKeys = <String>{};
        for (final Map<String, Object?> row in await txn.query(
          RecordDb.tableName,
        )) {
          existingKeys.add(duplicateKey(LessonRecord.fromDbMap(row)));
        }

        int duplicates = 0;
        final List<Map<String, Object?>> rows = data.tableRows(
          RecordDb.tableName,
        );
        final List<_MergeCandidate> candidates = <_MergeCandidate>[];
        for (int index = 0; index < rows.length; index++) {
          final Map<String, Object?> row = rows[index];
          final LessonRecord record = _recordFromBackupRow(row);
          if (!existingKeys.add(duplicateKey(record))) {
            duplicates++;
            continue;
          }
          final int? backupId = _readIntOrNull(row['id']);
          candidates.add(
            _MergeCandidate(
              order: index,
              record: record,
              tagIds: backupId == null
                  ? const <int>[]
                  : (backupRecordTags[backupId] ?? const <int>[]),
            ),
          );
        }

        candidates.sort((_MergeCandidate a, _MergeCandidate b) {
          final int byTime = a.record.divinedAt.compareTo(b.record.divinedAt);
          return byTime != 0 ? byTime : a.order.compareTo(b.order);
        });

        int imported = 0;
        int createdTags = 0;
        int createdEvents = 0;
        for (final _MergeCandidate candidate in candidates) {
          final List<int> tagIds = <int>[];
          for (final int backupTagId in candidate.tagIds) {
            final String name = backupTagNames[backupTagId] ?? '';
            if (name.isEmpty) continue;
            int? localId = localTagIds[name];
            if (localId == null) {
              localId = await txn.insert(kTagTable, <String, Object?>{
                'name': name,
              });
              localTagIds[name] = localId;
              createdTags++;
            }
            if (!tagIds.contains(localId)) tagIds.add(localId);
          }

          int? eventId;
          final int? backupEventId = candidate.record.eventId;
          if (backupEventId != null) {
            final Map<String, Object?>? backupEvent =
                backupEvents[backupEventId];
            final String name = (backupEvent?['name'] as String? ?? '').trim();
            if (name.isNotEmpty) {
              final Map<String, Object?>? localEvent = localEvents[name];
              if (localEvent == null) {
                eventId = await txn.insert(kEventTable, <String, Object?>{
                  'name': name,
                  'description': backupEvent?['description'],
                  'is_archived':
                      _readIntOrNull(backupEvent?['is_archived']) ?? 0,
                  'created_at':
                      _readIntOrNull(backupEvent?['created_at']) ??
                      DateTime.now().millisecondsSinceEpoch,
                });
                localEvents[name] = <String, Object?>{
                  'id': eventId,
                  'name': name,
                };
                createdEvents++;
              } else {
                eventId = _readIntOrNull(localEvent['id']);
              }
            }
          }

          final Map<String, Object?> values = candidate.record.toDbMap();
          values['event_id'] = eventId;
          final int recordId = await txn.insert(RecordDb.tableName, values);
          for (final int tagId in tagIds) {
            await txn.insert(kRecordTagTable, <String, Object?>{
              'record_id': recordId,
              'tag_id': tagId,
            });
          }
          imported++;
        }

        return BackupMergeResult(
          imported: imported,
          duplicates: duplicates,
          createdTags: createdTags,
          createdEvents: createdEvents,
        );
      });
    } catch (e, stack) {
      if (e is FullBackupException) rethrow;
      debugPrint('合并记录失败：$e\n$stack');
      throw const FullBackupException('导入记录失败，本机数据没有改动。');
    }
  }

  /// 合并判重：所属课种、求课时间（精确到分钟）、编号、所问事项、备注和应验状态。
  static String duplicateKey(LessonRecord record) =>
      '${record.packId}'
      '|${record.divinedAt.millisecondsSinceEpoch ~/ 60000}'
      '|${record.lessonId}|${record.question}|${record.note}'
      '|${record.verification.code}';

  /// 从备份行还原记录并校验固定编码字段，坏数据不写进本机。
  static LessonRecord _recordFromBackupRow(Map<String, Object?> row) {
    final LessonRecord record = LessonRecord.fromDbMap(row);
    final Object? rawId = row['id'];
    final Object? rawPack = row['pack_id'];
    final Object? rawLesson = row['lesson_id'];
    final Object? rawVerification = row['verification'];
    final Object? rawDivined = row['divined_at'];
    final Object? rawCreated = row['created_at'];
    final Object? rawUpdated = row['updated_at'];
    bool validTimestamp(Object? value) =>
        value is int &&
        value >= legacy.kMinRecordTimestampMs &&
        value <= legacy.kMaxRecordTimestampMs;
    if (rawId is! int ||
        rawId <= 0 ||
        (rawPack != null && (rawPack is! String || rawPack.trim().isEmpty)) ||
        rawLesson is! int ||
        rawLesson < 1 ||
        rawLesson > 1000 ||
        VerificationStatus.tryFromCode(rawVerification) == null ||
        !validTimestamp(rawDivined) ||
        !validTimestamp(rawCreated) ||
        !validTimestamp(rawUpdated)) {
      throw const FullBackupException('备份文件中的记录数据有误，本机数据没有改动。');
    }
    return record;
  }

  Future<int> _count(Database db, String table) async {
    final List<Map<String, Object?>> rows = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM $table',
    );
    return _readIntOrNull(rows.isEmpty ? null : rows.first['total']) ?? 0;
  }

  static int? _readIntOrNull(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }
}

class _MergeCandidate {
  const _MergeCandidate({
    required this.order,
    required this.record,
    required this.tagIds,
  });

  final int order;
  final LessonRecord record;
  final List<int> tagIds;
}
