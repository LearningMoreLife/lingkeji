import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guanyin_lingke/app.dart';
import 'package:guanyin_lingke/data/lesson_repository.dart';
import 'package:guanyin_lingke/models/coin_pattern.dart';
import 'package:guanyin_lingke/models/lesson_record.dart';
import 'package:guanyin_lingke/models/verification_status.dart';
import 'package:guanyin_lingke/widgets/coin_pattern_input.dart';
import 'package:guanyin_lingke/widgets/verification_selector.dart';

import 'support/fakes.dart';

void main() {
  late LessonRepository repository;

  setUpAll(() {
    repository = LessonRepository.fromJsonString(
      File('assets/data/guanyin_lingke.json').readAsStringSync(),
    );
  });

  Future<void> pumpApp(
    WidgetTester tester, {
    required InMemoryRecordStore store,
    FakeBackupFileIo? fileIo,
    DateTime Function()? clock,
  }) async {
    tester.view.physicalSize = const Size(420, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      LingkeApp(
        repository: repository,
        store: store,
        fileIo: fileIo ?? FakeBackupFileIo(),
        clock: clock,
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
    int lessonId = 20,
    String question = '所问事项',
    DateTime? divinedAt,
    VerificationStatus verification = VerificationStatus.pending,
    String note = '',
  }) {
    final DateTime time = divinedAt ?? DateTime(2026, 12, 15, 15, 30);
    return LessonRecord(
      id: id,
      lessonId: lessonId,
      question: question,
      divinedAt: time,
      verification: verification,
      note: note,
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

      await tapNav(tester, '灵课查阅');
      expect(find.text('全部灵课 · 32 课'), findsOneWidget);
      await tapKey(tester, 'original-notes');
      expect(find.text('原书说明'), findsOneWidget);
      expect(find.text('观音感应灵课石印流通序'), findsOneWidget);
    });

    testWidgets('五钱卦象反查：未输入/部分输入/全部幕面严格区分', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore();
      await pumpApp(tester, store: store);
      await tapNav(tester, '灵课查阅');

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
      await tapNav(tester, '灵课查阅');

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
      expect(find.text('新增记录'), findsOneWidget);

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
  });

  group('记录详情与应验状态', () {
    testWidgets('快捷修改应验状态立即保存；失败回退原状态', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, verification: VerificationStatus.pending),
      ]);
      await pumpApp(tester, store: store);

      await tapKey(tester, 'record-1');
      expect(find.text('记录详情'), findsOneWidget);
      expect(find.textContaining('高明居禄位，笼禽得放生。'), findsOneWidget);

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

  group('记录搜索与备份恢复', () {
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

    testWidgets('导出备份，再校验预览并覆盖恢复', (WidgetTester tester) async {
      final DateTime fixedNow = DateTime(2026, 12, 15, 15, 30, 0);
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(
          id: 1,
          lessonId: 20,
          question: '原问题',
          verification: VerificationStatus.fulfilled,
          note: '原备注',
        ),
      ]);
      final FakeBackupFileIo fileIo = FakeBackupFileIo();
      await pumpApp(
        tester,
        store: store,
        fileIo: fileIo,
        clock: () => fixedNow,
      );

      // 打开备份面板并导出
      await tapKey(tester, 'records-menu');
      await tester.tap(find.text('备份与恢复'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'backup-export');
      expect(fileIo.saveCalls, 1);
      expect(fileIo.savedName, 'guanyin-backup-20261215_153000.json');
      final Map<String, dynamic> exported =
          jsonDecode(fileIo.savedContent!) as Map<String, dynamic>;
      expect(exported['kind'], 'guanyinLingke.backup');
      expect(exported['formatVersion'], 1);
      expect(exported['edition'], 'guanyin_lingke_32');
      final List<dynamic> exportedRecords = exported['records'] as List<dynamic>;
      expect(exportedRecords.length, 1);
      expect((exportedRecords.first as Map<String, dynamic>)['verification'], 0);
      expect(find.textContaining('已导出 1 条记录'), findsOneWidget);

      // 换一份不同的本机数据，验证恢复确实覆盖并还原应验状态
      await store.replaceAll(<LessonRecord>[sampleRecord(id: 99, lessonId: 1)]);
      fileIo.pickText = fileIo.savedContent;
      await tapKey(tester, 'backup-restore');
      expect(find.text('恢复备份'), findsOneWidget);
      expect(find.text('1 条'), findsNWidgets(2));
      expect(find.textContaining('恢复会替换当前全部记录'), findsOneWidget);

      await tapKey(tester, 'restore-confirm');
      expect(store.records.length, 1);
      final LessonRecord restored = store.records.single;
      expect(restored.id, 1);
      expect(restored.lessonId, 20);
      expect(restored.question, '原问题');
      expect(restored.note, '原备注');
      expect(restored.verification, VerificationStatus.fulfilled);
      expect(find.text('原问题'), findsOneWidget);
    });

    testWidgets('损坏备份与其它应用备份被拒绝，本机数据不变', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, question: '不可丢失'),
      ]);
      final FakeBackupFileIo fileIo = FakeBackupFileIo();
      await pumpApp(tester, store: store, fileIo: fileIo);

      await tapKey(tester, 'records-menu');
      await tester.tap(find.text('备份与恢复'));
      await tester.pumpAndSettle();

      fileIo.pickText = '{broken';
      await tapKey(tester, 'backup-restore');
      expect(find.textContaining('备份文件损坏'), findsOneWidget);
      expect(store.records.single.question, '不可丢失');

      fileIo.pickText = jsonEncode(<String, Object?>{
        'kind': 'zhancha.counter.backup',
        'formatVersion': 1,
      });
      await tapKey(tester, 'backup-restore');
      expect(find.textContaining('这不是观音灵课的备份文件'), findsOneWidget);
      expect(store.records.single.question, '不可丢失');
    });

    testWidgets('取消文件选择不修改数据；空备份覆盖非空库有明确提醒', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1, question: '原有记录'),
      ]);
      final FakeBackupFileIo fileIo = FakeBackupFileIo();
      await pumpApp(tester, store: store, fileIo: fileIo);

      await tapKey(tester, 'records-menu');
      await tester.tap(find.text('备份与恢复'));
      await tester.pumpAndSettle();

      // 取消选择
      fileIo.pickText = null;
      await tapKey(tester, 'backup-restore');
      expect(find.textContaining('已取消选择备份文件'), findsOneWidget);
      expect(store.records.length, 1);

      // 空备份覆盖非空数据库：必须明确提醒
      fileIo.pickText = jsonEncode(<String, Object?>{
        'kind': 'guanyinLingke.backup',
        'formatVersion': 1,
        'edition': 'guanyin_lingke_32',
        'exportedAt': '2026-12-15T15:30:00+08:00',
        'records': <Object?>[],
      });
      await tapKey(tester, 'backup-restore');
      expect(find.textContaining('这份备份没有任何记录'), findsOneWidget);
      expect(find.textContaining('清空当前全部 1 条记录'), findsOneWidget);

      // 取消恢复：数据不变
      await tapKey(tester, 'restore-cancel');
      expect(find.textContaining('已取消恢复'), findsOneWidget);
      expect(store.records.length, 1);

      // 再次确认覆盖：清空
      await tapKey(tester, 'backup-restore');
      await tapKey(tester, 'restore-confirm');
      expect(store.records, isEmpty);
      expect(find.text('还没有记录'), findsOneWidget);
    });

    testWidgets('不支持的备份版本被拒绝', (WidgetTester tester) async {
      final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[
        sampleRecord(id: 1),
      ]);
      final FakeBackupFileIo fileIo = FakeBackupFileIo();
      await pumpApp(tester, store: store, fileIo: fileIo);

      await tapKey(tester, 'records-menu');
      await tester.tap(find.text('备份与恢复'));
      await tester.pumpAndSettle();

      fileIo.pickText = jsonEncode(<String, Object?>{
        'kind': 'guanyinLingke.backup',
        'formatVersion': 2,
        'edition': 'guanyin_lingke_32',
        'exportedAt': '2026-12-15T15:30:00+08:00',
        'records': <Object?>[],
      });
      await tapKey(tester, 'backup-restore');
      expect(find.textContaining('不支持的备份版本'), findsOneWidget);
      expect(store.records.length, 1);
    });
  });
}
