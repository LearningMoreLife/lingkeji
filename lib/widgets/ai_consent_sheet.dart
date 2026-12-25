import 'package:flutter/material.dart';

import '../ai/ai_config.dart';
import '../ai/ai_prompt.dart';
import '../app_theme.dart';
import '../models/divination_pack.dart';
import '../models/lesson.dart';
import '../models/lesson_record.dart';

/// 用户在发送前确认面板里的选择；[sendText] 就是面板里预览的那段文本，所见即所发。
class AiConsentResult {
  const AiConsentResult({
    required this.includeQuestion,
    required this.includeNote,
    required this.grantConsent,
    required this.sendText,
  });

  final bool includeQuestion;
  final bool includeNote;
  final bool grantConsent;
  final String sendText;
}

Future<AiConsentResult?> showAiConsentSheet(
  BuildContext context, {
  required AiConfig config,
  required DivinationPack pack,
  required Lesson lesson,
  required LessonRecord record,
  required String editionLabel,
  required bool hostConsented,
}) {
  return showModalBottomSheet<AiConsentResult>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (BuildContext _) => _AiConsentSheet(
      config: config,
      pack: pack,
      lesson: lesson,
      record: record,
      editionLabel: editionLabel,
      hostConsented: hostConsented,
    ),
  );
}

class _AiConsentSheet extends StatefulWidget {
  const _AiConsentSheet({
    required this.config,
    required this.pack,
    required this.lesson,
    required this.record,
    required this.editionLabel,
    required this.hostConsented,
  });

  final AiConfig config;
  final DivinationPack pack;
  final Lesson lesson;
  final LessonRecord record;
  final String editionLabel;
  final bool hostConsented;

  @override
  State<_AiConsentSheet> createState() => _AiConsentSheetState();
}

class _AiConsentSheetState extends State<_AiConsentSheet> {
  bool _includeQuestion = true;
  bool _includeNote = false;
  bool _expanded = false;
  bool _agreed = false;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool hasQuestion = widget.record.question.trim().isNotEmpty;
    final bool hasNote = widget.record.note.trim().isNotEmpty;
    final bool effectiveQuestion = _includeQuestion && hasQuestion;
    final bool effectiveNote = _includeNote && hasNote;
    final bool needsConsent = !widget.hostConsented;
    final bool canStart = !needsConsent || _agreed;
    final String preview = buildAiSendText(
      pack: widget.pack,
      lesson: widget.lesson,
      divinedAt: widget.record.divinedAt,
      editionLabel: widget.editionLabel,
      question: widget.record.question,
      note: widget.record.note,
      includeQuestion: effectiveQuestion,
      includeNote: effectiveNote,
    );
    final TextStyle? secondary = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      height: 1.55,
    );

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '发送给 AI 前确认',
                key: const ValueKey<String>('ai-consent-sheet'),
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                '这一次会发送到 ${widget.config.host}，只在这一刻联网；点「开始解读」才会发出。',
                style: secondary,
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        decoration: BoxDecoration(
                          color: LingkeSurface.block(colors),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          preview,
                          key: const ValueKey<String>('ai-consent-preview'),
                          maxLines: _expanded ? null : 7,
                          overflow: _expanded
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            height: 1.65,
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          key: const ValueKey<String>('ai-consent-toggle-expand'),
                          onPressed: () =>
                              setState(() => _expanded = !_expanded),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            minimumSize: const Size(0, 32),
                          ),
                          child: Text(
                            _expanded
                                ? '收起'
                                : '展开全部（约 ${preview.length} 字）',
                          ),
                        ),
                      ),
                      SwitchListTile(
                        key: const ValueKey<String>(
                          'ai-consent-question-switch',
                        ),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: effectiveQuestion,
                        onChanged: hasQuestion
                            ? (bool value) =>
                                setState(() => _includeQuestion = value)
                            : null,
                        title: const Text('包含所问事项'),
                        subtitle: Text(
                          hasQuestion ? '你填写的问题会一起发给模型' : '这条记录没有填写所问事项',
                          style: secondary,
                        ),
                      ),
                      SwitchListTile(
                        key: const ValueKey<String>('ai-consent-note-switch'),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: effectiveNote,
                        onChanged: hasNote
                            ? (bool value) =>
                                setState(() => _includeNote = value)
                            : null,
                        title: const Text('包含个人备注'),
                        subtitle: Text(
                          hasNote ? '备注会一起发给模型，默认不勾选' : '这条记录没有备注',
                          style: secondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '不会发送：标签、事件归属、应验状态、其它记录。',
                        key: const ValueKey<String>('ai-consent-excluded'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (needsConsent)
                        InkWell(
                          key: const ValueKey<String>('ai-consent-agree-row'),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setState(() => _agreed = !_agreed),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Checkbox(
                                key: const ValueKey<String>('ai-consent-agree'),
                                value: _agreed,
                                onChanged: (bool? value) =>
                                    setState(() => _agreed = value ?? false),
                              ),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Text(
                                    '我已知晓以上内容将发送给 ${widget.config.host}，'
                                    '由该服务商按其自身条款处理；换接口地址后需要重新确认。',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      height: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        Row(
                          children: <Widget>[
                            Icon(
                              Icons.verified_user_outlined,
                              size: 16,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '你之前已确认过发送到 ${widget.config.host}',
                                style: secondary,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey<String>('ai-consent-cancel'),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      key: const ValueKey<String>('ai-consent-start'),
                      onPressed: canStart
                          ? () => Navigator.of(context).pop(
                              AiConsentResult(
                                includeQuestion: effectiveQuestion,
                                includeNote: effectiveNote,
                                grantConsent: needsConsent,
                                sendText: preview,
                              ),
                            )
                          : null,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                      ),
                      child: const Text('开始解读'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}