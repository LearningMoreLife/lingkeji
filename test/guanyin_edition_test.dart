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
  test('默认底本是弘化社版，另提供灵岩山寺流通版与华藏净宗学会版可切换', () {
    expect(kGuanyinPack.hasEditions, isTrue);
    expect(kGuanyinPack.resolveEditionId(null), kGuanyinHonghuasheEditionId);
    expect(kGuanyinPack.resolveEditionId('unknown'),
        kGuanyinHonghuasheEditionId);
    expect(kGuanyinPack.resolveEditionId(kGuanyinLingyanEditionId),
        kGuanyinLingyanEditionId);
    expect(kGuanyinPack.resolveEditionId(kGuanyinHuazangEditionId),
        kGuanyinHuazangEditionId);
    expect(kGuanyinPack.resolveEditionId(kGuanyinHonghuasheEditionId),
        kGuanyinHonghuasheEditionId);
    expect(kGuanyinPack.editions.map((PackEdition e) => e.id), <String>[
      kGuanyinLingyanEditionId,
      kGuanyinHuazangEditionId,
      kGuanyinHonghuasheEditionId,
    ]);
    expect(kGuanyinPack.assetPath, kGuanyinHonghuasheEdition.assetPath);
    expect(kGuanyinPack.sourceLabel, kGuanyinHonghuasheEdition.sourceLabel);

    expect(kWenshuPack.hasEditions, isFalse);
    expect(kWenshuPack.resolveEditionId(null), '');
    expect(kWenshuPack.resolveEditionId('anything'), '');

    expect(normalizeGuanyinEditionId(null), kGuanyinHonghuasheEditionId);
    expect(normalizeGuanyinEditionId(''), kGuanyinHonghuasheEditionId);
    expect(normalizeGuanyinEditionId('bad'), kGuanyinHonghuasheEditionId);
    expect(normalizeGuanyinEditionId(kGuanyinLingyanEditionId),
        kGuanyinLingyanEditionId);
    expect(normalizeGuanyinEditionId(kGuanyinHuazangEditionId),
        kGuanyinHuazangEditionId);
    expect(normalizeGuanyinEditionId(kGuanyinHonghuasheEditionId),
        kGuanyinHonghuasheEditionId);
  });

  test('底本选择属于阅读设置，随完整备份导出', () {
    expect(isDeviceLocalSettingKey(kGuanyinEditionSettingKey), isFalse);
  });

  test('三份底本数据各自完整，且保留各自用字', () {
    final LessonRepository lingyan = LessonRepository.fromJsonString(
      File(kGuanyinLingyanEdition.assetPath).readAsStringSync(),
      pack: kGuanyinPack.withEdition(kGuanyinLingyanEdition),
    );
    final LessonRepository huazang = LessonRepository.fromJsonString(
      File(kGuanyinHuazangEdition.assetPath).readAsStringSync(),
      pack: kGuanyinPack.withEdition(kGuanyinHuazangEdition),
    );
    final LessonRepository honghuashe = LessonRepository.fromJsonString(
      File(kGuanyinHonghuasheEdition.assetPath).readAsStringSync(),
      pack: kGuanyinPack.withEdition(kGuanyinHonghuasheEdition),
    );

    for (final LessonRepository repo in <LessonRepository>[
      lingyan,
      huazang,
      honghuashe,
    ]) {
      expect(repo.lessons.length, 32);
      expect(repo.pack.id, kGuanyinPackId);
      expect(repo.lessons.map((Lesson l) => l.pattern).toSet().length, 32);
      expect(repo.frontMatter, isNotEmpty);
    }

    expect(lingyan.pack.sourceLabel, contains('灵岩山寺流通版'));
    expect(huazang.pack.sourceLabel, contains('华藏净宗学会'));
    expect(honghuashe.pack.sourceLabel, contains('弘化社'));

    expect(lingyan.byId(11)!.name, '百逢卦');
    expect(huazang.byId(11)!.name, '百达卦');
    expect(honghuashe.byId(11)!.name, '百达卦');

    expect(lingyan.byId(2)!.explanation[1], '病人疴瘥离床席。凡事经营有理。');
    expect(huazang.byId(2)!.explanation[1], '病人痊瘥离床席，凡事经营有理。');
    expect(honghuashe.byId(2)!.explanation[1], '病人痊瘥离床席。凡事经营有理。');

    expect(lingyan.byId(3)!.verse[2], '喜逢戊巳日');
    expect(huazang.byId(3)!.verse[2], '喜逢戊己日');
    expect(honghuashe.byId(3)!.verse[2], '喜逢戊已日');

    expect(lingyan.byId(16)!.explanation[0], '此卦丙已无战。自然百事安康。');
    expect(huazang.byId(16)!.explanation[0], '此卦丙己无战，自然百事安康。');
    expect(honghuashe.byId(16)!.explanation[0], '此卦丙巳无战。自然百事安康。');

    expect(lingyan.byId(17)!.verse[1], '官事只可和');
    expect(huazang.byId(17)!.verse[1], '官事只可和');
    expect(honghuashe.byId(17)!.verse[1], '官事只可和');

    expect(lingyan.byId(22)!.explanation[3], '炉香蒸处紫烟生。眷属安然吉庆。');
    expect(honghuashe.byId(22)!.explanation[3], '炉香爇处紫烟生。眷属安然吉庆。');
    expect(lingyan.byId(30)!.explanation[3], '宁看锦色耀重添。官禄增崇荣显。');
    expect(honghuashe.byId(30)!.explanation[3], '伫看锦色耀重添。官禄增崇荣显。');

    expect(lingyan.byId(32)!.verse[2], '如屈石窑内');
    expect(huazang.byId(32)!.verse[2], '如屈石窟内');
    expect(honghuashe.byId(32)!.verse[2], '如屈石窑内');

    // 卷首说明：灵岩山寺版与华藏版含「占卜铜钱制作」，弘化社版无此篇。
    expect(
      lingyan.frontMatter.map((OriginalNote n) => n.id),
      <String>['preface', 'method', 'dharma_words', 'verse', 'origin'],
    );
    expect(
      honghuashe.frontMatter.map((OriginalNote n) => n.id),
      <String>['preface', 'dharma_words', 'verse', 'origin'],
    );
    expect(
      huazang.frontMatter.map((OriginalNote n) => n.id),
      contains('method'),
    );
    expect(
      honghuashe.frontMatter.any((OriginalNote n) => n.id == 'method'),
      isFalse,
    );
  });

  test('PackCatalog 默认加载弘化社版，可按设置加载或切换另两个底本', () async {
    final PackCatalog catalog = await PackCatalog.load(
      bundle: _FileAssetBundle(),
    );
    expect(catalog.guanyinEditionId, kGuanyinHonghuasheEditionId);
    expect(catalog.repoFor(kGuanyinPackId).byId(11)!.name, '百达卦');
    expect(catalog.repoFor(kGuanyinPackId).byId(17)!.verse[1], '官事只可和');
    expect(catalog.packOf(kGuanyinPackId).id, kGuanyinPackId);
    expect(catalog.packOf(kGuanyinPackId).sourceLabel, contains('弘化社'));
    expect(catalog.packs.first.id, kGuanyinPackId);

    final PackCatalog lingyan =
        catalog.withGuanyinEdition(kGuanyinLingyanEditionId);
    expect(lingyan.guanyinEditionId, kGuanyinLingyanEditionId);
    expect(lingyan.repoFor(kGuanyinPackId).byId(11)!.name, '百逢卦');
    expect(lingyan.repoFor(kGuanyinPackId).byId(17)!.verse[1], '官事只可和');
    expect(lingyan.packOf(kGuanyinPackId).id, kGuanyinPackId);
    expect(lingyan.packOf(kGuanyinPackId).sourceLabel, contains('灵岩山寺'));

    final PackCatalog huazang =
        catalog.withGuanyinEdition(kGuanyinHuazangEditionId);
    expect(huazang.guanyinEditionId, kGuanyinHuazangEditionId);
    expect(huazang.repoFor(kGuanyinPackId).byId(11)!.name, '百达卦');
    expect(huazang.repoFor(kGuanyinPackId).byId(3)!.verse[2], '喜逢戊己日');
    expect(huazang.packOf(kGuanyinPackId).id, kGuanyinPackId);
    expect(huazang.packOf(kGuanyinPackId).sourceLabel, contains('华藏'));
    expect(huazang.packOf(kGuanyinPackId).displayName, '观音灵课');

    // 原 catalog 不被改动
    expect(catalog.guanyinEditionId, kGuanyinHonghuasheEditionId);
    expect(catalog.repoFor(kGuanyinPackId).byId(11)!.name, '百达卦');
    expect(catalog.repoFor(kGuanyinPackId).byId(17)!.verse[1], '官事只可和');

    // 切回默认与未知值都回退弘化社版
    expect(
      lingyan.withGuanyinEdition(null).guanyinEditionId,
      kGuanyinHonghuasheEditionId,
    );
    final PackCatalog fallback = huazang.withGuanyinEdition('bad');
    expect(fallback.guanyinEditionId, kGuanyinHonghuasheEditionId);
    expect(fallback.repoFor(kGuanyinPackId).byId(17)!.verse[1], '官事只可和');

    // 加载时直接指定灵岩山版 / 华藏版 / 未知值
    final PackCatalog loadedLingyan = await PackCatalog.load(
      bundle: _FileAssetBundle(),
      editionIds: <String, String>{
        kGuanyinPackId: kGuanyinLingyanEditionId,
      },
    );
    expect(loadedLingyan.guanyinEditionId, kGuanyinLingyanEditionId);
    expect(loadedLingyan.repoFor(kGuanyinPackId).byId(11)!.name, '百逢卦');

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
    expect(loadedUnknown.guanyinEditionId, kGuanyinHonghuasheEditionId);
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