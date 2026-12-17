import 'dart:convert';
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

import '../models/coin_pattern.dart';
import '../models/dice_pair.dart';
import '../models/divination_pack.dart';
import '../models/lesson.dart';
import '../models/lesson_record.dart';
import '../models/record_tag.dart';
import '../utils/date_time_format.dart';
import 'pack_catalog.dart';
import 'record_sort.dart';

/// 导出格式。
///
/// CSV 给表格软件打开，纯文本给人看 / 直接粘贴，两者内容一致，只是排版不同。
enum RecordExportFormat {
  csv('csv', 'text/csv', 'CSV 表格'),
  text('txt', 'text/plain', '纯文本');

  const RecordExportFormat(this.extension, this.mimeType, this.label);

  final String extension;
  final String mimeType;
  final String label;
}

/// 仅控制本次导出的附加内容，不改动原记录；默认完整导出。
class RecordExportOptions {
  const RecordExportOptions({
    this.includeEvent = true,
    this.includeTags = true,
    this.includeNote = true,
  });

  final bool includeEvent;
  final bool includeTags;
  final bool includeNote;

  RecordExportOptions copyWith({
    bool? includeEvent,
    bool? includeTags,
    bool? includeNote,
  }) {
    return RecordExportOptions(
      includeEvent: includeEvent ?? this.includeEvent,
      includeTags: includeTags ?? this.includeTags,
      includeNote: includeNote ?? this.includeNote,
    );
  }
}

/// 手填模板示例行的标记；导入时遇到这两种开头的行就跳过。
const String kImportExampleQuestionPrefix = '【示例】';
const String kImportExampleNotePrefix = '示例行';

/// 把灵课记录导出成 CSV、文本、文件或剪贴板内容。
///
/// 组装文本的几个方法都是纯函数，不碰插件，方便单测；
/// 只有 [share] 和 [shareImportTemplate] 会调用系统的分享面板。
class RecordExporter {
  RecordExporter._();

  static const List<String> _csvCoreHeader = <String>[
    '时间',
    '课种',
    '编号',
    '课名',
    '所问事项',
    '是否应验',
  ];

  /// 完整 CSV 表头，顺序与 [buildCsv] 里的每一行一一对应。
  static const List<String> csvHeader = <String>[
    ..._csvCoreHeader,
    '备注',
    '标签',
    '事件',
  ];

  static String _lessonTitle(PackCatalog catalog, LessonRecord record) =>
      recordLessonTitle(catalog, record);

  static String _patternText(PackCatalog catalog, LessonRecord record) {
    final DivinationPack pack = catalog.packOf(record.packId);
    final Lesson? lesson = catalog.lesson(record.packId, record.lessonId);
    if (lesson == null || !lesson.hasPattern) return '';
    if (pack.usesPattern) {
      try {
        return formatPatternText(lesson.pattern);
      } catch (_) {
        return lesson.pattern;
      }
    }
    if (pack.usesDice) {
      final String direction = diceDirectionLabel(lesson.pattern);
      final String mantra = diceMantraLabel(lesson.pattern);
      if (direction.isEmpty) return lesson.pattern;
      return mantra.isEmpty ? direction : '$direction · $mantra';
    }
    return lesson.pattern;
  }

  /// 生成 CSV 文本（不含 BOM，BOM 只在写文件时加）。
  ///
  /// [order] 默认时间正序；导出时再排一次，不依赖调用方传进来的顺序。
  static String buildCsv(
    List<LessonRecord> records, {
    required PackCatalog catalog,
    Map<int, String> eventNames = const <int, String>{},
    RecordExportOrder order = RecordExportOrder.ascending,
    RecordExportOptions options = const RecordExportOptions(),
  }) {
    final List<LessonRecord> sorted = sortRecordsForExport(records, order);
    final StringBuffer buffer = StringBuffer();
    buffer.writeln(
      <String>[
        ..._csvCoreHeader,
        if (options.includeNote) '备注',
        if (options.includeTags) '标签',
        if (options.includeEvent) '事件',
      ].map(_csvCell).join(','),
    );
    for (final LessonRecord record in sorted) {
      final DivinationPack pack = catalog.packOf(record.packId);
      buffer.writeln(
        <String>[
          formatRecordTime(record.divinedAt),
          pack.displayName,
          record.lessonId.toString(),
          _lessonTitle(catalog, record),
          record.question,
          record.verification.label,
          if (options.includeNote) record.note,
          if (options.includeTags)
            record.tags.map((RecordTag tag) => tag.name).join('、'),
          if (options.includeEvent) eventNames[record.eventId] ?? '',
        ].map(_csvCell).join(','),
      );
    }
    return buffer.toString();
  }

