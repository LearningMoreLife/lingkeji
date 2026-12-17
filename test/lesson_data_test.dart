import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/data/lesson_repository.dart';
import 'package:lingkeji/models/lesson.dart';

void main() {
  late LessonRepository repository;

  setUpAll(() {
    final String source = File('assets/data/guanyin_lingke_lingyan.json')
        .readAsStringSync();
    repository = LessonRepository.fromJsonString(source);
  });

  test('三十二课数据完整且卦象覆盖全部五位组合', () {
    expect(repository.lessons.length, 32);
    expect(
      repository.lessons.map((Lesson l) => l.id).toSet(),
      <int>{for (int i = 1; i <= 32; i++) i},
    );
    final Set<String> patterns =
        repository.lessons.map((Lesson l) => l.pattern).toSet();
    expect(patterns.length, 32);
    expect(
      patterns,
      <String>{
        for (int value = 0; value < 32; value++)
          value.toRadixString(2).padLeft(5, '0'),
      },
    );
    for (final Lesson lesson in repository.lessons) {
      expect(lesson.pattern.length, 5);
      expect(RegExp(r'^[01]{5}$').hasMatch(lesson.pattern), isTrue);
      expect(lesson.verse.length, 4);
      expect(lesson.explanation.length, 4);
      expect(lesson.name, isNotEmpty);
      expect(<String>['上上', '中上', '中平', '下下'], contains(lesson.grade));
    }
  });

  test('验收用例：课号与卦象一致', () {
    expect(repository.byPattern('11111')!.id, 1);
    expect(repository.byPattern('11111')!.name, '升进卦');
    expect(repository.byPattern('10000')!.id, 2);
    expect(repository.byPattern('10000')!.name, '从革卦');
    expect(repository.byPattern('10101')!.id, 20);
    expect(repository.byPattern('10101')!.name, '得禄卦');
    expect(repository.byPattern('10101')!.grade, '上上');
    expect(repository.byPattern('00000')!.id, 32);
    expect(repository.byPattern('00000')!.name, '绝迹卦');
  });

  test('全部 32 课的课号、卦象、卦名与底本对照表一致', () {
    const List<(int, String, String)> expected = <(int, String, String)>[
      (1, '11111', '升进卦'),
      (2, '10000', '从革卦'),
      (3, '01000', '曲直卦'),
      (4, '00100', '润下卦'),
      (5, '00010', '炎火卦'),
      (6, '00001', '稼穑卦'),
      (7, '11000', '进远卦'),
      (8, '10100', '得助卦'),
      (9, '10010', '获安卦'),
      (10, '10001', '随心卦'),
      (11, '01100', '百逢卦'),
      (12, '01010', '安吉卦'),
      (13, '01001', '举进卦'),
      (14, '00110', '安静卦'),
      (15, '00101', '阻隔卦'),
      (16, '00011', '消厄卦'),
      (17, '11100', '至喜卦'),
      (18, '11001', '犹豫卦'),
      (19, '10110', '丰稔卦'),
      (20, '10101', '得禄卦'),
      (21, '01110', '福禄卦'),
      (22, '10011', '明显卦'),
      (23, '01101', '凝滞卦'),
      (24, '01011', '荣显卦'),
      (25, '00111', '福厚卦'),
      (26, '11010', '永成卦'),
      (27, '01111', '岁稔卦'),
      (28, '11011', '开发卦'),
      (29, '11110', '天禄卦'),
      (30, '10111', '后喜卦'),
      (31, '11101', '迟滞卦'),
      (32, '00000', '绝迹卦'),
    ];
    expect(repository.lessons.length, expected.length);
    for (final (int id, String pattern, String name) in expected) {
      final Lesson lesson = repository.byId(id)!;
      expect(lesson.pattern, pattern, reason: '第 $id 课卦象');
      expect(lesson.name, name, reason: '第 $id 课卦名');
      expect(repository.byPattern(pattern)!.id, id, reason: '$pattern 反查课号');
    }
  });

  test('第 17 课至喜卦等第按底本为中上', () {
    final Lesson lesson = repository.byId(17)!;
    expect(lesson.name, '至喜卦');
    expect(lesson.grade, '中上');
    expect(lesson.pattern, '11100');
  });

  test('按灵岩山寺流通版校正的文本', () {
    expect(repository.byId(2)!.explanation[1], '病人疴瘥离床席。凡事经营有理。');
    expect(repository.byId(3)!.verse[2], '喜逢戊巳日');
    expect(repository.byId(7)!.explanation[0], '此卦求财随意。所干宜用庚申。');
    expect(repository.byId(8)!.verse[0], '所干蒙天祐');
    expect(repository.byId(8)!.explanation[2], '炉内明焚香火。空中暗助神只。');
    expect(repository.byId(11)!.name, '百逢卦');
    expect(repository.byId(16)!.explanation[0], '此卦丙已无战。自然百事安康。');
    expect(repository.byId(17)!.explanation[2], '君子时乖运拙。小人得逞偻㑩。');
    expect(repository.byId(18)!.verse[2], '婚姻返成害');
    expect(repository.byId(18)!.explanation[2], '口舌切须谨慎。利名莫苦贪求。');
    expect(repository.byId(22)!.explanation[3], '炉香蒸处紫烟生。眷属安然吉庆。');
    expect(repository.byId(26)!.explanation[3], '是非口舌尽消镕。祸去福来远永。');
    expect(repository.byId(30)!.explanation[3], '宁看锦色耀重添。官禄增崇荣显。');
    expect(repository.byId(32)!.verse[2], '如屈石窑内');

    final OriginalNote method =
        repository.frontMatter.firstWhere((OriginalNote n) => n.id == 'method');
    expect(method.title, '观音灵感课占卜铜钱制作');
    expect(method.paragraphs[0], contains('（说明：后文有仪轨，原版这里的使用方法删除）'));
    expect(method.paragraphs[1], contains('（说明：后文有仪轨，原版这里的使用方法删除）'));
    final OriginalNote verseNote =
        repository.frontMatter.firstWhere((OriginalNote n) => n.id == 'verse');
    expect(verseNote.paragraphs[0], contains('缘汝能辨'));
    expect(verseNote.paragraphs.last, startsWith('志心念七遍'));
  });

  test('课号直查与关键词搜索', () {
    expect(repository.byId(20)!.name, '得禄卦');
    expect(repository.byId(33), isNull);
    expect(repository.byId(0), isNull);

    expect(repository.search('').length, 32);
    expect(
      repository.search('彩凤').map((Lesson l) => l.id),
      contains(1),
    );
    expect(
      repository.search('得禄').map((Lesson l) => l.id),
      <int>[20],
    );
    expect(repository.search('不存在的词'), isEmpty);
  });

  test('原书说明包含序、使用方法、法语、偈与缘起', () {
    final List<String> ids =
        repository.frontMatter.map((OriginalNote n) => n.id).toList();
    expect(
      ids,
      containsAll(<String>[
        'preface',
        'method',
        'dharma_words',
        'verse',
        'origin',
      ]),
    );
    for (final OriginalNote note in repository.frontMatter) {
      expect(note.title, isNotEmpty);
      expect(note.paragraphs, isNotEmpty);
    }
  });

  test('非法数据会被拒绝', () {
    expect(
      () => LessonRepository.fromJsonString('{"edition":"other","version":1,"title":"x","lessons":[]}'),
      throwsFormatException,
    );
    expect(
      () => LessonRepository.fromJsonString('not json'),
      throwsFormatException,
    );
  });
}
