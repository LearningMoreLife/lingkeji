import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gal/gal_platform_interface.dart';
import 'package:lingkeji/data/pack_catalog.dart';
import 'package:lingkeji/data/pack_registry.dart';
import 'package:lingkeji/models/lesson_record.dart';
import 'package:lingkeji/models/record_tag.dart';
import 'package:lingkeji/models/verification_status.dart';
import 'package:lingkeji/share/image_saver.dart';
import 'package:lingkeji/share/record_share.dart';

/// 相册插件不认测试环境，用这个假实现截住保存请求。
final class _FakeGal extends GalPlatform {
  String? name;
  String? album;
  int byteLength = 0;

  @override
  Future<void> putImageBytes(
    Uint8List bytes, {
    String? album,
    required String name,
  }) async {
    this.name = name;
    this.album = album;
    byteLength = bytes.length;
  }
}

LessonRecord _record({
  String packId = kGuanyinPackId,
  int lessonId = 20,
  String question = '最近的工作能否顺利？',
  DateTime? divinedAt,
  VerificationStatus verification = VerificationStatus.fulfilled,
  String note = '',
  int? eventId,
  List<RecordTag> tags = const <RecordTag>[],
}) {
  final DateTime time = divinedAt ?? DateTime(2026, 11, 17, 14, 32);
  return LessonRecord(
    id: 1,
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

int _pngHeight(Uint8List bytes) => ByteData.sublistView(bytes).getUint32(20);

final DateTime _now = DateTime(2026, 12, 13, 21, 4);

void main() {
  late PackCatalog catalog;

  setUpAll(() async {
    catalog = await PackCatalog.load(bundle: _FileAssetBundle());
  });

  test('纯文本带时间、课种、课目、等第、卦象、经文、应验和备注', () {
    final String text = RecordShare.buildText(
      _record(note: '最近有点焦虑，想确认一下'),
      pack: kGuanyinPack,
      lesson: catalog.lesson(kGuanyinPackId, 20),
    );

    expect(text, contains('灵课记录 · 2026-11-17 14:32 周二'));
    expect(text, contains('所问事项：最近的工作能否顺利？'));
    expect(text, contains('课种：观音灵课'));
    expect(text, contains('课目：第二十课 · 得禄卦'));
    expect(text, contains('等第：上上'));
    expect(text, contains('卦象：金 ○ 水 ○ 土'));
    expect(text, contains('偈语：\n高明居禄位\n笼禽得放生\n动容招财宝\n更宜向远行'));
    expect(text, contains('释卦词：\n此卦只宜升进。不可守旧延迟。'));
    expect(text, contains('应验：应验'));
    expect(text, contains('备注：最近有点焦虑，想确认一下'));
    expect(text, contains('—— 来自灵课记'));
  });

  test('文本分享可以关掉经文，偈语和释卦词都不再出现', () {
    final String text = RecordShare.buildText(
      _record(),
      pack: kGuanyinPack,
      lesson: catalog.lesson(kGuanyinPackId, 20),
      includeVerse: false,
    );

    expect(text, contains('课目：第二十课 · 得禄卦'));
    expect(text, contains('卦象：金 ○ 水 ○ 土'));
    expect(text, contains('应验：应验'));
    expect(text, isNot(contains('偈语')));
    expect(text, isNot(contains('释卦词')));
    expect(text, isNot(contains('高明居禄位')));
  });

  test('没填备注时备注行不出现，空所问给占位', () {
    final String text = RecordShare.buildText(
      _record(question: '   ', verification: VerificationStatus.pending),
      pack: kGuanyinPack,
      lesson: catalog.lesson(kGuanyinPackId, 20),
    );

    expect(text, contains('所问事项：（未填写所问事项）'));
    expect(text, contains('应验：待验证'));
    expect(text, isNot(contains('备注')));
  });

  test('文本分享可以按要求省略标签和备注，事件为空不出现', () {
    final LessonRecord record = _record(
      note: '等下周再看。',
      tags: const <RecordTag>[
        RecordTag(id: 1, name: '工作'),
        RecordTag(id: 2, name: '焦虑'),
      ],
    );

    final String full = RecordShare.buildText(
      record,
      pack: kGuanyinPack,
      lesson: catalog.lesson(kGuanyinPackId, 20),
      eventName: '换工作',
    );
    expect(full, contains('事件：换工作'));
    expect(full, contains('标签：工作、焦虑'));
    expect(full, contains('备注：等下周再看。'));

    final String bare = RecordShare.buildText(
      record,
      pack: kGuanyinPack,
      lesson: catalog.lesson(kGuanyinPackId, 20),
      includeTags: false,
      includeNote: false,
    );
    expect(bare, isNot(contains('事件：')));
    expect(bare, isNot(contains('标签：')));
    expect(bare, isNot(contains('备注：')));
    expect(bare, contains('所问事项：最近的工作能否顺利？'));
    expect(bare, contains('课目：第二十课 · 得禄卦'));
  });

  test('文殊卦与关帝灵签也能生成对应文本，全部分区都带上，缺失内容有兜底', () {
    final String wenshu = RecordShare.buildText(
      _record(packId: kWenshuPackId, lessonId: 1),
      pack: kWenshuPack,
      lesson: catalog.lesson(kWenshuPackId, 1),
    );
    expect(wenshu, contains('课种：文殊卦'));
    expect(wenshu, contains('课目：下下 · 无垢晴空'));
    expect(wenshu, contains('等第：吉祥'));
    expect(wenshu, contains('卦象：下下 · ཨ · ཨ'));
    for (final String title in <String>['总判', '分项占断', '化解与修法', '结语']) {
      expect(wenshu, contains('$title：'));
    }

    final String guandi = RecordShare.buildText(
      _record(packId: kGuandiPackId, lessonId: 1),
      pack: kGuandiPack,
      lesson: catalog.lesson(kGuandiPackId, 1),
    );
    expect(guandi, contains('课种：关帝灵签'));
    expect(guandi, contains('课目：第一签 · 汉高祖入关'));
    expect(guandi, contains('等第：甲甲 大吉'));
    expect(guandi, contains('签诗：\n巍巍独步向云间'));
    expect(guandi, isNot(contains('卦象：')));
    for (final String title in <String>[
      '签诗',
      '圣意',
      '东坡解',
      '碧仙注',
      '解曰',
      '释义',
      '占验',
      '故事',
    ]) {
      expect(guandi, contains('$title：'));
    }

    final String missing = RecordShare.buildText(
      _record(packId: kGuandiPackId, lessonId: 999),
      pack: kGuandiPack,
      lesson: null,
    );
    expect(missing, contains('课目：第999签'));
    expect(missing, isNot(contains('等第：')));
    expect(missing, isNot(contains('卦象：')));
    expect(missing, isNot(contains('签诗')));
  });

  test('文件名带记录时间', () {
    expect(RecordShare.fileName(_record()), '灵课记录_20261117_1432.png');
  });

  testWidgets('图片是有效 PNG，内容越长图越高', (WidgetTester tester) async {
    final Uint8List short = (await tester.runAsync(
      () => RecordShare.buildImage(
        _record(),
        pack: kGuanyinPack,
        lesson: catalog.lesson(kGuanyinPackId, 20),
      ),
    ))!;
    final Uint8List long = (await tester.runAsync(
      () => RecordShare.buildImage(
        _record(
          question: '最近的工作能否顺利？这份工作已经做了三年，'
              '现在有一个新的机会摆在面前，不知道要不要换。',
          note: '最近有点焦虑，想确认一下这个方向对不对。',
        ),
        pack: kGuanyinPack,
        lesson: catalog.lesson(kGuanyinPackId, 20),
      ),
    ))!;

    expect(short.sublist(0, 8), <int>[
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
    ]);
    expect(ByteData.sublistView(short).getUint32(16), 1080);
    expect(_pngHeight(long), greaterThan(_pngHeight(short)));
  });

  testWidgets('分享图带上事件和标签后变高，关掉后回落，三种课种都能画', (
    WidgetTester tester,
  ) async {
    final Uint8List plain = (await tester.runAsync(
      () => RecordShare.buildImage(
        _record(),
        pack: kGuanyinPack,
        lesson: catalog.lesson(kGuanyinPackId, 20),
      ),
    ))!;
    final Uint8List withInfo = (await tester.runAsync(
      () => RecordShare.buildImage(
        _record(
          note: '等下周再看。',
          tags: const <RecordTag>[
            RecordTag(id: 1, name: '工作'),
            RecordTag(id: 2, name: '焦虑'),
          ],
        ),
        pack: kGuanyinPack,
        lesson: catalog.lesson(kGuanyinPackId, 20),
        eventName: '换工作',
      ),
    ))!;
    final Uint8List withoutInfo = (await tester.runAsync(
      () => RecordShare.buildImage(
        _record(
          note: '等下周再看。',
          tags: const <RecordTag>[
            RecordTag(id: 1, name: '工作'),
            RecordTag(id: 2, name: '焦虑'),
          ],
        ),
        pack: kGuanyinPack,
        lesson: catalog.lesson(kGuanyinPackId, 20),
        eventName: '换工作',
        includeTags: false,
        includeNote: false,
      ),
    ))!;

    expect(ByteData.sublistView(withInfo).getUint32(16), 1080);
    expect(_pngHeight(withInfo), greaterThan(_pngHeight(plain)));
    expect(_pngHeight(withoutInfo), lessThan(_pngHeight(withInfo)));

    for (final String packId in <String>[
      kWenshuPackId,
      kGuandiPackId,
    ]) {
      final Uint8List bytes = (await tester.runAsync(
        () => RecordShare.buildImage(
          _record(packId: packId, lessonId: 1),
          pack: catalog.packOf(packId),
          lesson: catalog.lesson(packId, 1),
        ),
      ))!;
      expect(ByteData.sublistView(bytes).getUint32(16), 1080);
      expect(_pngHeight(bytes), greaterThan(0));
    }

    final Uint8List missing = (await tester.runAsync(
      () => RecordShare.buildImage(
        _record(packId: kGuandiPackId, lessonId: 999),
        pack: kGuandiPack,
        lesson: null,
      ),
    ))!;
    expect(_pngHeight(missing), greaterThan(0));
  });

  testWidgets('分享图默认带经文，关掉经文变矮，三种课种都能画', (
    WidgetTester tester,
  ) async {
    final List<({String packId, int lessonId})> cases =
        <({String packId, int lessonId})>[
      (packId: kGuanyinPackId, lessonId: 20),
      (packId: kGuandiPackId, lessonId: 1),
      (packId: kWenshuPackId, lessonId: 1),
    ];
    for (final ({String packId, int lessonId}) item in cases) {
      final Uint8List full = (await tester.runAsync(
        () => RecordShare.buildImage(
          _record(packId: item.packId, lessonId: item.lessonId),
          pack: catalog.packOf(item.packId),
          lesson: catalog.lesson(item.packId, item.lessonId),
        ),
      ))!;
      final Uint8List noVerse = (await tester.runAsync(
        () => RecordShare.buildImage(
          _record(packId: item.packId, lessonId: item.lessonId),
          pack: catalog.packOf(item.packId),
          lesson: catalog.lesson(item.packId, item.lessonId),
          includeVerse: false,
        ),
      ))!;
      expect(ByteData.sublistView(full).getUint32(16), 1080);
      expect(_pngHeight(full), greaterThan(_pngHeight(noVerse)));
      expect(_pngHeight(full), lessThanOrEqualTo(4000));
    }
  });

  testWidgets('关帝签全文最长的一签也只画到设备上限内，超出部分不报错', (
    WidgetTester tester,
  ) async {
    // 第三十五签八个分区合计约四十八行，是全部数据里篇幅最长的。
    final Uint8List plain = (await tester.runAsync(
      () => RecordShare.buildImage(
        _record(packId: kGuandiPackId, lessonId: 35),
        pack: kGuandiPack,
        lesson: catalog.lesson(kGuandiPackId, 35),
      ),
    ))!;
    final Uint8List busy = (await tester.runAsync(
      () => RecordShare.buildImage(
        _record(
          packId: kGuandiPackId,
          lessonId: 35,
          question: '这一签问的是明年的工作变动。' * 20,
          note: '记一笔，等事情有结果再回来更新。' * 20,
        ),
        pack: kGuandiPack,
        lesson: catalog.lesson(kGuandiPackId, 35),
        eventName: '换工作',
      ),
    ))!;

    expect(_pngHeight(plain), lessThanOrEqualTo(4000));
    expect(_pngHeight(plain), greaterThan(3000));
    expect(_pngHeight(busy), lessThanOrEqualTo(4000));
    expect(_pngHeight(busy), greaterThan(3000));
  });

  testWidgets('问题和备注超过四行也整段画，不截在四行', (WidgetTester tester) async {
    final String eightLines =
        List<String>.filled(8, '这一行是手写换行').join('\n');
    final Uint8List bytes = (await tester.runAsync(
      () => RecordShare.buildImage(
        _record(question: eightLines, note: eightLines),
        pack: kGuanyinPack,
        lesson: catalog.lesson(kGuanyinPackId, 20),
      ),
    ))!;

    expect(_pngHeight(bytes), greaterThan(1600));
  });

  testWidgets('特别长的内容不会画出设备画不了的高度', (WidgetTester tester) async {
    final String manyLines =
        List<String>.filled(200, '这一行是手写换行').join('\n');
    final Uint8List bytes = (await tester.runAsync(
      () => RecordShare.buildImage(
        _record(question: manyLines, note: manyLines),
        pack: kGuanyinPack,
        lesson: catalog.lesson(kGuanyinPackId, 20),
      ),
    ))!;

    expect(_pngHeight(bytes), lessThanOrEqualTo(4000));
    expect(_pngHeight(bytes), greaterThan(3000));
  });

  testWidgets('保存到相册：名字不带扩展名，图都进「灵课记」相册', (
    WidgetTester tester,
  ) async {
    final GalPlatform previous = GalPlatform.instance;
    final _FakeGal fake = _FakeGal();
    GalPlatform.instance = fake;
    addTearDown(() => GalPlatform.instance = previous);

    await tester.runAsync(
      () => RecordShare.saveImage(
        _record(),
        pack: kGuanyinPack,
        lesson: catalog.lesson(kGuanyinPackId, 20),
      ),
    );

    expect(fake.name, '灵课记录_20261117_1432');
    expect(fake.album, ImageSaver.album);
    expect(fake.byteLength, greaterThan(0));
  });

  testWidgets('多选汇总图是有效 PNG，条数越多图越高', (WidgetTester tester) async {
    final Uint8List two = (await tester.runAsync(
      () => RecordShare.buildListImage(
        <LessonRecord>[
          _record(divinedAt: DateTime(2026, 11, 17, 14, 32)),
          _record(
            divinedAt: DateTime(2026, 11, 15, 9, 10),
            packId: kWenshuPackId,
            lessonId: 1,
          ),
        ],
        catalog: catalog,
        now: _now,
      ),
    ))!;
    final Uint8List four = (await tester.runAsync(
      () => RecordShare.buildListImage(
        <LessonRecord>[
          _record(divinedAt: DateTime(2026, 11, 17, 14, 32)),
          _record(divinedAt: DateTime(2026, 11, 15, 9, 10)),
          _record(divinedAt: DateTime(2026, 11, 11, 21, 40)),
          _record(divinedAt: DateTime(2026, 11, 3, 7, 55)),
        ],
        catalog: catalog,
        now: _now,
      ),
    ))!;

    expect(two.sublist(0, 8), <int>[
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
    ]);
    expect(ByteData.sublistView(two).getUint32(16), 1080);
    expect(_pngHeight(four), greaterThan(_pngHeight(two)));
  });

  testWidgets('多选图太长时只画得下的部分，不超出设备能画的高度', (
    WidgetTester tester,
  ) async {
    final List<LessonRecord> many = <LessonRecord>[
      for (int i = 0; i < 60; i++)
        _record(
          divinedAt: DateTime(2026, 11, 1).add(Duration(hours: i)),
          question: '第 $i 次灵课：这件事接下来会不会有变化，'
              '需要等多久才能看到结果，过程中要注意什么？',
          note: '这一条备注不该出现在汇总图里。',
        ),
    ];

    final Uint8List bytes = (await tester.runAsync(
      () => RecordShare.buildListImage(
        many,
        catalog: catalog,
        eventNames: const <int, String>{1: '换工作'},
        order: RecordShareOrder.descending,
        now: _now,
      ),
    ))!;

    expect(ByteData.sublistView(bytes).getUint32(16), 1080);
    expect(_pngHeight(bytes), lessThanOrEqualTo(4000));
    expect(_pngHeight(bytes), greaterThan(3000));
  });

  test('多选图文件名带条数和导出时间', () {
    expect(
      RecordShare.listFileName(
        <LessonRecord>[_record(), _record(), _record()],
        now: _now,
      ),
      '灵课记录_3条_20261213_2104.png',
    );
  });

  testWidgets('多选图存相册：名字不带扩展名', (WidgetTester tester) async {
    final GalPlatform previous = GalPlatform.instance;
    final _FakeGal fake = _FakeGal();
    GalPlatform.instance = fake;
    addTearDown(() => GalPlatform.instance = previous);

    await tester.runAsync(
      () => RecordShare.saveListImage(
        <LessonRecord>[_record(), _record()],
        catalog: catalog,
        now: _now,
      ),
    );

    expect(fake.name, '灵课记录_2条_20261213_2104');
    expect(fake.album, ImageSaver.album);
    expect(fake.byteLength, greaterThan(0));
  });
}

/// 测试里直接从工程目录读 assets 文件，模拟 AssetBundle。
class _FileAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final Uint8List bytes = await File(key).readAsBytes();
    return ByteData.sublistView(bytes);
  }
}