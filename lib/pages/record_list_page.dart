import 'package:flutter/material.dart';

import '../data/backup_service.dart';
import '../data/lesson_repository.dart';
import '../data/record_db.dart';
import '../models/lesson_record.dart';
import '../widgets/app_card.dart';
import '../widgets/backup_sheet.dart';
import '../widgets/record_card.dart';
import 'record_detail_page.dart';
import 'record_edit_page.dart';

/// 我的记录：按求课时间倒序的列表、搜索、新增、备份与恢复入口。
class RecordListPage extends StatefulWidget {
  const RecordListPage({
    super.key,
    required this.repository,
    this.store,
    this.fileIo,
    this.clock,
  });

  final LessonRepository repository;
  final RecordStore? store;
  final BackupFileIo? fileIo;
  final DateTime Function()? clock;

  @override
  State<RecordListPage> createState() => _RecordListPageState();
}

class _RecordListPageState extends State<RecordListPage> {
  final TextEditingController _searchCtrl = TextEditingController();

  List<LessonRecord> _records = const <LessonRecord>[];
  bool _loading = true;
  String? _error;
  String _query = '';

  RecordStore get _store => widget.store ?? RecordDb.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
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
      if (!mounted) return;
      setState(() {
        _records = records;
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

  List<LessonRecord> get _filtered {
    final String query = _query.trim().toLowerCase();
    if (query.isEmpty) return _records;
    final int? idQuery = int.tryParse(query);
    return _records.where((LessonRecord record) {
      final String name = widget.repository.byId(record.lessonId)?.name ?? '';
      return (idQuery != null && record.lessonId == idQuery) ||
          name.toLowerCase().contains(query) ||
          record.question.toLowerCase().contains(query) ||
          record.note.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  Future<void> _openEditor() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => RecordEditPage(
          repository: widget.repository,
          store: _store,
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
          repository: widget.repository,
          store: _store,
          clock: widget.clock,
        ),
      ),
    );
    if (mounted) await _load(showLoading: false);
  }

  Future<void> _openBackup() async {
    final bool? restored = await showBackupSheet(
      context,
      store: _store,
      fileIo: widget.fileIo,
      clock: widget.clock,
    );
    if (!mounted) return;
    if (restored == true) {
      await _load(showLoading: false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('备份已恢复，记录列表已刷新。')),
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

  Widget _body(BuildContext context) {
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
                '点击右下角的 + 新增一条求课记录。',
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
    final List<LessonRecord> filtered = _filtered;
    if (filtered.isEmpty) {
      return _refreshableEmpty(
        Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            '没有找到匹配的记录',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(showLoading: false),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        itemCount: filtered.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (BuildContext context, int index) {
          final LessonRecord record = filtered[index];
          return RecordCard(
            key: ValueKey<String>('record-${record.id}'),
            record: record,
            lesson: widget.repository.byId(record.lessonId),
            onTap: () => _openDetail(record),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的记录'),
        actions: <Widget>[
          PopupMenuButton<String>(
            key: const ValueKey<String>('records-menu'),
            tooltip: '操作',
            icon: const Icon(Icons.more_vert),
            onSelected: (String value) {
              if (value == 'backup') _openBackup();
            },
            itemBuilder: (BuildContext context) => const <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'backup',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.backup_outlined),
                  title: Text('备份与恢复'),
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: TextField(
              key: const ValueKey<String>('record-search'),
              controller: _searchCtrl,
              decoration: lingkeFieldDecoration(
                context,
                hintText: '搜索课号、卦名、所问事项、备注',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _query.trim().isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清空搜索',
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                        icon: const Icon(Icons.close, size: 18),
                      ),
              ),
              onChanged: (String value) => setState(() => _query = value),
            ),
          ),
          Expanded(child: _body(context)),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        key: const ValueKey<String>('add-record'),
        tooltip: '新增记录',
        onPressed: _openEditor,
        child: const Icon(Icons.add),
      ),
      backgroundColor: theme.colorScheme.surface,
    );
  }
}
