import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'app_update_config.dart';
import 'app_update_downloader.dart';
import 'app_update_installer.dart';
import 'app_update_manifest.dart';
import 'app_update_store.dart';
import 'app_version_info.dart';

/// 检查更新的结果
enum UpdateCheckStatus {
  /// 有可装的新版本（或清单要求的回滚版本）
  available,

  /// 就是最新版
  upToDate,

  /// 离上次检查还没到间隔，这次直接跳过
  throttled,

  /// 网络不通、清单坏了、ABI 没对上
  failed,

  /// 还没有配置任何更新清单地址
  notConfigured,
}

class UpdateCheck {
  const UpdateCheck(this.status, {this.info});

  final UpdateCheckStatus status;
  final UpdateInfo? info;
}

/// 一个「可以装的版本」：清单 + 本机 ABI 对应的那个包
class UpdateInfo {
  const UpdateInfo({
    required this.manifest,
    required this.artifact,
    required this.abiLabel,
  });

  final UpdateManifest manifest;
  final UpdateArtifact artifact;
  final String abiLabel;

  String get version => manifest.version;
}

/// 上次下好但还没装的包
class PendingInstall {
  const PendingInstall({
    required this.file,
    required this.code,
    required this.version,
  });

  final File file;
  final int code;
  final String version;
}

/// 更新机制的入口：检查、下载、安装、清理。
class UpdateService {
  UpdateService._();

  static final UpdateService instance = UpdateService._();

  /// 查到了更新但当下没提示（用户在别的页面、或者点了跳过），
  /// 设置页据此在版本号下面挂一句提示，不让这条消息就这么没了。
  static final ValueNotifier<UpdateInfo?> pendingNotice =
      ValueNotifier<UpdateInfo?>(null);

  PackageInfo? _cachedInfo;

  /// `flutter test` 会给测试进程设这个环境变量。
  ///
  /// 测试里一律不联网、不弹窗、不起计时器：单元测试没有网络也没有插件，
  /// 让它们碰这些只会得到一堆和被测逻辑无关的失败。
  bool get isTestEnvironment => Platform.environment['FLUTTER_TEST'] == 'true';

  Future<PackageInfo?> _packageInfo() async {
    try {
      return _cachedInfo ??= await PackageInfo.fromPlatform();
    } catch (e) {
      debugPrint('读不到安装包版本：$e');
      return null;
    }
  }

  /// 当前安装包的 versionCode。`--split-per-abi` 之后它是带 ABI 偏移的值
  /// （例如 2016），和清单里每个 ABI 各自的 `code` 是同一套数。
  Future<int> currentCode() async {
    final PackageInfo? info = await _packageInfo();
    return int.tryParse(info?.buildNumber ?? '') ?? 0;
  }

