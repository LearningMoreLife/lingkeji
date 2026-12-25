import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/ai_client.dart';
import '../ai/ai_settings.dart';
import '../data/ai_analysis_store.dart';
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
import '../share/image_saver.dart';
import '../share/record_share.dart';
import '../utils/date_time_format.dart';
import '../widgets/action_sheet.dart';
import '../widgets/ai_analysis_panel.dart';
import '../widgets/app_card.dart';
import '../widgets/coin_pattern_display.dart';
import '../widgets/lesson_content.dart';
import '../widgets/pack_badge.dart';
import '../widgets/verification_selector.dart';
import 'record_edit_page.dart';

/// 记录详情：头部是课种印章、编号名称、等第与卦象；正文按内容包分区渲染；
/// 支持直接修改应验状态（立即保存，失败回退）、编辑与删除；
/// 原书课文之后是 AI 解读区块（未配置模型时只显示引导卡，不联网）。
class RecordDetailPage extends StatefulWidget {
  const RecordDetailPage({
    super.key,
    required this.record,
    required this.catalog,
    this.store,
    this.tagSource,
    this.eventSource,
    this.clock,
    this.aiSettings,
    this.aiAnalysisStore,
    this.aiClient,
  });

  final LessonRecord record;
  final PackCatalog catalog;
  final RecordStore? store;
  final TagSource? tagSource;
  final EventSource? eventSource;
  final DateTime Function()? clock;
  final AiSettingsSource? aiSettings;
  final AiAnalysisStore? aiAnalysisStore;
  final AiClientApi? aiClient;

  @override
  State<RecordDetailPage> createState() => _RecordDetailPageState();
}

class _RecordDetailPageState extends State<RecordDetailPage> {
  late LessonRecord _record = widget.record;
  bool _savingStatus = false;
  String? _eventName;

  RecordStore get _store => widget.store ?? RecordDb.instance;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  /// 当前选中底本的名称（如「弘化社版」），发给 AI 时标在课种后面；只有一个底本时为空。
  String _editionLabel(DivinationPack pack) {
    if (!pack.hasEditions) return '';
    final PackEdition edition =
        pack.editionById(widget.catalog.editionIdOf(pack.id));
    return edition.label;
  }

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

  /// 分享这条记录：先选发文字、发图片，还是只存进相册。
  Future<void> _shareRecord() async {
    // 面板里的「事件」选项需要知道事件名；刚进详情就点分享时先补读一次。
    if (_record.eventId != null) {
      await _loadEventName();
    }
    if (!mounted) return;
    final _ShareSelection? selection =
        await showActionSheet<_ShareSelection>(context, _buildShareSheet);
    if (selection == null || !mounted) return;
    switch (selection.action) {
      case _ShareAction.image:
        await _shareImage(selection);
      case _ShareAction.save:
        await _saveImage(selection);
      case _ShareAction.text:
        await _shareText(selection);
      case _ShareAction.copy:
        await _copyShareText(selection);
    }
  }

  String _eventForShare(bool showEvent) {
    if (!showEvent) return '';
    final String name = _eventName?.trim() ?? '';
    return name == '无事件' ? '' : name;
  }

