import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/lesson_repository.dart';
import '../models/coin_pattern.dart';
import '../models/lesson.dart';
import '../widgets/app_card.dart';
import '../widgets/coin_pattern_input.dart';
import '../widgets/lesson_content.dart';
import '../widgets/lesson_preview_card.dart';
import 'lesson_detail_page.dart';
import 'original_notes_page.dart';

/// 灵课查阅：按课号顺序浏览、课号直查、五钱卦象反查、关键词搜索、原书说明。
/// 页面只读，查询行为不会自动产生个人记录。
class LessonLookupPage extends StatefulWidget {
  const LessonLookupPage({super.key, required this.repository});

  final LessonRepository repository;

  @override
  State<LessonLookupPage> createState() => _LessonLookupPageState();
}

class _LessonLookupPageState extends State<LessonLookupPage> {
  final TextEditingController _lessonIdCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();

  List<CoinState> _coins = kUnsetCoins;
  int? _patternLessonId;
  int? _directLessonId;
  String? _directError;
  String _keyword = '';

  @override
  void dispose() {
    _lessonIdCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onPatternChanged(List<CoinState> next) {
    final String? pattern = patternForStates(next);
    setState(() {
      _coins = next;
      _patternLessonId =
          pattern == null ? null : widget.repository.byPattern(pattern)?.id;
    });
  }

  void _onLessonIdChanged(String value) {
    final String text = value.trim();
    setState(() {
      if (text.isEmpty) {
        _directLessonId = null;
        _directError = null;
        return;
      }
      final int? id = int.tryParse(text);
      if (id == null || id < 1 || id > 32) {
        _directLessonId = null;
        _directError = '请输入 1–32 的课号';
      } else {
        _directLessonId = id;
        _directError = null;
      }
    });
  }

  void _openLesson(Lesson lesson) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LessonDetailPage(lesson: lesson),
      ),
    );
  }

  Widget _patternResult(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    if (_patternLessonId != null) {
      final Lesson lesson = widget.repository.byId(_patternLessonId!)!;
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: LessonPreviewCard(
          key: const ValueKey<String>('pattern-match'),
          lesson: lesson,
          onTap: () => _openLesson(lesson),
        ),
      );
    }
    final int unsetCount =
        _coins.where((CoinState s) => s == CoinState.unset).length;
    final String hint = unsetCount == 5
        ? '点选五个位置的字面或幕面，全部确定后自动匹配对应灵课。'
        : '还有 $unsetCount 个位置未输入，全部确定后显示匹配结果。';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        hint,
        key: const ValueKey<String>('pattern-hint'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.onSurfaceVariant,
          height: 1.5,
        ),
      ),
    );
  }

  Widget _directResult(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    if (_directError != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          _directError!,
          key: const ValueKey<String>('direct-error'),
          style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
        ),
      );
    }
    if (_directLessonId == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          '输入 1–32 的课号查看对应灵课。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      );
    }
    final Lesson lesson = widget.repository.byId(_directLessonId!)!;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: LessonPreviewCard(
        key: const ValueKey<String>('direct-match'),
        lesson: lesson,
        onTap: () => _openLesson(lesson),
      ),
    );
  }

  Widget _lessonRow(BuildContext context, Lesson lesson) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return InkWell(
      key: ValueKey<String>('lesson-row-${lesson.id}'),
      onTap: () => _openLesson(lesson),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: <Widget>[
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${lesson.id}',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    lesson.name,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    formatPatternText(lesson.pattern),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      letterSpacing: 0.6,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            LessonGradeChip(grade: lesson.grade),
            const SizedBox(width: 2),
            Icon(Icons.chevron_right, size: 18, color: colors.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final List<Lesson> results = widget.repository.search(_keyword);
    final String search = _keyword.trim();
    return Scaffold(
      appBar: AppBar(
        title: const Text('灵课查阅'),
        actions: <Widget>[
          TextButton.icon(
            key: const ValueKey<String>('original-notes'),
            onPressed: () {
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      OriginalNotesPage(repository: widget.repository),
                ),
              );
            },
            icon: const Icon(Icons.auto_stories_outlined, size: 18),
            label: const Text('原书说明'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: <Widget>[
          lingkeSection(context, <Widget>[
            lingkeSectionTitle(context, '五钱卦象反查'),
            const SizedBox(height: 8),
            CoinPatternInput(
              values: _coins,
              onChanged: _onPatternChanged,
            ),
            _patternResult(context),
          ]),
          const SizedBox(height: 12),
          lingkeSection(context, <Widget>[
            lingkeSectionTitle(context, '课号直查'),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey<String>('lesson-id-lookup'),
              controller: _lessonIdCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
              ],
              decoration: lingkeFieldDecoration(
                context,
                hintText: '输入 1–32 的课号',
                hasError: _directError != null,
                prefixIcon: const Icon(Icons.tag, size: 20),
              ),
              onChanged: _onLessonIdChanged,
            ),
            _directResult(context),
          ]),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey<String>('lesson-search'),
            controller: _searchCtrl,
            decoration: lingkeFieldDecoration(
              context,
              hintText: '搜索卦名、偈语、释卦词',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: search.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空搜索',
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _keyword = '');
                      },
                      icon: const Icon(Icons.close, size: 18),
                    ),
            ),
            onChanged: (String value) => setState(() => _keyword = value),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            child: Text(
              search.isEmpty
                  ? '全部灵课 · ${results.length} 课'
                  : '搜索结果 · ${results.length} 课',
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (results.isEmpty)
            LingkeCard(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
                child: Text(
                  '没有找到匹配的灵课',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else
            LingkeCard(
              child: Column(
                children: <Widget>[
                  for (int i = 0; i < results.length; i++) ...<Widget>[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 52,
                        color: colors.outlineVariant.withValues(alpha: 0.5),
                      ),
                    _lessonRow(context, results[i]),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
