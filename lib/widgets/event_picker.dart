import 'package:flutter/material.dart';

import '../data/event_db.dart';
import '../models/record_event.dart';
import 'app_card.dart';

/// 包一层结果，区分「选无事件」和「取消弹窗」。
class EventSelection {
  const EventSelection(this.event);
  final RecordEvent? event;
}

Future<EventSelection?> showEventPicker(
  BuildContext context,
  EventSource source, {
  bool allowUnassigned = true,
}) =>
    showDialog<EventSelection>(
      context: context,
      builder: (BuildContext context) => _EventPicker(
        source: source,
        allowUnassigned: allowUnassigned,
      ),
    );

Future<RecordEvent?> showEventEditor(
  BuildContext context,
  EventSource source, {
  RecordEvent? initial,
}) =>
    showDialog<RecordEvent>(
      context: context,
      builder: (BuildContext context) => _EventEditor(
        source: source,
        initial: initial,
      ),
    );

class _EventEditor extends StatefulWidget {
  const _EventEditor({required this.source, this.initial});
  final EventSource source;
  final RecordEvent? initial;

  @override
  State<_EventEditor> createState() => _EventEditorState();
}

class _EventEditorState extends State<_EventEditor> {
  late final TextEditingController name =
      TextEditingController(text: widget.initial?.name);
  late final TextEditingController description =
      TextEditingController(text: widget.initial?.description);
  String? error;
  bool saving = false;

  @override
  void dispose() {
    name.dispose();
    description.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    if (name.text.trim().isEmpty) {
      setState(() => error = '请填写事件名称');
      return;
    }
    setState(() => saving = true);
    try {
      final RecordEvent? initial = widget.initial;
      final RecordEvent result;
      if (initial == null) {
        result = await widget.source.insert(
          name: name.text,
          description: description.text,
        );
      } else {
        result = initial.copyWith(
          name: name.text.trim(),
          description: description.text.trim(),
        );
        await widget.source.update(result);
      }
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (mounted) setState(() => error = '保存失败，请稍后重试');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.initial == null ? '新建事件' : '编辑事件'),
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        contentPadding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              controller: name,
              decoration: lingkeFieldDecoration(context).copyWith(
                hintText: '事件名称（必填）',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: description,
              minLines: 1,
              maxLines: 4,
              decoration: lingkeFieldDecoration(context).copyWith(
                hintText: '说明（可留空）',
              ),
            ),
            if (error != null) ...<Widget>[
              const SizedBox(height: 8),
              Semantics(liveRegion: true, child: Text(error!, style: TextStyle(
                color: Theme.of(context).colorScheme.error,
              ))),
            ],
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(onPressed: saving ? null : save, child: const Text('保存')),
        ],
      );
}

class _EventPicker extends StatefulWidget {
  const _EventPicker({required this.source, required this.allowUnassigned});
  final EventSource source;
  final bool allowUnassigned;

  @override
  State<_EventPicker> createState() => _EventPickerState();
}

class _EventPickerState extends State<_EventPicker> {
  List<RecordEvent>? events;
  String? error;
  bool showArchived = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final List<RecordEvent> loaded = await widget.source.queryAll();
      if (mounted) {
        setState(() {
          events = loaded;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '读取事件失败');
    }
  }

  Future<void> create() async {
    final RecordEvent? event = await showEventEditor(context, widget.source);
    if (event != null && mounted) {
      Navigator.pop(context, EventSelection(event));
    }
  }

