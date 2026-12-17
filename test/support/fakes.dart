import 'package:flutter/material.dart' show ThemeMode;
import 'package:lingkeji/data/backup_service.dart';
import 'package:lingkeji/data/display_settings.dart';
import 'package:lingkeji/data/edition_settings.dart';
import 'package:lingkeji/data/event_db.dart';
import 'package:lingkeji/data/pack_settings.dart';
import 'package:lingkeji/data/pack_registry.dart';
import 'package:lingkeji/data/record_db.dart';
import 'package:lingkeji/data/record_sort.dart';
import 'package:lingkeji/models/lesson_record.dart';
import 'package:lingkeji/models/record_event.dart';
import 'package:lingkeji/models/record_tag.dart';
import 'package:lingkeji/models/verification_status.dart';

/// 内存记录源：widget 测试不需要 SQLite 插件。
class InMemoryRecordStore implements RecordStore {
  InMemoryRecordStore([Iterable<LessonRecord> initial = const <LessonRecord>[]]) {
    for (final LessonRecord record in initial) {
      final int id = record.id ?? _nextId;
      records.add(record.copyWith(id: id));
      if (id >= _nextId) _nextId = id + 1;
    }
  }

  final List<LessonRecord> records = <LessonRecord>[];
  int _nextId = 1;

  bool failUpdateVerification = false;
  bool failInsert = false;
  bool failUpdate = false;
  bool failDelete = false;
  bool failReplaceAll = false;
  bool failCount = false;

  @override
  Future<List<LessonRecord>> queryAll() async {
    final List<LessonRecord> sorted = List<LessonRecord>.of(records);
    sorted.sort((LessonRecord a, LessonRecord b) {
      final int byTime = b.divinedAt.compareTo(a.divinedAt);
      if (byTime != 0) return byTime;
      return (b.id ?? 0).compareTo(a.id ?? 0);
    });
    return sorted;
  }

  @override
  Future<LessonRecord?> queryById(int id) async {
    for (final LessonRecord record in records) {
      if (record.id == id) return record;
    }
    return null;
  }

  @override
  Future<int> insert(LessonRecord record) async {
    if (failInsert) throw StateError('insert failed');
    final int id = _nextId++;
    records.add(record.copyWith(id: id));
    return id;
  }

  @override
  Future<int> update(LessonRecord record) async {
    if (failUpdate) throw StateError('update failed');
    final int? id = record.id;
    if (id == null) throw ArgumentError('missing id');
    final int index = records.indexWhere((LessonRecord r) => r.id == id);
    if (index < 0) return 0;
    records[index] = record;
    return 1;
  }

  @override
  Future<int> updateVerification(
    int id,
    VerificationStatus verification,
    DateTime updatedAt,
  ) async {
    if (failUpdateVerification) throw StateError('update failed');
    final int index = records.indexWhere((LessonRecord r) => r.id == id);
    if (index < 0) return 0;
    records[index] = records[index].copyWith(
      verification: verification,
      updatedAt: updatedAt,
    );
    return 1;
  }

  @override
  Future<int> delete(int id) async {
    if (failDelete) throw StateError('delete failed');
    final int before = records.length;
    records.removeWhere((LessonRecord r) => r.id == id);
    return before - records.length;
  }

  @override
  Future<int> deleteByIds(List<int> ids) async {
    if (failDelete) throw StateError('delete failed');
    final Set<int> targets = ids.toSet();
    final int before = records.length;
    records.removeWhere((LessonRecord r) => targets.contains(r.id));
    return before - records.length;
  }

  @override
  Future<int> applyTags(
    List<int> recordIds, {
    List<RecordTag>? add,
    List<RecordTag>? remove,
  }) async {
    final Set<int> ids = recordIds.toSet();
    final Set<int> addIds =
        (add ?? const <RecordTag>[]).map((RecordTag t) => t.id).toSet();
    final Set<int> removeIds =
        (remove ?? const <RecordTag>[]).map((RecordTag t) => t.id).toSet();
    addIds.removeAll(removeIds);
    int changed = 0;
    for (int i = 0; i < records.length; i++) {
      final LessonRecord record = records[i];
      if (record.id == null || !ids.contains(record.id)) continue;
      final Map<int, RecordTag> next = <int, RecordTag>{
        for (final RecordTag tag in record.tags) tag.id: tag,
      };
      final int before = next.length;
      bool touched = false;
      for (final int id in removeIds) {
        if (next.remove(id) != null) touched = true;
      }
      for (final RecordTag tag in add ?? const <RecordTag>[]) {
        if (addIds.contains(tag.id) && next[tag.id] == null) {
          next[tag.id] = tag;
          touched = true;
        }
      }
      if (touched || next.length != before) {
        records[i] = record.withTags(next.values.toList());
        changed++;
      }
    }
    return changed;
  }

