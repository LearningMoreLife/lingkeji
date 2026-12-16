import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guanyin_lingke/data/event_db.dart';
import 'package:guanyin_lingke/data/record_db.dart';
import 'package:guanyin_lingke/data/tag_storage.dart';
import 'package:guanyin_lingke/models/lesson_record.dart';
import 'package:guanyin_lingke/models/verification_status.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late RecordDb db;

  setUp(() {
    db = RecordDb.forTesting(databaseFactoryFfi);
  });

  tearDown(() async {
    await db.close();
  });

  LessonRecord makeRecord({
    int lessonId = 20,
    String question = '',
    DateTime? divinedAt,
    VerificationStatus verification = VerificationStatus.pending,
    String note = '',
  }) {
    final DateTime time = divinedAt ?? DateTime(2026, 12, 15, 15, 30);
    return LessonRecord(
      lessonId: lessonId,
      question: question,
      divinedAt: time,
      verification: verification,
      note: note,
      createdAt: time,
      updatedAt: time,
    );
  }

  test('建表、插入、按求课时间倒序查询', () async {
    final int id1 = await db.insert(
      makeRecord(divinedAt: DateTime(2026, 12, 1), question: '早'),
    );
    final int id2 = await db.insert(
      makeRecord(divinedAt: DateTime(2026, 12, 10), question: '晚'),
    );
    expect(id1, greaterThan(0));
    expect(id2, greaterThan(id1));
    expect(await db.count(), 2);

    final List<LessonRecord> records = await db.queryAll();
    expect(records.first.question, '晚');
    expect(records.last.question, '早');
    expect(records.first.verification, VerificationStatus.pending);
  });

  test('同一课可以保存多次，形成独立记录', () async {
    final int a = await db.insert(makeRecord(question: '第一次'));
    final int b = await db.insert(makeRecord(question: '第二次'));
    expect(a, isNot(b));
    expect(await db.count(), 2);
  });

  test('应验状态固定编码与快捷修改', () async {
    final DateTime time = DateTime(2026, 12, 15, 10);
    final int id = await db.insert(
      makeRecord(divinedAt: time, verification: VerificationStatus.pending),
    );
    expect(VerificationStatus.fulfilled.code, 0);
    expect(VerificationStatus.pending.code, 1);
    expect(VerificationStatus.notFulfilled.code, 2);

    final int updated = await db.updateVerification(
      id,
      VerificationStatus.fulfilled,
      DateTime(2026, 12, 16, 9),
    );
    expect(updated, 1);

    final LessonRecord? reloaded = await db.queryById(id);
    expect(reloaded!.verification, VerificationStatus.fulfilled);
    expect(reloaded.updatedAt, DateTime(2026, 12, 16, 9));
    expect(reloaded.divinedAt, time);
  });

  test('更新失败时状态保持原样', () async {
    final int id = await db.insert(makeRecord());
    final int changed = await db.updateVerification(
      id + 999,
      VerificationStatus.notFulfilled,
      DateTime(2026, 12, 16),
    );
    expect(changed, 0);
    expect((await db.queryById(id))!.verification, VerificationStatus.pending);
  });

  test('修改备注不改变求课时间与应验状态', () async {
    final DateTime divinedAt = DateTime(2026, 12, 1, 8, 30);
    final int id = await db.insert(
      makeRecord(divinedAt: divinedAt, verification: VerificationStatus.notFulfilled),
    );
    final LessonRecord original = (await db.queryById(id))!;
    await db.update(
      original.copyWith(note: '后来补充的备注', updatedAt: DateTime(2026, 12, 2)),
    );
    final LessonRecord updated = (await db.queryById(id))!;
    expect(updated.note, '后来补充的备注');
    expect(updated.divinedAt, divinedAt);
    expect(updated.verification, VerificationStatus.notFulfilled);
  });

  test('数据库约束拒绝越界编号与非法应验状态', () async {
    await expectLater(
      db.insert(makeRecord(lessonId: 1001)),
      throwsA(isA<DatabaseException>()),
    );
    await expectLater(
      db.insert(makeRecord(lessonId: 0)),
      throwsA(isA<DatabaseException>()),
    );
    // 放宽后 100 签编号可正常写入
    final int guandiId = await db.insert(makeRecord(lessonId: 100).copyWith(packId: 'guandi'));
    expect((await db.queryById(guandiId))!.packId, 'guandi');
    expect((await db.queryById(guandiId))!.lessonId, 100);
    // 直接用原始 SQL 写入非法应验状态，确认表上的 CHECK 约束生效
    final Database raw = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    addTearDown(raw.close);
    await raw.execute(RecordDb.createTableSql);
    await expectLater(
      raw.insert(RecordDb.tableName, <String, Object?>{
        'lesson_id': 1,
        'question': '',
        'divined_at': 1,
        'verification': 3,
        'note': '',
        'created_at': 1,
        'updated_at': 1,
      }),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('v2 → v3 迁移：旧记录归入观音灵课，编号上限放宽', () async {
    final Directory dir = await Directory.systemTemp.createTemp('lingke_db_');
    final String path = '${dir.path}/guanyin_lingke.db';
    addTearDown(() async {
      await databaseFactoryFfi.deleteDatabase(path);
      await dir.delete(recursive: true);
    });

    final Database legacy = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (Database db, int version) async {
          await db.execute('''
CREATE TABLE lesson_record (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    lesson_id INTEGER NOT NULL CHECK(lesson_id BETWEEN 1 AND 32),
    question TEXT NOT NULL DEFAULT '',
    divined_at INTEGER NOT NULL,
    verification INTEGER NOT NULL DEFAULT 1 CHECK(verification IN (0, 1, 2)),
    note TEXT NOT NULL DEFAULT '',
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    event_id INTEGER
)''');
          await db.execute(
            'CREATE INDEX idx_record_time ON lesson_record(divined_at DESC)',
          );
          await db.execute(
            'CREATE INDEX idx_record_lesson ON lesson_record(lesson_id)',
          );
          await db.execute(
            'CREATE TABLE app_setting (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
          await createTagTables(db);
          await createEventTable(db);
        },
      ),
    );
    await legacy.insert('lesson_record', <String, Object?>{
      'lesson_id': 20,
      'question': '旧记录',
      'divined_at': DateTime(2026, 1, 1).millisecondsSinceEpoch,
      'verification': 1,
      'note': '旧备注',
      'created_at': DateTime(2026, 1, 1).millisecondsSinceEpoch,
      'updated_at': DateTime(2026, 1, 1).millisecondsSinceEpoch,
      'event_id': null,
    });
    await legacy.close();

    final RecordDb upgraded = RecordDb.forTesting(databaseFactoryFfi, path: path);
    addTearDown(upgraded.close);
    final List<LessonRecord> records = await upgraded.queryAll();
    expect(records.length, 1);
    expect(records.single.packId, 'guanyin');
    expect(records.single.lessonId, 20);
    expect(records.single.question, '旧记录');
    expect(records.single.note, '旧备注');

    // 迁移后可以写入第 100 签并区分课种
    final int id = await upgraded.insert(
      makeRecord(lessonId: 100).copyWith(packId: 'guandi'),
    );
    expect((await upgraded.queryById(id))!.packId, 'guandi');
    expect(await upgraded.count(), 2);
  });

  test('覆盖恢复保留记录与应验状态；失败整体回滚', () async {
    final List<LessonRecord> backup = <LessonRecord>[
      LessonRecord(
        id: 10,
        lessonId: 20,
        question: '旧记录',
        divinedAt: DateTime(2026, 1, 1, 9),
        verification: VerificationStatus.fulfilled,
        note: '已应验',
        createdAt: DateTime(2026, 1, 1, 9),
        updatedAt: DateTime(2026, 1, 2, 9),
      ),
      LessonRecord(
        id: 11,
        lessonId: 32,
        question: '',
        divinedAt: DateTime(2026, 1, 3, 9),
        verification: VerificationStatus.notFulfilled,
        note: '',
        createdAt: DateTime(2026, 1, 3, 9),
        updatedAt: DateTime(2026, 1, 3, 9),
      ),
    ];
    await db.insert(makeRecord(question: '将被替换'));

    await db.replaceAll(backup);
    expect(await db.count(), 2);
    final List<LessonRecord> restored = await db.queryAll();
    expect(restored.map((LessonRecord r) => r.id), <int>[11, 10]);
    expect(restored[1].verification, VerificationStatus.fulfilled);
    expect(restored[1].note, '已应验');
    expect(restored[0].verification, VerificationStatus.notFulfilled);

    // 第二条主键重复会导致事务失败，原有两条记录必须原样保留
    final List<LessonRecord> broken = <LessonRecord>[
      backup.first,
      backup.first.copyWith(id: 10),
    ];
    await expectLater(
      db.replaceAll(broken),
      throwsA(isA<DatabaseException>()),
    );
    final List<LessonRecord> afterFailure = await db.queryAll();
    expect(afterFailure.length, 2);
    expect(afterFailure.map((LessonRecord r) => r.question), <String>['', '旧记录']);
  });
}
