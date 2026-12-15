import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:xml/xml.dart';

import 'backup_settings.dart';

/// 建立连接的等待上限。局域网 WebDAV 常常只回得慢一点，别一上来就判死。
const Duration _connectTimeout = Duration(seconds: 20);

/// 单次请求（含读完响应）的上限。备份文件是几 MB 的 JSON，慢速网络上传
/// 也可能要一会儿；等太久会让用户以为死了，所以留到一分钟。
const Duration _requestTimeout = Duration(seconds: 60);

/// PROPFIND 只要这三项：列表上要显示的大小和时间，外加名字。
const String _propfindBody = '<?xml version="1.0" encoding="utf-8"?>'
    '<d:propfind xmlns:d="DAV:"><d:prop><d:displayname/>'
    '<d:getcontentlength/><d:getlastmodified/></d:prop></d:propfind>';

/// WebDAV 操作失败。[message] 直接给用户看，不夹带账号密码或原始响应。
class WebDavException implements Exception {
  const WebDavException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 云端目录里的一个备份文件。
class CloudBackupEntry {
  const CloudBackupEntry({
    required this.name,
    required this.href,
    this.size,
    this.modifiedAt,
  });

  /// 文件名，不含路径
  final String name;

  /// 服务端给的完整地址，下载时直接用它
  final Uri href;

  /// 文件大小；服务端没给就是 null
  final int? size;

  /// 最后修改时间；服务端没给就是 null
  final DateTime? modifiedAt;
}

/// 备份页面需要的 WebDAV 能力。
///
/// 抽成接口是为了页面测试能换成本地假实现，运行时只有 [WebDavClient]。
abstract class WebDavApi {
  /// 验证地址、账号和目录：一次点击就要把三个都可能填错的地方都试到。
  Future<void> testConnection();

  /// 云端目录里的备份，新的在前
  Future<List<CloudBackupEntry>> listBackups();

  /// 把快照写入云端目录，同名文件直接覆盖
  Future<void> upload(String fileName, List<int> bytes);

  /// 读回一个备份文件的原始字节
  Future<List<int>> download(CloudBackupEntry entry);

  /// 删掉云端的一份备份；文件已经不在了也算成功
  Future<void> delete(CloudBackupEntry entry);
}

/// 最小 WebDAV 客户端，只做本 App 需要的四个动作。
///
/// 没有引第三方库：请求只有 PROPFIND / MKCOL / PUT / GET 四种，
/// 自己写反而能把「地址怎么拼」「哪些状态码算成功」讲清楚。
/// HTTP 一律用 dart:io 的 [HttpClient]，每次请求结束就关掉，避免连接池残留。
class WebDavClient implements WebDavApi {
  WebDavClient(this.settings);

  final BackupSettings settings;

  /// 基础地址：去掉末尾斜杠的 scheme、host、port 和路径。
  ///
  /// 直接拼字符串而不是用 Uri 的 replace：服务器地址里可能带已经编码好的
  /// 路径，交给 Uri 重组容易被二次编码。
  String get _serverPrefix {
    final Uri base = _baseUri;
    final String host = base.host.contains(':') ? '[${base.host}]' : base.host;
    final String authority = base.hasPort ? '$host:${base.port}' : host;
    return '${base.scheme}://$authority${_trimTrailingSlashes(base.path)}';
  }

  /// 备份目录的完整地址，必须以 '/' 结尾，子文件和子目录才能相对它拼接。
  ///
  /// 根目录要直接接在基础地址后面：写成 `地址//` 时，有的服务器会把中间
  /// 那个空段当成另一层目录，MKCOL/PROPFIND 直接 404。
  String get _directoryUrl {
    final String directory = normalizeWebDavDirectory(settings.directory);
    return directory == '/' ? '$_serverPrefix/' : '$_serverPrefix$directory/';
  }

  /// 单独校验一次地址，填错了先在这里停住，不发请求
  Uri get _baseUri {
    final Uri? uri = Uri.tryParse(settings.serverUrl.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        !(uri.isScheme('http') || uri.isScheme('https'))) {
      throw const WebDavException('请填写以 http:// 或 https:// 开头的 WebDAV 地址。');
    }
    return uri;
  }

  String _trimTrailingSlashes(String path) {
    int end = path.length;
    while (end > 0 && path[end - 1] == '/') {
      end--;
    }
    return path.substring(0, end);
  }

  /// 文件名按 URI 片段编码后接在目录地址后面：中文、空格都不会把地址弄坏
  Uri _fileUri(String fileName) =>
      Uri.parse('$_directoryUrl${Uri.encodeComponent(fileName)}');

