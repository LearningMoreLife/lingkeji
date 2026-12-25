/// AI 模型预设：只帮用户预填接口地址和示例模型名，所有字段都可以手动改。
class AiProviderPreset {
  const AiProviderPreset({
    required this.id,
    required this.label,
    required this.baseUrl,
    required this.defaultModel,
    required this.modelExamples,
    required this.note,
  });

  final String id;
  final String label;

  /// OpenAI 兼容接口的基础地址（不含 /chat/completions）
  final String baseUrl;

  /// 选中预设时预填到模型输入框的默认模型；为空表示让用户点「获取模型」自己挑
  final String defaultModel;

  /// 常见模型名，输入框下方的提示用
  final List<String> modelExamples;

  /// 预设说明，展示在模型输入框下方
  final String note;
}

const String kAiCustomPresetId = 'custom';

/// 未配置过时默认选中的预设。
const String kDefaultAiPresetId = 'deepseek';

/// 预设排第一项作为默认值；顺序固定，设置页按这个顺序展示。
const List<AiProviderPreset> kAiProviderPresets = <AiProviderPreset>[
  AiProviderPreset(
    id: 'deepseek',
    label: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com',
    defaultModel: 'deepseek-flash',
    modelExamples: <String>['deepseek-flash', 'deepseek-v4-pro'],
    note: '官方地址 api.deepseek.com；当前可用模型 deepseek-flash、deepseek-v4-pro。',
  ),
  AiProviderPreset(
    id: 'tongyi',
    label: '通义千问',
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    defaultModel: 'qwen-plus',
    modelExamples: <String>['qwen-plus', 'qwen-max', 'qwen-turbo'],
    note: 'DashScope 的 OpenAI 兼容模式；模型名也可以点「获取模型」从列表里挑。',
  ),
  AiProviderPreset(
    id: 'kimi',
    label: 'Kimi',
    baseUrl: 'https://api.moonshot.cn/v1',
    defaultModel: '',
    modelExamples: <String>[],
    note: '官方地址 api.moonshot.cn；先点「获取模型」从账号可用列表里选。',
  ),
  AiProviderPreset(
    id: 'siliconflow',
    label: '硅基流动',
    baseUrl: 'https://api.siliconflow.cn/v1',
    defaultModel: '',
    modelExamples: <String>[],
    note: '官方地址 api.siliconflow.cn；先点「获取模型」从账号可用列表里选。',
  ),
  AiProviderPreset(
    id: kAiCustomPresetId,
    label: '自定义',
    baseUrl: '',
    defaultModel: '',
    modelExamples: <String>[],
    note: '任何兼容 OpenAI Chat Completions 的接口：填到 /v1 这一级，或直接填完整的 /chat/completions 地址都可以。',
  ),
];

AiProviderPreset? aiPresetById(String? id) {
  for (final AiProviderPreset preset in kAiProviderPresets) {
    if (preset.id == id) return preset;
  }
  return null;
}

const Set<String> _kLoopbackHosts = <String>{
  'localhost',
  '127.0.0.1',
  '::1',
  '10.0.2.2',
};

/// 校验并规范化接口基础地址。
///
/// 只接受 `https://`（本机回环地址允许 `http://`，方便接本机模型网关和测试）；
/// 去掉末尾多余的斜杠，但保留 `/v1` 这类路径段。不合法时返回 null。
String? normalizeAiBaseUrl(String raw) {
  final String trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) return null;
  final bool isHttps = uri.isScheme('https');
  final bool isLoopbackHttp =
      uri.isScheme('http') && _kLoopbackHosts.contains(uri.host);
  if (!isHttps && !isLoopbackHttp) return null;
  String path = uri.path;
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  final Uri normalized = Uri(
    scheme: uri.scheme.toLowerCase(),
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: path,
  );
  return normalized.toString();
}

/// 聊天补全地址：基础地址 + `/chat/completions`；用户已经贴了完整地址就不再重复拼。
String? aiChatEndpoint(String baseUrl) {
  final String? base = normalizeAiBaseUrl(baseUrl);
  if (base == null) return null;
  if (base.endsWith('/chat/completions')) return base;
  return '$base/chat/completions';
}

/// 模型列表地址：GET 这个地址用同一个 Key 拉账号可用的模型。
String? aiModelsEndpoint(String baseUrl) {
  final String? base = normalizeAiBaseUrl(baseUrl);
  if (base == null) return null;
  const String chatSuffix = '/chat/completions';
  if (base.endsWith(chatSuffix)) {
    return '${base.substring(0, base.length - chatSuffix.length)}/models';
  }
  return '$base/models';
}

/// 接口主机名，用于发送前确认面板展示，以及按域名记住用户是否同意过发送。
String aiHostOf(String baseUrl) {
  final String? base = normalizeAiBaseUrl(baseUrl);
  if (base == null) return '';
  return Uri.parse(base).host;
}

/// 用户保存的 AI 模型配置。只存在本机 app_setting 表里，不随备份导出。
class AiConfig {
  const AiConfig({
    this.presetId = kDefaultAiPresetId,
    this.baseUrl = '',
    this.apiKey = '',
    this.model = '',
    this.thinkingEnabled = false,
  });

  final String presetId;
  final String baseUrl;
  final String apiKey;
  final String model;
  final bool thinkingEnabled;

  /// 三项都填好且格式合法才算可用。
  bool get isComplete =>
      normalizeAiBaseUrl(baseUrl) != null &&
      apiKey.trim().isNotEmpty &&
      model.trim().isNotEmpty;

  bool get hasBaseUrl => normalizeAiBaseUrl(baseUrl) != null;

  bool get hasApiKey => apiKey.trim().isNotEmpty;

  String get normalizedBaseUrl => normalizeAiBaseUrl(baseUrl) ?? '';

  String get host => aiHostOf(baseUrl);

  String? get chatEndpoint => aiChatEndpoint(baseUrl);

  String? get modelsEndpoint => aiModelsEndpoint(baseUrl);

  String get presetLabel => aiPresetById(presetId)?.label ?? '自定义';

  /// 只有 DeepSeek 预设/域名才认识 thinking 字段，其它服务商不下发这个参数。
  bool get sendsThinkingParameter =>
      presetId == 'deepseek' || host == 'api.deepseek.com';

  AiConfig copyWith({
    String? presetId,
    String? baseUrl,
    String? apiKey,
    String? model,
    bool? thinkingEnabled,
  }) {
    return AiConfig(
      presetId: presetId ?? this.presetId,
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      thinkingEnabled: thinkingEnabled ?? this.thinkingEnabled,
    );
  }
}