import 'package:flutter/material.dart';

import '../data/event_db.dart';
import '../data/pack_catalog.dart';
import '../data/record_db.dart';
import '../models/dice_pair.dart';
import '../models/divination_pack.dart';
import '../models/lesson.dart';
import '../models/pack_labels.dart';
import '../models/lesson_record.dart';
import '../models/record_event.dart';
import '../models/record_tag.dart';
import '../models/verification_status.dart';
import '../utils/date_time_format.dart';
import '../widgets/app_card.dart';
import '../widgets/coin_pattern_display.dart';
import '../widgets/lesson_content.dart';
import '../widgets/pack_badge.dart';
import '../widgets/verification_selector.dart';
import 'record_edit_page.dart';

/// 记录详情：头部是课种印章、编号名称、等第与卦象；正文按内容包分区渲染；
/// 支持直接修改应验状态（立即保存，失败回退）、编辑与删除。
class RecordDetailPage extends StatefulWidget {
  const RecordDetailPage({
    super.key,
    required this.record,
    required this.catalog,
    this.store,
    this.tagSource,
    this.eventSource,
    this.clock,
  });

  final LessonRecord record;
  final PackCatalog catalog;
  final RecordStore? store;
  final TagSource? tagSource;
  final EventSource? eventSource;
  final DateTime Function()? clock;

  @override
  State<RecordDetailPage> createState() => _RecordDetailPageState();
}

class _RecordDetailPageState extends State<RecordDetailPage> {
  late LessonRecord _record = widget.record;
  bool _savingStatus = false;
  String? _eventName;

