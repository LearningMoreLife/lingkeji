import 'dice_pair.dart';
import 'divination_pack.dart';
import 'lesson.dart';

/// 条目标题：双骰课种用「方位 · 卦名」，其余沿用「第X课 · 卦名」。
String lessonDisplayTitle(DivinationPack pack, Lesson lesson) {
  if (pack.usesDice && lesson.hasPattern) {
    final String direction = diceDirectionLabel(lesson.pattern);
    return lesson.name.isEmpty ? direction : '$direction · ${lesson.name}';
  }
  return lesson.title;
}

/// 编号 / 方位标签：双骰课种返回「下东」，其余返回「第四十二签」。
String lessonRefLabel(DivinationPack pack, Lesson lesson) {
  if (pack.usesDice && lesson.hasPattern) {
    return diceDirectionLabel(lesson.pattern);
  }
  return lesson.numberLabel;
}

/// 列表左侧小瓦片里的短标签：双骰课种为两位方位，其余为数字。
String lessonTileLabel(DivinationPack pack, Lesson lesson) {
  if (pack.usesDice && lesson.hasPattern) {
    return diceDirectionLabel(lesson.pattern);
  }
  return '${lesson.id}';
}