  /// 查一次。[force] 是用户手点的：绕过节流，并且给清单请求加时间戳破缓存。
  Future<UpdateCheck> check({bool force = false}) async {
    if (!Platform.isAndroid) return const UpdateCheck(UpdateCheckStatus.failed);
    if (manifestUrls.isEmpty) {
      return const UpdateCheck(UpdateCheckStatus.notConfigured);
    }

    final UpdateStore store = UpdateStore.instance;
    if (!force) {
      final DateTime? last = await store.lastCheckAt();
      final bool ok = await store.lastCheckSucceeded();
      final Duration interval = ok ? kCheckInterval : kCheckRetryAfterFailure;
      if (last != null && DateTime.now().difference(last) < interval) {
        return const UpdateCheck(UpdateCheckStatus.throttled);
      }
    }

    final UpdateManifest? manifest = await _fetchManifest(force: force);
    if (manifest == null) {
      await store.setLastCheck(DateTime.now(), succeeded: false);
      return const UpdateCheck(UpdateCheckStatus.failed);
    }
    await store.setLastCheck(DateTime.now(), succeeded: true);

    final int current = await currentCode();
    final String? abi = androidAbiLabel(Abi.current());
    final UpdateArtifact? artifact = manifest.artifactFor(abi);
    if (artifact == null) {
      // 设备这个 ABI 没有对应的包（例如 rv64）。这不是网络问题，
      // 按「这个设备没有更新」处理，别给用户报一个「连不上服务器」的假错。
      debugPrint('清单里没有这个 ABI 的包：${abi ?? '未知'}');
      return const UpdateCheck(UpdateCheckStatus.upToDate);
    }

    // 见过的最高版本：清单被人改回旧版本时，默认不相信
    final int highest = await store.highestCode() ?? 0;
    if (artifact.code > highest) await store.setHighestCode(artifact.code);

    if (!shouldOfferUpdate(
      currentCode: current,
      highestSeenCode: highest,
      artifactCode: artifact.code,
      rollbackAllowed: manifest.rollback,
    )) {
      return const UpdateCheck(UpdateCheckStatus.upToDate);
    }

    return UpdateCheck(
      UpdateCheckStatus.available,
      info: UpdateInfo(
        manifest: manifest,
        artifact: artifact,
        abiLabel: abi ?? 'arm64-v8a',
      ),
    );
  }

  /// 拉清单：先单独试主源，主源不通再把其余几个并发去抢。
  ///
  /// 主源要单独先试，是因为它是最新的那一份，也是唯一会被人为回滚的一份。
  /// 只要它活着就以它为准，不让别的源抢在它前面给出一个旧版本。
  Future<UpdateManifest?> _fetchManifest({required bool force}) async {
    final List<String> urls = manifestUrls;
    if (urls.isEmpty) return null;

    final UpdateManifest? primary = await _fetchOne(
      urls.first,
      force: force,
      budget: kManifestTimeout,
    );
    if (primary != null) return primary;
    if (urls.length == 1) return null;

    return _raceFallbacks(urls.skip(1).toList(), force: force);
  }

  /// 几个兜底源并发请求，谁先给出能解析的清单就用谁；全挂或超时给 null。
  Future<UpdateManifest?> _raceFallbacks(
    List<String> urls, {
    required bool force,
  }) {
    final Completer<UpdateManifest?> done = Completer<UpdateManifest?>();
    int pending = urls.length;

    Future<void> tryOne(String url) async {
      try {
        final UpdateManifest? manifest = await _fetchOne(
          url,
          force: force,
          budget: kFallbackManifestTimeout,
        );
        if (manifest != null && !done.isCompleted) done.complete(manifest);
      } catch (e) {
        // _fetchOne 自己会吞异常，这里只是别让一个意外把整轮卡死
        debugPrint('兜底清单源失败（$url）：$e');
      } finally {
        pending--;
        if (pending == 0 && !done.isCompleted) done.complete(null);
      }
    }

    for (final String url in urls) {
      unawaited(tryOne(url));
    }

    // 兜一层总闸：单个请求都有超时，这里只是防止某个源卡在奇怪的状态上
    return done.future.timeout(
      kFallbackManifestTimeout + const Duration(seconds: 1),
      onTimeout: () => null,
    );
  }

