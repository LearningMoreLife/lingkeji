import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:package_info_plus/package_info_plus.dart';

import 'backup_settings.dart';
import 'full_backup_service.dart';
import 'local_backup_store.dart';
import 'webdav_client.dart';

/// 自动备份被什么触发的。
///
/// 节奏由用户选，但每个节奏只认其中一部分触发点：选「每次打开」时，
/// 退到后台不该再备一份；定时档靠退到后台补上「今天用过但还没到点」的那次检查。
enum AutoBackupTrigger {
  /// App 冷启动（从桌面点开、进程重新起来）
  launch,

  /// 退到后台。定时档靠它补上「今天用过但还没到点」的那次检查
  pause,
}

/// 一次自动备份做了什么，给日志和测试用；页面上不看它，只看 [AutoBackupStatus]
class AutoBackupResult {
  const AutoBackupResult({
    this.fileName,
    this.localError = '',
    this.cloudError = '',
    this.skippedReason = '',
  });

  /// 真的落盘/上传了才有文件名
  final String? fileName;

  final String localError;
  final String cloudError;

  /// 没做时的原因，例如「内容没有变化」
  final String skippedReason;

  bool get ran => fileName != null;
  bool get hasFailure => localError.isNotEmpty || cloudError.isNotEmpty;
}

/// 自动备份的调度器。
///
/// 全 App 只有一个 [instance]；备份页和生命周期都只调它。
/// 依赖全部可注入：普通 Dart 测试换掉时钟、存储和两个客户端就能把
/// 「到没到点」「内容变没变」「云端没传完补不补」都跑一遍。
class AutoBackupController {
  AutoBackupController({
    AutoBackupStore? store,
    FullBackupApi? backupApi,
    LocalBackupApi? localApi,
    WebDavApi Function(BackupSettings settings)? webDavClientFactory,
    Future<BackupSettings> Function()? loadWebDavSettings,
    Future<String> Function()? appVersion,
    DateTime Function()? clock,
  })  : _store = store ?? const AutoBackupSettingStore(),
        _backupApi = backupApi ?? FullBackupService.instance,
        _localApi = localApi ?? const LocalBackupStore(),
        _webDavClient = webDavClientFactory ?? _defaultWebDavClient,
        _loadWebDavSettings = loadWebDavSettings ?? loadBackupSettings,
        _appVersion = appVersion ?? _readAppVersion,
        _clock = clock ?? DateTime.now;

  static final AutoBackupController instance = AutoBackupController();

  final AutoBackupStore _store;
  final FullBackupApi _backupApi;
  final LocalBackupApi _localApi;
  final WebDavApi Function(BackupSettings settings) _webDavClient;
  final Future<BackupSettings> Function() _loadWebDavSettings;
  final Future<String> Function() _appVersion;
  final DateTime Function() _clock;

  /// 恢复、导入期间不备份：那时候库里是改到一半的状态
  int _suspendDepth = 0;
  bool _running = false;

  bool get suspended => _suspendDepth > 0;

  /// 自动备份在本机和云端的保留期。
  ///
  /// 本机是用户自己手机的目录，放得下就多留：半年前的版本还能找回；
  /// 云端按上传流量算（坚果云这类），只留一个月足够覆盖换机和误覆盖。
  static const Duration localRetention = Duration(days: 180);
  static const Duration cloudRetention = Duration(days: 30);

  /// 份数上限：只防「某段时间疯狂改动」把目录写爆，正常使用碰不到
  static const int localMaxFiles = 300;
  static const int cloudMaxFiles = 60;

  /// 只有「上一次成功还在这个窗口内」才清理。
  ///
  /// 重装 App、或者半年没用：状态里的上次成功是空的或旧的，这一次只写新的、
  /// 一份都不删。否则用户刚连上半年前的备份，还没来得及看就被清空了。
  static const Duration pruneFreshness = Duration(days: 7);

  /// 一次运行最多删几份：判断错了也是慢慢减少，用户有时间发现
  static const int localMaxDeletesPerRun = 10;
  static const int cloudMaxDeletesPerRun = 3;

