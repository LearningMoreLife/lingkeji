import 'package:flutter/material.dart';

import '../models/dice_pair.dart';
import '../models/divination_pack.dart';
import '../models/lesson.dart';
import '../models/pack_labels.dart';
import '../widgets/app_card.dart';
import '../widgets/coin_pattern_display.dart';
import '../widgets/lesson_content.dart';
import '../widgets/pack_badge.dart';

/// 条目详情：只读展示完整原文；不自动产生个人记录。
class LessonDetailPage extends StatelessWidget {
  const LessonDetailPage({
    super.key,
    required this.lesson,
    required this.pack,
  });

  final Lesson lesson;
  final DivinationPack pack;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          pack.usesDice
              ? lessonDisplayTitle(pack, lesson)
              : lesson.numberLabel,
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            LingkeCard(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        PackSeal(pack: pack, size: 22),
                        const SizedBox(width: 8),
                        Text(
                          pack.usesDice
                              ? '${pack.displayName} · ${diceDirectionLabel(lesson.pattern)}'
                              : '${pack.displayName} · ${lesson.numberLabel}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ],
                    ),
                    if (lesson.name.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 12),
                      Text(
                        lesson.name,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: 2.0,
                          fontSize: 30,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Center(child: LessonGradeChip(grade: lesson.grade)),
                    if (lesson.hasPattern) ...<Widget>[
                      const SizedBox(height: 14),
                      if (pack.usesDice)
                        Text(
                          diceMantraLabel(lesson.pattern),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: pack.accentFor(theme.brightness),
                            fontWeight: FontWeight.w600,
                            letterSpacing: 3.0,
                          ),
                        )
                      else
                        CoinPatternDisplay.pattern(lesson.pattern, coinSize: 34),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            LessonSections(lesson: lesson, pack: pack),
            const SizedBox(height: 14),
            Text(
              '底本：${pack.sourceLabel}',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}