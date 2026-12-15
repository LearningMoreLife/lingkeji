import 'package:flutter/material.dart';

import '../models/lesson.dart';
import 'coin_pattern_display.dart';

/// 统一的课文展示组件：记录详情与灵课详情共用。
class LessonContent extends StatelessWidget {
  const LessonContent({
    super.key,
    required this.lesson,
    this.showPattern = true,
    this.showExplanation = true,
  });

  final Lesson lesson;
  final bool showPattern;
  final bool showExplanation;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Expanded(
              child: Text(
                lesson.title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            LessonGradeChip(grade: lesson.grade),
          ],
        ),
        if (showPattern) ...<Widget>[
          const SizedBox(height: 12),
          CoinPatternDisplay.pattern(lesson.pattern),
        ],
        const SizedBox(height: 14),
        Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
        const SizedBox(height: 10),
        _SectionTitle(title: '偈语'),
        const SizedBox(height: 4),
        Text(
          '${lesson.verse[0]}，${lesson.verse[1]}。${lesson.verse[2]}，${lesson.verse[3]}。',
          style: theme.textTheme.bodyLarge?.copyWith(
            height: 1.85,
            letterSpacing: 0.4,
            color: colors.onSurface,
          ),
        ),
        if (showExplanation) ...<Widget>[
          const SizedBox(height: 12),
          _SectionTitle(title: '释卦词'),
          const SizedBox(height: 4),
          for (final String line in lesson.explanation)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                line,
                style: theme.textTheme.bodyMedium?.copyWith(
                  height: 1.75,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Text(
      title,
      style: theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.primary,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.0,
      ),
    );
  }
}

/// 等第小标签：上上/中上/中平/下下。
class LessonGradeChip extends StatelessWidget {
  const LessonGradeChip({super.key, required this.grade});

  final String grade;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool bad = grade == '下下' || grade == '下中' || grade == '下上';
    final Color fg = bad
        ? (colors.brightness == Brightness.dark
            ? const Color(0xFFFF9B98)
            : const Color(0xFFB3413F))
        : colors.brightness == Brightness.dark
            ? const Color(0xFF8FD3C9)
            : colors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        grade,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}
