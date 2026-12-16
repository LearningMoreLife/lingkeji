import 'package:flutter/material.dart';

/// 课种的录入方式。
enum PackInputType {
  /// 五钱卦象（字面 / 幕面），可与编号互相带出。
  fiveCoins,

  /// 只按编号录入（签号、卦号）。
  number,

  /// 双骰六字：佛父、佛母各选一个音节，组成 6 × 6 = 36 卦。
  twoDice,
}

/// 一个占卜内容包（课种）：观音灵课、文殊卦、关帝灵签……
///
/// 界面结构与数据层完全共用，差异都收在这里：名称、印章字、称谓、
/// 辅色、底本路径、录入方式、条目数量。
class DivinationPack {
  const DivinationPack({
    required this.id,
    required this.displayName,
    required this.glyph,
    required this.unit,
    required this.listLabel,
    required this.assetPath,
    required this.edition,
    required this.inputType,
    required this.entryCount,
    required this.accentValue,
    this.sample = false,
    required this.sourceLabel,
    required this.measurementLabel,
    required this.searchHint,
    required this.methodLabel,
  });

  /// 稳定标识，写入数据库 `pack_id`，不要随意更改。
  final String id;

  /// 界面显示名，如「观音灵课」。
  final String displayName;

  /// 印章徽记用的单字，如「观」「文」「关」。
  final String glyph;

  /// 条目称谓，如「课」「卦」「签」。
  final String unit;

  /// 列表里对整部内容的称呼，如「灵课」「卦」「签」。
  final String listLabel;

  /// 随包数据文件。
  final String assetPath;

  /// 数据文件的 edition 标记。
  final String edition;

  final PackInputType inputType;

  /// 条目总数，编号范围 1–[entryCount]。
  final int entryCount;

  /// 辅色（ARGB）。
  final int accentValue;

  /// 示例数据：只用于界面与功能演示，等待替换真实底本。
  final bool sample;

  /// 底本说明，显示在详情页底部。
  final String sourceLabel;

  /// 时间字段称谓，如「求课时间」「求签时间」。
  final String measurementLabel;

  /// 搜索框占位文案。
  final String searchHint;

  /// 录入方式说明，如「五钱卦象」「按签号」。
  final String methodLabel;

  bool get usesPattern => inputType == PackInputType.fiveCoins;

  bool get usesDice => inputType == PackInputType.twoDice;

  Color get accent => Color(accentValue);

  /// 暗色模式下的辅色，略微提亮保证对比度。
  Color accentFor(Brightness brightness) {
    if (brightness != Brightness.dark) return accent;
    return Color.lerp(accent, Colors.white, 0.38)!;
  }

  Color softFor(Brightness brightness) {
    return accentFor(brightness).withValues(
      alpha: brightness == Brightness.dark ? 0.22 : 0.12,
    );
  }
}