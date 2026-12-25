import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/lesson_record.dart';
import '../models/record_event.dart';
import '../models/record_tag.dart';
import '../models/verification_status.dart';
import 'ai_analysis_store.dart';
import 'event_db.dart';
import 'record_import.dart';
import 'tag_storage.dart';

/// 记录读写能力。抽象出来是为了在测试中替换内存实现，运行时唯一实现是 [RecordDb]。
abstract class RecordStore {
  Future<List<LessonRecord>> queryAll();

  Future<LessonRecord?> queryById(int id);

  Future<int> insert(LessonRecord record);

  Future<int> update(LessonRecord record);

  Future<int> updateVerification(
    int id,
    VerificationStatus verification,
    DateTime updatedAt,
  );

  Future<int> delete(int id);

  Future<int> deleteByIds(List<int> ids);

  /// 多选批量改标签：加、去在同一个事务里完成，返回实际有变化的记录数。
  Future<int> applyTags(
    List<int> recordIds, {
    List<RecordTag>? add,
    List<RecordTag>? remove,
  });

  Future<int> count();

  /// 覆盖恢复：在一个事务中清空旧记录并写入全部备份记录，失败整体回滚。
  Future<void> replaceAll(List<LessonRecord> records);
}

/// 本应用的 SQLite 数据库：`lingkeji.db`。
///
/// v1 只有 `lesson_record`；v2 增加标签、事件、设置表与记录的事件归属列；
/// v3 增加 `pack_id`（内容包），并放宽编号上限以容纳 100 签等课种；
/// v4 增加 `ai_analysis`（每条记录最新一份 AI 解读）。
class RecordDb implements RecordStore {
  RecordDb._({this._factory, this._pathOverride});

  final DatabaseFactory? _factory;
  final String? _pathOverride;

  static final RecordDb instance = RecordDb._();

  @visibleForTesting
  factory RecordDb.forTesting(DatabaseFactory factory, {String? path}) {
    return RecordDb._(
      factory: factory,
      pathOverride: path ?? inMemoryDatabasePath,
    );
  }

  static const String dbName = 'lingkeji.db';
  static const int dbVersion = 4;
  static const String tableName = 'lesson_record';

  static const String createTableSql = '''
CREATE TABLE $tableName (
    id INTEGER PRIMARY KEY AUTOINCREMENT,

    pack_id TEXT NOT NULL DEFAULT 'guanyin',

    lesson_id INTEGER NOT NULL
        CHECK(lesson_id BETWEEN 1 AND 1000),

    question TEXT NOT NULL DEFAULT '',

    divined_at INTEGER NOT NULL,

    verification INTEGER NOT NULL DEFAULT 1
        CHECK(verification IN (0, 1, 2)),

    note TEXT NOT NULL DEFAULT '',

    created_at INTEGER NOT NULL,

    updated_at INTEGER NOT NULL,

    event_id INTEGER
)''';

  static const String createTimeIndexSql =
      'CREATE INDEX idx_record_time ON $tableName(divined_at DESC)';

  static const String createLessonIndexSql =
      'CREATE INDEX idx_record_lesson ON $tableName(pack_id, lesson_id)';

  static const String _createSettingsSql = '''
CREATE TABLE app_setting (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
)''';

  Database? _database;

  /// 给其它 DAO（标签、事件、设置、整份备份）复用的同一个连接。
  Future<Database> get database => _db;

