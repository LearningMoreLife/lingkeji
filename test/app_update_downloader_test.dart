import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/update/app_update_downloader.dart';

/// 一个最小的支持 Range 的 HTTP 服务器，用来把「续传」「换源」跑成真的一遍。
///
/// 下载逻辑里最容易错的不是网络，是偏移量：半截文件 + Range 头 + 206 拼错一位，
/// 得到的包 sha256 就对不上。用真的 socket 测一遍比 mock 有意义。
class _TestServer {
  _TestServer._(
    this._server,
    this.payload,
    this.failures, {
    this.rejectAllRanges = false,
  });

  final HttpServer _server;
  final List<int> payload;

  /// 前几次请求直接返回 500，用来模拟「这个源挂了」
  int failures;

  /// 模拟不认 Range（或 Range 越界）的服务端：带 Range 的请求一律回 416
  final bool rejectAllRanges;

  final List<String?> seenRanges = <String?>[];

  String get url => 'http://${_server.address.host}:${_server.port}/app.apk';

  static Future<_TestServer> start(
    List<int> payload, {
    int failures = 0,
    bool rejectAllRanges = false,
  }) async {
    final HttpServer server =
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final _TestServer instance = _TestServer._(
      server,
      payload,
      failures,
      rejectAllRanges: rejectAllRanges,
    );
    server.listen((HttpRequest request) async {
      instance.seenRanges.add(request.headers.value(HttpHeaders.rangeHeader));
      if (instance.failures > 0) {
        instance.failures--;
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
        return;
      }
      final String? range = request.headers.value(HttpHeaders.rangeHeader);
      if (range != null && range.startsWith('bytes=')) {
        final int start = int.parse(range.substring(6).split('-').first);
        if (instance.rejectAllRanges || start >= payload.length) {
          request.response.statusCode =
              HttpStatus.requestedRangeNotSatisfiable;
          await request.response.close();
          return;
        }
        final List<int> slice = payload.sublist(start);
        request.response.statusCode = HttpStatus.partialContent;
        request.response.contentLength = slice.length;
        request.response.add(slice);
      } else {
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = payload.length;
        request.response.add(payload);
      }
      await request.response.close();
    });
    return instance;
  }

  Future<void> stop() => _server.close(force: true);
}

List<int> _payload(int length) {
  return List<int>.generate(length, (int i) => (i * 37 + 11) % 251);
}

