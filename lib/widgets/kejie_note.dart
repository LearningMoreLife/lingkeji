import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../models/divination_pack.dart';
import '../models/lesson.dart';

/// 原书说明里「观世音菩萨三十二感应课偈」那一篇的固定 id。
const String kVerseNoteId = 'verse';

/// 从当前底本的卷首说明中取出课偈篇；没有这一篇时返回 null。
OriginalNote? findVerseNote(List<OriginalNote> notes) {
  for (final OriginalNote note in notes) {
    if (note.id == kVerseNoteId) return note;
  }
  return null;
}

/// 课偈篇的排版结构：引文、偈颂、圣号和后文。
///
/// 各底本的分段不同：弘化社版与灵岩山寺流通版一句一段，华藏净宗学会版两句一段。
/// 这里统一按标点拆成短句作为偈颂，其余段落原样保留为正文。
class KejieText {
  const KejieText._({
    required this.intro,
    required this.verses,
    required this.holy,
    required this.outro,
    required this.plain,
  });

  final List<String> intro;
  final List<String> verses;
  final String holy;
  final List<String> outro;

  /// 结构无法识别时的兜底：按原段落逐段显示。
  final List<String> plain;

  factory KejieText.parse(List<String> paragraphs) {
    final List<String> lines = paragraphs
        .map((String paragraph) => paragraph.trim())
        .where((String paragraph) => paragraph.isNotEmpty)
        .toList(growable: false);
    if (lines.isEmpty) {
      return const KejieText._(
        intro: <String>[],
        verses: <String>[],
        holy: '',
        outro: <String>[],
        plain: <String>[],
      );
    }

    final int holyIndex = lines.indexWhere((String p) => p.contains('南无'));
    // 没有引文或没有偈句时不做特殊排版，整篇照原样显示。
    if (holyIndex <= 1) {
      return KejieText._(
        intro: const <String>[],
        verses: const <String>[],
        holy: '',
        outro: const <String>[],
        plain: lines,
      );
    }

    final List<String> intro = <String>[lines.first];
    final List<String> verses = <String>[];
    final List<String> outro = <String>[];
    bool afterHoly = false;
    for (int i = 1; i < lines.length; i++) {
      final String paragraph = lines[i];
      if (i == holyIndex) {
        afterHoly = true;
        continue;
      }
      if (afterHoly) {
        outro.add(paragraph);
        continue;
      }
      final List<String> clauses = paragraph
          .split(RegExp(r'[，。！？；、\s]+'))
          .where((String clause) => clause.isNotEmpty)
          .toList(growable: false);
      if (clauses.isNotEmpty &&
          clauses.every((String clause) => clause.length <= 12)) {
        verses.addAll(clauses);
      } else {
        intro.add(paragraph);
      }
    }

    if (verses.isEmpty) {
      return KejieText._(
        intro: const <String>[],
        verses: const <String>[],
        holy: '',
        outro: const <String>[],
        plain: lines,
      );
    }

    String holy = lines[holyIndex];
    if (holy.endsWith('。')) {
      holy = holy.substring(0, holy.length - 1).trim();
    }
    return KejieText._(
      intro: intro,
      verses: verses,
      holy: holy,
      outro: outro,
      plain: const <String>[],
    );
  }
}

/// 课偈正文排版：引文、宋体风格的偈颂块、强调的圣号与后文。
class KejieContent extends StatelessWidget {
  const KejieContent({
    super.key,
    required this.note,
    required this.pack,
    this.textScale = 1.0,
    this.showSource = true,
  });

  final OriginalNote note;
  final DivinationPack pack;
  final double textScale;
  final bool showSource;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final Brightness brightness = theme.brightness;
    final Color accent = pack.accentFor(brightness);
    final KejieText text = KejieText.parse(note.paragraphs);

    final TextStyle? bodyStyle = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 14 * textScale,
      height: 1.9,
      letterSpacing: 0.2,
      color: colors.onSurface,
    );

    if (text.plain.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final String paragraph in text.plain)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(paragraph, style: bodyStyle),
            ),
          if (showSource) _source(context),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final String paragraph in text.intro)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(paragraph, style: bodyStyle),
          ),
        if (text.verses.isNotEmpty)
          Container(
            margin: const EdgeInsets.symmetric(vertical: 5),
            padding: const EdgeInsets.fromLTRB(10, 15, 10, 14),
            decoration: BoxDecoration(
              color: pack.softFor(brightness),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final String line in text.verses)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      line,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 18 * textScale,
                        height: 1.78,
                        letterSpacing: 3,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (text.holy.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 11),
            child: Text(
              text.holy,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 14.5 * textScale,
                height: 1.7,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
        for (final String paragraph in text.outro)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(paragraph, style: bodyStyle),
          ),
        if (showSource) _source(context),
      ],
    );
  }

  Widget _source(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 7),
      padding: const EdgeInsets.only(top: 11),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.6),
            width: 1,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1.5),
            child: Icon(
              Icons.menu_book_outlined,
              size: 14,
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              pack.sourceLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11.5,
                height: 1.5,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 从录入页随时唤出的课偈半屏抽屉；浅色 / 深色跟随应用主题。
Future<void> showKejieSheet(
  BuildContext context, {
  required OriginalNote note,
  required DivinationPack pack,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (BuildContext sheetContext) => _KejieSheet(note: note, pack: pack),
  );
}

class _KejieSheet extends StatefulWidget {
  const _KejieSheet({required this.note, required this.pack});

  final OriginalNote note;
  final DivinationPack pack;

  @override
  State<_KejieSheet> createState() => _KejieSheetState();
}

class _KejieSheetState extends State<_KejieSheet> {
  static const List<double> _scales = <double>[0.9, 1.0, 1.12, 1.25];

  int _level = 1;

  void _stepFont(int delta) {
    final int next = (_level + delta).clamp(0, _scales.length - 1);
    if (next == _level) return;
    setState(() => _level = next);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final double height = MediaQuery.sizeOf(context).height * 0.78;
    return SizedBox(
      key: const ValueKey<String>('kejie-sheet'),
      height: height,
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    widget.note.title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      height: 1.45,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '卷首 · ${widget.pack.displayName}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Text(
                        '字号',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11.5,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 6),
                      _FontButton(
                        key: const ValueKey<String>('kejie-font-minus'),
                        label: 'A-',
                        semanticLabel: '减小字号',
                        enabled: _level > 0,
                        onTap: () => _stepFont(-1),
                      ),
                      const SizedBox(width: 6),
                      _FontButton(
                        key: const ValueKey<String>('kejie-font-plus'),
                        label: 'A+',
                        semanticLabel: '增大字号',
                        enabled: _level < _scales.length - 1,
                        onTap: () => _stepFont(1),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Divider(
              height: 23,
              thickness: 1,
              indent: 20,
              endIndent: 20,
              color: colors.outlineVariant.withValues(alpha: 0.55),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                child: SelectionArea(
                  child: KejieContent(
                    note: widget.note,
                    pack: widget.pack,
                    textScale: _scales[_level],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FontButton extends StatelessWidget {
  const _FontButton({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final String semanticLabel;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      excludeSemantics: true,
      child: Material(
        color: LingkeSurface.block(colors),
        borderRadius: BorderRadius.circular(9),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 32, minHeight: 28),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                    color: colors.onSurface.withValues(
                      alpha: enabled ? 1 : 0.32,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
