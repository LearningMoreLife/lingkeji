import 'package:flutter/material.dart';

import '../data/lesson_repository.dart';
import '../models/lesson.dart';
import '../widgets/app_card.dart';

/// 原书说明：印光大师序（据石印流通本附录）、法语、课偈、流通缘起；
/// 灵岩山寺流通版、华藏净宗学会版另有「占卜铜钱制作」，弘化社版无此篇。
class OriginalNotesPage extends StatelessWidget {
  const OriginalNotesPage({super.key, required this.repository});

  final LessonRepository repository;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final List<OriginalNote> notes = repository.frontMatter;
    return Scaffold(
      appBar: AppBar(title: const Text('原书说明')),
      body: notes.isEmpty
          ? Center(
              child: Text(
                '暂无原书说明',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: notes.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (BuildContext context, int index) {
                final OriginalNote note = notes[index];
                return LingkeCard(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text(
                          note.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (note.author.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            note.author,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        for (final String paragraph in note.paragraphs)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              paragraph,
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
              },
            ),
    );
  }
}
