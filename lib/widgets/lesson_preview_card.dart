import 'package:flutter/material.dart';

import '../models/coin_pattern.dart';
import '../models/dice_pair.dart';
import '../models/divination_pack.dart';
import '../models/lesson.dart';
import '../models/pack_labels.dart';
import 'app_card.dart';
import 'lesson_content.dart';

/// 匹配后的预览块：编号与名称、等第、卦象（如有）与首句。
class LessonPreviewCard extends StatelessWidget {
  const LessonPreviewCard({
    super.key,
    required this.lesson,
    required this.pack,
    this.onTap,
  });

  final Lesson lesson;
  final DivinationPack pack;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final Brightness brightness = theme.brightness;
    final Color accent = pack.accentFor(brightness);
    final String firstLine = lesson.verse.length >= 2
        ? '${lesson.verse[0]}，${lesson.verse[1]}。'
        : lesson.summaryLine;
    return LingkeCard(
      shadow: false,
      color: pack.softFor(brightness),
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
                  lessonDisplayTitle(pack, lesson),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              LessonGradeChip(grade: lesson.grade),
            ],
          ),
          if (lesson.hasPattern) ...<Widget>[
            const SizedBox(height: 5),
            Text(
              pack.usesDice
                  ? diceMantraLabel(lesson.pattern)
                  : formatPatternText(lesson.pattern),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: accent,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
              ),
            ),
          ],
          if (firstLine.isNotEmpty) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              firstLine,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          if (onTap != null) ...<Widget>[
            const SizedBox(height: 5),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                '查看全文 ›',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: accent,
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