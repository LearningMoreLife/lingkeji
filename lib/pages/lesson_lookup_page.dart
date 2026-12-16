import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/lesson_repository.dart';
import '../data/pack_catalog.dart';
import '../data/pack_registry.dart';
import '../models/coin_pattern.dart';
import '../models/dice_pair.dart';
import '../models/divination_pack.dart';
import '../models/lesson.dart';
import '../models/pack_labels.dart';
import '../widgets/app_card.dart';
import '../widgets/coin_pattern_input.dart';
import '../widgets/dice_pair_input.dart';
import '../widgets/lesson_content.dart';
import '../widgets/lesson_preview_card.dart';
import '../widgets/pack_badge.dart';
import 'lesson_detail_page.dart';
import 'original_notes_page.dart';

/// 内容查阅：按课种切换，编号顺序浏览、编号直查、关键词搜索；
/// 五钱课种（观音灵课）另有五钱卦象反查与原书说明。
/// 页面只读，查询行为不会自动产生个人记录。
class LessonLookupPage extends StatefulWidget {
  const LessonLookupPage({
    super.key,
    required this.catalog,
    this.enabledPackIds,
  });

  final PackCatalog catalog;
  final Set<String>? enabledPackIds;

  @override
  State<LessonLookupPage> createState() => _LessonLookupPageState();
}

class _LessonLookupPageState extends State<LessonLookupPage> {
  final TextEditingController _lessonIdCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();

  late String _packId;
  List<CoinState> _coins = kUnsetCoins;
  int? _patternLessonId;
  int? _lookupFather;
  int? _lookupMother;
  int? _directLessonId;
  String? _directError;
  String _keyword = '';

  @override
  void initState() {
    super.initState();
    _packId = _firstPack().id;
  }

