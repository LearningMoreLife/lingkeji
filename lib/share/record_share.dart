import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../data/pack_catalog.dart';
import '../models/coin_pattern.dart';
import '../models/dice_pair.dart';
import '../models/divination_pack.dart';
import '../models/lesson.dart';
import '../models/lesson_record.dart';
import '../models/pack_labels.dart';
import '../models/record_tag.dart';
import '../models/verification_status.dart';
import '../utils/date_time_format.dart';
import 'image_saver.dart';
import 'share_image_style.dart';

/// 多选汇总图的排列顺序；只影响分享图里的顺序，不改变列表本身。
enum RecordShareOrder {
  ascending('时间正序'),
  descending('时间倒序');

  const RecordShareOrder(this.label);

  final String label;
}

/// 灵课记录的分享：拼一段纯文本，或者画成记录卡片 / 多选汇总长图。
///
/// 组装文本和画图都是纯函数，不碰分享插件，方便单测；
/// 只有 shareText / shareImage / shareListImage 会唤起系统分享面板，
/// saveImage / saveListImage 只写相册。
class RecordShare {
  RecordShare._();

  static String _eventLabel(String eventName) =>
      eventName.trim() == '无事件' ? '' : eventName.trim();

  /// 课目标题：和列表、详情一致，如「第十一课 · 百逢卦」「下东 · 卦名」。
  static String lessonTitleText(
    DivinationPack pack,
    Lesson? lesson,
    int lessonId,
  ) {
    if (lesson == null) return '第$lessonId${pack.unit}';
    return lessonDisplayTitle(pack, lesson);
  }

  /// 卦象的一行文字：观音五钱显示五行图案，文殊双骰显示方位与音节。
  static String? lessonPatternText(DivinationPack pack, Lesson? lesson) {
    if (lesson == null || !lesson.hasPattern) return null;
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

  /// 分享的纯文本：只列真正有内容的字段，空备注不出现。
  /// [includeVerse] 为真且课文存在时，按原书顺序带上全部分区（偈语、签诗、卦辞等）。
  static String buildText(
    LessonRecord record, {
    required DivinationPack pack,
    Lesson? lesson,
    String eventName = '',
    bool includeTags = true,
    bool includeNote = true,
    bool includeVerse = true,
  }) {
    final String event = _eventLabel(eventName);
    final String question = record.question.trim();
    final StringBuffer buffer = StringBuffer()
      ..writeln(
        '灵课记录 · ${formatRecordTime(record.divinedAt)} '
        '${formatRecordWeekday(record.divinedAt)}',
      )
      ..writeln()
      ..writeln('所问事项：${question.isEmpty ? '（未填写所问事项）' : question}')
      ..writeln('课种：${pack.displayName}')
      ..writeln('课目：${lessonTitleText(pack, lesson, record.lessonId)}');
    if (lesson != null) {
      buffer.writeln('等第：${lesson.grade}');
      final String? pattern = lessonPatternText(pack, lesson);
      if (pattern != null) buffer.writeln('卦象：$pattern');
      if (includeVerse && lesson.sections.isNotEmpty) {
        for (final LessonSection section in lesson.sections) {
          buffer
            ..writeln()
            ..writeln('${section.title}：');
          for (final String line in section.lines) {
            buffer.writeln(line);
          }
        }
        buffer.writeln();
      }
    }
    buffer.writeln('应验：${record.verification.label}');
    if (event.isNotEmpty) {
      buffer.writeln('事件：$event');
    }
    if (includeTags && record.tags.isNotEmpty) {
      buffer.writeln('标签：${record.tags.map((RecordTag tag) => tag.name).join('、')}');
    }
    final String note = record.note.trim();
    if (includeNote && note.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('备注：$note');
    }
    buffer
      ..writeln()
      ..write('—— 来自灵课记');
    return buffer.toString();
  }

  /// 例如 灵课记录_20261117_1432.png。
  /// 存相册时扩展名交给插件按图片格式判断，[extension] 传空字符串只要名字。
  static String fileName(LessonRecord record, {String extension = 'png'}) {
    final DateTime time = record.divinedAt;
    String two(int value) => value.toString().padLeft(2, '0');
    final String base = '灵课记录_${time.year}${two(time.month)}${two(time.day)}'
        '_${two(time.hour)}${two(time.minute)}';
    return extension.isEmpty ? base : '$base.$extension';
  }

  /// 多选汇总图的文件名，例如 灵课记录_5条_20261213_2104.png。
  static String listFileName(
    List<LessonRecord> records, {
    String extension = 'png',
    DateTime? now,
  }) {
    final DateTime time = now ?? DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final String base = '灵课记录_${records.length}条'
        '_${time.year}${two(time.month)}${two(time.day)}'
        '_${two(time.hour)}${two(time.minute)}';
    return extension.isEmpty ? base : '$base.$extension';
  }

  static Future<void> shareText(
    LessonRecord record, {
    required DivinationPack pack,
    Lesson? lesson,
    String eventName = '',
    bool includeTags = true,
    bool includeNote = true,
    bool includeVerse = true,
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        text: buildText(
          record,
          pack: pack,
          lesson: lesson,
          eventName: eventName,
          includeTags: includeTags,
          includeNote: includeNote,
          includeVerse: includeVerse,
        ),
        subject: '灵课记录',
      ),
    );
  }

