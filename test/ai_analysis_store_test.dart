import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/ai/ai_settings.dart';
import 'package:lingkeji/data/ai_analysis_store.dart';
import 'package:lingkeji/data/app_settings_db.dart';
import 'package:lingkeji/data/backup_settings.dart';
import 'package:lingkeji/data/event_db.dart';
import 'package:lingkeji/data/full_backup_service.dart';
import 'package:lingkeji/data/record_db.dart';
import 'package:lingkeji/data/tag_storage.dart';
import 'package:lingkeji/models/lesson_record.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

LessonRecord _record({int? id, String question = '旧记录'}) {
  final DateTime time = DateTime(2026, 12, 15, 15, 30);
  return LessonRecord(
    id: id,
    lessonId: 20,
    question: question,
    divinedAt: time,
    createdAt: time,
    updatedAt: time,
  );
}

AiAnalysis _analysis(int recordId, String content, {String model = 'deepseek-flash'}) {
  return AiAnalysis(
    recordId: recordId,
    content: content,
    model: model,
    providerHost: 'api.deepseek.com',
    promptVersion: 1,
    createdAt: DateTime(2026, 12, 25, 10, 0),
  );
}

void main() {
  sqfliteFfiInit();

  test('AI 配置键全部是本机私有，不进完整备份', () {
    expect(isDeviceLocalSettingKey(kAiApiKeyKey), isTrue);
    expect(isDeviceLocalSettingKey(kAiBaseUrlKey), isTrue);
    expect(isDeviceLocalSettingKey(kAiConsentHostsKey), isTrue);
    expect(isDeviceLocalSettingKey('ai_anything'), isTrue);
    expect(isDeviceLocalSettingKey('theme_mode'), isFalse);
  });

  test('每条记录只保留最新一份解读；删记录时同事务清掉解读', () async {
    final RecordDb db = RecordDb.forTesting(databaseFactoryFfi);
    addTearDown(db.close);
    final AiAnalysisDb store = AiAnalysisDb(database: () => db.database);

    final int recordId = await db.insert(_record());
    expect(await store.queryByRecord(recordId), isNull);

    await store.save(_analysis(recordId, '第一版解读'));
    expect((await store.queryByRecord(recordId))!.content, '第一版解读');

    await store.save(_analysis(recordId, '第二版解读', model: 'deepseek-v4-pro'));
    final AiAnalysis saved = (await store.queryByRecord(recordId))!;
    expect(saved.content, '第二版解读');
    expect(saved.model, 'deepseek-v4-pro');
    expect(saved.promptVersion, 1);
    final Database raw = await db.database;
    final List<Map<String, Object?>> rows =
        await raw.query(kAiAnalysisTable);
    expect(rows.length, 1, reason: '覆盖写，不新增第二行');

    await store.deleteByRecord(recordId);
    expect(await store.queryByRecord(recordId), isNull);

    await store.save(_analysis(recordId, '又一份解读'));
    await db.delete(recordId);
    expect(await store.queryByRecord(recordId), isNull);
    expect(await raw.query(kAiAnalysisTable), isEmpty);
  });

  test('v3 → v4 迁移：保留旧记录并补建 ai_analysis 表', () async {
    final Directory dir = await Directory.systemTemp.createTemp('lingke_ai_db_');
    final String path = '${dir.path}/${RecordDb.dbName}';
    addTearDown(() async {
      await databaseFactoryFfi.deleteDatabase(path);
      await dir.delete(recursive: true);
    });

    final Database legacy = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (Database db, int version) async {
          await db.execute(RecordDb.createTableSql);
          await db.execute(RecordDb.createTimeIndexSql);
          await db.execute(RecordDb.createLessonIndexSql);
          await db.execute(
            'CREATE TABLE app_setting (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
          await createTagTables(db);
          await createEventTable(db);
        },
      ),
    );
    await legacy.insert(RecordDb.tableName, <String, Object?>{
      'pack_id': 'guanyin',
      'lesson_id': 20,
      'question': '升级前的记录',
      'divined_at': DateTime(2026, 1, 1).millisecondsSinceEpoch,
      'verification': 1,
      'note': '',
      'created_at': DateTime(2026, 1, 1).millisecondsSinceEpoch,
      'updated_at': DateTime(2026, 1, 1).millisecondsSinceEpoch,
      'event_id': null,
    });
    await legacy.close();

    final RecordDb upgraded =
        RecordDb.forTesting(databaseFactoryFfi, path: path);
    addTearDown(upgraded.close);
    final List<LessonRecord> records = await upgraded.queryAll();
    expect(records.length, 1);
    expect(records.single.question, '升级前的记录');

    final Database raw = await upgraded.database;
    final List<Map<String, Object?>> tables = await raw.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table'",
    );
    expect(
      tables.map((Map<String, Object?> row) => row['name']),
      contains(kAiAnalysisTable),
    );

    final AiAnalysisDb store = AiAnalysisDb(database: () => upgraded.database);
    final int recordId = records.single.id!;
    await store.save(_analysis(recordId, '迁移后的解读'));
    expect((await store.queryByRecord(recordId))!.content, '迁移后的解读');
  });

  test('完整备份导出解读且不带 AI 配置；覆盖恢复还原解读并保留本机 AI 配置', () async {
    // 两台机器必须各用一个独立的库文件：同路径的内存库会被 sqflite 当单例复用。
    final Directory dir = await Directory.systemTemp.createTemp('lingke_ai_backup_');
    addTearDown(() async {
      await dir.delete(recursive: true);
    });
    final RecordDb dbA = RecordDb.forTesting(
      databaseFactoryFfi,
      path: '${dir.path}/a.db',
    );
    addTearDown(dbA.close);
    final AiAnalysisDb storeA = AiAnalysisDb(database: () => dbA.database);
    final int recordId = await dbA.insert(_record(question: '备份里的记录'));
    await storeA.save(_analysis(recordId, '## 卦意直解\n备份里的解读'));
    final Database rawA = await dbA.database;
    await rawA.insert(kAppSettingTable, <String, Object?>{
      'key': kAiApiKeyKey,
      'value': 'sk-secret-key',
    });
    await rawA.insert(kAppSettingTable, <String, Object?>{
      'key': kAiBaseUrlKey,
      'value': 'https://api.deepseek.com',
    });
    await rawA.insert(kAppSettingTable, <String, Object?>{
      'key': 'theme_mode',
      'value': 'dark',
    });

    final FullBackupService serviceA =
        FullBackupService(database: () => dbA.database);
    final FullBackupData backup = await serviceA.collect(appVersion: '1.1.0');
    expect(backup.tableRows(kAiAnalysisTable).length, 1);
    final String serialized = backup.toJson();
    expect(serialized, contains('ai_analysis'));
    expect(serialized, contains('备份里的解读'));
    expect(serialized, isNot(contains('sk-secret-key')));
    expect(serialized, isNot(contains('ai_api_key')));
    final List<Map<String, Object?>> exportedSettings =
        backup.tableRows(kAppSettingTable);
    expect(
      exportedSettings.map((Map<String, Object?> row) => row['key']),
      <Object?>['theme_mode'],
    );
    // 备份文件能原样读回
    final FullBackupData parsed = FullBackupData.fromJson(serialized);
    expect(parsed.tableRows(kAiAnalysisTable).length, 1);

    // B 机：有本地解读、有本机 AI 配置，覆盖恢复后解读换成备份里的，AI 配置不被覆盖
    final RecordDb dbB = RecordDb.forTesting(
      databaseFactoryFfi,
      path: '${dir.path}/b.db',
    );
    addTearDown(dbB.close);
    final AiAnalysisDb storeB = AiAnalysisDb(database: () => dbB.database);
    // 先插一条占位，让 B 机的旧记录 id 与备份记录 id（1）错开
    await dbB.insert(_record(question: 'B 机占位'));
    final int staleRecordId = await dbB.insert(_record(question: 'B 机旧记录'));
    await storeB.save(_analysis(staleRecordId, 'B 机旧解读'));
    expect(staleRecordId, isNot(recordId));
    final Database rawB = await dbB.database;
    await rawB.insert(kAppSettingTable, <String, Object?>{
      'key': kAiApiKeyKey,
      'value': 'sk-b-local-key',
    });
    final FullBackupService serviceB =
        FullBackupService(database: () => dbB.database);
    await serviceB.restoreReplace(parsed);
    expect(await storeB.queryByRecord(staleRecordId), isNull);
    final AiAnalysis restored = (await storeB.queryByRecord(recordId))!;
    expect(restored.content, '## 卦意直解\n备份里的解读');
    expect(restored.model, 'deepseek-flash');
    expect(restored.providerHost, 'api.deepseek.com');
    final List<Map<String, Object?>> settingsB =
        await rawB.query(kAppSettingTable, orderBy: 'key ASC');
    final Map<String, String> byKey = <String, String>{
      for (final Map<String, Object?> row in settingsB)
        row['key']! as String: row['value']! as String,
    };
    expect(byKey[kAiApiKeyKey], 'sk-b-local-key');
    expect(byKey['theme_mode'], 'dark');

    // 旧版本备份（没有 ai_analysis 表）仍能恢复：本地旧解读被清掉
    final FullBackupData oldBackup = FullBackupData(
      tables: <String, List<Map<String, Object?>>>{
        RecordDb.tableName: <Map<String, Object?>>[
          _record(id: 7, question: '旧备份记录').toDbMap(includeId: true),
        ],
      },
      exportedAt: DateTime(2026, 1, 1),
    );
    await serviceB.restoreReplace(oldBackup);
    expect(await storeB.queryByRecord(recordId), isNull);
    expect(await storeB.queryByRecord(7), isNull);
    expect((await dbB.queryById(7))!.question, '旧备份记录');
  });
}