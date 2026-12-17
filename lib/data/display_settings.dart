import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;

import 'app_settings_db.dart';
import 'record_sort.dart';

/// 外观与显示相关设置在 app_setting 里的键。
const String kThemeModeSettingKey = 'theme_mode';
const String kFollowSystemTextScaleSettingKey = 'follow_system_text_scale';
const String kRecordListQuestionMaxLinesSettingKey =
    'record_list_question_max_lines';
const String kRecordListSortSettingKey = 'record_list_sort';

/// 存进库里的主题取值：不直接用枚举名，以后枚举变化也不影响旧数据。
const String kThemeModeSystem = 'system';
const String kThemeModeLight = 'light';
const String kThemeModeDark = 'dark';

/// 记录列表里问题最多显示几行；0 表示「全部」不截断。
const int kDefaultRecordListQuestionMaxLines = 2;
const int kMinRecordListQuestionMaxLines = 1;
const int kMaxRecordListQuestionMaxLines = 5;
const int kUnlimitedRecordListQuestionMaxLines = 0;

/// 根部要立刻响应的显示状态。设置页改完直接更新这里，界面不用重进才生效。
final ValueNotifier<ThemeMode> kThemeMode = ValueNotifier<ThemeMode>(
  ThemeMode.system,
);
final ValueNotifier<bool> kFollowSystemTextScale = ValueNotifier<bool>(false);
final ValueNotifier<int> kRecordListQuestionMaxLines = ValueNotifier<int>(
  kDefaultRecordListQuestionMaxLines,
);

String themeModeToSetting(ThemeMode mode) {
  switch (mode) {
    case ThemeMode.light:
      return kThemeModeLight;
    case ThemeMode.dark:
      return kThemeModeDark;
    case ThemeMode.system:
      return kThemeModeSystem;
  }
}

/// 认不出来的值一律当「跟随系统」，不让一条脏数据把界面卡在某个模式里。
ThemeMode themeModeFromSetting(String? value) {
  switch (value) {
    case kThemeModeLight:
      return ThemeMode.light;
    case kThemeModeDark:
      return ThemeMode.dark;
    default:
      return ThemeMode.system;
  }
}

bool followSystemTextScaleFromSetting(String? value) => value == 'true';

int questionMaxLinesFromSetting(String? value) {
  if (value == null) return kDefaultRecordListQuestionMaxLines;
  final int? parsed = int.tryParse(value.trim());
  if (parsed == null) return kDefaultRecordListQuestionMaxLines;
  if (parsed == kUnlimitedRecordListQuestionMaxLines) return parsed;
  if (parsed < kMinRecordListQuestionMaxLines ||
      parsed > kMaxRecordListQuestionMaxLines) {
    return kDefaultRecordListQuestionMaxLines;
  }
  return parsed;
}

/// 把界面传入的行数选项收进合法范围；认不出来的值回到默认。
int clampRecordListQuestionMaxLines(int value) {
  if (value == kUnlimitedRecordListQuestionMaxLines) return value;
  if (value < kMinRecordListQuestionMaxLines ||
      value > kMaxRecordListQuestionMaxLines) {
    return kDefaultRecordListQuestionMaxLines;
  }
  return value;
}

/// 外观与列表显示设置的读写接口；测试里可替换为内存实现。
abstract class DisplaySettingsSource {
  Future<ThemeMode> loadThemeMode();
  Future<void> saveThemeMode(ThemeMode mode);

  Future<bool> loadFollowSystemTextScale();
  Future<void> saveFollowSystemTextScale(bool value);

  Future<int> loadRecordListQuestionMaxLines();
  Future<void> saveRecordListQuestionMaxLines(int value);

  Future<RecordListSort> loadRecordListSort();
  Future<void> saveRecordListSort(RecordListSort sort);
}

class AppDisplaySettings implements DisplaySettingsSource {
  const AppDisplaySettings();

  @override
  Future<ThemeMode> loadThemeMode() async => themeModeFromSetting(
    await AppSettingsDb.instance.getString(kThemeModeSettingKey),
  );

  @override
  Future<void> saveThemeMode(ThemeMode mode) => AppSettingsDb.instance
      .setString(kThemeModeSettingKey, themeModeToSetting(mode));

  @override
  Future<bool> loadFollowSystemTextScale() async =>
      followSystemTextScaleFromSetting(
        await AppSettingsDb.instance.getString(
          kFollowSystemTextScaleSettingKey,
        ),
      );

  @override
  Future<void> saveFollowSystemTextScale(bool value) => AppSettingsDb.instance
      .setString(kFollowSystemTextScaleSettingKey, value ? 'true' : 'false');

  @override
  Future<int> loadRecordListQuestionMaxLines() async =>
      questionMaxLinesFromSetting(
        await AppSettingsDb.instance.getString(
          kRecordListQuestionMaxLinesSettingKey,
        ),
      );

  @override
  Future<void> saveRecordListQuestionMaxLines(int value) => AppSettingsDb
      .instance
      .setString(kRecordListQuestionMaxLinesSettingKey, value.toString());

  @override
  Future<RecordListSort> loadRecordListSort() async => RecordListSort.fromId(
    await AppSettingsDb.instance.getString(kRecordListSortSettingKey),
  );

  @override
  Future<void> saveRecordListSort(RecordListSort sort) =>
      AppSettingsDb.instance.setString(kRecordListSortSettingKey, sort.id);
}

/// 启动或覆盖恢复后把显示设置读回全局状态；读失败保持当前值，不拦着 App 起来。
Future<void> loadDisplayIntoNotifiers(DisplaySettingsSource source) async {
  try {
    final ThemeMode mode = await source.loadThemeMode();
    kThemeMode.value = mode;
  } catch (e) {
    debugPrint('读取主题设置失败：$e');
  }
  try {
    final bool follow = await source.loadFollowSystemTextScale();
    kFollowSystemTextScale.value = follow;
  } catch (e) {
    debugPrint('读取字号设置失败：$e');
  }
  try {
    final int lines = await source.loadRecordListQuestionMaxLines();
    kRecordListQuestionMaxLines.value = lines;
  } catch (e) {
    debugPrint('读取列表问题行数失败：$e');
  }
}