  Future<Database> get _db async {
    final Database? opened = _database;
    if (opened != null && opened.isOpen) return opened;

    final DatabaseFactory factory = _factory ?? databaseFactory;
    final String path;
    if (_pathOverride != null) {
      path = _pathOverride;
    } else {
      final String dir = await factory.getDatabasesPath();
      path = p.join(dir, dbName);
    }

    final OpenDatabaseOptions options = OpenDatabaseOptions(
      version: dbVersion,
      onCreate: (Database db, int version) async {
        await db.execute(createTableSql);
        await db.execute(createTimeIndexSql);
        await db.execute(createLessonIndexSql);
        await db.execute(_createSettingsSql);
        await createTagTables(db);
        await createEventTable(db);
        await createAiAnalysisTable(db);
      },
      onUpgrade: (Database db, int oldVersion, int newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            'ALTER TABLE $tableName ADD COLUMN event_id INTEGER',
          );
          await db.execute(_createSettingsSql);
          await createTagTables(db);
          await createEventTable(db);
        }
        if (oldVersion < 3) {
          await _migrateToV3(db);
        }
        if (oldVersion < 4) {
          await createAiAnalysisTable(db);
        }
      },
    );
    final Database db = await factory.openDatabase(path, options: options);
    _database = db;
    return db;
  }

  /// v2 → v3：重建记录表（加 pack_id、放宽编号 CHECK），旧记录全部归入观音灵课。
  static Future<void> _migrateToV3(DatabaseExecutor db) async {
    const String legacy = '${tableName}_v2';
    await db.execute('ALTER TABLE $tableName RENAME TO $legacy');
    await db.execute(createTableSql);
    await db.execute('''
INSERT INTO $tableName (
  id, pack_id, lesson_id, question, divined_at, verification,
  note, created_at, updated_at, event_id
)
SELECT id, 'guanyin', lesson_id, question, divined_at, verification,
       note, created_at, updated_at, event_id
FROM $legacy
''');
    await db.execute('DROP TABLE $legacy');
    await db.execute(createTimeIndexSql);
    await db.execute(createLessonIndexSql);
  }

  Future<List<LessonRecord>> _attachTags(
    DatabaseExecutor db,
    List<Map<String, Object?>> rows,
  ) async {
    final Map<int, List<RecordTag>> tags = await readRecordTags(db);
    return rows.map((Map<String, Object?> row) {
      final LessonRecord record = LessonRecord.fromDbMap(row);
      return record.withTags(tags[record.id] ?? const <RecordTag>[]);
    }).toList(growable: false);
  }

  @override
  Future<List<LessonRecord>> queryAll() async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows = await db.query(
      tableName,
      orderBy: 'divined_at DESC, id DESC',
    );
    return _attachTags(db, rows);
  }

  @override
  Future<LessonRecord?> queryById(int id) async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows = await db.query(
      tableName,
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final LessonRecord record = LessonRecord.fromDbMap(rows.first);
    final Map<int, List<RecordTag>> tags =
        await readRecordTags(db, recordIds: <int>[id]);
    return record.withTags(tags[id] ?? const <RecordTag>[]);
  }

  @override
  Future<int> insert(LessonRecord record) async {
    final Database db = await _db;
    return db.transaction((Transaction txn) async {
      final int id = await txn.insert(tableName, record.toDbMap());
      await replaceRecordTags(txn, id, record.tags);
      return id;
    });
  }

  @override
  Future<int> update(LessonRecord record) async {
    final int? id = record.id;
    if (id == null) {
      throw ArgumentError('更新记录时必须带 id');
    }
    final Database db = await _db;
    return db.transaction((Transaction txn) async {
      final int updated = await txn.update(
        tableName,
        record.toDbMap(),
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );
      if (updated > 0) await replaceRecordTags(txn, id, record.tags);
      return updated;
    });
  }

  @override
  Future<int> updateVerification(
    int id,
    VerificationStatus verification,
    DateTime updatedAt,
  ) async {
    final Database db = await _db;
    return db.update(
      tableName,
      <String, Object?>{
        'verification': verification.code,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  /// 多选批量改标签：一次把要加的、要去的都提交，避免半份结果。
  @override
  Future<int> applyTags(
    List<int> recordIds, {
    List<RecordTag>? add,
    List<RecordTag>? remove,
  }) async {
    if (recordIds.isEmpty) return 0;
    final Set<int> addIds =
        (add ?? const <RecordTag>[]).map((RecordTag tag) => tag.id).toSet();
    final Set<int> removeIds =
        (remove ?? const <RecordTag>[]).map((RecordTag tag) => tag.id).toSet();
    addIds.removeAll(removeIds);
    if (addIds.isEmpty && removeIds.isEmpty) return 0;

    final Database db = await _db;
    const int chunkSize = 400;
    final Set<int> changed = <int>{};
    await db.transaction((Transaction txn) async {
      for (int start = 0; start < recordIds.length; start += chunkSize) {
        final int end = start + chunkSize > recordIds.length
            ? recordIds.length
            : start + chunkSize;
        final List<int> chunk = recordIds.sublist(start, end);
        final String placeholders =
            List<String>.filled(chunk.length, '?').join(',');

        final List<Map<String, Object?>> existingRows = await txn.query(
          tableName,
          columns: <String>['id'],
          where: 'id IN ($placeholders)',
          whereArgs: chunk,
        );
        final Set<int> alive = existingRows
            .map((Map<String, Object?> row) => (row['id'] as num).toInt())
            .toSet();
        final List<Map<String, Object?>> linked = await txn.query(
          kRecordTagTable,
          columns: <String>['record_id', 'tag_id'],
          where: 'record_id IN ($placeholders)',
          whereArgs: chunk,
        );
        final Map<int, Set<int>> current = <int, Set<int>>{};
        for (final Map<String, Object?> row in linked) {
          final int recordId = (row['record_id'] as num).toInt();
          current
              .putIfAbsent(recordId, () => <int>{})
              .add((row['tag_id'] as num).toInt());
        }
        for (final int recordId in alive) {
          final Set<int> have = current[recordId] ?? const <int>{};
          final bool willAdd =
              addIds.any((int tagId) => !have.contains(tagId));
          final bool willRemove = removeIds.any(have.contains);
          if (willAdd || willRemove) changed.add(recordId);
        }

        if (removeIds.isNotEmpty) {
          final String tagPlaceholders =
              List<String>.filled(removeIds.length, '?').join(',');
          await txn.delete(
            kRecordTagTable,
            where:
                'record_id IN ($placeholders) AND tag_id IN ($tagPlaceholders)',
            whereArgs: <Object?>[...chunk, ...removeIds],
          );
        }
        if (addIds.isNotEmpty) {
          final String tagPlaceholders =
              List<String>.filled(addIds.length, '?').join(',');
          await txn.rawInsert('''
            INSERT OR IGNORE INTO $kRecordTagTable(record_id, tag_id)
            SELECT r.id, t.id FROM $tableName r, $kTagTable t
            WHERE r.id IN ($placeholders) AND t.id IN ($tagPlaceholders)
          ''', <Object?>[...chunk, ...addIds]);
        }
      }
    });
    return changed.length;
  }

  @override
  Future<int> delete(int id) async {
    return deleteByIds(<int>[id]);
  }

  /// 按 id 批量删除，返回受影响行数；关联表在同一事务里清理。
  @override
  Future<int> deleteByIds(List<int> ids) async {
    if (ids.isEmpty) return 0;
    final Database db = await _db;
    const int chunkSize = 500;
    return db.transaction((Transaction txn) async {
      int deleted = 0;
      for (int start = 0; start < ids.length; start += chunkSize) {
        final int end = start + chunkSize > ids.length
            ? ids.length
            : start + chunkSize;
        final List<int> chunk = ids.sublist(start, end);
        final String placeholders =
            List<String>.filled(chunk.length, '?').join(',');
        // 解读跟着记录走：删记录时同一事务里清掉，不留孤儿行。
        await txn.delete(
          kAiAnalysisTable,
          where: 'record_id IN ($placeholders)',
          whereArgs: chunk,
        );
        await txn.delete(
          kRecordTagTable,
          where: 'record_id IN ($placeholders)',
          whereArgs: chunk,
        );
        deleted += await txn.delete(
          tableName,
          where: 'id IN ($placeholders)',
          whereArgs: chunk,
        );
      }
      return deleted;
    });
  }

  @override
  Future<int> count() async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows =
        await db.rawQuery('SELECT COUNT(*) AS total FROM $tableName');
    final Object? value = rows.isEmpty ? null : rows.first['total'];
    if (value is int) return value;
    if (value is num) return value.toInt();
    return 0;
  }

  @override
  Future<void> replaceAll(List<LessonRecord> records) async {
    final Database db = await _db;
    await db.transaction((Transaction txn) async {
      await txn.delete(kAiAnalysisTable);
      await txn.delete(kRecordTagTable);
      await txn.delete(tableName);
      for (final LessonRecord record in records) {
        final int? id = record.id;
        if (id == null) {
          throw ArgumentError('备份记录缺少主键，无法恢复');
        }
        await txn.insert(tableName, record.toDbMap(includeId: true));
      }
    });
  }

  /// 名称解析、新建目录、记录及标签关联一起提交，失败不留下半份导入。
  Future<ImportSaveResult> importRecords(ImportParseResult parsed) async {
    final Database db = await _db;
    return db.transaction((Transaction txn) =>
        RecordImporter.save(parsed, _DbImportTarget(txn)));
  }

  static Future<void> _insertAll(
    DatabaseExecutor txn,
    List<LessonRecord> records,
  ) async {
    if (records.every((LessonRecord record) => record.tags.isEmpty)) {
      // 无标签时仍走批处理，避免大文件导入逐条跨插件调用
      final Batch batch = txn.batch();
      for (final LessonRecord record in records) {
        batch.insert(tableName, record.toDbMap());
      }
      await batch.commit(noResult: true);
      return;
    }
    for (final LessonRecord record in records) {
      final int id = await txn.insert(tableName, record.toDbMap());
      await replaceRecordTags(txn, id, record.tags);
    }
  }

  /// 关闭数据库（测试用）。
  Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}

/// 只使用传入的事务，不能调用单例 DAO，否则会在事务里等待同一个连接。
class _DbImportTarget implements RecordImportTarget {
  _DbImportTarget(this.txn);

  final Transaction txn;

  @override
  Future<List<LessonRecord>> queryRecords() async =>
      (await txn.query(RecordDb.tableName))
          .map(LessonRecord.fromDbMap)
          .toList();

  @override
  Future<List<RecordTag>> queryTags() async =>
      (await txn.query(kTagTable)).map(RecordTag.fromMap).toList();

  @override
  Future<List<RecordEvent>> queryEvents() async =>
      (await txn.query(kEventTable, orderBy: 'created_at DESC, id DESC'))
          .map(RecordEvent.fromMap)
          .toList();

  @override
  Future<RecordTag> createTag(String name) async {
    final int id = await txn.insert(kTagTable, <String, Object?>{'name': name});
    return RecordTag(id: id, name: name);
  }

  @override
  Future<RecordEvent> createEvent(String name) async {
    final DateTime now = DateTime.now();
    final int id = await txn.insert(kEventTable, <String, Object?>{
      'name': name,
      'description': null,
      'is_archived': 0,
      'created_at': now.millisecondsSinceEpoch,
    });
    return RecordEvent(id: id, name: name, createdAt: now);
  }

  @override
  Future<void> insertAll(List<LessonRecord> records) =>
      RecordDb._insertAll(txn, records);
}