  static Future<void> shareImage(
    LessonRecord record, {
    required DivinationPack pack,
    Lesson? lesson,
    String eventName = '',
    bool includeTags = true,
    bool includeNote = true,
    bool includeVerse = true,
  }) async {
    final Uint8List bytes = await buildImage(
      record,
      pack: pack,
      lesson: lesson,
      eventName: eventName,
      includeTags: includeTags,
      includeNote: includeNote,
      includeVerse: includeVerse,
    );
    final String name = fileName(record);
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[
          XFile.fromData(bytes, mimeType: 'image/png', name: name),
        ],
        fileNameOverrides: <String>[name],
        subject: '灵课记录',
      ),
    );
  }

  /// 只存进本机相册，不弹系统分享面板。
  static Future<void> saveImage(
    LessonRecord record, {
    required DivinationPack pack,
    Lesson? lesson,
    String eventName = '',
    bool includeTags = true,
    bool includeNote = true,
    bool includeVerse = true,
  }) async {
    final Uint8List bytes = await buildImage(
      record,
      pack: pack,
      lesson: lesson,
      eventName: eventName,
      includeTags: includeTags,
      includeNote: includeNote,
      includeVerse: includeVerse,
    );
    await ImageSaver.save(bytes, name: fileName(record, extension: ''));
  }

  /// 多选：一张按顺序排下来的汇总长图，交给系统分享面板。
  static Future<void> shareListImage(
    List<LessonRecord> records, {
    required PackCatalog catalog,
    Map<int, String> eventNames = const <int, String>{},
    RecordShareOrder order = RecordShareOrder.ascending,
    bool includeTags = true,
    bool includeEvent = true,
    DateTime? now,
  }) async {
    final Uint8List bytes = await buildListImage(
      records,
      catalog: catalog,
      eventNames: eventNames,
      order: order,
      includeTags: includeTags,
      includeEvent: includeEvent,
      now: now,
    );
    final String name = listFileName(records, now: now);
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[
          XFile.fromData(bytes, mimeType: 'image/png', name: name),
        ],
        fileNameOverrides: <String>[name],
        subject: '灵课记录',
      ),
    );
  }

  /// 多选：只把汇总长图存进相册。
  static Future<void> saveListImage(
    List<LessonRecord> records, {
    required PackCatalog catalog,
    Map<int, String> eventNames = const <int, String>{},
    RecordShareOrder order = RecordShareOrder.ascending,
    bool includeTags = true,
    bool includeEvent = true,
    DateTime? now,
  }) async {
    final Uint8List bytes = await buildListImage(
      records,
      catalog: catalog,
      eventNames: eventNames,
      order: order,
      includeTags: includeTags,
      includeEvent: includeEvent,
      now: now,
    );
    await ImageSaver.save(
      bytes,
      name: listFileName(records, extension: '', now: now),
    );
  }

  // ---------- 图片 ----------
  //
  // 分享图固定用浅色，不跟随 App 的亮 / 暗主题。

  static const double _imageWidth = 1080;
  static const double _maxImageHeight = ShareImageStyle.maxHeight;

  static const double _pad = ShareImageStyle.pad;
  static const double _cardPad = 44;
  static const double _cardGap = 30;
  static const double _contentWidth = _imageWidth - _pad * 2;
  static const double _inner = _contentWidth - _cardPad * 2;

  static const Color _page = ShareImageStyle.page;
  static const Color _ink = ShareImageStyle.ink;
  static const Color _muted = ShareImageStyle.muted;
  static const Color _accent = ShareImageStyle.accent;
  static const Color _line = ShareImageStyle.line;
  static const Color _chip = ShareImageStyle.chip;
  static const Color _body = ShareImageStyle.body;

  static const double _brandSize = 38;
  static const double _metaSize = 33;
  static const double _labelSize = 34;
  static const double _sectionSize = 40;
  static const double _questionSize = 50;
  static const double _nameSize = 52;
  static const double _statusSize = 36;
  static const double _valueSize = 40;
  static const double _statValueSize = 44;
  static const double _noteSize = 42;
  static const double _footerSize = 33;
  static const double _sealSize = 195;
  static const double _sealFontSize = 84;

  // 经文卡：按原书顺序放下该课的全部分区（偈语、签诗、卦辞等）。
  static const double _verseTitleGap = 10;
  static const double _verseHeadGap = 14;
  static const double _verseHeadSize = 36;
  static const double _verseHeadBarWidth = 8;
  static const double _verseHeadBarHeight = 34;
  static const double _verseHeadBarGap = 14;
  static const double _verseLineGap = 4;
  static const double _verseParaGap = 8;
  static const double _versePanelPadV = 26;
  static const double _verseBlockGap = 26;
  static const double _verseChantSize = 50;
  static const double _verseChantSpacing = 8;
  static const double _verseChantHeight = 1.75;
  static const double _verseProseSize = 38;
  static const double _verseProseHeight = 1.85;

  /// 画一张记录卡片，返回 PNG 字节。
  ///
  /// 顺序：时间 → 所问事项 → 求问结果（课目、等第、应验、课种、卦象）→
  /// 经文（偈语、签诗、卦辞等全部原典分区）→ 相关信息（事件、标签）→ 备注。
  /// 全篇太长、超过设备可画高度时，先把经文按行截到放得下，再截所问和备注，
  /// 底部注明「只画到这里」。
  static Future<Uint8List> buildImage(
    LessonRecord record, {
    required DivinationPack pack,
    Lesson? lesson,
    String eventName = '',
    bool includeTags = true,
    bool includeNote = true,
    bool includeVerse = true,
  }) async {
    final bool hasQuestion = record.question.trim().isNotEmpty;
    final String question = hasQuestion ? record.question.trim() : '（未填写所问事项）';
    final String note = includeNote ? record.note.trim() : '';
    final bool hasNote = note.isNotEmpty;
    final String lessonTitle = lessonTitleText(pack, lesson, record.lessonId);
    final String grade = lesson?.grade.trim() ?? '';
    final String? patternText = lessonPatternText(pack, lesson);
    final Color packAccent = Color(pack.accentValue);
    final String event = _eventLabel(eventName);
    final List<RecordTag> tags =
        includeTags ? record.tags : const <RecordTag>[];
    final bool hasInfo = event.isNotEmpty || tags.isNotEmpty;
    final Color statusColor = _statusColor(record.verification);
    final bool hasVerse =
        includeVerse && lesson != null && lesson.sections.isNotEmpty;

    const double questionInset = 32;
    const double statusDot = 20;
    const double sectionGap = 26;
    const double heroGap = 34;
    const double statsGap = 36;
    const double infoRowGap = 22;
    const double headerGap = 44;
    const double footerGap = 30;

    final TextPainter brandPainter = _textPainter(
      '灵课记录',
      fontSize: _brandSize,
      color: _accent,
      weight: FontWeight.w600,
      letterSpacing: 5,
    );
    final TextPainter whenPainter = _textPainter(
      '${formatRecordTime(record.divinedAt)} '
      '${formatRecordWeekday(record.divinedAt)}',
      fontSize: _metaSize,
      color: _muted,
    );
    final TextPainter questionLabelPainter = _textPainter(
      '所问事项',
      fontSize: _labelSize,
      color: _muted,
    );
    TextPainter questionPainter = _textPainter(
      question,
      fontSize: _questionSize,
      weight: FontWeight.w600,
      color: hasQuestion ? _ink : _muted,
      maxWidth: _inner - questionInset,
      maxLines: null,
      height: 1.55,
    );
    final TextPainter resultTitlePainter = _textPainter(
      '求问结果',
      fontSize: _sectionSize,
      weight: FontWeight.w700,
    );
    final TextPainter namePainter = _textPainter(
      lessonTitle,
      fontSize: _nameSize,
      weight: FontWeight.w700,
      maxWidth: _inner - _sealSize - heroGap,
      maxLines: 2,
      height: 1.35,
    );
    final TextPainter gradePainter = _textPainter(
      grade.isEmpty ? ' ' : grade,
      fontSize: 32,
      weight: FontWeight.w600,
      color: packAccent,
    );
    final TextPainter statusPainter = _textPainter(
      record.verification.label,
      fontSize: _statusSize,
      weight: FontWeight.w600,
      color: statusColor,
    );
    final TextPainter sealPainter = _textPainter(
      pack.glyph,
      fontSize: _sealFontSize,
      weight: FontWeight.w700,
      color: Colors.white,
    );
    final TextPainter statPackLabelPainter = _textPainter(
      '课种',
      fontSize: _labelSize - 2,
      color: _muted,
    );
    final TextPainter statPackValuePainter = _fitTextPainter(
      pack.displayName,
      fontSize: _statValueSize,
      maxWidth: _inner / 2 - 40,
    );
    final TextPainter statPatternLabelPainter = _textPainter(
      patternText == null ? '编号' : '卦象',
      fontSize: _labelSize - 2,
      color: _muted,
    );
    final TextPainter statPatternValuePainter = _fitTextPainter(
      patternText ??
          (lesson != null
              ? lessonRefLabel(pack, lesson)
              : '第${record.lessonId}${pack.unit}'),
      fontSize: _statValueSize,
      maxWidth: _inner / 2 - 40,
    );
    final TextPainter infoTitlePainter = _textPainter(
      '相关信息',
      fontSize: _sectionSize,
      weight: FontWeight.w700,
    );
    final TextPainter eventLabelPainter = _textPainter(
      '所属事件',
      fontSize: _labelSize,
      color: _muted,
    );
    final TextPainter eventPainter = _textPainter(
      event,
      fontSize: _valueSize,
      weight: FontWeight.w500,
      maxWidth: _inner * 0.62,
      maxLines: 2,
      height: 1.5,
    );
    final TextPainter tagsLabelPainter = _textPainter(
      '标签',
      fontSize: _labelSize,
      color: _muted,
    );
    final TextPainter noteTitlePainter = _textPainter(
      '备注',
      fontSize: _sectionSize,
      weight: FontWeight.w700,
    );
    TextPainter notePainter = _textPainter(
      note,
      fontSize: _noteSize,
      color: _body,
      maxWidth: _inner,
      maxLines: null,
      height: 1.65,
    );
    final TextPainter footerPainter = _textPainter(
      '来自灵课记',
      fontSize: _footerSize,
      color: _muted,
    );
    final TextPainter noticePainter = _textPainter(
      '内容较长，图片只画到这里；完整内容请用「分享为纯文本」发送',
      fontSize: _footerSize,
      color: _muted,
      maxWidth: _contentWidth,
      maxLines: 2,
      height: 1.4,
    );
    final TextPainter verseTitlePainter = _textPainter(
      '经文',
      fontSize: _sectionSize,
      weight: FontWeight.w700,
    );
    _VerseCardLayout verseLayout = hasVerse
        ? _layoutVerseCard(lesson, packAccent)
        : const _VerseCardLayout(<_VerseBlockLayout>[], 0, false);
    final double verseCardFixed =
        _cardPad * 2 + verseTitlePainter.height + _verseTitleGap;
    double verseCardHeight =
        hasVerse ? verseCardFixed + verseLayout.contentHeight : 0;

    final _TagLayout tagLayout = tags.isEmpty
        ? const _TagLayout(<List<_TagChip>>[], 0)
        : _layoutTagChips(tags, _inner);

    final double headerHeight =
        math.max(brandPainter.height, whenPainter.height);
    final double metaHeight = grade.isEmpty
        ? statusPainter.height
        : math.max(54, statusPainter.height);
    final double nameGroupHeight =
        namePainter.height + 16 + metaHeight;
    final double heroHeight = math.max(_sealSize, nameGroupHeight);
    final double statsHeight =
        statPackLabelPainter.height +
        8 +
        math.max(statPackValuePainter.height, statPatternValuePainter.height);

    final double questionCardFixed =
        _cardPad * 2 + questionLabelPainter.height + 8;

    final double resultCardHeight = _cardPad * 2 +
        resultTitlePainter.height +
        sectionGap +
        heroHeight +
        statsGap +
        1.5 +
        statsGap +
        statsHeight;

    final List<double> infoRowHeights = <double>[];
    if (event.isNotEmpty) {
      infoRowHeights.add(math.max(eventLabelPainter.height, eventPainter.height));
    }
    if (tags.isNotEmpty) {
      infoRowHeights.add(math.max(tagsLabelPainter.height, tagLayout.height));
    }
    final double infoRowsHeight = infoRowHeights.fold<double>(
          0,
          (double sum, double value) => sum + value,
        ) +
        math.max(0, infoRowHeights.length - 1) * infoRowGap;
    final double infoCardHeight = hasInfo
        ? _cardPad * 2 +
            infoTitlePainter.height +
            sectionGap +
            infoRowsHeight
        : 0;
    final double noteCardFixed =
        _cardPad * 2 + noteTitlePainter.height + 14;

    final double fixedHeight = 56 +
        headerHeight +
        headerGap +
        questionCardFixed +
        _cardGap +
        resultCardHeight +
        (hasVerse ? _cardGap + verseCardHeight : 0) +
        (hasInfo ? _cardGap + infoCardHeight : 0) +
        (hasNote ? _cardGap + noteCardFixed : 0) +
        _cardGap +
        1.5 +
        28 +
        footerPainter.height +
        56;

    double height = fixedHeight +
        questionPainter.height +
        (hasNote ? notePainter.height : 0);

    const double noticeGap = 24;
    bool truncated = false;
    if (height > _maxImageHeight) {
      const double noticeReserve = noticeGap + 8;
      final double noticeHeight = noticeReserve + noticePainter.height;
      // 先把经文内容抽出来单独分配：卡片留白和「经文」标题算固定部分。
      final double baseFixed =
          fixedHeight - (hasVerse ? verseLayout.contentHeight : 0);
      final double available = math.max(
        0,
        _maxImageHeight - baseFixed - noticeHeight,
      );
      final double questionLine = questionPainter.preferredLineHeight;
      final double noteLine = hasNote ? notePainter.preferredLineHeight : 0;
      final double questionMin =
          math.min(questionPainter.height, questionLine);
      final double noteMin = hasNote ? math.min(notePainter.height, noteLine) : 0;

      // 1. 经文尽量全画，只给所问和备注各留一行保底。
      bool verseCut = false;
      if (hasVerse) {
        final double verseBudget =
            math.max(0, available - questionMin - noteMin);
        if (verseLayout.contentHeight > verseBudget + 0.01) {
          final _VerseCardLayout cut = _layoutVerseCard(
            lesson,
            packAccent,
            maxContentHeight: verseBudget,
          );
          _disposeVerseLayout(verseLayout);
          verseLayout = cut;
          verseCardHeight = verseCardFixed + cut.contentHeight;
          verseCut = cut.truncated;
        }
      }

      // 2. 剩下的高度按 6:4 分给所问事项和备注（各自不超过全文）。
      final double remaining =
          math.max(0, available - verseLayout.contentHeight);
      final double extra = math.max(0, remaining - questionMin - noteMin);
      final double questionBudget =
          hasNote ? questionMin + extra * 0.6 : remaining;
      final double noteBudget = hasNote ? noteMin + extra * 0.4 : 0;
      final int? questionLines =
          questionPainter.height <= questionBudget + 0.01
              ? null
              : _linesThatFit(questionPainter, questionBudget);
      final int? noteLines = !hasNote || notePainter.height <= noteBudget + 0.01
          ? null
          : _linesThatFit(notePainter, noteBudget);

      if (questionLines != null) {
        final TextPainter capped = _textPainter(
          question,
          fontSize: _questionSize,
          weight: FontWeight.w600,
          color: hasQuestion ? _ink : _muted,
          maxWidth: _inner - questionInset,
          maxLines: questionLines,
          height: 1.55,
        );
        questionPainter.dispose();
        questionPainter = capped;
      }
      if (noteLines != null) {
        final TextPainter capped = _textPainter(
          note,
          fontSize: _noteSize,
          color: _body,
          maxWidth: _inner,
          maxLines: noteLines,
          height: 1.65,
        );
        notePainter.dispose();
        notePainter = capped;
      }
      truncated = verseCut || questionLines != null || noteLines != null;
      height = baseFixed +
          verseLayout.contentHeight +
          questionPainter.height +
          (hasNote ? notePainter.height : 0) +
          (truncated ? noticeHeight : 0);
    }

    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, _imageWidth, height),
    );

    canvas.drawRect(
      Rect.fromLTWH(0, 0, _imageWidth, height),
      Paint()..color = _page,
    );

    double y = 56;
    brandPainter.paint(canvas, Offset(_pad, y));
    whenPainter.paint(
      canvas,
      Offset(
        _imageWidth - _pad - whenPainter.width,
        y + (brandPainter.height - whenPainter.height) / 2,
      ),
    );
    y += headerHeight + headerGap;

    // 所问事项卡：左侧一道细竖线。
    final Rect questionCard = Rect.fromLTWH(
      _pad,
      y,
      _contentWidth,
      questionCardFixed + questionPainter.height,
    );
    _paintCard(canvas, questionCard);
    const double questionLeft = _pad + _cardPad;
    questionLabelPainter.paint(canvas, Offset(questionLeft, y + _cardPad));
    final double questionTop =
        y + _cardPad + questionLabelPainter.height + 8;
    if (questionPainter.height > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            questionLeft,
            questionTop + 4,
            8,
            math.max(8, questionPainter.height - 8),
          ),
          const Radius.circular(4),
        ),
        Paint()..color = packAccent.withValues(alpha: 0.5),
      );
    }
    questionPainter.paint(
      canvas,
      Offset(questionLeft + questionInset, questionTop),
    );
    y += questionCard.height + _cardGap;

    // 结果卡：课种印章、课目、等第、应验、课种与卦象。
    final Rect resultCard =
        Rect.fromLTWH(_pad, y, _contentWidth, resultCardHeight);
    _paintCard(canvas, resultCard);
    resultTitlePainter.paint(canvas, Offset(questionLeft, y + _cardPad));
    final double heroTop =
        y + _cardPad + resultTitlePainter.height + sectionGap;
    final double sealTop = heroTop + (heroHeight - _sealSize) / 2;
    final RRect sealRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(questionLeft, sealTop, _sealSize, _sealSize),
      const Radius.circular(48),
    );
    canvas.drawRRect(sealRect, Paint()..color = packAccent);
    sealPainter.paint(
      canvas,
      Offset(
        questionLeft + (_sealSize - sealPainter.width) / 2,
        sealTop + (_sealSize - sealPainter.height) / 2,
      ),
    );

    const double nameLeft = questionLeft + _sealSize + heroGap;
    final double nameTop = heroTop + (heroHeight - nameGroupHeight) / 2;
    namePainter.paint(canvas, Offset(nameLeft, nameTop));
    final double metaTop = nameTop + namePainter.height + 16;
    double metaX = nameLeft;
    if (grade.isNotEmpty) {
      final double chipWidth = gradePainter.width + 40;
      final double chipHeight = math.max(54, gradePainter.height + 16);
      final RRect gradeChip = RRect.fromRectAndRadius(
        Rect.fromLTWH(metaX, metaTop, chipWidth, chipHeight),
        Radius.circular(chipHeight / 2),
      );
      canvas.drawRRect(
        gradeChip,
        Paint()..color = packAccent.withValues(alpha: 0.12),
      );
      gradePainter.paint(
        canvas,
        Offset(
          metaX + 20,
          metaTop + (chipHeight - gradePainter.height) / 2,
        ),
      );
      metaX += chipWidth + 28;
    }
    final double statusDotY = metaTop + metaHeight / 2;
    canvas.drawCircle(
      Offset(metaX + statusDot / 2, statusDotY),
      statusDot / 2,
      Paint()..color = statusColor,
    );
    statusPainter.paint(
      canvas,
      Offset(
        metaX + statusDot + 12,
        metaTop + (metaHeight - statusPainter.height) / 2,
      ),
    );

    final double dividerY = heroTop + heroHeight + statsGap;
    canvas.drawLine(
      Offset(questionLeft, dividerY),
      Offset(_pad + _contentWidth - _cardPad, dividerY),
      Paint()
        ..color = _line
        ..strokeWidth = 1.5,
    );
    final double statsTop = dividerY + statsGap;
    final double valueTop = statsTop + statPackLabelPainter.height + 8;
    const double leftX = _pad + _cardPad;
    const double rightX = _pad + _cardPad + _inner * 0.54;
    statPackLabelPainter.paint(canvas, Offset(leftX, statsTop));
    statPackValuePainter.paint(canvas, Offset(leftX, valueTop));
    statPatternLabelPainter.paint(canvas, Offset(rightX, statsTop));
    statPatternValuePainter.paint(canvas, Offset(rightX, valueTop));
    const double dividerX = _pad + _cardPad + _inner / 2;
    canvas.drawLine(
      Offset(dividerX, statsTop),
      Offset(dividerX, statsTop + statsHeight),
      Paint()
        ..color = _line
        ..strokeWidth = 1.5,
    );

    y += resultCardHeight + _cardGap;

    // 经文卡：全部分区按原书顺序排下来，韵文居中以衬线大字呈现。
    if (hasVerse) {
      final Rect verseCard =
          Rect.fromLTWH(_pad, y, _contentWidth, verseCardHeight);
      _paintCard(canvas, verseCard);
      verseTitlePainter.paint(canvas, Offset(questionLeft, y + _cardPad));
      double blockY = y + _cardPad + verseTitlePainter.height + _verseTitleGap;
      for (int i = 0; i < verseLayout.blocks.length; i++) {
        final _VerseBlockLayout block = verseLayout.blocks[i];
        if (i > 0) blockY += _verseBlockGap;
        final double headHeight =
            math.max(block.titlePainter.height, _verseHeadBarHeight);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              questionLeft,
              blockY + (headHeight - _verseHeadBarHeight) / 2,
              _verseHeadBarWidth,
              _verseHeadBarHeight,
            ),
            const Radius.circular(4),
          ),
          Paint()..color = packAccent,
        );
        block.titlePainter.paint(
          canvas,
          Offset(
            questionLeft + _verseHeadBarWidth + _verseHeadBarGap,
            blockY + (headHeight - block.titlePainter.height) / 2,
          ),
        );
        double lineY = blockY + headHeight + _verseHeadGap;
        if (block.chant) {
          final double bodyHeight =
              block.height - headHeight - _verseHeadGap;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(questionLeft, lineY, _inner, bodyHeight),
              const Radius.circular(28),
            ),
            Paint()..color = packAccent.withValues(alpha: 0.07),
          );
          lineY += _versePanelPadV;
          for (int li = 0; li < block.linePainters.length; li++) {
            final TextPainter painter = block.linePainters[li];
            if (li > 0) lineY += block.lineGap;
            painter.paint(
              canvas,
              Offset(questionLeft + (_inner - painter.width) / 2, lineY),
            );
            lineY += painter.height;
          }
        } else {
          for (int li = 0; li < block.linePainters.length; li++) {
            final TextPainter painter = block.linePainters[li];
            if (li > 0) lineY += block.lineGap;
            painter.paint(canvas, Offset(questionLeft, lineY));
            lineY += painter.height;
          }
        }
        blockY += block.height;
      }
      y += verseCardHeight + _cardGap;
    }

    // 相关信息：所属事件 / 标签。
    if (hasInfo) {
      final Rect infoCard =
          Rect.fromLTWH(_pad, y, _contentWidth, infoCardHeight);
      _paintCard(canvas, infoCard);
      infoTitlePainter.paint(canvas, Offset(questionLeft, y + _cardPad));
      double infoY = y + _cardPad + infoTitlePainter.height + sectionGap;
      const double infoRight = _pad + _contentWidth - _cardPad;
      int row = 0;
      if (event.isNotEmpty) {
        eventLabelPainter.paint(canvas, Offset(questionLeft, infoY));
        eventPainter.paint(
          canvas,
          Offset(infoRight - eventPainter.width, infoY),
        );
        infoY += infoRowHeights[row++];
        if (row < infoRowHeights.length) infoY += infoRowGap;
      }
      if (tags.isNotEmpty) {
        tagsLabelPainter.paint(canvas, Offset(questionLeft, infoY));
        _paintTagChips(canvas, tagLayout, infoRight, infoY);
      }
      y += infoCardHeight + _cardGap;
    }

    // 备注卡。
    if (hasNote) {
      final Rect noteCard = Rect.fromLTWH(
        _pad,
        y,
        _contentWidth,
        noteCardFixed + notePainter.height,
      );
      _paintCard(canvas, noteCard);
      noteTitlePainter.paint(canvas, Offset(questionLeft, y + _cardPad));
      notePainter.paint(
        canvas,
        Offset(questionLeft, y + _cardPad + noteTitlePainter.height + 14),
      );
      y += noteCard.height + _cardGap;
    }

    if (truncated) {
      y += noticeGap;
      noticePainter.paint(canvas, Offset(_pad, y));
      y += noticePainter.height;
    }

    y += footerGap;
    canvas.drawLine(
      Offset(_pad, y),
      Offset(_imageWidth - _pad, y),
      Paint()
        ..color = _line
        ..strokeWidth = 1.5,
    );
    y += 28;
    footerPainter.paint(canvas, Offset(_pad, y));

    return _toPng(
      recorder,
      height,
      <TextPainter>[
        brandPainter,
        whenPainter,
        questionLabelPainter,
        questionPainter,
        resultTitlePainter,
        namePainter,
        gradePainter,
        statusPainter,
        sealPainter,
        statPackLabelPainter,
        statPackValuePainter,
        statPatternLabelPainter,
        statPatternValuePainter,
        infoTitlePainter,
        eventLabelPainter,
        eventPainter,
        tagsLabelPainter,
        noteTitlePainter,
        notePainter,
        verseTitlePainter,
        for (final _VerseBlockLayout block in verseLayout.blocks) ...<TextPainter>[
          block.titlePainter,
          ...block.linePainters,
        ],
        footerPainter,
        noticePainter,
      ],
    );
  }

  /// 多选：把几条记录排成一张汇总长图，返回 PNG 字节。
  ///
  /// 一条一张白卡，左边课种印章，右边课目 + 应验 + 时间和标签，
  /// 所问事项压两行。备注不进汇总图。
  static Future<Uint8List> buildListImage(
    List<LessonRecord> records, {
    required PackCatalog catalog,
    Map<int, String> eventNames = const <int, String>{},
    RecordShareOrder order = RecordShareOrder.ascending,
    bool includeTags = true,
    bool includeEvent = true,
    DateTime? now,
  }) async {
    if (records.isEmpty) {
      throw ArgumentError.value(records, 'records', '没有可画的记录');
    }
    final DateTime reference = now ?? DateTime.now();
    final List<LessonRecord> sorted = List<LessonRecord>.of(records)
      ..sort((LessonRecord a, LessonRecord b) {
        final int byTime = a.divinedAt.compareTo(b.divinedAt);
        final int byId = (a.id ?? 0).compareTo(b.id ?? 0);
        final int result = byTime != 0 ? byTime : byId;
        return order == RecordShareOrder.ascending ? result : -result;
      });

    const double cardPad = 36;
    const double seal = 145;
    const double sealFont = 66;
    const double gapAfterSeal = 30;
    const double headerGap = 34;
    const double cardGap = 26;
    const double statusDot = 18;
    const double nameSize = 47;
    const double statusSize = 34;
    const double metaSize = 32;
    const double questionSize = 40;
    const double cardInner = _contentWidth - cardPad * 2;

    final TextPainter brandPainter = _textPainter(
      '灵课记录',
      fontSize: _brandSize,
      color: _accent,
      weight: FontWeight.w600,
      letterSpacing: 5,
    );
    final TextPainter rangePainter = _textPainter(
      _rangeLabel(sorted),
      fontSize: _metaSize,
      color: _muted,
      maxWidth: _contentWidth - 260,
    );
    final TextPainter countPainter = _textPainter(
      '共 ${sorted.length} 条',
      fontSize: 62,
      weight: FontWeight.w700,
    );
    final TextPainter orderPainter = _textPainter(
      '按${order.label}',
      fontSize: _metaSize,
      color: _muted,
    );
    final TextPainter footerPainter = _textPainter(
      '来自灵课记',
      fontSize: _footerSize,
      color: _muted,
    );
    final Map<VerificationStatus, int> counts = <VerificationStatus, int>{
      for (final VerificationStatus value in VerificationStatus.values)
        value: sorted
            .where((LessonRecord r) => r.verification == value)
            .length,
    };
    final List<VerificationStatus> shownStatuses = VerificationStatus.values
        .where((VerificationStatus value) => counts[value]! > 0)
        .toList();

    final List<_ListItem> items = <_ListItem>[];
    for (final LessonRecord record in sorted) {
      final DivinationPack pack = catalog.packOf(record.packId);
      final Lesson? lesson =
          catalog.lesson(record.packId, record.lessonId);
      final String title = lessonTitleText(pack, lesson, record.lessonId);
      final Color packAccent = Color(pack.accentValue);
      final TextPainter statusPainter = _textPainter(
        record.verification.label,
        fontSize: statusSize,
        weight: FontWeight.w600,
        color: _statusColor(record.verification),
      );
      final double nameMax = cardInner -
          seal -
          gapAfterSeal -
          (statusDot + 12 + statusPainter.width) -
          20;
      final TextPainter namePainter = _textPainter(
        title,
        fontSize: nameSize,
        weight: FontWeight.w600,
        maxWidth: math.max(120, nameMax),
        maxLines: 2,
        height: 1.35,
      );
      final String rawEvent =
          record.eventId != null && includeEvent
              ? (eventNames[record.eventId!] ?? '')
              : '';
      final String event =
          rawEvent.trim() == '无事件' ? '' : rawEvent.trim();
      final String tags = includeTags && record.tags.isNotEmpty
          ? record.tags.map((RecordTag tag) => '#${tag.name}').join('  ')
          : '';
      final TextPainter metaPainter = _textPainterWithSpans(
        <InlineSpan>[
          TextSpan(text: _listTimeLabel(record.divinedAt, reference)),
          if (event.isNotEmpty) TextSpan(text: ' · $event'),
          if (tags.isNotEmpty)
            TextSpan(
              text: '   $tags',
              style: const TextStyle(color: _accent),
            ),
        ],
        fontSize: metaSize,
        color: _muted,
        maxWidth: cardInner - seal - gapAfterSeal,
        maxLines: 1,
      );
      final String question = record.question.trim().isEmpty
          ? '（未填写所问事项）'
          : record.question.trim();
      final TextPainter questionPainter = _textPainter(
        question,
        fontSize: questionSize,
        color: _muted,
        maxWidth: cardInner,
        maxLines: 2,
        height: 1.5,
      );
      final double heroHeight = math.max(
        seal,
        namePainter.height + 10 + metaPainter.height,
      );
      final double cardHeight =
          cardPad * 2 + heroHeight + 20 + questionPainter.height;
      items.add(_ListItem(
        record: record,
        pack: pack,
        statusPainter: statusPainter,
        namePainter: namePainter,
        metaPainter: metaPainter,
        questionPainter: questionPainter,
        cardHeight: cardHeight,
        heroHeight: heroHeight,
        packAccent: packAccent,
      ));
    }

    final double headerHeight =
        math.max(brandPainter.height, rangePainter.height);
    const double summaryHeight = 48;
    final double fixedTop = 56 +
        headerHeight +
        28 +
        countPainter.height +
        10 +
        summaryHeight +
        headerGap;
    final double footerHeight = 30 + 1.5 + 28 + footerPainter.height + 56;
    const double noticeGap = 24;
    const double noticeReserve = noticeGap + 96;

    int shown = items.length;
    double cardsHeight() =>
        items
            .take(shown)
            .fold<double>(
              0,
              (double sum, _ListItem item) => sum + item.cardHeight,
            ) +
        math.max(0, shown - 1) * cardGap;

    double total = fixedTop + cardsHeight() + footerHeight;
    int hidden = 0;
    if (total > _maxImageHeight) {
      shown = 0;
      for (final _ListItem item in items) {
        final double next = fixedTop +
            cardsHeight() +
            (shown == 0 ? 0 : cardGap) +
            item.cardHeight;
        if (next + footerHeight + noticeReserve > _maxImageHeight) break;
        shown++;
      }
      if (shown == 0) shown = 1;
      hidden = items.length - shown;
      total = fixedTop + cardsHeight() + footerHeight;
      if (hidden > 0) total += noticeReserve;
    }

    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, _imageWidth, total),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 0, _imageWidth, total),
      Paint()..color = _page,
    );

    double y = 56;
    brandPainter.paint(canvas, Offset(_pad, y));
    rangePainter.paint(
      canvas,
      Offset(
        _imageWidth - _pad - rangePainter.width,
        y + (brandPainter.height - rangePainter.height) / 2,
      ),
    );
    y += headerHeight + 28;

    countPainter.paint(canvas, Offset(_pad, y));
    orderPainter.paint(
      canvas,
      Offset(
        _imageWidth - _pad - orderPainter.width,
        y + countPainter.height - orderPainter.height - 6,
      ),
    );
    y += countPainter.height + 10;

    double x = _pad;
    for (final VerificationStatus value in shownStatuses) {
      final TextPainter label = _textPainter(
        '${value.label} ${counts[value]}',
        fontSize: 34,
        color: _muted,
      );
      canvas.drawCircle(
        Offset(x + statusDot / 2, y + label.height / 2),
        statusDot / 2,
        Paint()..color = _statusColor(value),
      );
      label.paint(canvas, Offset(x + statusDot + 10, y));
      x += statusDot + 10 + label.width + 40;
      label.dispose();
    }
    y += summaryHeight + headerGap;

    for (int i = 0; i < shown; i++) {
      final _ListItem item = items[i];
      final Rect card =
          Rect.fromLTWH(_pad, y, _contentWidth, item.cardHeight);
      _paintCard(canvas, card);
      const double cardLeft = _pad + cardPad;
      final double heroTop = y + cardPad;
      final RRect sealRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(cardLeft, heroTop, seal, seal),
        const Radius.circular(38),
      );
      canvas.drawRRect(sealRect, Paint()..color = item.packAccent);
      final TextPainter sealPainter = _textPainter(
        item.pack.glyph,
        fontSize: sealFont,
        weight: FontWeight.w700,
        color: Colors.white,
      );
      sealPainter.paint(
        canvas,
        Offset(
          cardLeft + (seal - sealPainter.width) / 2,
          heroTop + (seal - sealPainter.height) / 2,
        ),
      );
      sealPainter.dispose();

      const double nameLeft = cardLeft + seal + gapAfterSeal;
      item.namePainter.paint(canvas, Offset(nameLeft, heroTop));
      final double statusTop = heroTop;
      final Color statusColor = _statusColor(item.record.verification);
      canvas.drawCircle(
        Offset(
          _pad +
              _contentWidth -
              cardPad -
              item.statusPainter.width -
              12 -
              statusDot / 2,
          statusTop + item.statusPainter.height / 2,
        ),
        statusDot / 2,
        Paint()..color = statusColor,
      );
      item.statusPainter.paint(
        canvas,
        Offset(
          _pad + _contentWidth - cardPad - item.statusPainter.width,
          statusTop,
        ),
      );
      item.metaPainter.paint(
        canvas,
        Offset(nameLeft, heroTop + item.namePainter.height + 10),
      );
      item.questionPainter.paint(
        canvas,
        Offset(cardLeft, heroTop + item.heroHeight + 20),
      );
      y += item.cardHeight;
      if (i != shown - 1) y += cardGap;
    }

    if (hidden > 0) {
      y += noticeGap;
      final TextPainter more = _textPainter(
        '还有 $hidden 条没有画进这张图；可以分几次分享。',
        fontSize: _footerSize,
        color: _muted,
        maxWidth: _contentWidth,
        maxLines: 2,
        height: 1.4,
      );
      more.paint(canvas, Offset(_pad, y));
      y += more.height;
      more.dispose();
    }

    y += 30;
    canvas.drawLine(
      Offset(_pad, y),
      Offset(_imageWidth - _pad, y),
      Paint()
        ..color = _line
        ..strokeWidth = 1.5,
    );
    y += 28;
    footerPainter.paint(canvas, Offset(_pad, y));

    return _toPng(
      recorder,
      total,
      <TextPainter>[
        brandPainter,
        rangePainter,
        countPainter,
        orderPainter,
        footerPainter,
        for (final _ListItem item in items) ...<TextPainter>[
          item.statusPainter,
          item.namePainter,
          item.metaPainter,
          item.questionPainter,
        ],
      ],
    );
  }

  /// 多选图里的短日期时间：同一年省略年份。
  static String _listTimeLabel(DateTime time, DateTime reference) {
    final String yd = time.year == reference.year
        ? ''
        : '${time.year}-';
    return '$yd${_two(time.month)}-${_two(time.day)} '
        '${_two(time.hour)}:${_two(time.minute)}';
  }

  /// 多选图页头的日期范围：同一天只写一次，跨年才两头都带年份。
  static String _rangeLabel(List<LessonRecord> records) {
    DateTime first = records.first.divinedAt;
    DateTime last = records.first.divinedAt;
    for (final LessonRecord record in records) {
      if (record.divinedAt.isBefore(first)) first = record.divinedAt;
      if (record.divinedAt.isAfter(last)) last = record.divinedAt;
    }
    String full(DateTime time) =>
        '${time.year}-${_two(time.month)}-${_two(time.day)}';
    String monthDay(DateTime time) => '${_two(time.month)}-${_two(time.day)}';
    if (first.year == last.year &&
        first.month == last.month &&
        first.day == last.day) {
      return full(first);
    }
    return '${full(first)} – '
        '${first.year == last.year ? monthDay(last) : full(last)}';
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  /// 分享图里的应验色：绿 / 灰 / 红。
  static Color _statusColor(VerificationStatus status) {
    return switch (status) {
      VerificationStatus.fulfilled => const Color(0xFF2E7D32),
      VerificationStatus.pending => const Color(0xFF616161),
      VerificationStatus.notFulfilled => const Color(0xFFC62828),
    };
  }

  static int _linesThatFit(TextPainter painter, double budget) {
    final int lines = (budget / painter.preferredLineHeight).floor();
    return lines < 1 ? 1 : lines;
  }

  /// 经文里按韵文排的小节：标题带「偈」或「诗」，和详情页的规则一致。
  static bool _isChantSection(LessonSection section) {
    final String title = section.title;
    return title.contains('偈') || title.contains('诗');
  }

  /// 排全部经文小节：标题 + 正文。
  ///
  /// [maxContentHeight] 为空表示全画；否则尽量塞进这个高度，
  /// 放不下的尾部直接丢掉并把 truncated 置真。
  static _VerseCardLayout _layoutVerseCard(
    Lesson lesson,
    Color accent, {
    double? maxContentHeight,
  }) {
    final List<_VerseBlockLayout> blocks = <_VerseBlockLayout>[];
    double used = 0;
    bool truncated = false;
    for (final LessonSection section in lesson.sections) {
      final bool chant = _isChantSection(section);
      final TextPainter headPainter = _textPainter(
        section.title,
        fontSize: _verseHeadSize,
        weight: FontWeight.w700,
      );
      final double headHeight =
          math.max(headPainter.height, _verseHeadBarHeight);
      final double blockGap = blocks.isEmpty ? 0 : _verseBlockGap;
      final double linesStart = used + blockGap + headHeight + _verseHeadGap;

      final List<TextPainter> linePainters = <TextPainter>[];
      double linesHeight = 0;
      bool blockCut = false;
      for (final String line in section.lines) {
        final double gap = linePainters.isEmpty
            ? 0
            : (chant ? _verseLineGap : _verseParaGap);
        final bool firstInCard = blocks.isEmpty && linePainters.isEmpty;
        if (chant) {
          final TextPainter painter = _serifTextPainter(
            line,
            fontSize: _verseChantSize,
            weight: FontWeight.w600,
            color: accent,
            letterSpacing: _verseChantSpacing,
            height: _verseChantHeight,
          );
          final double nextLines = linesHeight + gap + painter.height;
          final double prospective =
              linesStart + nextLines + _versePanelPadV * 2;
          if (maxContentHeight != null &&
              !firstInCard &&
              prospective > maxContentHeight + 0.01) {
            painter.dispose();
            blockCut = true;
            break;
          }
          linePainters.add(painter);
          linesHeight = nextLines;
        } else {
          final TextPainter painter = _textPainter(
            line,
            fontSize: _verseProseSize,
            color: _body,
            maxWidth: _inner,
            maxLines: null,
            height: _verseProseHeight,
          );
          final double nextLines = linesHeight + gap + painter.height;
          final double prospective = linesStart + nextLines;
          if (maxContentHeight != null &&
              !firstInCard &&
              prospective > maxContentHeight + 0.01) {
            final double room =
                maxContentHeight - (linesStart + linesHeight + gap);
            final int linesFit = room <= 0
                ? 0
                : (room / painter.preferredLineHeight).floor();
            painter.dispose();
            if (linesFit >= 1) {
              final TextPainter partial = _textPainter(
                line,
                fontSize: _verseProseSize,
                color: _body,
                maxWidth: _inner,
                maxLines: linesFit,
                height: _verseProseHeight,
              );
              linePainters.add(partial);
              linesHeight += gap + partial.height;
            }
            blockCut = true;
            break;
          }
          linePainters.add(painter);
          linesHeight = nextLines;
        }
      }

      if (linePainters.isEmpty) {
        headPainter.dispose();
        truncated = true;
        break;
      }
      final double bodyHeight =
          chant ? linesHeight + _versePanelPadV * 2 : linesHeight;
      final double blockHeight = headHeight + _verseHeadGap + bodyHeight;
      blocks.add(_VerseBlockLayout(
        chant: chant,
        titlePainter: headPainter,
        linePainters: linePainters,
        lineGap: chant ? _verseLineGap : _verseParaGap,
        height: blockHeight,
      ));
      used += blockGap + blockHeight;
      if (blockCut) {
        truncated = true;
        break;
      }
    }
    return _VerseCardLayout(blocks, used, truncated);
  }

  static void _disposeVerseLayout(_VerseCardLayout layout) {
    for (final _VerseBlockLayout block in layout.blocks) {
      block.titlePainter.dispose();
      for (final TextPainter painter in block.linePainters) {
        painter.dispose();
      }
    }
  }

  /// 韵文（偈语、签诗）用衬线字体单行居中。
  static TextPainter _serifTextPainter(
    String text, {
    required double fontSize,
    FontWeight weight = FontWeight.w600,
    Color color = _ink,
    double letterSpacing = 0,
    double height = 1.2,
  }) {
    return TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'serif',
          fontSize: fontSize,
          fontWeight: weight,
          color: color,
          height: height,
          letterSpacing: letterSpacing,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  /// 一排文字不许压到另一栏：实在放不下就把字号等比缩一点，不截断。
  static TextPainter _fitTextPainter(
    String text, {
    required double fontSize,
    required double maxWidth,
    FontWeight weight = FontWeight.w600,
  }) {
    final TextPainter painter = _textPainter(
      text,
      fontSize: fontSize,
      weight: weight,
    );
    if (painter.width <= maxWidth || painter.width == 0) return painter;
    final TextPainter fitted = _textPainter(
      text,
      fontSize: fontSize * maxWidth / painter.width,
      weight: weight,
    );
    painter.dispose();
    return fitted;
  }

  static TextPainter _textPainter(
    String text, {
    required double fontSize,
    FontWeight weight = FontWeight.w400,
    Color color = _ink,
    double? maxWidth,
    double letterSpacing = 0,
    int? maxLines = 1,
    double height = 1.2,
  }) {
    return TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: weight,
          color: color,
          height: height,
          letterSpacing: letterSpacing,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
      ellipsis: maxLines == null ? null : '…',
    )..layout(maxWidth: maxWidth ?? double.infinity);
  }

  static TextPainter _textPainterWithSpans(
    List<InlineSpan> spans, {
    required double fontSize,
    required Color color,
    double? maxWidth,
    int? maxLines = 1,
    double height = 1.2,
  }) {
    return TextPainter(
      text: TextSpan(
        style: TextStyle(fontSize: fontSize, color: color, height: height),
        children: spans,
      ),
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
      ellipsis: maxLines == null ? null : '…',
    )..layout(maxWidth: maxWidth ?? double.infinity);
  }

  static void _paintCard(Canvas canvas, Rect rect) =>
      ShareImageStyle.paintCard(canvas, rect);

  static _TagLayout _layoutTagChips(List<RecordTag> tags, double maxWidth) {
    const double chipPadding = 22;
    const double gap = 12;
    const double chipHeight = 58;
    final double chipMaxWidth = math.max(44, maxWidth);
    final double textMaxWidth = math.max(0, chipMaxWidth - chipPadding * 2);
    final List<_TagChip> chips = <_TagChip>[];
    for (final RecordTag tag in tags) {
      final TextPainter painter = _textPainter(
        tag.name,
        fontSize: 32,
        color: _muted,
        maxWidth: textMaxWidth,
      );
      final double width =
          math.min(chipMaxWidth, painter.width + chipPadding * 2);
      painter.dispose();
      chips.add(_TagChip(tag.name, width));
    }

    final List<List<_TagChip>> rows = <List<_TagChip>>[];
    List<_TagChip> current = <_TagChip>[];
    double x = 0;
    for (final _TagChip chip in chips) {
      if (current.isNotEmpty && x + gap + chip.width > chipMaxWidth) {
        rows.add(current);
        current = <_TagChip>[];
        x = 0;
      }
      if (current.isNotEmpty) x += gap;
      current.add(chip);
      x += chip.width;
    }
    if (current.isNotEmpty) rows.add(current);
    final double height = rows.isEmpty
        ? 0
        : rows.length * chipHeight + (rows.length - 1) * gap;
    return _TagLayout(rows, height);
  }

  static void _paintTagChips(
    Canvas canvas,
    _TagLayout layout,
    double right,
    double top,
  ) {
    const double chipPadding = 22;
    const double gap = 12;
    const double chipHeight = 58;
    double y = top;
    for (final List<_TagChip> row in layout.rows) {
      double rowWidth = 0;
      for (int i = 0; i < row.length; i++) {
        rowWidth += row[i].width + (i == 0 ? 0 : gap);
      }
      double x = right - rowWidth;
      for (final _TagChip chip in row) {
        final RRect rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, chip.width, chipHeight),
          const Radius.circular(chipHeight / 2),
        );
        canvas.drawRRect(rect, Paint()..color = _chip);
        final TextPainter painter = _textPainter(
          chip.name,
          fontSize: 32,
          color: _muted,
          maxWidth: chip.width - chipPadding * 2,
        );
        painter.paint(
          canvas,
          Offset(
            x + chipPadding,
            y + (chipHeight - painter.height) / 2,
          ),
        );
        painter.dispose();
        x += chip.width + gap;
      }
      y += chipHeight + gap;
    }
  }

  static Future<Uint8List> _toPng(
    ui.PictureRecorder recorder,
    double height,
    List<TextPainter> painters,
  ) async {
    final ui.Picture picture = recorder.endRecording();
    for (final TextPainter painter in painters) {
      painter.dispose();
    }
    final ui.Image image = await picture.toImage(
      _imageWidth.round(),
      height.round(),
    );
    final ByteData? data = await image.toByteData(
      format: ui.ImageByteFormat.png,
    );
    image.dispose();
    picture.dispose();
    return data!.buffer.asUint8List();
  }
}

