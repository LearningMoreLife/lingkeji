import '../models/divination_pack.dart';
import '../models/lesson_record.dart';
import '../models/record_event.dart';
import '../models/record_tag.dart';
import '../models/verification_status.dart';
import 'pack_catalog.dart';
import 'pack_registry.dart';
import 'record_export.dart';

/// 导入时跳过的一行。
class ImportIssue {
  const ImportIssue(this.line, this.reason);

  /// 文件里的行号，从 1 开始（表头是第 1 行）。
  final int line;

  /// 给用户看的原因。
  final String reason;
}

/// 一份 CSV 的解析结果：能导入的记录，以及被跳过的行。
class ImportParseResult {
  const ImportParseResult({
    required this.entries,
    required this.issues,
    required this.totalRows,
    this.skippedExamples = const <int>[],
  });

  final List<ImportEntry> entries;

  List<LessonRecord> get records =>
      entries.map((ImportEntry entry) => entry.record).toList();

  final List<ImportIssue> issues;

  /// 数据行数（不含表头、示例行，空行已排除）。
  final int totalRows;

  /// 被认出是模板示例而跳过的行号，从 1 开始。
  final List<int> skippedExamples;
}

/// CSV 只携带名称，解析阶段不伪造本机主键，落库时才解析关联。
class ImportEntry {
  const ImportEntry({
    required this.record,
    required this.tagNames,
    required this.eventName,
  });

  final LessonRecord record;
  final List<String> tagNames;
  final String eventName;
}

class ImportSaveResult {
  const ImportSaveResult({
    required this.imported,
    required this.duplicates,
    required this.createdTags,
    required this.createdEvents,
  });

  final int imported;
  final int duplicates;
  final int createdTags;
  final int createdEvents;
}

/// 运行时绑定到同一事务；内存实现可验证名称解析，不需要原生插件。
abstract class RecordImportTarget {
  Future<List<LessonRecord>> queryRecords();
  Future<List<RecordTag>> queryTags();
  Future<List<RecordEvent>> queryEvents();
  Future<RecordTag> createTag(String name);
  Future<RecordEvent> createEvent(String name);
  Future<void> insertAll(List<LessonRecord> records);
}

/// 整份文件都没法处理时抛出，[message] 直接给用户看。
class ImportFormatException implements Exception {
  const ImportFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 把导出的 CSV 或手填模板读回来。
///
/// 列顺序可以变：按表头名字找列；缺「时间」用导入时刻，缺「课种」按观音灵课，
/// 缺「是否应验」按待验证。课名由本机内容包按课种 + 编号重新匹配，不用文件里的名字。
class RecordImporter {
  RecordImporter._();

  static const String _time = '时间';
  static const String _pack = '课种';
  static const String _number = '编号';
  // 「课名」只作说明，导入时按课种 + 编号重新匹配，不需要读取
  static const String _question = '所问事项';
  static const String _verification = '是否应验';
  static const String _note = '备注';
  static const String _tags = '标签';
  static const String _event = '事件';

  /// 兼容手改表头的别称：都归到规范列名上。
  static const Map<String, String> _headerAliases = <String, String>{
    '课号': _number,
    '卦号': _number,
    '签号': _number,
    '编号/号': _number,
    '问题': _question,
    '所问': _question,
    '应验': _verification,
    '应验状态': _verification,
    '是否相应': _verification,
  };

