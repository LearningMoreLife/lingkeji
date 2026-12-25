import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'ai_config.dart';
import 'ai_error.dart';

class AiChatMessage {
  const AiChatMessage(this.role, this.content);

  final String role;
  final String content;

  Map<String, Object?> toJson() => <String, Object?>{
    'role': role,
    'content': content,
  };
}

class AiConnectionTest {
  const AiConnectionTest({required this.latency, required this.model});

  final Duration latency;
  final String model;
}

/// 一次进行中的流式解读：正文分片走 [deltas]，整段文本或错误由 [done] 给出。
abstract class AiChatSession {
  Stream<String> get deltas;

  /// 生成完成时给出全文；出错或取消时以 [AiException] 结束。
  Future<String> get done;

  /// 用户主动停止：保留已收到的分片，[done] 以「已取消」结束。
  void cancel();
}

/// 页面只依赖这个接口，测试里可以换成假客户端，不碰真实网络。
abstract class AiClientApi {
  /// 用同一个 Key 拉取账号可用的模型列表（GET {baseUrl}/models）。
  Future<List<String>> fetchModels(AiConfig config);

  /// 发一条最小请求，验证接口地址、Key 和模型名都能用。
  Future<AiConnectionTest> testConnection(AiConfig config);

  AiChatSession streamChat(AiConfig config, List<AiChatMessage> messages);
}

/// 基于 OpenAI 兼容接口的客户端，用 dart:io 的 HttpClient 直连服务商，不引第三方依赖。
class AiClient implements AiClientApi {
  AiClient({
    HttpClient Function()? httpClientFactory,
    this.connectTimeout = const Duration(seconds: 10),
    this.firstTokenTimeout = const Duration(seconds: 30),
    this.thinkingFirstTokenTimeout = const Duration(seconds: 90),
    this.totalTimeout = const Duration(seconds: 180),
    this.modelsTimeout = const Duration(seconds: 20),
    this.testTimeout = const Duration(seconds: 30),
  }) : _httpClientFactory = httpClientFactory ?? HttpClient.new;

  final HttpClient Function() _httpClientFactory;
  final Duration connectTimeout;
  final Duration firstTokenTimeout;
  final Duration thinkingFirstTokenTimeout;
  final Duration totalTimeout;
  final Duration modelsTimeout;
  final Duration testTimeout;

  HttpClient _newHttpClient() {
    final HttpClient client = _httpClientFactory();
    client.connectionTimeout = connectTimeout;
    return client;
  }

  Map<String, Object?> _buildChatBody(
    AiConfig config,
    List<AiChatMessage> messages, {
    required bool stream,
    int? maxTokens,
  }) {
    final Map<String, Object?> body = <String, Object?>{
      'model': config.model.trim(),
      'messages': <Map<String, Object?>>[
        for (final AiChatMessage message in messages) message.toJson(),
      ],
      'stream': stream,
    };
    if (maxTokens != null) {
      body['max_tokens'] = maxTokens;
    } else {
      body['max_tokens'] = 1200;
    }
    // 只有 DeepSeek 认识 thinking 字段；默认开启思考，所以只在用户关掉时显式下发 disabled。
    if (config.sendsThinkingParameter && !config.thinkingEnabled) {
      body['thinking'] = <String, Object?>{'type': 'disabled'};
    }
    return body;
  }

