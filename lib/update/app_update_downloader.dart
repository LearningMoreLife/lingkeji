import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'app_update_config.dart';

/// 下载更新包：按清单顺序挨个试、断点续传、校验 sha256。
///
/// 没有引第三方下载库：只下一个 19MB 的文件、不需要后台任务，自己写反而能把
/// 「换源」「续传」「校验」串成一条直线，出问题时也看得懂断在哪一步。
///
/// **选源策略是「按顺序，能用就用」**，不测速：清单里的 `urls` 顺序就是优先级，
/// 由发布时的 CI 决定（CNB → R2 → GitHub → 对象存储）。前一个能下就不碰后面的，
/// 所以「哪家在干活、花谁的钱」是发版时定死的，不会因为某天谁快一点就悄悄变。
class UpdateDownloader {
  UpdateDownloader._();

  /// 依次尝试 [urls]，直到有一个下完并通过校验。
  ///
  /// [expectedSize] 为 0 表示清单没写大小，进度按服务端返回的长度算；
  /// [sha256Hex] 为空表示清单没提供校验值，只能按大小判断。
  static Future<File> download({
    required List<String> urls,
    required File target,
    required int expectedSize,
    required String sha256Hex,
    required void Function(int received, int total) onProgress,
    required bool Function() isCancelled,
  }) async {
    final File partial = File('${target.path}.part');
    Object? lastError;

    // 上一次可能已经把整包写进 .part，只差校验和改名就被打断了（进程被杀等）。
    // 这种「已下满」的半截文件再带 Range 去请求会被服务端回 416，
    // 所以先本地收尾：校验通过直接落成正式文件，校验不过删掉重下。
    if (expectedSize > 0 &&
        await partial.exists() &&
        await partial.length() == expectedSize) {
      if (sha256Hex.isEmpty || await _matchesSha256(partial, sha256Hex)) {
        if (await target.exists()) await target.delete();
        await partial.rename(target.path);
        return target;
      }
      await _deleteQuietly(partial);
    }

    for (final String url in urls) {
      try {
        await _fetch(
          partial: partial,
          url: url,
          expectedSize: expectedSize,
          onProgress: onProgress,
          isCancelled: isCancelled,
        );
        if (isCancelled()) throw const UpdateCancelled();

        if (expectedSize > 0 && await partial.length() != expectedSize) {
          await _deleteQuietly(partial);
          throw const UpdateDownloadException('文件大小对不上');
        }
        if (sha256Hex.isNotEmpty && !await _matchesSha256(partial, sha256Hex)) {
          // 校验不过说明这半截文件已经不可信了，删掉重下，不能留着续传
          await _deleteQuietly(partial);
          throw const UpdateDownloadException('文件校验不通过');
        }

        if (await target.exists()) await target.delete();
        await partial.rename(target.path);
        return target;
      } on UpdateCancelled {
        rethrow;
      } catch (e) {
        // 网络断了、源挂了：半截文件留着，换下一个源接着下
        lastError = e;
      }
    }
    throw UpdateDownloadException('所有下载源都没成功', lastError);
  }

  static Future<void> _fetch({
    required File partial,
    required String url,
    required int expectedSize,
    required void Function(int received, int total) onProgress,
    required bool Function() isCancelled,
    bool allowRange = true,
  }) async {
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    RandomAccessFile? out;
    try {
      int received = await partial.exists() ? await partial.length() : 0;
      // 上一轮下多了（比如清单里的包变小了）就没法续传，从头来
      if (expectedSize > 0 && received > expectedSize) {
        await partial.delete();
        received = 0;
      }

      final HttpClientRequest request = await client.getUrl(Uri.parse(url));
      // 别让服务端压一遍再传：APK 已经是压缩包，压缩只会让续传的偏移量对不上
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final int rangeStart = allowRange ? received : 0;
      if (rangeStart > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$rangeStart-');
      }
      final HttpClientResponse response = await request.close();

      // 416：服务端认为 Range 越界（半截文件其实已经是完整文件，或来源不可信）。
      // 把半截文件删掉，不发 Range 从头再试一次；否则每次重试都会卡在 416。
      if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
        await response.drain<void>();
        client.close(force: true);
        await _deleteQuietly(partial);
        if (!allowRange || rangeStart == 0) {
          throw UpdateDownloadException('HTTP ${response.statusCode}');
        }
        await _fetch(
          partial: partial,
          url: url,
          expectedSize: expectedSize,
          onProgress: onProgress,
          isCancelled: isCancelled,
          allowRange: false,
        );
        return;
      }

      final bool resumed = response.statusCode == HttpStatus.partialContent;
      if (!resumed && response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw UpdateDownloadException('HTTP ${response.statusCode}');
      }
      if (!resumed) {
        // 服务端不认 Range（或这次本来就没带），只能从头写
        received = 0;
        out = await partial.open(mode: FileMode.write);
      } else {
        out = await partial.open(mode: FileMode.append);
      }

      final int total = expectedSize > 0
          ? expectedSize
          : received +
              (response.contentLength > 0 ? response.contentLength : 0);
      onProgress(received, total);

      await for (final List<int> chunk in response.timeout(
        kStallTimeout,
        onTimeout: (EventSink<List<int>> sink) {
          sink.addError(const UpdateDownloadException('下载中途没有响应'));
          sink.close();
        },
      )) {
        if (isCancelled()) throw const UpdateCancelled();
        await out.writeFrom(chunk);
        received += chunk.length;
        onProgress(received, total);
      }
    } finally {
      await out?.close();
      client.close(force: true);
    }
  }

  static Future<bool> _matchesSha256(File file, String expected) async {
    final Digest digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase() == expected.toLowerCase();
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // 删不掉就算了，下次下载会先按大小判断能不能续传
    }
  }
}

/// 下载失败（不含用户取消）
class UpdateDownloadException implements Exception {
  const UpdateDownloadException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => 'UpdateDownloadException: $message';
}

/// 用户中途取消了下载：半截文件留在原处，下次点了继续
class UpdateCancelled implements Exception {
  const UpdateCancelled();

  @override
  String toString() => 'UpdateCancelled';
}
