/// 一课灵课（或一签、一卦）里的一个内容分区，例如「偈语」「释卦词」
/// 「签诗」「解曰」。不同课种的分区数量与标题由各自内容包决定。
class LessonSection {
  LessonSection({
    required this.title,
    required List<String> lines,
  }) : lines = List<String>.unmodifiable(lines);

  final String title;
  final List<String> lines;

  factory LessonSection.fromJson(Map<String, dynamic> json) {
    final Object? title = json['title'];
    final Object? lines = json['lines'];
    if (title is! String || title.trim().isEmpty) {
      throw const FormatException('内容分区缺少标题');
    }
    if (lines is! List) {
      throw FormatException('内容分区「${title.trim()}」的 lines 必须是数组');
    }
    final List<String> parsed = <String>[];
    for (final Object? item in lines) {
      if (item is! String || item.trim().isEmpty) {
        throw FormatException('内容分区「${title.trim()}」含空项');
      }
      parsed.add(item.trim());
    }
    if (parsed.isEmpty) {
      throw FormatException('内容分区「${title.trim()}」缺少正文');
    }
    return LessonSection(title: title.trim(), lines: parsed);
  }
}

/// 一课灵课（三十二课之一），或其它课种的一条条目。
class Lesson {
  Lesson({
    required this.id,
    required this.name,
    required this.grade,
    this.pattern = '',
    required List<LessonSection> sections,
    this.unit = '课',
  }) : sections = List<LessonSection>.unmodifiable(sections);

  final int id;
  final String name;
  final String grade;

  /// 五位 0/1 编码，固定顺序为金、木、水、火、土；不按卦象录入的课种为空串。
  final String pattern;

  /// 按原书顺序排列的内容分区。
  final List<LessonSection> sections;

  /// 条目称谓，如「课」「签」「卦」。
  final String unit;

  bool get hasPattern => pattern.isNotEmpty;

  /// 例如「第二十课」「第四十二签」。
  String get numberLabel => '第${chineseNumber(id)}$unit';

  /// 例如「第二十课 · 得禄卦」；没有卦名时只显示编号。
  String get title => name.isEmpty ? numberLabel : '$numberLabel · $name';

  /// 旧字段：第一分区的行（观音灵课即「偈语」）。
  List<String> get verse =>
      sections.isEmpty ? const <String>[] : sections.first.lines;

  /// 旧字段：第二分区的行（观音灵课即「释卦词」）。
  List<String> get explanation =>
      sections.length < 2 ? const <String>[] : sections[1].lines;

  /// 列表里用的一行摘要：第一分区的第一句。
  String get summaryLine => sections.isEmpty || sections.first.lines.isEmpty
      ? ''
      : sections.first.lines.first;

  Lesson withUnit(String unit) => Lesson(
        id: id,
        name: name,
        grade: grade,
        pattern: pattern,
        sections: sections,
        unit: unit,
      );

  /// 旧版（观音灵课）条目格式：verse 四句 + explanation 数组。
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
      sections: <LessonSection>[
        LessonSection(title: '偈语', lines: verseLines),
        LessonSection(title: '释卦词', lines: explanationLines),
      ],
    );
  }

  /// 通用条目格式：id、可选 name、grade、可选 pattern、自定义 sections。
  factory Lesson.fromEntryJson(Map<String, dynamic> json) {
    final Object? id = json['id'];
    final Object? name = json['name'];
    final Object? grade = json['grade'];
    final Object? pattern = json['pattern'];
    final Object? rawSections = json['sections'];
    if (id is! int) {
      throw const FormatException('条目 id 必须是整数');
    }
    if (name != null && name is! String) {
      throw FormatException('条目 $id 的 name 必须是字符串');
    }
    if (grade is! String || grade.trim().isEmpty) {
      throw FormatException('条目 $id 缺少等第');
    }
    if (pattern != null &&
        (pattern is! String ||
            pattern.length != 5 ||
            pattern.contains(RegExp(r'[^01]')))) {
      throw FormatException('条目 $id 的卦象不是五位 0/1 编码');
    }
    if (rawSections is! List || rawSections.isEmpty) {
      throw FormatException('条目 $id 缺少 sections 数组');
    }
    final List<LessonSection> sections = <LessonSection>[];
    for (final Object? item in rawSections) {
      if (item is! Map<String, dynamic>) {
        throw FormatException('条目 $id 的 sections 项必须是对象');
      }
      sections.add(LessonSection.fromJson(item));
    }
    return Lesson(
      id: id,
      name: (name as String? ?? '').trim(),
      grade: grade.trim(),
      pattern: (pattern as String? ?? '').trim(),
      sections: sections,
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

/// 1–99 的中文数字写法（用于「第X课」）。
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