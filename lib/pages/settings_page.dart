import 'dart:ffi';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../ai/ai_client.dart';
import '../ai/ai_config.dart';
import '../ai/ai_settings.dart';
import '../app_theme.dart';
import '../data/display_settings.dart';
import '../data/event_db.dart';
import '../data/pack_catalog.dart';
import '../data/record_db.dart';
import '../models/divination_pack.dart';
import '../models/record_tag.dart';
import '../update/app_update_config.dart';
import '../update/app_update_service.dart';
import '../update/app_update_ui.dart';
import '../update/app_version_info.dart';
import '../widgets/app_card.dart';
import '../widgets/pack_badge.dart';
import '../widgets/settings_widgets.dart';
import 'ai_settings_page.dart';
import 'appearance_settings_page.dart';
import 'backup_page.dart';
import 'event_list_page.dart';

/// 「我的」页：内容包开关（数据相关入口）、版本检查与关于。
///
/// 一级页上的 AI 解读一行只显示当前状态摘要，点进去才是模型设置。
const String kAiUnconfiguredSummary = '未配置 · 填入自己的 API Key 即可使用';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.catalog,
    required this.enabledPackIds,
    required this.onTogglePack,
    required this.onSelectGuanyinEdition,
    this.store,
    this.tagSource,
    this.eventSource,
    this.clock,
    this.displaySettings,
    this.aiSettings,
    this.aiClient,
  });

  final PackCatalog catalog;
  final Set<String> enabledPackIds;
  final Future<bool> Function(String packId, bool enabled) onTogglePack;
  final Future<bool> Function(String editionId) onSelectGuanyinEdition;
  final RecordStore? store;
  final TagSource? tagSource;
  final EventSource? eventSource;
  final DateTime Function()? clock;
  final DisplaySettingsSource? displaySettings;
  final AiSettingsSource? aiSettings;
  final AiClientApi? aiClient;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String? appVersion;
  String? appAbi;
  bool checking = false;
  String _aiSummary = kAiUnconfiguredSummary;

  @override
  void initState() {
    super.initState();
    _loadVersion();
    _loadAiSummary();
  }

  Future<void> _loadAiSummary() async {
    try {
      final AiConfig config =
          await (widget.aiSettings ?? const AppAiSettings()).loadConfig();
      if (!mounted) return;
      setState(() {
        _aiSummary = config.isComplete
            ? '${config.presetLabel} · ${config.model.trim()}'
            : kAiUnconfiguredSummary;
      });
    } catch (e) {
      debugPrint('读取 AI 配置摘要失败：$e');
    }
  }

  Future<void> _openAiSettings() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AiSettingsPage(
          aiSettings: widget.aiSettings,
          client: widget.aiClient,
        ),
      ),
    );
    if (!mounted) return;
    await _loadAiSummary();
  }

  Future<void> _loadVersion() async {
    try {
      final PackageInfo info = await PackageInfo.fromPlatform();
      final String? abi = androidAbiLabel(Abi.current());
      if (!mounted) return;
      setState(() {
        appVersion = info.version;
        appAbi = abi;
      });
    } catch (e) {
      debugPrint('读取安装包版本失败：$e');
    }
  }

  Future<void> _checkForUpdate() async {
    if (checking) return;
    setState(() => checking = true);
    try {
      await runUpdateCheck(context, fromSettings: true);
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  void _open(Widget page) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  DisplaySettingsSource get _displaySettings =>
      widget.displaySettings ?? const AppDisplaySettings();

  /// 一级页上「外观与显示」一行的当前状态摘要。
  String _appearanceSummary() {
    final String theme;
    switch (kThemeMode.value) {
      case ThemeMode.light:
        theme = '明亮';
      case ThemeMode.dark:
        theme = '暗黑';
      case ThemeMode.system:
        theme = '跟随系统';
    }
    final String scale =
        kFollowSystemTextScale.value ? '字号跟随系统' : '字号固定';
    final int lines = kRecordListQuestionMaxLines.value;
    final String question = lines == 0 ? '问题全部显示' : '问题 $lines 行';
    return '$theme · $scale · $question';
  }

  Future<void> _togglePack(DivinationPack pack, bool next) async {
    if (!next &&
        widget.enabledPackIds.contains(pack.id) &&
        widget.enabledPackIds.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('至少保留一个内容包')),
      );
      return;
    }
    final bool saved = await widget.onTogglePack(pack.id, next);
    if (!saved && mounted) showSettingsSaveFailed(context);
  }

  Future<void> _chooseEdition(DivinationPack pack) async {
    final String currentId = widget.catalog.editionIdOf(pack.id);
    final String? picked = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        final ThemeData theme = Theme.of(dialogContext);
        return AlertDialog(
          title: const Text('选择课本版本'),
          scrollable: true,
          contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (final PackEdition edition in pack.editions)
                ListTile(
                  key: ValueKey<String>(
                    'edition-option-${pack.id}-${edition.id}',
                  ),
                  leading: Icon(
                    edition.id == currentId
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: edition.id == currentId
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  title: Text(edition.label),
                  subtitle: Text(edition.sourceLabel),
                  onTap: () => Navigator.of(dialogContext).pop(edition.id),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text(
                  '切换后只改变卦名、偈语、释卦词与卷首说明的用字，不影响已有记录和备份。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
          ],
        );
      },
    );
    if (picked == null || picked == currentId || !mounted) return;
    final bool saved = await widget.onSelectGuanyinEdition(picked);
    if (!saved && mounted) showSettingsSaveFailed(context);
  }

  Widget _editionRow(BuildContext context, DivinationPack pack) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final PackEdition edition =
        pack.editionById(widget.catalog.editionIdOf(pack.id));
    return InkWell(
      key: ValueKey<String>('edition-entry-${pack.id}'),
      onTap: () => _chooseEdition(pack),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(60, 8, 12, 10),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '课本版本',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '当前：${edition.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 20, color: colors.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(BuildContext context, String title,
      {String? trailing, bool first = false}) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(4, first ? 4 : 18, 4, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: <Widget>[
          Text(
            title,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                trailing,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _packRow(BuildContext context, DivinationPack pack) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool enabled = widget.enabledPackIds.contains(pack.id);
    final String subtitle =
        '${pack.entryCount} ${pack.unit} · ${pack.methodLabel}'
        '${pack.sample ? ' · 示例数据' : ''}';
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: <Widget>[
          PackSeal(pack: pack, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  pack.displayName,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            key: ValueKey<String>('pack-toggle-${pack.id}'),
            value: enabled,
            onChanged: (bool next) => _togglePack(pack, next),
          ),
        ],
      ),
    );
  }

  Widget _entryRow(
    BuildContext context, {
    Key? key,
    required IconData icon,
    required String title,
    required String summary,
    required VoidCallback onTap,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return InkWell(
      key: key,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          children: <Widget>[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: LingkeSurface.block(colors),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 18, color: colors.onSurfaceVariant),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 20, color: colors.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  Widget _divider(BuildContext context) => Divider(
        height: 1,
        indent: 60,
        color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5),
      );

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final List<DivinationPack> packs = widget.catalog.packs;
    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: <Widget>[
          _sectionLabel(context, '内容包', trailing: '随时可关，数据保留', first: true),
          LingkeCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: <Widget>[
                  for (int i = 0; i < packs.length; i++) ...<Widget>[
                    if (i > 0) _divider(context),
                    _packRow(context, packs[i]),
                    if (packs[i].hasEditions) ...<Widget>[
                      _divider(context),
                      _editionRow(context, packs[i]),
                    ],
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              '内容包只影响录入与查阅；记录、标签、事件保留，备份一次全覆盖。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.6,
              ),
            ),
          ),
          _sectionLabel(context, '智能解读', trailing: '仅在主动解读时联网'),
          LingkeCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Column(
                children: <Widget>[
                  _entryRow(
                    context,
                    key: const ValueKey<String>('ai-settings-entry'),
                    icon: Icons.auto_awesome_outlined,
                    title: 'AI 解读',
                    summary: _aiSummary,
                    onTap: _openAiSettings,
                  ),
                ],
              ),
            ),
          ),
          _sectionLabel(context, '数据'),
          LingkeCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Column(
                children: <Widget>[
                  _entryRow(
                    context,
                    key: const ValueKey<String>('backup-restore-entry'),
                    icon: Icons.backup_outlined,
                    title: '备份与恢复',
                    summary: '导出 · 云端备份 · 换机恢复',
                    onTap: () => _open(const BackupPage()),
                  ),
                  _divider(context),
                  _entryRow(
                    context,
                    key: const ValueKey<String>('event-manage-entry'),
                    icon: Icons.event_outlined,
                    title: '事件管理',
                    summary: '新建、归档与删除事件',
                    onTap: () => _open(EventListPage(
                      catalog: widget.catalog,
                      store: widget.store,
                      tagSource: widget.tagSource,
                      eventSource: widget.eventSource,
                      clock: widget.clock,
                    )),
                  ),
                ],
              ),
            ),
          ),
          _sectionLabel(context, '通用'),
          LingkeCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  ListenableBuilder(
                    listenable: Listenable.merge(<Listenable>[
                      kThemeMode,
                      kFollowSystemTextScale,
                      kRecordListQuestionMaxLines,
                    ]),
                    builder: (BuildContext context, Widget? _) {
                      return _entryRow(
                        context,
                        key: const ValueKey<String>('appearance-settings-entry'),
                        icon: Icons.palette_outlined,
                        title: '外观与显示',
                        summary: _appearanceSummary(),
                        onTap: () => _open(AppearanceSettingsPage(
                          settings: _displaySettings,
                        )),
                      );
                    },
                  ),
                  _divider(context),
                  InkWell(
                    key: const ValueKey<String>('app-version'),
                    onTap: checking ? null : _checkForUpdate,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: LingkeSurface.block(colors),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(Icons.system_update_alt,
                                size: 18, color: colors.onSurfaceVariant),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '检查更新',
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  appVersion == null
                                      ? '点击检查新版本'
                                      : '当前版本 ${formatVersionLine(appVersion!, appAbi)}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (checking)
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          else
                            Icon(Icons.refresh,
                                size: 18, color: colors.onSurfaceVariant),
                        ],
                      ),
                    ),
                  ),
                  ValueListenableBuilder<UpdateInfo?>(
                    valueListenable: UpdateService.pendingNotice,
                    builder: (
                      BuildContext context,
                      UpdateInfo? notice,
                      Widget? _,
                    ) {
                      if (notice == null) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(60, 0, 14, 10),
                        child: Text(
                          '有新版本 v${notice.version}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.primary,
                          ),
                        ),
                      );
                    },
                  ),
                  if (kDownloadPageUrl.isNotEmpty) ...<Widget>[
                    _divider(context),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          TextButton.icon(
                            onPressed: openDownloadPage,
                            icon: const Icon(Icons.open_in_new, size: 14),
                            label: const Text('在浏览器打开下载页'),
                          ),
                          SelectableText(
                            kDownloadPageUrl,
                            key: const ValueKey<String>('download-page-url'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant
                                  .withValues(alpha: 0.8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  _divider(context),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: LingkeSurface.block(colors),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.info_outline,
                              size: 18, color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '关于',
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '灵课记 · 本地记录工具 · 无账号 · 无随机抽签 · 仅主动解读时联网',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}