  /// 试一个清单地址；失败、超时、格式不对都返回 null，不抛异常。
  Future<UpdateManifest?> _fetchOne(
    String url, {
    required bool force,
    required Duration budget,
  }) async {
    final HttpClient client = HttpClient()..connectionTimeout = budget;
    try {
      Uri uri = Uri.parse(url);
      // 手动检查时加个时间戳绕开 CDN 缓存，否则用户点了「检查更新」
      // 还可能读到一个几小时前的旧清单。GitHub 的下载地址不吃额外参数，
      // 只对自家的桶加，少一个不确定项。
      if (force && uri.host != 'github.com' && !uri.hasQuery) {
        uri = uri.replace(
          queryParameters: <String, String>{
            't': '${DateTime.now().millisecondsSinceEpoch}',
          },
        );
      }
      final HttpClientRequest request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      final HttpClientResponse response = await request.close().timeout(budget);
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        return null;
      }
      final String body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(budget);
      final UpdateManifest? manifest = UpdateManifest.tryParse(
        jsonDecode(body),
      );
      if (manifest == null) debugPrint('清单格式不对：$url');
      return manifest;
    } catch (e) {
      debugPrint('检查更新失败（$url）：$e');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 下载并校验，成功后记下「已下载待安装」。
  Future<File> download(
    UpdateInfo update, {
    required void Function(int received, int total) onProgress,
    required bool Function() isCancelled,
  }) async {
    final Directory dir = await _updateDir();
    await _cleanStaleFiles(dir, keepCode: update.artifact.code);

    final File target = File(
      '${dir.path}/lingqianji-${update.artifact.code}-${update.abiLabel}.apk',
    );

    // 按清单里的顺序从上往下试，前一个能用就不碰后面的。
    // 顺序是 CI 在发版时写进去的：CNB → R2 → GitHub → 对象存储，
    // 所以「用哪家、花谁的钱」是发布时定死的，客户端不自己排序。
    final File file = await UpdateDownloader.download(
      urls: update.artifact.urls,
      target: target,
      expectedSize: update.artifact.size,
      sha256Hex: update.artifact.sha256,
      onProgress: onProgress,
      isCancelled: isCancelled,
    );

    await UpdateStore.instance.setPending(
      path: file.path,
      code: update.artifact.code,
      version: update.version,
    );
    return file;
  }

  /// 拉起系统安装器。成功后不删包——安装器还要读它，
  /// 等下次启动发现版本已经追上了再清理。
  Future<InstallResult> install(File apk) => UpdateInstaller.install(apk.path);

  /// 有没有下好还没装的包（比如上次切出去没回来）
  Future<PendingInstall?> pendingInstall() async {
    final UpdateStore store = UpdateStore.instance;
    final String? path = await store.pendingPath();
    final int? code = await store.pendingCode();
    if (path == null || code == null) return null;

    final File file = File(path);
    if (!await file.exists() || await file.length() == 0) {
      await store.clearPending();
      return null;
    }
    final int current = await currentCode();
    if (current >= code) {
      // 已经装上了：状态和文件都没用了
      await clearPending();
      return null;
    }
    return PendingInstall(
      file: file,
      code: code,
      version: await store.pendingVersion() ?? '',
    );
  }

  Future<void> clearPending() async {
    final String? path = await UpdateStore.instance.pendingPath();
    await UpdateStore.instance.clearPending();
    if (path == null) return;
    try {
      final File file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // 删不掉就留到下次下载前统一清理
    }
  }

  /// 启动时扫一遍：装上了就把残留的包删掉，没装上就留给 [pendingInstall] 提示。
  Future<void> sweepOnLaunch() async {
    if (!Platform.isAndroid) return;
    try {
      await pendingInstall();
    } catch (e) {
      debugPrint('清理更新残留失败：$e');
    }
  }

  Future<Directory> _updateDir() async {
    final Directory base = await getApplicationSupportDirectory();
    final Directory dir = Directory('${base.path}/update');
    await dir.create(recursive: true);
    return dir;
  }

  /// 只留这次要下的包，别的旧包和半截文件都删掉：一次只会有一个待装的版本，
  /// 留着只会占存储，还会让「当前该装哪个」变得说不清。
  Future<void> _cleanStaleFiles(Directory dir, {required int keepCode}) async {
    try {
      await for (final FileSystemEntity entity in dir.list()) {
        if (entity is! File) continue;
        final String name = entity.uri.pathSegments.last;
        if (!name.endsWith('.apk') && !name.endsWith('.apk.part')) continue;
        if (name.contains('-$keepCode-')) continue;
        await entity.delete();
      }
    } catch (e) {
      debugPrint('清理旧安装包失败：$e');
    }
  }
}