/// 多选图里的一条：文字都先排好，画的时候只按算好的高度落位。
class _ListItem {
  const _ListItem({
    required this.record,
    required this.pack,
    required this.statusPainter,
    required this.namePainter,
    required this.metaPainter,
    required this.questionPainter,
    required this.cardHeight,
    required this.heroHeight,
    required this.packAccent,
  });

  final LessonRecord record;
  final DivinationPack pack;
  final TextPainter statusPainter;
  final TextPainter namePainter;
  final TextPainter metaPainter;
  final TextPainter questionPainter;
  final double cardHeight;
  final double heroHeight;
  final Color packAccent;
}

class _TagChip {
  const _TagChip(this.name, this.width);

  final String name;
  final double width;
}

class _TagLayout {
  const _TagLayout(this.rows, this.height);

  final List<List<_TagChip>> rows;
  final double height;
}

/// 经文卡里的一节：标题和已经排好的正文行。
class _VerseBlockLayout {
  const _VerseBlockLayout({
    required this.chant,
    required this.titlePainter,
    required this.linePainters,
    required this.lineGap,
    required this.height,
  });

  final bool chant;
  final TextPainter titlePainter;
  final List<TextPainter> linePainters;
  final double lineGap;

  /// 标题 + 正文的总高（韵文含面板上下留白）。
  final double height;
}

/// 经文卡的排版结果：[contentHeight] 只算卡内小节，不含卡片留白和「经文」标题。
class _VerseCardLayout {
  const _VerseCardLayout(this.blocks, this.contentHeight, this.truncated);

  final List<_VerseBlockLayout> blocks;
  final double contentHeight;
  final bool truncated;
}