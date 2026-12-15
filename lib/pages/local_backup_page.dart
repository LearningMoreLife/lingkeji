import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/backup_io.dart';
import '../data/backup_labels.dart';
import '../data/full_backup_service.dart';
import '../data/local_backup_store.dart';
import '../data/recovery_copy.dart';
import '../data/restore_flow.dart';
import '../widgets/progress_dialog.dart';

/// 本机备份列表。从备份页的「恢复本机备份」进来。
///
/// 选中一份之后，对照、恢复方式、确认和“恢复前先存一份”都在这里完成：
/// 用户比较两份文件、临时改主意时，都还停在原来那一屏，不用重新进列表。
class LocalBackupPage extends StatefulWidget {
  const LocalBackupPage({
    super.key,
    required this.store,
    this.recoveryCopies,
    this.restoreFlow,
    this.pickBackupFile,
    this.shareBackup,
  });

  final LocalBackupApi store;

  /// 应用内兜底副本的读取；不传就用真实实现（测试里读不到会当空）
  final RecoveryCopyApi? recoveryCopies;

  final RestoreFlow? restoreFlow;

  /// 选择其他位置的备份文件；测试里换成固定返回
  final Future<PlatformFile?> Function()? pickBackupFile;

  /// 把已有备份交给分享面板；测试里换成捕获参数
  final Future<void> Function(String fileName, String content)? shareBackup;

  @override
  State<LocalBackupPage> createState() => _LocalBackupPageState();
}

class _LocalBackupPageState extends State<LocalBackupPage> {
  /// null 表示还没读到过列表：首屏转圈和「确实为空」要分开
  List<LocalBackupEntry>? entries;

  /// 应用内兜底副本；读不到就当没有，不能因此让整页报错
  List<LocalBackupEntry> privateEntries = const <LocalBackupEntry>[];

  String folder = 'Download/观音备份';
  String? error;
  bool loading = false;
  bool opening = false;

  /// 是否已经拿到这个文件夹的读取授权（卸载重装后需要一次）
  bool folderAccess = false;

  /// 长按进入多选后选中的文件 id；空集合表示不在多选
  final Set<String> selected = <String>{};

  bool get selecting => selected.isNotEmpty;