  @override
  Future<void> testConnection() async {
    // 先看基础地址通不通：地址写错时，报「找不到目录」会让人以为是目录的问题
    final _DavResponse baseResponse = await _propfind(_baseUri, depth: '0');
    _checkStatus(baseResponse.statusCode, const <int>{207, 200});

    await _ensureDirectory();

    final _DavResponse directoryResponse =
        await _propfind(Uri.parse(_directoryUrl), depth: '0');
    _checkStatus(directoryResponse.statusCode, const <int>{207, 200});
  }

  @override
  Future<List<CloudBackupEntry>> listBackups() async {
    final Uri directory = Uri.parse(_directoryUrl);
    final _DavResponse response = await _propfind(directory, depth: '1');
    // 目录还没建过（第一次用）时给空列表，而不是一句「找不到地址」：
    // 页面会提示先去备份，上传时会自动把目录建出来。
    if (response.statusCode == 404) return const <CloudBackupEntry>[];
    _checkStatus(response.statusCode, const <int>{207, 200});
    return _parseListing(directory, response.body);
  }

  @override
  Future<void> upload(String fileName, List<int> bytes) async {
    await _ensureDirectory();
    final _DavResponse response = await _send(
      'PUT',
      _fileUri(fileName),
      body: bytes,
      contentType: 'application/json; charset=utf-8',
    );
    _checkStatus(response.statusCode, const <int>{200, 201, 204});
  }

  @override
  Future<List<int>> download(CloudBackupEntry entry) async {
    final _DavResponse response = await _send('GET', entry.href);
    _checkStatus(response.statusCode, const <int>{200});
    return response.body;
  }

  @override
  Future<void> delete(CloudBackupEntry entry) async {
    final _DavResponse response = await _send('DELETE', entry.href);
    // 404：文件已经被别处删掉了，对用户来说「删除」这个结果已经成立
    _checkStatus(response.statusCode, const <int>{200, 202, 204, 404});
  }

  Future<_DavResponse> _propfind(Uri uri, {required String depth}) => _send(
        'PROPFIND',
        uri,
        body: utf8.encode(_propfindBody),
        contentType: 'application/xml; charset=utf-8',
        headers: <String, String>{'Depth': depth},
      );

  /// 逐段建目录。WebDAV 的 MKCOL 不会自动补父目录，
  /// 所以 /guanyinLingke/backup 要按 /guanyinLingke/、/guanyinLingke/backup/ 的顺序来。
  Future<void> _ensureDirectory() async {
    final String directory = normalizeWebDavDirectory(settings.directory);
    // 根目录一定存在，没有可创建的分段
    if (directory == '/') return;
    final StringBuffer path = StringBuffer();
    for (final String segment in directory.substring(1).split('/')) {
      path.write('/$segment');
      final _DavResponse response =
          await _send('MKCOL', Uri.parse('$_serverPrefix$path/'));
      // 405 表示目录已经有了；201 是刚建好。两者都算成功，重复点「测试」不会报错。
      _checkStatus(response.statusCode, const <int>{201, 405});
    }
  }

  /// 发一个请求并读完响应。超时、证书、连不上都在这里翻译成给用户看的提示。
  Future<_DavResponse> _send(
    String method,
    Uri uri, {
    List<int>? body,
    String? contentType,
    Map<String, String> headers = const <String, String>{},
  }) async {
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = _connectTimeout;
      final HttpClientRequest request =
          await client.openUrl(method, uri).timeout(_requestTimeout);
      final String username = settings.username.trim();
      if (username.isNotEmpty) {
        // 认证放请求头，不往 URL 里塞账号密码：URL 会进日志，也可能被服务端记下来
        final String token =
            base64.encode(utf8.encode('$username:${settings.password}'));
        request.headers.set(HttpHeaders.authorizationHeader, 'Basic $token');
      }
      for (final MapEntry<String, String> header in headers.entries) {
        request.headers.set(header.key, header.value);
      }
      if (contentType != null) {
        request.headers.set(HttpHeaders.contentTypeHeader, contentType);
      }
      if (body != null) request.add(body);

      final HttpClientResponse response =
          await request.close().timeout(_requestTimeout);
      // 响应体必须读完（GET 拿字节，其余方法只用来确认没有异常），
      // 否则连接会挂在那里，下一次请求可能复用到一个脏连接。
      final BytesBuilder builder = BytesBuilder(copy: false);
      await response.forEach(builder.add).timeout(_requestTimeout);
      return _DavResponse(response.statusCode, builder.takeBytes());
    } on WebDavException {
      rethrow;
    } on TimeoutException {
      throw const WebDavException('连接超时，请检查地址和网络。');
    } on HandshakeException {
      throw const WebDavException(
        '服务器证书不受信任，请检查地址是否写错（https 站点不要写成 http）。',
      );
    } on SocketException {
      throw const WebDavException('连不上服务器，请检查地址和网络。');
    } on HttpException {
      throw const WebDavException('连接 WebDAV 时出错，请检查地址和网络。');
    } catch (_) {
      // 其余异常（跳转异常、地址格式问题等）也给一句人话，
      // 页面只会拿到 WebDavException，不用各自再兜一层
      throw const WebDavException('连接 WebDAV 时出错，请检查地址和网络。');
    } finally {
      client?.close(force: true);
    }
  }