  /// 生成给人读的纯文本。
  ///
  /// [order] 默认时间正序，和 CSV 导出一致。
  static String buildText(
    List<LessonRecord> records, {
    required PackCatalog catalog,
    DateTime? now,
    Map<int, String> eventNames = const <int, String>{},
    RecordExportOrder order = RecordExportOrder.ascending,
    RecordExportOptions options = const RecordExportOptions(),
  }) {
    final List<LessonRecord> sorted = sortRecordsForExport(records, order);
    final DateTime exportedAt = now ?? DateTime.now();
    final StringBuffer buffer = StringBuffer()
      ..writeln('灵课记录导出（共 ${sorted.length} 条）')
      ..writeln('导出时间：${formatRecordTime(exportedAt)}')
      ..writeln();
    for (int i = 0; i < sorted.length; i++) {
      final LessonRecord record = sorted[i];
      final DivinationPack pack = catalog.packOf(record.packId);
      final Lesson? lesson = catalog.lesson(record.packId, record.lessonId);
      final String question = record.question.trim();
      buffer
        ..writeln('${i + 1}. ${formatRecordTime(record.divinedAt)}')
        ..writeln('所问事项：${question.isEmpty ? '（未填写所问事项）' : question}')
        ..writeln('课种：${pack.displayName}')
        ..writeln('课目：${_lessonTitle(catalog, record)}');
      if (lesson != null) {
        buffer.writeln('等第：${lesson.grade}');
        final String pattern = _patternText(catalog, record);
        if (pattern.isNotEmpty) buffer.writeln('卦象：$pattern');
      }
      buffer.writeln('是否应验：${record.verification.label}');
      if (options.includeNote && record.note.trim().isNotEmpty) {
        buffer.writeln('备注：${record.note.trim()}');
      }
      if (options.includeTags && record.tags.isNotEmpty) {
        buffer.writeln(
          '标签：${record.tags.map((RecordTag tag) => tag.name).join('、')}',
        );
      }
      final String eventName = eventNames[record.eventId] ?? '';
      if (options.includeEvent && eventName.isNotEmpty) {
        buffer.writeln('事件：$eventName');
      }
      if (i != sorted.length - 1) {
        buffer.writeln();
      }
    }
    return buffer.toString();
  }

  /// 按格式取内容，复制到剪贴板时也用它。
  static String contentFor(
    List<LessonRecord> records,
    RecordExportFormat format, {
    required PackCatalog catalog,
    Map<int, String> eventNames = const <int, String>{},
    RecordExportOrder order = RecordExportOrder.ascending,
    RecordExportOptions options = const RecordExportOptions(),
  }) {
    switch (format) {
      case RecordExportFormat.csv:
        return buildCsv(
          records,
          catalog: catalog,
          eventNames: eventNames,
          order: order,
          options: options,
        );
      case RecordExportFormat.text:
        return buildText(
          records,
          catalog: catalog,
          eventNames: eventNames,
          order: order,
          options: options,
        );
    }
  }

  /// 例如 灵课记录_20261117_1432.csv。
  static String fileName(RecordExportFormat format, {DateTime? now}) {
    final DateTime time = now ?? DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final String stamp =
        '${time.year}${two(time.month)}${two(time.day)}'
        '_${two(time.hour)}${two(time.minute)}';
    return '灵课记录_$stamp.${format.extension}';
  }

