import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_theme.dart';
import '../data/event_db.dart';
import '../data/lesson_repository.dart';
import '../data/pack_catalog.dart';
import '../data/pack_registry.dart';
import '../data/record_db.dart';
import '../models/coin_pattern.dart';
import '../models/dice_pair.dart';
import '../models/divination_pack.dart';
import '../models/lesson.dart';
import '../models/lesson_record.dart';
import '../models/record_tag.dart';
import '../models/verification_status.dart';
import '../utils/date_time_format.dart';
import '../widgets/app_card.dart';
import '../widgets/coin_pattern_input.dart';
import '../widgets/dice_pair_input.dart';
import '../widgets/event_picker.dart';
import '../widgets/kejie_note.dart';
import '../widgets/lesson_preview_card.dart';
import '../widgets/pack_badge.dart';
import '../widgets/tag_editor.dart';
import '../widgets/verification_selector.dart';

enum _InputMode { number, pattern }

/// 新增与编辑共用同一个页面。
///
/// 顶部选择课种：观音灵课按五钱卦象 / 课号录入（两者实时同步），
/// 关帝灵签、文殊卦按签号 / 卦号步进器或直接输入录入。
class RecordEditPage extends StatefulWidget {
  const RecordEditPage({
    super.key,
    required this.catalog,
    this.initialPackId,
    this.enabledPackIds,
    this.store,
    this.tagSource,
    this.eventSource,
    this.initial,
    this.clock,
  });

  final PackCatalog catalog;
  final String? initialPackId;
  final Set<String>? enabledPackIds;
  final RecordStore? store;
  final TagSource? tagSource;
  final EventSource? eventSource;
  final LessonRecord? initial;
  final DateTime Function()? clock;

  @override
  State<RecordEditPage> createState() => _RecordEditPageState();
}

class _RecordEditPageState extends State<RecordEditPage> {
  late final TextEditingController _questionCtrl;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _lessonIdCtrl;
  late final TextEditingController _numberCtrl;

  late String _packId;
  _InputMode _mode = _InputMode.pattern;
  List<CoinState> _coins = kUnsetCoins;
  int? _dieFather;
  int? _dieMother;
  int? _lessonId;
  String? _lessonError;
  bool _showValidation = false;
  late DateTime _divinedAt;
  late VerificationStatus _verification;
  int? _eventId;
  List<RecordTag> _tags = <RecordTag>[];
  bool _saving = false;
  bool _saved = false;

  // 进入页面时的初始值快照，用来判断返回时有没有填了一半的未保存内容
  late final String _initialPackIdValue;
  late final int? _initialLessonId;
  late final List<CoinState> _initialCoins;
  late final int? _initialDieFather;
  late final int? _initialDieMother;
  late final String _initialQuestion;
  late final String _initialNote;
  late final String _initialLessonIdText;
  late final String _initialNumberText;
  late final DateTime _initialDivinedAt;
  late final VerificationStatus _initialVerification;
  late final int? _initialEventId;
  late final List<RecordTag> _initialTags;

  bool get _isEditing => widget.initial != null;

  RecordStore get _store => widget.store ?? RecordDb.instance;

  DivinationPack get _pack => widget.catalog.packOf(_packId);

  LessonRepository get _repo => widget.catalog.repoFor(_packId);

  /// 当前底本卷首的课偈篇；只有观音灵课有，其它课种为 null。
  OriginalNote? get _verseNote => findVerseNote(_repo.frontMatter);

  DateTime _now() => (widget.clock ?? DateTime.now)();

  String _initialPackId() {
    final LessonRecord? initial = widget.initial;
    if (initial != null) return initial.packId;
    final String? preselected = widget.initialPackId;
    if (preselected != null &&
        widget.catalog.repositoryOf(preselected) != null) {
      return preselected;
    }
    final Set<String>? enabled = widget.enabledPackIds;
    if (enabled != null && enabled.isNotEmpty) {
      return widget.catalog.firstEnabled(enabled).id;
    }
    final List<DivinationPack> packs = widget.catalog.packs;
    return packs.isEmpty ? kGuanyinPack.id : packs.first.id;
  }

