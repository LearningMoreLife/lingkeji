import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter_test/flutter_test.dart';
import 'package:guanyin_lingke/data/backup_settings.dart';
import 'package:guanyin_lingke/data/webdav_client.dart';

/// 服务端收到的一个请求，用令牌断言「发给谁、发了什么」
class _RecordedRequest {
  _RecordedRequest({
    required this.method,
    required this.uri,
    required this.headers,
    required this.body,
  });

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final List<int> body;

  String? header(String name) => headers[name.toLowerCase()];
}

typedef _Handler = void Function(
    _RecordedRequest request, HttpResponse response);

/// 本地假 WebDAV：只按用例给的 handler 回状态码和内容，不出网。
class _DavServer {
  _DavServer._(this._server) {
    _server.listen(_handle);
  }

  final HttpServer _server;
  final List<_RecordedRequest> requests = <_RecordedRequest>[];

  /// 各用例自己换；默认全部 404，免得漏配的请求被当成成功
  _Handler handler = _notFound;

  String get baseUrl => 'http://${_server.address.host}:${_server.port}';

  static Future<_DavServer> start() async {
    final HttpServer server =
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _DavServer._(server);
  }

  Future<void> stop() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final BytesBuilder body = BytesBuilder(copy: false);
    await request.forEach(body.add);
    final Map<String, String> headers = <String, String>{};
    request.headers.forEach((String name, List<String> values) {
      headers[name.toLowerCase()] = values.join(',');
    });
    final _RecordedRequest recorded = _RecordedRequest(
      method: request.method,
      uri: request.uri,
      headers: headers,
      body: body.takeBytes(),
    );
    requests.add(recorded);
    try {
      handler(recorded, request.response);
    } finally {
      await request.response.close();
    }
  }

  static void _notFound(_RecordedRequest request, HttpResponse response) {
    response.statusCode = HttpStatus.notFound;
  }
}

WebDavClient _client(
  _DavServer server, {
  String directory = '/zhanchaApp',
  String urlSuffix = '',
}) {
  return WebDavClient(BackupSettings(
    serverUrl: '${server.baseUrl}$urlSuffix',
    username: 'u',
    password: 'p',
    directory: directory,
  ));
}

/// 一个典型的 multistatus：带 d: 前缀，含目录自身、两个 json、一个 txt 和一个子目录
const String _multiStatus = '<?xml version="1.0" encoding="utf-8"?>'
    '<d:multistatus xmlns:d="DAV:">'
    '<d:response><d:href>/zhanchaApp/</d:href>'
    '<d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype>'
    '</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
    '<d:response><d:href>/zhanchaApp/zhancha-backup-20261207_1432.json</d:href>'
    '<d:propstat><d:prop><d:displayname>zhancha-backup-20261207_1432.json</d:displayname>'
    '<d:getcontentlength>1024</d:getcontentlength>'
    '<d:getlastmodified>Mon, 07 Dec 2026 06:32:00 GMT</d:getlastmodified>'
    '</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
    '<d:response><d:href>/zhanchaApp/zhancha-backup-20261206_0900.json</d:href>'
    '<d:propstat><d:prop><d:getcontentlength>2048</d:getcontentlength>'
    '<d:getlastmodified>Sun, 06 Dec 2026 01:00:00 GMT</d:getlastmodified>'
    '</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
    '<d:response><d:href>/zhanchaApp/notes.txt</d:href>'
    '<d:propstat><d:prop><d:getcontentlength>12</d:getcontentlength>'
    '</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
    '<d:response><d:href>/zhanchaApp/old/</d:href>'
    '<d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype>'
    '</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
    '</d:multistatus>';

void _replyXml(HttpResponse response, String xml) {
  response.statusCode = 207;
  response.headers.contentType =
      ContentType('application', 'xml', charset: 'utf-8');
  response.write(xml);
}

