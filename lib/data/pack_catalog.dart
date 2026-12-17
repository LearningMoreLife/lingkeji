import 'package:flutter/services.dart' show AssetBundle;

import '../models/divination_pack.dart';
import '../models/lesson.dart';
import 'lesson_repository.dart';
import 'pack_registry.dart';

/// 已加载的全部内容包。页面只拿它，不再直接持有单个 repository。
class PackCatalog {
  PackCatalog(Iterable<LessonRepository> repositories)
      : this._(
          byId: <String, LessonRepository>{
            for (final LessonRepository repository in repositories)
              repository.pack.id: repository,
          },
          variants: const <String, Map<String, LessonRepository>>{},
          selectedEditions: <String, String>{
            for (final LessonRepository repository in repositories)
              if (repository.pack.hasEditions)
                repository.pack.id: _editionIdOfRepository(repository),
          },
        );

  PackCatalog._({
    required this._byId,
    required this._variants,
    required this._selectedEditions,
  });

  final Map<String, LessonRepository> _byId;

  /// 多底本课种的全部已加载版本：packId -> editionId -> repository。
  final Map<String, Map<String, LessonRepository>> _variants;

  /// 多底本课种当前选中的版本：packId -> editionId。
  final Map<String, String> _selectedEditions;

  static String _editionIdOfRepository(LessonRepository repository) {
    final DivinationPack pack = repository.pack;
    for (final PackEdition edition in pack.editions) {
      if (edition.assetPath == pack.assetPath) return edition.id;
    }
    return pack.resolveEditionId(null);
  }

  /// 加载全部内容包；有多底本的课种会把所有版本一次加载进内存，切换无需再次读资源。
  static Future<PackCatalog> load({
    AssetBundle? bundle,
    Map<String, String> editionIds = const <String, String>{},
  }) async {
    final Map<String, LessonRepository> active =
        <String, LessonRepository>{};
    final Map<String, Map<String, LessonRepository>> variants =
        <String, Map<String, LessonRepository>>{};
    final Map<String, String> selectedEditions = <String, String>{};
    for (final DivinationPack pack in kDivinationPacks) {
      if (!pack.hasEditions) {
        active[pack.id] =
            await LessonRepository.load(pack: pack, bundle: bundle);
        continue;
      }
      final String chosen = pack.resolveEditionId(editionIds[pack.id]);
      final Map<String, LessonRepository> loaded =
          <String, LessonRepository>{};
      for (final PackEdition edition in pack.editions) {
        loaded[edition.id] = await LessonRepository.load(
          pack: pack.withEdition(edition),
          bundle: bundle,
        );
      }
      variants[pack.id] = loaded;
      selectedEditions[pack.id] = chosen;
      active[pack.id] = loaded[chosen]!;
    }
    return PackCatalog._(
      byId: active,
      variants: variants,
      selectedEditions: selectedEditions,
    );
  }

  /// 按注册表顺序返回已加载的内容包（包含当前选中底本的底本说明）。
  List<DivinationPack> get packs => <DivinationPack>[
        for (final DivinationPack pack in kDivinationPacks)
          if (_byId[pack.id] != null) _byId[pack.id]!.pack,
      ];

  /// 某个课种当前选中的底本 id；单底本课种返回空串。
  String editionIdOf(String packId) {
    final LessonRepository? repository = _byId[packId];
    if (repository == null) return '';
    return _selectedEditions[packId] ?? _editionIdOfRepository(repository);
  }

  String get guanyinEditionId => editionIdOf(kGuanyinPackId);

  /// 切换到观音灵课的另一个底本；id 未知或该版本未加载时原样返回。
  PackCatalog withGuanyinEdition(String? editionId) {
    final String resolved = kGuanyinPack.resolveEditionId(editionId);
    final LessonRepository? nextRepository =
        _variants[kGuanyinPackId]?[resolved];
    if (nextRepository == null) return this;
    if (resolved == guanyinEditionId &&
        identical(_byId[kGuanyinPackId], nextRepository)) {
      return this;
    }
    final Map<String, LessonRepository> nextById =
        Map<String, LessonRepository>.of(_byId);
    nextById[kGuanyinPackId] = nextRepository;
    final Map<String, String> nextSelected =
        Map<String, String>.of(_selectedEditions);
    nextSelected[kGuanyinPackId] = resolved;
    return PackCatalog._(
      byId: nextById,
      variants: _variants,
      selectedEditions: nextSelected,
    );
  }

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