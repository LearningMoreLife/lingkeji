import 'package:flutter/material.dart';

import '../app_theme.dart';

/// 设置没写进库里时统一的一句话。
const String kSettingsSaveFailedText = '设置没能保存，请再试一次';

void showSettingsSaveFailed(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text(kSettingsSaveFailedText)),
  );
}

/// 二级页里的分组小标题：只提示「这里切了一刀」，不再配一行说明。
///
/// 一级页上每一行已经带了当前状态的摘要，二级页的说明已经够多了，
/// 分组标题再写一句「这一组是干什么的」就是重复。
class SettingsGroupLabel extends StatelessWidget {
  const SettingsGroupLabel(this.text, {super.key, this.highlight = false});

  final String text;

  /// 一级页的「功能 / 应用」用主色，和二级页里那些灰一点的小标题分开层级
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 2),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: highlight
              ? theme.colorScheme.primary
              : theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// 开关行。写库失败的提示只在这里写一次，页面里只说明「改的是哪一项」。
class SettingsSwitchTile extends StatelessWidget {
  const SettingsSwitchTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final String title;
  final String subtitle;
  final bool value;

  /// 返回 false 表示没存下来，这一行会弹提示
  final Future<bool> Function(bool value) onChanged;

  /// 读库期间传 false：否则用户拨一下，读回来的旧值又把它拨回去
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      value: value,
      title: Text(title),
      subtitle: Text(subtitle),
      onChanged: enabled
          ? (bool next) async {
              final bool saved = await onChanged(next);
              if (!saved && context.mounted) showSettingsSaveFailed(context);
            }
          : null,
    );
  }
}

/// 一级页上的一个入口：图标、模块名，加一行「现在是什么样」的摘要。
///
/// 摘要写的是当前状态而不是分类说明，不进二级页也知道里面大致是什么样子；
/// 这样一级页四行就够，不用为了看清现状把每一项都摊在首页上。
class SettingsEntryTile extends StatelessWidget {
  const SettingsEntryTile({
    super.key,
    required this.icon,
    required this.title,
    required this.summary,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          // 只是"标一下这是哪一项"的图标底：留在中性色上，不抢主色。
          // 以前用 primaryContainer，那层是排过序的浅青，一排四个亮蓝圆点
          // 把整页的强调色全用完了。
          color: LingkeSurface.block(scheme),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 20, color: scheme.onSurfaceVariant),
      ),
      title: Text(title),
      subtitle: Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}