  /// 解析 CSV 文本。单行出错只跳过那一行，坏行原因放进 [ImportParseResult.issues]；
  /// 表头连「编号」都认不出来、文件为空这类问题直接抛 [ImportFormatException]。
  /// [now] 只给测试固定「时间留空」的默认值用。
  static ImportParseResult parseCsv(
    String content, {
    required PackCatalog catalog,
    DateTime? now,
  }) {
    final List<List<String>> allRows = splitCsv(content);
    // 空行跳过，但行号要按原始文件算，用户才找得到是哪一行
    final List<int> lineNumbers = <int>[];
    final List<List<String>> rows = <List<String>>[];
    for (int i = 0; i < allRows.length; i++) {
      if (_isBlankRow(allRows[i])) continue;
      rows.add(allRows[i]);
      lineNumbers.add(i + 1);
    }
    if (rows.isEmpty) {
      throw const ImportFormatException('文件是空的，没有可导入的内容。');
    }

    final List<String> header = rows.first
        .map((String cell) => _baseHeaderName(cell))
        .map((String name) => _headerAliases[name] ?? name)
        .toList();
    final Map<String, int> columns = <String, int>{};
    for (int i = 0; i < header.length; i++) {
      // 同名列只认第一个，避免手改的表头把数据抢走
      columns.putIfAbsent(header[i], () => i);
    }
    if (!columns.containsKey(_number)) {
      throw const ImportFormatException(
        '这份 CSV 至少要保留「编号」列（课号 / 卦号 / 签号也可以）。\n'
        '请用本 App 导出的 CSV，或按模板填写。',
      );
    }
    final bool hasVerification = columns.containsKey(_verification);

    // 时间留空时整份文件共用导入时刻，不让同一批记录前后差出几秒
    final DateTime importTime = _minuteOf(now ?? DateTime.now());
    final List<ImportEntry> entries = <ImportEntry>[];
    final List<ImportIssue> issues = <ImportIssue>[];
    final List<int> skippedExamples = <int>[];
    for (int i = 1; i < rows.length; i++) {
      // 示例标记只在模板里出现；手改过的真实记录若真以这些字开头，导入前一眼能看见
      if (_isExampleRow(rows[i], columns)) {
        skippedExamples.add(lineNumbers[i]);
        continue;
      }
      try {
        entries.add(
          ImportEntry(
            record: _parseRow(
              rows[i],
              columns,
              catalog,
              importTime,
              hasVerification: hasVerification,
            ),
            tagNames: _cell(rows[i], columns[_tags])
                .split(RegExp(r'[、;；|，,]'))
                .map((String name) => name.trim())
                .where((String name) => name.isNotEmpty)
                .toSet()
                .toList(),
            eventName: _cell(rows[i], columns[_event]).trim(),
          ),
        );
      } on _RowFormatException catch (e) {
        issues.add(ImportIssue(lineNumbers[i], e.reason));
      }
    }
    return ImportParseResult(
      entries: entries,
      issues: issues,
      totalRows: rows.length - 1 - skippedExamples.length,
      skippedExamples: skippedExamples,
    );
  }

  /// 手填模板在列名后加了「（能填什么）」的说明；认列前先剥掉末尾这一对括号。
  static String _baseHeaderName(String cell) =>
      cell.trim().replaceFirst(RegExp(r'\s*[（(][^（）()]*[）)]\s*$'), '').trim();

  /// 问题或备注任一带着示例标记就跳过。
  static bool _isExampleRow(List<String> row, Map<String, int> columns) {
    final String question = _cell(row, columns[_question]).trim();
    final String note = _cell(row, columns[_note]).trim();
    return question.startsWith(kImportExampleQuestionPrefix) ||
        note.startsWith(kImportExampleNotePrefix);
  }

  static DateTime _minuteOf(DateTime time) =>
      DateTime(time.year, time.month, time.day, time.hour, time.minute);

  static bool _isBlankRow(List<String> row) =>
      row.every((String cell) => cell.trim().isEmpty);

  static String _cell(List<String> row, int? index) {
    if (index == null || index < 0 || index >= row.length) return '';
    return row[index];
  }

  /// 按名称或 id 找课种；留空按观音灵课，认不出来时返回 null。
  static DivinationPack? _resolvePack(String raw, PackCatalog catalog) {
    final String text = raw.trim();
    if (text.isEmpty) return catalog.packOf(kGuanyinPackId);
    for (final DivinationPack pack in catalog.packs) {
      if (pack.id == text || pack.displayName == text) return pack;
    }
    return null;
  }

  static LessonRecord _parseRow(
    List<String> row,
    Map<String, int> columns,
    PackCatalog catalog,
    DateTime importTime, {
    required bool hasVerification,
  }) {
    final DateTime divinedAt = _parseTimeOrDefault(
      _cell(row, columns[_time]),
      importTime,
    );
    final String rawPack = _cell(row, columns[_pack]).trim();
    final DivinationPack? pack = _resolvePack(rawPack, catalog);
    if (pack == null) {
      final String known = catalog.packs
          .map((DivinationPack value) => value.displayName)
          .join(' / ');
      throw _RowFormatException('课种「$rawPack」无法识别，可填 $known');
    }
    final String rawNumber = _cell(row, columns[_number]).trim();
    if (rawNumber.isEmpty) {
      throw const _RowFormatException('编号没有填写');
    }
    final int? lessonId = int.tryParse(rawNumber);
    if (lessonId == null) {
      throw _RowFormatException('编号「$rawNumber」不是数字');
    }
    if (lessonId < 1 ||
        lessonId > pack.entryCount ||
        catalog.lesson(pack.id, lessonId) == null) {
      throw _RowFormatException(
        '${pack.displayName}的编号 $lessonId 不在 1-${pack.entryCount} 的范围内',
      );
    }
    final VerificationStatus verification = hasVerification
        ? _parseVerification(_cell(row, columns[_verification]))
        : VerificationStatus.pending;
    return LessonRecord(
      packId: pack.id,
      lessonId: lessonId,
      question: _cell(row, columns[_question]).trim(),
      divinedAt: divinedAt,
      verification: verification,
      note: _cell(row, columns[_note]).trim(),
      createdAt: divinedAt,
      updatedAt: divinedAt,
    );
  }

