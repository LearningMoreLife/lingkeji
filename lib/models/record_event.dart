import 'lesson_record.dart';
import 'record_tag.dart';

const String kEventTable = 'event';

/// 事件独立于记录存在，归档只是收起入口，不改变历史归属。
class RecordEvent {
  const RecordEvent({
    required this.id,
    required this.name,
    this.description,
    this.isArchived = false,
    required this.createdAt,
  });

  final int id;
  final String name;
  final String? description;
  final bool isArchived;
  final DateTime createdAt;

  factory RecordEvent.fromMap(Map<String, Object?> map) => RecordEvent(
        id: (map['id'] as num).toInt(),
        name: map['name'] as String,
        description: map['description'] as String?,
        isArchived: map['is_archived'] == 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (map['created_at'] as num).toInt(),
        ),
      );

  RecordEvent copyWith({String? name, String? description, bool? isArchived}) =>
      RecordEvent(
        id: id,
        name: name ?? this.name,
        description: description ?? this.description,
        isArchived: isArchived ?? this.isArchived,
        createdAt: createdAt,
      );
}

String validateEventName(String name) {
  final String trimmed = name.trim();
  if (trimmed.isEmpty) throw ArgumentError('请填写事件名称');
  return trimmed;
}

List<RecordEvent> visibleEvents(
  List<RecordEvent> events, {
  bool showArchived = false,
}) =>
    events
        .where((RecordEvent event) => showArchived || !event.isArchived)
        .toList();

/// null 与「全部」必须区分，否则取消归属后无法单独找到这些记录。
class EventFilter {
  const EventFilter.all()
      : isAll = true,
        eventId = null;
  const EventFilter.unassigned()
      : isAll = false,
        eventId = null;
  const EventFilter.event(int id)
      : isAll = false,
        eventId = id;

  final bool isAll;
  final int? eventId;

  bool matches(LessonRecord record, Set<int> existingIds) =>
      isAll ||
      (eventId == null
          ? record.eventId == null || !existingIds.contains(record.eventId)
          : record.eventId == eventId);
}

/// 内存实现和测试也沿用完整序列化，避免改归属时漏掉记录的其他字段。
LessonRecord withRecordEvent(LessonRecord record, int? eventId) =>
    record.copyWith(eventId: eventId, tags: record.tags);

/// 按名称复用时保留记录原有字段，只替换标签视图。
LessonRecord withRecordTags(LessonRecord record, List<RecordTag> tags) =>
    record.withTags(tags);
