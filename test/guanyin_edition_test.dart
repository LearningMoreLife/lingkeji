import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/data/backup_settings.dart';
import 'package:lingkeji/data/edition_settings.dart';
import 'package:lingkeji/data/lesson_repository.dart';
import 'package:lingkeji/data/pack_catalog.dart';
import 'package:lingkeji/data/pack_registry.dart';
import 'package:lingkeji/models/divination_pack.dart';
import 'package:lingkeji/models/lesson.dart';

void main() {
  test('默认底本是灵岩山寺流通版，另提供华藏净宗学会版可切换', () {
    expect(kGuanyinPack.hasEditions, isTrue);
    expect(kGuanyinPack.resolveEditionId(null), kGuanyinLingyanEditionId);
    expect(kGuanyinPack.resolveEditionId('unknown'), kGuanyinLingyanEditionId);
    expect(kGuanyinPack.resolveEditionId(kGuanyinHuazangEditionId),
        kGuanyinHuazangEditionId);
    expect(kGuanyinPack.editions.map((PackEdition e) => e.id),
        <String>[kGuanyinLingyanEditionId, kGuanyinHuazangEditionId]);
    expect(kGuanyinPack.assetPath, kGuanyinLingyanEdition.assetPath);
    expect(kGuanyinPack.sourceLabel, kGuanyinLingyanEdition.sourceLabel);

    expect(kWenshuPack.hasEditions, isFalse);
    expect(kWenshuPack.resolveEditionId(null), '');
    expect(kWenshuPack.resolveEditionId('anything'), '');

    expect(normalizeGuanyinEditionId(null), kGuanyinLingyanEditionId);
    expect(normalizeGuanyinEditionId(''), kGuanyinLingyanEditionId);
    expect(normalizeGuanyinEditionId('bad'), kGuanyinLingyanEditionId);
    expect(normalizeGuanyinEditionId(kGuanyinHuazangEditionId),
        kGuanyinHuazangEditionId);
  });

  test('底本选择属于阅读设置，随完整备份导出', () {
    expect(isDeviceLocalSettingKey(kGuanyinEditionSettingKey), isFalse);
  });

  test('两份底本数据各自完整，且保留各自用字', () {
    final LessonRepository lingyan = LessonRepository.fromJsonString(
      File(kGuanyinLingyanEdition.assetPath).readAsStringSync(),
      pack: kGuanyinPack.withEdition(kGuanyinLingyanEdition),
    );
    final LessonRepository huazang = LessonRepository.fromJsonString(
      File(kGuanyinHuazangEdition.assetPath).readAsStringSync(),
      pack: kGuanyinPack.withEdition(kGuanyinHuazangEdition),
    );

    for (final LessonRepository repo in <LessonRepository>[lingyan, huazang]) {
      expect(repo.lessons.length, 32);
      expect(repo.pack.id, kGuanyinPackId);
      expect(repo.lessons.map((Lesson l) => l.pattern).toSet().length, 32);
      expect(repo.frontMatter, isNotEmpty);
    }

    expect(lingyan.pack.sourceLabel, contains('灵岩山寺流通版'));
    expect(huazang.pack.sourceLabel, contains('华藏净宗学会'));
    expect(lingyan.byId(11)!.name, '百逢卦');
    expect(huazang.byId(11)!.name, '百达卦');
    expect(lingyan.byId(2)!.explanation[1], '病人疴瘥离床席。凡事经营有理。');
    expect(huazang.byId(2)!.explanation[1], '病人痊瘥离床席，凡事经营有理。');
    expect(lingyan.byId(3)!.verse[2], '喜逢戊巳日');
    expect(huazang.byId(3)!.verse[2], '喜逢戊己日');
    expect(lingyan.byId(32)!.verse[2], '如屈石窑内');
    expect(huazang.byId(32)!.verse[2], '如屈石窟内');
  });

  test('PackCatalog 默认加载灵岩山版，可按设置加载或切换华藏版', () async {
    final PackCatalog catalog = await PackCatalog.load(
      bundle: _FileAssetBundle(),
    );
    expect(catalog.guanyinEditionId, kGuanyinLingyanEditionId);
    expect(catalog.repoFor(kGuanyinPackId).byId(11)!.name, '百逢卦');
    expect(catalog.packOf(kGuanyinPackId).id, kGuanyinPackId);
    expect(catalog.packOf(kGuanyinPackId).sourceLabel, contains('灵岩山寺'));
    expect(catalog.packs.first.id, kGuanyinPackId);

    final PackCatalog huazang =
        catalog.withGuanyinEdition(kGuanyinHuazangEditionId);
    expect(huazang.guanyinEditionId, kGuanyinHuazangEditionId);
    expect(huazang.repoFor(kGuanyinPackId).byId(11)!.name, '百达卦');
    expect(huazang.packOf(kGuanyinPackId).id, kGuanyinPackId);
    expect(huazang.packOf(kGuanyinPackId).sourceLabel, contains('华藏'));
    expect(huazang.packOf(kGuanyinPackId).displayName, '观音灵课');
    // 原 catalog 不被改动
    expect(catalog.guanyinEditionId, kGuanyinLingyanEditionId);
    expect(catalog.repoFor(kGuanyinPackId).byId(11)!.name, '百逢卦');

    // 切回默认与未知值都回退灵岩山版
    expect(
      huazang.withGuanyinEdition(null).guanyinEditionId,
      kGuanyinLingyanEditionId,
    );
    expect(
      huazang.withGuanyinEdition('bad').repoFor(kGuanyinPackId).byId(11)!.name,
      '百逢卦',
    );

    // 加载时直接指定华藏版 / 指定未知值
    final PackCatalog loadedHuazang = await PackCatalog.load(
      bundle: _FileAssetBundle(),
      editionIds: <String, String>{
        kGuanyinPackId: kGuanyinHuazangEditionId,
      },
    );
    expect(loadedHuazang.guanyinEditionId, kGuanyinHuazangEditionId);
    expect(loadedHuazang.repoFor(kGuanyinPackId).byId(11)!.name, '百达卦');

    final PackCatalog loadedUnknown = await PackCatalog.load(
      bundle: _FileAssetBundle(),
      editionIds: <String, String>{kGuanyinPackId: 'bad'},
    );
    expect(loadedUnknown.guanyinEditionId, kGuanyinLingyanEditionId);
  });
}

/// 测试里直接从工程目录读 assets 文件，模拟 AssetBundle。
class _FileAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final Uint8List bytes = await File(key).readAsBytes();
    return ByteData.sublistView(bytes);
  }
}