  @override
  Future<int> count() async {
    if (failCount) throw StateError('count failed');
    return records.length;
  }

  @override
  Future<void> replaceAll(List<LessonRecord> next) async {
    if (failReplaceAll) throw StateError('replace failed');
    final List<LessonRecord> replacement = next
        .map((LessonRecord r) => r.copyWith())
        .toList(growable: false);
    records
      ..clear()
      ..addAll(replacement);
    final int maxId = records.fold<int>(
      0,
      (int value, LessonRecord r) => (r.id ?? 0) > value ? (r.id ?? 0) : value,
    );
    if (maxId >= _nextId) _nextId = maxId + 1;
  }
}

/// 内存标签目录：页面测试不碰 sqflite。
class InMemoryTagSource implements TagSource {
  final List<RecordTag> tags = <RecordTag>[];
  int _nextId = 1;

  InMemoryTagSource([Iterable<RecordTag> initial = const <RecordTag>[]]) {
    for (final RecordTag tag in initial) {
      tags.add(tag);
      if (tag.id >= _nextId) _nextId = tag.id + 1;
    }
  }

  @override
  Future<List<RecordTag>> queryAll() async {
    final List<RecordTag> sorted = List<RecordTag>.of(tags)
      ..sort((RecordTag a, RecordTag b) {
        final int byName = a.name.compareTo(b.name);
        return byName != 0 ? byName : a.id.compareTo(b.id);
      });
    return sorted;
  }

  @override
  Future<RecordTag> create(String name) async {
    final String parsed = parseTagName(name);
    for (final RecordTag tag in tags) {
      if (tag.name == parsed) return tag;
    }
    final RecordTag created = RecordTag(id: _nextId++, name: parsed);
    tags.add(created);
    return created;
  }

  @override
  Future<void> rename(int id, String name) async {
    final String parsed = parseTagName(name);
    if (tags.any((RecordTag tag) => tag.name == parsed && tag.id != id)) {
      throw const FormatException('已有同名标签，请换个名称');
    }
    final int index = tags.indexWhere((RecordTag tag) => tag.id == id);
    if (index >= 0) tags[index] = RecordTag(id: id, name: parsed);
  }

  @override
  Future<void> delete(int id) async {
    tags.removeWhere((RecordTag tag) => tag.id == id);
  }
}

/// 内存事件目录；归属批量写入直接改内存记录源。
class InMemoryEventSource implements EventSource {
  InMemoryEventSource(this.records);

  final InMemoryRecordStore records;
  final List<RecordEvent> events = <RecordEvent>[];
  int _nextId = 1;

  InMemoryEventSource.withEvents(
    this.records,
    Iterable<RecordEvent> initial,
  ) {
    for (final RecordEvent event in initial) {
      events.add(event);
      if (event.id >= _nextId) _nextId = event.id + 1;
    }
  }

  @override
  Future<List<RecordEvent>> queryAll() async {
    final List<RecordEvent> sorted = List<RecordEvent>.of(events)
      ..sort((RecordEvent a, RecordEvent b) {
        final int byTime = b.createdAt.compareTo(a.createdAt);
        return byTime != 0 ? byTime : b.id.compareTo(a.id);
      });
    return sorted;
  }

  @override
  Future<RecordEvent?> queryById(int id) async {
    for (final RecordEvent event in events) {
      if (event.id == id) return event;
    }
    return null;
  }

  @override
  Future<RecordEvent> insert({
    required String name,
    String? description,
  }) async {
    final String parsed = validateEventName(name);
    final RecordEvent event = RecordEvent(
      id: _nextId++,
      name: parsed,
      description: description?.trim(),
      createdAt: DateTime.now(),
    );
    events.add(event);
    return event;
  }

  @override
  Future<void> update(RecordEvent event) async {
    final int index = events.indexWhere((RecordEvent e) => e.id == event.id);
    if (index >= 0) events[index] = event;
  }

