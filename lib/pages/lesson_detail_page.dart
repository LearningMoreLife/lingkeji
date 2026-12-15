import 'package:flutter/material.dart';

import '../models/lesson.dart';
import '../widgets/app_card.dart';
import '../widgets/lesson_content.dart';

/// 灵课详情：只读展示完整原文；不自动产生个人记录。
class LessonDetailPage extends StatelessWidget {
  const LessonDetailPage({super.key, required this.lesson});

  final Lesson lesson;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(lesson.numberLabel)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            LingkeCard(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: LessonContent(lesson: lesson),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '底本：华藏净宗学会《观世音菩萨感应灵课》',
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
