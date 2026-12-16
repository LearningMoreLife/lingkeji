import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lingqianji/data/lesson_repository.dart';
import 'package:lingqianji/data/pack_registry.dart';
import 'package:lingqianji/models/lesson.dart';

void main() {
  late LessonRepository repository;

  setUpAll(() {
    final String source =
        File('assets/data/guandi_lingqian.json').readAsStringSync();
    repository = LessonRepository.fromJsonString(source, pack: kGuandiPack);
  });

  test('关帝灵签一百签齐全，签号 1–100', () {
    expect(repository.lessons.length, 100);
    expect(
      repository.lessons.map((Lesson l) => l.id).toSet(),
      <int>{for (int i = 1; i <= 100; i++) i},
    );
    expect(kGuandiPack.entryCount, 100);
    expect(kGuandiPack.sample, isFalse);
  });

  test('每签含签题、干支吉格与八个分区', () {
    const List<String> titles = <String>[
      '签诗',
      '圣意',
      '东坡解',
      '碧仙注',
      '解曰',
      '释义',
      '占验',
      '故事',
    ];
    final RegExp gradePattern = RegExp(r'^[甲乙丙丁戊己庚辛壬癸]{2} (大吉|上吉|上上|中吉|中平|下下)$');
    for (final Lesson lesson in repository.lessons) {
      expect(lesson.name, isNotEmpty, reason: '第 ${lesson.id} 签签题');
      expect(gradePattern.hasMatch(lesson.grade), isTrue,
          reason: '第 ${lesson.id} 签等第：${lesson.grade}');
      expect(
        lesson.sections.map((LessonSection s) => s.title).toList(),
        titles,
        reason: '第 ${lesson.id} 签分区',
      );
      final Map<String, List<String>> sections = <String, List<String>>{
        for (final LessonSection s in lesson.sections) s.title: s.lines,
      };
      final List<String> poem = sections['签诗']!;
      expect(poem.length, 4, reason: '第 ${lesson.id} 签签诗句数');
      for (final String line in poem) {
        expect(line.length, 7, reason: '第 ${lesson.id} 签签诗字数：$line');
      }
      expect(sections['圣意']!.length, 2, reason: '第 ${lesson.id} 签圣意');
      expect(sections['东坡解']!.length, 2, reason: '第 ${lesson.id} 签东坡解');
      expect(sections['碧仙注']!.length, greaterThanOrEqualTo(4),
          reason: '第 ${lesson.id} 签碧仙注');
      for (final String title in <String>['解曰', '释义', '占验', '故事']) {
        expect(sections[title], isNotEmpty, reason: '第 ${lesson.id} 签$title');
        for (final String line in sections[title]!) {
          expect(line.trim(), isNotEmpty, reason: '第 ${lesson.id} 签$title 空行');
          expect(line.contains('一本作'), isFalse,
              reason: '第 ${lesson.id} 签$title 混入校注');
        }
      }
    }
  });

  test('验收用例：首尾签、校改字与缺故事', () {
    final Lesson first = repository.byId(1)!;
    expect(first.name, '汉高祖入关');
    expect(first.grade, '甲甲 大吉');
    expect(first.sections.first.lines.first, '巍巍独步向云间');

    final Lesson last = repository.byId(100)!;
    expect(last.name, '唐明宗祷告天');
    expect(last.grade, '癸癸 上上');
    expect(last.sections.first.lines.first, '我本天仙雷雨师');

    final String poem87 = repository
        .byId(87)!
        .sections
        .firstWhere((LessonSection s) => s.title == '签诗')
        .lines
        .join();
    expect(poem87.contains('敌国'), isTrue);
    expect(poem87.contains('惜凤毛'), isTrue);

    final String poem95 = repository
        .byId(95)!
        .sections
        .firstWhere((LessonSection s) => s.title == '签诗')
        .lines
        .join();
    expect(poem95.contains('已如许'), isTrue);

    for (final int id in <int>[67, 74, 80, 88, 95]) {
      final LessonSection story = repository
          .byId(id)!
          .sections
          .firstWhere((LessonSection s) => s.title == '故事');
      expect(story.lines, <String>['（原书缺）'], reason: '第 $id 签故事');
    }
  });

  test('签题、签诗与释义可搜索', () {
    expect(repository.byId(0), isNull);
    expect(repository.byId(101), isNull);
    expect(repository.search('').length, 100);
    expect(repository.search('汉高祖入关').map((Lesson l) => l.id), <int>[1]);
    expect(repository.search('巍巍独步向云间').map((Lesson l) => l.id), <int>[1]);
    expect(repository.search('抽得终签百事宜').map((Lesson l) => l.id), <int>[100]);
    expect(repository.search('不存在的词'), isEmpty);
  });

  test('原书说明含概说与整理说明', () {
    final List<String> ids =
        repository.frontMatter.map((OriginalNote n) => n.id).toList();
    expect(ids, containsAll(<String>['about', 'editorial']));
    for (final OriginalNote note in repository.frontMatter) {
      expect(note.title, isNotEmpty);
      expect(note.paragraphs, isNotEmpty);
    }
  });
}