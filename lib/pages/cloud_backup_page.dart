import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/backup_labels.dart';
import '../data/backup_settings.dart';
import '../data/full_backup_service.dart';
import '../data/restore_flow.dart';
import '../data/webdav_client.dart';
import '../widgets/progress_dialog.dart';

/// 云端备份列表。从备份页的「从 WebDAV 恢复」进来。
///
/// 选中一份之后就在这一页里走完恢复：下载、对照、选方式、确认都在这里，
/// 取消时仍停在列表上，不用重新列目录、重新下载。
class CloudBackupPage extends StatefulWidget {
  const CloudBackupPage({
    super.key,
    required this.settings,
    this.client,
    this.restoreFlow,
  });

  final BackupSettings settings;

  /// 测试里换成假实现；运行时按配置现造一个客户端
  final WebDavApi? client;

  final RestoreFlow? restoreFlow;

  @override
  State<CloudBackupPage> createState() => _CloudBackupPageState();
}

class _CloudBackupPageState extends State<CloudBackupPage> {
  late final WebDavApi api = widget.client ?? WebDavClient(widget.settings);

  /// null 表示还没读到过列表：首屏转圈和「确实为空」要分开
  List<CloudBackupEntry>? entries;
  String? error;
  bool loading = false;
  bool downloading = false;

  /// 长按进入多选后选中的文件；空集合表示不在多选
  final Set<String> selected = <String>{};

  bool get selecting => selected.isNotEmpty;