  void _checkStatus(int status, Set<int> allowed) {
    if (allowed.contains(status)) return;
    throw WebDavException(_messageForStatus(status));
  }

  /// 常见状态码翻成人话。5xx 带上具体数字，方便用户反馈。
  String _messageForStatus(int status) {
    switch (status) {
      case 401:
        return '用户名或密码不对，请检查 WebDAV 账号（坚果云要用应用密码）。';
      case 403:
        return '服务器拒绝了这个操作，请检查目录权限。';
      case 404:
        return '服务器上找不到这个地址，请检查服务器地址和目录。';
      default:
        if (status >= 500) {
          return '服务器出错了（HTTP $status），请稍后再试。';
        }
        return '服务器返回了意外结果（HTTP $status），请检查 WebDAV 地址。';
    }
  }

  /// 解析 Depth: 1 的 multistatus。
  ///
  /// 服务器之间差别很大：href 可能是绝对地址、绝对路径或相对路径，属性前缀
  /// 也可能是 d:、D: 或没有前缀，所以按本地名、不限命名空间来找。
  List<CloudBackupEntry> _parseListing(Uri directory, List<int> body) {
    XmlDocument document;
    try {
      document = XmlDocument.parse(utf8.decode(body, allowMalformed: true));
    } catch (_) {
      throw const WebDavException('服务器返回的内容无法识别，可能不是 WebDAV 地址。');
    }

    final List<CloudBackupEntry> entries = <CloudBackupEntry>[];
    for (final XmlElement response
        in document.findAllElements('response', namespace: '*')) {
      final String href = _textOf(response, 'href') ?? '';
      if (href.isEmpty) continue;
      final Uri uri = directory.resolve(href.trim());
      // 只要目录的直接子项：多一级说明是别人的目录内容
      if (!_isDirectChild(directory, uri)) continue;
      final String name = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
      // 子目录和目录自身（href 就是目录）都不算备份文件
      if (!name.toLowerCase().endsWith('.json')) continue;

      final String? rawLength = _textOf(response, 'getcontentlength');
      entries.add(CloudBackupEntry(
        name: name,
        href: uri,
        size: rawLength == null ? null : int.tryParse(rawLength.trim()),
        modifiedAt: _parseModified(_textOf(response, 'getlastmodified')),
      ));
    }

    // 新的在前；没有时间的排最后，同一时间里按文件名倒序，顺序永远稳定
    entries.sort((CloudBackupEntry a, CloudBackupEntry b) {
      final DateTime? left = a.modifiedAt;
      final DateTime? right = b.modifiedAt;
      final int byTime;
      if (left == null || right == null) {
        // 只有一边缺时间时，「有时间的」在前
        byTime = left == null && right == null ? 0 : (left == null ? 1 : -1);
      } else {
        byTime = right.compareTo(left);
      }
      return byTime != 0 ? byTime : b.name.compareTo(a.name);
    });
    return entries;
  }

  /// href 解析出来的路径必须是「目录路径 + 一个名字」，不能再有斜杠
  bool _isDirectChild(Uri directory, Uri candidate) {
    final String directoryPath = directory.path;
    final String path = candidate.path;
    if (!path.startsWith(directoryPath)) return false;
    final String rest = path.substring(directoryPath.length);
    return rest.isNotEmpty && !rest.contains('/');
  }

  /// getlastmodified 正常是 RFC 1123（`Mon, 07 Dec 2026 06:32:00 GMT`），
  /// 少数服务端给 ISO8601，两种都试一下；都不认就当没有时间。
  DateTime? _parseModified(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final String text = raw.trim();
    try {
      return HttpDate.parse(text);
    } catch (_) {
      return DateTime.tryParse(text);
    }
  }

  /// 按本地名取第一个元素的文本，不关心命名空间前缀
  String? _textOf(XmlElement element, String name) {
    final Iterable<XmlElement> matches =
        element.findAllElements(name, namespace: '*');
    if (matches.isEmpty) return null;
    final String text = matches.first.innerText.trim();
    return text.isEmpty ? null : text;
  }
}

/// 一次请求的结果：状态码和已经读完的响应体
class _DavResponse {
  const _DavResponse(this.statusCode, this.body);

  final int statusCode;
  final List<int> body;
}
