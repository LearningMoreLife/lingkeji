import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../app_theme.dart';
import '../data/auto_backup.dart';
import '../data/backup_io.dart';
import '../data/backup_settings.dart';
import '../data/full_backup_service.dart';
import '../data/local_backup_store.dart';
import '../data/recovery_copy.dart';
import '../data/restore_flow.dart';
import '../data/webdav_client.dart';
import '../utils/date_time_format.dart';
import '../widgets/app_card.dart';
import '../widgets/inline_error_banner.dart';
import '../widgets/progress_dialog.dart';
import 'cloud_backup_page.dart';
import 'local_backup_page.dart';
import 'webdav_settings_page.dart';

/// 备份与恢复页。从设置页「数据」分组进来。
///
/// 页面按用户的三个念头组织：现在存一份、找回数据、它有没有在帮我存。
/// 自动备份的设置和状态放在最后一组，因为它解释的是“后台在做什么”，
/// 而不是一个需要用户每次都执行的动作用。
class BackupPage extends StatefulWidget {
  const BackupPage({
    super.key,
    this.service,
    this.loadSettings,
    this.loadAppVersion,
    this.shareBackup,
    this.autoBackupStore,
    this.localStore,
    this.autoBackup,
    this.recoveryCopies,
    this.restoreFlow,
  });

  /// 数据层入口；测试里换成假实现，不碰真实数据库
  final FullBackupApi? service;

  /// 读 WebDAV 配置；测试里换成固定返回
  final Future<BackupSettings> Function()? loadSettings;

  /// 读安装包版本，写进备份文件；读不到返回空串
  final Future<String> Function()? loadAppVersion;

  /// 把备份交给分享面板；测试里换成捕获参数
  final Future<void> Function(String fileName, String content)? shareBackup;

  /// 自动备份的开关与结果；测试里换成内存实现
  final AutoBackupStore? autoBackupStore;

  /// 本机备份文件读写；测试里换成内存实现
  final LocalBackupApi? localStore;

  /// 打开开关后立刻备一份，用同一个调度器；测试里换成假实现
  final AutoBackupController? autoBackup;

  /// 恢复前副本；只在本机列表里用得到，测试里换假实现
  final RecoveryCopyApi? recoveryCopies;

  /// 列表页里的恢复流程；测试里换假实现
  final RestoreFlow? restoreFlow;

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  BackupSettings? settings;
  BackupSummary? summary;
  AutoBackupSettings? autoSettings;
  AutoBackupStatus? autoStatus;

  /// 首次读配置和概况期间为 true；这时不让点，免得用户对着空页面操作
  bool loading = true;

  /// 读失败时的那句话，页面顶部显示错误条，其它部分照常可见
  String? loadError;

  /// 有备份、分享、恢复之类的动作在跑：按钮全部禁用，避免重复提交
  bool busy = false;

  FullBackupApi get _api => widget.service ?? FullBackupService.instance;

  AutoBackupStore get _autoStore =>
      widget.autoBackupStore ?? const AutoBackupSettingStore();

  LocalBackupApi get _localStore =>
      widget.localStore ?? const LocalBackupStore();

  AutoBackupController get _autoController =>
      widget.autoBackup ?? AutoBackupController.instance;

