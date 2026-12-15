import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../data/event_db.dart';
import '../data/lesson_repository.dart';
import '../data/record_db.dart';
import '../models/record_event.dart';
import '../models/record_tag.dart';
import '../widgets/app_card.dart';
import '../widgets/event_picker.dart';
import 'record_list_page.dart';

class EventListPage extends StatefulWidget {
  const EventListPage({
    super.key,
    required this.repository,
    this.store,
    this.tagSource,
    this.eventSource,
    this.clock,
  });

  final LessonRepository repository;
  final RecordStore? store;
  final TagSource? tagSource;
  final EventSource? eventSource;
  final DateTime Function()? clock;

  @override
  State<EventListPage> createState() => _EventListPageState();
}

class _EventListPageState extends State<EventListPage> {
  EventSource get source => widget.eventSource ?? EventDb.instance;
  List<RecordEvent> events = <RecordEvent>[];
  bool loading = true;
  bool showArchived = false;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final List<RecordEvent> loaded = await source.queryAll();
      if (mounted) {
        setState(() {
          events = loaded;
          loading = false;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = '读取事件失败';
        });
      }
    }
  }

  Future<void> edit([RecordEvent? event]) async {
    await showEventEditor(context, source, initial: event);
    if (mounted) await load();
  }

  Future<void> act(RecordEvent event, String action) async {
    if (action == 'edit') return edit(event);
    if (action == 'delete') {
      final bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: const Text('删除事件？'),
          content: Text('「${event.name}」下的记录会保留，改为无事件。'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('删除'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    try {
      if (action == 'delete') {
        await source.delete(event.id);
      } else {
        await source.update(event.copyWith(isArchived: !event.isArchived));
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(action == 'delete'
            ? '已删除事件，记录已保留'
            : event.isArchived
                ? '已取消归档'
                : '已归档，记录不受影响'),
      ));
      await load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('操作失败，请稍后重试')),
        );
      }
    }
  }

  Widget buildEventCard(ColorScheme colors, RecordEvent event) {
    final String description = event.description ?? '';
    return LingkeCard(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        minVerticalPadding: 8,
        title: Text(
          event.name,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: event.isArchived || description.isNotEmpty
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (event.isArchived)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.secondaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Text(
                            '已归档',
                            style: TextStyle(
                              color: colors.onSecondaryContainer,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (description.isNotEmpty) Text(description),
                ],
              )
            : null,
        onTap: () async {
          await Navigator.of(context).push<void>(MaterialPageRoute<void>(
            builder: (BuildContext context) => RecordListPage(
              repository: widget.repository,
              store: widget.store,
              tagSource: widget.tagSource,
              eventSource: source,
              clock: widget.clock,
              initialEvent: event,
            ),
          ));
          if (mounted) await load();
        },
        trailing: PopupMenuButton<String>(
          tooltip: '事件操作',
          onSelected: (String value) => act(event, value),
          itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
            const PopupMenuItem<String>(value: 'edit', child: Text('改名与说明')),
            PopupMenuItem<String>(
              value: 'archive',
              child: Text(event.isArchived ? '取消归档' : '归档'),
            ),
            const PopupMenuItem<String>(value: 'delete', child: Text('删除事件')),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<RecordEvent> shown =
        visibleEvents(events, showArchived: showArchived);
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('事件管理')),
      floatingActionButton: FloatingActionButton(
        onPressed: edit,
        tooltip: '新建事件',
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: LingkeCard(
              shadow: false,
              color: LingkeSurface.block(colors),
              child: CheckboxListTile(
                key: const ValueKey<String>('event-show-archived'),
                title: const Text('显示已归档'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                dense: true,
                visualDensity: VisualDensity.standard,
                value: showArchived,
                onChanged: (bool? value) =>
                    setState(() => showArchived = value ?? false),
              ),
            ),
          ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : error != null
                    ? Center(
                        child: TextButton(
                          onPressed: load,
                          child: Text('$error，重试'),
                        ),
                      )
                    : shown.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    Icons.folder_open_outlined,
                                    size: 32,
                                    color: colors.onSurfaceVariant,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    events.isEmpty
                                        ? '暂无事件，点 + 新建'
                                        : '暂无未归档事件，可查看已归档事件',
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: load,
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
                              separatorBuilder:
                                  (BuildContext context, int index) =>
                                      const SizedBox(height: 8),
                              itemCount: shown.length,
                              itemBuilder: (BuildContext context, int index) =>
                                  buildEventCard(colors, shown[index]),
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}
