import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../models/dice_pair.dart';

/// 文殊占筮法的双骰选择器：佛父骰（黄）、佛母骰（白）各六个音节面。
///
/// 再次点按已选中的面可以取消选择。
class DicePairInput extends StatelessWidget {
  const DicePairInput({
    super.key,
    required this.father,
    required this.mother,
    required this.onChanged,
    this.fatherPrefix = 'die-father',
    this.motherPrefix = 'die-mother',
  });

  final int? father;
  final int? mother;
  final void Function(int? father, int? mother) onChanged;
  final String fatherPrefix;
  final String motherPrefix;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _DiceRow(
          title: '佛父骰（黄）',
          prefix: fatherPrefix,
          color: const Color(0xFFB7791F),
          selected: father,
          onTap: (int? value) => onChanged(value, mother),
        ),
        const SizedBox(height: 10),
        _DiceRow(
          title: '佛母骰（白）',
          prefix: motherPrefix,
          color: const Color(0xFF5B6B7A),
          selected: mother,
          onTap: (int? value) => onChanged(father, value),
        ),
      ],
    );
  }
}

class _DiceRow extends StatelessWidget {
  const _DiceRow({
    required this.title,
    required this.prefix,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String prefix;
  final Color color;
  final int? selected;
  final ValueChanged<int?> onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String selectedLabel = selected == null
        ? '未选'
        : '${kSixSyllables[selected!]} ${kSixSyllableNames[selected!]}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              title,
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            Text(
              selectedLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                color: selected == null ? colors.onSurfaceVariant : color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            for (int i = 0; i < 6; i++) ...<Widget>[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: _DiceFace(
                  key: ValueKey<String>('$prefix-$i'),
                  index: i,
                  selected: selected == i,
                  color: color,
                  onTap: () => onTap(selected == i ? null : i),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _DiceFace extends StatelessWidget {
  const _DiceFace({
    super.key,
    required this.index,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final int index;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final Color fg = selected ? color : colors.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      label: diceFaceLabel(index),
      excludeSemantics: true,
      child: Material(
        color: selected
            ? color.withValues(alpha: 0.16)
            : LingkeSurface.block(colors),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kLingkeControlRadius),
          side: BorderSide(
            color: selected ? color : Colors.transparent,
            width: 1.4,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  kSixSyllables[index],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
                Text(
                  kSixSyllableNames[index],
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.3,
                    color: selected ? color : colors.onSurfaceVariant,
                  ),
                ),
                Text(
                  kSixDirections[index],
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 9.5,
                    height: 1.3,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}