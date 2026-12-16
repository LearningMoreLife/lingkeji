import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../models/divination_pack.dart';

/// 课种印章徽记：单字 + 辅色圆角方块。
class PackSeal extends StatelessWidget {
  const PackSeal({super.key, required this.pack, this.size = 34});

  final DivinationPack pack;
  final double size;

  @override
  Widget build(BuildContext context) {
    final Brightness brightness = Theme.of(context).brightness;
    final Color accent = pack.accentFor(brightness);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(size * 0.27),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: accent.withValues(alpha: 0.32),
            blurRadius: 8,
            offset: const Offset(0, 3),
            spreadRadius: -3,
          ),
        ],
      ),
      child: Text(
        pack.glyph,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.47,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }
}

/// 课种筛选胶囊：可选带印章徽记。
class PackChip extends StatelessWidget {
  const PackChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.pack,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final DivinationPack? pack;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final Brightness brightness = theme.brightness;
    final DivinationPack? pack = this.pack;
    final Color accent = pack?.accentFor(brightness) ?? colors.primary;
    final Color soft = pack?.softFor(brightness) ??
        colors.primary.withValues(alpha: brightness == Brightness.dark ? 0.22 : 0.12);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? soft : LingkeSurface.block(colors),
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? accent.withValues(alpha: 0.28) : Colors.transparent,
            width: 1,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(pack == null ? 14 : 8, 7, 14, 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (pack != null) ...<Widget>[
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      pack.glyph,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        height: 1,
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                ],
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: selected ? accent : colors.onSurfaceVariant,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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