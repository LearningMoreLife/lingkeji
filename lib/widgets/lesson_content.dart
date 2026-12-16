import 'package:flutter/material.dart';

import '../models/divination_pack.dart';
import '../models/lesson.dart';
import 'app_card.dart';
import 'coin_pattern_display.dart';

/// 按内容包渲染课文分区：每个分区一张白卡，标题前有课种辅色短竖线。
///
/// 偈语 / 签诗等韵文分区居中以衬线大字排列，其余分区按正文段落排版。
class LessonSections extends StatelessWidget {
  const LessonSections({
    super.key,
    required this.lesson,
    required this.pack,
    this.showPattern = false,
  });

  final Lesson lesson;
  final DivinationPack pack;
  final bool showPattern;

  bool _isChant(LessonSection section) {
    final String title = section.title;
    return title.contains('偈') || title.contains('诗');
  }

  @override
  Widget build(BuildContext context) {
    final Brightness brightness = Theme.of(context).brightness;
    final Color accent = pack.accentFor(brightness);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (showPattern && lesson.hasPattern)
          LingkeCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: CoinPatternDisplay.pattern(lesson.pattern),
            ),
          ),
        for (int i = 0; i < lesson.sections.length; i++) ...<Widget>[
          if (i > 0 || (showPattern && lesson.hasPattern)) const SizedBox(height: 10),
          _SectionCard(
            section: lesson.sections[i],
            accent: accent,
            chant: _isChant(lesson.sections[i]),
          ),
        ],
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.section,
    required this.accent,
    required this.chant,
  });

  final LessonSection section;
  final Color accent;
  final bool chant;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return LingkeCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 3,
                  height: 13,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  section.title,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (chant)
              for (final String line in section.lines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    line,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 19,
                      height: 1.7,
                      letterSpacing: 2.0,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                )
            else
              for (final String line in section.lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    line,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      height: 1.8,
                      color: colors.onSurface,
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// 等第小标签：上上 / 上吉为绿，中平 / 中上为琥珀，下下等为红。
class LessonGradeChip extends StatelessWidget {
  const LessonGradeChip({super.key, required this.grade});

  final String grade;

  @override
  Widget build(BuildContext context) {
    final Brightness brightness = Theme.of(context).brightness;
    final bool dark = brightness == Brightness.dark;
    // 关帝灵签的等第形如「甲甲 大吉」（干支 + 吉格），取最后一段判断配色。
    final String rank = grade.split(RegExp(r'\s+')).last;
    final bool bad = rank.startsWith('下') ||
        rank.contains('凶') ||
        rank.contains('不吉') ||
        rank.contains('不利');
    final bool good = !bad && (rank.startsWith('上') || rank.contains('吉'));
    final Color fg;
    if (bad) {
      fg = dark ? const Color(0xFFFF9B98) : const Color(0xFFB3413F);
    } else if (good) {
      fg = dark ? const Color(0xFF8FD3B8) : const Color(0xFF2E7D4F);
    } else {
      fg = dark ? const Color(0xFFE8C27A) : const Color(0xFFB7791F);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        grade,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }
}