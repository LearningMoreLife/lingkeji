import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_theme.dart';
import '../data/event_db.dart';
import '../data/lesson_repository.dart';
import '../data/record_db.dart';
import '../models/coin_pattern.dart';
import '../models/lesson.dart';
import '../models/lesson_record.dart';
import '../models/record_tag.dart';
import '../models/verification_status.dart';
import '../utils/date_time_format.dart';
import '../widgets/app_card.dart';
import '../widgets/coin_pattern_input.dart';
import '../widgets/event_picker.dart';
import '../widgets/lesson_preview_card.dart';
import '../widgets/tag_editor.dart';
import '../widgets/verification_selector.dart';

enum _InputMode { lessonId, pattern }

/// 新增与编辑共用同一个页面。
///
/// 支持按课号输入和按五钱卦象输入，两者实时同步；未输入与全部幕面严格区分。
class RecordEditPage extends StatefulWidget {
  const RecordEditPage({
    super.key,
    required this.repository,
    this.store,
    this.tagSource,
    this.eventSource,
    this.initial,
    this.clock,
  });

  final LessonRepository repository;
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

  _InputMode _mode = _InputMode.pattern;
  List<CoinState> _coins = kUnsetCoins;
  int? _lessonId;
  String? _lessonError;
  bool _showValidation = false;
  late DateTime _divinedAt;
  late VerificationStatus _verification;
  int? _eventId;
  List<RecordTag> _tags = <RecordTag>[];
  bool _saving = false;

  bool get _isEditing => widget.initial != null;

  RecordStore get _store => widget.store ?? RecordDb.instance;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    final LessonRecord? initial = widget.initial;
    _questionCtrl = TextEditingController(text: initial?.question ?? '');
    _noteCtrl = TextEditingController(text: initial?.note ?? '');
    _lessonIdCtrl =
        TextEditingController(text: initial == null ? '' : '${initial.lessonId}');
    _divinedAt = initial?.divinedAt ?? _now();
    _verification = initial?.verification ?? VerificationStatus.pending;
    _eventId = initial?.eventId;
    _tags = List<RecordTag>.of(initial?.tags ?? const <RecordTag>[]);
    if (initial != null) {
      final Lesson? lesson = widget.repository.byId(initial.lessonId);
      _lessonId = lesson?.id;
      _coins = lesson == null ? kUnsetCoins : statesForPattern(lesson.pattern);
    }
  }

  @override
  void dispose() {
    _questionCtrl.dispose();
    _noteCtrl.dispose();
    _lessonIdCtrl.dispose();
    super.dispose();
  }

  void _onLessonIdChanged(String value) {
    final String text = value.trim();
    setState(() {
      if (text.isEmpty) {
        _lessonId = null;
        _coins = kUnsetCoins;
        _lessonError = null;
        return;
      }
      final int? id = int.tryParse(text);
      if (id == null || id < 1 || id > 32) {
        _lessonId = null;
        _coins = kUnsetCoins;
        _lessonError = '课号需在 1–32 之间';
        return;
      }
      final Lesson? lesson = widget.repository.byId(id);
      if (lesson == null) {
        _lessonId = null;
        _coins = kUnsetCoins;
        _lessonError = '课号需在 1–32 之间';
        return;
      }
      _lessonId = id;
      _coins = statesForPattern(lesson.pattern);
      _lessonError = null;
    });
  }

  void _onCoinsChanged(List<CoinState> next) {
    setState(() {
      _coins = next;
      final String? pattern = patternForStates(next);
      if (pattern == null) {
        _lessonId = null;
        _lessonIdCtrl.text = '';
      } else {
        final Lesson? lesson = widget.repository.byPattern(pattern);
        _lessonId = lesson?.id;
        _lessonIdCtrl.text = lesson == null ? '' : '${lesson.id}';
      }
      _lessonError = null;
    });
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
    final int? lessonId = _lessonId;
    if (lessonId == null) {
      final bool allUnset =
          _coins.every((CoinState s) => s == CoinState.unset);
      final bool partial =
          _coins.any((CoinState s) => s == CoinState.unset) && !allUnset;
      final String message;
      if (_mode == _InputMode.lessonId && _lessonError != null) {
        message = '请输入 1–32 的课号';
      } else if (_mode == _InputMode.pattern && partial) {
        message = '请完成五钱卦象输入（五个位置都要确定）';
      } else {
        message = _mode == _InputMode.pattern
            ? '请完成五钱卦象输入（五个位置都要确定）'
            : '请先输入课号或五钱卦象';
      }
      setState(() => _showValidation = true);
      _showMessage(message);
      return;
    }
    final Lesson? lesson = widget.repository.byId(lessonId);
    if (lesson == null) {
      _showMessage('课号需在 1–32 之间');
      return;
    }

    setState(() => _saving = true);
    final DateTime now = _now();
    try {
      final LessonRecord? initial = widget.initial;
      if (initial == null) {
        await _store.insert(
          LessonRecord(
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
      Navigator.of(context).pop(true);
    } catch (e) {
      debugPrint('保存记录失败：$e');
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('保存失败，请稍后再试。');
    }
  }

  Widget _lessonPreview(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final Lesson? lesson =
        _lessonId == null ? null : widget.repository.byId(_lessonId!);
    if (lesson != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: LessonPreviewCard(
          key: const ValueKey<String>('lesson-preview'),
          lesson: lesson,
        ),
      );
    }
    final int unsetCount =
        _coins.where((CoinState s) => s == CoinState.unset).length;
    final String hint;
    if (_mode == _InputMode.lessonId) {
      hint = _lessonError ?? '输入 1–32 的课号。';
    } else if (_coins.every((CoinState s) => s == CoinState.unset)) {
      hint = '点选五个位置的字面或幕面，全部确定后自动匹配灵课。';
    } else if (unsetCount < 5 && unsetCount > 0) {
      hint = '还有 $unsetCount 个位置未输入，全部确定后显示对应灵课。';
    } else {
      hint = '五钱全部确定后自动匹配灵课。';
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

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? '编辑记录' : '新增记录'),
        actions: <Widget>[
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
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
              child: Text(
                '灵课结果',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            lingkeSection(context, <Widget>[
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
                        label: '按课号',
                        selected: _mode == _InputMode.lessonId,
                        onTap: () =>
                            setState(() => _mode = _InputMode.lessonId),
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
              if (_mode == _InputMode.lessonId)
                TextField(
                  key: const ValueKey<String>('lesson-id-input'),
                  controller: _lessonIdCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  decoration: lingkeFieldDecoration(
                    context,
                    hintText: '输入 1–32 的课号',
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
            ]),
            const SizedBox(height: 12),
            lingkeSection(context, <Widget>[
              lingkeLabeledField(
                context,
                '所问事项',
                TextField(
                  key: const ValueKey<String>('question-input'),
                  controller: _questionCtrl,
                  maxLines: 2,
                  minLines: 1,
                  decoration: lingkeFieldDecoration(
                    context,
                    hintText: '这次求课想问什么？（可不填）',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              lingkeLabeledField(
                context,
                '求课时间',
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
              '卦象、卦名、等第和课文会随课号自动关联。',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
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