  @override
  Future<void> delete(int id) async {
    events.removeWhere((RecordEvent event) => event.id == id);
    for (int i = 0; i < records.records.length; i++) {
      if (records.records[i].eventId == id) {
        records.records[i] = withRecordEvent(records.records[i], null);
      }
    }
  }

  @override
  Future<int> assignRecords(List<int> recordIds, int? eventId) async {
    final Set<int> ids = recordIds.toSet();
    int changed = 0;
    for (int i = 0; i < records.records.length; i++) {
      final LessonRecord record = records.records[i];
      if (record.id != null && ids.contains(record.id)) {
        records.records[i] = withRecordEvent(record, eventId);
        changed++;
      }
    }
    return changed;
  }
}

/// 内存内容包开关：null 表示从未设置过（默认全启用）。
class FakePackSettings implements PackSettingsSource {
  FakePackSettings([this.enabled]);

  Set<String>? enabled;
  bool failSave = false;
  int saveCalls = 0;

  @override
  Future<Set<String>?> loadEnabledPackIds() async {
    final Set<String>? current = enabled;
    return current == null ? null : Set<String>.of(current);
  }

  @override
  Future<void> saveEnabledPackIds(Set<String> ids) async {
    saveCalls++;
    if (failSave) throw StateError('save failed');
    enabled = Set<String>.of(ids);
  }
}

/// 内存底本选择：默认灵岩山寺流通版。
class FakeEditionSettings implements EditionSettingsSource {
  FakeEditionSettings([this.editionId = kGuanyinDefaultEditionId]);

  String editionId;
  bool failLoad = false;
  bool failSave = false;
  int saveCalls = 0;

  @override
  Future<String> loadGuanyinEditionId() async {
    if (failLoad) throw StateError('load failed');
    return normalizeGuanyinEditionId(editionId);
  }

  @override
  Future<void> saveGuanyinEditionId(String editionId) async {
    saveCalls++;
    if (failSave) throw StateError('save failed');
    this.editionId = normalizeGuanyinEditionId(editionId);
  }
}

/// 内存显示设置：主题、字号、列表排序与问题行数。
class FakeDisplaySettings implements DisplaySettingsSource {
  FakeDisplaySettings({
    this.themeMode = ThemeMode.system,
    this.followSystemTextScale = false,
    this.questionMaxLines = kDefaultRecordListQuestionMaxLines,
    this.sort = RecordListSort.timeDescending,
  });

  ThemeMode themeMode;
  bool followSystemTextScale;
  int questionMaxLines;
  RecordListSort sort;
  bool failLoad = false;
  bool failSave = false;
  int saveCalls = 0;

  void _checkLoad() {
    if (failLoad) throw StateError('load failed');
  }

  void _checkSave() {
    saveCalls++;
    if (failSave) throw StateError('save failed');
  }

  @override
  Future<ThemeMode> loadThemeMode() async {
    _checkLoad();
    return themeMode;
  }

  @override
  Future<void> saveThemeMode(ThemeMode mode) async {
    _checkSave();
    themeMode = mode;
  }

  @override
  Future<bool> loadFollowSystemTextScale() async {
    _checkLoad();
    return followSystemTextScale;
  }

  @override
  Future<void> saveFollowSystemTextScale(bool value) async {
    _checkSave();
    followSystemTextScale = value;
  }

  @override
  Future<int> loadRecordListQuestionMaxLines() async {
    _checkLoad();
    return questionMaxLines;
  }

  @override
  Future<void> saveRecordListQuestionMaxLines(int value) async {
    _checkSave();
    questionMaxLines = value;
  }

  @override
  Future<RecordListSort> loadRecordListSort() async {
    _checkLoad();
    return sort;
  }

  @override
  Future<void> saveRecordListSort(RecordListSort sort) async {
    _checkSave();
    this.sort = sort;
  }
}

class FakeBackupFileIo implements BackupFileIo {
  bool saveResult = true;
  bool saveThrows = false;
  String? savedName;
  String? savedContent;
  String? pickText;
  bool pickThrowsFormat = false;
  int pickCalls = 0;
  int saveCalls = 0;

  @override
  Future<bool> saveJson(String fileName, String content) async {
    saveCalls++;
    if (saveThrows) throw StateError('disk full');
    savedName = fileName;
    savedContent = content;
    return saveResult;
  }

  @override
  Future<String?> pickJsonText() async {
    pickCalls++;
    if (pickThrowsFormat) {
      throw const BackupException('备份文件损坏或不是有效的文本文件，无法恢复。');
    }
    return pickText;
  }
}
