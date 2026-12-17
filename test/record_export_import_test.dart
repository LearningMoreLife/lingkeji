import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/data/pack_catalog.dart';
import 'package:lingkeji/data/pack_registry.dart';
import 'package:lingkeji/data/record_export.dart';
import 'package:lingkeji/data/record_import.dart';
import 'package:lingkeji/data/record_month_filter.dart';
import 'package:lingkeji/data/record_sort.dart';
import 'package:lingkeji/models/lesson_record.dart';
import 'package:lingkeji/models/record_event.dart';
import 'package:lingkeji/models/record_tag.dart';
import 'package:lingkeji/models/verification_status.dart';

LessonRecord _record({
  int? id,
  String packId = kGuanyinPackId,
  int lessonId = 1,
  String question = '所问事项',
  DateTime? divinedAt,
  VerificationStatus verification = VerificationStatus.pending,
  String note = '',
  int? eventId,
  List<RecordTag> tags = const <RecordTag>[],
}) {
  final DateTime time = divinedAt ?? DateTime(2026, 11, 17, 14, 32);
  return LessonRecord(
    id: id,
    packId: packId,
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

/// 内存导入目标：验证名称解析、去重、新建标签/事件、排序写库。
class _FakeImportTarget implements RecordImportTarget {
  _FakeImportTarget({
    Iterable<LessonRecord> records = const <LessonRecord>[],
    Iterable<RecordTag> tags = const <RecordTag>[],
    Iterable<RecordEvent> events = const <RecordEvent>[],
  }) : records = List<LessonRecord>.of(records),
       tags = List<RecordTag>.of(tags),
       events = List<RecordEvent>.of(events) {
    int maxTag = 0;
    for (final RecordTag tag in this.tags) {
      if (tag.id > maxTag) maxTag = tag.id;
    }
    _nextTagId = maxTag + 1;
    int maxEvent = 0;
    for (final RecordEvent event in this.events) {
      if (event.id > maxEvent) maxEvent = event.id;
    }
    _nextEventId = maxEvent + 1;
  }

  final List<LessonRecord> records;
  final List<RecordTag> tags;
  final List<RecordEvent> events;
  int _nextTagId = 1;
  int _nextEventId = 1;

  @override
  Future<List<LessonRecord>> queryRecords() async => records;

  @override
  Future<List<RecordTag>> queryTags() async => tags;

  @override
  Future<List<RecordEvent>> queryEvents() async => events;

  @override
  Future<RecordTag> createTag(String name) async {
    final RecordTag tag = RecordTag(id: _nextTagId++, name: name);
    tags.add(tag);
    return tag;
  }

  @override
  Future<RecordEvent> createEvent(String name) async {
    final RecordEvent event = RecordEvent(
      id: _nextEventId++,
      name: name,
      createdAt: DateTime(2026, 12, 1),
    );
    events.add(event);
    return event;
  }

  @override
  Future<void> insertAll(List<LessonRecord> records) async {
    for (int i = 0; i < records.length; i++) {
      this.records.add(records[i].copyWith(id: this.records.length + 1));
    }
  }
}

void main() {
  late PackCatalog catalog;

  setUpAll(() async {
    catalog = await PackCatalog.load(bundle: _FileAssetBundle());
  });

  group('记录导出', () {
    test('CSV 带完整表头、课种信息与转义，按时间正序排列', () {
      final List<LessonRecord> records = <LessonRecord>[
        _record(
          id: 2,
          packId: kGuandiPackId,
          lessonId: 1,
          question: '问,带"引号"和\n换行',
          divinedAt: DateTime(2026, 11, 18, 9, 5),
          verification: VerificationStatus.fulfilled,
          note: '备注',
        ),
        _record(
          id: 1,
          lessonId: 2,
          question: '最近的工作',
          verification: VerificationStatus.pending,
          eventId: 5,
          tags: const <RecordTag>[
            RecordTag(id: 1, name: '工作'),
            RecordTag(id: 2, name: '求职'),
          ],
        ),
      ];
      final String csv = RecordExporter.buildCsv(
        records,
        catalog: catalog,
        eventNames: const <int, String>{5: '换工作'},
      );
      final List<List<String>> rows = RecordImporter.splitCsv(csv);
      expect(rows.first, RecordExporter.csvHeader);
      // 旧记录在前：11-17 的观音灵课在前，11-18 的关帝灵签在后
      expect(rows[1][0], '2026-11-17 14:32');
      expect(rows[1][1], '观音灵课');
      expect(rows[1][2], '2');
      expect(rows[1][3], contains('从革卦'));
      expect(rows[1][4], '最近的工作');
      expect(rows[1][5], '待验证');
      expect(rows[1][7], '工作、求职');
      expect(rows[1][8], '换工作');
      expect(rows[2][0], '2026-11-18 09:05');
      expect(rows[2][1], '关帝灵签');
      expect(rows[2][4], '问,带"引号"和\n换行');
      expect(rows[2][5], '应验');
    });

    test('导出选项可去掉部分列，倒序导出时新记录在前', () {
      final List<LessonRecord> records = <LessonRecord>[
        _record(id: 1, divinedAt: DateTime(2026, 11, 17)),
        _record(id: 2, divinedAt: DateTime(2026, 11, 18)),
      ];
      final String csv = RecordExporter.buildCsv(
        records,
        catalog: catalog,
        order: RecordExportOrder.descending,
        options: const RecordExportOptions(
          includeEvent: false,
          includeTags: false,
          includeNote: false,
        ),
      );
      final List<List<String>> rows = RecordImporter.splitCsv(csv);
      expect(rows.first, <String>['时间', '课种', '编号', '课名', '所问事项', '是否应验']);
      expect(rows[1][0], '2026-11-18 00:00');
      expect(rows[2][0], '2026-11-17 00:00');
    });

    test('纯文本包含课种、课目、等第与卦象，可按选项附带事件和备注', () {
      final String text = RecordExporter.buildText(
        <LessonRecord>[
          _record(
            id: 1,
            lessonId: 1,
            question: '工作',
            verification: VerificationStatus.fulfilled,
            note: '记一笔',
            eventId: 7,
            tags: const <RecordTag>[RecordTag(id: 1, name: '事业')],
          ),
        ],
        catalog: catalog,
        now: DateTime(2026, 12, 17, 10, 20),
        eventNames: const <int, String>{7: '换工作'},
      );
      expect(text, contains('灵课记录导出（共 1 条）'));
      expect(text, contains('导出时间：2026-12-17 10:20'));
      expect(text, contains('1. 2026-11-17 14:32'));
      expect(text, contains('所问事项：工作'));
      expect(text, contains('课种：观音灵课'));
      expect(text, contains('课目：第一课 · 升进卦'));
      expect(text, contains('等第：上上'));
      expect(text, contains('卦象：'));
      expect(text, contains('是否应验：应验'));
      expect(text, contains('备注：记一笔'));
      expect(text, contains('标签：事业'));
      expect(text, contains('事件：换工作'));

      final String slim = RecordExporter.buildText(
        <LessonRecord>[_record(note: '记一笔')],
        catalog: catalog,
        options: const RecordExportOptions(includeNote: false),
      );
      expect(slim, isNot(contains('备注：记一笔')));
    });

    test('导出文件名带时间戳和扩展名', () {
      expect(
        RecordExporter.fileName(
          RecordExportFormat.csv,
          now: DateTime(2026, 11, 7, 8, 5),
        ),
        '灵课记录_20261107_0805.csv',
      );
      expect(
        RecordExporter.fileName(
          RecordExportFormat.text,
          now: DateTime(2026, 11, 7, 8, 5),
        ),
        '灵课记录_20261107_0805.txt',
      );
    });

    test('导出的 CSV 再导入回来，内容一致', () {
      final LessonRecord original = _record(
        lessonId: 2,
        question: '问,带"引号"和\n换行',
        verification: VerificationStatus.notFulfilled,
        note: '有逗号,和"引号"',
      );
      final String csv = RecordExporter.buildCsv(<LessonRecord>[
        original,
      ], catalog: catalog);
      final ImportParseResult parsed = RecordImporter.parseCsv(
        csv,
        catalog: catalog,
      );
      expect(parsed.issues, isEmpty);
      expect(parsed.entries, hasLength(1));
      final LessonRecord back = parsed.entries.first.record;
      expect(back.packId, original.packId);
      expect(back.lessonId, original.lessonId);
      expect(back.question, original.question);
      expect(back.note, original.note);
      expect(back.verification, original.verification);
      expect(back.divinedAt, original.divinedAt);
    });
  });

  group('CSV 模板与导入', () {
    test('模板带两行示例；解析时示例行被跳过，不算错误也不算记录', () {
      final String template = RecordExporter.buildImportTemplate();
      final ImportParseResult parsed = RecordImporter.parseCsv(
        template,
        catalog: catalog,
      );
      expect(parsed.entries, isEmpty);
      expect(parsed.issues, isEmpty);
      expect(parsed.skippedExamples, <int>[2, 3]);
      expect(parsed.totalRows, 0);
    });

    test('模板里填了自己的行：剥掉表头说明后按列名识别', () {
      final String content =
          '${RecordExporter.buildImportTemplate()}'
          '2026-12-01 08:00,观音灵课,2,,新的一段,应验,不错,工作、生活,换工作\r\n'
          '2026-12-02,关帝灵签,1,,问签字,不应验,,,\r\n';
      final ImportParseResult parsed = RecordImporter.parseCsv(
        content,
        catalog: catalog,
      );
      expect(parsed.issues, isEmpty);
      expect(parsed.entries, hasLength(2));
      final ImportEntry first = parsed.entries[0];
      expect(first.record.packId, kGuanyinPackId);
      expect(first.record.lessonId, 2);
      expect(first.record.question, '新的一段');
      expect(first.record.verification, VerificationStatus.fulfilled);
      expect(first.record.note, '不错');
      expect(first.tagNames, <String>['工作', '生活']);
      expect(first.eventName, '换工作');
      // 只写日期按当天 00:00
      final ImportEntry second = parsed.entries[1];
      expect(second.record.packId, kGuandiPackId);
      expect(second.record.divinedAt, DateTime(2026, 12, 2));
      expect(second.record.verification, VerificationStatus.notFulfilled);
      expect(second.tagNames, isEmpty);
      expect(second.eventName, '');
      expect(parsed.skippedExamples, <int>[2, 3]);
    });

    test('留空的列用默认值：课种按观音灵课、时间按导入时刻、应验按待验证', () {
      const String csv = '编号,所问事项\n3,默认值\n';
      final DateTime now = DateTime(2026, 12, 17, 10, 30, 45);
      final ImportParseResult parsed = RecordImporter.parseCsv(
        csv,
        catalog: catalog,
        now: now,
      );
      expect(parsed.issues, isEmpty);
      final LessonRecord record = parsed.entries.single.record;
      expect(record.packId, kGuanyinPackId);
      expect(record.lessonId, 3);
      expect(record.question, '默认值');
      expect(record.divinedAt, DateTime(2026, 12, 17, 10, 30));
      expect(record.verification, VerificationStatus.pending);
    });

    test('别名表头与 BOM 都能识别', () {
      const String csv = '\uFEFF问题,课号,应验状态,时间\n工作,4,0,2026/11/17 14:32\n';
      final ImportParseResult parsed = RecordImporter.parseCsv(
        csv,
        catalog: catalog,
      );
      expect(parsed.issues, isEmpty);
      final LessonRecord record = parsed.entries.single.record;
      expect(record.lessonId, 4);
      expect(record.question, '工作');
      expect(record.verification, VerificationStatus.fulfilled);
      expect(record.divinedAt, DateTime(2026, 11, 17, 14, 32));
    });

    test('多种时间写法都能认出，无效日期报行号', () {
      const String csv =
          '编号,时间\n1,2026年11月17日 9:05\n1,2026.11.17\n'
          '1,20261118\n1,2026-11-17T14:32:05\n1,2026-02-30\n1,明天\n';
      final ImportParseResult parsed = RecordImporter.parseCsv(
        csv,
        catalog: catalog,
      );
      expect(parsed.entries, hasLength(4));
      expect(parsed.entries[0].record.divinedAt, DateTime(2026, 11, 17, 9, 5));
      expect(parsed.entries[1].record.divinedAt, DateTime(2026, 11, 17));
      expect(parsed.entries[2].record.divinedAt, DateTime(2026, 11, 18));
      expect(
        parsed.entries[3].record.divinedAt,
        DateTime(2026, 11, 17, 14, 32),
      );
      expect(parsed.issues.map((ImportIssue issue) => issue.line), <int>[6, 7]);
    });

    test('坏行逐条跳过并给出原因，好行照常导入', () {
      const String csv =
          '课种,编号,是否应验,时间,所问事项\n'
          '未知课,1,待验证,2026-11-17,\n'
          '观音灵课,33,待验证,2026-11-17,\n'
          '观音灵课,1,也许,2026-11-17,\n'
          '观音灵课,abc,待验证,2026-11-17,\n'
          '观音灵课,,待验证,2026-11-17,\n'
          '观音灵课,5,1,2026-11-17,好行\n';
      final ImportParseResult parsed = RecordImporter.parseCsv(
        csv,
        catalog: catalog,
      );
      expect(parsed.entries, hasLength(1));
      final LessonRecord good = parsed.entries.single.record;
      expect(good.lessonId, 5);
      expect(good.question, '好行');
      expect(good.verification, VerificationStatus.pending);
      expect(parsed.issues.map((ImportIssue issue) => issue.line), <int>[
        2,
        3,
        4,
        5,
        6,
      ]);
      expect(parsed.issues[0].reason, contains('无法识别'));
      expect(parsed.issues[1].reason, contains('1-32'));
      expect(parsed.issues[2].reason, contains('是否应验'));
      expect(parsed.issues[3].reason, contains('不是数字'));
      expect(parsed.issues[4].reason, contains('编号没有填写'));
    });

    test('文件为空或缺少编号列时整体报错', () {
      expect(
        () => RecordImporter.parseCsv('', catalog: catalog),
        throwsA(isA<ImportFormatException>()),
      );
      expect(
        () => RecordImporter.parseCsv('所问事项,备注\n工作,备注\n', catalog: catalog),
        throwsA(isA<ImportFormatException>()),
      );
    });

    test('保存：重复记录跳过，标签和事件按名称复用，不存在的新建，按时间正序写库', () async {
      final LessonRecord existing = _record(
        id: 1,
        lessonId: 1,
        question: '已经导入过',
        divinedAt: DateTime(2026, 11, 17, 14, 32),
      );
      final _FakeImportTarget target = _FakeImportTarget(
        records: <LessonRecord>[existing],
        tags: const <RecordTag>[RecordTag(id: 3, name: '工作')],
        events: <RecordEvent>[
          RecordEvent(
            id: 9,
            name: '换工作',
            isArchived: true,
            createdAt: DateTime(2026, 1, 1),
          ),
        ],
      );
      const String csv =
          '时间,课种,编号,所问事项,是否应验,备注,标签,事件\n'
          '2026-11-17 14:32,观音灵课,1,已经导入过,待验证,,,\n'
          '2026-12-02 10:00,观音灵课,2,后来的,待验证,,工作、学习,换工作\n'
          '2026-12-01 10:00,观音灵课,3,早一些的,应验,,学习、新标签,新事件\n';
      final ImportParseResult parsed = RecordImporter.parseCsv(
        csv,
        catalog: catalog,
      );
      final ImportSaveResult result = await RecordImporter.save(parsed, target);

      expect(result.imported, 2);
      expect(result.duplicates, 1);
      //「工作」已存在；「学习」「新标签」新建
      expect(result.createdTags, 2);
      expect(result.createdEvents, 1);
      // 归档事件也按原名复用，不新建第二份
      expect(
        target.events.where((RecordEvent e) => e.name == '换工作'),
        hasLength(1),
      );
      expect(
        target.events.where((RecordEvent e) => e.name == '新事件').single.id,
        10,
      );

      final List<LessonRecord> added = target.records
          .where((LessonRecord r) => r.id != existing.id)
          .toList();
      expect(added, hasLength(2));
      // 先写较早的 12-01，再写 12-02
      expect(added[0].question, '早一些的');
      expect(added[1].question, '后来的');
      expect(added[1].tags.map((RecordTag t) => t.name), <String>['工作', '学习']);
      expect(added[1].eventId, 9);
      expect(added[0].eventId, 10);
      expect(added[0].tags.map((RecordTag t) => t.name), <String>['学习', '新标签']);
    });

    test('重复判断只比到分钟：秒数、应验、标签不同仍算同一条', () {
      final LessonRecord a = _record(
        divinedAt: DateTime(2026, 11, 17, 14, 32, 10),
        verification: VerificationStatus.pending,
      );
      final LessonRecord b = _record(
        divinedAt: DateTime(2026, 11, 17, 14, 32, 59),
        verification: VerificationStatus.fulfilled,
        tags: const <RecordTag>[RecordTag(id: 1, name: '工作')],
      );
      expect(RecordImporter.duplicateKey(a), RecordImporter.duplicateKey(b));
      final LessonRecord differentLesson = _record(
        divinedAt: a.divinedAt,
        lessonId: 2,
      );
      expect(
        RecordImporter.duplicateKey(a),
        isNot(RecordImporter.duplicateKey(differentLesson)),
      );
      final LessonRecord differentPack = _record(
        packId: kGuandiPackId,
        divinedAt: a.divinedAt,
      );
      expect(
        RecordImporter.duplicateKey(a),
        isNot(RecordImporter.duplicateKey(differentPack)),
      );
    });

    test('splitCsv 处理 CRLF、引号内换行和转义', () {
      const String csv = 'a,b\r\n"1,2","x""y"\r\n"line1\r\nline2",3\r\n';
      final List<List<String>> rows = RecordImporter.splitCsv(csv);
      expect(rows, <List<String>>[
        <String>['a', 'b'],
        <String>['1,2', 'x"y'],
        <String>['line1\nline2', '3'],
      ]);
    });
  });

  group('排序与年月筛选', () {
    test('按名称排序比较卦名，同名课目新记录在前；排序稳定', () {
      final LessonRecord sheng = _record(
        id: 1,
        lessonId: 1,
        divinedAt: DateTime(2026, 11, 1),
      );
      final LessonRecord cong = _record(
        id: 2,
        lessonId: 2,
        divinedAt: DateTime(2026, 11, 2),
      );
      final LessonRecord qu = _record(
        id: 3,
        lessonId: 3,
        divinedAt: DateTime(2026, 11, 3),
      );
      final List<LessonRecord> sorted = sortRecords(
        <LessonRecord>[sheng, cong, qu],
        RecordListSort.name,
        catalog: catalog,
      );
      // 从革卦（U+4ECE）< 升进卦（U+5347）< 曲直卦（U+66F2）
      expect(sorted.map((LessonRecord r) => r.id), <int>[2, 1, 3]);

      final List<LessonRecord> byTimeDesc = sortRecords(
        <LessonRecord>[sheng, cong, qu],
        RecordListSort.timeDescending,
        catalog: catalog,
      );
      expect(byTimeDesc.map((LessonRecord r) => r.id), <int>[3, 2, 1]);

      final List<LessonRecord> byTimeAsc = sortRecords(
        <LessonRecord>[sheng, cong, qu],
        RecordListSort.timeAscending,
        catalog: catalog,
      );
      expect(byTimeAsc.map((LessonRecord r) => r.id), <int>[1, 2, 3]);

      // 同一时刻的多条记录保持原有先后
      final DateTime same = DateTime(2026, 11, 1, 8);
      final List<LessonRecord> stable = sortRecords(
        <LessonRecord>[
          _record(id: 10, lessonId: 1, divinedAt: same),
          _record(id: 11, lessonId: 1, divinedAt: same),
        ],
        RecordListSort.timeDescending,
        catalog: catalog,
      );
      expect(stable.map((LessonRecord r) => r.id), <int>[10, 11]);
    });

    test('RecordListSort、RecordMonth 的字符串键互相转换', () {
      expect(RecordListSort.fromId('name'), RecordListSort.name);
      expect(RecordListSort.fromId('time_asc'), RecordListSort.timeAscending);
      expect(RecordListSort.fromId('unknown'), RecordListSort.timeDescending);
      final RecordMonth month = RecordMonth.fromKey('2026-7')!;
      expect(month.year, 2026);
      expect(month.month, 7);
      expect(month.key, '2026-07');
      expect(RecordMonth.fromKey('2026-13'), isNull);
      expect(RecordMonth.fromKey('abc'), isNull);
      expect(
        RecordMonth.fromTime(DateTime(2026, 12, 31)),
        const RecordMonth(2026, 12),
      );
    });

    test('可选月份倒序去重，筛选只命中对应年月', () {
      final List<LessonRecord> records = <LessonRecord>[
        _record(id: 1, divinedAt: DateTime(2026, 10, 5)),
        _record(id: 2, divinedAt: DateTime(2026, 12, 1)),
        _record(id: 3, divinedAt: DateTime(2026, 12, 20)),
        _record(id: 4, divinedAt: DateTime(2025, 12, 31)),
      ];
      expect(availableRecordMonths(records), <RecordMonth>[
        const RecordMonth(2026, 12),
        const RecordMonth(2026, 10),
        const RecordMonth(2025, 12),
      ]);
      final List<LessonRecord> december2026 = filterRecordsByMonth(
        records,
        const RecordMonth(2026, 12),
      );
      expect(december2026.map((LessonRecord r) => r.id), <int>[2, 3]);
      expect(filterRecordsByMonth(records, null), records);
    });
  });
}

class _FileAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final Uint8List bytes = await File(key).readAsBytes();
    return ByteData.sublistView(bytes);
  }
}
