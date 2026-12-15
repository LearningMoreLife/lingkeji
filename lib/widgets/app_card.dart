import 'package:flutter/material.dart';

import '../app_theme.dart';

const double kLingkeCardRadius = 24;

/// App 的卡片：白底 + 三层阴影 + 连续曲率的圆角。
class LingkeCard extends StatelessWidget {
  const LingkeCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding,
    this.radius = kLingkeCardRadius,
    this.color,
    this.shadow = true,
    this.margin = EdgeInsets.zero,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;
  final double radius;
  final Color? color;
  final bool shadow;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final RoundedSuperellipseBorder shape = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(radius),
    );
    Widget content = child;
    final EdgeInsetsGeometry? padding = this.padding;
    if (padding != null) {
      content = Padding(padding: padding, child: content);
    }
    final Widget filled = Material(
      color: color ?? LingkeSurface.card(scheme),
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
    if (!shadow) return Padding(padding: margin, child: filled);
    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: shape,
          shadows: lingkeCardShadows(scheme),
        ),
        child: filled,
      ),
    );
  }
}

/// 一组记录/课文内容：白卡 + 24 连续圆角。
Widget lingkeSection(BuildContext context, List<Widget> children) {
  return LingkeCard(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

Widget lingkeSectionTitle(BuildContext context, String title) => Text(
      title,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
    );

InputDecoration lingkeFieldDecoration(
  BuildContext context, {
  String? hintText,
  bool hasError = false,
  Widget? suffixIcon,
  Widget? prefixIcon,
}) {
  final ColorScheme colors = Theme.of(context).colorScheme;
  final OutlineInputBorder base = OutlineInputBorder(
    borderRadius: BorderRadius.circular(kLingkeFieldRadius),
    borderSide: BorderSide.none,
  );
  final BorderSide errorSide = BorderSide(color: colors.error, width: 1.5);
  final BorderSide focusSide = BorderSide(
    color: hasError ? colors.error : colors.primary,
    width: 1.5,
  );
  return InputDecoration(
    filled: true,
    fillColor: LingkeSurface.block(colors),
    isDense: true,
    hintText: hintText,
    constraints: const BoxConstraints(minHeight: 48),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: base,
    enabledBorder: hasError ? base.copyWith(borderSide: errorSide) : base,
    errorBorder: base.copyWith(borderSide: errorSide),
    focusedBorder: base.copyWith(borderSide: focusSide),
    focusedErrorBorder: base.copyWith(borderSide: errorSide),
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
  );
}

Widget lingkeLabeledField(
  BuildContext context,
  String label,
  Widget child, {
  bool centered = false,
}) {
  final ThemeData theme = Theme.of(context);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      ExcludeSemantics(
        child: Text(
          label,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      const SizedBox(height: 4),
      Semantics(label: label, child: child),
    ],
  );
}
