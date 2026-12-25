import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/app.dart';
import 'package:lingkeji/data/data_revision.dart';
import 'package:lingkeji/data/display_settings.dart';
import 'package:lingkeji/data/event_db.dart';
import 'package:lingkeji/data/pack_catalog.dart';
import 'package:lingkeji/data/pack_registry.dart';
import 'package:lingkeji/data/record_sort.dart';
import 'package:lingkeji/models/coin_pattern.dart';
import 'package:lingkeji/models/lesson_record.dart';
import 'package:lingkeji/models/record_event.dart';
import 'package:lingkeji/models/record_tag.dart';
import 'package:lingkeji/models/verification_status.dart';
import 'package:lingkeji/widgets/coin_pattern_input.dart';
import 'package:lingkeji/widgets/record_card.dart';
import 'package:lingkeji/widgets/settings_widgets.dart';
import 'package:lingkeji/widgets/verification_selector.dart';

import 'support/fakes.dart';

void main() {
  late PackCatalog catalog;

  setUpAll(() async {
    catalog = await PackCatalog.load(bundle: _FileAssetBundle());
  });

  Future<void> pumpApp(
    WidgetTester tester, {
    required InMemoryRecordStore store,
    InMemoryTagSource? tagSource,
    EventSource? eventSource,
    FakeBackupFileIo? fileIo,
    FakePackSettings? packSettings,
    FakeEditionSettings? editionSettings,
    FakeDisplaySettings? displaySettings,
    PackCatalog? catalogOverride,
    DateTime Function()? clock,
  }) async {
    tester.view.physicalSize = const Size(420, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      LingkeApp(
        catalog: catalogOverride ?? catalog,
        store: store,
        tagSource: tagSource ?? InMemoryTagSource(),
        eventSource: eventSource ?? InMemoryEventSource(store),
        fileIo: fileIo ?? FakeBackupFileIo(),
        clock: clock,
        packSettings: packSettings ?? FakePackSettings(),
        editionSettings: editionSettings ?? FakeEditionSettings(),
        displaySettings: displaySettings ?? FakeDisplaySettings(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final Finder finder = find.byKey(ValueKey<String>(key));
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapNav(WidgetTester tester, String label) async {
    final Finder finder = find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text(label),
    );
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> setCoins(WidgetTester tester, String pattern) async {
    // 每个位置从未输入开始按：1 = 字面按一下，0 = 幕面按两下
    for (int i = 0; i < 5; i++) {
      final Finder slot = find.byKey(ValueKey<String>('coin-slot-$i'));
      final int taps = pattern[i] == '1' ? 1 : 2;
      for (int n = 0; n < taps; n++) {
        await tester.ensureVisible(slot);
        await tester.pumpAndSettle();
        await tester.tap(slot);
        await tester.pump();
      }
    }
    await tester.pumpAndSettle();
  }

  LessonRecord sampleRecord({
    int? id,
    String packId = 'guanyin',
    int lessonId = 20,
    String question = '所问事项',
    DateTime? divinedAt,
    VerificationStatus verification = VerificationStatus.pending,
    String note = '',
    int? eventId,
    List<RecordTag> tags = const <RecordTag>[],
  }) {
    final DateTime time = divinedAt ?? DateTime(2026, 12, 15, 15, 30);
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

  group('灵课查阅', () {
    testWidgets('底部双导航、灵课列表与原书说明', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore();
      await pumpApp(tester, store: store);
      expect(find.text('我的记录'), findsWidgets);
      expect(find.text('还没有记录'), findsOneWidget);

      await tapNav(tester, '查阅');
      expect(find.text('全部灵课 · 32 课'), findsOneWidget);
      await tapKey(tester, 'original-notes');
      expect(find.text('原书说明'), findsOneWidget);
      expect(find.text('观音感应灵课石印流通序'), findsOneWidget);
    });

    testWidgets('五钱卦象反查：未输入/部分输入/全部幕面严格区分', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore();
      await pumpApp(tester, store: store);
      await tapNav(tester, '查阅');

      expect(find.byKey(const ValueKey<String>('pattern-match')), findsNothing);
      expect(find.text('全部灵课 · 32 课'), findsOneWidget);

      // 部分输入：不显示匹配结果
      await tester.tap(find.byKey(const ValueKey<String>('coin-slot-0')));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('pattern-match')), findsNothing);
      expect(find.textContaining('还有 4 个位置未输入'), findsOneWidget);

      // 完整输入 10101 → 第二十课 得禄卦
      await tapKey(tester, 'coin-reset');
      await setCoins(tester, '10101');
      final Finder match = find.byKey(const ValueKey<String>('pattern-match'));
      expect(match, findsOneWidget);
      expect(
        find.descendant(of: match, matching: find.text('第二十课 · 得禄卦')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: match, matching: find.text('金 ○ 水 ○ 土')),
        findsOneWidget,
      );

      // 重置后匹配消失
      await tapKey(tester, 'coin-reset');
      expect(find.byKey(const ValueKey<String>('pattern-match')), findsNothing);

      // 全部幕面 00000 → 第三十二课 绝迹卦
      await setCoins(tester, '00000');
      final Finder match32 = find.byKey(const ValueKey<String>('pattern-match'));
      expect(match32, findsOneWidget);
      expect(
        find.descendant(of: match32, matching: find.text('第三十二课 · 绝迹卦')),
        findsOneWidget,
      );

      // 查阅只读：不会自动产生记录
      expect(store.records, isEmpty);

      // 点击预览进入详情，展示完整课文
      await tapKey(tester, 'pattern-match');
      expect(find.text('偈语'), findsOneWidget);
      expect(find.textContaining('尘暗秦时镜'), findsOneWidget);
      expect(find.textContaining('此卦忧疑之兆'), findsOneWidget);
    });

    testWidgets('课号直查与关键词搜索', (WidgetTester tester) async {
      await pumpApp(tester, store: InMemoryRecordStore());
      await tapNav(tester, '查阅');

      await tester.enterText(
        find.byKey(const ValueKey<String>('lesson-id-lookup')),
        '33',
      );
      await tester.pumpAndSettle();
      expect(find.text('请输入 1–32 的课号'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('direct-match')), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey<String>('lesson-id-lookup')),
        '20',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('direct-match')), findsOneWidget);
      expect(find.text('第二十课 · 得禄卦'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('lesson-search')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('lesson-search')),
        '彩凤',
      );
      await tester.pumpAndSettle();
      expect(find.text('搜索结果 · 1 课'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('lesson-row-1')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('lesson-row-2')), findsNothing);
    });
  });

  group('新增记录', () {
    testWidgets('部分卦象不允许保存；完整 10101 自动匹配并保存', (WidgetTester tester) async {
      final DateTime fixedNow = DateTime(2026, 12, 15, 15, 30);
      final InMemoryRecordStore store = InMemoryRecordStore();
      await pumpApp(tester, store: store, clock: () => fixedNow);

      await tapKey(tester, 'add-record');
      expect(find.text('记一课'), findsOneWidget);

      // 只输入两个位置 → 不能保存
      await tester.tap(find.byKey(const ValueKey<String>('coin-slot-0')));
      await tester.tap(find.byKey(const ValueKey<String>('coin-slot-2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('lesson-preview')), findsNothing);
      await tapKey(tester, 'save-record');
      expect(find.textContaining('请完成五钱卦象输入'), findsWidgets);
      expect(store.records, isEmpty);

      // 重置后完整输入 10101
      await tapKey(tester, 'coin-reset');
      expect(find.byKey(const ValueKey<String>('lesson-preview')), findsNothing);
      await setCoins(tester, '10101');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('lesson-preview')),
          matching: find.text('第二十课 · 得禄卦'),
        ),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('question-input')),
        '这次面试能否顺利？',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('note-input')),
        '第一次记录',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'save-record');

      expect(store.records.length, 1);
      final LessonRecord saved = store.records.single;
      expect(saved.lessonId, 20);
      expect(saved.question, '这次面试能否顺利？');
      expect(saved.note, '第一次记录');
      expect(saved.verification, VerificationStatus.pending);
      expect(saved.divinedAt, fixedNow);
      expect(saved.createdAt, fixedNow);
      expect(saved.updatedAt, fixedNow);

      // 回到列表，记录可见
      expect(find.text('我的记录'), findsWidgets);
      expect(find.text('第二十课 · 得禄卦'), findsOneWidget);
      expect(find.text('待验证'), findsOneWidget);
    });

    testWidgets('同一帧连点同一位置不丢状态', (WidgetTester tester) async {
      await pumpApp(tester, store: InMemoryRecordStore());
      await tapKey(tester, 'add-record');
      final Finder slot = find.byKey(const ValueKey<String>('coin-slot-0'));
      await tester.tap(slot);
      await tester.tap(slot);
      await tester.pumpAndSettle();
      final CoinPatternInput input = tester.widget<CoinPatternInput>(
        find.byType(CoinPatternInput),
      );
      expect(input.values[0], CoinState.back);
    });

    testWidgets('按课号输入：33 提示越界；与卦象输入同步', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore();
      await pumpApp(tester, store: store);
      await tapKey(tester, 'add-record');
      await tapKey(tester, 'mode-lesson');

      await tester.enterText(
        find.byKey(const ValueKey<String>('lesson-id-input')),
        '33',
      );
      await tester.pumpAndSettle();
      expect(find.text('课号需在 1–32 之间'), findsOneWidget);
      await tapKey(tester, 'save-record');
      expect(find.textContaining('请输入 1–32 的课号'), findsWidgets);
      expect(store.records, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey<String>('lesson-id-input')),
        '20',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('lesson-preview')), findsOneWidget);
      expect(find.text('第二十课 · 得禄卦'), findsOneWidget);

      // 切回按卦象，五个位置与课号同步为 10101
      await tapKey(tester, 'mode-pattern');
      final CoinPatternInput input = tester.widget<CoinPatternInput>(
        find.byType(CoinPatternInput),
      );
      expect(patternForStates(input.values), '10101');

      // 清空卦象后预览消失，课号输入同步清空
      await tapKey(tester, 'coin-reset');
      expect(find.byKey(const ValueKey<String>('lesson-preview')), findsNothing);
      await tapKey(tester, 'mode-lesson');
      final TextField idField = tester.widget<TextField>(
        find.byKey(const ValueKey<String>('lesson-id-input')),
      );
      expect(idField.controller!.text, isEmpty);
    });

    testWidgets('添加记录填了内容后按返回：先确认，取消留下、确认才放弃退出', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore();
      await pumpApp(tester, store: store);
      await tapKey(tester, 'add-record');

      final Finder question =
          find.byKey(const ValueKey<String>('question-input'));
      await tester.ensureVisible(question);
      await tester.pumpAndSettle();
      await tester.enterText(question, '写了一半');
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('放弃未保存的内容？'), findsOneWidget);
      expect(find.text('这条记录还没有保存，退出后会丢失。'), findsOneWidget);

      // 继续编辑：留在页面，已填内容还在
      await tapKey(tester, 'keep-editing');
      expect(find.text('记一课'), findsWidgets);
      expect(find.text('写了一半'), findsOneWidget);
      expect(store.records, isEmpty);

      // 再按返回并确认退出：不保存
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tapKey(tester, 'confirm-exit-edit');
      expect(find.text('我的记录'), findsWidgets);
      expect(find.text('还没有记录'), findsOneWidget);
      expect(store.records, isEmpty);
    });

    testWidgets('添加记录什么都没填时，点返回直接退出不弹确认', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore();
      await pumpApp(tester, store: store);
      await tapKey(tester, 'add-record');
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('放弃未保存的内容？'), findsNothing);
      expect(find.text('我的记录'), findsWidgets);
      expect(store.records, isEmpty);
    });

    testWidgets('编辑记录改了内容后按返回也会确认，确认退出不保存修改', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, note: '原备注'),
      ]);
      await pumpApp(tester, store: store);
      await tapKey(tester, 'record-1');
      await tapKey(tester, 'edit-record');

      final Finder note = find.byKey(const ValueKey<String>('note-input'));
      await tester.ensureVisible(note);
      await tester.pumpAndSettle();
      await tester.enterText(note, '改了一半');
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('放弃未保存的内容？'), findsOneWidget);
      expect(find.text('修改还没有保存，退出后会丢失。'), findsOneWidget);

      await tapKey(tester, 'confirm-exit-edit');
      expect(find.text('记录详情'), findsOneWidget);
      expect(store.records.single.note, '原备注');
    });

    testWidgets('记一课右上角「课偈」打开课偈抽屉，关闭后已填内容仍在', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore();
      await pumpApp(tester, store: store);
      await tapKey(tester, 'add-record');
      expect(find.byKey(const ValueKey<String>('kejie-entry')), findsOneWidget);

      // 先填一部分内容，验证开合抽屉不影响表单
      final Finder question =
          find.byKey(const ValueKey<String>('question-input'));
      await tester.ensureVisible(question);
      await tester.pumpAndSettle();
      await tester.enterText(question, '这次面试能否顺利？');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('kejie-entry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('kejie-sheet')), findsOneWidget);
      expect(find.text('观世音菩萨三十二感应课偈'), findsOneWidget);
      expect(find.text('紫金化身千百亿'), findsOneWidget);
      expect(find.text('白衣妙相三十二'), findsOneWidget);
      expect(find.text('稽首圆通自在尊'), findsOneWidget);
      expect(find.text('沙界咸称大悲主'), findsOneWidget);
      expect(find.text('南无大慈大悲灵感观世音菩萨摩诃萨'), findsOneWidget);
      expect(find.textContaining('志心念七遍'), findsOneWidget);
      expect(
        find.text('弘化社《观世音菩萨感应灵课》（民国三十六年四月初版）'),
        findsOneWidget,
      );

      // 字号四档：A+ 放大一档，A- 先还原再缩到最小档，到底后不再变化
      double verseSize() => tester
          .widget<Text>(find.text('紫金化身千百亿'))
          .style!
          .fontSize!;
      final double baseSize = verseSize();
      await tester.tap(find.byKey(const ValueKey<String>('kejie-font-plus')));
      await tester.pumpAndSettle();
      expect(verseSize(), greaterThan(baseSize));
      await tester.tap(find.byKey(const ValueKey<String>('kejie-font-minus')));
      await tester.pumpAndSettle();
      expect(verseSize(), baseSize);
      await tester.tap(find.byKey(const ValueKey<String>('kejie-font-minus')));
      await tester.pumpAndSettle();
      final double smaller = verseSize();
      expect(smaller, lessThan(baseSize));
      await tester.tap(find.byKey(const ValueKey<String>('kejie-font-minus')));
      await tester.pumpAndSettle();
      expect(verseSize(), smaller);

      // 点遮罩关闭抽屉：回到录入页，已填内容还在，也没有产生记录
      await tester.tapAt(const Offset(12, 60));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('kejie-sheet')), findsNothing);
      expect(find.text('记一课'), findsWidgets);
      expect(
        tester
            .widget<TextField>(question)
            .controller!
            .text,
        '这次面试能否顺利？',
      );
      expect(store.records, isEmpty);
    });

    testWidgets('「课偈」入口只随观音灵课显示，切到其它课种自动隐藏', (
      WidgetTester tester,
    ) async {
      await pumpApp(tester, store: InMemoryRecordStore());
      await tapKey(tester, 'add-record');
      expect(find.byKey(const ValueKey<String>('kejie-entry')), findsOneWidget);

      await tapKey(tester, 'pack-tile-guandi');
      expect(find.byKey(const ValueKey<String>('kejie-entry')), findsNothing);

      await tapKey(tester, 'pack-tile-wenshu');
      expect(find.byKey(const ValueKey<String>('kejie-entry')), findsNothing);

      await tapKey(tester, 'pack-tile-guanyin');
      expect(find.byKey(const ValueKey<String>('kejie-entry')), findsOneWidget);
    });

    testWidgets('华藏版底本下，课偈抽屉按当前底本用字并拆成四句偈', (
      WidgetTester tester,
    ) async {
      await pumpApp(
        tester,
        store: InMemoryRecordStore(),
        editionSettings: FakeEditionSettings(kGuanyinHuazangEditionId),
      );
      await tapKey(tester, 'add-record');
      await tester.tap(find.byKey(const ValueKey<String>('kejie-entry')));
      await tester.pumpAndSettle();

      expect(find.textContaining('缘汝能办'), findsOneWidget);
      expect(find.text('紫金化身千百亿'), findsOneWidget);
      expect(find.text('白衣妙相三十二'), findsOneWidget);
      expect(find.text('稽首圆通自在尊'), findsOneWidget);
      expect(find.text('沙界咸称大悲主'), findsOneWidget);
      expect(find.text('南无大慈大悲灵感观世音菩萨摩诃萨'), findsOneWidget);
      expect(find.textContaining('至心念七遍'), findsOneWidget);
      expect(find.text('华藏净宗学会《观世音菩萨感应灵课》'), findsOneWidget);
    });
  });

  group('记录详情与应验状态', () {
    testWidgets('快捷修改应验状态立即保存；失败回退原状态', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, verification: VerificationStatus.pending),
      ]);
      await pumpApp(tester, store: store);

      await tapKey(tester, 'record-1');
      expect(find.text('记录详情'), findsOneWidget);
      expect(find.textContaining('高明居禄位'), findsOneWidget);

      await tapKey(tester, 'verification-notFulfilled');
      expect(store.records.single.verification, VerificationStatus.notFulfilled);
      expect(
        tester.widget<VerificationSelector>(find.byType(VerificationSelector)).value,
        VerificationStatus.notFulfilled,
      );

      // 写库失败：界面回退并提示
      store.failUpdateVerification = true;
      await tapKey(tester, 'verification-fulfilled');
      expect(
        tester.widget<VerificationSelector>(find.byType(VerificationSelector)).value,
        VerificationStatus.notFulfilled,
      );
      expect(store.records.single.verification, VerificationStatus.notFulfilled);
      expect(find.text('修改失败，已恢复原状态'), findsOneWidget);
    });

    testWidgets('编辑备注保留原求课时间与应验状态', (WidgetTester tester) async {
      final DateTime divinedAt = DateTime(2026, 12, 1, 8, 30);
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(
          id: 1,
          divinedAt: divinedAt,
          verification: VerificationStatus.fulfilled,
          note: '旧备注',
        ),
      ]);
      await pumpApp(
        tester,
        store: store,
        clock: () => DateTime(2026, 12, 20, 10),
      );

      await tapKey(tester, 'record-1');
      await tapKey(tester, 'edit-record');
      expect(find.text('编辑记录'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey<String>('note-input')));
      await tester.enterText(
        find.byKey(const ValueKey<String>('note-input')),
        '新备注',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'save-record');

      final LessonRecord updated = store.records.single;
      expect(updated.note, '新备注');
      expect(updated.divinedAt, divinedAt);
      expect(updated.verification, VerificationStatus.fulfilled);
      expect(updated.question, '所问事项');
      expect(updated.updatedAt, DateTime(2026, 12, 20, 10));
      expect(find.text('新备注'), findsOneWidget);
      expect(find.textContaining('2026-12-01 08:30'), findsOneWidget);
    });

    testWidgets('删除记录后确认并返回列表', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1),
      ]);
      await pumpApp(tester, store: store);
      await tapKey(tester, 'record-1');
      await tapKey(tester, 'delete-record');
      expect(find.text('删除这条记录？'), findsOneWidget);
      await tapKey(tester, 'delete-confirm');
      expect(store.records, isEmpty);
      expect(find.text('还没有记录'), findsOneWidget);
    });
  });

  group('记录搜索与设置入口', () {
    testWidgets('按课号、卦名、所问事项、备注搜索', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, lessonId: 20, question: '面试', note: '甲备注'),
        sampleRecord(
          id: 2,
          lessonId: 32,
          question: '出行',
          note: '乙备注',
          divinedAt: DateTime(2026, 12, 14),
        ),
      ]);
      await pumpApp(tester, store: store);

      Future<void> search(String text) async {
        await tester.enterText(
          find.byKey(const ValueKey<String>('record-search')),
          text,
        );
        await tester.pumpAndSettle();
      }

      await search('得禄');
      expect(find.byKey(const ValueKey<String>('record-1')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('record-2')), findsNothing);

      await search('32');
      expect(find.byKey(const ValueKey<String>('record-2')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('record-1')), findsNothing);

      // 课号按精确匹配：搜「2」不应把第 20 课也带出来
      await search('2');
      expect(find.byKey(const ValueKey<String>('record-1')), findsNothing);
      expect(find.byKey(const ValueKey<String>('record-2')), findsNothing);

      await search('出行');
      expect(find.byKey(const ValueKey<String>('record-2')), findsOneWidget);

      await search('甲备注');
      expect(find.byKey(const ValueKey<String>('record-1')), findsOneWidget);
      await search('查无此词');
      expect(find.text('没有找到匹配的记录'), findsOneWidget);
    });

    testWidgets('「我的」页包含内容包开关、备份与事件管理入口', (WidgetTester tester) async {
      await pumpApp(tester, store: InMemoryRecordStore());
      await tapNav(tester, '我的');
      expect(find.text('内容包'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('pack-toggle-guanyin')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('backup-restore-entry')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('event-manage-entry')),
        findsOneWidget,
      );
    });

    testWidgets('数据整体变化通知（恢复/导入）后首页记录与课种开关自动刷新', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, question: '甲'),
      ]);
      final FakePackSettings packSettings = FakePackSettings(<String>{
        'guanyin',
        'wenshu',
        'guandi',
      });
      await pumpApp(
        tester,
        store: store,
        packSettings: packSettings,
      );
      expect(find.byKey(const ValueKey<String>('record-1')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('record-2')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('pack-filter-wenshu')),
        findsOneWidget,
      );

      // 模拟恢复/导入换了整个库：记录和内容包开关都变了
      await store.insert(sampleRecord(question: '乙'));
      packSettings.enabled = <String>{'guanyin', 'guandi'};
      bumpDataRevision();
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('record-2')), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('pack-filter-wenshu')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('pack-filter-guandi')),
        findsOneWidget,
      );
    });
  });

  group('标签与事件', () {
    testWidgets('列表按事件筛选，事件项带条数', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(
          id: 1,
          question: '甲',
          eventId: 1,
          tags: const <RecordTag>[RecordTag(id: 1, name: '工作')],
        ),
        sampleRecord(
          id: 2,
          question: '乙',
          divinedAt: DateTime(2026, 12, 14),
        ),
      ]);
      final InMemoryTagSource tags =
          InMemoryTagSource(const <RecordTag>[RecordTag(id: 1, name: '工作')]);
      final InMemoryEventSource events =
          InMemoryEventSource.withEvents(store, <RecordEvent>[
        RecordEvent(
          id: 1,
          name: '求职',
          createdAt: DateTime(2026, 12, 1),
        ),
      ]);
      await pumpApp(
        tester,
        store: store,
        tagSource: tags,
        eventSource: events,
      );

      expect(find.byKey(const ValueKey<String>('record-1')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('record-2')), findsOneWidget);
      expect(find.text('求职'), findsWidgets);
      expect(find.text('工作'), findsWidgets);

      await tapKey(tester, 'event-filter');
      expect(find.text('2 条'), findsOneWidget);
      await tester.tap(find.text('无事件'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('record-1')), findsNothing);
      expect(find.byKey(const ValueKey<String>('record-2')), findsOneWidget);
    });

    testWidgets('事件筛选下拉直接列出已归档事件并带已归档标记', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, question: '甲', eventId: 1),
        sampleRecord(id: 2, question: '乙', divinedAt: DateTime(2026, 12, 14)),
      ]);
      final InMemoryEventSource events =
          InMemoryEventSource.withEvents(store, <RecordEvent>[
        RecordEvent(
          id: 1,
          name: '旧事',
          isArchived: true,
          createdAt: DateTime(2026, 12, 1),
        ),
        RecordEvent(
          id: 2,
          name: '求职',
          createdAt: DateTime(2026, 12, 2),
        ),
      ]);
      await pumpApp(tester, store: store, eventSource: events);

      await tapKey(tester, 'event-filter');
      expect(find.text('显示已归档'), findsNothing);
      expect(find.text('已归档'), findsOneWidget);
      expect(find.text('求职'), findsWidgets);
      expect(find.text('旧事'), findsWidgets);

      // 点已归档事件即可筛出归属它的记录
      await tester.tap(find.text('旧事').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('record-1')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('record-2')), findsNothing);
    });

    testWidgets('长按进入多选，批量归属事件', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, question: '甲'),
        sampleRecord(
          id: 2,
          question: '乙',
          divinedAt: DateTime(2026, 12, 14),
        ),
      ]);
      final InMemoryEventSource events = InMemoryEventSource.withEvents(
        store,
        <RecordEvent>[
          RecordEvent(
            id: 1,
            name: '出行',
            createdAt: DateTime(2026, 12, 1),
          ),
        ],
      );
      await pumpApp(tester, store: store, eventSource: events);

      await tester.longPress(find.byKey(const ValueKey<String>('record-1')));
      await tester.pumpAndSettle();
      expect(find.text('已选 1 条'), findsOneWidget);
      await tapKey(tester, 'select-all-visible');
      expect(find.text('已选 2 条'), findsOneWidget);
      await tapKey(tester, 'batch-event');
      await tester.tap(find.text('出行'));
      await tester.pumpAndSettle();
      expect(store.records.every((LessonRecord r) => r.eventId == 1), isTrue);
      expect(find.text('已选 2 条'), findsNothing);
    });

    testWidgets('长按进入多选，批量删除所选记录', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, question: '甲'),
        sampleRecord(
          id: 2,
          question: '乙',
          divinedAt: DateTime(2026, 12, 14),
        ),
        sampleRecord(
          id: 3,
          question: '丙',
          divinedAt: DateTime(2026, 12, 13),
        ),
      ]);
      await pumpApp(tester, store: store);

      await tester.longPress(find.byKey(const ValueKey<String>('record-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('record-2')));
      await tester.pumpAndSettle();
      expect(find.text('已选 2 条'), findsOneWidget);

      // 取消确认时不删除任何记录
      await tapKey(tester, 'batch-delete');
      expect(find.text('删除所选的 2 条记录？'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(store.records.length, 3);

      await tapKey(tester, 'batch-delete');
      await tapKey(tester, 'batch-delete-confirm');
      expect(store.records.map((LessonRecord r) => r.id), <int>[3]);
      expect(find.text('已删除 2 条记录'), findsOneWidget);
      expect(find.text('已选 2 条'), findsNothing);
      expect(find.byKey(const ValueKey<String>('record-3')), findsOneWidget);
    });

    testWidgets('搜索后不可见的已选记录不再计入选中，也不会被批量删除', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, question: '甲'),
        sampleRecord(
          id: 2,
          question: '乙',
          divinedAt: DateTime(2026, 12, 14),
        ),
        sampleRecord(
          id: 3,
          question: '丙',
          divinedAt: DateTime(2026, 12, 13),
        ),
      ]);
      await pumpApp(tester, store: store);

      await tester.longPress(find.byKey(const ValueKey<String>('record-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('record-2')));
      await tester.pumpAndSettle();
      expect(find.text('已选 2 条'), findsOneWidget);

      // 搜索只剩「甲」：被藏起来的 record-2 应从选中集里去掉
      await tester.enterText(
        find.byKey(const ValueKey<String>('record-search')),
        '甲',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('record-2')), findsNothing);
      expect(find.text('已选 1 条'), findsOneWidget);

      await tapKey(tester, 'batch-delete');
      expect(find.text('删除所选记录？'), findsOneWidget);
      await tapKey(tester, 'batch-delete-confirm');
      expect(store.records.map((LessonRecord r) => r.id), <int>[2, 3]);
    });

    testWidgets('详情页展示记录所属事件和标签', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(
          id: 1,
          question: '详情',
          eventId: 1,
          tags: const <RecordTag>[RecordTag(id: 1, name: '工作')],
        ),
      ]);
      final InMemoryTagSource tags =
          InMemoryTagSource(const <RecordTag>[RecordTag(id: 1, name: '工作')]);
      final InMemoryEventSource events =
          InMemoryEventSource.withEvents(store, <RecordEvent>[
        RecordEvent(id: 1, name: '求职', createdAt: DateTime(2026, 12, 1)),
      ]);
      await pumpApp(
        tester,
        store: store,
        tagSource: tags,
        eventSource: events,
      );
      await tapKey(tester, 'record-1');
      expect(find.text('归属与标签'), findsOneWidget);
      expect(find.text('求职'), findsOneWidget);
      expect(find.text('工作'), findsOneWidget);
    });
  });

  group('多课种整合', () {
    testWidgets('记一课切到关帝灵签：按签号录入并保存 packId', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore();
      await pumpApp(tester, store: store);

      await tapKey(tester, 'add-record');
      expect(find.byKey(const ValueKey<String>('pack-tile-guandi')), findsOneWidget);
      await tapKey(tester, 'pack-tile-guandi');
      expect(find.text('记一签'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('lesson-preview')), findsNothing);

      // 越界签号提示
      await tester.ensureVisible(find.byKey(const ValueKey<String>('number-input')));
      await tester.enterText(find.byKey(const ValueKey<String>('number-input')), '101');
      await tester.pumpAndSettle();
      expect(find.text('签号需在 1–100 之间'), findsOneWidget);

      // 步进器从空值起步 → 1，再直接输入 42
      await tapKey(tester, 'number-plus');
      expect(
        (tester.widget<TextField>(find.byKey(const ValueKey<String>('number-input'))))
            .controller!
            .text,
        '1',
      );
      await tester.enterText(find.byKey(const ValueKey<String>('number-input')), '42');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('lesson-preview')), findsOneWidget);
      expect(find.text('第四十二签 · 董永卖身'), findsWidgets);

      await tapKey(tester, 'save-record');
      expect(store.records.length, 1);
      final LessonRecord saved = store.records.single;
      expect(saved.packId, 'guandi');
      expect(saved.lessonId, 42);
      expect(find.text('第四十二签 · 董永卖身'), findsOneWidget);
    });

    testWidgets('查阅切到关帝灵签：无卦象卡，签号直查 1–100', (WidgetTester tester) async {
      await pumpApp(tester, store: InMemoryRecordStore());
      await tapNav(tester, '查阅');
      expect(find.byKey(const ValueKey<String>('lookup-pack-guandi')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pattern-match')), findsNothing);

      await tapKey(tester, 'lookup-pack-guandi');
      expect(find.text('全部签 · 100 签'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pattern-match')), findsNothing);
      expect(find.byType(CoinPatternInput), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey<String>('lesson-id-lookup')),
        '101',
      );
      await tester.pumpAndSettle();
      expect(find.text('请输入 1–100 的签号'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('lesson-id-lookup')),
        '42',
      );
      await tester.pumpAndSettle();
      final Finder match = find.byKey(const ValueKey<String>('direct-match'));
      expect(match, findsOneWidget);
      expect(
        find.descendant(of: match, matching: find.text('第四十二签 · 董永卖身')),
        findsOneWidget,
      );

      // 搜索仍按当前课种进行
      await tester.ensureVisible(find.byKey(const ValueKey<String>('lesson-search')));
      await tester.enterText(find.byKey(const ValueKey<String>('lesson-search')), '查无此签');
      await tester.pumpAndSettle();
      expect(find.text('搜索结果 · 0 签'), findsOneWidget);
      expect(find.text('没有找到匹配的签'), findsOneWidget);
    });

    testWidgets('「我的」关闭文殊卦后，记录筛选、查阅与录入都不再出现', (WidgetTester tester) async {
      final FakePackSettings settings = FakePackSettings();
      await pumpApp(tester, store: InMemoryRecordStore(), packSettings: settings);

      await tapNav(tester, '我的');
      await tapKey(tester, 'pack-toggle-wenshu');
      expect(settings.enabled, <String>{'guanyin', 'guandi'});
      expect(settings.saveCalls, 1);

      await tapNav(tester, '记录');
      expect(find.byKey(const ValueKey<String>('pack-filter-guanyin')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pack-filter-guandi')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pack-filter-wenshu')), findsNothing);

      await tapNav(tester, '查阅');
      expect(find.byKey(const ValueKey<String>('lookup-pack-guandi')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('lookup-pack-wenshu')), findsNothing);

      await tapNav(tester, '记录');
      await tapKey(tester, 'add-record');
      expect(find.byKey(const ValueKey<String>('pack-tile-guandi')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pack-tile-wenshu')), findsNothing);
    });

    testWidgets('至少保留一个内容包，关闭最后一个被拒绝', (WidgetTester tester) async {
      final FakePackSettings settings =
          FakePackSettings(<String>{'guanyin'});
      await pumpApp(tester, store: InMemoryRecordStore(), packSettings: settings);

      await tapNav(tester, '我的');
      await tapKey(tester, 'pack-toggle-guanyin');
      expect(settings.saveCalls, 0);
      expect(settings.enabled, <String>{'guanyin'});
      expect(find.text('至少保留一个内容包'), findsOneWidget);

      // 单课种时列表页不显示筛选胶囊
      await tapNav(tester, '记录');
      expect(find.byKey(const ValueKey<String>('pack-filter-guanyin')), findsNothing);
    });

    testWidgets('关帝记录与观音记录共存：按课种筛选且详情归属正确', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, lessonId: 20, question: '观音所问'),
        sampleRecord(
          id: 2,
          packId: 'guandi',
          lessonId: 42,
          question: '关帝所问',
          divinedAt: DateTime(2026, 12, 14),
        ),
      ]);
      await pumpApp(tester, store: store);

      expect(find.text('观音所问'), findsOneWidget);
      expect(find.text('关帝所问'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('record-2')), findsOneWidget);

      await tapKey(tester, 'pack-filter-guandi');
      expect(find.byKey(const ValueKey<String>('record-2')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('record-1')), findsNothing);

      await tapKey(tester, 'record-2');
      expect(find.text('关帝灵签 · 第四十二签'), findsOneWidget);
      // 编辑页默认沿用原课种
      await tapKey(tester, 'edit-record');
      expect(find.text('编辑记录'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('number-input')), findsOneWidget);
      expect(
        (tester.widget<TextField>(find.byKey(const ValueKey<String>('number-input'))))
            .controller!
            .text,
        '42',
      );
    });

    testWidgets('文殊卦双骰起卦：36 卦、六字双骰匹配并保存', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore();
      await pumpApp(tester, store: store);

      await tapKey(tester, 'add-record');
      await tapKey(tester, 'pack-tile-wenshu');
      expect(find.text('记一卦'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('die-father-0')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('die-mother-5')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('lesson-preview')), findsNothing);

      // 只选佛父骰 → 提示继续选佛母骰
      await tapKey(tester, 'die-father-0');
      expect(find.byKey(const ValueKey<String>('lesson-preview')), findsNothing);
      expect(find.textContaining('还需为佛母骰选一个字'), findsOneWidget);

      // 佛父 ཨ(下) + 佛母 ར(东) → 下东 · 璀璨杲日
      await tapKey(tester, 'die-mother-1');
      expect(find.byKey(const ValueKey<String>('lesson-preview')), findsOneWidget);
      expect(find.text('下东 · 璀璨杲日'), findsWidgets);

      await tapKey(tester, 'save-record');
      expect(store.records.length, 1);
      final LessonRecord saved = store.records.single;
      expect(saved.packId, 'wenshu');
      expect(saved.lessonId, 2);
      expect(find.text('下东 · 璀璨杲日'), findsOneWidget);
    });

    testWidgets('查阅切到文殊卦：双骰反查与 36 卦列表', (WidgetTester tester) async {
      await pumpApp(tester, store: InMemoryRecordStore());
      await tapNav(tester, '查阅');
      await tapKey(tester, 'lookup-pack-wenshu');
      expect(find.text('全部卦 · 36 卦'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('lesson-id-lookup')), findsNothing);
      expect(find.byType(CoinPatternInput), findsNothing);

      // 全文已导入：搜索正文关键词可命中，详情展示完整分区
      await tester.enterText(find.byKey(const ValueKey<String>('lesson-search')), '无畏布施');
      await tester.pumpAndSettle();
      expect(find.text('搜索结果 · 1 卦'), findsOneWidget);
      await tapKey(tester, 'lesson-row-1');
      expect(find.text('总判'), findsOneWidget);
      expect(find.text('分项占断'), findsOneWidget);
      expect(find.text('化解与修法'), findsOneWidget);
      expect(find.text('结语'), findsOneWidget);
      expect(find.textContaining('此卦为无畏布施卦'), findsOneWidget);
      expect(find.textContaining('家庭和生命：无有违缘障碍'), findsOneWidget);
      expect(find.textContaining('待导入'), findsNothing);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey<String>('lesson-search')), '');
      await tester.pumpAndSettle();

      // 佛父 དྷིཿ(上) + 佛母 དྷིཿ(上) → 上上 · 胜幢高悬
      await tapKey(tester, 'lookup-die-father-5');
      await tapKey(tester, 'lookup-die-mother-5');
      final Finder match = find.byKey(const ValueKey<String>('dice-match'));
      expect(match, findsOneWidget);
      expect(
        find.descendant(of: match, matching: find.text('上上 · 胜幢高悬')),
        findsOneWidget,
      );

      // 再次点按可取消选择
      await tapKey(tester, 'lookup-die-mother-5');
      expect(find.byKey(const ValueKey<String>('dice-match')), findsNothing);
    });
  });

  group('观音灵课三底本', () {
    testWidgets('默认使用弘化社版，可在「我的」看到并打开版本选择', (
      WidgetTester tester,
    ) async {
      final FakeEditionSettings editions = FakeEditionSettings();
      await pumpApp(
        tester,
        store: InMemoryRecordStore(),
        editionSettings: editions,
      );
      await tapNav(tester, '我的');
      expect(find.byKey(const ValueKey<String>('edition-entry-guanyin')),
          findsOneWidget);
      expect(find.text('当前：弘化社版'), findsOneWidget);

      await tapKey(tester, 'edition-entry-guanyin');
      expect(find.text('选择课本版本'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('edition-option-guanyin-lingyan')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('edition-option-guanyin-huazang')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('edition-option-guanyin-honghuashe')),
        findsOneWidget,
      );

      // 直接取消：不改设置
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(editions.saveCalls, 0);
      expect(editions.editionId, kGuanyinHonghuasheEditionId);

      // 默认底本下查阅第 11 课是弘化社版的「百达卦」，第 17 课偈语用「祇」
      await tapNav(tester, '查阅');
      await tester.enterText(
        find.byKey(const ValueKey<String>('lesson-id-lookup')),
        '11',
      );
      await tester.pumpAndSettle();
      final Finder match = find.byKey(const ValueKey<String>('direct-match'));
      expect(match, findsOneWidget);
      expect(
        find.descendant(of: match, matching: find.textContaining('百达卦')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('lesson-id-lookup')),
        '17',
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('direct-match')),
          matching: find.textContaining('官事只可和'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('切换到华藏版后持久化并刷新查阅与详情底本说明', (
      WidgetTester tester,
    ) async {
      final FakeEditionSettings editions = FakeEditionSettings();
      await pumpApp(
        tester,
        store: InMemoryRecordStore(),
        editionSettings: editions,
      );
      await tapNav(tester, '我的');
      await tapKey(tester, 'edition-entry-guanyin');
      await tapKey(tester, 'edition-option-guanyin-huazang');

      expect(editions.saveCalls, 1);
      expect(editions.editionId, kGuanyinHuazangEditionId);
      expect(find.text('当前：华藏净宗学会版'), findsOneWidget);

      await tapNav(tester, '查阅');
      await tester.enterText(
        find.byKey(const ValueKey<String>('lesson-id-lookup')),
        '11',
      );
      await tester.pumpAndSettle();
      final Finder match = find.byKey(const ValueKey<String>('direct-match'));
      expect(match, findsOneWidget);
      expect(
        find.descendant(of: match, matching: find.textContaining('百达卦')),
        findsOneWidget,
      );

      await tapKey(tester, 'direct-match');
      expect(find.text('底本：华藏净宗学会《观世音菩萨感应灵课》'), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();

      // 切回灵岩山版：设置保存并恢复灵岩文本
      await tapNav(tester, '我的');
      await tapKey(tester, 'edition-entry-guanyin');
      await tapKey(tester, 'edition-option-guanyin-lingyan');
      expect(editions.editionId, kGuanyinLingyanEditionId);
      expect(find.text('当前：灵岩山寺流通版'), findsOneWidget);

      await tapNav(tester, '查阅');
      expect(
        find.descendant(of: match, matching: find.textContaining('百逢卦')),
        findsOneWidget,
      );
    });

    testWidgets('切换底本不影响已有记录，记录按当前底本展示课文', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, lessonId: 11, question: '测版本切换'),
      ]);
      final FakeEditionSettings editions = FakeEditionSettings();
      await pumpApp(
        tester,
        store: store,
        editionSettings: editions,
      );
      expect(find.textContaining('百达卦'), findsOneWidget);

      await tapNav(tester, '我的');
      await tapKey(tester, 'edition-entry-guanyin');
      await tapKey(tester, 'edition-option-guanyin-lingyan');
      await tapNav(tester, '记录');
      expect(store.records.length, 1);
      expect(store.records.single.packId, kGuanyinPackId);
      expect(store.records.single.lessonId, 11);
      expect(find.textContaining('百逢卦'), findsOneWidget);
      expect(find.textContaining('百达卦'), findsNothing);

      await tapKey(tester, 'record-1');
      expect(find.text('百逢卦'), findsWidgets);
      expect(find.textContaining('此卦上和下睦。自然喜庆无忧。'), findsOneWidget);
    });

    testWidgets('启动时读取已保存的华藏版设置', (WidgetTester tester) async {
      final FakeEditionSettings editions =
          FakeEditionSettings(kGuanyinHuazangEditionId);
      await pumpApp(
        tester,
        store: InMemoryRecordStore(),
        editionSettings: editions,
      );
      await tapNav(tester, '我的');
      expect(find.text('当前：华藏净宗学会版'), findsOneWidget);
    });

    testWidgets('保存底本选择失败时保持原版本并提示', (WidgetTester tester) async {
      final FakeEditionSettings editions = FakeEditionSettings();
      editions.failSave = true;
      await pumpApp(
        tester,
        store: InMemoryRecordStore(),
        editionSettings: editions,
      );
      await tapNav(tester, '我的');
      await tapKey(tester, 'edition-entry-guanyin');
      await tapKey(tester, 'edition-option-guanyin-huazang');
      expect(find.text(kSettingsSaveFailedText), findsOneWidget);
      expect(find.text('当前：弘化社版'), findsOneWidget);
      expect(editions.editionId, kGuanyinHonghuasheEditionId);
    });

    testWidgets('覆盖恢复换掉 app_setting 后立即套用备份里的底本选择', (
      WidgetTester tester,
    ) async {
      final FakeEditionSettings editions = FakeEditionSettings();
      await pumpApp(
        tester,
        store: InMemoryRecordStore(),
        editionSettings: editions,
      );
      await tapNav(tester, '我的');
      expect(find.text('当前：弘化社版'), findsOneWidget);

      // 模拟覆盖恢复：备份里保存的是华藏版，恢复后触发整库刷新
      editions.editionId = kGuanyinHuazangEditionId;
      bumpDataRevision();
      await tester.pumpAndSettle();
      expect(find.text('当前：华藏净宗学会版'), findsOneWidget);

      await tapNav(tester, '查阅');
      await tester.enterText(
        find.byKey(const ValueKey<String>('lesson-id-lookup')),
        '11',
      );
      await tester.pumpAndSettle();
      final Finder match = find.byKey(const ValueKey<String>('direct-match'));
      expect(
        find.descendant(of: match, matching: find.textContaining('百达卦')),
        findsOneWidget,
      );
    });
  });

  group('记录分享', () {
    testWidgets('详情页分享入口打开面板，复制文字可勾选事件、标签和备注', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(
          id: 1,
          lessonId: 20,
          question: '最近的工作变动能否顺利？',
          verification: VerificationStatus.fulfilled,
          note: '有一点焦虑，等下周再看。',
          eventId: 1,
          tags: const <RecordTag>[
            RecordTag(id: 1, name: '工作'),
            RecordTag(id: 2, name: '焦虑'),
          ],
        ),
      ]);
      final InMemoryTagSource tags = InMemoryTagSource(
        const <RecordTag>[
          RecordTag(id: 1, name: '工作'),
          RecordTag(id: 2, name: '焦虑'),
        ],
      );
      final InMemoryEventSource events =
          InMemoryEventSource.withEvents(store, <RecordEvent>[
        RecordEvent(id: 1, name: '换工作', createdAt: DateTime(2026, 12, 1)),
      ]);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map<dynamic, dynamic>)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await pumpApp(
        tester,
        store: store,
        tagSource: tags,
        eventSource: events,
      );
      await tapKey(tester, 'record-1');
      expect(find.byTooltip('分享记录'), findsOneWidget);

      await tapKey(tester, 'record-share');
      expect(find.text('分享这条记录'), findsOneWidget);
      expect(find.text('分享为图片'), findsOneWidget);
      expect(find.text('保存图片到相册'), findsOneWidget);
      expect(find.text('分享为纯文本'), findsOneWidget);
      expect(find.text('复制文字'), findsOneWidget);
      for (final String key in <String>[
        'record-share-show-verse',
        'record-share-show-event',
        'record-share-show-tags',
        'record-share-show-note',
      ]) {
        expect(find.byKey(ValueKey<String>(key)), findsOneWidget);
      }
      expect(
        tester
            .widget<FilterChip>(
              find.byKey(const ValueKey<String>('record-share-show-verse')),
            )
            .selected,
        isTrue,
      );

      await tapKey(tester, 'record-share-copy');
      expect(copied, contains('所问事项：最近的工作变动能否顺利？'));
      expect(copied, contains('课目：第二十课 · 得禄卦'));
      expect(copied, contains('偈语：\n高明居禄位'));
      expect(copied, contains('释卦词：'));
      expect(copied, contains('应验：应验'));
      expect(copied, contains('事件：换工作'));
      expect(copied, contains('标签：工作、焦虑'));
      expect(copied, contains('备注：有一点焦虑，等下周再看。'));
      expect(find.text('已复制灵课记录'), findsOneWidget);

      // 关掉四项后复制：经文、事件、标签和备注都不再出现
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tapKey(tester, 'record-share');
      for (final String key in <String>[
        'record-share-show-verse',
        'record-share-show-event',
        'record-share-show-tags',
        'record-share-show-note',
      ]) {
        await tapKey(tester, key);
      }
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('record-share-copy')),
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'record-share-copy');
      expect(copied, isNot(contains('偈语：')));
      expect(copied, isNot(contains('高明居禄位')));
      expect(copied, isNot(contains('释卦词')));
      expect(copied, isNot(contains('事件：')));
      expect(copied, isNot(contains('标签：')));
      expect(copied, isNot(contains('备注：')));
      expect(copied, contains('所问事项：最近的工作变动能否顺利？'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('没有事件、标签和备注时分享面板对应选项置灰，经文仍可选', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, question: '空白元数据'),
      ]);
      await pumpApp(tester, store: store);
      await tapKey(tester, 'record-1');
      await tapKey(tester, 'record-share');

      for (final String key in <String>[
        'record-share-show-event',
        'record-share-show-tags',
        'record-share-show-note',
      ]) {
        final FilterChip chip =
            tester.widget<FilterChip>(find.byKey(ValueKey<String>(key)));
        expect(chip.onSelected, isNull);
        expect(chip.selected, isFalse);
      }
      final FilterChip verse =
          tester.widget<FilterChip>(
            find.byKey(const ValueKey<String>('record-share-show-verse')),
          );
      expect(verse.onSelected, isNotNull);
      expect(verse.selected, isTrue);
    });

    testWidgets('多选分享面板统计所选条数，可切换顺序和包含内容', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(
          id: 1,
          question: '甲',
          eventId: 1,
          tags: const <RecordTag>[RecordTag(id: 1, name: '工作')],
        ),
        sampleRecord(
          id: 2,
          question: '乙',
          divinedAt: DateTime(2026, 12, 14),
        ),
      ]);
      final InMemoryTagSource tags =
          InMemoryTagSource(const <RecordTag>[RecordTag(id: 1, name: '工作')]);
      final InMemoryEventSource events =
          InMemoryEventSource.withEvents(store, <RecordEvent>[
        RecordEvent(id: 1, name: '换工作', createdAt: DateTime(2026, 12, 1)),
      ]);
      await pumpApp(
        tester,
        store: store,
        tagSource: tags,
        eventSource: events,
      );

      await tester.longPress(find.byKey(const ValueKey<String>('record-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('record-2')));
      await tester.pumpAndSettle();
      await tapKey(tester, 'batch-share');

      expect(find.text('分享所选记录'), findsOneWidget);
      expect(find.text('共 2 条'), findsOneWidget);
      // 列表头部的排序按钮此时也显示「时间倒序」，这里只确认面板里两组选项都在
      expect(find.text('时间正序'), findsOneWidget);
      expect(find.text('时间倒序'), findsWidgets);
      expect(find.byKey(const ValueKey<String>('record-selection-csv')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('record-selection-text')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('record-selection-copy')),
          findsOneWidget);
      expect(find.text('分享为图片'), findsOneWidget);
      expect(find.text('保存图片到相册'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('record-selection-share-image')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('record-selection-save-image')),
        findsOneWidget,
      );

      // 事件和标签默认带上，可以取消
      final Finder eventChip =
          find.byKey(const ValueKey<String>('record-selection-show-event'));
      final Finder tagChip =
          find.byKey(const ValueKey<String>('record-selection-show-tags'));
      expect(tester.widget<FilterChip>(eventChip).selected, isTrue);
      expect(tester.widget<FilterChip>(tagChip).selected, isTrue);
      await tapKey(tester, 'record-selection-show-event');
      await tapKey(tester, 'record-selection-show-tags');
      expect(tester.widget<FilterChip>(eventChip).selected, isFalse);
      expect(tester.widget<FilterChip>(tagChip).selected, isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  group('列表排序与年月筛选', () {
    testWidgets('排序菜单可切换名称/时间正序/时间倒序并记住选择', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, lessonId: 1, question: '甲', divinedAt: DateTime(2026, 12, 1)),
        sampleRecord(id: 2, lessonId: 2, question: '乙', divinedAt: DateTime(2026, 12, 3)),
        sampleRecord(id: 3, lessonId: 3, question: '丙', divinedAt: DateTime(2026, 12, 2)),
      ]);
      final FakeDisplaySettings display = FakeDisplaySettings();
      await pumpApp(tester, store: store, displaySettings: display);

      List<String> order() => tester
          .widgetList<RecordCard>(find.byType(RecordCard))
          .map((RecordCard card) => card.record.question)
          .toList();

      // 默认时间倒序：12-03、12-02、12-01
      expect(order(), <String>['乙', '丙', '甲']);
      expect(find.text('时间倒序'), findsOneWidget);

      await tapKey(tester, 'record-sort-menu');
      await tester.tap(find.byKey(const ValueKey<String>('sort-option-time_asc')));
      await tester.pumpAndSettle();
      expect(order(), <String>['甲', '丙', '乙']);
      expect(display.sort, RecordListSort.timeAscending);
      expect(find.text('时间正序'), findsOneWidget);

      await tapKey(tester, 'record-sort-menu');
      await tester.tap(find.byKey(const ValueKey<String>('sort-option-name')));
      await tester.pumpAndSettle();
      // 从革卦（第 2 课）< 升进卦（第 1 课）< 曲直卦（第 3 课）
      expect(order(), <String>['乙', '甲', '丙']);
      expect(display.sort, RecordListSort.name);
      expect(find.text('名称排序'), findsOneWidget);
    });

    testWidgets('启动时读取保存的排序，保存失败时回退并提示', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, lessonId: 1, question: '甲', divinedAt: DateTime(2026, 12, 1)),
        sampleRecord(id: 2, lessonId: 2, question: '乙', divinedAt: DateTime(2026, 12, 3)),
      ]);
      final FakeDisplaySettings display =
          FakeDisplaySettings(sort: RecordListSort.name);
      await pumpApp(tester, store: store, displaySettings: display);
      List<String> order() => tester
          .widgetList<RecordCard>(find.byType(RecordCard))
          .map((RecordCard card) => card.record.question)
          .toList();
      expect(order(), <String>['乙', '甲']);

      display.failSave = true;
      await tapKey(tester, 'record-sort-menu');
      await tester.tap(find.byKey(const ValueKey<String>('sort-option-time_asc')));
      await tester.pumpAndSettle();
      expect(find.text(kSettingsSaveFailedText), findsOneWidget);
      expect(order(), <String>['乙', '甲']);
      expect(find.text('名称排序'), findsOneWidget);
    });

    testWidgets('按年月筛选、与搜索叠加、清空筛选恢复全部', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, question: '十月的事', divinedAt: DateTime(2026, 10, 1)),
        sampleRecord(id: 2, question: '十二月的事', divinedAt: DateTime(2026, 12, 1)),
        sampleRecord(id: 3, question: '去年十二月', divinedAt: DateTime(2025, 12, 1)),
      ]);
      await pumpApp(tester, store: store);
      expect(find.byKey(const ValueKey<String>('record-1')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('record-3')), findsOneWidget);

      await tapKey(tester, 'month-filter');
      expect(find.text('2026 年 12 月'), findsOneWidget);
      expect(find.text('2025 年 12 月'), findsOneWidget);
      // 菜单宽度按内容自适应，不再沿用旧的固定宽度（220 内容 + 32 内边距）
      final Finder monthItem = find.ancestor(
        of: find.text('2026 年 12 月'),
        matching: find.byType(PopupMenuItem<String>),
      );
      expect(tester.getSize(monthItem).width, lessThan(252));
      await tester.tap(find.text('2026 年 12 月'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('record-2')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('record-1')), findsNothing);
      expect(find.byKey(const ValueKey<String>('record-3')), findsNothing);
      expect(find.text('2026-12'), findsOneWidget);
      expect(find.text('共 1 条 · 待验证 1'), findsOneWidget);

      // 月份和搜索叠加：搜不中时显示「没有找到匹配的记录」并保留清空筛选入口
      await tester.enterText(
        find.byKey(const ValueKey<String>('record-search')),
        '十月',
      );
      await tester.pumpAndSettle();
      expect(find.text('没有找到匹配的记录'), findsOneWidget);

      await tapKey(tester, 'clear-filters');
      // 清空筛选只清月份/事件/标签，搜索词还在
      expect(find.byKey(const ValueKey<String>('record-1')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('record-3')), findsNothing);
      expect(find.text('全部月份'), findsOneWidget);
      expect(find.text('共 1 条 · 待验证 1'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('record-search')),
        '',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('record-3')), findsOneWidget);
      expect(find.text('共 3 条 · 待验证 3'), findsOneWidget);
    });

    testWidgets('列表问题显示行数：默认 2 行，设置里可改成全部并立即生效', (
      WidgetTester tester,
    ) async {
      const String longQuestion =
          '这是一段很长很长的所问事项，需要在列表卡片里按设置截断显示，详情页才完整展示全部内容。';
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, question: longQuestion),
      ]);
      final FakeDisplaySettings display =
          FakeDisplaySettings(questionMaxLines: 2);
      await pumpApp(tester, store: store, displaySettings: display);

      Text questionText() => tester.widget<Text>(find.text(longQuestion));
      expect(tester.widget<RecordCard>(find.byType(RecordCard)).questionMaxLines, 2);
      expect(questionText().maxLines, 2);

      await tapNav(tester, '我的');
      expect(find.byKey(const ValueKey<String>('appearance-settings-entry')),
          findsOneWidget);
      expect(find.text('跟随系统 · 字号固定 · 问题 2 行'), findsOneWidget);
      await tapKey(tester, 'appearance-settings-entry');
      expect(find.text('外观与显示'), findsOneWidget);

      await tapKey(tester, 'question-lines-0');
      expect(display.questionMaxLines, 0);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('跟随系统 · 字号固定 · 问题全部显示'), findsOneWidget);

      await tapNav(tester, '记录');
      expect(tester.widget<RecordCard>(find.byType(RecordCard)).questionMaxLines, 0);
      expect(questionText().maxLines, isNull);
    });
  });

  group('外观与显示', () {
    testWidgets('切换主题立即生效并保存，保存失败回退并提示', (
      WidgetTester tester,
    ) async {
      final FakeDisplaySettings display = FakeDisplaySettings();
      await pumpApp(
        tester,
        store: InMemoryRecordStore(),
        displaySettings: display,
      );
      await tapNav(tester, '我的');
      await tapKey(tester, 'appearance-settings-entry');

      MaterialApp app() => tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app().themeMode, ThemeMode.system);

      await tester.tap(find.text('暗黑'));
      await tester.pumpAndSettle();
      expect(app().themeMode, ThemeMode.dark);
      expect(display.themeMode, ThemeMode.dark);

      display.failSave = true;
      await tester.tap(find.text('明亮'));
      await tester.pumpAndSettle();
      expect(find.text(kSettingsSaveFailedText), findsOneWidget);
      expect(app().themeMode, ThemeMode.dark);
      expect(display.themeMode, ThemeMode.dark);
    });

    testWidgets('跟随系统字体大小默认关闭，打开后写入设置', (
      WidgetTester tester,
    ) async {
      final FakeDisplaySettings display = FakeDisplaySettings();
      await pumpApp(
        tester,
        store: InMemoryRecordStore(),
        displaySettings: display,
      );
      await tapNav(tester, '我的');
      await tapKey(tester, 'appearance-settings-entry');
      expect(kFollowSystemTextScale.value, isFalse);

      await tapKey(tester, 'follow-system-text-scale');
      expect(display.followSystemTextScale, isTrue);
      expect(kFollowSystemTextScale.value, isTrue);
      final SwitchListTile tile = tester.widget<SwitchListTile>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('follow-system-text-scale')),
          matching: find.byType(SwitchListTile),
        ),
      );
      expect(tile.value, isTrue);
    });
  });

  group('记录导出面板与详情选中', () {
    testWidgets('详情页正文包在 SelectionArea 中，问题与备注都可选中', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, question: '甲问题', note: '甲备注'),
      ]);
      await pumpApp(tester, store: store);
      await tapKey(tester, 'record-1');

      final Finder area = find.byType(SelectionArea);
      expect(area, findsOneWidget);
      expect(
        find.descendant(of: area, matching: find.text('甲问题')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: area, matching: find.text('甲备注')),
        findsOneWidget,
      );
    });

    testWidgets('右上角导出面板：可选内容和顺序，复制到剪贴板写入文字版', (
      WidgetTester tester,
    ) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(
          id: 1,
          question: '甲问题',
          note: '甲备注',
          tags: const <RecordTag>[RecordTag(id: 1, name: '工作')],
        ),
      ]);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await pumpApp(tester, store: store);
      await tapKey(tester, 'record-actions-menu');
      await tester.tap(find.text('导出记录'));
      await tester.pumpAndSettle();

      expect(find.text('共 1 条'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('record-export-csv')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('record-export-text')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('record-export-copy')), findsOneWidget);
      // 整页导出默认带上备注（有备注时）
      final FilterChip noteChip = tester.widget<FilterChip>(
        find.byKey(const ValueKey<String>('record-export-show-note')),
      );
      expect(noteChip.selected, isTrue);

      await tapKey(tester, 'record-export-copy');
      expect(copied, isNotNull);
      expect(copied, contains('所问事项：甲问题'));
      expect(copied, contains('备注：甲备注'));
      expect(copied, contains('标签：工作'));
      expect(find.text('已复制 1 条记录'), findsOneWidget);
    });

    testWidgets('导入面板提供选择 CSV 与下载模板入口', (
      WidgetTester tester,
    ) async {
      await pumpApp(tester, store: InMemoryRecordStore());
      await tapKey(tester, 'record-actions-menu');
      await tester.tap(find.text('导入记录'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('import-pick-csv')), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('import-download-template')),
        findsOneWidget,
      );
      expect(find.text('下载填写模板'), findsOneWidget);
    });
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
