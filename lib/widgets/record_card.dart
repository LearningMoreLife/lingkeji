import 'package:flutter/material.dart';

import '../models/lesson.dart';
import '../models/lesson_record.dart';
import '../utils/date_time_format.dart';
import 'app_card.dart';
import 'lesson_content.dart';
import 'verification_selector.dart';

/// 记录列表中的一张卡片：课号及卦名、等第、所问事项、求课时间、应验状态。
class RecordCard extends StatelessWidget {
  const RecordCard({
    super.key,
    required this.record,
    required this.lesson,
    required this.onTap,
  });

  final LessonRecord record;
  final Lesson? lesson;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String title = lesson?.title ?? '第${record.lessonId}课';
    final String question = record.question.trim();
    final Color statusColor = verificationColor(record.verification);
    return LingkeCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              if (lesson != null) LessonGradeChip(grade: lesson!.grade),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            question.isEmpty ? '（未填写所问事项）' : question,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: question.isEmpty ? colors.onSurfaceVariant : colors.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  formatRecordTime(record.divinedAt),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Semantics(
                label: '应验状态：${record.verification.label}',
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    VerificationDot(status: record.verification),
                    const SizedBox(width: 5),
                    Text(
                      record.verification.label,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
