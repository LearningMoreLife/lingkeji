import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/ai/ai_client.dart';
import 'package:lingkeji/ai/ai_config.dart';
import 'package:lingkeji/ai/ai_error.dart';
import 'package:lingkeji/app_theme.dart';
import 'package:lingkeji/data/ai_analysis_store.dart';
import 'package:lingkeji/data/pack_catalog.dart';
import 'package:lingkeji/models/lesson_record.dart';
import 'package:lingkeji/models/record_tag.dart';
import 'package:lingkeji/pages/ai_settings_page.dart';
import 'package:lingkeji/pages/record_detail_page.dart';
import 'package:lingkeji/pages/settings_page.dart';

import 'support/ai_fakes.dart';
import 'support/fakes.dart';

const AiConfig _configured = AiConfig(
  baseUrl: 'https://api.deepseek.com',
  apiKey: 'sk-test',
  model: 'deepseek-flash',
);

LessonRecord _record({List<RecordTag> tags = const <RecordTag>[]}) {
  final DateTime time = DateTime(2026, 12, 15, 15, 30);
  return LessonRecord(
    id: 1,
    lessonId: 20,
    question: '明年换工作顺不顺利？',
    divinedAt: time,
    note: '昨晚失眠写的备注',
    tags: tags,
    createdAt: time,
    updatedAt: time,
  );
}

String _fieldText(WidgetTester tester, String key) {
  return tester
      .widget<TextField>(find.byKey(ValueKey<String>(key)))
      .controller!
      .text;
}

/// 点一下并等界面稳定：用于没有持续动画（转圈）的界面。
Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pump();
}