  /// 无论多旧都留下的最新份数，避免清成只剩刚写的那一份
  static const int keepNewest = 5;

  static WebDavApi _defaultWebDavClient(BackupSettings settings) =>
      WebDavClient(settings);

  static Future<String> _readAppVersion() async {
    try {
      return (await PackageInfo.fromPlatform()).version;
    } catch (e) {
      // 版本只是写进文件的一个字段，读不到不影响备份
      debugPrint('读取安装包版本失败：$e');
      return '';
    }
  }

  void suspend() {
    _suspendDepth++;
  }

  void resume() {
    if (_suspendDepth > 0) _suspendDepth--;
  }

  /// 手动备份成功后更新那一行「上次备份」；失败由页面自己弹框说清楚
  Future<void> noteManualBackupSuccess(
    BackupDestination destination,
    DateTime at,
  ) async {
    final AutoBackupStatus status = await _store.loadStatus();
    await _store.saveStatus(
      switch (destination) {
        BackupDestination.local => status.copyWith(
            lastOkLocalAt: at,
            lastOkLocalManual: true,
            lastErrorLocal: '',
          ),
        BackupDestination.cloud => status.copyWith(
            lastOkCloudAt: at,
            lastOkCloudManual: true,
            lastErrorCloud: '',
          ),
      },
    );
  }

  /// 到达某个触发点时调一次。不合适就立刻返回，不抛异常。
  ///
  /// [force] 给「刚打开自动备份开关，立刻备一份」用：跳过节奏判断和
  /// 「内容没变」的跳过，一定要落一份出来，当场证明整条通道是通的。
  Future<AutoBackupResult> runIfDue(
    AutoBackupTrigger trigger, {
    bool force = false,
  }) async {
    if (suspended) {
      return const AutoBackupResult(skippedReason: '正在恢复或导入');
    }
    if (_running) {
      return const AutoBackupResult(skippedReason: '上一次还没做完');
    }
    _running = true;
    try {
      return await _run(trigger, force);
    } catch (e) {
      debugPrint('自动备份失败：$e');
      return const AutoBackupResult(skippedReason: '');
    } finally {
      _running = false;
    }
  }

