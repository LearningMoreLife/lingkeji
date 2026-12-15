String _two(int value) => value.toString().padLeft(2, '0');

/// 统一的记录日期格式：2026-12-15。
String formatRecordDate(DateTime time) =>
    '${time.year}-${_two(time.month)}-${_two(time.day)}';

/// 统一的记录时间格式：2026-12-15 15:30。
String formatRecordTime(DateTime time) =>
    '${formatRecordDate(time)} ${_two(time.hour)}:${_two(time.minute)}';

/// 详情页时间行用的星期，例如「周二」。
String formatRecordWeekday(DateTime time) {
  const List<String> names = <String>['一', '二', '三', '四', '五', '六', '日'];
  return '周${names[time.weekday - 1]}';
}
