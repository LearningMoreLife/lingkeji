import 'package:guanyin_lingke/data/backup_service.dart';
import 'package:guanyin_lingke/data/record_db.dart';
import 'package:guanyin_lingke/models/lesson_record.dart';
import 'package:guanyin_lingke/models/verification_status.dart';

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