void main() {
  test('PROPFIND 列目录只收 json，大小和时间都对，新的在前', () async {
    final _DavServer server = await _DavServer.start();
    addTearDown(server.stop);
    server.handler = (_RecordedRequest request, HttpResponse response) {
      _replyXml(response, _multiStatus);
    };

    final List<CloudBackupEntry> entries = await _client(server).listBackups();

    expect(
      entries.map((CloudBackupEntry entry) => entry.name),
      <String>[
        'zhancha-backup-20261207_1432.json',
        'zhancha-backup-20261206_0900.json',
      ],
    );
    expect(entries.first.size, 1024);
    expect(entries.first.modifiedAt, DateTime.utc(2026, 12, 7, 6, 32));
    expect(entries.last.size, 2048);
    // 认证放请求头，账号密码不能出现在地址里
    final _RecordedRequest request = server.requests.single;
    expect(request.method, 'PROPFIND');
    expect(request.header('depth'), '1');
    expect(
      request.header('authorization'),
      'Basic ${base64.encode(utf8.encode('u:p'))}',
    );
    expect(request.uri.userInfo, isEmpty);
  });

  test('上传时逐段建目录，再 PUT 文件本体', () async {
    final _DavServer server = await _DavServer.start();
    addTearDown(server.stop);
    server.handler = (_RecordedRequest request, HttpResponse response) {
      // MKCOL 和 PUT 都回 201，正好是「目录刚建好、文件刚写进去」的正常情况
      response.statusCode = HttpStatus.created;
    };

    final List<int> bytes = <int>[1, 2, 3, 4];
    await _client(server, directory: '/zhanchaApp/backup')
        .upload('zhancha-backup-20261207_1432.json', bytes);

    expect(
      server.requests.map((_RecordedRequest request) => request.method),
      <String>['MKCOL', 'MKCOL', 'PUT'],
    );
    expect(server.requests[0].uri.path, '/zhanchaApp/');
    expect(server.requests[1].uri.path, '/zhanchaApp/backup/');
    final _RecordedRequest put = server.requests.last;
    expect(
        put.uri.path, '/zhanchaApp/backup/zhancha-backup-20261207_1432.json');
    expect(put.body, bytes);
    expect(put.header('content-type'), contains('application/json'));
  });

  test('下载拿到的字节和服务器返回的一致', () async {
    final _DavServer server = await _DavServer.start();
    addTearDown(server.stop);
    final List<int> content = <int>[9, 8, 7];
    server.handler = (_RecordedRequest request, HttpResponse response) {
      response.statusCode = HttpStatus.ok;
      response.add(content);
    };

    final CloudBackupEntry entry = CloudBackupEntry(
      name: 'zhancha-backup-20261207_1432.json',
      href: Uri.parse('${server.baseUrl}/zhanchaApp/zhancha-backup.json'),
    );

    expect(await _client(server).download(entry), content);
    expect(server.requests.single.method, 'GET');
  });

  test('401 给出账号密码的提示，不是一句 HTTP 401', () async {
    final _DavServer server = await _DavServer.start();
    addTearDown(server.stop);
    server.handler = (_RecordedRequest request, HttpResponse response) {
      response.statusCode = HttpStatus.unauthorized;
    };

    await expectLater(
      _client(server).listBackups(),
      throwsA(
        isA<WebDavException>().having(
          (WebDavException e) => e.message,
          'message',
          contains('用户名或密码'),
        ),
      ),
    );
  });

  test('基础地址带 /dav/ 时，请求都落在 /dav/ 下面', () async {
    final _DavServer server = await _DavServer.start();
    addTearDown(server.stop);
    server.handler = (_RecordedRequest request, HttpResponse response) {
      response.statusCode = HttpStatus.created;
    };

    await _client(server, urlSuffix: '/dav/')
        .upload('zhancha-backup-20261207_1432.json', <int>[1]);

    expect(
      server.requests.map((_RecordedRequest request) => request.uri.path),
      <String>[
        '/dav/zhanchaApp/',
        '/dav/zhanchaApp/zhancha-backup-20261207_1432.json',
      ],
    );
  });

  test('目录还没建过时列目录给空列表，不是报错', () async {
    final _DavServer server = await _DavServer.start();
    addTearDown(server.stop);
    // 默认 handler 就是 404
    expect(await _client(server).listBackups(), isEmpty);
  });

  test('备份目录是根目录时不拼出双斜杠', () async {
    final _DavServer server = await _DavServer.start();
    addTearDown(server.stop);
    server.handler = (_RecordedRequest request, HttpResponse response) {
      response.statusCode = HttpStatus.created;
    };

    await _client(server, directory: '/')
        .upload('zhancha-backup-20261207_1432.json', <int>[1]);

    // 根目录已经存在，不该再发 MKCOL；文件地址也不能是 //file
    expect(server.requests.single.method, 'PUT');
    expect(
      server.requests.single.uri.path,
      '/zhancha-backup-20261207_1432.json',
    );
  });

  test('目录规整把多余斜杠收干净', () {
    expect(normalizeWebDavDirectory('zhanchaApp/'), '/zhanchaApp');
    expect(normalizeWebDavDirectory(' /a//b/ '), '/a/b');
    expect(normalizeWebDavDirectory(''), '/');
    expect(normalizeWebDavDirectory('///'), '/');
    expect(isDeviceLocalSettingKey(kBackupWebDavPasswordKey), isTrue);
    expect(isDeviceLocalSettingKey('update_last_checked_at'), isTrue);
    expect(isDeviceLocalSettingKey('theme_mode'), isFalse);
  });
}
