import 'package:flutter/material.dart';

import '../data/display_settings.dart';
import '../widgets/app_card.dart';
import '../widgets/settings_widgets.dart';

/// 「外观与显示」二级页：主题、字号，以及记录列表里问题的显示行数。
///
/// 改动立即生效并写入 app_setting；写库失败时回退到改之前的状态并提示。
class AppearanceSettingsPage extends StatefulWidget {
  const AppearanceSettingsPage({super.key, this.settings});

  final DisplaySettingsSource? settings;

  @override
  State<AppearanceSettingsPage> createState() => _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState extends State<AppearanceSettingsPage> {
  bool _loading = true;
  bool _savingTheme = false;

  ThemeMode _themeMode = ThemeMode.system;
  bool _followSystemTextScale = false;
  int _questionMaxLines = kDefaultRecordListQuestionMaxLines;

  DisplaySettingsSource get _settings =>
      widget.settings ?? const AppDisplaySettings();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    ThemeMode themeMode = ThemeMode.system;
    bool follow = false;
    int lines = kDefaultRecordListQuestionMaxLines;
    try {
      themeMode = await _settings.loadThemeMode();
    } catch (e) {
      debugPrint('读取主题设置失败：$e');
    }
    try {
      follow = await _settings.loadFollowSystemTextScale();
    } catch (e) {
      debugPrint('读取字号设置失败：$e');
    }
    try {
      lines = await _settings.loadRecordListQuestionMaxLines();
    } catch (e) {
      debugPrint('读取列表问题行数失败：$e');
    }
    if (!mounted) return;
    setState(() {
      _themeMode = themeMode;
      _followSystemTextScale = follow;
      _questionMaxLines = lines;
      _loading = false;
    });
  }

  Future<void> _setThemeMode(ThemeMode mode) async {
    if (_savingTheme || mode == _themeMode) return;
    final ThemeMode previous = _themeMode;
    setState(() {
      _savingTheme = true;
      _themeMode = mode;
    });
    // 先让界面立刻换主题；写库失败再退回去，避免点完要等一次磁盘 IO
    kThemeMode.value = mode;
    try {
      await _settings.saveThemeMode(mode);
    } catch (e) {
      debugPrint('保存主题设置失败：$e');
      kThemeMode.value = previous;
      if (mounted) {
        setState(() => _themeMode = previous);
        showSettingsSaveFailed(context);
      }
    } finally {
      if (mounted) setState(() => _savingTheme = false);
    }
  }

  Future<bool> _setFollowSystemTextScale(bool value) async {
    try {
      await _settings.saveFollowSystemTextScale(value);
    } catch (e) {
      debugPrint('保存字号设置失败：$e');
      return false;
    }
    if (!mounted) return true;
    setState(() => _followSystemTextScale = value);
    kFollowSystemTextScale.value = value;
    return true;
  }

  Future<void> _setQuestionMaxLines(int value) async {
    if (value == _questionMaxLines) return;
    final int previous = _questionMaxLines;
    setState(() => _questionMaxLines = value);
    kRecordListQuestionMaxLines.value = value;
    try {
      await _settings.saveRecordListQuestionMaxLines(value);
    } catch (e) {
      debugPrint('保存列表问题行数失败：$e');
      kRecordListQuestionMaxLines.value = previous;
      if (mounted) {
        setState(() => _questionMaxLines = previous);
        showSettingsSaveFailed(context);
      }
    }
  }

  Widget _themeSection(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SettingsGroupLabel('主题'),
        LingkeCard(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SegmentedButton<ThemeMode>(
                  key: const ValueKey<String>('theme-mode-selector'),
                  showSelectedIcon: false,
                  segments: const <ButtonSegment<ThemeMode>>[
                    ButtonSegment<ThemeMode>(
                      value: ThemeMode.light,
                      label: Text('明亮'),
                    ),
                    ButtonSegment<ThemeMode>(
                      value: ThemeMode.dark,
                      label: Text('暗黑'),
                    ),
                    ButtonSegment<ThemeMode>(
                      value: ThemeMode.system,
                      label: Text('跟随系统'),
                    ),
                  ],
                  selected: <ThemeMode>{_themeMode},
                  onSelectionChanged: _loading || _savingTheme
                      ? null
                      : (Set<ThemeMode> selection) =>
                            _setThemeMode(selection.first),
                ),
                const SizedBox(height: 8),
                Text(
                  '跟随系统时，手机切到深色模式，本应用会自动跟着切换。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _textScaleSection(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SettingsGroupLabel('文字大小'),
        LingkeCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SettingsSwitchTile(
                key: const ValueKey<String>('follow-system-text-scale'),
                title: '跟随系统字体大小',
                subtitle: '关闭后固定使用标准字号，系统调到很大也不会撑大界面',
                value: _followSystemTextScale,
                onChanged: _setFollowSystemTextScale,
                enabled: !_loading,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  '关闭时，文字和按钮不会随系统的「大字模式」变大。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _questionLinesSection(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    const List<int> options = <int>[
      kMinRecordListQuestionMaxLines,
      2,
      3,
      4,
      kMaxRecordListQuestionMaxLines,
      kUnlimitedRecordListQuestionMaxLines,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SettingsGroupLabel('记录列表'),
        LingkeCard(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '问题最多显示几行',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '超出部分在列表卡片上省略；详情页始终完整显示。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final int option in options)
                      ChoiceChip(
                        key: ValueKey<String>('question-lines-$option'),
                        label: Text(
                          option == kUnlimitedRecordListQuestionMaxLines
                              ? '全部'
                              : '$option 行',
                        ),
                        selected: _questionMaxLines == option,
                        onSelected: _loading
                            ? null
                            : (bool selected) {
                                if (selected) _setQuestionMaxLines(option);
                              },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('外观与显示')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: <Widget>[
          _themeSection(context),
          _textScaleSection(context),
          _questionLinesSection(context),
        ],
      ),
    );
  }
}
