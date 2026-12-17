import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_theme.dart';
import '../data/display_settings.dart';
import '../data/event_db.dart';
import '../data/pack_catalog.dart';
import '../data/record_db.dart';
import '../data/record_export.dart';
import '../data/record_import.dart';
import '../data/record_month_filter.dart';
import '../data/record_sort.dart';
import '../data/tag_db.dart';
import '../models/divination_pack.dart';
import '../models/lesson_record.dart';
import '../models/record_event.dart';
import '../models/record_tag.dart';
import '../models/verification_status.dart';
import '../share/image_saver.dart';
import '../share/record_share.dart';
import '../widgets/action_sheet.dart';
import '../widgets/app_card.dart';
import '../widgets/event_picker.dart';
import '../widgets/pack_badge.dart';
import '../widgets/record_card.dart';
import '../widgets/settings_widgets.dart';
import '../widgets/tag_editor.dart';
import 'event_list_page.dart';
import 'record_detail_page.dart';
import 'record_edit_page.dart';

/// 我的记录：按时间倒序的列表、课种筛选、搜索、事件/标签筛选、新增、多选批量归属与删除。
class RecordListPage extends StatefulWidget {
  const RecordListPage({
    super.key,
    required this.catalog,
    this.enabledPackIds,
    this.store,
    this.tagSource,
    this.eventSource,
    this.initialEvent,
    this.clock,
    this.revision = 0,
    this.displaySettings,
  });

  final PackCatalog catalog;
  final Set<String>? enabledPackIds;
  final RecordStore? store;
  final TagSource? tagSource;
  final EventSource? eventSource;
  final RecordEvent? initialEvent;
  final DateTime Function()? clock;

  /// 数据整体变化（覆盖恢复 / 只导入）的版本号；变化时重新加载列表
  final int revision;

  /// 排序方式与问题显示行数的读写接口；测试里可替换为内存实现。
  final DisplaySettingsSource? displaySettings;

  @override
  State<RecordListPage> createState() => _RecordListPageState();
}

class _RecordListPageState extends State<RecordListPage> {
  final TextEditingController _searchCtrl = TextEditingController();

  List<LessonRecord> _records = const <LessonRecord>[];
  List<RecordTag> _allTags = const <RecordTag>[];
  List<RecordEvent> _events = const <RecordEvent>[];
  Set<int> _filterTagIds = <int>{};
  late EventFilter _eventFilter = widget.initialEvent == null
      ? const EventFilter.all()
      : EventFilter.event(widget.initialEvent!.id);
  final Set<int> _selectedIds = <int>{};
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String _query = '';
  String _packFilter = 'all';
  RecordListSort _sortMode = RecordListSort.timeDescending;
  RecordMonth? _monthFilter;
  int _questionMaxLines = kDefaultRecordListQuestionMaxLines;

  RecordStore get _store => widget.store ?? RecordDb.instance;
  TagSource get _tagSource => widget.tagSource ?? TagDb.instance;
  EventSource get _eventSource => widget.eventSource ?? EventDb.instance;
  DisplaySettingsSource get _displaySettings =>
      widget.displaySettings ?? const AppDisplaySettings();
  bool get _selecting => _selectedIds.isNotEmpty;

  Set<String> get _enabledPackIds => widget.enabledPackIds ??
      widget.catalog.packs
          .map((DivinationPack pack) => pack.id)
          .toSet();