/// 点一下但不等 settle：生成中有转圈动画，不能 pumpAndSettle。
Future<void> _tapNow(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

late PackCatalog catalog;

Future<void> _pumpDetail(
  WidgetTester tester, {
  required LessonRecord record,
  required FakeAiSettings aiSettings,
  required FakeAiAnalysisStore analysisStore,
  FakeAiClient? client,
  InMemoryRecordStore? store,
  InMemoryTagSource? tagSource,
}) async {
  tester.view.physicalSize = const Size(420, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final InMemoryRecordStore records = store ?? InMemoryRecordStore(<LessonRecord>[record]);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildLingkeTheme(Brightness.light),
      home: RecordDetailPage(
        record: record,
        catalog: catalog,
        store: records,
        tagSource: tagSource ?? InMemoryTagSource(),
        eventSource: InMemoryEventSource(records),
        aiSettings: aiSettings,
        aiAnalysisStore: analysisStore,
        aiClient: client ?? FakeAiClient(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 从详情页走完确认面板并进入解读页，返回假客户端里的那次会话。
Future<FakeAiSession> _startAnalysis(
  WidgetTester tester,
  FakeAiClient client, {
  bool needAgree = true,
}) async {
  await _tap(tester, find.byKey(const ValueKey<String>('ai-ask-button')));
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey<String>('ai-consent-sheet')), findsOneWidget);
  if (needAgree) {
    await _tap(tester, find.byKey(const ValueKey<String>('ai-consent-agree-row')));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(const ValueKey<String>('ai-consent-start')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
  await tester.pump();
  expect(find.byKey(const ValueKey<String>('ai-analysis-page')), findsOneWidget);
  final FakeAiSession? session = client.lastSession;
  expect(session, isNotNull, reason: '解读页应已发起流式请求');
  return session!;
}

void main() {
  setUpAll(() async {
    catalog = await PackCatalog.load(bundle: _FileAssetBundle());
  });

  testWidgets('未配置模型：详情页只显示引导卡不发请求；去配置保存后变成已配置', (
    WidgetTester tester,
  ) async {
    final LessonRecord record = _record();
    final FakeAiSettings aiSettings = FakeAiSettings();
    final FakeAiAnalysisStore analysisStore = FakeAiAnalysisStore();
    final FakeAiClient client = FakeAiClient();
    await _pumpDetail(
      tester,
      record: record,
      aiSettings: aiSettings,
      analysisStore: analysisStore,
      client: client,
    );

    expect(find.byKey(const ValueKey<String>('ai-config-card')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ai-ask-button')), findsNothing);
    expect(find.text('未配置时不会联网，也不会发送任何内容'), findsOneWidget);
    expect(client.chatConfigs, isEmpty);

    await _tap(tester, find.byKey(const ValueKey<String>('ai-open-settings-button')));
    await tester.pumpAndSettle();
    expect(find.text('AI 解读设置'), findsOneWidget);
    expect(_fieldText(tester, 'ai-base-url-field'), 'https://api.deepseek.com');
    expect(_fieldText(tester, 'ai-model-field'), 'deepseek-flash');
    expect(find.textContaining('灵课记不内置模型'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('ai-api-key-field')),
      'sk-abc',
    );
    await tester.pump();
    await _tap(tester, find.byKey(const ValueKey<String>('ai-save-button')));
    await tester.pumpAndSettle();

    expect(aiSettings.saveCalls, 1);
    expect(aiSettings.config.presetId, 'deepseek');
    expect(aiSettings.config.baseUrl, 'https://api.deepseek.com');
    expect(aiSettings.config.apiKey, 'sk-abc');
    expect(aiSettings.config.model, 'deepseek-flash');
    expect(find.byKey(const ValueKey<String>('ai-ready-card')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ai-ask-button')), findsOneWidget);
  });

  testWidgets('我的页有 AI 解读入口；设置页可测试连接、切换思考、保存并清空配置', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final LessonRecord record = _record();
    final InMemoryRecordStore store = InMemoryRecordStore(<LessonRecord>[record]);
    final FakeAiSettings aiSettings = FakeAiSettings(
      config: _configured.copyWith(thinkingEnabled: true),
    );
    final FakeAiClient client = FakeAiClient();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLingkeTheme(Brightness.light),
        home: SettingsPage(
          catalog: catalog,
          enabledPackIds: const <String>{'guanyin', 'wenshu', 'guandi'},
          onTogglePack: (String _, bool _) async => true,
          onSelectGuanyinEdition: (String _) async => true,
          store: store,
          tagSource: InMemoryTagSource(),
          eventSource: InMemoryEventSource(store),
          displaySettings: FakeDisplaySettings(),
          aiSettings: aiSettings,
          aiClient: client,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('ai-settings-entry')), findsOneWidget);
    expect(find.text('智能解读'), findsOneWidget);
    expect(find.text('DeepSeek · deepseek-flash'), findsOneWidget);
    expect(
      find.text('灵课记 · 本地记录工具 · 无账号 · 无随机抽签 · 仅主动解读时联网'),
      findsOneWidget,
    );

    await _tap(tester, find.byKey(const ValueKey<String>('ai-settings-entry')));
    await tester.pumpAndSettle();
    expect(find.text('AI 解读设置'), findsOneWidget);
    final Finder thinkingSwitch = find.byKey(
      const ValueKey<String>('ai-thinking-switch'),
    );
    expect(tester.widget<SwitchListTile>(thinkingSwitch).value, isTrue);

    await _tap(tester, find.byKey(const ValueKey<String>('ai-test-button')));
    await tester.pumpAndSettle();
    expect(client.testCalls, 1);
    expect(find.textContaining('连接成功 · 模型 deepseek-flash 已响应'), findsOneWidget);

    await _tap(tester, thinkingSwitch);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(thinkingSwitch).value, isFalse);
    await _tap(tester, find.byKey(const ValueKey<String>('ai-save-button')));
    await tester.pumpAndSettle();
    expect(aiSettings.saveCalls, 1);
    expect(aiSettings.config.thinkingEnabled, isFalse);
    expect(find.byKey(const ValueKey<String>('ai-settings-entry')), findsOneWidget);
    expect(find.text('DeepSeek · deepseek-flash'), findsOneWidget);

    // 再进设置页，清空配置
    await _tap(tester, find.byKey(const ValueKey<String>('ai-settings-entry')));
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const ValueKey<String>('ai-clear-button')));
    await tester.pumpAndSettle();
    expect(find.text('清空 AI 模型配置？'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('ai-clear-confirm')));
    await tester.pumpAndSettle();
    expect(aiSettings.clearCalls, 1);
    expect(aiSettings.consentHosts, isEmpty);
    expect(_fieldText(tester, 'ai-api-key-field'), '');
    expect(_fieldText(tester, 'ai-base-url-field'), 'https://api.deepseek.com');
    expect(find.text('已清空 AI 配置'), findsOneWidget);
  });

  testWidgets('设置页「获取模型」：拉 /models 列表选择后填进模型框；失败给行内提示', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final FakeAiSettings aiSettings = FakeAiSettings(
      config: const AiConfig(
        presetId: 'custom',
        baseUrl: 'https://api.moonshot.cn/v1',
        apiKey: '',
        model: '',
      ),
    );
    final FakeAiClient client = FakeAiClient();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLingkeTheme(Brightness.light),
        home: AiSettingsPage(aiSettings: aiSettings, client: client),
      ),
    );
    await tester.pumpAndSettle();

    // 没填 Key 时不发请求，行内提示
    await _tap(
      tester,
      find.byKey(const ValueKey<String>('ai-fetch-models-button')),
    );
    await tester.pumpAndSettle();
    expect(client.modelsCalls, 0);
    expect(find.byKey(const ValueKey<String>('ai-model-error')), findsOneWidget);
    expect(find.text('请先填写 API Key。'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('ai-api-key-field')),
      'sk-moon',
    );
    client.models = <String>['kimi-k2', 'moonshot-v1-8k'];
    await _tap(
      tester,
      find.byKey(const ValueKey<String>('ai-fetch-models-button')),
    );
    await tester.pumpAndSettle();
    expect(client.modelsCalls, 1);
    expect(client.lastModelsConfig!.apiKey, 'sk-moon');
    expect(client.lastModelsConfig!.baseUrl, 'https://api.moonshot.cn/v1');
    expect(find.text('选择模型'), findsOneWidget);
    expect(find.text('2 个'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('ai-model-option-kimi-k2')),
    );
    await tester.pumpAndSettle();
    expect(_fieldText(tester, 'ai-model-field'), 'kimi-k2');
    expect(find.text('选择模型'), findsNothing);

    // 列表接口报错：行内展示人话，不弹列表
    client.modelsError = AiException.fromStatus(401);
    await _tap(
      tester,
      find.byKey(const ValueKey<String>('ai-fetch-models-button')),
    );
    await tester.pumpAndSettle();
    expect(client.modelsCalls, 2);
    expect(find.text('选择模型'), findsNothing);
    expect(find.text('API Key 无效或已过期，请到设置里检查后重试。'), findsOneWidget);
  });

  testWidgets('已配置：发送前确认所见即所发、首次需勾选同意；流式生成落库并展示摘要', (
    WidgetTester tester,
  ) async {
    final LessonRecord record = _record(
      tags: <RecordTag>[const RecordTag(id: 3, name: '私密标签')],
    );
    final FakeAiSettings aiSettings = FakeAiSettings(config: _configured);
    final FakeAiAnalysisStore analysisStore = FakeAiAnalysisStore();
    final FakeAiClient client = FakeAiClient();
    await _pumpDetail(
      tester,
      record: record,
      aiSettings: aiSettings,
      analysisStore: analysisStore,
      client: client,
    );

    expect(find.byKey(const ValueKey<String>('ai-ready-card')), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey<String>('ai-ask-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('ai-consent-sheet')), findsOneWidget);

    final Finder previewFinder = find.byKey(
      const ValueKey<String>('ai-consent-preview'),
    );
    String preview = tester.widget<Text>(previewFinder).data!;
    expect(preview, contains('【课种】观音灵课（弘化社版）'));
    expect(preview, contains('【课号】第二十课 · 得禄卦 · 上上'));
    expect(preview, contains('【所问事项】明年换工作顺不顺利？'));
    expect(preview, contains('高明居禄位'));
    expect(preview, isNot(contains('【个人备注】')));
    expect(preview, isNot(contains('私密标签')));
    expect(preview, isNot(contains('待验证')));
    expect(
      find.text('不会发送：标签、事件归属、应验状态、其它记录。'),
      findsOneWidget,
    );
    // 首次必须勾选同意才能开始
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey<String>('ai-consent-start')),
          )
          .onPressed,
      isNull,
    );

    // 打开个人备注、关掉所问事项，预览随之更新
    await _tap(tester, find.byKey(const ValueKey<String>('ai-consent-note-switch')));
    await tester.pumpAndSettle();
    preview = tester.widget<Text>(previewFinder).data!;
    expect(preview, contains('【个人备注】昨晚失眠写的备注'));

    await _tap(
      tester,
      find.byKey(const ValueKey<String>('ai-consent-question-switch')),
    );
    await tester.pumpAndSettle();
    preview = tester.widget<Text>(previewFinder).data!;
    expect(preview, isNot(contains('【所问事项】')));
    expect(preview, isNot(contains('换工作顺不顺利')));

    await _tap(tester, find.byKey(const ValueKey<String>('ai-consent-agree-row')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey<String>('ai-consent-start')),
          )
          .onPressed,
      isNotNull,
    );

    await tester.tap(find.byKey(const ValueKey<String>('ai-consent-start')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('ai-analysis-page')), findsOneWidget);
    expect(aiSettings.consentHosts, contains('api.deepseek.com'));
    final FakeAiSession session = client.lastSession!;
    final List<AiChatMessage> messages = client.chatMessages.single;
    expect(messages.first.role, 'system');
    expect(messages.first.content, contains('## 卦意直解'));
    expect(messages.last.role, 'user');
    expect(messages.last.content, preview, reason: '确认面板预览即实际发送内容');
    expect(find.textContaining('正在连接模型并等待回复'), findsOneWidget);

    session.emit('## 卦意直解\n');
    await tester.pump();
    session.emit(
      '所求之事有望推进。\n\n## 关键提示\n- 宜稳中求进\n- 忌四处张扬\n\n'
      '## 行动建议\n1. 先整理好简历。\n2. 找前辈聊一聊。',
    );
    await tester.pump();
    expect(find.textContaining('所求之事有望推进'), findsOneWidget);
    expect(find.textContaining('宜稳中求进'), findsOneWidget);

    session.finish();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('ai-copy-button')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ai-disclaimer')), findsOneWidget);

    const String fullText =
        '## 卦意直解\n所求之事有望推进。\n\n## 关键提示\n- 宜稳中求进\n- 忌四处张扬\n\n'
        '## 行动建议\n1. 先整理好简历。\n2. 找前辈聊一聊。';
    final AiAnalysis? saved = analysisStore.byRecord[record.id];
    expect(saved, isNotNull);
    expect(saved!.content, fullText);
    expect(saved.model, 'deepseek-flash');
    expect(saved.providerHost, 'api.deepseek.com');
    expect(saved.promptVersion, 1);

    // 返回详情页：显示摘要与「查看全文 / 重新解读」
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('ai-analysis-card')), findsOneWidget);
    expect(find.text('所求之事有望推进。'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ai-view-full-button')), findsOneWidget);

    // 查看全文只读，不再发请求
    await _tap(tester, find.byKey(const ValueKey<String>('ai-view-full-button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('关键提示'), findsOneWidget);
    expect(client.chatMessages.length, 1);

    // 只读页点「重新解读」→ 回详情并弹出确认面板；已同意过的主机不再勾选
    await _tap(tester, find.byKey(const ValueKey<String>('ai-regenerate-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('ai-consent-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ai-consent-agree')), findsNothing);
    expect(find.text('你之前已确认过发送到 api.deepseek.com'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey<String>('ai-consent-start')),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byKey(const ValueKey<String>('ai-consent-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('ai-analysis-card')), findsOneWidget);
  });

  testWidgets('重新解读覆盖旧结果：每条记录只保留最新一份', (WidgetTester tester) async {
    final LessonRecord record = _record();
    final FakeAiSettings aiSettings = FakeAiSettings(config: _configured);
    aiSettings.consentHosts.add('api.deepseek.com');
    final FakeAiAnalysisStore analysisStore = FakeAiAnalysisStore();
    analysisStore.byRecord[record.id!] = AiAnalysis(
      recordId: record.id!,
      content: '## 卦意直解\n旧的解读内容。',
      model: 'deepseek-flash',
      providerHost: 'api.deepseek.com',
      createdAt: DateTime(2026, 12, 24, 8, 0),
    );
    final FakeAiClient client = FakeAiClient();
    await _pumpDetail(
      tester,
      record: record,
      aiSettings: aiSettings,
      analysisStore: analysisStore,
      client: client,
    );

    expect(find.byKey(const ValueKey<String>('ai-analysis-card')), findsOneWidget);
    expect(find.text('旧的解读内容。'), findsOneWidget);

    await _tap(tester, find.byKey(const ValueKey<String>('ai-regenerate-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('ai-consent-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ai-consent-agree-row')), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('ai-consent-start')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump();
    final FakeAiSession session = client.lastSession!;
    session.emit('## 卦意直解\n新的解读内容。');
    session.finish();
    await tester.pumpAndSettle();

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(analysisStore.byRecord.length, 1);
    expect(analysisStore.byRecord[record.id]!.content, '## 卦意直解\n新的解读内容。');
    expect(find.text('新的解读内容。'), findsOneWidget);
    expect(find.text('旧的解读内容。'), findsNothing);
  });

  testWidgets('解读失败显示错误卡且不覆盖旧解读；重试成功后保存', (WidgetTester tester) async {
    final LessonRecord record = _record();
    final FakeAiSettings aiSettings = FakeAiSettings(config: _configured);
    final FakeAiAnalysisStore analysisStore = FakeAiAnalysisStore();
    final FakeAiClient client = FakeAiClient();
    await _pumpDetail(
      tester,
      record: record,
      aiSettings: aiSettings,
      analysisStore: analysisStore,
      client: client,
    );

    final FakeAiSession first = await _startAnalysis(tester, client);
    first.fail(AiException.fromStatus(402));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('ai-error-card')), findsOneWidget);
    expect(find.text('解读失败：账户余额不足'), findsOneWidget);
    expect(find.text('模型服务商账户余额不足，请充值后重试。'), findsOneWidget);
    expect(analysisStore.byRecord, isEmpty);

    final FakeAiSession retry = FakeAiSession();
    client.nextSession = retry;
    await _tap(tester, find.byKey(const ValueKey<String>('ai-retry-button')));
    await tester.pump();
    await tester.pump();
    expect(client.lastSession, same(retry));
    retry.emit('## 卦意直解\n重试后的内容。');
    retry.finish();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('ai-error-card')), findsNothing);
    expect(analysisStore.byRecord[record.id]!.content, '## 卦意直解\n重试后的内容。');
  });

  testWidgets('生成中点停止：保留已生成部分并保存', (WidgetTester tester) async {
    final LessonRecord record = _record();
    final FakeAiSettings aiSettings = FakeAiSettings(config: _configured);
    aiSettings.consentHosts.add('api.deepseek.com');
    final FakeAiAnalysisStore analysisStore = FakeAiAnalysisStore();
    final FakeAiClient client = FakeAiClient();
    await _pumpDetail(
      tester,
      record: record,
      aiSettings: aiSettings,
      analysisStore: analysisStore,
      client: client,
    );

    final FakeAiSession session =
        await _startAnalysis(tester, client, needAgree: false);
    session.emit('## 卦意直解\n写到一半');
    await tester.pump();
    await _tapNow(tester, find.byKey(const ValueKey<String>('ai-stop-button')));
    await tester.pumpAndSettle();

    expect(session.cancelled, isTrue);
    expect(analysisStore.byRecord[record.id]!.content, '## 卦意直解\n写到一半');
    expect(find.byKey(const ValueKey<String>('ai-copy-button')), findsOneWidget);
    expect(find.textContaining('写到一半'), findsOneWidget);
  });

  testWidgets('生成中按返回：停止请求、保存已生成部分并回到详情页', (WidgetTester tester) async {
    final LessonRecord record = _record();
    final FakeAiSettings aiSettings = FakeAiSettings(config: _configured);
    aiSettings.consentHosts.add('api.deepseek.com');
    final FakeAiAnalysisStore analysisStore = FakeAiAnalysisStore();
    final FakeAiClient client = FakeAiClient();
    await _pumpDetail(
      tester,
      record: record,
      aiSettings: aiSettings,
      analysisStore: analysisStore,
      client: client,
    );

    final FakeAiSession session =
        await _startAnalysis(tester, client, needAgree: false);
    session.emit('## 卦意直解\n返回前写好的');
    await tester.pump();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(session.cancelled, isTrue);
    expect(analysisStore.byRecord[record.id]!.content, '## 卦意直解\n返回前写好的');
    expect(find.byKey(const ValueKey<String>('ai-analysis-card')), findsOneWidget);
    expect(find.textContaining('返回前写好的'), findsOneWidget);
  });

  testWidgets('保存失败时仍展示解读并提示未保存', (WidgetTester tester) async {
    final LessonRecord record = _record();
    final FakeAiSettings aiSettings = FakeAiSettings(config: _configured);
    aiSettings.consentHosts.add('api.deepseek.com');
    final FakeAiAnalysisStore analysisStore = FakeAiAnalysisStore()
      ..failSave = true;
    final FakeAiClient client = FakeAiClient();
    await _pumpDetail(
      tester,
      record: record,
      aiSettings: aiSettings,
      analysisStore: analysisStore,
      client: client,
    );

    final FakeAiSession session =
        await _startAnalysis(tester, client, needAgree: false);
    session.emit('## 卦意直解\n没存下来的内容。');
    session.finish();
    await tester.pumpAndSettle();

    expect(analysisStore.byRecord, isEmpty);
    expect(find.textContaining('没存下来的内容'), findsOneWidget);
    expect(find.textContaining('没能保存到本机'), findsWidgets);
  });
}

class _FileAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final Uint8List bytes = await File(key).readAsBytes();
    return ByteData.sublistView(bytes);
  }
}