import 'verification_status.dart';

/// 一条求课记录。
class LessonRecord {
  const LessonRecord({
    this.id,
    required this.lessonId,
    this.question = '',
    required this.divinedAt,
    this.verification = VerificationStatus.pending,
    this.note = '',
    required this.createdAt,
    required this.updatedAt,
  });

  /// 数据库主键，插入前为 null。
  final int? id;

  /// 课号 1–32。
  final int lessonId;

  /// 所问事项，可为空。
  final String question;

  /// 实际求课时间。
  final DateTime divinedAt;

  /// 是否应验，默认待验证。
  final VerificationStatus verification;

  /// 个人备注，可为空。
  final String note;

  final DateTime createdAt;
  final DateTime updatedAt;

  LessonRecord copyWith({
    int? id,
    int? lessonId,
    String? question,
    DateTime? divinedAt,
    VerificationStatus? verification,
    String? note,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return LessonRecord(
      id: id ?? this.id,
      lessonId: lessonId ?? this.lessonId,
      question: question ?? this.question,
      divinedAt: divinedAt ?? this.divinedAt,
      verification: verification ?? this.verification,
      note: note ?? this.note,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// 写入 SQLite 的列映射。
  Map<String, Object?> toDbMap({bool includeId = false}) {
    return <String, Object?>{
      if (includeId) 'id': id,
      'lesson_id': lessonId,
      'question': question,
      'divined_at': divinedAt.millisecondsSinceEpoch,
      'verification': verification.code,
      'note': note,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
    };
  }

  factory LessonRecord.fromDbMap(Map<String, Object?> map) {
    int readInt(String key) {
      final Object? value = map[key];
      if (value is int) return value;
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value) ?? 0;
      return 0;
    }

    return LessonRecord(
      id: map['id'] == null ? null : readInt('id'),
      lessonId: readInt('lesson_id'),
      question: (map['question'] as String?) ?? '',
      divinedAt: DateTime.fromMillisecondsSinceEpoch(readInt('divined_at')),
      verification: VerificationStatus.fromCode(map['verification']),
      note: (map['note'] as String?) ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(readInt('created_at')),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(readInt('updated_at')),
    );
  }
}
