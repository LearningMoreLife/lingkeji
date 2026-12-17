import 'app_settings_db.dart';
import 'pack_registry.dart';

/// app_setting 里保存观音灵课课本版本的键，值为底本 id。
const String kGuanyinEditionSettingKey = 'guanyin_edition';

/// 把读到的版本 id 规范化；缺失或未知值一律回退默认的灵岩山寺流通版。
String normalizeGuanyinEditionId(String? raw) =>
    kGuanyinPack.resolveEditionId(raw);

/// 观音灵课底本选择的读写接口；测试里可替换为内存实现。
abstract class EditionSettingsSource {
  Future<String> loadGuanyinEditionId();

  Future<void> saveGuanyinEditionId(String editionId);
}

class AppEditionSettings implements EditionSettingsSource {
  const AppEditionSettings();

  @override
  Future<String> loadGuanyinEditionId() async {
    final String? raw =
        await AppSettingsDb.instance.getString(kGuanyinEditionSettingKey);
    return normalizeGuanyinEditionId(raw);
  }

  @override
  Future<void> saveGuanyinEditionId(String editionId) async {
    await AppSettingsDb.instance
        .setString(kGuanyinEditionSettingKey, normalizeGuanyinEditionId(editionId));
  }
}