  @override
  void initState() {
    super.initState();
    final LessonRecord? initial = widget.initial;
    _packId = _initialPackId();
    _questionCtrl = TextEditingController(text: initial?.question ?? '');
    _noteCtrl = TextEditingController(text: initial?.note ?? '');
    _lessonIdCtrl =
        TextEditingController(text: initial == null ? '' : '${initial.lessonId}');
    _numberCtrl =
        TextEditingController(text: initial == null ? '' : '${initial.lessonId}');
    _divinedAt = initial?.divinedAt ?? _now();
    _verification = initial?.verification ?? VerificationStatus.pending;
    _eventId = initial?.eventId;
    _tags = List<RecordTag>.of(initial?.tags ?? const <RecordTag>[]);
    if (initial != null) {
      _lessonId = initial.lessonId;
      final Lesson? lesson = _repo.byId(initial.lessonId);
      _coins = lesson != null && lesson.hasPattern
          ? statesForPattern(lesson.pattern)
          : kUnsetCoins;
      if (_pack.usesDice && lesson != null) {
        final List<int>? pair = parseDicePairPattern(lesson.pattern);
        if (pair != null) {
          _dieFather = pair[0];
          _dieMother = pair[1];
        }
      }
    }
    _initialPackIdValue = _packId;
    _initialLessonId = _lessonId;
    _initialCoins = List<CoinState>.unmodifiable(_coins);
    _initialDieFather = _dieFather;
    _initialDieMother = _dieMother;
    _initialQuestion = _questionCtrl.text;
    _initialNote = _noteCtrl.text;
    _initialLessonIdText = _lessonIdCtrl.text;
    _initialNumberText = _numberCtrl.text;
    _initialDivinedAt = _divinedAt;
    _initialVerification = _verification;
    _initialEventId = _eventId;
    _initialTags = List<RecordTag>.unmodifiable(_tags);
  }

  bool get _hasUnsavedChanges {
    if (_saved) return false;
    return _packId != _initialPackIdValue ||
        _lessonId != _initialLessonId ||
        !_sameCoins(_coins, _initialCoins) ||
        _dieFather != _initialDieFather ||
        _dieMother != _initialDieMother ||
        _questionCtrl.text != _initialQuestion ||
        _noteCtrl.text != _initialNote ||
        _lessonIdCtrl.text != _initialLessonIdText ||
        _numberCtrl.text != _initialNumberText ||
        _divinedAt != _initialDivinedAt ||
        _verification != _initialVerification ||
        _eventId != _initialEventId ||
        !_sameTagIds(_tags, _initialTags);
  }

