import '../models/lesson_record.dart';

/// 只存年月，不把月初某个时刻当作月份，避免时区和夏令时影响比较。
class RecordMonth {
  const RecordMonth(this.year, this.month) : assert(month >= 1 && month <= 12);

  factory RecordMonth.fromTime(DateTime time) {
    final DateTime local = time.toLocal();
    return RecordMonth(local.year, local.month);
  }

  final int year;
  final int month;

  String get label => '$year 年 $month 月';

  /// 筛选按钮里用的短写法，和事件筛选并排时放得下。
  String get shortLabel => '$year-${month.toString().padLeft(2, '0')}';

  /// 菜单项用的稳定键：`2026-12`。
  String get key => shortLabel;

  static RecordMonth? fromKey(String? key) {
    if (key == null) return null;
    final RegExpMatch? match = RegExp(
      r'^(\d{4})-(\d{1,2})$',
    ).firstMatch(key.trim());
    if (match == null) return null;
    final int? year = int.tryParse(match.group(1)!);
    final int? month = int.tryParse(match.group(2)!);
    if (year == null || month == null || month < 1 || month > 12) return null;
    return RecordMonth(year, month);
  }

  @override
  bool operator ==(Object other) =>
      other is RecordMonth && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => key;
}

/// 从全部记录生成倒序、去重的月份；不能用筛选后的结果，否则选完月份其它选项会消失。
List<RecordMonth> availableRecordMonths(Iterable<LessonRecord> records) {
  final Set<RecordMonth> months = records
      .map((LessonRecord record) => RecordMonth.fromTime(record.divinedAt))
      .toSet();
  return months.toList()..sort((RecordMonth a, RecordMonth b) {
    final int byYear = b.year.compareTo(a.year);
    return byYear != 0 ? byYear : b.month.compareTo(a.month);
  });
}

/// 记录是否属于指定年月；[month] 为 null 表示不限制。
bool matchesRecordMonth(LessonRecord record, RecordMonth? month) {
  if (month == null) return true;
  return RecordMonth.fromTime(record.divinedAt) == month;
}

/// 按年月筛选记录；null 表示全部。
List<LessonRecord> filterRecordsByMonth(
  List<LessonRecord> records,
  RecordMonth? month,
) {
  if (month == null) return records;
  return records
      .where((LessonRecord record) => matchesRecordMonth(record, month))
      .toList();
}
