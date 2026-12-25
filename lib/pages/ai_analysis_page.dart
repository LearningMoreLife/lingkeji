import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/ai_client.dart';
import '../ai/ai_config.dart';
import '../ai/ai_error.dart';
import '../ai/ai_prompt.dart';
import '../ai/ai_response_parser.dart';
import '../ai/ai_settings.dart';
import '../data/ai_analysis_store.dart';
import '../models/divination_pack.dart';
import '../models/lesson.dart';
import '../models/lesson_record.dart';
import '../models/pack_labels.dart';
import '../utils/date_time_format.dart';
import '../widgets/ai_card.dart';
import '../widgets/app_card.dart';
import 'ai_settings_page.dart';

/// 「查看全文」页里点「重新解读」时带回给上一层，由记录详情重新走确认面板。
enum AiAnalysisPageResult { regenerate }

/// AI 解读页：负责一次流式生成、展示三段正文、复制、重新解读与错误提示。
///
/// 两种进入方式：
/// - [autoStart] 为 true：进入后立刻开始生成；
/// - 传 [initialAnalysis] 且 [autoStart] 为 false：只读查看已保存的解读，点「重新解读」返回上一层。
class AiAnalysisPage extends StatefulWidget {
  const AiAnalysisPage({
    super.key,
    required this.record,
    required this.pack,
    required this.lesson,
    required this.config,
    required this.sendText,
    required this.client,
    required this.store,
    this.aiSettings,
    this.initialAnalysis,
    this.autoStart = true,
    this.clock,
  });

  final LessonRecord record;
  final DivinationPack pack;
  final Lesson lesson;
  final AiConfig config;
  final String sendText;
  final AiClientApi client;
  final AiAnalysisStore store;
  final AiSettingsSource? aiSettings;
  final AiAnalysis? initialAnalysis;
  final bool autoStart;
  final DateTime Function()? clock;

  @override
  State<AiAnalysisPage> createState() => _AiAnalysisPageState();
}

enum _Phase { running, done, error }

class _AiAnalysisPageState extends State<AiAnalysisPage> {
  late AiConfig _config = widget.config;
  late String _modelName = widget.config.model.trim();
  _Phase _phase = _Phase.running;
  String _text = '';
  AiException? _error;
  AiChatSession? _session;
  StreamSubscription<String>? _sub;
  int _runToken = 0;
  int? _generatedAtMs;
  bool _saveFailed = false;

