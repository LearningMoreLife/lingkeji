import 'package:sqflite/sqflite.dart';

import '../models/record_tag.dart';

/// 建库与升级共用同一份结构，v1 的记录表只新增 event_id 列。
Future<void> createTagTables(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE $kTagTable (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL UNIQUE
    )
  ''');
  await db.execute('''
    CREATE TABLE $kRecordTagTable (
      record_id INTEGER NOT NULL REFERENCES lesson_record(id) ON DELETE CASCADE,
      tag_id INTEGER NOT NULL REFERENCES $kTagTable(id) ON DELETE CASCADE,
      PRIMARY KEY (record_id, tag_id)
    )
  ''');
  // 复合主键已覆盖按记录查；反向索引用于按标签查和删除标签后的清理。
  await db.execute(
    'CREATE INDEX record_tag_tag_id ON $kRecordTagTable(tag_id, record_id)',
  );
}

Future<Map<int, List<RecordTag>>> readRecordTags(
  DatabaseExecutor db, {
  List<int>? recordIds,
}) async {
  if (recordIds != null && recordIds.isEmpty) return <int, List<RecordTag>>{};
  final String where = recordIds == null
      ? ''
      : 'WHERE rt.record_id IN (${List<String>.filled(recordIds.length, '?').join(',')})';
  final List<Map<String, Object?>> rows = await db.rawQuery('''
    SELECT rt.record_id, t.id, t.name FROM $kRecordTagTable rt
    INNER JOIN $kTagTable t ON t.id = rt.tag_id
    $where
    ORDER BY t.name, t.id
  ''', recordIds);
  return groupRecordTags(rows);
}

/// 使用调用方事务，避免“记录存了但标签没存”的半成品。
Future<void> replaceRecordTags(
  DatabaseExecutor db,
  int recordId,
  List<RecordTag> tags,
) async {
  await db.delete(
    kRecordTagTable,
    where: 'record_id = ?',
    whereArgs: <Object?>[recordId],
  );
  for (final RecordTag tag in uniqueTags(tags)) {
    // sqflite 默认不强制外键，显式核对两端；标签可能已在另一个页面被删。
    await db.rawInsert('''
      INSERT INTO $kRecordTagTable(record_id, tag_id)
      SELECT r.id, t.id FROM lesson_record r, $kTagTable t
      WHERE r.id = ? AND t.id = ?
    ''', <Object?>[recordId, tag.id]);
  }
}
