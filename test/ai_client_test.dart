import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/ai/ai_client.dart';
import 'package:lingkeji/ai/ai_config.dart';
import 'package:lingkeji/ai/ai_error.dart';

class _Recorded {
  _Recorded(this.method, this.uri, this.headers, this.body);

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final String body;

  String? header(String name) => headers[name.toLowerCase()];
}

typedef _Handler = Future<void> Function(_Recorded request, HttpResponse response);

/// 本地假模型服务：不出网，按用例给的 handler 返回 SSE 或 JSON。
class _AiServer {
  _AiServer._(this._server) {
    _server.listen(_handle);
  }

  final HttpServer _server;
  final List<_Recorded> requests = <_Recorded>[];
  _Handler? handler;

  String get baseUrl => 'http://${_server.address.host}:${_server.port}';

  static Future<_AiServer> start() async {
    final HttpServer server =
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _AiServer._(server);
  }

  Future<void> stop() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final String body = await utf8.decoder.bind(request).join();
    final Map<String, String> headers = <String, String>{};
    request.headers.forEach((String name, List<String> values) {
      headers[name.toLowerCase()] = values.join(',');
    });
    final _Recorded recorded =
        _Recorded(request.method, request.uri, headers, body);
    requests.add(recorded);
    try {
      final _Handler? current = handler;
      if (current == null) {
        request.response.statusCode = HttpStatus.notFound;
      } else {
        await current(recorded, request.response);
      }
    } catch (_) {
      // 客户端取消或强制断开时会写失败，测试里直接忽略
    } finally {
      try {
        await request.response.close();
      } catch (_) {}
    }
  }
}

AiConfig _config(
  _AiServer server, {
  String presetId = 'deepseek',
  bool thinking = false,
  String model = 'deepseek-flash',
  String key = 'sk-test',
}) {
  return AiConfig(
    presetId: presetId,
    baseUrl: server.baseUrl,
    apiKey: key,
    model: model,
    thinkingEnabled: thinking,
  );
}

Future<void> _sse(
  HttpResponse response,
  List<String> events, {
  String terminator = 'data: [DONE]\n\n',
}) async {
  response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
  response.bufferOutput = false;
  for (final String event in events) {
    response.write(event);
    await response.flush();
  }
  response.write(terminator);
  await response.flush();
}

Future<void> _json(HttpResponse response, int status, Object body) async {
  response.statusCode = status;
  response.headers.contentType = ContentType('application', 'json', charset: 'utf-8');
  response.write(jsonEncode(body));
  await response.flush();
}