  bool get _actionsEnabled => !busy && !loading;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// 并行读配置和本机概况。
  ///
  /// 两个读取互不依赖，一个失败不影响另一个的结果展示：比如库读不出来，
  /// 用户仍然能看到「没配 WebDAV」，只是统计数据缺了一行。
  Future<void> _load() async {
    setState(() {
      loading = true;
      loadError = null;
    });

    final Future<BackupSettings> settingsFuture =
        (widget.loadSettings ?? loadBackupSettings)();
    final Future<BackupSummary> summaryFuture = _api.currentSummary();
    final Future<AutoBackupSettings> autoSettingsFuture = _autoStore
        .loadSettings();
    final Future<AutoBackupStatus> autoStatusFuture = _autoStore.loadStatus();

    BackupSettings? nextSettings;
    BackupSummary? nextSummary;
    AutoBackupSettings? nextAutoSettings;
    AutoBackupStatus? nextAutoStatus;
    String? error;

    try {
      nextSettings = await settingsFuture;
    } catch (e) {
      debugPrint('读取 WebDAV 配置失败：$e');
      error = _messageOf(e, '读取备份配置失败，请重试。');
    }
    try {
      nextSummary = await summaryFuture;
    } catch (e) {
      debugPrint('读取本机数据概况失败：$e');
      error ??= _messageOf(e, '读取本机数据概况失败，请重试。');
    }
    try {
      nextAutoSettings = await autoSettingsFuture;
      nextAutoStatus = await autoStatusFuture;
    } catch (e) {
      debugPrint('读取自动备份设置失败：$e');
      error ??= '读取自动备份设置失败，请重试。';
    }

    if (!mounted) return;
    setState(() {
      settings = nextSettings;
      summary = nextSummary;
      autoSettings = nextAutoSettings;
      autoStatus = nextAutoStatus;
      loadError = error;
      loading = false;
    });
  }

  /// 只重读自动备份的开关与结果：手动备份完、切换开关后都要刷新那一行
  Future<void> _reloadAutoBackupState() async {
    try {
      final AutoBackupSettings nextSettings = await _autoStore.loadSettings();
      final AutoBackupStatus nextStatus = await _autoStore.loadStatus();
      if (!mounted) return;
      setState(() {
        autoSettings = nextSettings;
        autoStatus = nextStatus;
      });
    } catch (e) {
      // 只是页面上的提示，读不到不该把刚做完的备份说成失败
      debugPrint('重读自动备份设置失败：$e');
    }
  }

  /// 只刷新统计，不动配置：恢复或导入完以后本机条数变了，但配置没变
  Future<void> _reloadSummary() async {
    try {
      final BackupSummary next = await _api.currentSummary();
      if (!mounted) return;
      setState(() {
        summary = next;
      });
    } catch (e) {
      // 统计数字只是提示，读不到不该把刚做完的事说成失败
      debugPrint('重新读取本机数据概况失败：$e');
    }
  }

  /// 把异常翻成一句给用户看的话；数据层自己的异常已经带好了文案
  String _messageOf(Object error, String fallback) {
    if (error is FullBackupException) return error.message;
    if (error is WebDavException) return error.message;
    return fallback;
  }