  Future<AutoBackupResult> _run(AutoBackupTrigger trigger, bool force) async {
    final AutoBackupSettings settings = await _store.loadSettings();
    if (!settings.anyEnabled) {
      return const AutoBackupResult(skippedReason: '自动备份没有开启');
    }

    final AutoBackupStatus status = await _store.loadStatus();
    final DateTime now = _clock();
    // 上次云端没传完：冷启动时先补传，不管用户选的是哪一档节奏
    final bool retryingCloud =
        status.pendingCloud && settings.cloudEnabled && trigger ==
            AutoBackupTrigger.launch;

    if (!force &&
        !_isDue(settings.schedule, trigger, status, now, retryingCloud)) {
      return const AutoBackupResult(skippedReason: '还没到点');
    }

    final String version = await _appVersion();
    final FullBackupData data = await _backupApi.collect(appVersion: version);
    final String hash = sha1
        .convert(utf8.encode(data.tablesFingerprintSource()))
        .toString();
    final bool sameContent = !force &&
        status.lastHash.isNotEmpty &&
        status.lastHash == hash;

    if (sameContent && !retryingCloud) {
      // 内容没变就别再造一份一样的文件，只把「检查过」的时间往前推
      await _store.saveStatus(status.copyWith(lastCheckedAt: now));
      return const AutoBackupResult(skippedReason: '内容没有变化');
    }

    // 补传沿用它原来的名字：换名字会在云端多出一份内容相同的备份
    final String fileName = sameContent && status.lastFileName.isNotEmpty
        ? status.lastFileName
        : autoBackupFileName(data.exportedAt);
    final List<int> bytes = utf8.encode(data.toJson());

    // 清理要不要做，看的是「这一次写入之前」该去向有没有近期成功；
    // saveStatus 会把 lastOk 更新成刚才的时间，所以先记下来
    final bool localWasFresh = _wasFresh(status.lastOkLocalAt, now);
    final bool cloudWasFresh = _wasFresh(status.lastOkCloudAt, now);

    String localError = '';
    bool localWrote = false;
    if (settings.localEnabled && !sameContent) {
      try {
        await _localApi.write(fileName, bytes);
        localWrote = true;
      } on LocalBackupException catch (e) {
        localError = e.message;
      } catch (e) {
        debugPrint('自动备份写本机失败：$e');
        localError = '写本机备份失败，请稍后再试。';
      }
    }

    String cloudError = '';
    bool cloudWrote = false;
    bool cloudConfigured = true;
    WebDavApi? cloudClient;
    if (settings.cloudEnabled) {
      final BackupSettings webdav = await _loadWebDavSettings();
      cloudConfigured = webdav.isConfigured;
      if (!cloudConfigured) {
        cloudError = '还没有配置 WebDAV 服务器地址。';
      } else {
        cloudClient = _webDavClient(webdav);
        try {
          await cloudClient.upload(fileName, bytes);
          cloudWrote = true;
        } on WebDavException catch (e) {
          cloudError = e.message;
        } catch (e) {
          debugPrint('自动备份上传云端失败：$e');
          cloudError = '上传云端失败，请稍后再试。';
        }
      }
    }

    final bool anySuccess = localWrote || cloudWrote;
    await _store.saveStatus(
      status.copyWith(
        lastCheckedAt: now,
        lastOkLocalAt: localWrote ? now : status.lastOkLocalAt,
        lastOkLocalManual: localWrote ? false : status.lastOkLocalManual,
        lastErrorLocal: settings.localEnabled ? localError : '',
        lastOkCloudAt: cloudWrote ? now : status.lastOkCloudAt,
        lastOkCloudManual: cloudWrote ? false : status.lastOkCloudManual,
        lastErrorCloud: settings.cloudEnabled ? cloudError : '',
        // 配置了却没传上去，下次冷启动补；没配好就别一直重试
        pendingCloud: settings.cloudEnabled && cloudConfigured && !cloudWrote,
        // 两边全失败时保留旧哈希，下次到点会重试同一份内容
        lastFileName: fileName,
        lastHash: anySuccess || sameContent ? hash : status.lastHash,
      ),
    );

    // 清理放在状态落盘之后：删旧文件失败不影响「这次备份成功」这个结论。
    // 刚写过新文件才清，内容没变的那次什么都没动，也就没有理由删东西。
    if (localWrote && localWasFresh) {
      await _pruneLocal(now);
    }
    if (cloudWrote && cloudWasFresh && cloudClient != null) {
      await _pruneCloud(cloudClient, now);
    }

    return AutoBackupResult(
      fileName: anySuccess ? fileName : null,
      localError: localError,
      cloudError: cloudError,
    );
  }

  /// 该去向上一次成功是不是还在 [pruneFreshness] 之内
  bool _wasFresh(DateTime? lastOk, DateTime now) {
    if (lastOk == null) return false;
    final Duration gap = now.difference(lastOk);
    return gap >= Duration.zero && gap <= pruneFreshness;
  }

  /// 本机目录里的自动备份：超过 180 天或 300 份的，按安全阀慢慢删
  Future<void> _pruneLocal(DateTime now) async {
    try {
      final List<LocalBackupEntry> entries = await _localApi.list();
      final List<_PruneCandidate> candidates = <_PruneCandidate>[
        for (final LocalBackupEntry entry in entries)
          if (entry.name.startsWith(kAutoBackupFilePrefix))
            _PruneCandidate(
              name: entry.name,
              time:
                  backupFileTimeFromName(entry.name) ?? entry.modifiedAt?.toLocal(),
              remove: () => _localApi.delete(entry),
            ),
      ];
      await _pruneCandidates(
        candidates,
        now: now,
        retention: localRetention,
        maxFiles: localMaxFiles,
        maxDeletes: localMaxDeletesPerRun,
      );
    } catch (e) {
      // 清理只是收拾目录，失败不改变这次备份已经成功的结论
      debugPrint('清理本机自动备份失败：$e');
    }
  }

