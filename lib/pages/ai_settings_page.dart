import 'package:flutter/material.dart';

import '../ai/ai_client.dart';
import '../ai/ai_config.dart';
import '../ai/ai_error.dart';
import '../ai/ai_settings.dart';
import '../widgets/app_card.dart';
import '../widgets/settings_widgets.dart';

/// AI 模型设置页：填自己的接口地址、API Key 与模型名，保存到本机；
/// 支持「获取模型」拉列表挑选，以及「测试连接」验证配置。
class AiSettingsPage extends StatefulWidget {
  const AiSettingsPage({super.key, this.aiSettings, this.client});

  final AiSettingsSource? aiSettings;
  final AiClientApi? client;

  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends State<AiSettingsPage> {
  final TextEditingController _baseUrlCtrl = TextEditingController();
  final TextEditingController _apiKeyCtrl = TextEditingController();
  final TextEditingController _modelCtrl = TextEditingController();
  final AiClientApi _defaultClient = AiClient();

  bool _loading = true;
  bool _obscureKey = true;
  String _presetId = kDefaultAiPresetId;
  bool _thinking = false;
  bool _saving = false;
  bool _clearing = false;
  bool _testing = false;
  bool? _testOk;
  String _testMessage = '';
  bool _fetchingModels = false;
  String _modelError = '';

  AiSettingsSource get _settings => widget.aiSettings ?? const AppAiSettings();

  AiClientApi get _client => widget.client ?? _defaultClient;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    _apiKeyCtrl.dispose();
    _modelCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    AiConfig config;
    try {
      config = await _settings.loadConfig();
    } catch (e) {
      debugPrint('读取 AI 配置失败：$e');
      config = const AiConfig();
    }
    if (!mounted) return;
    final bool fresh = config.baseUrl.trim().isEmpty &&
        config.apiKey.trim().isEmpty &&
        config.model.trim().isEmpty;
    final String presetId = aiPresetById(config.presetId) == null
        ? kAiCustomPresetId
        : config.presetId;
    final String resolvedPreset = fresh ? kDefaultAiPresetId : presetId;
    final AiProviderPreset? preset = aiPresetById(resolvedPreset);
    setState(() {
      _presetId = resolvedPreset;
      _thinking = !fresh && config.thinkingEnabled;
      _baseUrlCtrl.text = fresh ? (preset?.baseUrl ?? '') : config.baseUrl;
      _modelCtrl.text = fresh ? (preset?.defaultModel ?? '') : config.model;
      _apiKeyCtrl.text = fresh ? '' : config.apiKey;
      _loading = false;
    });
  }

  void _selectPreset(AiProviderPreset preset) {
    setState(() {
      _presetId = preset.id;
      if (preset.id != kAiCustomPresetId) {
        _baseUrlCtrl.text = preset.baseUrl;
        _modelCtrl.text = preset.defaultModel;
      }
      _testOk = null;
      _testMessage = '';
      _modelError = '';
    });
  }

  AiConfig _draftConfig() => AiConfig(
        presetId: _presetId,
        baseUrl:
            normalizeAiBaseUrl(_baseUrlCtrl.text) ?? _baseUrlCtrl.text.trim(),
        apiKey: _apiKeyCtrl.text.trim(),
        model: _modelCtrl.text.trim(),
        thinkingEnabled: _thinking,
      );

  /// 表单校验：返回第一处问题的人话说明；通过时返回 null。
  String? _validate({bool requireModel = true}) {
    if (normalizeAiBaseUrl(_baseUrlCtrl.text) == null) {
      return '接口地址无效：请填写以 https:// 开头的地址（本机地址可用 http://）。';
    }
    if (_apiKeyCtrl.text.trim().isEmpty) return '请先填写 API Key。';
    if (requireModel && _modelCtrl.text.trim().isEmpty) {
      return '请先填写模型名，或点「获取模型」从列表里选择。';
    }
    return null;
  }

  static String _formatLatency(Duration duration) {
    final int ms = duration.inMilliseconds;
    if (ms < 1000) return '$ms 毫秒';
    return '${(ms / 1000).toStringAsFixed(1)} 秒';
  }