  Widget buildOption({required IconData icon, RecordEvent? event}) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool archived = event?.isArchived ?? false;
    final bool unassigned = event == null;
    return Material(
      color: unassigned ? colors.secondaryContainer : colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        minVerticalPadding: 8,
        minLeadingWidth: 24,
        horizontalTitleGap: 10,
        leading: Icon(icon, size: 20,
            color: archived ? colors.onSurfaceVariant : colors.primary),
        title: Text(event?.name ?? '无事件'),
        subtitle: archived ? Text('已归档', style: TextStyle(
          color: colors.onSurfaceVariant,
        )) : null,
        trailing: Icon(Icons.chevron_right, size: 20, color: colors.onSurfaceVariant),
        onTap: () => Navigator.pop(context, EventSelection(event)),
      ),
    );
  }

  Widget buildOptions() {
    if (error != null) {
      return Center(child: TextButton.icon(
        onPressed: load,
        icon: const Icon(Icons.refresh),
        label: Text('$error，重试'),
      ));
    }
    if (events == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final List<RecordEvent> visible = visibleEvents(events!, showArchived: showArchived);
    return ListView.separated(
      shrinkWrap: true,
      primary: false,
      padding: EdgeInsets.zero,
      itemCount: (widget.allowUnassigned ? 1 : 0) + (visible.isEmpty ? 1 : visible.length),
      separatorBuilder: (BuildContext context, int index) => const SizedBox(height: 6),
      itemBuilder: (BuildContext context, int index) {
        if (widget.allowUnassigned && index == 0) {
          return buildOption(icon: Icons.folder_off_outlined);
        }
        if (visible.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              events!.isEmpty ? '还没有事件' : '暂无未归档事件',
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          );
        }
        final RecordEvent event = visible[index - (widget.allowUnassigned ? 1 : 0)];
        return buildOption(
          event: event,
          icon: event.isArchived ? Icons.inventory_2_outlined : Icons.folder_outlined,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      titlePadding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      title: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        spacing: 8,
        overflowAlignment: OverflowBarAlignment.end,
        children: <Widget>[
          Text('选择事件', style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
          )),
          FilterChip(
            avatar: const Icon(Icons.inventory_2_outlined, size: 16),
            label: const Text('显示已归档'),
            selected: showArchived,
            onSelected: (bool value) => setState(() => showArchived = value),
          ),
        ],
      ),
      content: SizedBox(
        width: 340,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: buildOptions(),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton.icon(
          onPressed: create,
          icon: const Icon(Icons.add, size: 18),
          label: const Text('新建事件'),
        ),
      ],
    );
  }
}

/// 保存表单复用同一入口，不提前读库，旧用法不额外增加启动依赖。
class EventField extends StatefulWidget {
  const EventField({
    super.key,
    required this.source,
    required this.eventId,
    required this.onChanged,
    this.compact = false,
    this.enabled = true,
  });

  final EventSource source;
  final int? eventId;
  final ValueChanged<int?> onChanged;

  /// 表单里跟其它输入框并排时用紧凑样式：描边、带标签，和 TextField 一样高
  final bool compact;

  /// 写库期间置为 false，避免记录快照已生成后又改了所属事件
  final bool enabled;

  @override
  State<EventField> createState() => _EventFieldState();
}

class _EventFieldState extends State<EventField> {
  String label = '无事件';

  @override
  void initState() {
    super.initState();
    loadName();
  }

  @override
  void didUpdateWidget(EventField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.eventId != widget.eventId) loadName();
  }

  Future<void> loadName() async {
    final int? id = widget.eventId;
    if (id == null) {
      if (mounted) setState(() => label = '无事件');
      return;
    }
    try {
      final RecordEvent? event = await widget.source.queryById(id);
      if (mounted && widget.eventId == id) {
        setState(() => label = event?.name ?? '无事件');
      }
    } catch (e) {
      if (mounted) setState(() => label = '事件读取失败，点击重选');
    }
  }

  Future<void> pick() async {
    final EventSelection? result =
        await showEventPicker(context, widget.source);
    if (result == null || !mounted) return;
    setState(() => label = result.event?.name ?? '无事件');
    widget.onChanged(result.event?.id);
  }

  @override
  Widget build(BuildContext context) {
    final VoidCallback? tap = widget.enabled ? pick : null;
    if (widget.compact) {
      return InkWell(
        onTap: tap,
        borderRadius: BorderRadius.circular(8),
        child: lingkeLabeledField(
          context,
          '所属事件',
          InputDecorator(
            decoration: lingkeFieldDecoration(
              context,
              suffixIcon: const Icon(Icons.arrow_drop_down, size: 22),
            ).copyWith(suffixIconConstraints: const BoxConstraints(minWidth: 36)),
            child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ),
      );
    }
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('所属事件'),
      subtitle: Text(label),
      trailing: const Icon(Icons.folder_open_outlined),
      onTap: tap,
    );
  }
}