  RecoveryCopyApi get _copies =>
      widget.recoveryCopies ?? const RecoveryCopyStore();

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
      final String label = await widget.store.folderLabel();
      final bool access = await widget.store.hasFolderAccess();
      // Android 9 及以下：清除数据会把存储权限收回，没有它列目录只会安静地
      // 返回空。用户已经主动打开这个页面了，就在这里把权限要回来。
      if (await widget.store.needsStoragePermission()) {
        await widget.store.requestStoragePermission();
      }
      final List<LocalBackupEntry> list = await widget.store.list();
      final List<LocalBackupEntry> privateList = await _copies.listPrivate();
      if (!mounted) return;
      setState(() {
        folder = label;
        folderAccess = access;
        entries = list;
        privateEntries = privateList;
        loading = false;
      });
    } catch (e) {
      debugPrint('读取本机备份列表失败：$e');
      if (!mounted) return;
      setState(() {
        error =
            e is LocalBackupException ? e.message : '读取本机备份列表失败，请重试。';
        loading = false;
      });
    }
  }

  /// 打开系统文件夹选择器，把备份目录的访问权要到手。
  ///
  /// 这是「重装或清除数据后旧备份不见了」的解法：Android 把 Download 里
  /// 的文件归属给写入它的那次安装，重装后普通查询看不到，只能由用户在
  /// 系统里授权这个文件夹。授权以后列表、读取、删除、分享都会自动改走
  /// SAF，和是不是本 App 写的文件无关。
  Future<void> _grantFolder() async {
    if (opening) return;
    setState(() {
      opening = true;
    });

    bool granted = false;
    String? failure;
    try {
      granted = await widget.store.requestFolderAccess();
    } on LocalBackupException catch (e) {
      failure = e.message;
    } catch (e) {
      debugPrint('授权备份文件夹失败：$e');
      failure = '打开系统文件夹选择器时出错了，请稍后再试。';
    } finally {
      if (mounted) {
        setState(() {
          opening = false;
        });
      }
    }

    if (!mounted) return;
    if (granted) {
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已授权，能看到这个文件夹里的备份了')),
      );
      return;
    }
    // 用户只是关掉了选择器：不用再弹一个框拦他
    if (failure != null) await _showMessage('没能授权', failure);
  }

  /// 打开一份列表里的备份：读 → 解码 → 解析 → 交给恢复流程。
  Future<void> _open(
    LocalBackupEntry entry, {
    required Future<List<int>> Function() read,
  }) async {
    if (opening) return;
    setState(() {
      opening = true;
    });

    FullBackupData? data;
    String? failure;
    try {
      final List<int>? bytes = await runCancellable<List<int>>(
        context,
        '正在读取备份…',
        read,
      );
      if (bytes == null) return;
      final String content = utf8.decode(bytes);
      data = parseBackupText(content);
    } on FormatException {
      failure = '这个文件不是 UTF-8 编码的备份。';
    } on LocalBackupException catch (e) {
      failure = e.message;
    } on RecoveryCopyException catch (e) {
      failure = e.message;
    } on FullBackupException catch (e) {
      failure = e.message;
    } catch (e) {
      debugPrint('读取本机备份失败：$e');
      failure = '读取备份文件时出错了，请稍后再试。';
    } finally {
      if (mounted) {
        setState(() {
          opening = false;
        });
      }
    }

    if (!mounted) return;
    if (data != null) {
      await _flow.run(
        context,
        data: data,
        sourceLabel: entry.name,
      );
      return;
    }
    await _showMessage('无法读取', failure ?? '请稍后再试。');
  }

  /// 从手机任意目录挑一份 .json：列表里的「选择其他位置」用这个
  Future<void> _openFromFile() async {
    if (opening) return;
    final PlatformFile? file =
        await (widget.pickBackupFile ?? pickBackupFile)();
    if (file == null || !mounted) return;

    setState(() {
      opening = true;
    });
    FullBackupData? data;
    String? failure;
    try {
      final String content = utf8.decode(await file.readAsBytes());
      data = parseBackupText(content);
    } on FormatException {
      failure = '这个文件不是 UTF-8 编码的备份。';
    } on FullBackupException catch (e) {
      failure = e.message;
    } catch (e) {
      debugPrint('读取备份文件失败：$e');
      failure = '读取备份文件时出错了，请稍后再试。';
    } finally {
      if (mounted) {
        setState(() {
          opening = false;
        });
      }
    }

    if (!mounted) return;
    if (data != null) {
      await _flow.run(context, data: data, sourceLabel: file.name);
      return;
    }
    await _showMessage('无法读取', failure ?? '请稍后再试。');
  }

  /// 分享一份已经存在的备份：用户想把文件放到别处，不必离开 App 去找
  Future<void> _share(
    LocalBackupEntry entry, {
    required Future<List<int>> Function() read,
  }) async {
    try {
      final List<int>? bytes = await runCancellable<List<int>>(
        context,
        '正在准备分享…',
        read,
      );
      if (bytes == null) return;
      await (widget.shareBackup ?? shareBackupFile)(
        entry.name,
        utf8.decode(bytes),
      );
    } on FormatException {
      if (!mounted) return;
      await _showMessage('无法分享', '这个文件不是 UTF-8 编码的备份。');
    } on LocalBackupException catch (e) {
      if (!mounted) return;
      await _showMessage('无法分享', e.message);
    } on RecoveryCopyException catch (e) {
      if (!mounted) return;
      await _showMessage('无法分享', e.message);
    } catch (e) {
      debugPrint('分享备份失败：$e');
      if (!mounted) return;
      await _showMessage('无法分享', '读取备份文件时出错了，请稍后再试。');
    }
  }

  void _toggleSelected(String id) {
    setState(() {
      if (!selected.remove(id)) selected.add(id);
    });
  }

  void _selectAll() {
    final List<LocalBackupEntry> list = entries ?? const <LocalBackupEntry>[];
    setState(() {
      if (selected.length == list.length) {
        selected.clear();
      } else {
        selected
          ..clear()
          ..addAll(list.map((LocalBackupEntry entry) => entry.id));
      }
    });
  }

  /// 底栏的「删除所选」：目标从当前勾选集里取，剩下的确认和收尾交给 [_deleteEntries]
  void _deleteSelected() {
    final Set<String> ids = Set<String>.of(selected);
    unawaited(_deleteEntries(<LocalBackupEntry>[
      for (final LocalBackupEntry entry in entries ?? const <LocalBackupEntry>[])
        if (ids.contains(entry.id)) entry,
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

  /// 单条删除和多选删除共用：先确认，再逐个删，失败的留下说明。
  ///
  /// [askAgain] 为重试失败项时为 false：那一批用户刚确认过，不该再问一遍。
  Future<void> _deleteEntries(
    List<LocalBackupEntry> targets, {
    bool askAgain = true,
  }) async {
    if (targets.isEmpty) return;
    final String what = targets.length == 1
        ? targets.first.name
        : '${targets.length} 份备份';
    final Color errorColor = Theme.of(context).colorScheme.error;
    bool? confirmed = true;
    if (askAgain) {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: Text(targets.length == 1 ? '删除这份备份？' : '删除这些备份？'),
          scrollable: true,
          content: Text(
            '$what\n\n会从手机的 $folder 里永久删除，无法撤销。',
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

    List<LocalBackupEntry> failed = <LocalBackupEntry>[];
    int removed = 0;
    for (final LocalBackupEntry entry in targets) {
      try {
        await widget.store.delete(entry);
        removed++;
      } catch (e) {
        debugPrint('删除本机备份失败：$e');
        failed.add(entry);
      }
    }
    if (!mounted) return;
    setState(() {
      selected.clear();
    });
    await _load();
    if (!mounted || failed.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已删除 $removed 份备份')),
        );
      }
      return;
    }
    await _showPartialFailure(removed: removed, failed: failed);
  }

  /// 部分失败要说清「删掉了几份、还剩几份」，并只对没删掉的再试一次
  Future<void> _showPartialFailure({
    required int removed,
    required List<LocalBackupEntry> failed,
  }) async {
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

  /// 应用内副本只能单独删：它不在公共目录里，也不参与多选
  Future<void> _deletePrivate(LocalBackupEntry entry) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('删除这份应用内副本？'),
        scrollable: true,
        content: Text(
          '${entry.name}\n\n它只在应用内，删掉后无法恢复。',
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
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _copies.deletePrivate(entry);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已删除这份副本')),
      );
    } catch (e) {
      debugPrint('删除应用内副本失败：$e');
      if (!mounted) return;
      await _showMessage(
        '删除失败',
        e is RecoveryCopyException ? e.message : '删除这份副本时出错了，请稍后再试。',
      );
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

  /// 大小和文件名放在副标题：日期在主标题，不会在结尾被省略掉
  String _subtitleOf(LocalBackupEntry entry) =>
      '${entry.name} · ${formatBackupSize(entry.size)}';

  String _titleOf(LocalBackupEntry entry) =>
      backupEntryTitle(entry.name, entry.modifiedAt?.toLocal());

  @override
  Widget build(BuildContext context) {
    final List<LocalBackupEntry>? list = entries;
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        setState(selected.clear);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(selecting ? '已选 ${selected.length} 份' : '本机备份'),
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
    final List<LocalBackupEntry>? list = entries;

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
                Icons.folder_off_outlined,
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
                key: const ValueKey<String>('local-backup-retry'),
                onPressed: _load,
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    final List<Widget> children = <Widget>[
      Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        color: colors.surfaceContainerLow,
        child: Row(
          children: <Widget>[
            Icon(Icons.folder_open_outlined, size: 18, color: colors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '文件夹：$folder',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            if (folderAccess) ...<Widget>[
              const SizedBox(width: 8),
              Icon(Icons.verified_outlined, size: 15, color: colors.primary),
              const SizedBox(width: 3),
              Text(
                '已授权',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.primary,
                ),
              ),
            ],
          ],
        ),
      ),
    ];

    if (privateEntries.isNotEmpty) {
      children.addAll(<Widget>[
        _sectionHeader(
          context,
          '应用内副本',
          '保存当前数据时没能写进手机目录，只能留在应用内；卸载 App 或清除数据后会一起消失',
        ),
        for (final LocalBackupEntry entry in privateEntries)
          _privateTile(context, entry),
      ]);
    }

    if (list == null || list.isEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 36, 24, 16),
          child: Column(
            children: <Widget>[
              Icon(
                Icons.folder_off_outlined,
                size: 40,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: 10),
              Text('这里还没有备份文件', style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                '打开「自动备份到本机」，或在备份页点「备份到本机」；'
                '也可以从其他位置选一份。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
      // 空列表时最容易遇到「文件其实还在，只是被系统藏起来」：入口就放在
      // 这里，没有这一步授权，用户会以为备份丢了。
      if (!folderAccess) {
        children.add(_grantFolderTile(context));
      }
    } else {
      for (final LocalBackupEntry entry in list) {
        children.add(_publicTile(context, entry));
      }
    }

    children.add(
      ListTile(
        key: const ValueKey<String>('local-backup-choose-file'),
        leading: const Icon(Icons.upload_file_outlined),
        title: const Text('选择其他位置的文件'),
        subtitle: const Text('从手机任意目录里选一份 .json 备份'),
        onTap: opening ? null : _openFromFile,
      ),
    );
    children.add(
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        child: Text(
          '自动备份在手机上保留 180 天，超出会自动清理；手动备份不会被自动删除。'
          '备份没有加密，里面有你的问题和备注。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
            height: 1.5,
          ),
        ),
      ),
    );

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: children,
      ),
    );
  }

  /// 找回旧备份的入口：系统把文件归属给上一次安装，列表就看不到它们。
  /// 这里把「为什么」和「怎么做」一次说清：用户要在系统选择器里选到
  /// Download/观音备份，再点「使用此文件夹」，少一步都拿不到授权。
  Widget _grantFolderTile(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final TextStyle bodyStyle = theme.textTheme.bodySmall?.copyWith(
          color: colors.onPrimaryContainer,
          height: 1.45,
        ) ??
        const TextStyle(fontSize: 12, height: 1.45);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Container(
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: colors.primary,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    Icons.folder_shared_outlined,
                    size: 20,
                    color: colors.onPrimary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '看不到以前的备份？',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: colors.onPrimaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '卸载重装或清除数据后，系统可能不再让本应用读取旧备份——'
                        '文件其实还在 $folder 里。',
                        style: bodyStyle,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '① 点下面的按钮\n'
              '② 在系统里选中 $folder\n'
              '③ 点「使用此文件夹」并允许',
              style: bodyStyle,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey<String>('local-backup-grant-folder'),
              onPressed: opening ? null : _grantFolder,
              icon: const Icon(Icons.folder_shared_outlined, size: 18),
              label: const Text('授权访问备份文件夹'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(
    BuildContext context,
    String title,
    String description,
  ) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _publicTile(BuildContext context, LocalBackupEntry entry) {
    final bool checked = selected.contains(entry.id);
    final bool isRecovery = entry.name.startsWith(kRecoveryCopyFilePrefix);
    return ListTile(
      key: ValueKey<String>('local-backup-${entry.name}'),
      leading: selecting
          ? Checkbox(
              value: checked,
              onChanged: (bool? _) => _toggleSelected(entry.id),
            )
          : Icon(
              isRecovery
                  ? Icons.history_toggle_off
                  : Icons.description_outlined,
            ),
      title: Text(
        _titleOf(entry),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        _subtitleOf(entry),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: selecting
          ? null
          : PopupMenuButton<String>(
              tooltip: '更多',
              onSelected: (String value) {
                if (value == 'delete') {
                  unawaited(_deleteEntries(<LocalBackupEntry>[entry]));
                }
                if (value == 'share') {
                  unawaited(
                    _share(entry, read: () => widget.store.read(entry)),
                  );
                }
              },
              itemBuilder: (BuildContext context) =>
                  const <PopupMenuEntry<String>>[
                PopupMenuItem<String>(
                  value: 'share',
                  child: Text('分享这份备份'),
                ),
                PopupMenuItem<String>(
                  value: 'delete',
                  child: Text('删除'),
                ),
              ],
            ),
      onTap: selecting
          ? () => _toggleSelected(entry.id)
          : (opening
              ? null
              : () => _open(
                    entry,
                    read: () => widget.store.read(entry),
                  )),
      onLongPress: selecting
          ? null
          : () {
              setState(() {
                selected.add(entry.id);
              });
            },
    );
  }

  Widget _privateTile(BuildContext context, LocalBackupEntry entry) {
    return ListTile(
      key: ValueKey<String>('local-backup-private-${entry.name}'),
      leading: const Icon(Icons.smartphone_outlined),
      title: Text(
        _titleOf(entry),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        _subtitleOf(entry),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: PopupMenuButton<String>(
        tooltip: '更多',
        onSelected: (String value) {
          if (value == 'delete') {
            unawaited(_deletePrivate(entry));
          }
        },
        itemBuilder: (BuildContext context) => const <PopupMenuEntry<String>>[
          PopupMenuItem<String>(
            value: 'delete',
            child: Text('删除'),
          ),
        ],
      ),
      onTap: opening
          ? null
          : () => _open(entry, read: () => _copies.readPrivate(entry)),
    );
  }
}
