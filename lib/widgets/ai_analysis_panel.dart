import 'package:flutter/material.dart';

import '../ai/ai_client.dart';
import '../ai/ai_config.dart';
import '../ai/ai_response_parser.dart';
import '../ai/ai_settings.dart';
import '../data/ai_analysis_store.dart';
import '../models/divination_pack.dart';
import '../models/lesson.dart';
import '../models/lesson_record.dart';
import '../pages/ai_analysis_page.dart';
import '../pages/ai_settings_page.dart';
import '../utils/date_time_format.dart';
import 'ai_card.dart';
import 'ai_consent_sheet.dart';

/// 记录详情页里的 AI 解读区块，插在原书课文之后、「是否应验」之前。
///
/// 三种状态：
/// - 未配置：只显示引导卡，不发任何网络请求；
/// - 已配置、无解读：一个主按钮「请 AI 解读」，点了先走发送前确认；
/// - 已有解读：显示摘要与入口，可查看全文或重新解读（每条记录只保留最新一份）。
class AiAnalysisPanel extends StatefulWidget {
  const AiAnalysisPanel({
    super.key,
    required this.record,
    required this.pack,
    required this.lesson,
    this.editionLabel = '',
    this.aiSettings,
    this.analysisStore,
    this.client,
    this.clock,
  });

  final LessonRecord record;
  final DivinationPack pack;
  final Lesson lesson;
  final String editionLabel;
  final AiSettingsSource? aiSettings;
  final AiAnalysisStore? analysisStore;
  final AiClientApi? client;
  final DateTime Function()? clock;

  @override
  State<AiAnalysisPanel> createState() => _AiAnalysisPanelState();
}

class _AiAnalysisPanelState extends State<AiAnalysisPanel> {
  final AiClientApi _defaultClient = AiClient();

  AiConfig _config = const AiConfig();
  AiAnalysis? _analysis;
  bool _loading = true;

  AiSettingsSource get _aiSettings => widget.aiSettings ?? const AppAiSettings();

  AiAnalysisStore get _analysisStore =>
      widget.analysisStore ?? AiAnalysisDb.instance;

