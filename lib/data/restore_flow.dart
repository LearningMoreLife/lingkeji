import 'dart:convert';

import 'package:flutter/material.dart';

import '../widgets/action_sheet.dart';
import '../widgets/progress_dialog.dart';
import 'auto_backup.dart';
import 'data_revision.dart';
import 'full_backup_service.dart';
import 'recovery_copy.dart';

/// 两种恢复方式：整体覆盖，或者只把记录并进来。
enum RestoreMode { replace, merge }

/// 从「选中一份备份」到「数据真的换掉」的整套流程。
class RestoreFlow {
  RestoreFlow({
    FullBackupApi? api,
    RecoveryCopyApi? recoveryCopies,
    AutoBackupController? autoBackup,
    this.clock,
  })  : _injectedApi = api,
        _injectedCopies = recoveryCopies,
        _injectedAuto = autoBackup;

  final FullBackupApi? _injectedApi;
  final RecoveryCopyApi? _injectedCopies;
  final AutoBackupController? _injectedAuto;
  final DateTime Function()? clock;

  FullBackupApi get _api => _injectedApi ?? FullBackupService.instance;

  RecoveryCopyApi get _copies =>
      _injectedCopies ?? const RecoveryCopyStore();

  AutoBackupController get _auto =>
      _injectedAuto ?? AutoBackupController.instance;

  DateTime get _now => (clock ?? DateTime.now)();

  /// 跑一遍恢复。返回 true 表示数据确实变了，页面已经被带回首页。
  Future<bool> run(
    BuildContext context, {
    required FullBackupData data,
    required String sourceLabel,
  }) async {
    final BackupSummary backup = data.summary;
    final BackupSummary? current = await _loadCurrentSummary();
    if (!context.mounted) return false;

    final RestoreMode? mode = await _chooseMode(
      context,
      backup: backup,
      current: current,
      sourceLabel: sourceLabel,
    );
    if (mode == null || !context.mounted) return false;
    switch (mode) {
      case RestoreMode.merge:
        return _merge(context, data);
      case RestoreMode.replace:
        return _replace(context, data, backup, current);
    }
  }

  Future<BackupSummary?> _loadCurrentSummary() async {
    try {
      return await _api.currentSummary();
    } catch (e) {
      debugPrint('读取本机数据概况失败：$e');
      return null;
    }
  }

  Future<RestoreMode?> _chooseMode(
    BuildContext context, {
    required BackupSummary backup,
    required BackupSummary? current,
    required String sourceLabel,
  }) {
    return showActionSheet<RestoreMode>(
      context,
      (BuildContext sheetContext) => ActionSheet(
        title: '恢复这份备份',
        hint: '$sourceLabel\n备份时间 ${backup.exportedAtLabel}',
        body: _comparison(context, current: current, backup: backup),
        actions: <Widget>[
          ListTile(
            leading: const Icon(Icons.restore),
            title: const Text('覆盖恢复'),
            subtitle: const Text('用这份备份替换本机全部数据，会先保存当前数据的副本'),
            onTap: () => Navigator.pop(sheetContext, RestoreMode.replace),
          ),
          ListTile(
            leading: const Icon(Icons.playlist_add),
            title: const Text('只导入记录'),
            subtitle: const Text('只追加记录、标签和事件，WebDAV 与自动备份设置不动'),
            onTap: () => Navigator.pop(sheetContext, RestoreMode.merge),
          ),
        ],
      ),
    );
  }