void main() {
  late _AiServer server;

  setUp(() async {
    server = await _AiServer.start();
  });

  tearDown(() async {
    await server.stop();
  });

  test('流式解读：请求头与正文正确，只拼接 content，忽略 reasoning_content', () async {
    server.handler = (_Recorded request, HttpResponse response) async {
      await _sse(response, <String>[
        'data: {"choices":[{"delta":{"reasoning_content":"先想想"}}]}\n\n',
        ': keep-alive\n\n',
        'data: {"choices":[{"delta":{"content":"## 卦意直解\\n"}}]}\n\n',
        'data: {"choices":[{"delta":{"content":"所求有望推进。"}}]}\n\n',
      ]);
    };
    final AiClient client = AiClient();
    final AiChatSession session = client.streamChat(
      _config(server),
      const <AiChatMessage>[
        AiChatMessage('system', '系统提示'),
        AiChatMessage('user', '用户内容'),
      ],
    );
    final List<String> deltas = <String>[];
    final StreamSubscription<String> sub = session.deltas.listen(deltas.add);
    final String full = await session.done;
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(full, '## 卦意直解\n所求有望推进。');
    expect(deltas, <String>['## 卦意直解\n', '所求有望推进。']);
    expect(full, isNot(contains('先想想')));

    final _Recorded request = server.requests.single;
    expect(request.method, 'POST');
    expect(request.uri.path, '/chat/completions');
    expect(request.header('authorization'), 'Bearer sk-test');
    expect(request.header('accept'), contains('text/event-stream'));
    final Map<String, Object?> body =
        jsonDecode(request.body) as Map<String, Object?>;
    expect(body['model'], 'deepseek-flash');
    expect(body['stream'], isTrue);
    expect(body['max_tokens'], 1200);
    expect(body['thinking'], <String, Object?>{'type': 'disabled'});
    final List<Object?> messages = body['messages']! as List<Object?>;
    expect((messages[0] as Map<String, Object?>)['role'], 'system');
    expect((messages[1] as Map<String, Object?>)['content'], '用户内容');
  });

  test('DeepSeek 开启思考时不下发 thinking；其它服务商永远不带 thinking 字段', () async {
    server.handler = (_Recorded request, HttpResponse response) async {
      await _sse(response, <String>[
        'data: {"choices":[{"delta":{"content":"好"}}]}\n\n',
      ]);
    };
    final AiClient client = AiClient();
    await client
        .streamChat(_config(server, thinking: true), const <AiChatMessage>[
          AiChatMessage('user', 'hi'),
        ])
        .done;
    Map<String, Object?> body =
        jsonDecode(server.requests.last.body) as Map<String, Object?>;
    expect(body.containsKey('thinking'), isFalse);

    await client
        .streamChat(
          _config(
            server,
            presetId: 'custom',
            thinking: false,
            model: 'qwen-plus',
          ),
          const <AiChatMessage>[AiChatMessage('user', 'hi')],
        )
        .done;
    body = jsonDecode(server.requests.last.body) as Map<String, Object?>;
    expect(body.containsKey('thinking'), isFalse);
    expect(body['model'], 'qwen-plus');
  });

  test('服务端忽略 stream:true 直接回整段 JSON 时也能拿到全文', () async {
    server.handler = (_Recorded request, HttpResponse response) async {
      await _json(response, 200, <String, Object?>{
        'choices': <Object?>[
          <String, Object?>{
            'message': <String, Object?>{
              'role': 'assistant',
              'content': '## 卦意直解\n整段返回的正文。',
            },
          },
        ],
      });
    };
    final AiClient client = AiClient();
    final AiChatSession session = client.streamChat(
      _config(server),
      const <AiChatMessage>[AiChatMessage('user', 'hi')],
    );
    final List<String> deltas = <String>[];
    final StreamSubscription<String> sub = session.deltas.listen(deltas.add);
    final String full = await session.done;
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(full, contains('整段返回的正文。'));
    expect(deltas.single, full);
  });

  test('HTTP 状态码映射成对应错误类别', () async {
    final Map<int, AiErrorKind> cases = <int, AiErrorKind>{
      400: AiErrorKind.badRequest,
      401: AiErrorKind.auth,
      402: AiErrorKind.insufficientBalance,
      403: AiErrorKind.auth,
      404: AiErrorKind.badEndpoint,
      429: AiErrorKind.rateLimited,
      500: AiErrorKind.server,
      503: AiErrorKind.server,
    };
    for (final MapEntry<int, AiErrorKind> entry in cases.entries) {
      server.handler = (_Recorded request, HttpResponse response) async {
        await _json(response, entry.key, <String, Object?>{
          'error': <String, Object?>{'message': '服务商说明 ${entry.key}'},
        });
      };
      final AiClient client = AiClient();
      final AiChatSession session = client.streamChat(
        _config(server),
        const <AiChatMessage>[AiChatMessage('user', 'hi')],
      );
      await expectLater(
        session.done,
        throwsA(
          isA<AiException>()
              .having((AiException e) => e.kind, 'kind', entry.value)
              .having((AiException e) => e.statusCode, 'status', entry.key)
              .having((AiException e) => e.detail, 'detail', '服务商说明 ${entry.key}'),
        ),
        reason: 'HTTP ${entry.key}',
      );
    }
  });

  test('返回 200 但没有任何正文时按空响应报错', () async {
    server.handler = (_Recorded request, HttpResponse response) async {
      await _sse(response, <String>[]);
    };
    final AiClient client = AiClient();
    final AiChatSession session = client.streamChat(
      _config(server),
      const <AiChatMessage>[AiChatMessage('user', 'hi')],
    );
    await expectLater(
      session.done,
      throwsA(
        isA<AiException>().having(
          (AiException e) => e.kind,
          'kind',
          AiErrorKind.emptyResponse,
        ),
      ),
    );
  });

  test('取消后保留已收到的分片，done 以「已取消」结束', () async {
    server.handler = (_Recorded request, HttpResponse response) async {
      response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
      response.bufferOutput = false;
      response.write(
        'data: {"choices":[{"delta":{"content":"第一段"}}]}\n\n',
      );
      await response.flush();
      await Future<void>.delayed(const Duration(seconds: 2));
    };
    final AiClient client = AiClient();
    final AiChatSession session = client.streamChat(
      _config(server),
      const <AiChatMessage>[AiChatMessage('user', 'hi')],
    );
    final List<String> deltas = <String>[];
    final Completer<void> gotFirst = Completer<void>();
    final StreamSubscription<String> sub = session.deltas.listen((String d) {
      deltas.add(d);
      if (!gotFirst.isCompleted) gotFirst.complete();
    });
    await gotFirst.future.timeout(const Duration(seconds: 5));
    session.cancel();
    await expectLater(
      session.done,
      throwsA(
        isA<AiException>().having(
          (AiException e) => e.kind,
          'kind',
          AiErrorKind.cancelled,
        ),
      ),
    );
    await sub.cancel();
    expect(deltas, <String>['第一段']);
  });

  test('首字超时按超时报错', () async {
    server.handler = (_Recorded request, HttpResponse response) async {
      response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
      response.bufferOutput = false;
      response.write(': waiting\n\n');
      await response.flush();
      await Future<void>.delayed(const Duration(seconds: 2));
    };
    final AiClient client = AiClient(
      firstTokenTimeout: const Duration(milliseconds: 120),
    );
    final AiChatSession session = client.streamChat(
      _config(server),
      const <AiChatMessage>[AiChatMessage('user', 'hi')],
    );
    await expectLater(
      session.done.timeout(const Duration(seconds: 5)),
      throwsA(
        isA<AiException>().having(
          (AiException e) => e.kind,
          'kind',
          AiErrorKind.timeout,
        ),
      ),
    );
  });

  test('获取模型列表：GET /models 带同一个 Key，去重并保留顺序', () async {
    server.handler = (_Recorded request, HttpResponse response) async {
      await _json(response, 200, <String, Object?>{
        'object': 'list',
        'data': <Object?>[
          <String, Object?>{'id': 'deepseek-v4-pro'},
          <String, Object?>{'id': 'deepseek-flash'},
          <String, Object?>{'id': 'deepseek-flash'},
          <String, Object?>{'id': '  '},
        ],
      });
    };
    final AiClient client = AiClient();
    final List<String> models =
        await client.fetchModels(_config(server));
    expect(models, <String>['deepseek-v4-pro', 'deepseek-flash']);
    final _Recorded request = server.requests.single;
    expect(request.method, 'GET');
    expect(request.uri.path, '/models');
    expect(request.header('authorization'), 'Bearer sk-test');
  });

  test('获取模型列表失败时按状态码报错', () async {
    server.handler = (_Recorded request, HttpResponse response) async {
      await _json(response, 401, <String, Object?>{
        'error': <String, Object?>{'message': 'bad key'},
      });
    };
    final AiClient client = AiClient();
    await expectLater(
      client.fetchModels(_config(server)),
      throwsA(
        isA<AiException>().having(
          (AiException e) => e.kind,
          'kind',
          AiErrorKind.auth,
        ),
      ),
    );
  });

  test('测试连接：发最小请求验证地址、Key 与模型名', () async {
    server.handler = (_Recorded request, HttpResponse response) async {
      await _json(response, 200, <String, Object?>{
        'choices': <Object?>[
          <String, Object?>{
            'message': <String, Object?>{'content': 'pong'},
          },
        ],
      });
    };
    final AiClient client = AiClient();
    final AiConnectionTest result = await client.testConnection(_config(server));
    expect(result.model, 'deepseek-flash');
    final _Recorded request = server.requests.single;
    expect(request.uri.path, '/chat/completions');
    final Map<String, Object?> body =
        jsonDecode(request.body) as Map<String, Object?>;
    expect(body['stream'], isFalse);
    expect(body['max_tokens'], 16);

    server.handler = (_Recorded request, HttpResponse response) async {
      await _json(response, 404, <String, Object?>{
        'error': <String, Object?>{'message': 'model not found'},
      });
    };
    await expectLater(
      client.testConnection(_config(server, model: 'nope')),
      throwsA(
        isA<AiException>().having(
          (AiException e) => e.kind,
          'kind',
          AiErrorKind.badEndpoint,
        ),
      ),
    );
  });

  test('解析辅助函数：模型列表、非流式正文与错误说明', () {
    expect(
      parseAiModelList('{"models":[{"name":"a"},{"id":"b"},"c","b"]}'),
      <String>['a', 'b', 'c'],
    );
    expect(
      parseAiModelList('{"data":[{"id":"x"}]}'),
      <String>['x'],
    );
    expect(parseAiModelList('[]'), isEmpty);
    expect(
      () => parseAiModelList('not json'),
      throwsA(
        isA<AiException>().having(
          (AiException e) => e.kind,
          'kind',
          AiErrorKind.badResponse,
        ),
      ),
    );

    expect(
      parseChatCompletionContent(
        '{"choices":[{"message":{"content":"正文"}}]}',
      ),
      '正文',
    );
    expect(
      parseChatCompletionContent(
        '{"choices":[{"message":{"content":[{"type":"text","text":"块一"},{"type":"text","text":"块二"}]}}]}',
      ),
      '块一块二',
    );

    expect(extractAiErrorDetail('{"error":{"message":"  额度\\n不足  "}}'), '额度 不足');
    expect(extractAiErrorDetail('plain error'), 'plain error');
    expect(extractAiErrorDetail(''), isNull);
  });
}