  AiClientApi get _client => widget.client ?? _defaultClient;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant AiAnalysisPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool recordChanged =
        oldWidget.record.id != widget.record.id ||
        oldWidget.record.question != widget.record.question ||
        oldWidget.record.note != widget.record.note ||
        oldWidget.record.divinedAt != widget.record.divinedAt;
    final bool lessonChanged =
        oldWidget.lesson.id != widget.lesson.id ||
        oldWidget.pack.id != widget.pack.id;
    if (recordChanged || lessonChanged) {
      _reload();
    }
  }

  Future<void> _reload() async {
    AiConfig? config;
    AiAnalysis? analysis;
    try {
      config = await _aiSettings.loadConfig();
    } catch (e) {
      // 读库失败时按「未配置」展示：只显示引导卡，不会发请求
      debugPrint('读取 AI 配置失败：$e');
    }
    final int? recordId = widget.record.id;
    if (recordId != null) {
      try {
        analysis = await _analysisStore.queryByRecord(recordId);
      } catch (e) {
        debugPrint('读取 AI 解读失败：$e');
      }
    }
    if (!mounted) return;
    setState(() {
      _config = config ?? const AiConfig();
      _analysis = analysis;
      _loading = false;
    });
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AiSettingsPage(
          aiSettings: widget.aiSettings,
          client: widget.client,
        ),
      ),
    );
    if (!mounted) return;
    await _reload();
  }

  /// 「请 AI 解读」与「重新解读」都走这里：先确认发送内容，再进解读页。
  Future<void> _askAi() async {
    if (!_config.isComplete) return;
    bool hostConsented = false;
    try {
      final Set<String> hosts = await _aiSettings.loadConsentHosts();
      hostConsented = hosts.contains(_config.host);
    } catch (e) {
      debugPrint('读取 AI 发送确认记录失败：$e');
    }
    if (!mounted) return;
    final AiConsentResult? result = await showAiConsentSheet(
      context,
      config: _config,
      pack: widget.pack,
      lesson: widget.lesson,
      editionLabel: widget.editionLabel,
      record: widget.record,
      hostConsented: hostConsented,
    );
    if (result == null || !mounted) return;
    if (result.grantConsent) {
      try {
        await _aiSettings.addConsentHost(_config.host);
      } catch (e) {
        debugPrint('记录 AI 发送确认失败：$e');
      }
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _analysisPage(sendText: result.sendText),
      ),
    );
    if (!mounted) return;
    // 不论成功、取消还是中途返回，都重读一次：部分生成的结果也会被保存
    await _reload();
  }

  Future<void> _viewAnalysis() async {
    final AiAnalysis? analysis = _analysis;
    if (analysis == null) return;
    final AiAnalysisPageResult? result =
        await Navigator.of(context).push<AiAnalysisPageResult>(
      MaterialPageRoute<AiAnalysisPageResult>(
        builder: (_) => _analysisPage(
          sendText: '',
          initialAnalysis: analysis,
          autoStart: false,
        ),
      ),
    );
    if (!mounted) return;
    if (result == AiAnalysisPageResult.regenerate) {
      await _askAi();
      return;
    }
    await _reload();
  }

  Widget _analysisPage({
    required String sendText,
    AiAnalysis? initialAnalysis,
    bool autoStart = true,
  }) {
    return AiAnalysisPage(
      record: widget.record,
      pack: widget.pack,
      lesson: widget.lesson,
      config: _config,
      sendText: sendText,
      client: _client,
      store: _analysisStore,
      aiSettings: widget.aiSettings,
      initialAnalysis: initialAnalysis,
      autoStart: autoStart,
      clock: widget.clock,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();
    if (!_config.isComplete) return _buildUnconfigured(context);
    final AiAnalysis? analysis = _analysis;
    if (analysis != null) return _buildAnalyzed(context, analysis);
    return _buildReady(context);
  }

  Widget _buildUnconfigured(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return AiCard(
      key: const ValueKey<String>('ai-config-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.auto_awesome, size: 17, color: colors.primary),
              const SizedBox(width: 6),
              Text(
                'AI 解读',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 8),
              const AiPill('未配置模型'),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '配置你自己的 AI 模型（如 DeepSeek）后，可以结合所问事项解读这一课的原文。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            key: const ValueKey<String>('ai-open-settings-button'),
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined, size: 17),
            label: const Text('去配置 AI 模型'),
          ),
          const SizedBox(height: 6),
          Text(
            '未配置时不会联网，也不会发送任何内容',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontSize: 11.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReady(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String question = widget.record.question.trim();
    return AiCard(
      key: const ValueKey<String>('ai-ready-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AiCardHeader(title: 'AI 解读', modelLabel: _config.model.trim()),
          const SizedBox(height: 8),
          Text(
            question.isEmpty
                ? '请 AI 模型解读这一课的原文含义。'
                : '结合你问的「$question」，请 AI 模型解读这一课的原文。',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            key: const ValueKey<String>('ai-ask-button'),
            onPressed: _askAi,
            icon: const Icon(Icons.auto_awesome, size: 17),
            label: const Text('请 AI 解读'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '点击后先确认要发送的内容 · 由 ${_config.host} 提供 · 结果仅供参考',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontSize: 11.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnalyzed(BuildContext context, AiAnalysis analysis) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String preview = _previewOf(analysis.content);
    return AiCard(
      key: const ValueKey<String>('ai-analysis-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AiCardHeader(title: 'AI 解读', modelLabel: analysis.model),
          const SizedBox(height: 8),
          Text(
            preview,
            key: const ValueKey<String>('ai-analysis-summary'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.7),
          ),
          const SizedBox(height: 6),
          Text(
            '${formatRecordTime(analysis.createdAt)} 生成 · 仅供参考',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.tonal(
                  key: const ValueKey<String>('ai-view-full-button'),
                  onPressed: _viewAnalysis,
                  child: const Text('查看全文'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey<String>('ai-regenerate-button'),
                  onPressed: _askAi,
                  child: const Text('重新解读'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 摘要优先取第一段正文（「卦意直解」的内容）；没有正文时退回第一行原文。
  static String _previewOf(String content) {
    final List<AiSection> sections = parseAiResponse(content);
    for (final AiSection section in sections) {
      for (final AiBlock block in section.blocks) {
        if (block.kind == AiBlockKind.paragraph &&
            block.text.trim().isNotEmpty) {
          return block.text.trim();
        }
      }
    }
    for (final AiSection section in sections) {
      if (section.blocks.isNotEmpty) return section.blocks.first.text;
    }
    return content.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}