  Widget _buildShareSheet(BuildContext sheetContext) {
    final bool hasEvent = (_eventName?.trim() ?? '').isNotEmpty &&
        _eventName!.trim() != '无事件';
    final bool hasTags = _record.tags.isNotEmpty;
    final bool hasNote = _record.note.trim().isNotEmpty;
    final bool hasVerse =
        widget.catalog.lesson(_record.packId, _record.lessonId)
                ?.sections
                .isNotEmpty ??
            false;
    // 有内容默认带上；没有内容时选项置灰。
    bool showVerse = hasVerse;
    bool showEvent = hasEvent;
    bool showTags = hasTags;
    bool showNote = hasNote;

    Widget optionChip({
      required String key,
      required String label,
      required bool selected,
      required bool enabled,
      required ValueChanged<bool> onSelected,
    }) {
      return FilterChip(
        key: ValueKey<String>(key),
        label: Text(label),
        selected: selected,
        onSelected: enabled ? onSelected : null,
      );
    }

    _ShareSelection selection(_ShareAction action) => _ShareSelection(
          action: action,
          showVerse: showVerse,
          showEvent: showEvent,
          showTags: showTags,
          showNote: showNote,
        );

    return StatefulBuilder(
      builder: (BuildContext context, StateSetter setSheetState) {
        return ActionSheet(
          title: '分享这条记录',
          hint: '所问事项、时间和求问结果固定带上；下面可以选经文、事件、标签和备注。',
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '包含内容',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  optionChip(
                    key: 'record-share-show-verse',
                    label: '经文',
                    selected: showVerse,
                    enabled: hasVerse,
                    onSelected: (bool value) =>
                        setSheetState(() => showVerse = value),
                  ),
                  optionChip(
                    key: 'record-share-show-event',
                    label: '事件',
                    selected: showEvent,
                    enabled: hasEvent,
                    onSelected: (bool value) =>
                        setSheetState(() => showEvent = value),
                  ),
                  optionChip(
                    key: 'record-share-show-tags',
                    label: '标签',
                    selected: showTags,
                    enabled: hasTags,
                    onSelected: (bool value) =>
                        setSheetState(() => showTags = value),
                  ),
                  optionChip(
                    key: 'record-share-show-note',
                    label: '备注',
                    selected: showNote,
                    enabled: hasNote,
                    onSelected: (bool value) =>
                        setSheetState(() => showNote = value),
                  ),
                ],
              ),
            ],
          ),
          actions: <Widget>[
            ListTile(
              key: const ValueKey<String>('record-share-image'),
              leading: const Icon(Icons.image_outlined),
              title: const Text('分享为图片'),
              subtitle: const Text('一张灵课卡片，适合发聊天和朋友圈'),
              onTap: () =>
                  Navigator.pop(sheetContext, selection(_ShareAction.image)),
            ),
            ListTile(
              key: const ValueKey<String>('record-save-image'),
              leading: const Icon(Icons.save_alt),
              title: const Text('保存图片到相册'),
              subtitle: const Text('只存进本机图库，不发给别人'),
              onTap: () =>
                  Navigator.pop(sheetContext, selection(_ShareAction.save)),
            ),
            ListTile(
              key: const ValueKey<String>('record-share-text'),
              leading: const Icon(Icons.article_outlined),
              title: const Text('分享为纯文本'),
              subtitle: const Text('通过系统分享发给别人'),
              onTap: () =>
                  Navigator.pop(sheetContext, selection(_ShareAction.text)),
            ),
            ListTile(
              key: const ValueKey<String>('record-share-copy'),
              leading: const Icon(Icons.copy_all_outlined),
              title: const Text('复制文字'),
              subtitle: const Text('直接粘贴到聊天、笔记里'),
              onTap: () =>
                  Navigator.pop(sheetContext, selection(_ShareAction.copy)),
            ),
          ],
        );
      },
    );
  }

  Future<void> _shareText(_ShareSelection selection) async {
    try {
      final DivinationPack pack = widget.catalog.packOf(_record.packId);
      await RecordShare.shareText(
        _record,
        pack: pack,
        lesson: widget.catalog.lesson(_record.packId, _record.lessonId),
        eventName: _eventForShare(selection.showEvent),
        includeTags: selection.showTags,
        includeNote: selection.showNote,
        includeVerse: selection.showVerse,
      );
    } catch (e) {
      debugPrint('分享记录文字失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('分享失败，请稍后重试')),
      );
    }
  }

  Future<void> _shareImage(_ShareSelection selection) async {
    try {
      final DivinationPack pack = widget.catalog.packOf(_record.packId);
      await RecordShare.shareImage(
        _record,
        pack: pack,
        lesson: widget.catalog.lesson(_record.packId, _record.lessonId),
        eventName: _eventForShare(selection.showEvent),
        includeTags: selection.showTags,
        includeNote: selection.showNote,
        includeVerse: selection.showVerse,
      );
    } catch (e) {
      debugPrint('分享记录图片失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('生成图片失败，请稍后重试')),
      );
    }
  }

  Future<void> _saveImage(_ShareSelection selection) async {
    try {
      final DivinationPack pack = widget.catalog.packOf(_record.packId);
      await RecordShare.saveImage(
        _record,
        pack: pack,
        lesson: widget.catalog.lesson(_record.packId, _record.lessonId),
        eventName: _eventForShare(selection.showEvent),
        includeTags: selection.showTags,
        includeNote: selection.showNote,
        includeVerse: selection.showVerse,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已保存到相册')),
      );
    } catch (e) {
      debugPrint('保存记录图片失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ImageSaver.describeError(e))),
      );
    }
  }

  Future<void> _copyShareText(_ShareSelection selection) async {
    try {
      final DivinationPack pack = widget.catalog.packOf(_record.packId);
      await Clipboard.setData(
        ClipboardData(
          text: RecordShare.buildText(
            _record,
            pack: pack,
            lesson: widget.catalog.lesson(_record.packId, _record.lessonId),
            eventName: _eventForShare(selection.showEvent),
            includeTags: selection.showTags,
            includeNote: selection.showNote,
            includeVerse: selection.showVerse,
          ),
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已复制灵课记录')),
      );
    } catch (e) {
      debugPrint('复制记录文字失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('复制失败，请稍后重试')),
      );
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
            key: const ValueKey<String>('record-share'),
            tooltip: '分享记录',
            onPressed: _shareRecord,
            icon: const Icon(Icons.share_outlined),
          ),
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
      // 正文整体包在 SelectionArea 里：长按任意一段课文、问题或备注，
      // 都能像普通文本一样跨段落拖选、复制。
      body: SelectionArea(
        child: SingleChildScrollView(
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
            else ...<Widget>[
              LessonSections(lesson: lesson, pack: pack),
              const SizedBox(height: 10),
              AiAnalysisPanel(
                record: _record,
                pack: pack,
                lesson: lesson,
                editionLabel: _editionLabel(pack),
                aiSettings: widget.aiSettings,
                analysisStore: widget.aiAnalysisStore,
                client: widget.aiClient,
                clock: widget.clock,
              ),
            ],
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
      ),
    );
  }
}

enum _ShareAction { image, save, text, copy }

class _ShareSelection {
  const _ShareSelection({
    required this.action,
    required this.showVerse,
    required this.showEvent,
    required this.showTags,
    required this.showNote,
  });

  final _ShareAction action;
  final bool showVerse;
  final bool showEvent;
  final bool showTags;
  final bool showNote;
}