import '../data/app_settings_db.dart';
import 'ai_config.dart';

/// AI 模型配置在 app_setting 表里的键。全部是本机私有设置，不随备份导出。
const String kAiPresetIdKey = 'ai_preset_id';
const String kAiBaseUrlKey = 'ai_base_url';
const String kAiApiKeyKey = 'ai_api_key';
const String kAiModelKey = 'ai_model';
const String kAiThinkingEnabledKey = 'ai_thinking_enabled';

/// 已经同意过「把内容发送到这个域名」的主机名列表，一行一个。
const String kAiConsentHostsKey = 'ai_consent_hosts';

/// 所有 AI 相关设置键的前缀；完整备份按这个前缀整组排除。
const String kAiSettingKeyPrefix = 'ai_';

const List<String> kAiSettingKeys = <String>[
  kAiPresetIdKey,
  kAiBaseUrlKey,
  kAiApiKeyKey,
  kAiModelKey,
  kAiThinkingEnabledKey,
  kAiConsentHostsKey,
];

abstract class AiSettingsSource {
  Future<AiConfig> loadConfig();

  Future<void> saveConfig(AiConfig config);

  /// 清空全部 AI 配置（含已同意发送的主机记录），不动已有的解读结果。
  Future<void> clearConfig();

  Future<Set<String>> loadConsentHosts();

  Future<void> addConsentHost(String host);
}

/// 默认实现：读写 app_setting 表。
class AppAiSettings implements AiSettingsSource {
  const AppAiSettings({this.db});

  final AppSettingsDb? db;

  AppSettingsDb get _db => db ?? AppSettingsDb.instance;

  @override
  Future<AiConfig> loadConfig() async {
    final AppSettingsDb db = _db;
    final String presetId = await db.getString(kAiPresetIdKey) ?? '';
    final String baseUrl = await db.getString(kAiBaseUrlKey) ?? '';
    final String apiKey = await db.getString(kAiApiKeyKey) ?? '';
    final String model = await db.getString(kAiModelKey) ?? '';
    final bool thinkingEnabled =
        (await db.getString(kAiThinkingEnabledKey)) == '1';
    return AiConfig(
      presetId: presetId.trim().isEmpty ? 'deepseek' : presetId.trim(),
      baseUrl: baseUrl,
      apiKey: apiKey,
      model: model,
      thinkingEnabled: thinkingEnabled,
    );
  }

  @override
  Future<void> saveConfig(AiConfig config) async {
    final AppSettingsDb db = _db;
    await db.setString(
      kAiPresetIdKey,
      aiPresetById(config.presetId) == null
          ? kAiCustomPresetId
          : config.presetId,
    );
    await db.setString(
      kAiBaseUrlKey,
      normalizeAiBaseUrl(config.baseUrl) ?? config.baseUrl.trim(),
    );
    await db.setString(kAiApiKeyKey, config.apiKey.trim());
    await db.setString(kAiModelKey, config.model.trim());
    await db.setString(kAiThinkingEnabledKey, config.thinkingEnabled ? '1' : '0');
  }

  @override
  Future<void> clearConfig() async {
    final AppSettingsDb db = _db;
    for (final String key in kAiSettingKeys) {
      await db.removeString(key);
    }
  }

  @override
  Future<Set<String>> loadConsentHosts() async {
    final String? raw = await _db.getString(kAiConsentHostsKey);
    if (raw == null || raw.isEmpty) return <String>{};
    return raw
        .split('\n')
        .map((String host) => host.trim())
        .where((String host) => host.isNotEmpty)
        .toSet();
  }

  @override
  Future<void> addConsentHost(String host) async {
    final String trimmed = host.trim();
    if (trimmed.isEmpty) return;
    final Set<String> hosts = await loadConsentHosts();
    if (!hosts.add(trimmed)) return;
    await _db.setString(kAiConsentHostsKey, hosts.join('\n'));
  }
}