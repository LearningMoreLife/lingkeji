import 'app_settings_db.dart';
import 'pack_registry.dart';

/// app_setting 里保存启用内容包的键，值为逗号分隔的 pack id。
const String kEnabledPacksSettingKey = 'enabled_packs';

/// 内容包启停状态的读写接口；测试里可替换为内存实现。
abstract class PackSettingsSource {
  /// 返回 null 表示从未设置过（默认全部启用）。
  Future<Set<String>?> loadEnabledPackIds();

  Future<void> saveEnabledPackIds(Set<String> ids);
}

class AppPackSettings implements PackSettingsSource {
  const AppPackSettings();

  @override
  Future<Set<String>?> loadEnabledPackIds() async {
    final String? raw =
        await AppSettingsDb.instance.getString(kEnabledPacksSettingKey);
    if (raw == null) return null;
    final Set<String> ids = raw
        .split(',')
        .map((String id) => id.trim())
        .where((String id) => kAllPackIds.contains(id))
        .toSet();
    return ids.isEmpty ? null : ids;
  }

  @override
  Future<void> saveEnabledPackIds(Set<String> ids) async {
    final List<String> ordered = <String>[
      for (final String id in kAllPackIds)
        if (ids.contains(id)) id,
    ];
    await AppSettingsDb.instance
        .setString(kEnabledPacksSettingKey, ordered.join(','));
  }
}