  Widget _comparison(
    BuildContext context, {
    required BackupSummary? current,
    required BackupSummary backup,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _comparisonSide(theme, '当前手机', current, muted: true),
          Divider(height: 18, color: colors.outlineVariant),
          _comparisonSide(theme, '这份备份', backup, muted: false),
        ],
      ),
    );
  }

  Widget _comparisonSide(
    ThemeData theme,
    String label,
    BackupSummary? summary, {
    required bool muted,
  }) {
    final ColorScheme colors = theme.colorScheme;
    final TextStyle labelStyle = theme.textTheme.bodySmall?.copyWith(
          color: colors.onSurfaceVariant,
        ) ??
        const TextStyle(fontSize: 12);
    final TextStyle valueStyle = theme.textTheme.bodyMedium?.copyWith(
          height: 1.5,
          color: muted ? colors.onSurfaceVariant : colors.onSurface,
        ) ??
        const TextStyle(fontSize: 14, height: 1.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: labelStyle),
        const SizedBox(height: 2),
        if (summary == null)
          Text('没能读取本机数据', style: valueStyle)
        else
          Text(
            '记录 ${summary.records} · 标签 ${summary.tags} · '
            '事件 ${summary.events}',
            style: valueStyle,
          ),
      ],
    );
  }

  Future<bool> _replace(
    BuildContext context,
    FullBackupData data,
    BackupSummary backup,
    BackupSummary? current,
  ) async {
    final bool? confirmed = await _confirmReplace(context, current, backup);
    if (confirmed != true || !context.mounted) return false;

    RecoveryCopyPlacement? copy;
    try {
      copy = await _saveCurrentDataCopy(context);
    } catch (e) {
      debugPrint('恢复前保存副本失败：$e');
      if (!context.mounted) return false;
      final bool? goOn = await _confirmWithoutCopy(context, e);
      if (goOn != true || !context.mounted) return false;
    }
    if (!context.mounted) return false;

    final RestoreResult result;
    try {
      _auto.suspend();
      try {
        result = await runWithProgress<RestoreResult>(
          context,
          '正在恢复…',
          () => _api.restoreReplace(data),
        );
      } finally {
        _auto.resume();
      }
    } catch (e) {
      debugPrint('覆盖恢复失败：$e');
      if (!context.mounted) return false;
      await _showMessage(
        context,
        '恢复失败',
        _messageOf(e, '恢复失败，本机数据没有改动。'),
      );
      return false;
    }

    // 数据已经换掉了：通知一直挂着的首页重新加载记录与内容包开关
    bumpDataRevision();
    if (!context.mounted) return false;
    await _showReplaceDone(context, result, copy);
    if (!context.mounted) return false;
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    return true;
  }

  Future<bool?> _confirmReplace(
    BuildContext context,
    BackupSummary? current,
    BackupSummary backup,
  ) {
    final Color errorColor = Theme.of(context).colorScheme.error;
    return showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('覆盖恢复？'),
        scrollable: true,
        content: Text(
          '这份备份：${backup.fullContentLabel}\n'
          '当前手机：${current?.fullContentLabel ?? '没能读取'}\n\n'
          '恢复后，手机上的记录、标签、事件和显示设置会被替换成'
          '备份里的内容，无法撤销。\n'
          'WebDAV 连接和自动备份设置保留在本机，不受影响。',
          style: const TextStyle(fontSize: 15, height: 1.5),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: errorColor),
            child: const Text('覆盖并恢复'),
          ),
        ],
      ),
    );
  }

  Future<RecoveryCopyPlacement> _saveCurrentDataCopy(
    BuildContext context,
  ) async {
    final FullBackupData currentData = await runWithProgress<FullBackupData>(
      context,
      '正在保存当前数据…',
      () => _api.collect(),
    );
    final List<int> bytes = utf8.encode(currentData.toJson());
    final String fileName = recoveryCopyFileName(_now);
    if (!context.mounted) {
      throw const RecoveryCopyException('页面已经关闭，没有保存副本。');
    }
    return runWithProgress<RecoveryCopyPlacement>(
      context,
      '正在保存副本…',
      () => _copies.write(fileName, bytes),
    );
  }

  Future<bool?> _confirmWithoutCopy(BuildContext context, Object error) {
    final Color errorColor = Theme.of(context).colorScheme.error;
    return showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('没能保存当前数据的副本'),
        scrollable: true,
        content: Text(
          '${_messageOf(error, '写备份文件时出错了。')}\n\n'
          '现在恢复的话，本机现有数据会被直接替换，而且找不回来。'
          '可以先取消，腾出空间后再试。',
          style: const TextStyle(fontSize: 15, height: 1.5),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: errorColor),
            child: const Text('仍然继续'),
          ),
        ],
      ),
    );
  }

  Future<bool> _merge(BuildContext context, FullBackupData data) async {
    final BackupMergeResult result;
    try {
      _auto.suspend();
      try {
        result = await runWithProgress<BackupMergeResult>(
          context,
          '正在导入…',
          () => _api.mergeRecords(data),
        );
      } finally {
        _auto.resume();
      }
    } catch (e) {
      debugPrint('导入记录失败：$e');
      if (!context.mounted) return false;
      await _showMessage(
        context,
        '导入失败',
        _messageOf(e, '导入记录失败，本机数据没有改动。'),
      );
      return false;
    }

    // 只导入也要刷新：新记录/标签/事件已经写进库里了
    bumpDataRevision();
    if (!context.mounted) return false;
    await _showMergeDone(context, result);
    if (!context.mounted) return false;
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    return true;
  }

  Future<void> _showReplaceDone(
    BuildContext context,
    RestoreResult result,
    RecoveryCopyPlacement? copy,
  ) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('恢复完成'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '已恢复 ${result.records} 条记录、${result.tags} 个标签、'
              '${result.events} 个事件。将回到首页重新加载数据。',
              style: const TextStyle(fontSize: 15, height: 1.5),
            ),
            if (copy != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                copy.isPrivate
                    ? '恢复前的数据保存在应用内，卸载 App 或清除应用数据后会一起'
                        '消失；要长期保留，请先把它拷出来。'
                    : '恢复前的数据已另存为 ${copy.fileName}，'
                        '在本机备份列表里可以找回来。',
                style: const TextStyle(fontSize: 13, height: 1.5),
              ),
            ],
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('回到首页'),
          ),
        ],
      ),
    );
  }

  Future<void> _showMergeDone(
    BuildContext context,
    BackupMergeResult result,
  ) {
    final ThemeData theme = Theme.of(context);
    final TextStyle hintStyle = TextStyle(
      fontSize: 13,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('导入完成'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '新增 ${result.imported} 条记录',
              style: const TextStyle(fontSize: 16),
            ),
            if (result.createdTags > 0 || result.createdEvents > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '新建标签 ${result.createdTags} 个、'
                  '事件 ${result.createdEvents} 个',
                  style: hintStyle,
                ),
              ),
            if (result.duplicates > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '跳过重复记录 ${result.duplicates} 条',
                  style: hintStyle,
                ),
              ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('回到首页'),
          ),
        ],
      ),
    );
  }

  Future<void> _showMessage(
    BuildContext context,
    String title,
    String message,
  ) {
    return showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content:
            Text(message, style: const TextStyle(fontSize: 15, height: 1.5)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  String _messageOf(Object error, String fallback) {
    if (error is FullBackupException) return error.message;
    if (error is RecoveryCopyException) return error.message;
    return fallback;
  }
}
