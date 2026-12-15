import 'package:sqflite/sqflite.dart';

import '../models/record_event.dart';
import 'record_db.dart';

/// 事件及其归属一起注入，页面测试不需要 sqflite 原生插件。
abstract class EventSource {
  Future<List<RecordEvent>> queryAll();
  Future<RecordEvent?> queryById(int id);
  Future<RecordEvent> insert({required String name, String? description});
  Future<void> update(RecordEvent event);
  Future<void> delete(int id);
  Future<int> assignRecords(List<int> recordIds, int? eventId);
}

class EventDb implements EventSource {
  EventDb({Future<Database> Function()? database})
      : _database = database ?? (() => RecordDb.instance.database);

  static final EventDb instance = EventDb();

  final Future<Database> Function() _database;

  Future<Database> get _db => _database();

  @override
  Future<List<RecordEvent>> queryAll() async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows = await db.query(
      kEventTable,
      orderBy: 'created_at DESC, id DESC',
    );
    return rows.map(RecordEvent.fromMap).toList();
  }

  @override
  Future<RecordEvent?> queryById(int id) async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows = await db.query(
      kEventTable,
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    return rows.isEmpty ? null : RecordEvent.fromMap(rows.first);
  }

  @override
  Future<RecordEvent> insert(
      {required String name, String? description}) async {
    final String validName = validateEventName(name);
    final DateTime now = DateTime.now();
    final Database db = await _db;
    final int id = await db.insert(kEventTable, <String, Object?>{
      'name': validName,
      'description': description?.trim(),
      'is_archived': 0,
      'created_at': now.millisecondsSinceEpoch,
    });
    return RecordEvent(
      id: id,
      name: validName,
      description: description?.trim(),
      createdAt: now,
    );
  }

  @override
  Future<void> update(RecordEvent event) async {
    final String validName = validateEventName(event.name);
    final Database db = await _db;
    await db.update(
      kEventTable,
      <String, Object?>{
        'name': validName,
        'description': event.description?.trim(),
        'is_archived': event.isArchived ? 1 : 0,
      },
      where: 'id = ?',
      whereArgs: <Object?>[event.id],
    );
  }

  @override
  Future<void> delete(int id) async {
    final Database db = await _db;
    await db.transaction((Transaction txn) async {
      // sqflite 默认不强制外键，不能依靠级联；记录必须始终保留。
      await txn.update(
        RecordDb.tableName,
        <String, Object?>{'event_id': null},
        where: 'event_id = ?',
        whereArgs: <Object?>[id],
      );
      await txn.delete(kEventTable, where: 'id = ?', whereArgs: <Object?>[id]);
    });
  }

  @override
  Future<int> assignRecords(List<int> recordIds, int? eventId) async {
    if (recordIds.isEmpty) return 0;
    final Database db = await _db;
    final int changed = await db.transaction((Transaction txn) async {
      if (eventId != null) {
        final List<Map<String, Object?>> events = await txn.query(
          kEventTable,
          columns: <String>['id'],
          where: 'id = ?',
          whereArgs: <Object?>[eventId],
        );
        if (events.isEmpty) throw StateError('事件已被删除，请重新选择');
      }
      int changed = 0;
      final List<int> ids = recordIds.toSet().toList();
      // 多选可能超过 SQLite 参数上限，分段但仍保持整批原子提交。
      for (int start = 0; start < ids.length; start += 400) {
        final int end = start + 400 < ids.length ? start + 400 : ids.length;
        final List<int> chunk = ids.sublist(start, end);
        changed += await txn.update(
          RecordDb.tableName,
          <String, Object?>{'event_id': eventId},
          where: 'id IN (${List<String>.filled(chunk.length, '?').join(',')})',
          whereArgs: chunk,
        );
      }
      return changed;
    });
    return changed;
  }
}

/// 建库和升级共用相同结构；新增可空列让 v1 的记录自然保持未归属。
Future<void> createEventTable(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE $kEventTable (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      description TEXT,
      is_archived INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL
    )
  ''');
}
