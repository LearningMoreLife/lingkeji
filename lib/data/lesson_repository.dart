import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import '../models/lesson.dart';

const String kLessonAssetPath = 'assets/data/guanyin_lingke.json';
const String kLessonEdition = 'guanyin_lingke_32';

/// 本地灵课资料：三十二课全文 + 原书说明。
class LessonRepository {
  LessonRepository._({
    required List<Lesson> lessons,
    required List<OriginalNote> frontMatter,
    required this.title,
    required this.source,
  })  : _lessons = List<Lesson>.unmodifiable(
          lessons.toList()..sort((Lesson a, Lesson b) => a.id.compareTo(b.id)),
        ),
        frontMatter = List<OriginalNote>.unmodifiable(frontMatter),
        _byId = <int, Lesson>{
          for (final Lesson lesson in lessons) lesson.id: lesson,
        },
        _byPattern = <String, Lesson>{
          for (final Lesson lesson in lessons) lesson.pattern: lesson,
        };

  final String title;
  final String source;
  final List<Lesson> _lessons;
  final List<OriginalNote> frontMatter;
  final Map<int, Lesson> _byId;
  final Map<String, Lesson> _byPattern;

  List<Lesson> get lessons => _lessons;

  Lesson? byId(int id) => _byId[id];

  Lesson? byPattern(String pattern) => _byPattern[pattern];

  /// 按卦名、偈语、释卦词搜索。空白关键词返回全部（按课号顺序）。
  List<Lesson> search(String keyword) {
    final String query = keyword.trim();
    if (query.isEmpty) return _lessons;
    return _lessons.where((Lesson lesson) {
      if (lesson.name.contains(query)) return true;
      if (lesson.verse.any((String line) => line.contains(query))) return true;
      if (lesson.explanation.any((String line) => line.contains(query))) {
        return true;
      }
      return false;
    }).toList(growable: false);
  }

  /// 从 assets 读取并校验数据。
  static Future<LessonRepository> load({AssetBundle? bundle}) async {
    final String source = await (bundle ?? rootBundle).loadString(kLessonAssetPath);
    return LessonRepository.fromJsonString(source);
  }

  factory LessonRepository.fromJsonString(String source) {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException catch (error) {
      throw FormatException('灵课资料不是有效的 JSON：${error.message}');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('灵课资料根节点必须是对象');
    }
    return LessonRepository.fromJson(decoded);
  }

  factory LessonRepository.fromJson(Map<String, dynamic> json) {
    if (json['edition'] != kLessonEdition) {
      throw FormatException('不支持的灵课资料版本：${json['edition']}');
    }
    if (json['version'] != 1) {
      throw FormatException('不支持的灵课资料版本号：${json['version']}');
    }
    final Object? title = json['title'];
    if (title is! String || title.trim().isEmpty) {
      throw const FormatException('灵课资料缺少标题');
    }
    final Object? source = json['source'];
    final Object? rawLessons = json['lessons'];
    if (rawLessons is! List) {
      throw const FormatException('灵课资料缺少 lessons 数组');
    }
    final List<Lesson> lessons = <Lesson>[];
    for (final Object? item in rawLessons) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('灵课条目必须是对象');
      }
      lessons.add(Lesson.fromJson(item));
    }
    validateLessons(lessons);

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
    );
  }

  /// 数据完整性校验：
  /// - 数量为 32
  /// - 课号集合为 1–32
  /// - 卦象共 32 个、去重后仍为 32 个、每位仅为 0 或 1
  static void validateLessons(List<Lesson> lessons) {
    if (lessons.length != 32) {
      throw FormatException('灵课数量应为 32，实际为 ${lessons.length}');
    }
    final Set<int> ids = lessons.map((Lesson lesson) => lesson.id).toSet();
    if (ids.length != 32 ||
        ids.any((int id) => id < 1 || id > 32) ||
        !ids.containsAll(List<int>.generate(32, (int index) => index + 1))) {
      throw const FormatException('课号必须覆盖 1–32 且不重复');
    }
    final Set<String> patterns =
        lessons.map((Lesson lesson) => lesson.pattern).toSet();
    if (patterns.length != 32) {
      throw const FormatException('卦象必须互不重复');
    }
    for (final String pattern in patterns) {
      if (!RegExp(r'^[01]{5}$').hasMatch(pattern)) {
        throw FormatException('卦象 $pattern 不是合法的五位 0/1 编码');
      }
    }
    if (patterns.length != 32) {
      throw const FormatException('卦象未覆盖全部 32 种五钱结果');
    }
  }
}