  @override
  void didUpdateWidget(covariant LessonLookupPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_enabledPacks.any((DivinationPack p) => p.id == _packId)) {
      _resetForPack(_firstPack().id);
    }
  }

  @override
  void dispose() {
    _lessonIdCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Set<String> get _effectiveEnabled => widget.enabledPackIds ??
      widget.catalog.packs.map((DivinationPack pack) => pack.id).toSet();

  List<DivinationPack> get _enabledPacks => widget.catalog.packs
      .where((DivinationPack pack) => _effectiveEnabled.contains(pack.id))
      .toList(growable: false);

  DivinationPack _firstPack() {
    final List<DivinationPack> packs = _enabledPacks;
    if (packs.isNotEmpty) return packs.first;
    final List<DivinationPack> all = widget.catalog.packs;
    return all.isEmpty ? kGuanyinPack : all.first;
  }

  DivinationPack get _pack => widget.catalog.packOf(_packId);

  LessonRepository get _repo => widget.catalog.repoFor(_packId);

  void _resetForPack(String packId) {
    _packId = packId;
    _coins = kUnsetCoins;
    _patternLessonId = null;
    _lookupFather = null;
    _lookupMother = null;
    _directLessonId = null;
    _directError = null;
    _keyword = '';
    _lessonIdCtrl.clear();
    _searchCtrl.clear();
  }

  void _selectPack(String packId) {
    if (packId == _packId) return;
    setState(() => _resetForPack(packId));
  }

  void _onPatternChanged(List<CoinState> next) {
    final String? pattern = patternForStates(next);
    setState(() {
      _coins = next;
      _patternLessonId =
          pattern == null ? null : _repo.byPattern(pattern)?.id;
    });
  }

  void _onLessonIdChanged(String value) {
    final DivinationPack pack = _pack;
    final String text = value.trim();
    setState(() {
      if (text.isEmpty) {
        _directLessonId = null;
        _directError = null;
        return;
      }
      final int? id = int.tryParse(text);
      if (id == null ||
          id < 1 ||
          id > pack.entryCount ||
          _repo.byId(id) == null) {
        _directLessonId = null;
        _directError = '请输入 1–${pack.entryCount} 的${pack.unit}号';
      } else {
        _directLessonId = id;
        _directError = null;
      }
    });
  }

  void _openLesson(Lesson lesson) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LessonDetailPage(lesson: lesson, pack: _pack),
      ),
    );
  }

  Widget _patternResult(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    if (_patternLessonId != null) {
      final Lesson lesson = _repo.byId(_patternLessonId!)!;
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: LessonPreviewCard(
          key: const ValueKey<String>('pattern-match'),
          lesson: lesson,
          pack: _pack,
          onTap: () => _openLesson(lesson),
        ),
      );
    }
    final int unsetCount =
        _coins.where((CoinState s) => s == CoinState.unset).length;
    final String hint = unsetCount == 5
        ? '点选五个位置的字面或幕面，全部确定后自动匹配对应${_pack.listLabel}。'
        : '还有 $unsetCount 个位置未输入，全部确定后显示匹配结果。';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        hint,
        key: const ValueKey<String>('pattern-hint'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.onSurfaceVariant,
          height: 1.5,
        ),
      ),
    );
  }

  Widget _directResult(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final DivinationPack pack = _pack;
    if (_directError != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          _directError!,
          key: const ValueKey<String>('direct-error'),
          style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
        ),
      );
    }
    if (_directLessonId == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          '输入 1–${pack.entryCount} 的${pack.unit}号查看对应${pack.listLabel}。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      );
    }
    final Lesson? lesson = _repo.byId(_directLessonId!);
    if (lesson == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: LessonPreviewCard(
        key: const ValueKey<String>('direct-match'),
        lesson: lesson,
        pack: pack,
        onTap: () => _openLesson(lesson),
      ),
    );
  }

  Widget _directLookupCard(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final DivinationPack pack = _pack;
    return LingkeCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  '${pack.unit}号直查',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('lesson-id-lookup'),
                    controller: _lessonIdCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    decoration: lingkeFieldDecoration(
                      context,
                      hintText: '输入 1–${pack.entryCount} 的${pack.unit}号',
                      hasError: _directError != null,
                    ),
                    onChanged: _onLessonIdChanged,
                  ),
                ),
              ],
            ),
            _directResult(context),
          ],
        ),
      ),
    );
  }

  Widget _patternLookupCard(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return LingkeCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '五钱卦象反查',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                Text(
                  '字面 → 幕面 ○ → 空',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            CoinPatternInput(
              values: _coins,
              onChanged: _onPatternChanged,
            ),
            _patternResult(context),
          ],
        ),
      ),
    );
  }

  Widget _diceLookupCard(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String pattern = dicePairPattern(_lookupFather, _lookupMother);
    final Lesson? lesson = pattern.isEmpty ? null : _repo.byPattern(pattern);
    final String hint;
    if (pattern.isEmpty) {
      hint = '依次选择佛父骰、佛母骰，自动匹配对应卦。';
    } else if (lesson == null) {
      hint = '此卦象暂无对应条目';
    } else {
      hint = '';
    }
    return LingkeCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '双骰起卦反查',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                Text(
                  '六字 · 六方 · 三十六卦',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            DicePairInput(
              father: _lookupFather,
              mother: _lookupMother,
              fatherPrefix: 'lookup-die-father',
              motherPrefix: 'lookup-die-mother',
              onChanged: (int? father, int? mother) {
                setState(() {
                  _lookupFather = father;
                  _lookupMother = mother;
                });
              },
            ),
            if (lesson != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: LessonPreviewCard(
                  key: const ValueKey<String>('dice-match'),
                  lesson: lesson,
                  pack: _pack,
                  onTap: () => _openLesson(lesson),
                ),
              )
            else if (hint.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  hint,
                  key: const ValueKey<String>('dice-lookup-hint'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _lessonRowCard(BuildContext context, Lesson lesson) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final DivinationPack pack = _pack;
    final Color accent = pack.accentFor(theme.brightness);
    final String displayName =
        lesson.name.isNotEmpty ? lesson.name : lessonRefLabel(pack, lesson);
    final String tileLabel = lessonTileLabel(pack, lesson);
    final String summary = lesson.summaryLine;
    return LingkeCard(
      key: ValueKey<String>('lesson-row-${lesson.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onTap: () => _openLesson(lesson),
      child: Row(
        children: <Widget>[
          Container(
            width: 40,
            height: 46,
            decoration: BoxDecoration(
              color: pack.softFor(theme.brightness),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  tileLabel,
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w700,
                    fontSize: pack.usesDice ? 12 : 16,
                    height: 1.1,
                  ),
                ),
                Text(
                  pack.unit,
                  style: TextStyle(
                    color: accent,
                    fontSize: 10,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    LessonGradeChip(grade: lesson.grade),
                  ],
                ),
                if (summary.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 5),
                  Text(
                    summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(Icons.chevron_right, size: 18, color: colors.onSurfaceVariant),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final DivinationPack pack = _pack;
    final LessonRepository repo = _repo;
    final List<Lesson> results = repo.search(_keyword);
    final String search = _keyword.trim();
    final List<DivinationPack> packs = _enabledPacks;
    return Scaffold(
      appBar: AppBar(
        title: const Text('查阅'),
        actions: <Widget>[
          if (repo.frontMatter.isNotEmpty)
            TextButton.icon(
              key: const ValueKey<String>('original-notes'),
              onPressed: () {
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => OriginalNotesPage(repository: repo),
                  ),
                );
              },
              icon: const Icon(Icons.auto_stories_outlined, size: 18),
              label: const Text('原书说明'),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: <Widget>[
          if (packs.length > 1)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: <Widget>[
                  for (int i = 0; i < packs.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(width: 8),
                    PackChip(
                      key: ValueKey<String>('lookup-pack-${packs[i].id}'),
                      label: packs[i].displayName,
                      pack: packs[i],
                      selected: packs[i].id == _packId,
                      onTap: () => _selectPack(packs[i].id),
                    ),
                  ],
                ],
              ),
            ),
          TextField(
            key: const ValueKey<String>('lesson-search'),
            controller: _searchCtrl,
            decoration: lingkeFieldDecoration(
              context,
              hintText: pack.searchHint,
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: search.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空搜索',
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _keyword = '');
                      },
                      icon: const Icon(Icons.close, size: 18),
                    ),
            ),
            onChanged: (String value) => setState(() => _keyword = value),
          ),
          const SizedBox(height: 12),
          if (pack.usesPattern) ...<Widget>[
            _patternLookupCard(context),
            const SizedBox(height: 10),
          ],
          if (pack.usesDice) ...<Widget>[
            _diceLookupCard(context),
            const SizedBox(height: 10),
          ],
          if (!pack.usesDice) _directLookupCard(context),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                Expanded(
                  child: Text(
                    search.isEmpty
                        ? '全部${pack.listLabel} · ${results.length} ${pack.unit}'
                        : '搜索结果 · ${results.length} ${pack.unit}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                if (pack.sample)
                  Text(
                    '示例数据 · 待替换真实底本',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (results.isEmpty)
            LingkeCard(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
                child: Text(
                  '没有找到匹配的${pack.listLabel}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else
            for (final Lesson lesson in results) ...<Widget>[
              _lessonRowCard(context, lesson),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}