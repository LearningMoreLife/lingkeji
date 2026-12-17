import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../models/divination_pack.dart';
import '../models/lesson.dart';
import '../models/pack_labels.dart';
import '../models/lesson_record.dart';
import '../models/record_tag.dart';
import '../utils/date_time_format.dart';
import 'app_card.dart';
import 'lesson_content.dart';
import 'pack_badge.dart';
import 'verification_selector.dart';

/// 记录列表中的一张卡片：印章徽记、编号及名称、等第、所问事项、事件标签、
/// 时间与应验状态。
class RecordCard extends StatelessWidget {
  const RecordCard({
    super.key,
    required this.record,
    required this.lesson,
    required this.pack,
    required this.onTap,
    this.eventName,
    this.onLongPress,
    this.selected = false,
    this.questionMaxLines = 2,
  });

  final LessonRecord record;
  final Lesson? lesson;
  final DivinationPack pack;
  final VoidCallback onTap;
  final String? eventName;
  final VoidCallback? onLongPress;
  final bool selected;

  /// 列表里问题最多显示几行；0 表示「全部」不截断。
  final int questionMaxLines;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String title =
        lesson != null ? lessonDisplayTitle(pack, lesson!) : '第${record.lessonId}${pack.unit}';
    final String question = record.question.trim();
    final Color statusColor = verificationColor(record.verification);
    final bool hasMeta = eventName != null || record.tags.isNotEmpty;
    final Widget card = LingkeCard(
      onTap: onTap,
      color: selected
          ? Color.alphaBlend(
              colors.primary.withValues(alpha: 0.10),
              LingkeSurface.card(colors),
            )
          : null,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          PackSeal(pack: pack, size: 36),
          const SizedBox(width: 12),
          Expanded(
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
                    if (lesson != null) ...<Widget>[
                      const SizedBox(width: 6),
                      LessonGradeChip(grade: lesson!.grade),
                    ],
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  question.isEmpty ? '（未填写所问事项）' : question,
                  maxLines: questionMaxLines == 0 ? null : questionMaxLines,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: question.isEmpty
                        ? colors.onSurfaceVariant
                        : colors.onSurface,
                  ),
                ),
                if (hasMeta) ...<Widget>[
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      if (eventName != null)
                        _MetaPill(
                          icon: Icons.event_outlined,
                          label: eventName!,
                        ),
                      for (final RecordTag tag in record.tags.take(3))
                        _MetaPill(
                          icon: Icons.label_outline,
                          label: tag.name,
                        ),
                      if (record.tags.length > 3)
                        _MetaPill(label: '+${record.tags.length - 3}'),
                    ],
                  ),
                ],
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
          ),
        ],
      ),
    );
    if (onLongPress == null) return card;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: onLongPress,
      child: card,
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: LingkeSurface.block(colors),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 12, color: colors.onSurfaceVariant),
            const SizedBox(width: 3),
          ],
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 160),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}