import 'package:flutter/services.dart' show AssetBundle;

import '../models/divination_pack.dart';
import '../models/lesson.dart';
import 'lesson_repository.dart';
import 'pack_registry.dart';

/// 已加载的全部内容包。页面只拿它，不再直接持有单个 repository。
class PackCatalog {
  PackCatalog(Iterable<LessonRepository> repositories)
      : _byId = <String, LessonRepository>{
          for (final LessonRepository repository in repositories)
            repository.pack.id: repository,
        };

  final Map<String, LessonRepository> _byId;

  static Future<PackCatalog> load({AssetBundle? bundle}) async {
    final List<LessonRepository> repositories = <LessonRepository>[];
    for (final DivinationPack pack in kDivinationPacks) {
      repositories.add(
        await LessonRepository.load(pack: pack, bundle: bundle),
      );
    }
    return PackCatalog(repositories);
  }

  /// 按注册表顺序返回已加载的内容包。
  List<DivinationPack> get packs => <DivinationPack>[
        for (final DivinationPack pack in kDivinationPacks)
          if (_byId.containsKey(pack.id)) pack,
      ];

  LessonRepository? repositoryOf(String packId) => _byId[packId];

  /// 找不到时退回观音灵课，保证旧记录（默认 guanyin）始终可读。
  LessonRepository repoFor(String packId) =>
      _byId[packId] ?? _byId[kGuanyinPackId]!;

  DivinationPack packOf(String packId) =>
      repositoryOf(packId)?.pack ?? kGuanyinPack;

  Lesson? lesson(String packId, int lessonId) =>
      repositoryOf(packId)?.byId(lessonId);

  /// 第一个启用的内容包；全部被关掉时退回注册表首个。
  DivinationPack firstEnabled(Set<String> enabledIds) {
    for (final DivinationPack pack in packs) {
      if (enabledIds.contains(pack.id)) return pack;
    }
    return packs.isEmpty ? kGuanyinPack : packs.first;
  }
}