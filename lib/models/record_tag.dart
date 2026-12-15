/// 标签单独建表，名称改变时不用重写每条记录。
const String kTagTable = 'tag';
const String kRecordTagTable = 'record_tag';

class RecordTag {
  const RecordTag({required this.id, required this.name});

  final int id;
  final String name;

  factory RecordTag.fromMap(Map<String, Object?> row) {
    return RecordTag(
      id: (row['id'] as num).toInt(),
      name: parseTagName(row['name'] as String),
    );
  }
}

/// 名称只裁两端空白，不拆逗号、空格：这些也可能是用户起的名字。
String parseTagName(String input) {
  final String name = input.trim();
  if (name.isEmpty) throw const FormatException('请输入标签名称');
  return name;
}

/// 以主键认标签，避免重命名后同一条关联出现两份。
List<RecordTag> uniqueTags(Iterable<RecordTag> tags) {
  final Map<int, RecordTag> byId = <int, RecordTag>{};
  for (final RecordTag tag in tags) {
    byId[tag.id] = tag;
  }
  return byId.values.toList();
}

/// JOIN 行按记录归组；同一条关联即使重复出现也只展示一次。
Map<int, List<RecordTag>> groupRecordTags(List<Map<String, Object?>> rows) {
  final Map<int, List<RecordTag>> grouped = <int, List<RecordTag>>{};
  for (final Map<String, Object?> row in rows) {
    final int recordId = (row['record_id'] as num).toInt();
    grouped
        .putIfAbsent(recordId, () => <RecordTag>[])
        .add(RecordTag.fromMap(row));
  }
  return grouped.map((int id, List<RecordTag> tags) =>
      MapEntry<int, List<RecordTag>>(id, uniqueTags(tags)));
}

/// 多个筛选标签取并集，再由列表叠加搜索条件；空集合表示不限制标签。
bool matchesRecordTags(List<RecordTag> tags, Set<int> selectedIds) =>
    selectedIds.isEmpty ||
    tags.any((RecordTag tag) => selectedIds.contains(tag.id));

/// 与记录源分开注入，widget 测试无需打开 sqflite。
abstract class TagSource {
  Future<List<RecordTag>> queryAll();
  Future<RecordTag> create(String name);
  Future<void> rename(int id, String name);
  Future<void> delete(int id);
}