  bool _sameCoins(List<CoinState> a, List<CoinState> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  bool _sameTagIds(List<RecordTag> a, List<RecordTag> b) {
    if (a.length != b.length) return false;
    final Set<int> ids = a.map((RecordTag tag) => tag.id).toSet();
    return b.every((RecordTag tag) => ids.contains(tag.id));
  }

  Future<bool> _confirmExit() async {
    final bool? leave = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('放弃未保存的内容？'),
        content: Text(
          _isEditing ? '修改还没有保存，退出后会丢失。' : '这条记录还没有保存，退出后会丢失。',
        ),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('keep-editing'),
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('继续编辑'),
          ),
          TextButton(
            key: const ValueKey<String>('confirm-exit-edit'),
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    return leave == true;
  }

  @override
  void dispose() {
    _questionCtrl.dispose();
    _noteCtrl.dispose();
    _lessonIdCtrl.dispose();
    _numberCtrl.dispose();
    super.dispose();
  }

  List<DivinationPack> get _visiblePacks {
    final Set<String>? enabled = widget.enabledPackIds;
    return widget.catalog.packs
        .where((DivinationPack pack) =>
            enabled == null || enabled.contains(pack.id) || pack.id == _packId)
        .toList(growable: false);
  }

  void _switchPack(String packId) {
    if (packId == _packId || _saving) return;
    setState(() {
      _packId = packId;
      _mode = _InputMode.pattern;
      _lessonId = null;
      _coins = kUnsetCoins;
      _dieFather = null;
      _dieMother = null;
      _lessonIdCtrl.clear();
      _numberCtrl.clear();
      _lessonError = null;
      _showValidation = false;
    });
  }

  void _onLessonIdChanged(String value) {
    final DivinationPack pack = _pack;
    final LessonRepository repo = _repo;
    final String text = value.trim();
    setState(() {
      _showValidation = false;
      if (text.isEmpty) {
        _lessonId = null;
        _coins = kUnsetCoins;
        _lessonError = null;
        return;
      }
      final int? id = int.tryParse(text);
      if (id == null || id < 1 || id > pack.entryCount) {
        _lessonId = null;
        _coins = kUnsetCoins;
        _lessonError = '${pack.unit}号需在 1–${pack.entryCount} 之间';
        return;
      }
      final Lesson? lesson = repo.byId(id);
      if (lesson == null) {
        _lessonId = null;
        _coins = kUnsetCoins;
        _lessonError = '${pack.unit}号需在 1–${pack.entryCount} 之间';
        return;
      }
      _lessonId = id;
      _coins = lesson.hasPattern ? statesForPattern(lesson.pattern) : kUnsetCoins;
      _lessonError = null;
    });
  }

  void _onCoinsChanged(List<CoinState> next) {
    setState(() {
      _showValidation = false;
      _coins = next;
      final String? pattern = patternForStates(next);
      if (pattern == null) {
        _lessonId = null;
        _lessonIdCtrl.text = '';
      } else {
        final Lesson? lesson = _repo.byPattern(pattern);
        _lessonId = lesson?.id;
        _lessonIdCtrl.text = lesson == null ? '' : '${lesson.id}';
      }
      _lessonError = null;
    });
  }

  void _onDiceChanged(int? father, int? mother) {
    setState(() {
      _showValidation = false;
      _dieFather = father;
      _dieMother = mother;
      _lessonError = null;
      final String pattern = dicePairPattern(father, mother);
      if (pattern.isEmpty) {
        _lessonId = null;
        return;
      }
      final Lesson? lesson = _repo.byPattern(pattern);
      _lessonId = lesson?.id;
      if (lesson == null) {
        _lessonError = '此卦象暂无对应条目';
      }
    });
  }

  void _onNumberChanged(String value) {
    final DivinationPack pack = _pack;
    final String text = value.trim();
    setState(() {
      _showValidation = false;
      if (text.isEmpty) {
        _lessonId = null;
        _lessonError = null;
        return;
      }
      final int? id = int.tryParse(text);
      if (id == null || id < 1 || id > pack.entryCount) {
        _lessonId = null;
        _lessonError = '${pack.unit}号需在 1–${pack.entryCount} 之间';
        return;
      }
      if (_repo.byId(id) == null) {
        _lessonId = null;
        _lessonError = '${pack.unit}号需在 1–${pack.entryCount} 之间';
        return;
      }
      _lessonId = id;
      _lessonError = null;
    });
  }

  void _setNumber(int? value) {
    final DivinationPack pack = _pack;
    setState(() {
      _showValidation = false;
      _lessonError = null;
      if (value == null) {
        _lessonId = null;
        _numberCtrl.clear();
        return;
      }
      final int clamped = value < 1
          ? 1
          : (value > pack.entryCount ? pack.entryCount : value);
      _lessonId = clamped;
      _numberCtrl.value = TextEditingValue(
        text: '$clamped',
        selection: TextSelection.collapsed(offset: '$clamped'.length),
      );
    });
  }

  void _stepNumber(int delta) {
    final int count = _pack.entryCount;
    final int current = _lessonId ?? 0;
    int next;
    if (delta > 0) {
      next = current >= count ? 1 : current + 1;
      if (current == 0) next = 1;
    } else {
      next = current <= 1 ? count : current - 1;
    }
    _setNumber(next);
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _pickDivinedAt() async {
    final DateTime minDate = DateTime(2000);
    final DateTime maxDate = DateTime(2100, 12, 31);
    final DateTime initialDate = _divinedAt.isBefore(minDate)
        ? minDate
        : (_divinedAt.isAfter(maxDate) ? maxDate : _divinedAt);
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: minDate,
      lastDate: maxDate,
    );
    if (date == null || !mounted) return;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_divinedAt),
    );
    if (time == null || !mounted) return;
    setState(() {
      _divinedAt =
          DateTime(date.year, date.month, date.day, time.hour, time.minute);
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final DivinationPack pack = _pack;
    final LessonRepository repo = _repo;
    final int? lessonId = _lessonId;
    if (lessonId == null || repo.byId(lessonId) == null) {
      String message;
      if (pack.usesPattern) {
        final bool allUnset =
            _coins.every((CoinState s) => s == CoinState.unset);
        final bool partial =
            _coins.any((CoinState s) => s == CoinState.unset) && !allUnset;
        if (_mode == _InputMode.number && _lessonError != null) {
          message = '请输入 1–${pack.entryCount} 的${pack.unit}号';
        } else if (_mode == _InputMode.pattern && partial) {
          message = '请完成五钱卦象输入（五个位置都要确定）';
        } else if (_mode == _InputMode.pattern) {
          message = '请完成五钱卦象输入（五个位置都要确定）';
        } else {
          message = '请先输入${pack.unit}号或五钱卦象';
        }
      } else if (pack.usesDice) {
        final String pattern = dicePairPattern(_dieFather, _dieMother);
        if (pattern.isEmpty) {
          message = '请完成佛父、佛母两枚骰子的选择';
        } else if (_lessonError != null) {
          message = _lessonError!;
        } else {
          message = '请完成双骰起卦输入';
        }
      } else {
        message = _lessonError != null
            ? '请输入 1–${pack.entryCount} 的${pack.unit}号'
            : '请先输入${pack.unit}号';
      }
      setState(() => _showValidation = true);
      _showMessage(message);
      return;
    }

    setState(() => _saving = true);
    final DateTime now = _now();
    try {
      final LessonRecord? initial = widget.initial;
      if (initial == null) {
        await _store.insert(
          LessonRecord(
            packId: _packId,
            lessonId: lessonId,
            question: _questionCtrl.text,
            divinedAt: _divinedAt,
            verification: _verification,
            note: _noteCtrl.text,
            eventId: _eventId,
            tags: _tags,
            createdAt: now,
            updatedAt: now,
          ),
        );
      } else {
        final int updated = await _store.update(
          initial.copyWith(
            packId: _packId,
            lessonId: lessonId,
            question: _questionCtrl.text,
            divinedAt: _divinedAt,
            verification: _verification,
            note: _noteCtrl.text,
            eventId: _eventId,
            tags: _tags,
            updatedAt: now,
          ),
        );
        if (updated == 0) throw StateError('record not found');
      }
      if (!mounted) return;
      _saved = true;
      Navigator.of(context).pop(true);
    } catch (e) {
      debugPrint('保存记录失败：$e');
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('保存失败，请稍后再试。');
    }
  }

  Widget _packTile(BuildContext context, DivinationPack pack) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool active = pack.id == _packId;
    final Color accent = pack.accentFor(theme.brightness);
    final String subtitle = pack.usesPattern
        ? '五钱卦象'
        : (pack.usesDice ? '双骰六字' : '按${pack.unit}号');
    return Expanded(
      child: Semantics(
        button: true,
        selected: active,
        label: pack.displayName,
        child: Material(
          color: active ? pack.softFor(theme.brightness) : LingkeSurface.card(colors),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: active ? accent : Colors.transparent,
              width: 1.5,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey<String>('pack-tile-${pack.id}'),
            onTap: _saving ? null : () => _switchPack(pack.id),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Row(
                children: <Widget>[
                  PackSeal(pack: pack, size: 26),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          pack.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: active ? accent : colors.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _lessonPreview(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final DivinationPack pack = _pack;
    final Lesson? lesson = _lessonId == null ? null : _repo.byId(_lessonId!);
    if (lesson != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: LessonPreviewCard(
          key: const ValueKey<String>('lesson-preview'),
          lesson: lesson,
          pack: pack,
        ),
      );
    }
    final int unsetCount =
        _coins.where((CoinState s) => s == CoinState.unset).length;
    final String hint;
    if (pack.usesPattern) {
      if (_mode == _InputMode.number) {
        hint = _lessonError ?? '输入 1–${pack.entryCount} 的${pack.unit}号。';
      } else if (_coins.every((CoinState s) => s == CoinState.unset)) {
        hint = '点选五个位置的字面或幕面，全部确定后自动匹配${pack.listLabel}。';
      } else if (unsetCount < 5 && unsetCount > 0) {
        hint = '还有 $unsetCount 个位置未输入，全部确定后显示对应${pack.listLabel}。';
      } else {
        hint = '五钱全部确定后自动匹配${pack.listLabel}。';
      }
    } else if (pack.usesDice) {
      if (dicePairPattern(_dieFather, _dieMother).isNotEmpty) {
        hint = _lessonError ?? '请重新选择佛父、佛母骰。';
      } else if (_dieFather == null && _dieMother == null) {
        hint = '为佛父骰与佛母骰各选一个字，组成卦象后自动匹配对应卦。';
      } else if (_dieFather == null) {
        hint = '还需为佛父骰选一个字。';
      } else {
        hint = '还需为佛母骰选一个字。';
      }
    } else {
      hint = _lessonError ?? '输入 1–${pack.entryCount} 的${pack.unit}号。';
    }
    final bool isError = _showValidation && lesson == null;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        hint,
        key: const ValueKey<String>('lesson-hint'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: isError ? colors.error : colors.onSurfaceVariant,
          height: 1.5,
        ),
      ),
    );
  }

  Widget _coinInputCard(BuildContext context, DivinationPack pack) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return LingkeCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            LingkeCard(
              shadow: false,
              color: LingkeSurface.track(colors),
              radius: kLingkeControlRadius,
              padding: const EdgeInsets.all(3),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: _ModeButton(
                      key: const ValueKey<String>('mode-lesson'),
                      label: '按${pack.unit}号',
                      selected: _mode == _InputMode.number,
                      onTap: () => setState(() => _mode = _InputMode.number),
                    ),
                  ),
                  Expanded(
                    child: _ModeButton(
                      key: const ValueKey<String>('mode-pattern'),
                      label: '按卦象',
                      selected: _mode == _InputMode.pattern,
                      onTap: () => setState(() => _mode = _InputMode.pattern),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (_mode == _InputMode.number)
              TextField(
                key: const ValueKey<String>('lesson-id-input'),
                controller: _lessonIdCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                decoration: lingkeFieldDecoration(
                  context,
                  hintText: '输入 1–${pack.entryCount} 的${pack.unit}号',
                  hasError: _lessonError != null ||
                      (_showValidation && _lessonId == null),
                  prefixIcon: const Icon(Icons.tag, size: 20),
                ),
                onChanged: _onLessonIdChanged,
              )
            else
              CoinPatternInput(
                values: _coins,
                onChanged: _onCoinsChanged,
              ),
            _lessonPreview(context),
          ],
        ),
      ),
    );
  }

