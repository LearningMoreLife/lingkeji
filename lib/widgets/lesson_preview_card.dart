import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../models/coin_pattern.dart';
import '../models/lesson.dart';
import 'app_card.dart';
import 'lesson_content.dart';

/// 灵课匹配后的预览块：课号、卦名、等第、卦象与偈语首联。
class LessonPreviewCard extends StatelessWidget {
  const LessonPreviewCard({
    super.key,
    required this.lesson,
    this.onTap,
  });

  final Lesson lesson;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String firstCouplet =
        '${lesson.verse[0]}，${lesson.verse[1]}。';
    return LingkeCard(
      shadow: false,
      color: LingkeSurface.block(colors),
      radius: 16,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  lesson.title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              LessonGradeChip(grade: lesson.grade),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            formatPatternText(lesson.pattern),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.primary,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            firstCouplet,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (onTap != null) ...<Widget>[
            const SizedBox(height: 5),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                '查看全文 ›',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
