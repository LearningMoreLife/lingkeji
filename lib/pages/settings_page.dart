import 'dart:ffi';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../data/event_db.dart';
import '../data/lesson_repository.dart';
import '../data/record_db.dart';
import '../models/record_tag.dart';
import '../update/app_update_config.dart';
import '../update/app_update_service.dart';
import '../update/app_update_ui.dart';
import '../update/app_version_info.dart';
import '../widgets/settings_widgets.dart';
import 'backup_page.dart';
import 'event_list_page.dart';

/// 设置页：数据相关入口（备份与恢复、事件管理）和版本检查。
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.repository,
    this.store,
    this.tagSource,
    this.eventSource,
    this.clock,
  });

  final LessonRepository repository;
  final RecordStore? store;
  final TagSource? tagSource;
  final EventSource? eventSource;
  final DateTime Function()? clock;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String? appVersion;
  String? appAbi;
  bool checking = false;

  @override
  void initState() {
    super.initState();
    _loadVersion();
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

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: <Widget>[
          const SettingsGroupLabel('数据', highlight: true),
          SettingsEntryTile(
            key: const ValueKey<String>('backup-restore-entry'),
            icon: Icons.backup_outlined,
            title: '备份与恢复',
            summary: '导出 · 云端备份 · 换机恢复',
            onTap: () => _open(const BackupPage()),
          ),
          SettingsEntryTile(
            key: const ValueKey<String>('event-manage-entry'),
            icon: Icons.event_outlined,
            title: '事件管理',
            summary: '新建、归档与删除事件',
            onTap: () => _open(EventListPage(
              repository: widget.repository,
              store: widget.store,
              tagSource: widget.tagSource,
              eventSource: widget.eventSource,
              clock: widget.clock,
            )),
          ),
          const SettingsGroupLabel('应用', highlight: true),
          const SizedBox(height: 12),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
            child: Column(
              children: <Widget>[
                Text('观音灵课', style: theme.textTheme.bodyMedium),
                if (appVersion != null) ...<Widget>[
                  const SizedBox(height: 2),
                  InkWell(
                    key: const ValueKey<String>('app-version'),
                    onTap: checking ? null : _checkForUpdate,
                    borderRadius: BorderRadius.circular(99),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            formatVersionLine(appVersion!, appAbi),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (checking)
                            const SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          else
                            Icon(
                              Icons.refresh,
                              size: 14,
                              color: theme.colorScheme.onSurfaceVariant
                                  .withValues(alpha: 0.8),
                            ),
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
                      return Text(
                        '有新版本 v${notice.version}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      );
                    },
                  ),
                  if (kDownloadPageUrl.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    TextButton.icon(
                      onPressed: openDownloadPage,
                      icon: const Icon(Icons.open_in_new, size: 14),
                      label: const Text('在浏览器打开下载页'),
                    ),
                    SelectableText(
                      kDownloadPageUrl,
                      key: const ValueKey<String>('download-page-url'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant
                            .withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