  bool get _isReadOnly => !widget.autoStart;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    final AiAnalysis? initial = widget.initialAnalysis;
    if (_isReadOnly && initial != null) {
      _phase = _Phase.done;
      _text = initial.content;
      _modelName = initial.model.trim().isEmpty
          ? widget.config.model.trim()
          : initial.model.trim();
      _generatedAtMs = initial.createdAt.millisecondsSinceEpoch;
      return;
    }
    if (!widget.autoStart) {
      _phase = _Phase.done;
      return;
    }
    // 首帧渲染完再发起请求：加载态先出现，也避免在 initState 里同步 setState。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  @override
  void dispose() {
    _runToken++;
    _sub?.cancel();
    _session?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final int token = ++_runToken;
    final StreamSubscription<String>? previousSub = _sub;
    _sub = null;
    _session?.cancel();
    _session = null;
    // 不 await：旧订阅的取消不影响新请求，旧回调靠 token 拦截。
    previousSub?.cancel();
    if (!mounted || token != _runToken) return;
    setState(() {
      _phase = _Phase.running;
      _error = null;
      _text = '';
      _saveFailed = false;
      _generatedAtMs = null;
      _modelName = _config.model.trim();
    });

    final AiChatSession session;
    try {
      session = widget.client.streamChat(_config, <AiChatMessage>[
        AiChatMessage('system', buildAiSystemPrompt(widget.pack)),
        AiChatMessage('user', widget.sendText),
      ]);
    } catch (error) {
      _showError(AiException.fromError(error));
      return;
    }
    _session = session;
    _sub = session.deltas.listen((String delta) {
      if (!mounted || token != _runToken) return;
      setState(() => _text += delta);
    });

    try {
      final String full = await session.done;
      if (!mounted || token != _runToken) return;
      _text = full;
      await _finishWithContent(full, token);
    } on AiException catch (error) {
      if (!mounted || token != _runToken) return;
      if (error.kind == AiErrorKind.cancelled) {
        final String partial = _text.trim();
        if (partial.isNotEmpty) {
          // 用户中途停止：保留已生成的部分并落库
          await _finishWithContent(partial, token);
        } else if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        } else {
          _showError(error);
        }
        return;
      }
      _showError(error);
    } catch (error) {
      if (!mounted || token != _runToken) return;
      _showError(AiException.fromError(error));
    }
  }

  Future<void> _finishWithContent(String content, int token) async {
    final bool saved = await _persist(content);
    if (!mounted || token != _runToken) return;
    setState(() {
      _phase = _Phase.done;
      _error = null;
      _saveFailed = !saved;
    });
    if (!saved && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('解读已生成，但没能保存到本机，离开后会丢失')),
      );
    }
  }

  /// 每条记录只保留最新一份：主键覆盖写。返回是否落库成功。
  Future<bool> _persist(String content) async {
    final int? recordId = widget.record.id;
    if (recordId == null || content.trim().isEmpty) return true;
    final DateTime now = _now();
    _generatedAtMs = now.millisecondsSinceEpoch;
    try {
      await widget.store.save(
        AiAnalysis(
          recordId: recordId,
          content: content.trim(),
          model: _config.model.trim(),
          providerHost: _config.host,
          promptVersion: kAiPromptVersion,
          createdAt: now,
        ),
      );
      return true;
    } catch (e) {
      debugPrint('保存 AI 解读失败：$e');
      return false;
    }
  }

  void _showError(AiException error) {
    if (!mounted) return;
    setState(() {
      _phase = _Phase.error;
      _error = error;
    });
    // 诊断日志只记错误类别与状态码，不打印响应体或发送内容
    final String status = error.statusCode == null
        ? ''
        : ' HTTP ${error.statusCode}';
    debugPrint('AI 解读失败：${error.kind.name}$status');
  }

  void _stop() {
    if (_phase != _Phase.running) return;
    _session?.cancel();
  }

  /// 生成途中按返回：取消请求，已生成的部分照样保留并保存，然后退回详情页。
  Future<void> _handleInterceptBack() async {
    if (_phase != _Phase.running) return;
    final String partial = _text.trim();
    final int recordId = widget.record.id ?? 0;
    _runToken++; // 让还在路上的回调失效
    final AiChatSession? session = _session;
    final StreamSubscription<String>? sub = _sub;
    _session = null;
    _sub = null;
    session?.cancel();
    // 不 await：取消订阅不影响已生成内容的保存，旧回调靠 token 拦截。
    sub?.cancel();
    if (recordId != 0 && partial.isNotEmpty) {
      try {
        await widget.store.save(
          AiAnalysis(
            recordId: recordId,
            content: partial,
            model: _config.model.trim(),
            providerHost: _config.host,
            promptVersion: kAiPromptVersion,
            createdAt: _now(),
          ),
        );
      } catch (e) {
        debugPrint('保存已生成的 AI 解读失败：$e');
      }
    }
    if (!mounted) return;
    setState(() => _phase = _Phase.done);
    Navigator.of(context).pop();
  }

  Future<void> _copy() async {
    final String plain = _text
        .replaceAll(RegExp(r'^#{1,4}\s*', multiLine: true), '')
        .trim();
    if (plain.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: plain));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制解读全文')),
    );
  }

  Future<void> _regenerate() async {
    if (_isReadOnly) {
      Navigator.of(context).pop(AiAnalysisPageResult.regenerate);
      return;
    }
    await _start();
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
    try {
      final AiConfig loaded =
          await (widget.aiSettings ?? const AppAiSettings()).loadConfig();
      if (!mounted) return;
      if (loaded.isComplete) setState(() => _config = loaded);
    } catch (e) {
      debugPrint('重新读取 AI 配置失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool running = _phase == _Phase.running;
    final List<AiSection> sections = parseAiResponse(_text);
    return PopScope<Object?>(
      canPop: !running,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        _handleInterceptBack();
      },
      child: Scaffold(
        key: const ValueKey<String>('ai-analysis-page'),
        appBar: AppBar(title: const Text('AI 解读')),
        body: SelectionArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _contextCard(context),
                const SizedBox(height: 10),
                if (_phase == _Phase.error && _error != null)
                  _errorCard(context, _error!)
                else
                  AiCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        AiCardHeader(
                          title: 'AI 解读',
                          modelLabel: _modelName,
                        ),
                        const SizedBox(height: 12),
                        if (running && _text.isEmpty)
                          _waitingLine(context)
                        else if (sections.isEmpty)
                          Text(
                            '（暂无内容）',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          )
                        else
                          ..._buildSections(
                            context,
                            sections,
                            showCursor: running,
                          ),
                        if (!running && _text.trim().isNotEmpty) ...<Widget>[
                          const SizedBox(height: 14),
                          _metaLine(context, theme, colors),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                Text(
                  '以上内容由 AI 模型根据原书课文生成，仅供参考，不代表本应用立场；'
                  '请勿作为医疗、法律、投资等决策依据。',
                  key: const ValueKey<String>('ai-disclaimer'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.6,
                    fontSize: 11.5,
                  ),
                ),
                const SizedBox(height: 14),
                if (running)
                  OutlinedButton.icon(
                    key: const ValueKey<String>('ai-stop-button'),
                    onPressed: _stop,
                    icon: const Icon(Icons.stop_circle_outlined, size: 18),
                    label: const Text('停止生成'),
                  )
                else if (_phase == _Phase.error && _error != null) ...<Widget>[
                  FilledButton.icon(
                    key: const ValueKey<String>('ai-retry-button'),
                    onPressed: _start,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('重试'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const ValueKey<String>(
                      'ai-open-settings-from-error',
                    ),
                    onPressed: _openSettings,
                    icon: const Icon(Icons.settings_outlined, size: 18),
                    label: const Text('打开 AI 模型设置'),
                  ),
                ] else ...<Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey<String>('ai-copy-button'),
                          onPressed: _text.trim().isEmpty ? null : _copy,
                          icon: const Icon(Icons.copy_all_outlined, size: 17),
                          label: const Text('复制解读'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          key: const ValueKey<String>(
                            'ai-regenerate-button',
                          ),
                          onPressed: _regenerate,
                          icon: const Icon(Icons.refresh, size: 17),
                          label: const Text('重新解读'),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _contextCard(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String question = widget.record.question.trim();
    final String namePart = widget.lesson.name.trim().isEmpty
        ? ''
        : ' · ${widget.lesson.name.trim()}';
    return LingkeCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '${widget.pack.displayName} · ${lessonRefLabel(widget.pack, widget.lesson)}$namePart · ${widget.lesson.grade}',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            question.isEmpty ? '所问：未填写' : '所问：$question',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _waitingLine(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool thinking =
        _config.sendsThinkingParameter && _config.thinkingEnabled;
    return Row(
      children: <Widget>[
        SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2, color: colors.primary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            thinking ? '模型正在思考，开启思考可能需要一分钟左右…' : '正在连接模型并等待回复…',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _metaLine(BuildContext context, ThemeData theme, ColorScheme colors) {
    final DateTime? generatedAt = _generatedAtMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(_generatedAtMs!);
    final String timePart = generatedAt == null
        ? ''
        : '${formatRecordTime(generatedAt)} 生成 · ';
    final int chars = _text.replaceAll(RegExp(r'\s+'), '').length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '$timePart约 $chars 字 · ${_modelName.isEmpty ? '已配置模型' : _modelName}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontSize: 11.5,
          ),
        ),
        if (_saveFailed) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            '这次解读没能保存到本机，离开后不会保留。',
            style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
          ),
        ],
      ],
    );
  }

  Widget _errorCard(BuildContext context, AiException error) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Container(
      key: const ValueKey<String>('ai-error-card'),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: colors.errorContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(kLingkeCardRadius),
        border: Border.all(color: colors.error.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.error_outline, size: 18, color: colors.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '解读失败：${error.title}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            error.userMessage,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onErrorContainer,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildSections(
    BuildContext context,
    List<AiSection> sections, {
    required bool showCursor,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final TextStyle? bodyStyle = theme.textTheme.bodyMedium?.copyWith(
      height: 1.8,
    );
    final List<Widget> children = <Widget>[];

    for (int s = 0; s < sections.length; s++) {
      final AiSection section = sections[s];
      final bool isLastSection = s == sections.length - 1;
      if (s > 0) children.add(const SizedBox(height: 16));
      if (section.title.isNotEmpty) {
        children.add(
          Row(
            children: <Widget>[
              Container(
                width: 3,
                height: 13,
                decoration: BoxDecoration(
                  color: colors.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  section.title,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                    color: colors.primary,
                  ),
                ),
              ),
            ],
          ),
        );
        if (section.blocks.isNotEmpty) children.add(const SizedBox(height: 8));
      }
      if (section.blocks.isEmpty &&
          showCursor &&
          isLastSection &&
          _text.isNotEmpty) {
        children.add(
          Text(
            '▍',
            style: bodyStyle?.copyWith(color: colors.primary),
          ),
        );
        continue;
      }

      int number = 0;
      for (int b = 0; b < section.blocks.length; b++) {
        final AiBlock block = section.blocks[b];
        final bool isVeryLast = isLastSection && b == section.blocks.length - 1;
        final String text =
            showCursor && isVeryLast ? '${block.text}▍' : block.text;
        switch (block.kind) {
          case AiBlockKind.paragraph:
            children.add(
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(text, style: bodyStyle),
              ),
            );
          case AiBlockKind.bullet:
            children.add(
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 9),
                      child: Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(text, style: bodyStyle)),
                  ],
                ),
              ),
            );
          case AiBlockKind.numbered:
            number++;
            children.add(
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      width: 18,
                      height: 18,
                      margin: const EdgeInsets.only(top: 3),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '$number',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: colors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(text, style: bodyStyle)),
                  ],
                ),
              ),
            );
        }
      }
    }
    return children;
  }
}