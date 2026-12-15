/// 一课灵课（三十二课之一）。
class Lesson {
  Lesson({
    required this.id,
    required this.name,
    required this.grade,
    required this.pattern,
    required List<String> verse,
    required List<String> explanation,
  })  : verse = List<String>.unmodifiable(verse),
        explanation = List<String>.unmodifiable(explanation);

  final int id;
  final String name;
  final String grade;

  /// 五位 0/1 编码，固定顺序为金、木、水、火、土。
  final String pattern;

  /// 五言四句偈语，每句一条。
  final List<String> verse;

  /// 释卦词，按原书语意段落分成四条。
  final List<String> explanation;

  /// 例如「第二十课」。
  String get numberLabel => '第${chineseNumber(id)}课';

  /// 例如「第二十课 · 得禄卦」。
  String get title => '$numberLabel · $name';

  factory Lesson.fromJson(Map<String, dynamic> json) {
    final Object? id = json['id'];
    final Object? name = json['name'];
    final Object? grade = json['grade'];
    final Object? pattern = json['pattern'];
    final Object? verse = json['verse'];
    final Object? explanation = json['explanation'];
    if (id is! int) {
      throw const FormatException('灵课 id 必须是整数');
    }
    if (name is! String || name.trim().isEmpty) {
      throw FormatException('灵课 $id 缺少卦名');
    }
    if (grade is! String || grade.trim().isEmpty) {
      throw FormatException('灵课 $id 缺少等第');
    }
    if (pattern is! String ||
        pattern.length != 5 ||
        pattern.contains(RegExp(r'[^01]'))) {
      throw FormatException('灵课 $id 的卦象不是五位 0/1 编码');
    }
    List<String> readLines(Object? value, String field) {
      if (value is! List) {
        throw FormatException('灵课 $id 的 $field 必须是数组');
      }
      final List<String> lines = <String>[];
      for (final Object? item in value) {
        if (item is! String || item.trim().isEmpty) {
          throw FormatException('灵课 $id 的 $field 含空项');
        }
        lines.add(item.trim());
      }
      return lines;
    }

    final List<String> verseLines = readLines(verse, 'verse');
    final List<String> explanationLines = readLines(explanation, 'explanation');
    if (verseLines.length != 4) {
      throw FormatException('灵课 $id 的偈语应为四句');
    }
    if (explanationLines.isEmpty) {
      throw FormatException('灵课 $id 缺少释卦词');
    }
    return Lesson(
      id: id,
      name: name.trim(),
      grade: grade.trim(),
      pattern: pattern,
      verse: verseLines,
      explanation: explanationLines,
    );
  }
}

/// 原书说明中的一篇静态资料（序、法语、偈、缘起等）。
class OriginalNote {
  OriginalNote({
    required this.id,
    required this.title,
    required this.author,
    required List<String> paragraphs,
  }) : paragraphs = List<String>.unmodifiable(paragraphs);

  final String id;
  final String title;
  final String author;
  final List<String> paragraphs;

  factory OriginalNote.fromJson(Map<String, dynamic> json) {
    final Object? id = json['id'];
    final Object? title = json['title'];
    final Object? author = json['author'];
    final Object? paragraphs = json['paragraphs'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('原书说明缺少 id');
    }
    if (title is! String || title.trim().isEmpty) {
      throw FormatException('原书说明 $id 缺少标题');
    }
    if (author != null && author is! String) {
      throw FormatException('原书说明 $id 的 author 必须是字符串');
    }
    if (paragraphs is! List) {
      throw FormatException('原书说明 $id 的 paragraphs 必须是数组');
    }
    final List<String> lines = <String>[];
    for (final Object? item in paragraphs) {
      if (item is! String || item.trim().isEmpty) {
        throw FormatException('原书说明 $id 的 paragraphs 含空项');
      }
      lines.add(item.trim());
    }
    if (lines.isEmpty) {
      throw FormatException('原书说明 $id 缺少正文');
    }
    return OriginalNote(
      id: id,
      title: title.trim(),
      author: (author as String? ?? '').trim(),
      paragraphs: lines,
    );
  }
}

/// 1–32 的中文数字写法（用于「第X课」）。
String chineseNumber(int value) {
  const List<String> digits = <String>[
    '零',
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '七',
    '八',
    '九',
  ];
  if (value < 0 || value > 99) return value.toString();
  if (value < 10) return digits[value];
  final int tens = value ~/ 10;
  final int ones = value % 10;
  final String prefix = tens == 1 ? '十' : '${digits[tens]}十';
  return ones == 0 ? prefix : '$prefix${digits[ones]}';
}
