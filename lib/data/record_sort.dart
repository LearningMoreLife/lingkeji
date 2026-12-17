import '../models/divination_pack.dart';
import '../models/lesson.dart';
import '../models/lesson_record.dart';
import '../models/pack_labels.dart';
import 'pack_catalog.dart';

/// 记录列表的排序方式。
///
/// 名称排序按卦名 / 签题升序；时间排序沿用求课时间。
enum RecordListSort {
  name('name', '名称排序'),
  timeAscending('time_asc', '时间正序'),
  timeDescending('time_desc', '时间倒序');

  const RecordListSort(this.id, this.label);

  /// 写入 app_setting 的稳定标识，不要随意更改。
  final String id;

  final String label;

  /// 认不出来的值（没存过、旧值或脏数据）一律回到默认的时间倒序。
  static RecordListSort fromId(String? id) {
    for (final RecordListSort value in RecordListSort.values) {
      if (value.id == id) return value;
    }
    return RecordListSort.timeDescending;
  }
}

/// 导出文件里的排列顺序，默认时间正序（旧记录在前）。
enum RecordExportOrder {
  ascending('asc', '时间正序', '旧记录在上，新记录在下'),
  descending('desc', '时间倒序', '新记录在上，旧记录在下');

  const RecordExportOrder(this.id, this.label, this.hint);

  final String id;
  final String label;
  final String hint;
}

/// 课目标题：和列表、详情一致。
String recordLessonTitle(PackCatalog catalog, LessonRecord record) {
  final DivinationPack pack = catalog.packOf(record.packId);
  final Lesson? lesson = catalog.lesson(record.packId, record.lessonId);
  if (lesson == null) return '第${record.lessonId}${pack.unit}';
  return lessonDisplayTitle(pack, lesson);
}

/// 名称排序用的课名：优先用卦名 / 签题（如「从革卦」），没有名称时退回课目标题。
///
/// 不直接比「第二十课 · 得禄卦」这种带中文数字的整串：按字符编码比较时
/// 「第二十课」会排在「第三课」前面，和编号顺序对不上。
String recordLessonName(PackCatalog catalog, LessonRecord record) {
  final Lesson? lesson = catalog.lesson(record.packId, record.lessonId);
  final String name = lesson?.name.trim() ?? '';
  if (name.isNotEmpty) return name;
  return recordLessonTitle(catalog, record);
}

/// 按列表当前排序方式排列记录。
List<LessonRecord> sortRecords(
  List<LessonRecord> records,
  RecordListSort mode, {
  required PackCatalog catalog,
}) {
  switch (mode) {
    case RecordListSort.name:
      return _stableSort(records, (LessonRecord a, LessonRecord b) {
        final int byName = recordLessonName(
          catalog,
          a,
        ).toLowerCase().compareTo(recordLessonName(catalog, b).toLowerCase());
        if (byName != 0) return byName;
        // 同名课目时新记录在前，避免同一课目的多条记录按随机顺序排列。
        return b.divinedAt.compareTo(a.divinedAt);
      });
    case RecordListSort.timeAscending:
      return _stableSort(
        records,
        (LessonRecord a, LessonRecord b) => a.divinedAt.compareTo(b.divinedAt),
      );
    case RecordListSort.timeDescending:
      return _stableSort(
        records,
        (LessonRecord a, LessonRecord b) => b.divinedAt.compareTo(a.divinedAt),
      );
  }
}

/// 按导出顺序排列记录；同一时刻的记录保持原有相对顺序。
List<LessonRecord> sortRecordsForExport(
  List<LessonRecord> records,
  RecordExportOrder order,
) {
  return _stableSort(records, (LessonRecord a, LessonRecord b) {
    final int byTime = a.divinedAt.compareTo(b.divinedAt);
    return order == RecordExportOrder.ascending ? byTime : -byTime;
  });
}

/// Dart 的 [List.sort] 不保证稳定；同一时刻的多条记录在切换排序或重复导出时
/// 不该互相换位，所以用原始下标兜底。
List<LessonRecord> _stableSort(
  List<LessonRecord> records,
  int Function(LessonRecord a, LessonRecord b) compare,
) {
  final List<_SortEntry> entries = <_SortEntry>[
    for (int i = 0; i < records.length; i++)
      _SortEntry(index: i, record: records[i]),
  ];
  entries.sort((_SortEntry a, _SortEntry b) {
    final int result = compare(a.record, b.record);
    return result != 0 ? result : a.index.compareTo(b.index);
  });
  return entries.map((_SortEntry entry) => entry.record).toList();
}

class _SortEntry {
  const _SortEntry({required this.index, required this.record});

  final int index;
  final LessonRecord record;
}