  Future<void> _showMessage(String title, String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: Text(
          message,
          style: const TextStyle(fontSize: 15, height: 1.5),
        ),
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

  /// 备份文件里记下 App 版本，以后对着一份文件能说清是哪一版导出的
  Future<String> _appVersion() async {
    final Future<String> Function()? injected = widget.loadAppVersion;
    if (injected != null) return injected();
    try {
      return (await PackageInfo.fromPlatform()).version;
    } catch (e) {
      // 读不到版本不影响备份本身，文件里就少一个字段
      debugPrint('读取安装包版本失败：$e');
      return '';
    }
  }

  Future<FullBackupData> _collect() async {
    final String version = await _appVersion();
    return _api.collect(appVersion: version);
  }

  /// 保存自动备份的开关与节奏；存不下就把原因说出来，别让开关看起来像开了
  Future<void> _saveAutoSettings(AutoBackupSettings next) async {
    try {
      await _autoStore.saveSettings(next);
      if (!mounted) return;
      setState(() {
        autoSettings = next;
      });
    } catch (e) {
      debugPrint('保存自动备份设置失败：$e');
      if (!mounted) return;
      await _showMessage('没能保存', '自动备份设置没能保存，请再试一次。');
    }
  }

  /// 打开开关、点重试都走这里：当场备一份，而不是等下一次到点才发现不通
  Future<void> _runAutoNow() async {
    setState(() {
      busy = true;
    });
    try {
      await runWithProgress<void>(
        context,
        '正在备份一份…',
        () => _autoController.runIfDue(AutoBackupTrigger.launch, force: true),
      );
    } catch (e) {
      debugPrint('立刻自动备份失败：$e');
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
    await _reloadAutoBackupState();
  }

  /// Android 9 及以下按路径直写才需要权限。
  ///
  /// 手动和自动共用这一条：同一个用户不该在做手动备份时遇到另一套体验。
  Future<bool> _ensureLocalPermission() async {
    try {
      if (!await _localStore.needsStoragePermission()) return true;
      final bool granted = await _localStore.requestStoragePermission();
      if (granted) return true;
      if (!mounted) return false;
      await _showMessage(
        '没有存储权限',
        'Android 9 及以下要把备份写进手机，需要存储权限。'
            '请允许后再试；如果系统不再弹出授权，可以到系统设置 → 应用 → '
            '灵课记 → 权限里手动打开存储权限。',
      );
      return false;
    } catch (e) {
      // 检查失败就别拦着：写入时还会再报一次真实原因
      debugPrint('检查存储权限失败：$e');
      return true;
    }
  }

  /// 备份到本机第一次开启前的说明。写进用户看得见的公共目录，值得说清楚一次
  Future<bool?> _confirmLocalAutoBackup() {
    return showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('备份到手机里'),
        scrollable: true,
        content: const Text(
          '自动备份会写进手机的 Download/灵课记备份 文件夹。\n\n'
          '· 只往这个文件夹写，不读取手机上的其它文件\n'
          '· 卸载 App 后，这些备份仍然保留\n'
          '· 可以随时回这里关掉\n\n'
          '换手机前，记得把这里的一份备份另存到电脑或云端。',
          style: TextStyle(fontSize: 15, height: 1.5),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext, false);
            },
            child: const Text('不同意'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(dialogContext, true);
            },
            child: const Text('同意并开启'),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleAutoLocal(bool value) async {
    final AutoBackupSettings current =
        autoSettings ?? const AutoBackupSettings();
    if (!value) {
      await _saveAutoSettings(current.copyWith(localEnabled: false));
      return;
    }
    if (!current.localConsent) {
      final bool? agreed = await _confirmLocalAutoBackup();
      if (agreed != true || !mounted) return;
    }
    if (!await _ensureLocalPermission()) return;
    await _saveAutoSettings(
      current.copyWith(localConsent: true, localEnabled: true),
    );
    if (autoSettings?.localEnabled ?? false) await _runAutoNow();
  }

  Future<void> _toggleAutoCloud(bool value) async {
    final AutoBackupSettings current =
        autoSettings ?? const AutoBackupSettings();
    await _saveAutoSettings(current.copyWith(cloudEnabled: value));
    if (value) await _runAutoNow();
  }

  Future<void> _changeAutoSchedule(AutoBackupSchedule schedule) async {
    final AutoBackupSettings current =
        autoSettings ?? const AutoBackupSettings();
    if (schedule == current.schedule) return;
    await _saveAutoSettings(current.copyWith(schedule: schedule));
  }

  /// 手动立刻存一份到手机：带秒的新文件，不占自动备份的保留额度
  Future<void> _saveToLocalNow() async {
    if (!_actionsEnabled) return;
    if (!await _ensureLocalPermission()) return;
    if (!mounted) return;
    setState(() {
      busy = true;
    });
    try {
      final String fileName = await runWithProgress<String>(
        context,
        '正在备份…',
        () async {
          final FullBackupData data = await _collect();
          final String name = backupFileName(data.exportedAt);
          await _localStore.write(name, utf8.encode(data.toJson()));
          return name;
        },
      );
      try {
        await _autoController.noteManualBackupSuccess(
          BackupDestination.local,
          DateTime.now(),
        );
        await _reloadAutoBackupState();
      } catch (e) {
        debugPrint('记录手动备份状态失败：$e');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已备份到本机：$fileName')));
    } on LocalBackupException catch (e) {
      if (!mounted) return;
      await _showMessage('备份到本机失败', e.message);
    } catch (e) {
      debugPrint('备份到本机失败：$e');
      if (!mounted) return;
      await _showMessage('备份到本机失败', '写入备份文件时出错了，请稍后再试。');
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  /// 分享备份文件：生成 JSON 交给系统分享面板
  Future<void> _shareBackup() async {
    if (!_actionsEnabled) return;
    setState(() {
      busy = true;
    });
    try {
      final FullBackupData data = await runWithProgress<FullBackupData>(
        context,
        '正在整理数据…',
        _collect,
      );
      final String fileName = backupFileName(data.exportedAt);
      await (widget.shareBackup ?? shareBackupFile)(fileName, data.toJson());
    } catch (e) {
      debugPrint('生成备份文件失败：$e');
      if (!mounted) return;
      await _showMessage('分享失败', '生成备份文件时出错了，请稍后再试。');
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  Future<void> _openWebDavSettings() async {
    final bool? saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => WebDavSettingsPage(
          initialSettings: settings ?? const BackupSettings(),
        ),
      ),
    );
    // 配置改过就重读一遍，页面上显示的是保存后的地址和账号
    if (saved == true && mounted) {
      await _load();
    }
  }

  /// 立即备份：取一份快照，直接写到云端目录
  Future<void> _uploadToCloud() async {
    final BackupSettings? current = settings;
    if (!_actionsEnabled || current == null || !current.isConfigured) return;
    setState(() {
      busy = true;
    });
    try {
      final String fileName = await runWithProgress<String>(
        context,
        '正在备份…',
        () async {
          final FullBackupData data = await _collect();
          final String name = backupFileName(data.exportedAt);
          await WebDavClient(current).upload(name, utf8.encode(data.toJson()));
          return name;
        },
      );
      try {
        await _autoController.noteManualBackupSuccess(
          BackupDestination.cloud,
          DateTime.now(),
        );
        await _reloadAutoBackupState();
      } catch (e) {
        debugPrint('记录手动备份状态失败：$e');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已备份到云端：$fileName')));
    } catch (e) {
      debugPrint('上传云端备份失败：$e');
      if (!mounted) return;
      await _showMessage('备份失败', _messageOf(e, '请稍后再试。'));
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  /// 本机列表里完成恢复；这里只负责进去，列表页自己处理选择与确认
  Future<void> _openLocalRestore() async {
    if (!_actionsEnabled) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => LocalBackupPage(
          store: _localStore,
          recoveryCopies: widget.recoveryCopies,
          restoreFlow: widget.restoreFlow,
        ),
      ),
    );
    if (!mounted) return;
    await _reloadAutoBackupState();
    await _reloadSummary();
  }

  Future<void> _openCloudRestore() async {
    final BackupSettings? current = settings;
    if (!_actionsEnabled || current == null || !current.isConfigured) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            CloudBackupPage(settings: current, restoreFlow: widget.restoreFlow),
      ),
    );
    if (!mounted) return;
    await _reloadAutoBackupState();
    await _reloadSummary();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final BackupSettings? current = settings;
    final bool configured = current != null && current.isConfigured;

    return Scaffold(
      appBar: AppBar(title: const Text('备份与恢复')),
      // 不给 ListView 统一加内边距：ListTile 自己带左右 16，区块标题也按
      // 设置页的 16 走，这样和设置页看上去是同一种排版
      body: ListView(
        children: <Widget>[
          if (loadError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: InlineErrorBanner(message: loadError!, onRetry: _load),
            ),
          _buildOverviewCard(context),
          _buildSectionHeader(context, '备份数据', '存一份完整快照，记录、标签、事件和设置都在里面'),
          ListTile(
            key: const ValueKey<String>('backup-save-local-tile'),
            leading: const Icon(Icons.save_alt_outlined),
            title: const Text('备份到本机'),
            subtitle: const Text('写进 Download/灵课记备份，卸载后仍在'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _actionsEnabled ? _saveToLocalNow : null,
          ),
          if (!configured)
            ListTile(
              key: const ValueKey<String>('backup-cloud-tile'),
              leading: const Icon(Icons.cloud_upload_outlined),
              title: const Text('备份到 WebDAV'),
              subtitle: const Text('还没有配置，备份只留在手机里'),
              trailing: TextButton(
                key: const ValueKey<String>('backup-cloud-config'),
                onPressed: _actionsEnabled ? _openWebDavSettings : null,
                child: const Text('配置'),
              ),
              onTap: _actionsEnabled ? _openWebDavSettings : null,
            )
          else
            ListTile(
              key: const ValueKey<String>('backup-cloud-tile'),
              leading: const Icon(Icons.cloud_upload_outlined),
              title: const Text('备份到 WebDAV'),
              subtitle: Text(
                '${current.serverUrl}\n'
                '${current.username.trim().isEmpty ? '匿名访问' : '账号 ${current.username.trim()}'}'
                ' · 目录 ${current.directory}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: TextButton(
                key: const ValueKey<String>('backup-cloud-config'),
                onPressed: _actionsEnabled ? _openWebDavSettings : null,
                child: const Text('修改'),
              ),
              onTap: _actionsEnabled ? _uploadToCloud : null,
            ),
          ListTile(
            key: const ValueKey<String>('backup-share-tile'),
            leading: const Icon(Icons.ios_share),
            title: const Text('分享备份文件'),
            subtitle: const Text('发给自己或存到任意位置 · 未加密'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _actionsEnabled ? _shareBackup : null,
          ),
          _buildSectionHeader(context, '恢复数据', '选一份备份，确认是替换本机数据还是只追加记录'),
          ListTile(
            key: const ValueKey<String>('backup-restore-local-tile'),
            leading: const Icon(Icons.settings_backup_restore),
            title: const Text('恢复本机备份'),
            subtitle: const Text('打开 Download/灵课记备份，也可以从其他位置选'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _actionsEnabled ? _openLocalRestore : null,
          ),
          if (configured)
            ListTile(
              key: const ValueKey<String>('backup-cloud-restore'),
              leading: const Icon(Icons.cloud_download_outlined),
              title: const Text('从 WebDAV 恢复'),
              subtitle: const Text('列出云端目录里的备份，选一份恢复'),
              trailing: const Icon(Icons.chevron_right),
              onTap: _actionsEnabled ? _openCloudRestore : null,
            ),
          _buildAutoBackupSection(context, configured),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '备份包含记录、标签、事件和显示设置。'
                '文件没有加密，里面有你的问题和备注，请妥善保存；'
                '换手机前建议再存一份到电脑或云端。\n\n'
                'WebDAV 账号密码不会写进备份文件。覆盖恢复会替换本机数据，'
                '恢复前会自动保存一份当前数据的副本。',
                style: theme.textTheme.bodySmall?.copyWith(
                  height: 1.5,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 顶部概况：有多少数据、自动备份在做什么。两行都别藏，用户问的是这两件事
  Widget _buildOverviewCard(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final TextStyle labelStyle =
        theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant) ??
        const TextStyle(fontSize: 12);
    final TextStyle valueStyle =
        theme.textTheme.bodyMedium?.copyWith(height: 1.45) ??
        const TextStyle(fontSize: 14, height: 1.45);

    final String autoLine = _autoOverviewText();
    final bool autoProblem = _hasAutoProblem();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
      child: LingkeCard(
        key: const ValueKey<String>('backup-overview'),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('本机数据', style: labelStyle),
            const SizedBox(height: 2),
            Text(summary?.fullContentLabel ?? '正在统计…', style: valueStyle),
            Divider(height: 18, color: colors.outlineVariant),
            Text('自动备份', style: labelStyle),
            const SizedBox(height: 2),
            Text(
              autoLine,
              style: autoProblem
                  ? valueStyle.copyWith(color: colors.error)
                  : valueStyle,
            ),
          ],
        ),
      ),
    );
  }

  bool _hasAutoProblem() {
    final AutoBackupStatus? status = autoStatus;
    final AutoBackupSettings? settingsNow = autoSettings;
    if (status == null || settingsNow == null || !settingsNow.anyEnabled) {
      return false;
    }
    return (settingsNow.localEnabled && status.lastErrorLocal.isNotEmpty) ||
        (settingsNow.cloudEnabled && status.lastErrorCloud.isNotEmpty);
  }

  String _autoOverviewText() {
    final AutoBackupSettings? settingsNow = autoSettings;
    final AutoBackupStatus? status = autoStatus;
    if (settingsNow == null || status == null) return '正在读取…';
    if (!settingsNow.anyEnabled) return '未开启，数据只在你手动备份时保存';

    final DateTime? local = settingsNow.localEnabled
        ? status.lastOkLocalAt
        : null;
    final DateTime? cloud = settingsNow.cloudEnabled
        ? status.lastOkCloudAt
        : null;
    final DateTime? latest = _latestOf(local, cloud);

    if (_hasAutoProblem()) {
      // 两个去向都开时，可能只有一边失败；取已启用去向里第一个非空原因，
      // 不能只看本机（本机成功、云端失败时会拼出空白的「有去向失败：」）。
      final String reason = <String>[
        if (settingsNow.localEnabled) status.lastErrorLocal,
        if (settingsNow.cloudEnabled) status.lastErrorCloud,
      ].firstWhere((String error) => error.isNotEmpty, orElse: () => '');
      return '有去向失败：$reason';
    }
    if (settingsNow.cloudEnabled && status.pendingCloud) {
      return '有一份待传到云端，下次打开 App 时补传';
    }
    if (latest == null) return '已开启，还没有成功备份过';
    return '已开启，最近成功 ${formatRecordTime(latest)}';
  }

  DateTime? _latestOf(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.isAfter(b) ? a : b;
  }

  /// 自动备份的两个开关、各自的状态和一组节奏。
  ///
  /// 节奏只有一组、同时作用于两个去向：用户脑子里「多久备份一次」通常
  /// 只有一个答案，两套控件会让页面多一倍的行，还得解释少见组合。
  Widget _buildAutoBackupSection(BuildContext context, bool configured) {
    final AutoBackupSettings current =
        autoSettings ?? const AutoBackupSettings();
    final bool anyEnabled = current.anyEnabled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildSectionHeader(context, '自动备份', '重新启动 App 时检查一次；不在后台运行，也不要通知权限'),
        SwitchListTile(
          key: const ValueKey<String>('backup-auto-local-switch'),
          secondary: const Icon(Icons.smartphone_outlined),
          title: const Text('自动备份到本机'),
          subtitle: const Text('写进 Download/灵课记备份，保留 180 天'),
          value: current.localEnabled,
          onChanged: _actionsEnabled ? _toggleAutoLocal : null,
        ),
        _buildAutoStatusLine(context, BackupDestination.local),
        SwitchListTile(
          key: const ValueKey<String>('backup-auto-cloud-switch'),
          secondary: const Icon(Icons.cloud_sync_outlined),
          title: const Text('自动备份到 WebDAV'),
          subtitle: Text(configured ? '按节奏传到自己的服务器，保留 30 天' : '先在上面配置 WebDAV'),
          value: current.cloudEnabled,
          onChanged: (_actionsEnabled && configured) ? _toggleAutoCloud : null,
        ),
        _buildAutoStatusLine(context, BackupDestination.cloud),
        ListTile(
          key: const ValueKey<String>('backup-auto-schedule'),
          leading: const Icon(Icons.schedule_outlined),
          title: const Text('备份节奏'),
          subtitle: Text(
            anyEnabled
                ? '${current.schedule.description}\n不使用 App 时不会定时运行'
                : '开启自动备份后生效\n本机和云端共用这个频率',
          ),
          trailing: DropdownButton<AutoBackupSchedule>(
            key: const ValueKey<String>('backup-auto-schedule-dropdown'),
            value: current.schedule,
            underline: const SizedBox.shrink(),
            dropdownColor: LingkeSurface.card(Theme.of(context).colorScheme),
            borderRadius: BorderRadius.circular(kLingkeMenuRadius),
            onChanged: (_actionsEnabled && anyEnabled)
                ? (AutoBackupSchedule? next) {
                    if (next != null) _changeAutoSchedule(next);
                  }
                : null,
            items: <DropdownMenuItem<AutoBackupSchedule>>[
              for (final AutoBackupSchedule schedule
                  in AutoBackupSchedule.values)
                DropdownMenuItem<AutoBackupSchedule>(
                  value: schedule,
                  child: Text(schedule.label),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// 某个去向最近发生了什么：失败、待上传、还没成功过，或者最近一次成功
  Widget _buildAutoStatusLine(
    BuildContext context,
    BackupDestination destination,
  ) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final AutoBackupSettings settingsNow =
        autoSettings ?? const AutoBackupSettings();
    final AutoBackupStatus status = autoStatus ?? const AutoBackupStatus();
    final bool enabled = destination == BackupDestination.local
        ? settingsNow.localEnabled
        : settingsNow.cloudEnabled;
    final DateTime? at = lastBackupAt(status, destination);
    final String error = lastBackupError(status, destination);
    final bool manual = destination == BackupDestination.local
        ? status.lastOkLocalManual
        : status.lastOkCloudManual;
    final bool pending =
        destination == BackupDestination.cloud &&
        status.pendingCloud &&
        settingsNow.cloudEnabled;

    IconData icon;
    Color color;
    String text;
    bool canRetry = false;

    if (!enabled) {
      icon = Icons.pause_circle_outline;
      color = colors.onSurfaceVariant;
      text = at == null ? '已关闭' : '已关闭 · 上次成功 ${formatRecordTime(at)}';
    } else if (error.isNotEmpty) {
      icon = Icons.error_outline;
      color = colors.error;
      text = '上次失败：$error';
      canRetry = true;
    } else if (pending) {
      icon = Icons.cloud_upload_outlined;
      color = colors.onSurfaceVariant;
      text = '待上传，下次打开 App 时补传';
    } else if (at == null) {
      icon = Icons.hourglass_empty;
      color = colors.onSurfaceVariant;
      text = '已开启，还没有成功备份过';
    } else if (status.lastCheckedAt != null &&
        status.lastCheckedAt!.isAfter(at)) {
      icon = Icons.history;
      color = colors.onSurfaceVariant;
      text = '已检查 ${formatRecordTime(status.lastCheckedAt!)} · 内容没有变化';
    } else {
      icon = Icons.check_circle_outline;
      color = colors.onSurfaceVariant;
      text = '最近成功：${formatRecordTime(at)} · ${manual ? '手动' : '自动'}';
    }

    final TextStyle style =
        theme.textTheme.bodySmall?.copyWith(color: color, height: 1.4) ??
        TextStyle(fontSize: 12, color: color);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              key: ValueKey<String>(
                destination == BackupDestination.local
                    ? 'backup-auto-local-status'
                    : 'backup-auto-cloud-status',
              ),
              style: style,
            ),
          ),
          if (canRetry)
            TextButton(
              key: ValueKey<String>(
                destination == BackupDestination.local
                    ? 'backup-auto-local-retry'
                    : 'backup-auto-cloud-retry',
              ),
              onPressed: _actionsEnabled ? _runAutoNow : null,
              child: const Text('重试'),
            ),
        ],
      ),
    );
  }

  /// 分组标题：和设置页同一套样式，两个页面看起来才是一体的
  Widget _buildSectionHeader(
    BuildContext context,
    String title,
    String description,
  ) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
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
            ),
          ),
        ],
      ),
    );
  }
}
