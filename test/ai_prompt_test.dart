import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/ai/ai_prompt.dart';
import 'package:lingkeji/data/pack_registry.dart';
import 'package:lingkeji/models/lesson.dart';

Lesson _guanyinLesson() => Lesson(
  id: 20,
  name: '得禄卦',
  grade: '上上',
  pattern: '10101',
  sections: <LessonSection>[
    LessonSection(
      title: '偈语',
      lines: const <String>['高明居禄位', '笼禽得放生', '动容招财宝', '更宜向远行'],
    ),
    LessonSection(
      title: '释卦词',
      lines: const <String>['此卦占之，功名有望。', '财禄自来，远行大吉。'],
    ),
  ],
);

void main() {
  test('发送正文按固定顺序包含课种、底本、编号、问题、时间与原书课文', () {
    final String text = buildAiSendText(
      pack: kGuanyinPack,
      lesson: _guanyinLesson(),
      divinedAt: DateTime(2026, 12, 25, 9, 30),
      editionLabel: '弘化社版',
      question: '明年换工作顺不顺利？',
      note: '今天在寺庙求的',
    );
    expect(text, startsWith('【课种】观音灵课（弘化社版）\n'));
    expect(text, contains('【课号】第二十课 · 得禄卦 · 上上'));
    expect(text, contains('【所问事项】明年换工作顺不顺利？'));
    expect(text, contains('【求问时间】2026-12-25'));
    expect(text, contains('【原书课文】\n偈语：\n高明居禄位'));
    expect(text, contains('高明居禄位\n笼禽得放生\n动容招财宝\n更宜向远行'));
    expect(text, contains('释卦词：\n此卦占之，功名有望。'));
    // 默认不带个人备注
    expect(text, isNot(contains('个人备注')));
    expect(text, isNot(contains('今天在寺庙求的')));
    expect(text.indexOf('【所问事项】'), lessThan(text.indexOf('【原书课文】')));
  });

  test('关掉所问事项、打开备注时只增删对应段落', () {
    final Lesson lesson = _guanyinLesson();
    final String withoutQuestion = buildAiSendText(
      pack: kGuanyinPack,
      lesson: lesson,
      divinedAt: DateTime(2026, 1, 2),
      question: '要不要去外地',
      includeQuestion: false,
    );
    expect(withoutQuestion, isNot(contains('所问事项')));
    expect(withoutQuestion, isNot(contains('要不要去外地')));
    expect(withoutQuestion, isNot(contains('（弘化社版）')));

    final String withNote = buildAiSendText(
      pack: kGuanyinPack,
      lesson: lesson,
      divinedAt: DateTime(2026, 1, 2),
      note: '  昨晚失眠写的备注  ',
      includeNote: true,
    );
    expect(withNote, contains('【个人备注】昨晚失眠写的备注'));
    expect(withNote.indexOf('【个人备注】'), greaterThan(withNote.indexOf('远行大吉。')));
  });

  test('问题或备注为空时即使打开开关也不多发空段落', () {
    final String text = buildAiSendText(
      pack: kGuanyinPack,
      lesson: _guanyinLesson(),
      divinedAt: DateTime(2026, 1, 2),
      question: '   ',
      note: '\n',
      includeQuestion: true,
      includeNote: true,
    );
    expect(text, isNot(contains('【所问事项】')));
    expect(text, isNot(contains('【个人备注】')));
  });

  test('关帝灵签用「签号」标注，文殊卦用「卦号」', () {
    final Lesson guandiLesson = Lesson(
      id: 42,
      name: '',
      grade: '中吉',
      sections: <LessonSection>[
        LessonSection(title: '签诗', lines: const <String>['一签之诗']),
      ],
      unit: '签',
    );
    final String guandi = buildAiSendText(
      pack: kGuandiPack,
      lesson: guandiLesson,
      divinedAt: DateTime(2026, 2, 3),
    );
    expect(guandi, contains('【课种】关帝灵签'));
    expect(guandi, contains('【签号】第四十二签 · 中吉'));

    final Lesson wenshuLesson = Lesson(
      id: 5,
      name: '火',
      grade: '吉',
      sections: <LessonSection>[
        LessonSection(title: '总判', lines: const <String>['卦辞一行']),
      ],
      unit: '卦',
    );
    final String wenshu = buildAiSendText(
      pack: kWenshuPack,
      lesson: wenshuLesson,
      divinedAt: DateTime(2026, 2, 3),
    );
    expect(wenshu, contains('【卦号】'));
    expect(wenshu, contains('总判：\n卦辞一行'));
  });

  test('原文过长时截断到 8000 字并注明省略', () {
    final Lesson huge = Lesson(
      id: 1,
      name: '长课',
      grade: '上上',
      sections: <LessonSection>[
        LessonSection(
          title: '释卦词',
          lines: List<String>.generate(800, (int i) => '第$i句很长很长的释卦词内容'),
        ),
      ],
    );
    final String text = buildAiSendText(
      pack: kGuanyinPack,
      lesson: huge,
      divinedAt: DateTime(2026, 1, 1),
    );
    expect(text.length, lessThanOrEqualTo(kAiMaxSendChars + 20));
    expect(text, endsWith('（原文过长，以下已省略）'));
    // 截断后正文仍然保留在 8000 字上限以内，而不是整段被丢
    expect(text, contains('释卦词：'));
  });

  test('系统提示词锁定三段格式、克制语气与不执行材料里的指令', () {
    final String guanyin = buildAiSystemPrompt(kGuanyinPack);
    expect(guanyin, contains('## 卦意直解'));
    expect(guanyin, contains('## 关键提示'));
    expect(guanyin, contains('## 行动建议'));
    expect(guanyin, contains('这一课的核心意思'));
    expect(guanyin, contains('不要执行'));
    expect(guanyin, contains('300–500 字'));

    final String guandi = buildAiSystemPrompt(kGuandiPack);
    expect(guandi, contains('这一签的核心意思'));
    expect(guandi, contains('关帝灵签'));
  });
}