  List<DivinationPack> get _enabledPacks => widget.catalog.packs
      .where((DivinationPack pack) => _enabledPackIds.contains(pack.id))
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    _questionMaxLines = kRecordListQuestionMaxLines.value;
    kRecordListQuestionMaxLines.addListener(_onQuestionMaxLinesChanged);
    _loadDisplayPrefs();
    _load();
  }

  void _onQuestionMaxLinesChanged() {
    final int next = kRecordListQuestionMaxLines.value;
    if (!mounted || next == _questionMaxLines) return;
    setState(() => _questionMaxLines = next);
  }

  Future<void> _loadDisplayPrefs() async {
    try {
      final RecordListSort sort = await _displaySettings.loadRecordListSort();
      if (!mounted) return;
      if (sort != _sortMode) setState(() => _sortMode = sort);
    } catch (e) {
      debugPrint('读取列表排序失败：$e');
    }
    try {
      final int lines =
          await _displaySettings.loadRecordListQuestionMaxLines();
      kRecordListQuestionMaxLines.value = lines;
    } catch (e) {
      debugPrint('读取列表问题行数失败：$e');
    }
  }

  @override
  void didUpdateWidget(covariant RecordListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final Set<String> enabled = _enabledPackIds;
    if (_packFilter != 'all' && !enabled.contains(_packFilter)) {
      _packFilter = 'all';
    }
    if (widget.revision != oldWidget.revision) {
      // 恢复/导入换掉了整个库：旧的多选作废，页面重建后再读一遍
      // 设置也一起被恢复，排序与显示行数要重读
      _selectedIds.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _loadDisplayPrefs();
        _load(showLoading: false);
      });
    }
  }

  @override
  void dispose() {
    kRecordListQuestionMaxLines.removeListener(_onQuestionMaxLinesChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool showLoading = true}) async {
    if (mounted && showLoading) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final List<LessonRecord> records = await _store.queryAll();
      List<RecordTag> tags = _allTags;
      List<RecordEvent> events = _events;
      try {
        tags = await _tagSource.queryAll();
      } catch (e) {
        debugPrint('读取标签目录失败：$e');
      }
      try {
        events = await _eventSource.queryAll();
      } catch (e) {
        debugPrint('读取事件目录失败：$e');
      }
      if (!mounted) return;
      setState(() {
        _records = records;
        _allTags = tags;
        _events = events;
        final Set<int> existingTags = tags.map((RecordTag t) => t.id).toSet();
        _filterTagIds = _filterTagIds.intersection(existingTags);
        final int? selectedEventId = _eventFilter.eventId;
        if (!_eventFilter.isAll &&
            selectedEventId != null &&
            !events.any((RecordEvent e) => e.id == selectedEventId)) {
          _eventFilter = const EventFilter.all();
        }
        // 所选月份已经被删空（或覆盖恢复换了数据）时，回到「全部月份」
        if (_monthFilter != null &&
            !availableRecordMonths(records).contains(_monthFilter)) {
          _monthFilter = null;
        }
        _selectedIds.removeWhere(
          (int id) => !records.any((LessonRecord r) => r.id == id),
        );
        _pruneSelectionToVisible();
        _loading = false;
        _error = null;
      });
    } catch (e) {
      debugPrint('读取记录失败：$e');
      if (!mounted) return;
      setState(() {
        _error = '读取记录失败，请稍后再试。';
        _loading = false;
      });
    }
  }

  Map<int, String> get _eventNames => <int, String>{
        for (final RecordEvent event in _events) event.id: event.name,
      };

  List<LessonRecord> _matching({
    required bool applyEvent,
    required bool applyTags,
    bool applyMonth = true,
  }) {
    final String query = _query.trim().toLowerCase();
    final int? idQuery = int.tryParse(query);
    final Set<int> existingEventIds =
        _events.map((RecordEvent event) => event.id).toSet();
    final Map<int, String> names = _eventNames;
    return _records.where((LessonRecord record) {
      if (_packFilter != 'all' && record.packId != _packFilter) {
        return false;
      }
      if (applyMonth && !matchesRecordMonth(record, _monthFilter)) {
        return false;
      }
      if (applyTags && !matchesRecordTags(record.tags, _filterTagIds)) {
        return false;
      }
      if (applyEvent && !_eventFilter.matches(record, existingEventIds)) {
        return false;
      }
      if (query.isEmpty) return true;
      final DivinationPack pack = widget.catalog.packOf(record.packId);
      final String name =
          widget.catalog.lesson(record.packId, record.lessonId)?.name ?? '';
      final String eventName = names[record.eventId] ?? '';
      final String tagText =
          record.tags.map((RecordTag tag) => tag.name).join(' ');
      return (idQuery != null && record.lessonId == idQuery) ||
          name.toLowerCase().contains(query) ||
          pack.displayName.toLowerCase().contains(query) ||
          eventName.toLowerCase().contains(query) ||
          tagText.toLowerCase().contains(query) ||
          record.question.toLowerCase().contains(query) ||
          record.note.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  List<LessonRecord> get _filtered => sortRecords(
        _matching(applyEvent: true, applyTags: true),
        _sortMode,
        catalog: widget.catalog,
      );

  int _monthCount(String key) {
    final List<LessonRecord> base = _matching(
      applyEvent: true,
      applyTags: true,
      applyMonth: false,
    );
    if (key == 'all') return base.length;
    final RecordMonth? month = RecordMonth.fromKey(key);
    if (month == null) return 0;
    return base
        .where((LessonRecord record) =>
            RecordMonth.fromTime(record.divinedAt) == month)
        .length;
  }

  Future<void> _onMonthMenu(String value) async {
    setState(() {
      _monthFilter = value == 'all' ? null : RecordMonth.fromKey(value);
      _pruneSelectionToVisible();
    });
  }

  Future<void> _onSortMenu(String value) async {
    final RecordListSort next = RecordListSort.fromId(value);
    if (next == _sortMode) return;
    final RecordListSort previous = _sortMode;
    setState(() {
      _sortMode = next;
      _pruneSelectionToVisible();
    });
    try {
      await _displaySettings.saveRecordListSort(next);
    } catch (e) {
      debugPrint('保存列表排序失败：$e');
      if (!mounted) return;
      setState(() => _sortMode = previous);
      showSettingsSaveFailed(context);
    }
  }

  int _eventCount(String key) {
    final List<LessonRecord> base = _matching(
      applyEvent: false,
      applyTags: true,
    );
    final Set<int> existingEventIds =
        _events.map((RecordEvent event) => event.id).toSet();
    if (key == 'unassigned') {
      return base
          .where((LessonRecord record) =>
              record.eventId == null ||
              !existingEventIds.contains(record.eventId))
          .length;
    }
    if (key == 'all') return base.length;
    final int? id = int.tryParse(key);
    return base.where((LessonRecord record) => record.eventId == id).length;
  }

  String get _eventFilterLabel {
    if (_eventFilter.isAll) return '全部事件';
    if (_eventFilter.eventId == null) return '无事件';
    final int id = _eventFilter.eventId!;
    final String? name = _eventNames[id];
    return name ?? '已归档事件';
  }

  Future<void> _openEventManager() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EventListPage(
          catalog: widget.catalog,
          store: widget.store,
          tagSource: widget.tagSource,
          eventSource: widget.eventSource,
          clock: widget.clock,
        ),
      ),
    );
    if (mounted) await _load(showLoading: false);
  }

  Future<void> _openEditor() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => RecordEditPage(
          catalog: widget.catalog,
          initialPackId: _packFilter == 'all' ? null : _packFilter,
          enabledPackIds: _enabledPackIds,
          store: _store,
          tagSource: widget.tagSource,
          eventSource: widget.eventSource,
          clock: widget.clock,
        ),
      ),
    );
    if (mounted) await _load(showLoading: false);
  }

  Future<void> _openDetail(LessonRecord record) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => RecordDetailPage(
          record: record,
          catalog: widget.catalog,
          store: _store,
          tagSource: widget.tagSource,
          eventSource: widget.eventSource,
          clock: widget.clock,
        ),
      ),
    );
    if (mounted) await _load(showLoading: false);
  }

  Future<void> _pickFilterTags() async {
    await showTagPicker(
      context,
      source: _tagSource,
      selected: _allTags
          .where((RecordTag tag) => _filterTagIds.contains(tag.id))
          .toList(),
      title: '按标签筛选',
      onChanged: (List<RecordTag> selected) {
        if (!mounted) return;
        setState(() {
          _filterTagIds = selected.map((RecordTag tag) => tag.id).toSet();
          _pruneSelectionToVisible();
        });
      },
    );
    if (mounted) await _load(showLoading: false);
  }

  Future<void> _onEventMenu(String value) async {
    if (value == 'manage') {
      await _openEventManager();
      return;
    }
    setState(() {
      if (value == 'all') {
        _eventFilter = const EventFilter.all();
      } else if (value == 'unassigned') {
        _eventFilter = const EventFilter.unassigned();
      } else {
        final int? id = int.tryParse(value);
        if (id != null) _eventFilter = EventFilter.event(id);
      }
      _pruneSelectionToVisible();
    });
  }

  void _clearFilters() {
    setState(() {
      _filterTagIds = <int>{};
      _eventFilter = const EventFilter.all();
      _monthFilter = null;
      _pruneSelectionToVisible();
    });
  }

  /// 让多选集只包含当前可见的记录。
  ///
  /// 搜索或筛选把已选记录藏起来后，如果还留在 [_selectedIds] 里，
  /// 顶部仍显示「已选 N 条」，批量删除/归属也会作用到看不见的记录上。
  void _pruneSelectionToVisible() {
    if (_selectedIds.isEmpty) return;
    final Set<int> visibleIds = _filtered
        .map((LessonRecord record) => record.id)
        .whereType<int>()
        .toSet();
    _selectedIds.removeWhere((int id) => !visibleIds.contains(id));
  }

  void _toggleSelect(LessonRecord record) {
    final int? id = record.id;
    if (id == null) return;
    setState(() {
      if (!_selectedIds.remove(id)) _selectedIds.add(id);
    });
  }

  void _enterSelect(LessonRecord record) {
    final int? id = record.id;
    if (id == null) return;
    setState(() => _selectedIds.add(id));
  }

  void _exitSelect() {
    setState(_selectedIds.clear);
  }

  void _selectAll() {
    final List<LessonRecord> visible = _filtered;
    final Set<int> visibleIds = visible
        .map((LessonRecord record) => record.id)
        .whereType<int>()
        .toSet();
    setState(() {
      if (visibleIds.isNotEmpty && _selectedIds.containsAll(visibleIds)) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(visibleIds);
      }
    });
  }

  Future<void> _assignEvent() async {
    if (_busy) return;
    final List<int> ids = _selectedIds.toList();
    final EventSelection? selection =
        await showEventPicker(context, _eventSource);
    if (selection == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final int changed =
          await _eventSource.assignRecords(ids, selection.event?.id);
      if (!mounted) return;
      _exitSelect();
      await _load(showLoading: false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          selection.event == null
              ? '已将 $changed 条记录设为无事件'
              : '已将 $changed 条记录归入「${selection.event!.name}」',
        ),
      ));
    } catch (e) {
      debugPrint('批量归属事件失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('归属失败，请稍后重试')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteSelected() async {
    if (_busy) return;
    final List<int> ids = _selectedIds.toList();
    if (ids.isEmpty) return;
    final Color errorColor = Theme.of(context).colorScheme.error;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(ids.length == 1 ? '删除所选记录？' : '删除所选的 ${ids.length} 条记录？'),
        content: const Text('删除后无法恢复。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            key: const ValueKey<String>('batch-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: errorColor),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final int removed = await _store.deleteByIds(ids);
      if (!mounted) return;
      _exitSelect();
      await _load(showLoading: false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已删除 $removed 条记录')),
      );
    } catch (e) {
      debugPrint('批量删除记录失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('删除失败，请稍后再试')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _assignTags() async {
    if (_busy) return;
    final List<int> ids = _selectedIds.toList();
    final List<LessonRecord> targets = _records
        .where((LessonRecord record) =>
            record.id != null && ids.contains(record.id))
        .toList();
    final TagBatchChange? change = await showTagBatchEditor(
      context,
      source: _tagSource,
      targets: targets,
    );
    if (change == null || change.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final int changed = await _store.applyTags(
        ids,
        add: change.add,
        remove: change.remove,
      );
      if (!mounted) return;
      _exitSelect();
      await _load(showLoading: false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已更新 $changed 条记录的标签')),
      );
    } catch (e) {
      debugPrint('批量更新标签失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('标签更新失败，请稍后重试')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 多选「分享」：选中记录既可排成长图，也可导出表格/文字。
  Future<void> _shareSelected() async {
    if (_busy) return;
    final List<int> ids = _selectedIds.toList();
    final List<LessonRecord> targets = _records
        .where((LessonRecord record) =>
            record.id != null && ids.contains(record.id))
        .toList();
    if (targets.isEmpty) return;
    await _showExportSheet(targets, selectionMode: true);
  }

  /// 导出面板：排列顺序、包含内容，以及分享图片 / 导出文件 / 复制文字。
  Future<void> _showExportSheet(
    List<LessonRecord> targets, {
    bool selectionMode = false,
  }) async {
    final String prefix = selectionMode ? 'record-selection' : 'record-export';
    RecordExportOrder order = RecordExportOrder.ascending;
    bool includeEvent =
        targets.any((LessonRecord record) => record.eventId != null);
    bool includeTags =
        targets.any((LessonRecord record) => record.tags.isNotEmpty);
    bool includeNote = !selectionMode &&
        targets.any((LessonRecord record) => record.note.trim().isNotEmpty);

    final _ExportSheetResult? result =
        await showActionSheet<_ExportSheetResult>(
      context,
      (BuildContext sheetContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setSheetState) {
          final ThemeData theme = Theme.of(context);
          return ActionSheet(
            title: selectionMode ? '分享所选记录' : '导出记录',
            detail: '共 ${targets.length} 条',
            hint: selectionMode
                ? '选中的记录可以排成长图，也可以导出表格或文字；图片不含备注。'
                : '导出的记录按下面选的顺序排列，可存成文件或复制到剪贴板。',
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('排列顺序', style: theme.textTheme.bodyMedium),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<RecordExportOrder>(
                    key: const ValueKey<String>('export-order-selector'),
                    segments: const <ButtonSegment<RecordExportOrder>>[
                      ButtonSegment<RecordExportOrder>(
                        value: RecordExportOrder.ascending,
                        label: Text('时间正序'),
                      ),
                      ButtonSegment<RecordExportOrder>(
                        value: RecordExportOrder.descending,
                        label: Text('时间倒序'),
                      ),
                    ],
                    selected: <RecordExportOrder>{order},
                    showSelectedIcon: false,
                    onSelectionChanged: (Set<RecordExportOrder> selection) {
                      if (selection.isNotEmpty) {
                        setSheetState(() => order = selection.first);
                      }
                    },
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '包含内容',
                  style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    FilterChip(
                      key: ValueKey<String>('$prefix-show-event'),
                      label: const Text('事件'),
                      selected: includeEvent,
                      onSelected: targets.any((LessonRecord record) =>
                              record.eventId != null)
                          ? (bool value) =>
                              setSheetState(() => includeEvent = value)
                          : null,
                    ),
                    FilterChip(
                      key: ValueKey<String>('$prefix-show-tags'),
                      label: const Text('标签'),
                      selected: includeTags,
                      onSelected: targets.any((LessonRecord record) =>
                              record.tags.isNotEmpty)
                          ? (bool value) =>
                              setSheetState(() => includeTags = value)
                          : null,
                    ),
                    FilterChip(
                      key: ValueKey<String>('$prefix-show-note'),
                      label: const Text('备注'),
                      selected: includeNote,
                      onSelected: targets.any((LessonRecord record) =>
                              record.note.trim().isNotEmpty)
                          ? (bool value) =>
                              setSheetState(() => includeNote = value)
                          : null,
                    ),
                  ],
                ),
              ],
            ),
            actions: <Widget>[
              ListTile(
                key: ValueKey<String>('$prefix-share-image'),
                leading: const Icon(Icons.image_outlined),
                title: const Text('分享为图片'),
                subtitle: const Text('按上面选的顺序排成一张长图，不含备注'),
                onTap: () => Navigator.pop(
                  sheetContext,
                  _ExportSheetResult(
                    action: _ExportAction.shareImage,
                    order: order,
                    includeEvent: includeEvent,
                    includeTags: includeTags,
                    includeNote: includeNote,
                  ),
                ),
              ),
              ListTile(
                key: ValueKey<String>('$prefix-save-image'),
                leading: const Icon(Icons.save_alt),
                title: const Text('保存图片到相册'),
                subtitle: const Text('只存进本机图库，不发给别人'),
                onTap: () => Navigator.pop(
                  sheetContext,
                  _ExportSheetResult(
                    action: _ExportAction.saveImage,
                    order: order,
                    includeEvent: includeEvent,
                    includeTags: includeTags,
                    includeNote: includeNote,
                  ),
                ),
              ),
              ListTile(
                key: ValueKey<String>('$prefix-csv'),
                leading: const Icon(Icons.table_chart_outlined),
                title: const Text('导出 CSV 表格'),
                subtitle: const Text('可用 Excel / WPS 打开，也能再导入回来'),
                onTap: () => Navigator.pop(
                  sheetContext,
                  _ExportSheetResult(
                    action: _ExportAction.shareCsv,
                    order: order,
                    includeEvent: includeEvent,
                    includeTags: includeTags,
                    includeNote: includeNote,
                  ),
                ),
              ),
              ListTile(
                key: ValueKey<String>('$prefix-text'),
                leading: const Icon(Icons.notes_outlined),
                title: const Text('导出纯文本'),
                subtitle: const Text('排好版的长文本，适合存档或发给别人'),
                onTap: () => Navigator.pop(
                  sheetContext,
                  _ExportSheetResult(
                    action: _ExportAction.shareText,
                    order: order,
                    includeEvent: includeEvent,
                    includeTags: includeTags,
                    includeNote: includeNote,
                  ),
                ),
              ),
              ListTile(
                key: ValueKey<String>('$prefix-copy'),
                leading: const Icon(Icons.copy_all_outlined),
                title: const Text('复制到剪贴板'),
                subtitle: const Text('复制当前顺序和内容的文字版'),
                onTap: () => Navigator.pop(
                  sheetContext,
                  _ExportSheetResult(
                    action: _ExportAction.copyText,
                    order: order,
                    includeEvent: includeEvent,
                    includeTags: includeTags,
                    includeNote: includeNote,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
    if (result == null || !mounted) return;
    final RecordExportOptions options = RecordExportOptions(
      includeEvent: result.includeEvent,
      includeTags: result.includeTags,
      includeNote: result.includeNote,
    );
    final Map<int, String> names =
        result.includeEvent ? _eventNames : const <int, String>{};
    switch (result.action) {
      case _ExportAction.shareImage:
        await _shareSelectedImage(
          targets,
          order: _toShareOrder(result.order),
          includeEvent: result.includeEvent,
          includeTags: result.includeTags,
        );
      case _ExportAction.saveImage:
        await _saveSelectedImage(
          targets,
          order: _toShareOrder(result.order),
          includeEvent: result.includeEvent,
          includeTags: result.includeTags,
        );
      case _ExportAction.shareCsv:
        await _shareExport(
          targets,
          RecordExportFormat.csv,
          eventNames: names,
          order: result.order,
          options: options,
        );
      case _ExportAction.shareText:
        await _shareExport(
          targets,
          RecordExportFormat.text,
          eventNames: names,
          order: result.order,
          options: options,
        );
      case _ExportAction.copyText:
        await _copyExport(
          targets,
          eventNames: names,
          order: result.order,
          options: options,
        );
    }
  }

  RecordShareOrder _toShareOrder(RecordExportOrder order) =>
      order == RecordExportOrder.ascending
          ? RecordShareOrder.ascending
          : RecordShareOrder.descending;

  Future<void> _shareExport(
    List<LessonRecord> targets,
    RecordExportFormat format, {
    required Map<int, String> eventNames,
    required RecordExportOrder order,
    required RecordExportOptions options,
  }) async {
    try {
      await RecordExporter.share(
        records: targets,
        format: format,
        catalog: widget.catalog,
        eventNames: eventNames,
        order: order,
        options: options,
      );
    } catch (e) {
      debugPrint('导出记录失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('导出失败，请稍后重试')),
      );
    }
  }

  Future<void> _copyExport(
    List<LessonRecord> targets, {
    required Map<int, String> eventNames,
    required RecordExportOrder order,
    required RecordExportOptions options,
  }) async {
    try {
      final String content = RecordExporter.contentFor(
        targets,
        RecordExportFormat.text,
        catalog: widget.catalog,
        eventNames: eventNames,
        order: order,
        options: options,
      );
      await Clipboard.setData(ClipboardData(text: content));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已复制 ${targets.length} 条记录')),
      );
    } catch (e) {
      debugPrint('复制记录失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('复制失败，请稍后重试')),
      );
    }
  }

  void _onRecordMenu(String value) {
    if (value == 'export') {
      if (_records.isNotEmpty) {
        _showExportSheet(List<LessonRecord>.of(_records));
      }
      return;
    }
    if (value == 'import') _showImportSheet();
  }

  Future<void> _showImportSheet() async {
    final _ImportAction? action = await showActionSheet<_ImportAction>(
      context,
      (BuildContext sheetContext) => ActionSheet(
        title: '导入记录',
        hint: '从导出的 CSV 或填好的模板导入；和本机完全相同的记录会自动跳过，标签和事件按名称复用或新建。',
        actions: <Widget>[
          ListTile(
            key: const ValueKey<String>('import-pick-csv'),
            leading: const Icon(Icons.file_open_outlined),
            title: const Text('从 CSV 文件导入'),
            subtitle: const Text('选择之前导出的 CSV 或填好的模板'),
            onTap: () => Navigator.pop(sheetContext, _ImportAction.pickFile),
          ),
          ListTile(
            key: const ValueKey<String>('import-download-template'),
            leading: const Icon(Icons.description_outlined),
            title: const Text('下载填写模板'),
            subtitle: const Text('带两行示例的 CSV 模板，填好后从上面导入'),
            onTap: () => Navigator.pop(sheetContext, _ImportAction.template),
          ),
        ],
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case _ImportAction.template:
        try {
          await RecordExporter.shareImportTemplate();
        } catch (e) {
          debugPrint('导出导入模板失败：$e');
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('模板导出失败，请稍后重试')),
          );
        }
      case _ImportAction.pickFile:
        await _pickAndImportCsv();
    }
  }

  Future<void> _pickAndImportCsv() async {
    if (_busy) return;
    final PlatformFile? file;
    try {
      file = await FilePicker.pickFile(
        dialogTitle: '选择要导入的 CSV 文件',
        type: FileType.any,
      );
    } catch (e) {
      debugPrint('打开文件选择器失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法打开文件选择器，请稍后再试')),
      );
      return;
    }
    if (file == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final List<int> bytes = await file.readAsBytes();
      final String text;
      try {
        text = utf8.decode(bytes);
      } on FormatException {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('文件不是 UTF-8 编码的 CSV；请在表格软件里选「CSV UTF-8」另存后再导入'),
          ),
        );
        return;
      }
      final ImportParseResult parsed =
          RecordImporter.parseCsv(text, catalog: widget.catalog);
      if (!mounted) return;
      if (parsed.entries.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              parsed.issues.isEmpty
                  ? '文件里没有可导入的记录'
                  : '没有可导入的记录：${parsed.issues.length} 行需要修改',
            ),
          ),
        );
        return;
      }
      final bool? confirmed = await _confirmImport(parsed);
      if (confirmed != true || !mounted) return;
      final ImportSaveResult saved =
          await RecordDb.instance.importRecords(parsed);
      if (!mounted) return;
      await _load(showLoading: false);
      if (!mounted) return;
      final StringBuffer message = StringBuffer('已导入 ${saved.imported} 条');
      if (saved.duplicates > 0) message.write('，跳过重复 ${saved.duplicates} 条');
      if (parsed.issues.isNotEmpty) {
        message.write('，跳过无法识别 ${parsed.issues.length} 行');
      }
      if (saved.createdTags > 0) message.write('，新建标签 ${saved.createdTags} 个');
      if (saved.createdEvents > 0) {
        message.write('，新建事件 ${saved.createdEvents} 个');
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message.toString())),
      );
    } on ImportFormatException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (e) {
      debugPrint('导入记录失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('导入失败，请稍后重试')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _confirmImport(ImportParseResult parsed) {
    final ThemeData theme = Theme.of(context);
    final List<ImportIssue> issues = parsed.issues;
    return showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text('导入 ${parsed.entries.length} 条记录？'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('共 ${parsed.totalRows} 行数据，其中 ${parsed.entries.length} 行可以导入。'),
            if (parsed.skippedExamples.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Text('模板示例行（${parsed.skippedExamples.length} 行）会自动跳过。'),
            ],
            if (issues.isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                '有 ${issues.length} 行无法识别，将跳过：',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
              const SizedBox(height: 4),
              for (final ImportIssue issue in issues.take(5))
                Text(
                  '第 ${issue.line} 行：${issue.reason}',
                  style: theme.textTheme.bodySmall,
                ),
              if (issues.length > 5)
                Text(
                  '……还有 ${issues.length - 5} 行未列出',
                  style: theme.textTheme.bodySmall,
                ),
            ],
            const SizedBox(height: 10),
            Text(
              '与本机重复的记录会自动跳过；不存在的标签和事件会按名称新建。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            key: const ValueKey<String>('import-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('导入'),
          ),
        ],
      ),
    );
  }

  Future<void> _shareSelectedImage(
    List<LessonRecord> targets, {
    required RecordShareOrder order,
    required bool includeEvent,
    required bool includeTags,
  }) async {
    try {
      await RecordShare.shareListImage(
        targets,
        catalog: widget.catalog,
        eventNames: includeEvent ? _eventNames : const <int, String>{},
        order: order,
        includeTags: includeTags,
        includeEvent: includeEvent,
      );
    } catch (e) {
      debugPrint('分享所选记录图片失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('生成图片失败，请稍后重试')),
      );
    }
  }

  Future<void> _saveSelectedImage(
    List<LessonRecord> targets, {
    required RecordShareOrder order,
    required bool includeEvent,
    required bool includeTags,
  }) async {
    try {
      await RecordShare.saveListImage(
        targets,
        catalog: widget.catalog,
        eventNames: includeEvent ? _eventNames : const <int, String>{},
        order: order,
        includeTags: includeTags,
        includeEvent: includeEvent,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已保存到相册')),
      );
    } catch (e) {
      debugPrint('保存所选记录图片失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ImageSaver.describeError(e))),
      );
    }
  }

  Widget _refreshableEmpty(Widget child) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        return RefreshIndicator(
          onRefresh: () => _load(showLoading: false),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: <Widget>[
              SizedBox(height: constraints.maxHeight, child: child),
            ],
          ),
        );
      },
    );
  }

  Widget _body(BuildContext context, List<LessonRecord> filtered) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(color: colors.error),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    if (_records.isEmpty) {
      return _refreshableEmpty(
        Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.article_outlined, size: 44, color: colors.outline),
                const SizedBox(height: 12),
                Text(
                  '还没有记录',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '点击右下角「记一课」新增一条记录。',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (filtered.isEmpty) {
      final bool narrowed = _query.trim().isNotEmpty ||
          !_eventFilter.isAll ||
          _filterTagIds.isNotEmpty ||
          _monthFilter != null;
      return _refreshableEmpty(
        Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              narrowed ? '没有找到匹配的记录' : '这个课种还没有记录',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }
    final Map<int, String> names = _eventNames;
    return RefreshIndicator(
      onRefresh: () => _load(showLoading: false),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        itemCount: filtered.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (BuildContext context, int index) {
          final LessonRecord record = filtered[index];
          final int? eventId = record.eventId;
          final DivinationPack pack = widget.catalog.packOf(record.packId);
          return RecordCard(
            key: ValueKey<String>('record-${record.id}'),
            record: record,
            lesson: widget.catalog.lesson(record.packId, record.lessonId),
            pack: pack,
            eventName: eventId == null ? null : names[eventId],
            selected: record.id != null && _selectedIds.contains(record.id),
            questionMaxLines: _questionMaxLines,
            onTap: () =>
                _selecting ? _toggleSelect(record) : _openDetail(record),
            onLongPress: _selecting ? null : () => _enterSelect(record),
          );
        },
      ),
    );
  }

  Widget _packBar(BuildContext context) {
    final List<DivinationPack> packs = _enabledPacks;
    if (packs.length <= 1) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Row(
        children: <Widget>[
          PackChip(
            key: const ValueKey<String>('pack-filter-all'),
            label: '全部',
            selected: _packFilter == 'all',
            onTap: () => setState(() {
              _packFilter = 'all';
              _pruneSelectionToVisible();
            }),
          ),
          for (final DivinationPack pack in packs) ...<Widget>[
            const SizedBox(width: 8),
            PackChip(
              key: ValueKey<String>('pack-filter-${pack.id}'),
              label: pack.displayName,
              pack: pack,
              selected: _packFilter == pack.id,
              onTap: () => setState(() {
                _packFilter = pack.id;
                _pruneSelectionToVisible();
              }),
            ),
          ],
        ],
      ),
    );
  }

  Widget _filterBar(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final List<RecordEvent> activeEvents =
        _events.where((RecordEvent event) => !event.isArchived).toList();
    final List<RecordEvent> archivedEvents =
        _events.where((RecordEvent event) => event.isArchived).toList();
    final List<RecordMonth> months = availableRecordMonths(_records);
    // 菜单宽度按各自条目内容估算，月份和事件互不影响。
    final List<_FilterMenuEntry> monthEntries = <_FilterMenuEntry>[
      _FilterMenuEntry('all', '全部月份', _monthCount('all')),
      for (final RecordMonth month in months)
        _FilterMenuEntry(month.key, month.label, _monthCount(month.key)),
    ];
    final double monthMenuWidth = _filterMenuWidth(context, monthEntries);
    final List<_FilterMenuEntry> eventEntries = <_FilterMenuEntry>[
      _FilterMenuEntry('all', '全部事件', _eventCount('all')),
      _FilterMenuEntry('unassigned', '无事件', _eventCount('unassigned')),
      for (final RecordEvent event in activeEvents)
        _FilterMenuEntry('${event.id}', event.name, _eventCount('${event.id}')),
      for (final RecordEvent event in archivedEvents)
        _FilterMenuEntry(
          '${event.id}',
          event.name,
          _eventCount('${event.id}'),
          archived: true,
        ),
    ];
    final double eventMenuWidth = _filterMenuWidth(context, eventEntries);
    final bool hasFilter = !_eventFilter.isAll ||
        _filterTagIds.isNotEmpty ||
        _monthFilter != null;
    final TextStyle chipStyle = theme.textTheme.labelMedium?.copyWith(
          color: colors.onSurface,
          fontWeight: FontWeight.w500,
        ) ??
        const TextStyle(fontSize: 12);
    Widget chip(Widget child) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: LingkeSurface.block(colors),
            borderRadius: BorderRadius.circular(99),
          ),
          child: child,
        );

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Row(
        children: <Widget>[
          PopupMenuButton<String>(
            key: const ValueKey<String>('month-filter'),
            tooltip: '按年月筛选',
            // 弹出菜单默认按 56 的步长向上取整，这里直接给紧约束让宽度贴合内容。
            constraints: BoxConstraints.tightFor(
              width: monthMenuWidth + _kFilterMenuItemHorizontalPadding,
            ),
            onSelected: _onMonthMenu,
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              for (final _FilterMenuEntry entry in monthEntries)
                _filterMenuItem(entry, width: monthMenuWidth),
            ],
            child: chip(Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.calendar_month_outlined,
                  size: 16,
                  color: colors.primary,
                ),
                const SizedBox(width: 5),
                Text(
                  _monthFilter == null ? '全部月份' : _monthFilter!.shortLabel,
                  style: chipStyle,
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.arrow_drop_down,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
              ],
            )),
          ),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            key: const ValueKey<String>('event-filter'),
            tooltip: '筛选事件',
            constraints: BoxConstraints.tightFor(
              width: eventMenuWidth + _kFilterMenuItemHorizontalPadding,
            ),
            onSelected: _onEventMenu,
            itemBuilder: (BuildContext context) {
              final List<_FilterMenuEntry> active = eventEntries
                  .where((_FilterMenuEntry entry) => !entry.archived)
                  .toList();
              final List<_FilterMenuEntry> archived = eventEntries
                  .where((_FilterMenuEntry entry) => entry.archived)
                  .toList();
              return <PopupMenuEntry<String>>[
                for (final _FilterMenuEntry entry in active)
                  _filterMenuItem(entry, width: eventMenuWidth),
                // 归档只是录入时收起入口；筛选旧记录时已归档事件仍要能直接选到。
                if (archived.isNotEmpty) ...<PopupMenuEntry<String>>[
                  const PopupMenuDivider(),
                  for (final _FilterMenuEntry entry in archived)
                    _filterMenuItem(entry, width: eventMenuWidth),
                ],
                const PopupMenuDivider(),
                const PopupMenuItem<String>(
                  value: 'manage',
                  child: Text('管理事件'),
                ),
              ];
            },
            child: chip(Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.event_outlined, size: 16, color: colors.primary),
                const SizedBox(width: 5),
                Text(_eventFilterLabel, style: chipStyle),
                const SizedBox(width: 2),
                Icon(
                  Icons.arrow_drop_down,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
              ],
            )),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            key: const ValueKey<String>('tag-filter'),
            onTap: _pickFilterTags,
            child: chip(Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.label_outline, size: 16, color: colors.primary),
                const SizedBox(width: 5),
                Text(
                  _filterTagIds.isEmpty
                      ? '标签筛选'
                      : '标签筛选 (${_filterTagIds.length})',
                  style: chipStyle,
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.arrow_drop_down,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
              ],
            )),
          ),
          if (hasFilter) ...<Widget>[
            const SizedBox(width: 8),
            GestureDetector(
              key: const ValueKey<String>('clear-filters'),
              onTap: _clearFilters,
              child: chip(Text(
                '清空筛选',
                style: chipStyle.copyWith(color: colors.primary),
              )),
            ),
          ],
        ],
      ),
    );
  }

  /// 估算一组筛选条目需要的宽度：跟标签、条数、徽标文字长度相关，
  /// 但限制在 [120, 232] 内，短内容不空撑，长事件名留出省略号空间。
  double _filterMenuWidth(BuildContext context, List<_FilterMenuEntry> entries) {
    final ThemeData theme = Theme.of(context);
    final TextStyle labelStyle =
        theme.textTheme.labelLarge ?? const TextStyle(fontSize: 14);
    const TextStyle countStyle = TextStyle(fontSize: 12);
    const TextStyle badgeStyle = TextStyle(fontSize: 11, height: 1.3);
    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    final TextDirection direction = Directionality.of(context);

    double measure(String text, TextStyle style) {
      final TextPainter painter = TextPainter(
        text: TextSpan(text: text, style: style),
        maxLines: 1,
        textDirection: direction,
        textScaler: textScaler,
      )..layout();
      final double width = painter.width;
      painter.dispose();
      return width;
    }

    double widest = 0;
    for (final _FilterMenuEntry entry in entries) {
      double width = measure(entry.label, labelStyle);
      if (entry.archived) {
        // 6 间距 + 徽标（左右各 5 内边距）+「已归档」文字
        width += 6 + 10 + measure('已归档', badgeStyle);
      }
      width += 12 + measure('${entry.count} 条', countStyle);
      if (width > widest) widest = width;
    }
    final double wanted = widest.ceilToDouble() + 1;
    if (wanted < 120) return 120;
    if (wanted > 232) return 232;
    return wanted;
  }

  PopupMenuItem<String> _filterMenuItem(
    _FilterMenuEntry entry, {
    required double width,
  }) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final String label = entry.label;
    final int count = entry.count;
    final bool archived = entry.archived;
    return PopupMenuItem<String>(
      value: entry.value,
      child: SizedBox(
        width: width,
        child: Row(
          children: <Widget>[
            Expanded(
              child: Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (archived) ...<Widget>[
                    const SizedBox(width: 6),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.secondaryContainer,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        child: Text(
                          '已归档',
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.3,
                            color: colors.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '$count 条',
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _selectionBar(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(color: theme.dividerColor, width: 0.5),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Wrap(
            alignment: WrapAlignment.spaceEvenly,
            children: <Widget>[
              TextButton.icon(
                key: const ValueKey<String>('batch-event'),
                onPressed: _busy ? null : _assignEvent,
                icon: const Icon(Icons.event_outlined, size: 19),
                label: const Text('归属事件'),
              ),
              TextButton.icon(
                key: const ValueKey<String>('batch-tags'),
                onPressed: _busy ? null : _assignTags,
                icon: const Icon(Icons.label_outline, size: 19),
                label: const Text('标签'),
              ),
              TextButton.icon(
                key: const ValueKey<String>('batch-share'),
                onPressed: _busy ? null : _shareSelected,
                icon: const Icon(Icons.ios_share, size: 19),
                label: const Text('分享'),
              ),
              TextButton.icon(
                key: const ValueKey<String>('batch-delete'),
                onPressed: _busy ? null : _deleteSelected,
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                icon: const Icon(Icons.delete_outline, size: 19),
                label: const Text('删除'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<LessonRecord> filtered = _filtered;
    final Set<int> visibleIds = filtered
        .map((LessonRecord record) => record.id)
        .whereType<int>()
        .toSet();
    final bool allSelected = visibleIds.isNotEmpty &&
        visibleIds.every(_selectedIds.contains);
    final int waitCount = filtered
        .where((LessonRecord r) => r.verification == VerificationStatus.pending)
        .length;
    return Scaffold(
      appBar: AppBar(
        leading: _selecting
            ? IconButton(
                key: const ValueKey<String>('exit-selection'),
                tooltip: '退出多选',
                onPressed: _exitSelect,
                icon: const Icon(Icons.close),
              )
            : null,
        title: Text(_selecting ? '已选 ${_selectedIds.length} 条' : '我的记录'),
        actions: <Widget>[
          if (_selecting)
            TextButton(
              key: const ValueKey<String>('select-all-visible'),
              onPressed: filtered.isEmpty ? null : _selectAll,
              child: Text(allSelected ? '取消全选' : '全选'),
            )
          else
            PopupMenuButton<String>(
              key: const ValueKey<String>('record-actions-menu'),
              tooltip: '导入与导出',
              onSelected: _onRecordMenu,
              itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                const PopupMenuItem<String>(
                  value: 'import',
                  child: Text('导入记录'),
                ),
                PopupMenuItem<String>(
                  value: 'export',
                  enabled: _records.isNotEmpty,
                  child: const Text('导出记录'),
                ),
              ],
            ),
        ],
      ),
      bottomNavigationBar: _selecting ? _selectionBar(context) : null,
      body: Column(
        children: <Widget>[
          _packBar(context),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: TextField(
              key: const ValueKey<String>('record-search'),
              controller: _searchCtrl,
              decoration: lingkeFieldDecoration(
                context,
                hintText: '搜索编号、名称、所问事项、备注',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _query.trim().isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清空搜索',
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() {
                            _query = '';
                            _pruneSelectionToVisible();
                          });
                        },
                        icon: const Icon(Icons.close, size: 18),
                      ),
              ),
              onChanged: (String value) => setState(() {
                _query = value;
                _pruneSelectionToVisible();
              }),
            ),
          ),
          if (!_selecting) _filterBar(context),
          if (!_loading && _error == null && _records.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '共 ${filtered.length} 条 · 待验证 $waitCount',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  PopupMenuButton<RecordListSort>(
                    key: const ValueKey<String>('record-sort-menu'),
                    tooltip: '排序方式',
                    onSelected: (RecordListSort mode) => _onSortMenu(mode.id),
                    itemBuilder: (BuildContext context) =>
                        <PopupMenuEntry<RecordListSort>>[
                      for (final RecordListSort mode in RecordListSort.values)
                        CheckedPopupMenuItem<RecordListSort>(
                          key: ValueKey<String>('sort-option-${mode.id}'),
                          value: mode,
                          checked: _sortMode == mode,
                          child: Text(mode.label),
                        ),
                    ],
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          _sortMode.label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        Icon(
                          Icons.arrow_drop_down,
                          size: 18,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          Expanded(child: _body(context, filtered)),
        ],
      ),
      floatingActionButton: _selecting
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey<String>('add-record'),
              tooltip: '新增记录',
              onPressed: _openEditor,
              icon: const Icon(Icons.edit_outlined, size: 19),
              label: const Text('记一课'),
            ),
      backgroundColor: theme.colorScheme.surface,
    );
  }
}

enum _ExportAction {
  shareImage,
  saveImage,
  shareCsv,
  shareText,
  copyText,
}

class _ExportSheetResult {
  const _ExportSheetResult({
    required this.action,
    required this.order,
    required this.includeEvent,
    required this.includeTags,
    required this.includeNote,
  });

  final _ExportAction action;
  final RecordExportOrder order;
  final bool includeEvent;
  final bool includeTags;
  final bool includeNote;
}

enum _ImportAction { pickFile, template }
/// 筛选下拉条目左右内边距之和（Material 3 PopupMenuItem 默认左右各 12）。
const double _kFilterMenuItemHorizontalPadding = 24;

/// 筛选下拉里的一个条目。
class _FilterMenuEntry {
  const _FilterMenuEntry(
    this.value,
    this.label,
    this.count, {
    this.archived = false,
  });

  final String value;
  final String label;
  final int count;
  final bool archived;
}