  /// 手填模板的纯列名；真正写进文件的是加了括号说明的 [importTemplateLabels]。
  static const List<String> importTemplateHeader = <String>[
    '时间',
    '课种',
    '编号',
    '课名',
    '所问事项',
    '是否应验',
    '备注',
    '标签',
    '事件',
  ];

  /// 模板第一行的实际表头：在列名后标出这一列能填什么，导入时会剥掉括号再认列。
  static const List<String> importTemplateLabels = <String>[
    '时间（可空，如 2026-11-17 14:32）',
    '课种（观音灵课/文殊卦/关帝灵签，空则观音灵课）',
    '编号（按课种：观音灵课 1-32、文殊卦 1-36、关帝灵签 1-100）',
    '课名（可空，仅作说明，导入时按编号重新匹配）',
    '所问事项',
    '是否应验（应验/待验证/不应验）',
    '备注',
    '标签（多个用、分隔）',
    '事件（只能填一个）',
  ];

  /// 表头下固定两行示例；导入时按「【示例】」/「示例行」跳过。
  static const List<List<String>> _importTemplateRows = <List<String>>[
    <String>[
      '2026-11-17 14:32',
      '观音灵课',
      '11',
      '',
      '$kImportExampleQuestionPrefix填写你要问的事项',
      '待验证',
      '$kImportExampleNotePrefix：所有列都填了，导入时跳过',
      '工作、求职',
      '换工作',
    ],
    <String>[
      '2026-11-18 09:05',
      '关帝灵签',
      '1',
      '',
      '$kImportExampleQuestionPrefix只填必填列也能导入',
      '应验',
      '$kImportExampleNotePrefix：时间和标签都可以空着，导入时跳过',
      '',
      '',
    ],
  ];

  /// 生成手填模板（不含 BOM，BOM 只在写文件时加）。
  static String buildImportTemplate() {
    final StringBuffer buffer = StringBuffer();
    buffer.writeln(importTemplateLabels.map(_csvCell).join(','));
    for (final List<String> row in _importTemplateRows) {
      buffer.writeln(row.map(_csvCell).join(','));
    }
    return buffer.toString();
  }

  /// 生成模板并唤起系统分享面板，用户可存到文件后自己填写。
  static Future<void> shareImportTemplate() async {
    const String name = '灵课记录导入模板.csv';
    // 和导出的 CSV 一样带上 BOM，Excel / WPS 才认得出 UTF-8 中文
    final String payload = '\uFEFF${buildImportTemplate()}';
    final XFile file = XFile.fromData(
      Uint8List.fromList(utf8.encode(payload)),
      mimeType: 'text/csv',
      name: name,
    );
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[file],
        fileNameOverrides: <String>[name],
        subject: '灵课记录导入模板',
      ),
    );
  }

  /// 生成文件并唤起系统分享面板（存到文件、发给自己、传电脑等）。
  static Future<void> share({
    required List<LessonRecord> records,
    required RecordExportFormat format,
    required PackCatalog catalog,
    Map<int, String> eventNames = const <int, String>{},
    RecordExportOrder order = RecordExportOrder.ascending,
    RecordExportOptions options = const RecordExportOptions(),
  }) async {
    final String name = fileName(format);
    final String content = contentFor(
      records,
      format,
      catalog: catalog,
      eventNames: eventNames,
      order: order,
      options: options,
    );
    // Excel / WPS 靠 BOM 才会把 UTF-8 的中文认对，否则会是一屏乱码
    final String payload = format == RecordExportFormat.csv
        ? '\uFEFF$content'
        : content;
    final XFile file = XFile.fromData(
      Uint8List.fromList(utf8.encode(payload)),
      mimeType: format.mimeType,
      name: name,
    );
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[file],
        fileNameOverrides: <String>[name],
        subject: '灵课记录',
      ),
    );
  }

  /// CSV 单元格：含逗号、引号或换行时加引号，内部的引号翻倍。
  static String _csvCell(String value) {
    final bool needsQuote =
        value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r');
    if (!needsQuote) return value;
    return '"${value.replaceAll('"', '""')}"';
  }
}
