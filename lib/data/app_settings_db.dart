import 'package:sqflite/sqflite.dart';

import 'record_db.dart';

const String kAppSettingTable = 'app_setting';

/// 零散设置都放在 `app_setting` key/value 表里：加一个键不用改表结构。
class AppSettingsDb {
  AppSettingsDb._();

  static final AppSettingsDb instance = AppSettingsDb._();

  static const String table = kAppSettingTable;

  Future<Database> get _db => RecordDb.instance.database;

  /// 读一个字符串设置；没有这个键时返回 null。
  Future<String?> getString(String key) async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows = await db.query(
      table,
      columns: <String>['value'],
      where: 'key = ?',
      whereArgs: <Object?>[key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setString(String key, String value) async {
    final Database db = await _db;
    await db.insert(
      table,
      <String, Object?>{'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 删掉一个字符串设置；键本来就不在时也算成功。
  Future<void> removeString(String key) async {
    final Database db = await _db;
    await db.delete(
      table,
      where: 'key = ?',
      whereArgs: <Object?>[key],
    );
  }
}
