import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../data/backup_service.dart';
import '../data/record_db.dart';
import '../utils/date_time_format.dart';
import 'app_card.dart';

/// 打开「备份与恢复」底部面板。恢复成功后返回 true，调用方据此刷新列表。
Future<bool?> showBackupSheet(
  BuildContext context, {
  RecordStore? store,
  BackupService? service,
  BackupFileIo? fileIo,
  DateTime Function()? clock,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    showDragHandle: false,
    builder: (BuildContext sheetContext) => BackupSheet(
      store: store,
      service: service,
      fileIo: fileIo,
      clock: clock,
    ),
  );
}

class BackupSheet extends StatefulWidget {
  const BackupSheet({
    super.key,
    this.store,
    this.service,
    this.fileIo,
    this.clock,
  });

  final RecordStore? store;
  final BackupService? service;
  final BackupFileIo? fileIo;
  final DateTime Function()? clock;

  @override
  State<BackupSheet> createState() => _BackupSheetState();
}

class _BackupSheetState extends State<BackupSheet> {
  bool _busy = false;
  String? _message;
  bool _isError = false;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  BackupFileIo get _fileIo => widget.fileIo ?? const SystemBackupFileIo();

  BackupService get _service => widget.service ??
      BackupService(store: widget.store ?? RecordDb.instance, clock: widget.clock);

  RecordStore get _store => widget.store ?? RecordDb.instance;

  void _setMessage(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _isError = error;
    });
  }

  Future<void> _export() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final DateTime now = _now();
      final records = await _store.queryAll();
      final String content = _service.buildJson(records, exportedAt: now);
      final String fileName = backupFileName(now);
      final bool saved = await _fileIo.saveJson(fileName, content);
      if (!mounted) return;
      if (saved) {
        _setMessage('已导出 ${records.length} 条记录：$fileName');
      } else {
        _setMessage('已取消导出，记录没有变化。');
      }
    } on BackupException catch (error) {
      _setMessage(error.message, error: true);
    } catch (_) {
      _setMessage('导出失败，请稍后再试。', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickAndRestore() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final String? text = await _fileIo.pickJsonText();
      if (!mounted) return;
      if (text == null) {
        _setMessage('已取消选择备份文件，本机记录没有改动。');
        return;
      }
      // 完整校验通过之前不读取也不修改数据库
      final BackupData data = _service.parseJson(text);
      int currentCount;
      try {
        currentCount = await _store.count();
      } catch (_) {
        _setMessage('读取本机记录失败，本机记录没有改动。', error: true);
        return;
      }
      if (!mounted) return;
      setState(() => _busy = false);
      final bool? confirmed = await _showPreview(data, currentCount);
      if (confirmed != true || !mounted) {
        _setMessage('已取消恢复，本机记录没有改动。');
        return;
      }
      setState(() => _busy = true);
      final int restored = await _service.restore(data);
      if (!mounted) return;
      if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
      Navigator.of(context).pop(true);
      debugPrint('备份恢复成功：$restored 条');
    } on BackupException catch (error) {
      _setMessage(error.message, error: true);
    } catch (_) {
      _setMessage('恢复失败，本机记录没有改动。', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _showPreview(BackupData data, int currentCount) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool emptyOverwrite = data.records.isEmpty && currentCount > 0;
    return showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('恢复备份'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _PreviewRow(label: '备份时间', value: formatRecordTime(data.exportedAt)),
              const SizedBox(height: 8),
              _PreviewRow(label: '备份记录', value: '${data.records.length} 条'),
              const SizedBox(height: 8),
              _PreviewRow(label: '当前记录', value: '$currentCount 条'),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.errorContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  emptyOverwrite
                      ? '这份备份没有任何记录。确认恢复后，将清空当前全部 $currentCount 条记录，且无法撤销。'
                      : '恢复会替换当前全部记录，且无法撤销。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onErrorContainer,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              key: const ValueKey<String>('restore-cancel'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              key: const ValueKey<String>('restore-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: colors.error,
                backgroundColor: colors.error.withValues(alpha: 0.08),
              ),
              child: const Text('确认覆盖恢复'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return PopScope(
      canPop: !_busy,
      child: SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '备份与恢复',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('backup-close'),
                  tooltip: '关闭',
                  onPressed: _busy ? null : () => Navigator.of(context).pop(false),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '备份文件包含全部记录与应验状态；内置灵课资料随安装包提供，不需要备份。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 14),
            LingkeCard(
              shadow: false,
              color: LingkeSurface.block(colors),
              child: Column(
                children: <Widget>[
                  ListTile(
                    key: const ValueKey<String>('backup-export'),
                    enabled: !_busy,
                    leading: const Icon(Icons.ios_share),
                    title: const Text('导出备份'),
                    subtitle: const Text('通过系统文件选择器保存 JSON 文件'),
                    onTap: _export,
                  ),
                  Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
                  ListTile(
                    key: const ValueKey<String>('backup-restore'),
                    enabled: !_busy,
                    leading: const Icon(Icons.file_open_outlined),
                    title: const Text('从备份文件恢复'),
                    subtitle: const Text('校验备份内容、预览并确认后覆盖当前记录'),
                    onTap: _pickAndRestore,
                  ),
                ],
              ),
            ),
            if (_busy) ...<Widget>[
              const SizedBox(height: 14),
              const LinearProgressIndicator(),
            ],
            if (_message != null) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                _message!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: _isError ? colors.error : colors.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
          ],
        ),
      ),
      ),
    );
  }
}

class _PreviewRow extends StatelessWidget {
  const _PreviewRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Row(
      children: <Widget>[
        SizedBox(
          width: 76,
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