  RecordStore get _store => widget.store ?? RecordDb.instance;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _loadEventName();
  }

  Future<void> _loadEventName() async {
    final int? id = _record.eventId;
    if (id == null) {
      if (mounted) setState(() => _eventName = null);
      return;
    }
    try {
      final RecordEvent? event =
          await (widget.eventSource ?? EventDb.instance).queryById(id);
      if (mounted && _record.eventId == id) {
        setState(() => _eventName = event?.name);
      }
    } catch (e) {
      debugPrint('读取事件名称失败：$e');
      if (mounted && _record.eventId == id) setState(() => _eventName = null);
    }
  }

  Future<void> _changeVerification(VerificationStatus next) async {
    if (_savingStatus || next == _record.verification) return;
    final int? id = _record.id;
    if (id == null) return;
    final VerificationStatus previous = _record.verification;
    setState(() {
      _record = _record.copyWith(verification: next);
      _savingStatus = true;
    });
    final DateTime changedAt = _now();
    try {
      final int updated =
          await _store.updateVerification(id, next, changedAt);
      if (updated == 0) throw StateError('record $id not found');
      if (!mounted) return;
      setState(() {
        _record = _record.copyWith(
          verification: next,
          updatedAt: changedAt,
        );
        _savingStatus = false;
      });
    } catch (e) {
      debugPrint('修改应验状态失败：$e');
      if (!mounted) return;
      setState(() {
        _record = _record.copyWith(verification: previous);
        _savingStatus = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('修改失败，已恢复原状态')),
      );
    }
  }

  Future<void> _edit() async {
    final bool? changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => RecordEditPage(
          catalog: widget.catalog,
          store: _store,
          tagSource: widget.tagSource,
          eventSource: widget.eventSource,
          initial: _record,
          clock: widget.clock,
        ),
      ),
    );
    if (changed != true || !mounted) return;
    final int? id = _record.id;
    if (id == null) return;
    try {
      final LessonRecord? updated = await _store.queryById(id);
      if (!mounted) return;
      if (updated != null) {
        setState(() => _record = updated);
        await _loadEventName();
      }
    } catch (e) {
      debugPrint('刷新记录失败：$e');
    }
  }

  Future<void> _delete() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('删除这条记录？'),
        content: const Text('删除后无法恢复。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            key: const ValueKey<String>('delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final int? id = _record.id;
    if (id == null) return;
    try {
      final int deleted = await _store.delete(id);
      if (deleted == 0) throw StateError('record $id not found');
      if (!mounted) return;
      if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      debugPrint('删除记录失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('删除失败，请稍后再试')),
      );
    }
  }

  Widget _heroCard(
    BuildContext context,
    DivinationPack pack,
    Lesson? lesson,
  ) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String numberLabel = lesson != null
        ? lessonRefLabel(pack, lesson)
        : '第${_record.lessonId}${pack.unit}';
    return LingkeCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                PackSeal(pack: pack, size: 22),
                const SizedBox(width: 8),
                Text(
                  '${pack.displayName} · $numberLabel',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ),
            if (lesson != null && lesson.name.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                lesson.name,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2.0,
                  fontSize: 30,
                ),
              ),
            ],
            if (lesson != null) ...<Widget>[
              const SizedBox(height: 10),
              Center(child: LessonGradeChip(grade: lesson.grade)),
              if (lesson.hasPattern) ...<Widget>[
                const SizedBox(height: 14),
                if (pack.usesDice)
                  Text(
                    diceMantraLabel(lesson.pattern),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: pack.accentFor(theme.brightness),
                      fontWeight: FontWeight.w600,
                      letterSpacing: 3.0,
                    ),
                  )
                else
                  CoinPatternDisplay.pattern(lesson.pattern, coinSize: 34),
              ],
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final DivinationPack pack = widget.catalog.packOf(_record.packId);
    final Lesson? lesson =
        widget.catalog.lesson(_record.packId, _record.lessonId);
    final String question = _record.question.trim();
    return Scaffold(
      appBar: AppBar(
        title: const Text('记录详情'),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('edit-record'),
            tooltip: '编辑',
            onPressed: _edit,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            key: const ValueKey<String>('delete-record'),
            tooltip: '删除',
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _heroCard(context, pack, lesson),
            const SizedBox(height: 10),
            lingkeSection(context, <Widget>[
              lingkeSectionTitle(context, '所问事项'),
              const SizedBox(height: 8),
              Text(
                question.isEmpty ? '（未填写所问事项）' : question,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: question.isEmpty
                      ? colors.onSurfaceVariant
                      : colors.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${pack.measurementLabel} · ${formatRecordTime(_record.divinedAt)} '
                '${formatRecordWeekday(_record.divinedAt)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ]),
            const SizedBox(height: 10),
            if (lesson == null)
              lingkeSection(context, <Widget>[
                Text(
                  '${pack.unit}号 ${_record.lessonId} 对应的内容不存在',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: colors.error),
                ),
              ])
            else
              LessonSections(lesson: lesson, pack: pack),
            const SizedBox(height: 10),
            lingkeSection(context, <Widget>[
              Row(
                children: <Widget>[
                  Expanded(child: lingkeSectionTitle(context, '是否应验')),
                  Text(
                    _savingStatus ? '保存中…' : '点击即保存',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              VerificationSelector(
                value: _record.verification,
                onChanged: _changeVerification,
                enabled: !_savingStatus,
              ),
            ]),
            const SizedBox(height: 10),
            lingkeSection(context, <Widget>[
              lingkeSectionTitle(context, '归属与标签'),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Icon(
                    Icons.event_outlined,
                    size: 18,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _record.eventId == null
                          ? '无事件'
                          : (_eventName ?? '读取中…'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: _record.eventId == null
                            ? colors.onSurfaceVariant
                            : colors.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_record.tags.isEmpty)
                Text(
                  '（无标签）',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    for (final RecordTag tag in _record.tags)
                      Chip(
                        label: Text(
                          tag.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
            ]),
            const SizedBox(height: 10),
            lingkeSection(context, <Widget>[
              lingkeSectionTitle(context, '个人备注'),
              const SizedBox(height: 8),
              Text(
                _record.note.trim().isEmpty
                    ? '（未填写备注）'
                    : _record.note,
                style: theme.textTheme.bodyMedium?.copyWith(
                  height: 1.7,
                  color: _record.note.trim().isEmpty
                      ? colors.onSurfaceVariant
                      : colors.onSurface,
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}