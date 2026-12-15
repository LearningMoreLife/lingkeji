import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/lesson_record.dart';
import '../models/verification_status.dart';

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

  Future<int> count();

  /// 覆盖恢复：在一个事务中清空旧记录并写入全部备份记录，失败整体回滚。
  Future<void> replaceAll(List<LessonRecord> records);
}

/// 本应用的 SQLite 数据库：`guanyin_lingke.db`，初始版本 1，只有一张记录表。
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

  static const String dbName = 'guanyin_lingke.db';
  static const int dbVersion = 1;
  static const String tableName = 'lesson_record';

  static const String createTableSql = '''
CREATE TABLE $tableName (
    id INTEGER PRIMARY KEY AUTOINCREMENT,

    lesson_id INTEGER NOT NULL
        CHECK(lesson_id BETWEEN 1 AND 32),

    question TEXT NOT NULL DEFAULT '',

    divined_at INTEGER NOT NULL,

    verification INTEGER NOT NULL DEFAULT 1
        CHECK(verification IN (0, 1, 2)),

    note TEXT NOT NULL DEFAULT '',

    created_at INTEGER NOT NULL,

    updated_at INTEGER NOT NULL
)''';

  static const String createTimeIndexSql =
      'CREATE INDEX idx_record_time ON $tableName(divined_at DESC)';

  static const String createLessonIndexSql =
      'CREATE INDEX idx_record_lesson ON $tableName(lesson_id)';

  Database? _database;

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
      },
    );
    final Database db = await factory.openDatabase(path, options: options);
    _database = db;
    return db;
  }

  @override
  Future<List<LessonRecord>> queryAll() async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows = await db.query(
      tableName,
      orderBy: 'divined_at DESC, id DESC',
    );
    return rows.map(LessonRecord.fromDbMap).toList(growable: false);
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
    return LessonRecord.fromDbMap(rows.first);
  }

  @override
  Future<int> insert(LessonRecord record) async {
    final Database db = await _db;
    return db.insert(tableName, record.toDbMap());
  }

  @override
  Future<int> update(LessonRecord record) async {
    final int? id = record.id;
    if (id == null) {
      throw ArgumentError('更新记录时必须带 id');
    }
    final Database db = await _db;
    return db.update(
      tableName,
      record.toDbMap(),
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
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

  @override
  Future<int> delete(int id) async {
    final Database db = await _db;
    return db.delete(
      tableName,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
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

  /// 关闭数据库（测试用）。
  Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}