  /// 云端目录里的自动备份：超过 30 天或 60 份的，按安全阀慢慢删
  Future<void> _pruneCloud(WebDavApi client, DateTime now) async {
    try {
      final List<CloudBackupEntry> entries = await client.listBackups();
      final List<_PruneCandidate> candidates = <_PruneCandidate>[
        for (final CloudBackupEntry entry in entries)
          if (entry.name.startsWith(kAutoBackupFilePrefix))
            _PruneCandidate(
              name: entry.name,
              time: backupFileTimeFromName(entry.name) ??
                  entry.modifiedAt?.toLocal(),
              remove: () => client.delete(entry),
            ),
      ];
      await _pruneCandidates(
        candidates,
        now: now,
        retention: cloudRetention,
        maxFiles: cloudMaxFiles,
        maxDeletes: cloudMaxDeletesPerRun,
      );
    } catch (e) {
      debugPrint('清理云端自动备份失败：$e');
    }
  }

  /// 保留规则：最新的 [keepNewest] 份永远不动；其余超期或超出份数上限的，
  /// 本次最多删 [maxDeletes] 份。
  Future<void> _pruneCandidates(
    List<_PruneCandidate> candidates, {
    required DateTime now,
    required Duration retention,
    required int maxFiles,
    required int maxDeletes,
  }) async {
    if (candidates.isEmpty) return;
    candidates.sort((_PruneCandidate a, _PruneCandidate b) {
      final DateTime? at = a.time;
      final DateTime? bt = b.time;
      if (at == null && bt == null) return a.name.compareTo(b.name);
      if (at == null) return 1;
      if (bt == null) return -1;
      return bt.compareTo(at);
    });

    final List<_PruneCandidate> targets = <_PruneCandidate>[];
    // 从最旧的一端往回收：一次只能删几份时，先删最该走的，别留下半年前的
    // 却把上周的删了
    for (int i = candidates.length - 1; i >= keepNewest; i--) {
      final DateTime? at = candidates[i].time;
      final bool expired = at != null && now.difference(at) > retention;
      final bool beyondCap = i >= maxFiles;
      if (expired || beyondCap) targets.add(candidates[i]);
    }
    if (targets.isEmpty) return;

    int removed = 0;
    for (final _PruneCandidate target in targets.take(maxDeletes)) {
      try {
        await target.remove();
        removed++;
      } catch (e) {
        debugPrint('清理自动备份失败：${target.name} $e');
      }
    }
    if (removed > 0) debugPrint('自动备份清理：删除了 $removed 份');
  }

  /// 这一档节奏认不认这个触发点，以及间隔到了没有
  bool _isDue(
    AutoBackupSchedule schedule,
    AutoBackupTrigger trigger,
    AutoBackupStatus status,
    DateTime now,
    bool retryingCloud,
  ) {
    if (retryingCloud && trigger == AutoBackupTrigger.launch) return true;
    switch (schedule) {
      case AutoBackupSchedule.launch:
        return trigger == AutoBackupTrigger.launch;
      case AutoBackupSchedule.daily:
      case AutoBackupSchedule.every3Days:
      case AutoBackupSchedule.weekly:
        final DateTime? last = status.lastCheckedAt;
        if (last == null) return true;
        return now.difference(last) >= schedule.interval!;
    }
  }
}

/// 待清理的一份自动备份：名字用来排序，[remove] 是实际删除动作。
///
/// 本机和云端的删除入口完全不同（一个是原生通道，一个是 WebDAV DELETE），
/// 用这个薄壳让保留规则只写一遍。
class _PruneCandidate {
  const _PruneCandidate({
    required this.name,
    required this.time,
    required this.remove,
  });

  final String name;
  final DateTime? time;
  final Future<void> Function() remove;
}
