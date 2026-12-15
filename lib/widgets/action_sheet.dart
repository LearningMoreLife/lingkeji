import 'package:flutter/material.dart';

import '../app_theme.dart';

Future<T?> showActionSheet<T>(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: builder,
  );
}

/// App 内的导入、导出和分享面板；调用方仍负责各自的业务动作。
class ActionSheet extends StatelessWidget {
  const ActionSheet({
    super.key,
    required this.title,
    this.detail,
    this.hint,
    this.body,
    required this.actions,
  });

  final String title;
  final String? detail;
  final String? hint;

  /// 动作列表上方的自定义内容（分享面板的日期行、预览列表等）
  final Widget? body;

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final TextStyle? secondary = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Semantics(
                  header: true,
                  child: Text(title, style: theme.textTheme.titleLarge),
                ),
                if (detail != null) Text(detail!, style: secondary),
              ],
            ),
            if (hint != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(hint!, style: secondary),
            ],
            if (body != null) ...<Widget>[
              const SizedBox(height: 10),
              body!,
            ],
            const SizedBox(height: 12),
            for (int i = 0; i < actions.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: 6),
              Material(
                // 行比板子亮一档：白条落在浅灰板上，和 iOS 的动作面板一样
                color: LingkeSurface.card(colors),
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: actions[i],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
