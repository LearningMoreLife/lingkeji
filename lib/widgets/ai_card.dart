import 'package:flutter/material.dart';

import '../app_theme.dart';
import 'app_card.dart';

/// AI 相关内容统一用的卡片：白卡上叠一层主色、加一圈主色描边，
/// 和原书内容卡区分开，让人一眼看出这是模型生成的内容。
class AiCard extends StatelessWidget {
  const AiCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(14, 12, 14, 14),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final RoundedSuperellipseBorder shape = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(kLingkeCardRadius),
      side: BorderSide(color: colors.primary.withValues(alpha: 0.3), width: 1),
    );
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        shadows: lingkeCardShadows(colors),
      ),
      child: Material(
        color: Color.alphaBlend(
          colors.primary.withValues(alpha: 0.06),
          LingkeSurface.card(colors),
        ),
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// 小胶囊标签：模型名、「AI 生成」、「未配置模型」等。
class AiPill extends StatelessWidget {
  const AiPill(
    this.label, {
    super.key,
    this.emphasized = false,
    this.maxWidth,
  });

  final String label;
  final bool emphasized;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Widget box = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: emphasized
            ? colors.primary.withValues(alpha: 0.12)
            : LingkeSurface.block(colors),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
          color: emphasized ? colors.primary : colors.onSurfaceVariant,
        ),
      ),
    );
    if (maxWidth == null) return box;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth!),
      child: box,
    );
  }
}

/// AI 卡片标题行：✨ AI 解读 +「AI 生成」标 + 右侧模型胶囊。
class AiCardHeader extends StatelessWidget {
  const AiCardHeader({
    super.key,
    required this.title,
    this.modelLabel,
    this.showGeneratedBadge = true,
  });

  final String title;
  final String? modelLabel;
  final bool showGeneratedBadge;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String model = modelLabel?.trim() ?? '';
    return Row(
      children: <Widget>[
        Icon(Icons.auto_awesome, size: 17, color: colors.primary),
        const SizedBox(width: 6),
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: colors.primary,
          ),
        ),
        if (showGeneratedBadge) ...<Widget>[
          const SizedBox(width: 7),
          const AiPill('AI 生成', emphasized: true),
        ],
        const SizedBox(width: 8),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: model.isEmpty
                ? const SizedBox.shrink()
                : AiPill(model, maxWidth: 160),
          ),
        ),
      ],
    );
  }
}