  RestoreFlow get _flow => widget.restoreFlow ?? RestoreFlow();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final List<CloudBackupEntry> list = await api.listBackups();
      if (!mounted) return;
      setState(() {
        entries = list;
        loading = false;
      });
    } catch (e) {
      debugPrint('读取云端备份列表失败：$e');
      if (!mounted) return;
      setState(() {
        error = e is WebDavException ? e.message : '读取云端备份列表失败，请重试。';
        loading = false;
      });
    }
  }

  /// 下载 → 解码 → 解析 → 交给恢复流程。
  ///
  /// 「下载失败」和「文件读不了」要分开说：前者是网络，后者是文件坏了，
  /// 混成一句「下载失败」会让人一直重试一个已经损坏的文件。
  Future<void> _open(CloudBackupEntry entry) async {
    if (downloading) return;
    setState(() {
      downloading = true;
    });

    FullBackupData? data;
    String? title;
    String? failure;
    try {
      final List<int>? bytes = await runCancellable<List<int>>(
        context,
        '正在下载备份…',
        () => api.download(entry),
      );
      if (bytes == null) return;
      final String content = utf8.decode(bytes);
      data = parseBackupText(content);
    } on WebDavException catch (e) {
      title = '下载失败';
      failure = e.message;
    } on FormatException {
      title = '备份文件无法读取';
      failure = '这份备份不是 UTF-8 编码，可能已经损坏。';
    } on FullBackupException catch (e) {
      title = '备份文件无法读取';
      failure = e.message;
    } catch (e) {
      debugPrint('下载云端备份失败：$e');
      title = '读取失败';
      failure = '读取这份备份时出错了，请稍后再试。';
    } finally {
      if (mounted) {
        setState(() {
          downloading = false;
        });
      }
    }

    if (!mounted) return;
    if (data != null) {
      await _flow.run(context, data: data, sourceLabel: entry.name);
      return;
    }
    await _showMessage(title ?? '读取失败', failure ?? '请稍后再试。');
  }

  void _toggleSelected(String id) {
    setState(() {
      if (!selected.remove(id)) selected.add(id);
    });
  }

  void _selectAll() {
    final List<CloudBackupEntry> list = entries ?? const <CloudBackupEntry>[];
    setState(() {
      if (selected.length == list.length) {
        selected.clear();
      } else {
        selected
          ..clear()
          ..addAll(list.map((CloudBackupEntry entry) => entry.name));
      }
    });
  }

  /// 底栏的「删除所选」：目标从当前勾选集里取，剩下的确认和收尾交给 [_deleteEntries]
  void _deleteSelected() {
    final Set<String> names = Set<String>.of(selected);
    unawaited(_deleteEntries(<CloudBackupEntry>[
      for (final CloudBackupEntry entry in entries ?? const <CloudBackupEntry>[])
        if (names.contains(entry.name)) entry,
    ]));
  }

  /// 多选时的底栏。
  ///
  /// 删除是唯一会毁数据的动作，放在拇指够得着的底栏、写成「删除所选几份」，
  /// 点之前就知道会删掉什么；顶栏只留全选，不再挤两枚看不出意思的图标。
  Widget _deleteBar(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(color: theme.dividerColor, width: 0.5),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: TextButton(
            onPressed: _deleteSelected,
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
              minimumSize: const Size.fromHeight(44),
            ),
            child: Text('删除所选 ${selected.length} 份'),
          ),
        ),
      ),
    );
  }

  /// 单条删除和多选删除共用：先确认，再逐个删，失败的最后一起说。
  ///
  /// [askAgain] 为 false 时只用于重试失败项：那一批用户刚确认过。
  Future<void> _deleteEntries(
    List<CloudBackupEntry> targets, {
    bool askAgain = true,
  }) async {
    if (targets.isEmpty) return;
    final String what =
        targets.length == 1 ? targets.first.name : '${targets.length} 份备份';
    final Color errorColor = Theme.of(context).colorScheme.error;
    bool? confirmed = true;
    if (askAgain) {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: Text(targets.length == 1 ? '删除这份备份？' : '删除这些备份？'),
          scrollable: true,
          content: Text(
            '$what\n\n会从云端永久删除，无法撤销。',
            style: const TextStyle(fontSize: 15, height: 1.5),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              style: TextButton.styleFrom(foregroundColor: errorColor),
              child: const Text('删除'),
            ),
          ],
        ),
      );
    }
    if (confirmed != true || !mounted) return;

    List<CloudBackupEntry> failed = <CloudBackupEntry>[];
    int removed = 0;
    for (final CloudBackupEntry entry in targets) {
      try {
        await runWithProgress<void>(
          context,
          '正在删除 ${targets.length} 份中的第 ${removed + 1} 份…',
          () => api.delete(entry),
        );
        removed++;
      } catch (e) {
        debugPrint('删除云端备份失败：$e');
        failed.add(entry);
      }
    }
    if (!mounted) return;
    setState(() {
      selected.clear();
    });
    await _load();
    if (!mounted) return;
    if (failed.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已删除 $removed 份备份')),
      );
      return;
    }
    final bool? retry = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('有一部分没能删除'),
        scrollable: true,
        content: Text(
          '已删除 $removed 份，还有 ${failed.length} 份没有删掉。'
          '已经删掉的文件找不回来。',
          style: const TextStyle(fontSize: 15, height: 1.5),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext, false);
            },
            child: const Text('知道了'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext, true);
            },
            child: const Text('重试没删掉的'),
          ),
        ],
      ),
    );
    if (retry == true && mounted) {
      await _deleteEntries(failed, askAgain: false);
    }
  }

  Future<void> _showMessage(String title, String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content:
            Text(message, style: const TextStyle(fontSize: 15, height: 1.5)),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
            },
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<CloudBackupEntry>? list = entries;
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        setState(selected.clear);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(selecting ? '已选 ${selected.length} 份' : '云端备份'),
          leading: selecting
              ? IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: '退出多选',
                  onPressed: () {
                    setState(selected.clear);
                  },
                )
              : null,
          actions: <Widget>[
            // 多选时右上角只留一个动作，而且用文字：图标没有提示就猜不出是
            // 全选还是取消，选满后还要靠文案告诉用户点一下会反着来。
            if (selecting)
              TextButton(
                onPressed: _selectAll,
                child: Text(
                  selected.length == (list?.length ?? 0) ? '取消全选' : '全选',
                ),
              )
            else
              IconButton(
                onPressed: loading ? null : _load,
                icon: const Icon(Icons.refresh),
                tooltip: '刷新',
              ),
          ],
        ),
        bottomNavigationBar: selecting ? _deleteBar(context) : null,
        body: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final List<CloudBackupEntry>? list = entries;

    if (loading && list == null) {
      return const Center(child: CircularProgressIndicator());
    }

    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.cloud_off_outlined,
                size: 40,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: 10),
              Text(
                error!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: _load,
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    if (list == null || list.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.cloud_off_outlined,
                size: 40,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: 10),
              Text('云端还没有备份文件', style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                '回备份页点「备份到 WebDAV」，或打开云端自动备份，'
                '下一次检查时会传一份上去。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.tonal(
                onPressed: _load,
                child: const Text('刷新列表'),
              ),
            ],
          ),
        ),
      );
    }

    final bool hasAuto = list.any(
      (CloudBackupEntry entry) =>
          entry.name.startsWith(kAutoBackupFilePrefix),
    );
    return Column(
      children: <Widget>[
        if (hasAuto)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            color: colors.surfaceContainerLow,
            child: Text(
              '标着「自动」的是自动备份，云端保留最近 30 天，超出会自动清理；'
              '手动备份不会被自动删除。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView.separated(
              // 内容不满一屏也要能下拉：用户想刷新时不该先被「没得滚」拦一下
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: list.length,
              separatorBuilder: (BuildContext context, int index) =>
                  const Divider(height: 1),
              itemBuilder: (BuildContext context, int index) {
                final CloudBackupEntry entry = list[index];
                final bool checked = selected.contains(entry.name);
                return ListTile(
                  key: ValueKey<String>('cloud-backup-${entry.name}'),
                  leading: selecting
                      ? Checkbox(
                          value: checked,
                          onChanged: (bool? _) => _toggleSelected(entry.name),
                        )
                      : const Icon(Icons.description_outlined),
                  title: Text(
                    backupEntryTitle(
                      entry.name,
                      entry.modifiedAt?.toLocal(),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${entry.name} · ${formatBackupSize(entry.size)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: selecting
                      ? null
                      : PopupMenuButton<String>(
                          tooltip: '更多',
                          onSelected: (String value) {
                            if (value == 'delete') {
                              unawaited(
                                _deleteEntries(<CloudBackupEntry>[entry]),
                              );
                            }
                          },
                          itemBuilder: (BuildContext context) =>
                              const <PopupMenuEntry<String>>[
                            PopupMenuItem<String>(
                              value: 'delete',
                              child: Text('删除'),
                            ),
                          ],
                        ),
                  onTap: selecting
                      ? () => _toggleSelected(entry.name)
                      : (downloading ? null : () => _open(entry)),
                  onLongPress: selecting
                      ? null
                      : () {
                          setState(() {
                            selected.add(entry.name);
                          });
                        },
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
