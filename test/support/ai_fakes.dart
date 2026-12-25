import 'dart:async';

import 'package:lingkeji/ai/ai_client.dart';
import 'package:lingkeji/ai/ai_config.dart';
import 'package:lingkeji/ai/ai_error.dart';
import 'package:lingkeji/ai/ai_settings.dart';
import 'package:lingkeji/data/ai_analysis_store.dart';

/// 内存 AI 配置：读写都不碰 app_setting 表。
class FakeAiSettings implements AiSettingsSource {
  FakeAiSettings({AiConfig? config, Set<String>? consentHosts})
      : config = config ?? const AiConfig(),
        consentHosts = consentHosts ?? <String>{};

  AiConfig config;
  Set<String> consentHosts;
  bool failLoad = false;
  bool failSave = false;
  bool failClear = false;
  int saveCalls = 0;
  int clearCalls = 0;

  @override
  Future<AiConfig> loadConfig() async {
    if (failLoad) throw StateError('load failed');
    return config;
  }

  @override
  Future<void> saveConfig(AiConfig value) async {
    saveCalls++;
    if (failSave) throw StateError('save failed');
    config = value;
  }

  @override
  Future<void> clearConfig() async {
    clearCalls++;
    if (failClear) throw StateError('clear failed');
    config = const AiConfig();
    consentHosts = <String>{};
  }

  @override
  Future<Set<String>> loadConsentHosts() async =>
      Set<String>.of(consentHosts);

  @override
  Future<void> addConsentHost(String host) async {
    final String trimmed = host.trim();
    if (trimmed.isNotEmpty) consentHosts.add(trimmed);
  }
}

/// 内存解读结果：每条记录只存最新一份，模拟主键覆盖。
class FakeAiAnalysisStore implements AiAnalysisStore {
  final Map<int, AiAnalysis> byRecord = <int, AiAnalysis>{};
  bool failSave = false;
  bool failQuery = false;
  int saveCalls = 0;

  @override
  Future<AiAnalysis?> queryByRecord(int recordId) async {
    if (failQuery) throw StateError('query failed');
    return byRecord[recordId];
  }

  @override
  Future<void> save(AiAnalysis analysis) async {
    saveCalls++;
    if (failSave) throw StateError('save failed');
    byRecord[analysis.recordId] = analysis;
  }

  @override
  Future<void> deleteByRecord(int recordId) async {
    byRecord.remove(recordId);
  }
}

/// 假 AI 客户端：记录每次请求参数，流式分片由测试手动推进。
class FakeAiClient implements AiClientApi {
  final List<AiConfig> chatConfigs = <AiConfig>[];
  final List<List<AiChatMessage>> chatMessages = <List<AiChatMessage>>[];
  List<String> models = <String>['deepseek-flash', 'deepseek-v4-pro'];
  AiException? modelsError;
  AiException? testError;
  AiConnectionTest testResult = const AiConnectionTest(
    latency: Duration(milliseconds: 320),
    model: 'deepseek-flash',
  );
  int modelsCalls = 0;
  int testCalls = 0;
  AiConfig? lastModelsConfig;
  FakeAiSession? lastSession;
  FakeAiSession? nextSession;

  @override
  Future<List<String>> fetchModels(AiConfig config) async {
    modelsCalls++;
    lastModelsConfig = config;
    final AiException? error = modelsError;
    if (error != null) throw error;
    return List<String>.of(models);
  }

  @override
  Future<AiConnectionTest> testConnection(AiConfig config) async {
    testCalls++;
    final AiException? error = testError;
    if (error != null) throw error;
    return testResult;
  }

  @override
  AiChatSession streamChat(AiConfig config, List<AiChatMessage> messages) {
    chatConfigs.add(config);
    chatMessages.add(messages);
    final FakeAiSession session = nextSession ?? FakeAiSession();
    nextSession = null;
    lastSession = session;
    return session;
  }
}

class FakeAiSession implements AiChatSession {
  final StreamController<String> _deltas = StreamController<String>();
  final Completer<String> _done = Completer<String>();
  final StringBuffer _buffer = StringBuffer();
  bool cancelled = false;

  FakeAiSession() {
    _done.future.ignore();
  }

  @override
  Stream<String> get deltas => _deltas.stream;

  @override
  Future<String> get done => _done.future;

  void emit(String chunk) {
    _buffer.write(chunk);
    if (!_deltas.isClosed) _deltas.add(chunk);
  }

  void finish([String? full]) {
    if (_done.isCompleted) return;
    _done.complete(full ?? _buffer.toString());
    if (!_deltas.isClosed) _deltas.close();
  }

  void fail(AiException error) {
    if (_done.isCompleted) return;
    _done.completeError(error);
    if (!_deltas.isClosed) _deltas.close();
  }

  @override
  void cancel() {
    cancelled = true;
    if (!_done.isCompleted) {
      _done.completeError(const AiException(AiErrorKind.cancelled));
    }
    if (!_deltas.isClosed) _deltas.close();
  }
}