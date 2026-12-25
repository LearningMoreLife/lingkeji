import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import '../models/divination_pack.dart';
import '../models/lesson.dart';
import 'pack_registry.dart';

/// 兼容旧调用：观音灵课默认底本（弘化社版）的随包资料路径。
const String kLessonAssetPath = 'assets/data/guanyin_lingke_honghuashe.json';
const String kLessonEdition = 'guanyin_lingke_32';

/// 一个内容包的本地资料：全部条目 + 可选的卷首说明（原书说明）。
class LessonRepository {
  LessonRepository._({
    required List<Lesson> lessons,
    required List<OriginalNote> frontMatter,
    required this.title,
    required this.source,
    required this.pack,
  })  : _lessons = List<Lesson>.unmodifiable(
          lessons.toList()..sort((Lesson a, Lesson b) => a.id.compareTo(b.id)),
        ),
        frontMatter = List<OriginalNote>.unmodifiable(frontMatter),
        _byId = <int, Lesson>{
          for (final Lesson lesson in lessons) lesson.id: lesson,
        },
        _byPattern = <String, Lesson>{
          for (final Lesson lesson in lessons)
            if (lesson.hasPattern) lesson.pattern: lesson,
        };

  final String title;
  final String source;
  final DivinationPack pack;
  final List<Lesson> _lessons;
  final List<OriginalNote> frontMatter;
  final Map<int, Lesson> _byId;
  final Map<String, Lesson> _byPattern;

  List<Lesson> get lessons => _lessons;

  Lesson? byId(int id) => _byId[id];

  Lesson? byPattern(String pattern) => _byPattern[pattern];

  /// 按名称、各分区正文搜索。空白关键词返回全部（按编号顺序）。
  List<Lesson> search(String keyword) {
    final String query = keyword.trim();
    if (query.isEmpty) return _lessons;
    return _lessons.where((Lesson lesson) {
      if (lesson.name.contains(query)) return true;
      if (lesson.grade.contains(query)) return true;
      for (final LessonSection section in lesson.sections) {
        if (section.title.contains(query)) return true;
        if (section.lines.any((String line) => line.contains(query))) {
          return true;
        }
      }
      return false;
    }).toList(growable: false);
  }

  /// 从 assets 读取并校验某个内容包的数据。
  static Future<LessonRepository> load({
    required DivinationPack pack,
    AssetBundle? bundle,
  }) async {
    final String source =
        await (bundle ?? rootBundle).loadString(pack.assetPath);
    return LessonRepository.fromJsonString(source, pack: pack);
  }

  factory LessonRepository.fromJsonString(
    String source, {
    DivinationPack? pack,
  }) {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException catch (error) {
      throw FormatException('内容资料不是有效的 JSON：${error.message}');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('内容资料根节点必须是对象');
    }
    return LessonRepository.fromJson(decoded, pack: pack);
  }

  factory LessonRepository.fromJson(
    Map<String, dynamic> json, {
    DivinationPack? pack,
  }) {
    final DivinationPack target = pack ?? kGuanyinPack;
    if (json['edition'] != target.edition) {
      throw FormatException('不支持的内容资料版本：${json['edition']}');
    }
    final Object? version = json['version'];
    if (version != 1 && version != 2) {
      throw FormatException('不支持的内容资料版本号：$version');
    }
    final Object? title = json['title'];
    if (title is! String || title.trim().isEmpty) {
      throw const FormatException('内容资料缺少标题');
    }
    final Object? source = json['source'];

    final List<Lesson> lessons = <Lesson>[];
    if (json['lessons'] is List) {
      for (final Object? item in json['lessons'] as List<dynamic>) {
        if (item is! Map<String, dynamic>) {
          throw const FormatException('条目必须是对象');
        }
        lessons.add(Lesson.fromJson(item).withUnit(target.unit));
      }
    } else if (json['entries'] is List) {
      for (final Object? item in json['entries'] as List<dynamic>) {
        if (item is! Map<String, dynamic>) {
          throw const FormatException('条目必须是对象');
        }
        lessons.add(Lesson.fromEntryJson(item).withUnit(target.unit));
      }
    } else {
      throw const FormatException('内容资料缺少 lessons 或 entries 数组');
    }
    validateLessons(lessons, target);

    final Object? rawFrontMatter = json['frontMatter'];
    final List<OriginalNote> notes = <OriginalNote>[];
    if (rawFrontMatter != null) {
      if (rawFrontMatter is! List) {
        throw const FormatException('frontMatter 必须是数组');
      }
      for (final Object? item in rawFrontMatter) {
        if (item is! Map<String, dynamic>) {
          throw const FormatException('原书说明条目必须是对象');
        }
        notes.add(OriginalNote.fromJson(item));
      }
    }

    return LessonRepository._(
      lessons: lessons,
      frontMatter: notes,
      title: title.trim(),
      source: source is String ? source.trim() : '',
      pack: target,
    );
  }

  /// 数据完整性校验，按内容包声明的录入方式执行：
  /// - 数量等于 entryCount，编号覆盖 1–entryCount 且不重复
  /// - 五钱课种：每条都需要五位 0/1 卦象，互不重复并覆盖 32 种组合
  /// - 双骰课种：每条都需要两位 0–5 编码，互不重复并覆盖 36 种组合
  /// - 其它课种：卦象可省略
  static void validateLessons(List<Lesson> lessons, DivinationPack pack) {
    final int count = pack.entryCount;
    if (lessons.length != count) {
      throw FormatException('条目数量应为 $count，实际为 ${lessons.length}');
    }
    final Set<int> ids = lessons.map((Lesson lesson) => lesson.id).toSet();
    if (ids.length != count ||
        ids.any((int id) => id < 1 || id > count) ||
        !ids.containsAll(List<int>.generate(count, (int index) => index + 1))) {
      throw FormatException('编号必须覆盖 1–$count 且不重复');
    }
    final List<String> patterns = lessons
        .map((Lesson lesson) => lesson.pattern)
        .where((String pattern) => pattern.isNotEmpty)
        .toList(growable: false);
    if (pack.usesPattern) {
      if (patterns.length != count) {
        throw const FormatException('该课种的每一条都需要卦象');
      }
      final Set<String> unique = patterns.toSet();
      if (unique.length != count) {
        throw const FormatException('卦象必须互不重复');
      }
      for (final String pattern in unique) {
        if (!RegExp(r'^[01]{5}$').hasMatch(pattern)) {
          throw FormatException('卦象 $pattern 不是合法的五位 0/1 编码');
        }
      }
      if (unique.length != 32) {
        throw const FormatException('卦象未覆盖全部 32 种五钱结果');
      }
    } else if (pack.usesDice) {
      if (patterns.length != count) {
        throw const FormatException('该课种的每一条都需要双骰卦象');
      }
      final Set<String> unique = patterns.toSet();
      if (unique.length != count) {
        throw const FormatException('双骰卦象必须互不重复');
      }
      for (final String pattern in unique) {
        if (!RegExp(r'^[0-5]{2}$').hasMatch(pattern)) {
          throw FormatException('双骰卦象 $pattern 不是合法的两位 0–5 编码');
        }
      }
      if (unique.length != 36) {
        throw const FormatException('双骰卦象未覆盖全部 36 种组合');
      }
    } else if (patterns.isNotEmpty) {
      throw const FormatException('该课种不应包含卦象或双骰编码');
    }
  }
}