  void _setAuthHeaders(HttpClientRequest request, String apiKey, String accept) {
    request.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer ${apiKey.trim()}',
    );
    request.headers.set(
      HttpHeaders.contentTypeHeader,
      'application/json; charset=utf-8',
    );
    request.headers.set(HttpHeaders.acceptHeader, accept);
  }

  @override
  Future<List<String>> fetchModels(AiConfig config) async {
    final String? endpoint = aiModelsEndpoint(config.baseUrl);
    if (endpoint == null) throw const AiException(AiErrorKind.invalidBaseUrl);
    if (!config.hasApiKey) throw const AiException(AiErrorKind.notConfigured);
    final HttpClient client = _newHttpClient();
    try {
      return await _fetchModelsInner(client, endpoint, config.apiKey)
          .timeout(modelsTimeout);
    } catch (error) {
      if (error is AiException) rethrow;
      throw AiException.fromError(error);
    } finally {
      client.close(force: true);
    }
  }

  Future<List<String>> _fetchModelsInner(
    HttpClient client,
    String endpoint,
    String apiKey,
  ) async {
    final HttpClientRequest request = await client.getUrl(Uri.parse(endpoint));
    request.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer ${apiKey.trim()}',
    );
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final HttpClientResponse response = await request.close();
    final String body = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      throw AiException.fromStatus(
        response.statusCode,
        detail: extractAiErrorDetail(body),
      );
    }
    return parseAiModelList(body);
  }

  @override
  Future<AiConnectionTest> testConnection(AiConfig config) async {
    final String? endpoint = aiChatEndpoint(config.baseUrl);
    if (endpoint == null) throw const AiException(AiErrorKind.invalidBaseUrl);
    if (!config.hasApiKey || config.model.trim().isEmpty) {
      throw const AiException(AiErrorKind.notConfigured);
    }
    final HttpClient client = _newHttpClient();
    final Stopwatch stopwatch = Stopwatch()..start();
    try {
      final String body = await _postChat(
        client,
        endpoint,
        config,
        const <AiChatMessage>[AiChatMessage('user', 'ping')],
        maxTokens: 16,
      ).timeout(testTimeout);
      final Object? decoded = jsonDecode(body);
      // 只要返回里带 choices 数组，就说明地址、Key、模型名都通了
      if (decoded is! Map || decoded['choices'] is! List) {
        throw const AiException(AiErrorKind.badResponse);
      }
      stopwatch.stop();
      return AiConnectionTest(
        latency: stopwatch.elapsed,
        model: config.model.trim(),
      );
    } catch (error) {
      if (error is AiException) rethrow;
      throw AiException.fromError(error);
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _postChat(
    HttpClient client,
    String endpoint,
    AiConfig config,
    List<AiChatMessage> messages, {
    int? maxTokens,
  }) async {
    final HttpClientRequest request =
        await client.postUrl(Uri.parse(endpoint));
    _setAuthHeaders(request, config.apiKey, 'application/json');
    request.add(
      utf8.encode(
        jsonEncode(
          _buildChatBody(config, messages, stream: false, maxTokens: maxTokens),
        ),
      ),
    );
    final HttpClientResponse response = await request.close();
    final String body = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      throw AiException.fromStatus(
        response.statusCode,
        detail: extractAiErrorDetail(body),
      );
    }
    return body;
  }

  @override
  AiChatSession streamChat(AiConfig config, List<AiChatMessage> messages) {
    return _AiChatSession(this, config, messages);
  }
}

class _AiChatSession implements AiChatSession {
  _AiChatSession(this._client, this._config, this._messages) {
    // 消费方可能稍后才 await done：先把未处理错误的默认上报压掉，避免误报未捕获异常。
    _done.future.ignore();
    unawaited(_run());
  }

  final AiClient _client;
  final AiConfig _config;
  final List<AiChatMessage> _messages;
  final StreamController<String> _controller = StreamController<String>();
  final Completer<String> _done = Completer<String>();

  HttpClient? _http;
  Timer? _firstTokenTimer;
  Timer? _totalTimer;
  bool _cancelled = false;
  String _buffer = '';

  @override
  Stream<String> get deltas => _controller.stream;

  @override
  Future<String> get done => _done.future;

  void _clearTimers() {
    _firstTokenTimer?.cancel();
    _firstTokenTimer = null;
    _totalTimer?.cancel();
    _totalTimer = null;
  }

  void _closeHttp() {
    final HttpClient? client = _http;
    _http = null;
    client?.close(force: true);
  }