/// 找一个当前没人监听的端口：连上去必然被拒绝，用来当「死掉的源」
Future<int> _closedPort() async {
  final ServerSocket socket =
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final int port = socket.port;
  await socket.close();
  return port;
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('lingkeji_update_test');
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test('从头下完整文件，进度最终等于总大小', () async {
    final List<int> payload = _payload(64 * 1024);
    final _TestServer server = await _TestServer.start(payload);
    addTearDown(server.stop);

    final File target = File('${tmp.path}/app.apk');
    int lastReceived = 0;
    int reportedTotal = 0;

    await UpdateDownloader.download(
      urls: <String>[server.url],
      target: target,
      expectedSize: payload.length,
      sha256Hex: sha256.convert(payload).toString(),
      onProgress: (int received, int total) {
        lastReceived = received;
        reportedTotal = total;
      },
      isCancelled: () => false,
    );

    expect(await target.readAsBytes(), payload);
    expect(lastReceived, payload.length);
    expect(reportedTotal, payload.length);
    // 从头下不该带 Range
    expect(server.seenRanges.first, isNull);
  });

  test('有半截文件时用 Range 续传，不再从头下', () async {
    final List<int> payload = _payload(64 * 1024);
    final _TestServer server = await _TestServer.start(payload);
    addTearDown(server.stop);

    final File target = File('${tmp.path}/app.apk');
    final File partial = File('${target.path}.part');
    await partial.writeAsBytes(payload.sublist(0, 20000));

    await UpdateDownloader.download(
      urls: <String>[server.url],
      target: target,
      expectedSize: payload.length,
      sha256Hex: sha256.convert(payload).toString(),
      onProgress: (_, _) {},
      isCancelled: () => false,
    );

    expect(await target.readAsBytes(), payload);
    expect(server.seenRanges.single, 'bytes=20000-');
    expect(await partial.exists(), isFalse);
  });

  test('第一个源挂了就换第二个，半截文件接着续', () async {
    final List<int> payload = _payload(32 * 1024);
    final _TestServer good = await _TestServer.start(payload);
    addTearDown(good.stop);
    final int deadPort = await _closedPort();

    final File target = File('${tmp.path}/app.apk');
    // 第一个源已经下了 10000 字节，然后坏掉
    await File('${target.path}.part').writeAsBytes(payload.sublist(0, 10000));

    await UpdateDownloader.download(
      urls: <String>['http://127.0.0.1:$deadPort/app.apk', good.url],
      target: target,
      expectedSize: payload.length,
      sha256Hex: sha256.convert(payload).toString(),
      onProgress: (_, _) {},
      isCancelled: () => false,
    );

    expect(await target.readAsBytes(), payload);
    expect(good.seenRanges.single, 'bytes=10000-');
  });

  test('sha256 对不上就删掉半截文件并报错', () async {
    final List<int> payload = _payload(8 * 1024);
    final _TestServer server = await _TestServer.start(payload);
    addTearDown(server.stop);

    final File target = File('${tmp.path}/app.apk');
    await expectLater(
      UpdateDownloader.download(
        urls: <String>[server.url],
        target: target,
        expectedSize: payload.length,
        sha256Hex:
            'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff',
        onProgress: (_, _) {},
        isCancelled: () => false,
      ),
      throwsA(isA<UpdateDownloadException>()),
    );
    expect(await target.exists(), isFalse);
    // 校验不过的半截文件不可信，必须删掉，不能留着下次续传
    expect(await File('${target.path}.part').exists(), isFalse);
  });

  test('所有源都失败时报错，但半截文件留着下次续传', () async {
    final int deadPort = await _closedPort();
    final File target = File('${tmp.path}/app.apk');
    await File('${target.path}.part').writeAsBytes(<int>[1, 2, 3]);

    await expectLater(
      UpdateDownloader.download(
        urls: <String>['http://127.0.0.1:$deadPort/app.apk'],
        target: target,
        expectedSize: 100,
        sha256Hex: '',
        onProgress: (_, _) {},
        isCancelled: () => false,
      ),
      throwsA(isA<UpdateDownloadException>()),
    );
    expect(await File('${target.path}.part').exists(), isTrue);
  });

  test('用户取消时抛 UpdateCancelled，且不留下完整文件', () async {
    final List<int> payload = _payload(256 * 1024);
    final _TestServer server = await _TestServer.start(payload);
    addTearDown(server.stop);

    final File target = File('${tmp.path}/app.apk');
    bool cancelled = false;

    await expectLater(
      UpdateDownloader.download(
        urls: <String>[server.url],
        target: target,
        expectedSize: payload.length,
        sha256Hex: '',
        onProgress: (int received, int total) {
          // 收到第一块就取消，模拟用户按返回
          cancelled = true;
        },
        isCancelled: () => cancelled,
      ),
      throwsA(isA<UpdateCancelled>()),
    );
    expect(await target.exists(), isFalse);
  });

  test('半截文件已经写满整包时，本地校验后直接落成正式文件，不再发 Range 请求', () async {
    final List<int> payload = _payload(16 * 1024);
    final _TestServer server = await _TestServer.start(payload);
    addTearDown(server.stop);

    final File target = File('${tmp.path}/app.apk');
    final File partial = File('${target.path}.part');
    await partial.writeAsBytes(payload);

    await UpdateDownloader.download(
      urls: <String>[server.url],
      target: target,
      expectedSize: payload.length,
      sha256Hex: sha256.convert(payload).toString(),
      onProgress: (_, _) {},
      isCancelled: () => false,
    );

    expect(await target.readAsBytes(), payload);
    expect(await partial.exists(), isFalse);
    // 不再发 Range: bytes=N- 去撞服务端的 416
    expect(server.seenRanges, isEmpty);
  });

  test('写满整包但校验对不上时，删掉重下而不是卡在 416', () async {
    final List<int> payload = _payload(16 * 1024);
    final _TestServer server = await _TestServer.start(payload);
    addTearDown(server.stop);

    final File target = File('${tmp.path}/app.apk');
    final File partial = File('${target.path}.part');
    await partial.writeAsBytes(
      List<int>.generate(payload.length, (int i) => (i * 7 + 3) % 251),
    );

    await UpdateDownloader.download(
      urls: <String>[server.url],
      target: target,
      expectedSize: payload.length,
      sha256Hex: sha256.convert(payload).toString(),
      onProgress: (_, _) {},
      isCancelled: () => false,
    );

    expect(await target.readAsBytes(), payload);
    expect(server.seenRanges.single, isNull);
  });

  test('续传请求被服务端回 416 时，删掉半截文件从头重下一次', () async {
    final List<int> payload = _payload(16 * 1024);
    final _TestServer server = await _TestServer.start(
      payload,
      rejectAllRanges: true,
    );
    addTearDown(server.stop);

    final File target = File('${tmp.path}/app.apk');
    await File('${target.path}.part').writeAsBytes(<int>[1, 2, 3]);

    await UpdateDownloader.download(
      urls: <String>[server.url],
      target: target,
      expectedSize: payload.length,
      sha256Hex: sha256.convert(payload).toString(),
      onProgress: (_, _) {},
      isCancelled: () => false,
    );

    expect(await target.readAsBytes(), payload);
    expect(await File('${target.path}.part').exists(), isFalse);
    // 先带 Range 被 416 拒掉，再不带 Range 从头下一次
    expect(server.seenRanges, <String?>['bytes=3-', null]);
  });

  test('第一个源能用就不碰第二个：清单顺序就是优先级', () async {
    final List<int> payload = _payload(16 * 1024);
    final _TestServer first = await _TestServer.start(payload);
    addTearDown(first.stop);
    final _TestServer second = await _TestServer.start(payload);
    addTearDown(second.stop);

    final File target = File('${tmp.path}/app.apk');
    await UpdateDownloader.download(
      urls: <String>[first.url, second.url],
      target: target,
      expectedSize: payload.length,
      sha256Hex: sha256.convert(payload).toString(),
      onProgress: (_, _) {},
      isCancelled: () => false,
    );

    expect(await target.readAsBytes(), payload);
    expect(first.seenRanges.length, 1);
    // 第二个源压根没被请求过：不是「都试一遍再挑」，是「前面能用就不往后走」
    expect(second.seenRanges, isEmpty);
  });
}

