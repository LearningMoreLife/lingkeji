import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/ai/ai_config.dart';

void main() {
  test('接口地址只接受 https，本机回环地址可用 http，并去掉末尾斜杠', () {
    expect(normalizeAiBaseUrl('https://api.deepseek.com/'), 'https://api.deepseek.com');
    expect(
      normalizeAiBaseUrl(' https://dashscope.aliyuncs.com/compatible-mode/v1/ '),
      'https://dashscope.aliyuncs.com/compatible-mode/v1',
    );
    expect(normalizeAiBaseUrl('http://localhost:11434/v1'), 'http://localhost:11434/v1');
    expect(normalizeAiBaseUrl('http://127.0.0.1:8000'), 'http://127.0.0.1:8000');
    expect(normalizeAiBaseUrl('http://api.deepseek.com'), isNull);
    expect(normalizeAiBaseUrl('https://api.deepseek.com?x=1'), isNull);
    expect(normalizeAiBaseUrl('https://api.deepseek.com#frag'), isNull);
    expect(normalizeAiBaseUrl('https://user:pw@api.deepseek.com'), isNull);
    expect(normalizeAiBaseUrl('api.deepseek.com'), isNull);
    expect(normalizeAiBaseUrl(''), isNull);
    expect(normalizeAiBaseUrl('ftp://api.deepseek.com'), isNull);
  });

  test('聊天与模型列表地址：基础地址自动补路径，贴完整地址不重复拼', () {
    expect(
      aiChatEndpoint('https://api.deepseek.com'),
      'https://api.deepseek.com/chat/completions',
    );
    expect(
      aiChatEndpoint('https://dashscope.aliyuncs.com/compatible-mode/v1/'),
      'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions',
    );
    expect(
      aiChatEndpoint('https://api.deepseek.com/chat/completions'),
      'https://api.deepseek.com/chat/completions',
    );
    expect(aiModelsEndpoint('https://api.deepseek.com'), 'https://api.deepseek.com/models');
    expect(
      aiModelsEndpoint('https://api.moonshot.cn/v1'),
      'https://api.moonshot.cn/v1/models',
    );
    expect(
      aiModelsEndpoint('https://api.moonshot.cn/v1/chat/completions'),
      'https://api.moonshot.cn/v1/models',
    );
    expect(aiChatEndpoint('http://example.com'), isNull);
    expect(aiHostOf('https://api.deepseek.com/v1'), 'api.deepseek.com');
    expect(aiHostOf('not a url'), '');
  });

  test('配置是否完整、预设名与思考参数下发范围', () {
    const AiConfig empty = AiConfig();
    expect(empty.isComplete, isFalse);
    expect(empty.presetLabel, 'DeepSeek');
    expect(empty.sendsThinkingParameter, isTrue);

    const AiConfig deepseek = AiConfig(
      baseUrl: 'https://api.deepseek.com',
      apiKey: 'sk-1',
      model: 'deepseek-flash',
    );
    expect(deepseek.isComplete, isTrue);
    expect(deepseek.host, 'api.deepseek.com');

    expect(deepseek.copyWith(apiKey: '  ').isComplete, isFalse);
    expect(deepseek.copyWith(model: '').isComplete, isFalse);
    expect(deepseek.copyWith(baseUrl: 'http://api.deepseek.com').isComplete, isFalse);

    const AiConfig custom = AiConfig(
      presetId: 'custom',
      baseUrl: 'https://api.siliconflow.cn/v1',
      apiKey: 'sk-2',
      model: 'Qwen/Qwen3-8B',
      thinkingEnabled: true,
    );
    expect(custom.isComplete, isTrue);
    expect(custom.presetLabel, '自定义');
    expect(custom.sendsThinkingParameter, isFalse);
  });

  test('预设列表首个是 DeepSeek，带官方地址与当前模型示例', () {
    expect(kAiProviderPresets.first.id, kDefaultAiPresetId);
    expect(kAiProviderPresets.first.label, 'DeepSeek');
    expect(kAiProviderPresets.first.baseUrl, 'https://api.deepseek.com');
    expect(kAiProviderPresets.first.defaultModel, 'deepseek-flash');
    expect(aiPresetById('tongyi')!.label, '通义千问');
    expect(aiPresetById('custom')!.label, '自定义');
    expect(aiPresetById('nope'), isNull);
    for (final AiProviderPreset preset in kAiProviderPresets) {
      if (preset.baseUrl.isNotEmpty) {
        expect(normalizeAiBaseUrl(preset.baseUrl), isNotNull, reason: preset.id);
      }
    }
  });
}