  static DateTime _parseTimeOrDefault(String raw, DateTime fallback) {
    if (raw.trim().isEmpty) return fallback;
    return _parseTime(raw);
  }

  static final RegExp _timePattern = RegExp(
    r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})'
    r'(?:\s*[ T]\s*(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?$',
  );
  static final RegExp _chineseTimePattern = RegExp(
    r'^(\d{4})年(\d{1,2})月(\d{1,2})[日号]'
    r'(?:\s*(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?$',
  );
  static final RegExp _compactTimePattern = RegExp(
    r'^(\d{4})(\d{2})(\d{2})(?:(\d{2})(\d{2})(\d{2})?)?$',
  );

  /// 认 `2026-11-17 14:32`、`2026/11/17`、`2026.11.17`、`2026年11月17日`、
  /// `2026-11-17T14:32:05`、`20261117`、`202611171432`，秒可有可无（会被
  /// 截掉），只写日期时按当天 00:00 处理。全角数字和常见全角分隔符先转半角。
  static DateTime _parseTime(String raw) {
    final String text = _normalizeTimeText(raw);
    if (text.isEmpty) {
      throw const _RowFormatException('时间为空');
    }
    final RegExpMatch? match =
        _timePattern.firstMatch(text) ??
        _chineseTimePattern.firstMatch(text) ??
        _compactTimePattern.firstMatch(text);
    if (match == null) {
      throw _RowFormatException('时间「$text」无法识别，需要 2026-11-17 14:32 这样的写法');
    }
    final int year = int.parse(match.group(1)!);
    final int month = int.parse(match.group(2)!);
    final int day = int.parse(match.group(3)!);
    final int hour = int.tryParse(match.group(4) ?? '') ?? 0;
    final int minute = int.tryParse(match.group(5) ?? '') ?? 0;
    final int second = int.tryParse(match.group(6) ?? '') ?? 0;
    final DateTime time = DateTime(year, month, day, hour, minute);
    if (time.year != year ||
        time.month != month ||
        time.day != day ||
        time.hour != hour ||
        time.minute != minute ||
        second < 0 ||
        second > 59) {
      throw _RowFormatException('时间「$text」不是一个有效的日期时间');
    }
    return time;
  }

  static String _normalizeTimeText(String raw) {
    final String text = raw.trim().replaceAllMapped(
      RegExp(r'[０-９]'),
      (Match match) =>
          String.fromCharCode(match.group(0)!.codeUnitAt(0) - 0xFEE0),
    );
    return text
        .replaceAll('－', '-')
        .replaceAll('／', '/')
        .replaceAll('．', '.')
        .replaceAll('：', ':')
        .replaceAll('　', ' ');
  }

  /// 中文三态和数据库里的 0/1/2 都认；留空按「待验证」。
  static VerificationStatus _parseVerification(String raw) {
    final String text = raw.trim();
    if (text.isEmpty) return VerificationStatus.pending;
    for (final VerificationStatus value in VerificationStatus.values) {
      if (value.label == text) return value;
    }
    final int? code = int.tryParse(text);
    if (code != null) {
      final VerificationStatus? parsed = VerificationStatus.tryFromCode(code);
      if (parsed != null) return parsed;
    }
    throw _RowFormatException('是否应验「$raw」无法识别，可填 应验/待验证/不应验');
  }

  /// 先去重再解析名称，重复行和坏行不会额外创建目录项。
  static Future<ImportSaveResult> save(
    ImportParseResult parsed,
    RecordImportTarget target,
  ) async {
    final Set<String> seen = (await target.queryRecords())
        .map(duplicateKey)
        .toSet();
    final List<ImportEntry> entries = <ImportEntry>[];
    int duplicates = 0;
    for (final ImportEntry entry in parsed.entries) {
      if (seen.add(duplicateKey(entry.record))) {
        entries.add(entry);
      } else {
        duplicates++;
      }
    }
    final Map<String, RecordTag> tags = <String, RecordTag>{};
    final Map<String, RecordEvent> events = <String, RecordEvent>{};
    if (entries.any((ImportEntry entry) => entry.tagNames.isNotEmpty)) {
      for (final RecordTag tag in await target.queryTags()) {
        tags.putIfAbsent(tag.name, () => tag);
      }
    }
    if (entries.any((ImportEntry entry) => entry.eventName.isNotEmpty)) {
      // 归档只是收起入口，历史事件也必须按原名复用，不能悄悄新建一份。
      for (final RecordEvent event in await target.queryEvents()) {
        events.putIfAbsent(event.name, () => event);
      }
    }
    int createdTags = 0;
    int createdEvents = 0;
    final List<LessonRecord> records = <LessonRecord>[];
    for (final ImportEntry entry in entries) {
      final List<RecordTag> resolvedTags = <RecordTag>[];
      for (final String name in entry.tagNames) {
        if (!tags.containsKey(name)) {
          tags[name] = await target.createTag(name);
          createdTags++;
        }
        resolvedTags.add(tags[name]!);
      }
      int? eventId;
      if (entry.eventName.isNotEmpty) {
        if (!events.containsKey(entry.eventName)) {
          events[entry.eventName] = await target.createEvent(entry.eventName);
          createdEvents++;
        }
        eventId = events[entry.eventName]!.id;
      }
      records.add(
        withRecordEvent(entry.record, eventId).withTags(resolvedTags),
      );
    }
    // 导入按时间正序写库，让自增 id 和真实发生顺序一致；列表查询仍按时间倒序展示。
    final List<int> order = List<int>.generate(records.length, (int i) => i)
      ..sort((int a, int b) {
        final int byTime = records[a].divinedAt.compareTo(records[b].divinedAt);
        return byTime != 0 ? byTime : a.compareTo(b);
      });
    final List<LessonRecord> ordered = <LessonRecord>[
      for (final int index in order) records[index],
    ];
    if (ordered.isNotEmpty) await target.insertAll(ordered);
    return ImportSaveResult(
      imported: ordered.length,
      duplicates: duplicates,
      createdTags: createdTags,
      createdEvents: createdEvents,
    );
  }

  /// 判断两条记录算不算「同一条」：时间只比到分钟（导出会丢掉秒），
  /// 再加上课种、编号、所问事项和备注，全部一致才算重复。
  /// 应验、标签与事件不参与：改归类不代表新记录，否则同一条会被再次导入。
  static String duplicateKey(LessonRecord record) {
    final DateTime time = record.divinedAt;
    final int minute = DateTime(
      time.year,
      time.month,
      time.day,
      time.hour,
      time.minute,
    ).millisecondsSinceEpoch;
    return '$minute|${record.packId}|${record.lessonId}|'
        '${record.question.trim()}|${record.note.trim()}';
  }

  /// 把 CSV 文本切成行与单元格，支持引号包裹、双引号转义和单元格内换行。
  /// 带 BOM 的 UTF-8、CRLF / LF 都能处理。
  static List<List<String>> splitCsv(String content) {
    String text = content;
    if (text.isNotEmpty && text.codeUnitAt(0) == 0xFEFF) {
      text = text.substring(1);
    }

    final List<List<String>> rows = <List<String>>[];
    final List<String> row = <String>[];
    final StringBuffer field = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < text.length; i++) {
      final String char = text[i];
      if (inQuotes) {
        if (char == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else if (char == '\r') {
          // 单元格里的换行统一成 \n，兼容 Excel 存出来的 CRLF
          if (!(i + 1 < text.length && text[i + 1] == '\n')) {
            field.write('\n');
          }
        } else {
          field.write(char);
        }
        continue;
      }
      if (char == '"') {
        inQuotes = true;
      } else if (char == ',') {
        row.add(field.toString());
        field.clear();
      } else if (char == '\n') {
        row.add(field.toString());
        field.clear();
        rows.add(List<String>.from(row));
        row.clear();
      } else if (char == '\r') {
        // CRLF 里的 \r 等紧随的 \n 处理；单独出现的 \r 也当换行
        if (i + 1 < text.length && text[i + 1] == '\n') continue;
        row.add(field.toString());
        field.clear();
        rows.add(List<String>.from(row));
        row.clear();
      } else {
        field.write(char);
      }
    }
    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString());
      rows.add(row);
    }
    return rows;
  }
}

/// 只在这一行解析失败时抛出，捕获后记成一条 [ImportIssue]。
class _RowFormatException implements Exception {
  const _RowFormatException(this.reason);

  final String reason;
}
