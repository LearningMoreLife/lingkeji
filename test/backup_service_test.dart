import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/data/backup_service.dart';
import 'package:lingkeji/data/record_db.dart';
import 'package:lingkeji/models/lesson_record.dart';
import 'package:lingkeji/models/verification_status.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  LessonRecord record({
    int? id = 1,
    int lessonId = 20,
    String question = '所问事项',
    int verificationCode = 1,
    String note = '个人备注',
  }) {
    return LessonRecord(
      id: id,
      lessonId: lessonId,
      question: question,
      divinedAt: DateTime(2026, 12, 15, 15, 30),
      verification: VerificationStatus.fromCode(verificationCode),
      note: note,
      createdAt: DateTime(2026, 12, 15, 15, 30),
      updatedAt: DateTime(2026, 12, 15, 15, 31),
    );
  }

  Map<String, dynamic> decodedBackup(List<LessonRecord> records) {
    final String text = BackupService().buildJson(
      records,
      exportedAt: DateTime(2026, 12, 15, 15, 30),
    );
    return jsonDecode(text) as Map<String, dynamic>;
  }

  test('导出结构包含固定标识、版本、课本次版本与全部记录字段', () {
    final Map<String, dynamic> json = decodedBackup(<LessonRecord>[record()]);
    expect(json['kind'], 'lingkeji.backup');
    expect(json['formatVersion'], 1);
    expect(json['edition'], 'guanyin_lingke_32');
    expect(json['exportedAt'], isA<String>());
    final List<dynamic> records = json['records'] as List<dynamic>;
    final Map<String, dynamic> first = records.first as Map<String, dynamic>;
    expect(first['id'], 1);
    expect(first['lesson_id'], 20);
    expect(first['question'], '所问事项');
    expect(first['verification'], 1);
    expect(first['note'], '个人备注');
    expect(
      first['divined_at'],
      DateTime(2026, 12, 15, 15, 30).millisecondsSinceEpoch,
    );
    expect(first['created_at'], isA<int>());
    expect(first['updated_at'], isA<int>());
    expect(first.keys.toSet(), <String>{
      'id',
      'lesson_id',
      'question',
      'divined_at',
      'verification',
      'note',
      'created_at',
      'updated_at',
    });
  });

  test('导出文件名按时间生成', () {
    expect(
      backupFileName(DateTime(2026, 12, 15, 15, 30, 0)),
      'lingkeji-backup-20261215_153000.json',
    );
  });

  test('合法备份往返解析保持一致', () {
    final List<LessonRecord> records = <LessonRecord>[
      record(id: 1, verificationCode: 0),
      record(id: 2, lessonId: 32, verificationCode: 2, question: '', note: ''),
    ];
    final String text = BackupService().buildJson(
      records,
      exportedAt: DateTime(2026, 12, 15, 15, 30),
    );
    final BackupData parsed = BackupService().parseJson(text);
    expect(parsed.exportedAt, DateTime(2026, 12, 15, 15, 30));
    expect(parsed.exportedAt.isUtc, isFalse);
    expect(parsed.records.length, 2);
    expect(parsed.records[0].verification, VerificationStatus.fulfilled);
    expect(parsed.records[1].verification, VerificationStatus.notFulfilled);
    expect(parsed.records[1].lessonId, 32);
    expect(parsed.records[1].id, 2);
  });

  test('旧版 lingqianji.backup 与 guanyinLingke.backup 标识的备份仍可解析', () {
    final String text = BackupService().buildJson(
      const <LessonRecord>[],
      exportedAt: DateTime(2026, 12, 15),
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
      expect(BackupService().parseJson(oldText).records, isEmpty);
    }
  });

  test('空备份可以导出与解析', () {
    final String text = BackupService().buildJson(
      const <LessonRecord>[],
      exportedAt: DateTime(2026, 12, 15),
    );
    expect(BackupService().parseJson(text).records, isEmpty);
  });

  test('损坏的 JSON 与其它应用备份被拒绝', () {
    final BackupService service = BackupService();
    expect(() => service.parseJson('{broken'), throwsA(isA<BackupException>()));
    expect(() => service.parseJson('[]'), throwsA(isA<BackupException>()));

    final Map<String, dynamic> other = decodedBackup(<LessonRecord>[record()]);
    other['kind'] = 'zhancha.counter.backup';
    expect(
      () => service.parseJson(jsonEncode(other)),
      throwsA(
        isA<BackupException>().having(
          (BackupException e) => e.message,
          'message',
          contains('不是灵课记'),
        ),
      ),
    );
  });

  test('不支持的备份版本被拒绝', () {
    final Map<String, dynamic> json = decodedBackup(<LessonRecord>[record()]);
    json['formatVersion'] = 2;
    expect(
      () => BackupService().parseJson(jsonEncode(json)),
      throwsA(
        isA<BackupException>().having(
          (BackupException e) => e.message,
          'message',
          contains('不支持的备份版本'),
        ),
      ),
    );
  });

  test('记录字段、课号、应验状态与主键必须合法', () {
    final BackupService service = BackupService();

    Map<String, dynamic> withRecord(
      void Function(Map<String, dynamic>) mutate,
    ) {
      final Map<String, dynamic> json = decodedBackup(<LessonRecord>[record()]);
      mutate((json['records'] as List<dynamic>).first as Map<String, dynamic>);
      return json;
    }

    expect(
      () => service.parseJson(
        jsonEncode(withRecord((Map<String, dynamic> r) => r['lesson_id'] = 33)),
      ),
      throwsA(isA<BackupException>()),
    );
    expect(
      () => service.parseJson(
        jsonEncode(
          withRecord((Map<String, dynamic> r) => r['verification'] = 3),
        ),
      ),
      throwsA(isA<BackupException>()),
    );
    expect(
      () => service.parseJson(
        jsonEncode(
          withRecord((Map<String, dynamic> r) => r['verification'] = '1'),
        ),
      ),
      throwsA(isA<BackupException>()),
    );
    expect(
      () => service.parseJson(
        jsonEncode(
          withRecord((Map<String, dynamic> r) => r.remove('question')),
        ),
      ),
      throwsA(isA<BackupException>()),
    );
    expect(
      () => service.parseJson(
        jsonEncode(withRecord((Map<String, dynamic> r) => r['id'] = 0)),
      ),
      throwsA(isA<BackupException>()),
    );
    expect(
      () => service.parseJson(
        jsonEncode(
          withRecord((Map<String, dynamic> r) => r['divined_at'] = 'x'),
        ),
      ),
      throwsA(isA<BackupException>()),
    );
    // 0、1970 年或超出 DateTime 范围的毫秒值都必须拒绝
    expect(
      () => service.parseJson(
        jsonEncode(withRecord((Map<String, dynamic> r) => r['divined_at'] = 0)),
      ),
      throwsA(isA<BackupException>()),
    );
    expect(
      () => service.parseJson(
        jsonEncode(
          withRecord((Map<String, dynamic> r) => r['created_at'] = 1000000),
        ),
      ),
      throwsA(isA<BackupException>()),
    );
    expect(
      () => service.parseJson(
        jsonEncode(
          withRecord(
            (Map<String, dynamic> r) => r['updated_at'] = 999999999999999999,
          ),
        ),
      ),
      throwsA(isA<BackupException>()),
    );

    final Map<String, dynamic> duplicateIds = decodedBackup(<LessonRecord>[
      record(id: 1),
      record(id: 1),
    ]);
    expect(
      () => service.parseJson(jsonEncode(duplicateIds)),
      throwsA(isA<BackupException>()),
    );
  });

  test('恢复成功保留全部记录与应验状态', () async {
    final RecordDb db = RecordDb.forTesting(databaseFactoryFfi);
    addTearDown(db.close);
    final BackupService service = BackupService(store: db);

    await db.insert(
      record(id: null, lessonId: 1, verificationCode: 0, question: '原记录'),
    );

    final List<LessonRecord> backupRecords = <LessonRecord>[
      LessonRecord(
        id: 7,
        lessonId: 20,
        question: '问题甲',
        divinedAt: DateTime(2026, 2, 1, 8),
        verification: VerificationStatus.fulfilled,
        note: '备注甲',
        createdAt: DateTime(2026, 2, 1, 8),
        updatedAt: DateTime(2026, 2, 2, 8),
      ),
      LessonRecord(
        id: 9,
        lessonId: 32,
        question: '',
        divinedAt: DateTime(2026, 2, 3, 8),
        verification: VerificationStatus.notFulfilled,
        note: '',
        createdAt: DateTime(2026, 2, 3, 8),
        updatedAt: DateTime(2026, 2, 3, 8),
      ),
    ];
    final BackupData data = service.parseJson(service.buildJson(backupRecords));
    final int restored = await service.restore(data);
    expect(restored, 2);
    expect(await db.count(), 2);

    final List<LessonRecord> after = await db.queryAll();
    expect(after.map((LessonRecord r) => r.id), <int>[9, 7]);
    expect(after[1].lessonId, 20);
    expect(after[1].question, '问题甲');
    expect(after[1].note, '备注甲');
    expect(after[1].verification, VerificationStatus.fulfilled);
    expect(after[0].verification, VerificationStatus.notFulfilled);
  });

  test('恢复失败时保留原有记录', () async {
    final RecordDb db = RecordDb.forTesting(databaseFactoryFfi);
    addTearDown(db.close);
    final BackupService service = BackupService(store: db);
    await db.insert(record(id: null, question: '不可丢失'));

    // 构造一个解析能过、但写入时会因主键冲突失败的存储：直接让 replaceAll 回滚
    final List<LessonRecord> conflict = <LessonRecord>[
      record(id: 5, question: '新一'),
      record(id: 5, question: '新二'),
    ];
    // 备份解析会拒绝重复主键，所以这里直接验证数据库事务回滚
    await expectLater(
      db.replaceAll(conflict),
      throwsA(isA<DatabaseException>()),
    );
    final List<LessonRecord> after = await db.queryAll();
    expect(after.length, 1);
    expect(after.first.question, '不可丢失');

    // 解析损坏的备份不会触碰本机数据
    expect(() => service.parseJson('{bad'), throwsA(isA<BackupException>()));
    expect((await db.queryAll()).first.question, '不可丢失');
  });
}