  Widget _diceInputCard(BuildContext context) {
    return LingkeCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            DicePairInput(
              father: _dieFather,
              mother: _dieMother,
              onChanged: _onDiceChanged,
            ),
            _lessonPreview(context),
          ],
        ),
      ),
    );
  }

  Widget _numberInputCard(BuildContext context, DivinationPack pack) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final Color accent = pack.accentFor(theme.brightness);
    final int? value = _lessonId;
    return LingkeCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '${pack.unit}号',
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                _StepButton(
                  key: const ValueKey<String>('number-minus'),
                  icon: Icons.remove,
                  onTap: _saving ? null : () => _stepNumber(-1),
                ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        value == null ? '—' : chineseNumber(value),
                        key: const ValueKey<String>('number-display'),
                        style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w700,
                          color: value == null ? colors.onSurfaceVariant : accent,
                          height: 1.15,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        value == null
                            ? '未选择${pack.unit}号'
                            : '第 $value ${pack.unit}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ],
                  ),
                ),
                _StepButton(
                  key: const ValueKey<String>('number-plus'),
                  icon: Icons.add,
                  onTap: _saving ? null : () => _stepNumber(1),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey<String>('number-input'),
              controller: _numberCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
              ],
              decoration: lingkeFieldDecoration(
                context,
                hintText: '输入 1–${pack.entryCount} 的${pack.unit}号',
                hasError: _lessonError != null ||
                    (_showValidation && _lessonId == null),
                prefixIcon: const Icon(Icons.tag, size: 20),
              ),
              onChanged: _onNumberChanged,
            ),
            _lessonPreview(context),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final DivinationPack pack = _pack;
    final List<DivinationPack> packs = _visiblePacks;
    final OriginalNote? verseNote = _verseNote;
    return PopScope(
      // 文本输入不会触发页面重建，canPop 不能用 build 时的快照算；
      // 统一拦下后在 onPopInvokedWithResult 里按当前内容判断。
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop) return;
        // 保存中不让退出，避免写到一半页面被关掉
        if (_saving) return;
        if (!_hasUnsavedChanges) {
          Navigator.of(context).pop();
          return;
        }
        final bool leave = await _confirmExit();
        if (!leave || !context.mounted) return;
        Navigator.of(context).pop();
      },
      child: Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? '编辑记录' : '记一${pack.unit}'),
        actions: <Widget>[
          if (verseNote != null)
            TextButton(
              key: const ValueKey<String>('kejie-entry'),
              onPressed: _saving
                  ? null
                  : () => showKejieSheet(
                        context,
                        note: verseNote,
                        pack: pack,
                      ),
              child: const Text('课偈'),
            ),
          TextButton(
            key: const ValueKey<String>('save-record'),
            onPressed: _saving ? null : _save,
            child: Text(_saving ? '保存中…' : '保存'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Text(
                    '课种',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '决定了录入方式与课文结构',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (packs.length > 1)
              Row(
                children: <Widget>[
                  for (int i = 0; i < packs.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(width: 8),
                    _packTile(context, packs[i]),
                  ],
                ],
              ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Text(
                    pack.usesPattern
                        ? '录入方式'
                        : (pack.usesDice ? '起卦方式' : '${pack.unit}号'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      pack.usesPattern
                          ? '${pack.unit}号与卦象会互相带出'
                          : (pack.usesDice
                              ? '佛父、佛母各选一字 · 六字对应六方'
                              : '1–${pack.entryCount} · ${pack.displayName}'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (pack.usesPattern)
              _coinInputCard(context, pack)
            else if (pack.usesDice)
              _diceInputCard(context)
            else
              _numberInputCard(context, pack),
            const SizedBox(height: 14),
            lingkeSection(context, <Widget>[
              lingkeLabeledField(
                context,
                '所问事项',
                TextField(
                  key: const ValueKey<String>('question-input'),
                  controller: _questionCtrl,
                  maxLines: 10,
                  minLines: 1,
                  decoration: lingkeFieldDecoration(
                    context,
                    hintText: '这次${pack.measurementLabel}想问什么？（可不填）',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              lingkeLabeledField(
                context,
                pack.measurementLabel,
                InkWell(
                  key: const ValueKey<String>('divined-at'),
                  borderRadius: BorderRadius.circular(kLingkeFieldRadius),
                  onTap: _pickDivinedAt,
                  child: InputDecorator(
                    decoration: lingkeFieldDecoration(context).copyWith(
                      suffixIcon: const Icon(Icons.schedule, size: 20),
                    ),
                    child: Text(formatRecordTime(_divinedAt)),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              lingkeLabeledField(
                context,
                '是否应验',
                VerificationSelector(
                  value: _verification,
                  onChanged: (VerificationStatus next) =>
                      setState(() => _verification = next),
                ),
              ),
              const SizedBox(height: 12),
              EventField(
                source: widget.eventSource ?? EventDb.instance,
                eventId: _eventId,
                onChanged: (int? value) => setState(() => _eventId = value),
                compact: true,
                enabled: !_saving,
              ),
              const SizedBox(height: 12),
              lingkeLabeledField(
                context,
                '标签',
                TagEditor(
                  tags: _tags,
                  source: widget.tagSource,
                  enabled: !_saving,
                  onChanged: (List<RecordTag> value) =>
                      setState(() => _tags = value),
                ),
              ),
              const SizedBox(height: 12),
              lingkeLabeledField(
                context,
                '备注',
                TextField(
                  key: const ValueKey<String>('note-input'),
                  controller: _noteCtrl,
                  minLines: 2,
                  maxLines: 6,
                  decoration: lingkeFieldDecoration(
                    context,
                    hintText: '个人理解、事情发展及验证情况（可不填）',
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Text(
              pack.usesPattern
                  ? '卦象、卦名、等第和课文会随${pack.unit}号自动关联。'
                  : (pack.usesDice
                      ? '佛父、佛母两枚骰子的组合会关联对应卦名、等第和卦文。'
                      : '${pack.unit}号对应的名称、等第和正文会自动关联。'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({super.key, required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Material(
      color: LingkeSurface.block(colors),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 46,
          height: 46,
          child: Icon(icon, size: 22, color: colors.onSurface),
        ),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? LingkeSurface.trackSelected(colors) : Colors.transparent,
        borderRadius: BorderRadius.circular(kLingkeControlRadius - 3),
        child: InkWell(
          borderRadius: BorderRadius.circular(kLingkeControlRadius - 3),
          onTap: selected ? null : onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 42),
            child: Center(
              child: Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? colors.primary : colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}