  void _armFirstTokenTimer() {
    final Duration wait =
        _config.sendsThinkingParameter && _config.thinkingEnabled
        ? _client.thinkingFirstTokenTimeout
        : _client.firstTokenTimeout;
    _firstTokenTimer = Timer(wait, () {
      _fail(const AiException(AiErrorKind.timeout));
    });
  }

  void _fail(AiException error) {
    if (_done.isCompleted) return;
    // 先把 done 定下来再收尾：close(force: true) 可能同步触发 _run 的 catch，
    // 若此时 done 还没完成，就会被网络错误抢先完成。
    _done.completeError(error);
    _clearTimers();
    _closeHttp();
    if (!_controller.isClosed) _controller.close();
  }

  void _finish() {
    if (_done.isCompleted) return;
    if (_buffer.trim().isEmpty) {
      _done.completeError(const AiException(AiErrorKind.emptyResponse));
    } else {
      _done.complete(_buffer);
    }
    _clearTimers();
    _closeHttp();
    if (!_controller.isClosed) _controller.close();
  }

  @override
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    if (!_done.isCompleted) {
      _done.completeError(const AiException(AiErrorKind.cancelled));
    }
    _clearTimers();
    _closeHttp();
    if (!_controller.isClosed) _controller.close();
  }

  Future<void> _run() async {
    try {
      final String? endpoint = aiChatEndpoint(_config.baseUrl);
      if (endpoint == null) throw const AiException(AiErrorKind.invalidBaseUrl);
      if (!_config.isComplete) throw const AiException(AiErrorKind.notConfigured);

      final HttpClient client = _client._newHttpClient();
      _http = client;
      _totalTimer = Timer(_client.totalTimeout, () {
        _fail(const AiException(AiErrorKind.timeout));
      });
      _armFirstTokenTimer();

      final HttpClientRequest request =
          await client.postUrl(Uri.parse(endpoint));
      _client._setAuthHeaders(
        request,
        _config.apiKey,
        'text/event-stream, application/json',
      );
      request.add(
        utf8.encode(
          jsonEncode(_client._buildChatBody(_config, _messages, stream: true)),
        ),
      );
      final HttpClientResponse response = await request.close();
      if (_cancelled) return;
      if (response.statusCode != 200) {
        final String body = await _readBodySafely(response);
        throw AiException.fromStatus(
          response.statusCode,
          detail: extractAiErrorDetail(body),
        );
      }
      final String mime = response.headers.contentType?.mimeType ?? '';
      if (mime.contains('text/event-stream')) {
        await _consumeSse(response);
      } else {
        // 有些兼容服务忽略 stream:true，直接回整段 JSON
        final String body = await response.transform(utf8.decoder).join();
        final String text = parseChatCompletionContent(body);
        if (text.trim().isEmpty) {
          throw const AiException(AiErrorKind.emptyResponse);
        }
        _firstTokenTimer?.cancel();
        if (!_cancelled) {
          _buffer = text;
          if (!_controller.isClosed) _controller.add(text);
        }
      }
      if (_cancelled) return;
      _finish();
    } catch (error) {
      if (_cancelled) return;
      _fail(AiException.fromError(error));
    }
  }

  Future<String> _readBodySafely(HttpClientResponse response) async {
    try {
      return await response.transform(utf8.decoder).join();
    } catch (_) {
      return '';
    }
  }

  Future<void> _consumeSse(HttpClientResponse response) async {
    final Stream<String> lines = response
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    await for (final String line in lines) {
      if (_cancelled) return;
      final String trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith(':')) continue;
      if (!trimmed.startsWith('data:')) continue;
      final String payload = trimmed.substring(5).trim();
      if (payload.isEmpty) continue;
      if (payload == '[DONE]') break;

      Map<String, Object?>? event;
      try {
        final Object? decoded = jsonDecode(payload);
        if (decoded is Map) {
          event = <String, Object?>{
            for (final MapEntry<Object?, Object?> entry in decoded.entries)
              entry.key.toString(): entry.value,
          };
        }
      } catch (_) {
        continue; // 单个坏分片跳过，不打断整段生成
      }
      if (event == null) continue;

      final Object? error = event['error'];
      if (error != null) {
        throw AiException(
          AiErrorKind.server,
          detail: streamErrorMessage(error),
        );
      }

      final Object? choices = event['choices'];
      if (choices is! List || choices.isEmpty) continue;
      final Object? first = choices.first;
      if (first is! Map) continue;
      final Object? delta = first['delta'];
      if (delta is! Map) continue;
      final Object? content = delta['content'];
      // 只取最终正文 content；reasoning_content 是模型的思考过程，不展示也不保存。
      if (content is String && content.isNotEmpty) {
        _firstTokenTimer?.cancel();
        _buffer += content;
        if (!_controller.isClosed) _controller.add(content);
      }
    }
  }
}

