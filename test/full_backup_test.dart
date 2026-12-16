import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/data/app_settings_db.dart';
import 'package:lingkeji/data/backup_labels.dart';
import 'package:lingkeji/data/backup_service.dart' as legacy;
import 'package:lingkeji/data/event_db.dart';
import 'package:lingkeji/data/full_backup_service.dart';
import 'package:lingkeji/data/record_db.dart';
import 'package:lingkeji/data/tag_db.dart';
import 'package:lingkeji/models/lesson_record.dart';
import 'package:lingkeji/models/record_event.dart';
import 'package:lingkeji/models/record_tag.dart';
import 'package:lingkeji/models/verification_status.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late RecordDb db;
  late FullBackupService service;
  late TagDb tagDb;
  late EventDb eventDb;

  setUp(() {
    db = RecordDb.forTesting(databaseFactoryFfi);
    service = FullBackupService(database: () => db.database);
    tagDb = TagDb(database: () => db.database);
    eventDb = EventDb(database: () => db.database);
  });

  tearDown(() async {
    await db.close();
  });

  LessonRecord makeRecord({
    int? id,
    int lessonId = 20,
    String question = '所问事项',
    String note = '',
    DateTime? divinedAt,
    VerificationStatus verification = VerificationStatus.pending,
    int? eventId,
    List<RecordTag> tags = const <RecordTag>[],
  }) {
    final DateTime time = divinedAt ?? DateTime(2026, 12, 15, 15, 30);
    return LessonRecord(
      id: id,
      lessonId: lessonId,
      question: question,
      divinedAt: time,
      verification: verification,
      note: note,
      eventId: eventId,
      tags: tags,
      createdAt: time,
      updatedAt: time,
    );
  }

  test('v1 数据库升级到 v2 保留旧记录并建立标签/事件/设置结构', () async {
    final String path = p.join(
      Directory.systemTemp.path,
      'guanyin_migration_${DateTime.now().microsecondsSinceEpoch}.db',
    );
    addTearDown(() async {
      final File file = File(path);
      if (await file.exists()) await file.delete();
    });
    final Database old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (Database d, int version) async {
          await d.execute('''
            CREATE TABLE lesson_record (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              lesson_id INTEGER NOT NULL,
              question TEXT NOT NULL DEFAULT '',
              divined_at INTEGER NOT NULL,
              verification INTEGER NOT NULL DEFAULT 1,
              note TEXT NOT NULL DEFAULT '',
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
          await d.insert('lesson_record', <String, Object?>{
            'lesson_id': 20,
            'question': '旧记录',
            'divined_at': DateTime(2026, 1, 1).millisecondsSinceEpoch,
            'verification': 0,
            'note': '旧备注',
            'created_at': DateTime(2026, 1, 1).millisecondsSinceEpoch,
            'updated_at': DateTime(2026, 1, 1).millisecondsSinceEpoch,
          });
        },
      ),
    );
    await old.close();

    final RecordDb migrated = RecordDb.forTesting(
      databaseFactoryFfi,
      path: path,
    );
    addTearDown(migrated.close);
    final List<LessonRecord> before = await migrated.queryAll();
    expect(before.length, 1);
    expect(before.single.question, '旧记录');
    expect(before.single.eventId, isNull);

    final TagDb tags = TagDb(database: () => migrated.database);
    final EventDb events = EventDb(database: () => migrated.database);
    final RecordTag tag = await tags.create('工作');
    final RecordEvent event = await events.insert(name: '求职');
    final int id = await migrated.insert(
      makeRecord(question: '新记录', eventId: event.id, tags: <RecordTag>[tag]),
    );
    final LessonRecord loaded = (await migrated.queryById(id))!;
    expect(loaded.eventId, event.id);
    expect(loaded.tags.single.name, '工作');

    final Database raw = await migrated.database;
    final List<Map<String, Object?>> settings = await raw.query(
      kAppSettingTable,
    );
    expect(settings, isEmpty);
    final List<Map<String, Object?>> tableNames = await raw.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table'",
    );
    final Set<String> names = tableNames
        .map((Map<String, Object?> row) => row['name'] as String)
        .toSet();
    expect(
      names,
      containsAll(<String>['tag', 'record_tag', 'event', 'app_setting']),
    );
  });

  test('标签与事件保存、查询、批量操作与删除规则', () async {
    final RecordTag work = await tagDb.create('工作');
    final RecordTag life = await tagDb.create('生活');
    expect((await tagDb.create('工作')).id, work.id);
    final RecordEvent event = await eventDb.insert(
      name: '求职',
      description: '找工作',
    );
    final int id = await db.insert(
      makeRecord(question: '甲', eventId: event.id, tags: <RecordTag>[work]),
    );

    LessonRecord loaded = (await db.queryById(id))!;
    expect(loaded.eventId, event.id);
    expect(loaded.tags.map((RecordTag t) => t.id), <int>[work.id]);

    // 更新记录时替换关联；不传标签会被清空，符合编辑页整单提交的约定。
    await db.update(loaded.withTags(<RecordTag>[life]));
    loaded = (await db.queryById(id))!;
    expect(loaded.tags.single.id, life.id);

    final int changed = await db.applyTags(
      <int>[id],
      add: <RecordTag>[work],
      remove: <RecordTag>[life],
    );
    expect(changed, 1);
    loaded = (await db.queryById(id))!;
    expect(loaded.tags.single.id, work.id);

    // 删除事件只清空归属，不删除记录。
    await eventDb.delete(event.id);
    expect(await db.count(), 1);
    expect((await db.queryById(id))!.eventId, isNull);

    // 删除标签只解除关联，不删除记录。
    await tagDb.delete(work.id);
    expect(await db.count(), 1);
    expect((await db.queryById(id))!.tags, isEmpty);
    expect((await tagDb.queryAll()).map((RecordTag t) => t.id).toList(), <int>[
      life.id,
    ]);
  });

  test('事件筛选区分全部、无事件和具体事件', () async {
    final RecordEvent event = await eventDb.insert(name: '出行');
    await db.insert(makeRecord(question: '有事件', eventId: event.id));
    await db.insert(makeRecord(question: '无事件'));
    final List<LessonRecord> records = await db.queryAll();
    final Set<int> existing = <int>{event.id};
    expect(
      records
          .where(
            (LessonRecord r) => const EventFilter.all().matches(r, existing),
          )
          .length,
      2,
    );
    expect(
      records
          .where(
            (LessonRecord r) =>
                const EventFilter.unassigned().matches(r, existing),
          )
          .single
          .question,
      '无事件',
    );
    expect(
      records
          .where(
            (LessonRecord r) =>
                EventFilter.event(event.id).matches(r, existing),
          )
          .single
          .question,
      '有事件',
    );
  });

  test('整份备份往返保留记录、标签、事件，设备本地设置不随备份走', () async {
    final RecordTag tag = await tagDb.create('工作');
    final RecordEvent event = await eventDb.insert(name: '求职');
    await db.insert(
      makeRecord(
        question: '问题甲',
        note: '备注甲',
        verification: VerificationStatus.fulfilled,
        eventId: event.id,
        tags: <RecordTag>[tag],
      ),
    );
    final Database raw = await db.database;
    await raw.insert(kAppSettingTable, <String, Object?>{
      'key': 'theme_mode',
      'value': 'dark',
    });
    await raw.insert(kAppSettingTable, <String, Object?>{
      'key': 'backup_webdav_password',
      'value': 'old-secret',
    });
    await raw.insert(kAppSettingTable, <String, Object?>{
      'key': 'update_highest_code',
      'value': '2001',
    });

    final FullBackupData backup = await service.collect(appVersion: '1.0.0');
    expect(backup.summary.records, 1);
    expect(backup.summary.tags, 1);
    expect(backup.summary.events, 1);
    final Map<String, dynamic> json =
        jsonDecode(backup.toJson()) as Map<String, dynamic>;
    expect(json['kind'], 'lingkeji.fullBackup');
    expect(json['formatVersion'], 1);
    expect(json['appVersion'], '1.0.0');
    final Map<String, dynamic> tables = json['tables'] as Map<String, dynamic>;
    final List<dynamic> settingsRows =
        tables[kAppSettingTable] as List<dynamic>;
    expect(
      settingsRows.map((dynamic row) => (row as Map<String, dynamic>)['key']),
      contains('theme_mode'),
    );
    expect(
      settingsRows.map((dynamic row) => (row as Map<String, dynamic>)['key']),
      isNot(contains('backup_webdav_password')),
    );
    expect(
      settingsRows.map((dynamic row) => (row as Map<String, dynamic>)['key']),
      isNot(contains('update_highest_code')),
    );

    // 本机改掉设备本地设置与普通设置，再覆盖恢复：本地设置保留、备份设置恢复。
    await raw.update(
      kAppSettingTable,
      <String, Object?>{'value': 'local-secret'},
      where: 'key = ?',
      whereArgs: <Object?>['backup_webdav_password'],
    );
    await raw.delete(
      kAppSettingTable,
      where: 'key = ?',
      whereArgs: <Object?>['theme_mode'],
    );
    await db.deleteByIds(<int>[(await db.queryAll()).single.id!]);
    final RestoreResult result = await service.restoreReplace(backup);
    expect(result.records, 1);
    expect(result.tags, 1);
    expect(result.events, 1);

    final LessonRecord restored = (await db.queryAll()).single;
    expect(restored.question, '问题甲');
    expect(restored.note, '备注甲');
    expect(restored.verification, VerificationStatus.fulfilled);
    expect(restored.eventId, event.id);
    expect(restored.tags.single.name, '工作');

    final Map<String, String> settings = <String, String>{
      for (final Map<String, Object?> row in await raw.query(kAppSettingTable))
        row['key'] as String: row['value'] as String,
    };
    expect(settings['backup_webdav_password'], 'local-secret');
    expect(settings['update_highest_code'], '2001');
    expect(settings['theme_mode'], 'dark');
  });

  test('损坏文件、未知类型和更高版本被拒绝', () {
    expect(
      () => parseBackupText('{broken'),
      throwsA(isA<FullBackupException>()),
    );
    expect(
      () => parseBackupText(
        jsonEncode(<String, Object?>{
          'kind': 'zhanchaApp.fullBackup',
          'formatVersion': 1,
        }),
      ),
      throwsA(isA<FullBackupException>()),
    );
    final FullBackupData data = FullBackupData(
      tables: <String, List<Map<String, Object?>>>{},
      exportedAt: DateTime(2026, 12, 15),
    );
    final Map<String, dynamic> json =
        jsonDecode(data.toJson()) as Map<String, dynamic>;
    json['formatVersion'] = 99;
    expect(
      () => parseBackupText(jsonEncode(json)),
      throwsA(
        isA<FullBackupException>().having(
          (FullBackupException e) => e.message,
          'message',
          contains('请先升级 App'),
        ),
      ),
    );
  });

  test('只导入记录按重复键跳过，标签和事件按名称复用', () async {
    final RecordTag work = await tagDb.create('工作');
    final RecordEvent event = await eventDb.insert(
      name: '求职',
      description: '说明',
    );
    final DateTime t1 = DateTime(2026, 12, 1, 9, 30);
    await db.insert(
      makeRecord(
        question: '重复',
        divinedAt: t1,
        eventId: event.id,
        tags: <RecordTag>[work],
      ),
    );
    await db.insert(
      makeRecord(
        question: '新增',
        divinedAt: DateTime(2026, 12, 2, 10),
        eventId: event.id,
        tags: <RecordTag>[work],
      ),
    );
    final FullBackupData backup = await service.collect();
    expect(backup.tableRows(RecordDb.tableName).length, 2);

    // 清空后只剩一条与备份重复的记录，以及同名标签/事件的不同 id。
    final Database raw = await db.database;
    await raw.delete(kRecordTagTable);
    await raw.delete(RecordDb.tableName);
    await raw.delete(kTagTable);
    await raw.delete(kEventTable);
    final RecordTag localWork = await tagDb.create('工作');
    final RecordEvent localEvent = await eventDb.insert(name: '求职');
    await db.insert(
      makeRecord(
        question: '重复',
        divinedAt: t1,
        eventId: localEvent.id,
        tags: <RecordTag>[localWork],
      ),
    );

    final BackupMergeResult result = await service.mergeRecords(backup);
    expect(result.imported, 1);
    expect(result.duplicates, 1);
    expect(result.createdTags, 0);
    expect(result.createdEvents, 0);
    final List<LessonRecord> records = await db.queryAll();
    expect(records.length, 2);
    final LessonRecord added = records.singleWhere(
      (LessonRecord r) => r.question == '新增',
    );
    expect(added.tags.single.id, localWork.id);
    expect(added.eventId, localEvent.id);
  });

  test('旧版 lingqianji.backup 与 guanyinLingke.backup 文件仍可解析为整份备份', () {
    final List<LessonRecord> records = <LessonRecord>[
      makeRecord(id: 7, question: '旧备份'),
    ];
    final String text = legacy.BackupService().buildJson(
      records,
      exportedAt: DateTime(2026, 12, 15, 15, 30),
    );
    for (final String kind in <String>[
      'lingqianji.backup',
      'guanyinLingke.backup',
    ]) {
      final String oldText = text.replaceFirst(
        '"kind": "lingkeji.backup"',
        '"kind": "$kind"',
      );
      expect(oldText, isNot(text));
      final FullBackupData data = parseBackupText(oldText);
      expect(data.summary.records, 1);
      expect(data.summary.tags, 0);
      expect(data.tableRows(RecordDb.tableName).single['question'], '旧备份');
    }
  });

  test('旧版 lingqianji.fullBackup 与 guanyinLingke.fullBackup 整份备份仍可解析', () {
    final FullBackupData origin = FullBackupData(
      tables: <String, List<Map<String, Object?>>>{
        RecordDb.tableName: <Map<String, Object?>>[],
      },
      exportedAt: DateTime(2026, 12, 15, 15, 30),
      appVersion: '1.0.0',
    );
    final String text = origin.toJson();
    for (final String kind in <String>[
      'lingqianji.fullBackup',
      'guanyinLingke.fullBackup',
    ]) {
      final String oldText = text.replaceFirst(
        '"kind":"lingkeji.fullBackup"',
        '"kind":"$kind"',
      );
      expect(oldText, isNot(text));
      final FullBackupData data = parseBackupText(oldText);
      expect(data.summary.records, 0);
      expect(data.exportedAt, DateTime(2026, 12, 15, 15, 30));
    }
  });

  test('备份文件名前缀和类型识别', () {
    expect(
      backupFileName(DateTime(2026, 12, 15, 15, 30, 0)),
      'lingkeji-backup-20261215_153000.json',
    );
    expect(
      autoBackupFileName(DateTime(2026, 12, 15, 15, 30, 0)),
      'lingkeji-auto-20261215_153000.json',
    );
    expect(
      backupFileTimeFromName('lingkeji-before-restore-20261215_153000.json'),
      DateTime(2026, 12, 15, 15, 30, 0),
    );
    expect(backupFileTimeFromName('lingkeji-backup-bad.json'), isNull);
    for (final String oldName in <String>[
      'lingqianji-backup-20261215_153000.json',
      'lingqianji-auto-20261215_153000.json',
      'lingqianji-before-restore-20261215_153000.json',
      'guanyin-backup-20261215_153000.json',
    ]) {
      expect(backupFileTimeFromName(oldName), DateTime(2026, 12, 15, 15, 30, 0));
    }
    expect(backupKindLabel('lingkeji-auto-20261215_153000.json'), '自动');
    expect(backupKindLabel('lingqianji-auto-20261215_153000.json'), '自动');
    expect(
      backupKindLabel('lingqianji-before-restore-20261215_153000.json'),
      '恢复前副本',
    );
    expect(backupKindLabel('lingkeji-backup-20261215_153000.json'), '手动');
  });
}
