import 'package:sqflite/sqflite.dart';

import '../models/record_tag.dart';
import 'record_db.dart';

/// 标签与记录共用连接；可替换数据库入口，不依赖页面里的记录源。
class TagDb implements TagSource {
  TagDb({required this.database});

  static final TagDb instance =
      TagDb(database: () => RecordDb.instance.database);

  final Future<Database> Function() database;

  @override
  Future<List<RecordTag>> queryAll() async {
    final Database db = await database();
    final List<Map<String, Object?>> rows = await db.query(
      kTagTable,
      orderBy: 'name, id',
    );
    return rows.map(RecordTag.fromMap).toList();
  }

  @override
  Future<RecordTag> create(String name) async {
    final String parsed = parseTagName(name);
    final Database db = await database();
    // 重复新建同名标签等同于选择已有标签，不让目录里出现难以区分的条目。
    await db.insert(
      kTagTable,
      <String, Object?>{'name': parsed},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    final List<Map<String, Object?>> rows = await db.query(
      kTagTable,
      where: 'name = ?',
      whereArgs: <Object?>[parsed],
    );
    return RecordTag.fromMap(rows.single);
  }

  @override
  Future<void> rename(int id, String name) async {
    final String parsed = parseTagName(name);
    final Database db = await database();
    final List<Map<String, Object?>> duplicates = await db.query(
      kTagTable,
      where: 'name = ? AND id <> ?',
      whereArgs: <Object?>[parsed, id],
    );
    if (duplicates.isNotEmpty) throw const FormatException('已有同名标签，请换个名称');
    await db.update(
      kTagTable,
      <String, Object?>{'name': parsed},
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  @override
  Future<void> delete(int id) async {
    final Database db = await database();
    await db.transaction((Transaction txn) async {
      // 不依赖 PRAGMA foreign_keys，标签删除只解除关联，绝不删除记录。
      await txn.delete(kRecordTagTable,
          where: 'tag_id = ?', whereArgs: <Object?>[id]);
      await txn.delete(kTagTable, where: 'id = ?', whereArgs: <Object?>[id]);
    });
  }
}