  Future<void> _testConnection() async {
    if (_testing) return;
    final String? invalid = _validate();
    if (invalid != null) {
      setState(() {
        _testOk = false;
        _testMessage = invalid;
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _testing = true;
      _testOk = null;
      _testMessage = '';
    });
    try {
      final AiConnectionTest result = await _client.testConnection(
        _draftConfig(),
      );
      if (!mounted) return;
      setState(() {
        _testing = false;
        _testOk = true;
        _testMessage =
            '连接成功 · 模型 ${result.model} 已响应（${_formatLatency(result.latency)}）';
      });
    } on AiException catch (error) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _testOk = false;
        _testMessage = error.userMessage;
      });
    } catch (e) {
      debugPrint('测试 AI 连接失败：$e');
      if (!mounted) return;
      setState(() {
        _testing = false;
        _testOk = false;
        _testMessage = '连接失败，请稍后重试。';
      });
    }
  }

  /// 「获取模型」：用当前的接口地址和 Key 拉 GET /models，弹列表让用户挑一个填进模型输入框。
  Future<void> _fetchModels() async {
    if (_fetchingModels) return;
    final String? invalid = _validate(requireModel: false);
    if (invalid != null) {
      setState(() => _modelError = invalid);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _fetchingModels = true;
      _modelError = '';
    });
    final List<String> models;
    try {
      models = await _client.fetchModels(_draftConfig());
    } on AiException catch (error) {
      if (!mounted) return;
      setState(() {
        _fetchingModels = false;
        _modelError = error.userMessage;
      });
      return;
    } catch (e) {
      debugPrint('获取模型列表失败：$e');
      if (!mounted) return;
      setState(() {
        _fetchingModels = false;
        _modelError = '获取模型列表失败，请稍后重试。';
      });
      return;
    }
    if (!mounted) return;
    if (models.isEmpty) {
      setState(() {
        _fetchingModels = false;
        _modelError = '接口没有返回可用模型，请手动填写模型名。';
      });
      return;
    }
    setState(() => _fetchingModels = false);
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => _AiModelPickerSheet(
        models: models,
        selected: _modelCtrl.text.trim(),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _modelCtrl.text = picked;
      _modelError = '';
      _testOk = null;
      _testMessage = '';
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final String? invalid = _validate();
    if (invalid != null) {
      setState(() {
        _testOk = false;
        _testMessage = invalid;
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      await _settings.saveConfig(_draftConfig());
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      debugPrint('保存 AI 配置失败：$e');
      if (!mounted) return;
      setState(() => _saving = false);
      showSettingsSaveFailed(context);
    }
  }

  Future<void> _clear() async {
    if (_clearing) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('清空 AI 模型配置？'),
        content: const Text(
          '将删除保存在本机的接口地址、API Key、模型名和发送确认记录；已有的 AI 解读不会删除。',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            key: const ValueKey<String>('ai-clear-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _clearing = true);
    try {
      await _settings.clearConfig();
      if (!mounted) return;
      final AiProviderPreset? preset = aiPresetById(kDefaultAiPresetId);
      setState(() {
        _presetId = kDefaultAiPresetId;
        _baseUrlCtrl.text = preset?.baseUrl ?? '';
        _modelCtrl.text = preset?.defaultModel ?? '';
        _apiKeyCtrl.text = '';
        _thinking = false;
        _clearing = false;
        _testOk = null;
        _testMessage = '';
        _modelError = '';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已清空 AI 配置')),
      );
    } catch (e) {
      debugPrint('清空 AI 配置失败：$e');
      if (!mounted) return;
      setState(() => _clearing = false);
      showSettingsSaveFailed(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final TextStyle? secondary = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      height: 1.55,
    );
    final AiProviderPreset? preset = aiPresetById(_presetId);
    final String presetNote = preset?.note ?? '';

    return Scaffold(
      appBar: AppBar(title: const Text('AI 解读设置')),
      body: _loading
          ? const SizedBox.shrink()
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                  child: Text(
                    '灵课记不内置模型，也不经过中转服务器。填写你自己的模型接口后，'
                    '只在点「请 AI 解读」时由手机直连服务商；费用由你的服务商账户承担，不在本应用内扣费。',
                    style: secondary,
                  ),
                ),
                LingkeCard(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        lingkeSectionTitle(context, '模型服务商'),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: <Widget>[
                            for (final AiProviderPreset item
                                in kAiProviderPresets)
                              ChoiceChip(
                                key: ValueKey<String>(
                                  'ai-preset-${item.id}',
                                ),
                                label: Text(item.label),
                                selected: _presetId == item.id,
                                onSelected: (_) => _selectPreset(item),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        lingkeLabeledField(
                          context,
                          '接口地址',
                          TextField(
                            key: const ValueKey<String>('ai-base-url-field'),
                            controller: _baseUrlCtrl,
                            keyboardType: TextInputType.url,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: lingkeFieldDecoration(
                              context,
                              hintText: 'https://api.deepseek.com',
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '只接受 https://；本机地址（localhost / 127.0.0.1）可用 http://。',
                          style: secondary,
                        ),
                        const SizedBox(height: 12),
                        lingkeLabeledField(
                          context,
                          'API Key',
                          TextField(
                            key: const ValueKey<String>('ai-api-key-field'),
                            controller: _apiKeyCtrl,
                            obscureText: _obscureKey,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: lingkeFieldDecoration(
                              context,
                              hintText: 'sk-…',
                              suffixIcon: IconButton(
                                tooltip: _obscureKey ? '显示 Key' : '隐藏 Key',
                                onPressed: () => setState(
                                  () => _obscureKey = !_obscureKey,
                                ),
                                icon: Icon(
                                  _obscureKey
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  size: 18,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Key 只保存在这台手机上，不随备份导出，也不会发给接口地址以外的任何地方。',
                          style: secondary,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: <Widget>[
                            Text(
                              '模型',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const Spacer(),
                            TextButton.icon(
                              key: const ValueKey<String>(
                                'ai-fetch-models-button',
                              ),
                              onPressed: _fetchingModels ? null : _fetchModels,
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                minimumSize: const Size(0, 32),
                                tapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                              ),
                              icon: _fetchingModels
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.cloud_download_outlined,
                                      size: 16,
                                    ),
                              label: Text(
                                _fetchingModels ? '获取中…' : '获取模型',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Semantics(
                          label: '模型',
                          child: TextField(
                            key: const ValueKey<String>('ai-model-field'),
                            controller: _modelCtrl,
                            autocorrect: false,
                            enableSuggestions: false,
                            onChanged: (_) {
                              if (_modelError.isNotEmpty) {
                                setState(() => _modelError = '');
                              }
                            },
                            decoration: lingkeFieldDecoration(
                              context,
                              hintText: 'deepseek-flash',
                              hasError: _modelError.isNotEmpty,
                            ),
                          ),
                        ),
                        if (_modelError.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 6),
                          Text(
                            _modelError,
                            key: const ValueKey<String>('ai-model-error'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.error,
                              height: 1.5,
                            ),
                          ),
                        ],
                        if (presetNote.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 6),
                          Text(presetNote, style: secondary),
                        ],
                        const SizedBox(height: 10),
                        SwitchListTile(
                          key: const ValueKey<String>('ai-thinking-switch'),
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: _thinking,
                          onChanged: (bool value) => setState(() {
                            _thinking = value;
                            _testOk = null;
                            _testMessage = '';
                          }),
                          title: const Text('开启思考'),
                          subtitle: Text(
                            '让模型先推理再作答，更慢、消耗更多 token。仅对 DeepSeek 预设生效；日常解读建议关闭。',
                            style: secondary,
                          ),
                        ),
                        if (_testMessage.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 4),
                          _feedbackBanner(context),
                        ],
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          key: const ValueKey<String>('ai-test-button'),
                          onPressed: _testing ? null : _testConnection,
                          icon: _testing
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.wifi_tethering_outlined,
                                  size: 18,
                                ),
                          label: Text(_testing ? '测试中…' : '测试连接'),
                        ),
                        const SizedBox(height: 8),
                        FilledButton(
                          key: const ValueKey<String>('ai-save-button'),
                          onPressed: _saving ? null : _save,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                          ),
                          child: Text(_saving ? '保存中…' : '保存'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: const ValueKey<String>('ai-clear-button'),
                    onPressed: _clearing ? null : _clear,
                    style: TextButton.styleFrom(foregroundColor: colors.error),
                    child: Text(_clearing ? '清空中…' : '清空配置'),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
                  child: Text(
                    '解读结果固定保存在本机，随完整备份导出；分享长图里不带 AI 摘要。',
                    style: secondary,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _feedbackBanner(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool ok = _testOk == true;
    final Color tone = ok ? colors.primary : colors.error;
    return Container(
      key: const ValueKey<String>('ai-test-result'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tone.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            ok ? Icons.check_circle_outline : Icons.error_outline,
            size: 17,
            color: tone,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _testMessage,
              style: theme.textTheme.bodySmall?.copyWith(
                color: ok ? colors.onSurface : colors.error,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 获取到的模型列表：底部面板里选一项填回模型输入框，模型多时可筛选。
class _AiModelPickerSheet extends StatefulWidget {
  const _AiModelPickerSheet({required this.models, required this.selected});

  final List<String> models;
  final String selected;

  @override
  State<_AiModelPickerSheet> createState() => _AiModelPickerSheetState();
}

class _AiModelPickerSheetState extends State<_AiModelPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String keyword = _searchCtrl.text.trim().toLowerCase();
    final List<String> filtered = keyword.isEmpty
        ? widget.models
        : widget.models
            .where((String m) => m.toLowerCase().contains(keyword))
            .toList();
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Text('选择模型', style: theme.textTheme.titleLarge),
                  const SizedBox(width: 8),
                  Text(
                    '${widget.models.length} 个',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '来自接口的 /models 列表，点一项填进模型输入框。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (widget.models.length > 8) ...<Widget>[
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey<String>('ai-model-search-field'),
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: lingkeFieldDecoration(
                    context,
                    hintText: '筛选模型名',
                    prefixIcon: const Icon(Icons.search, size: 18),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Flexible(
                child: filtered.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          '没有匹配的模型',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView(
                        shrinkWrap: true,
                        children: <Widget>[
                          for (final String model in filtered)
                            ListTile(
                              key: ValueKey<String>('ai-model-option-$model'),
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              title: Text(
                                model,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: model == widget.selected
                                  ? Icon(
                                      Icons.check,
                                      size: 18,
                                      color: colors.primary,
                                    )
                                  : null,
                              onTap: () =>
                                  Navigator.of(context).pop(model),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}