/// 从错误响应体里尽量抠出一句服务商给的说明，只用于排查，截断到 200 字。
String? extractAiErrorDetail(String body) {
  final String trimmed = body.trim();
  if (trimmed.isEmpty) return null;
  String? message;
  try {
    final Object? decoded = jsonDecode(trimmed);
    if (decoded is Map) {
      final Object? error = decoded['error'];
      if (error is Map) {
        final Object? rawMessage = error['message'];
        if (rawMessage is String) message = rawMessage;
      } else if (error is String) {
        message = error;
      }
      if (message == null && decoded['message'] is String) {
        message = decoded['message'] as String;
      }
    }
  } catch (_) {
    message = trimmed;
  }
  if (message == null) return null;
  final String single = message.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (single.isEmpty) return null;
  return single.length <= 200 ? single : single.substring(0, 200);
}

String? streamErrorMessage(Object? error) {
  if (error is String) return error;
  if (error is Map) {
    final Object? message = error['message'];
    if (message is String) return message;
  }
  return null;
}

/// 解析整段（非流式）聊天补全响应：取 choices[0].message.content。
String parseChatCompletionContent(String body) {
  final Object? decoded = jsonDecode(body);
  if (decoded is! Map) throw const AiException(AiErrorKind.badResponse);
  final Object? choices = decoded['choices'];
  if (choices is! List || choices.isEmpty) {
    throw const AiException(AiErrorKind.badResponse);
  }
  final Object? first = choices.first;
  if (first is! Map) throw const AiException(AiErrorKind.badResponse);
  final Object? message = first['message'];
  if (message is! Map) throw const AiException(AiErrorKind.badResponse);
  final Object? content = message['content'];
  if (content is String) return content;
  if (content is List) {
    final StringBuffer buffer = StringBuffer();
    for (final Object? part in content) {
      if (part is Map && part['text'] is String) {
        buffer.write(part['text'] as String);
      } else if (part is String) {
        buffer.write(part);
      }
    }
    return buffer.toString();
  }
  return '';
}

/// 解析 GET /models 响应：优先 OpenAI 的 `data[].id`，兼容 `models[].id/name` 与纯字符串数组。
List<String> parseAiModelList(String body) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } catch (_) {
    throw const AiException(AiErrorKind.badResponse);
  }
  final List<Object?> raw = <Object?>[];
  if (decoded is Map) {
    final Object? data = decoded['data'];
    if (data is List) {
      raw.addAll(data);
    } else if (decoded['models'] is List) {
      raw.addAll(decoded['models'] as List);
    }
  } else if (decoded is List) {
    raw.addAll(decoded);
  }
  final List<String> result = <String>[];
  final Set<String> seen = <String>{};
  for (final Object? item in raw) {
    String? id;
    if (item is String) {
      id = item;
    } else if (item is Map) {
      final Object? rawId = item['id'] ?? item['name'];
      if (rawId is String) id = rawId;
    }
    final String trimmed = id?.trim() ?? '';
    if (trimmed.isEmpty) continue;
    if (seen.add(trimmed)) result.add(trimmed);
  }
  return result;
}