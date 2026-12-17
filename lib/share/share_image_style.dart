import 'dart:ui';

/// 分享图的固定版式：浅色页面、纯白卡片、一块实心黛青的章。
///
/// 色值取自亮色主题的 ColorScheme（seed 0xFF33636B）；图片不跟随 App 的
/// 亮 / 暗主题——别人收到的图应该永远清楚。
abstract final class ShareImageStyle {
  static const Color page = Color(0xFFF5FAFB);
  static const Color card = Color(0xFFFFFFFF);
  static const Color ink = Color(0xFF171D1E);
  static const Color muted = Color(0xFF3F484A);
  static const Color accent = Color(0xFF006874);

  /// 淡线：主色 12%。
  static const Color line = Color(0x1F006874);

  /// 标签、次要胶囊的底色。
  static const Color chip = Color(0xFFDEE3E5);

  /// 正文里比标题弱一档的字，例如备注。
  static const Color body = Color(0xFF333B3C);

  /// 页面左右的留白。
  static const double pad = 56;

  /// 卡片圆角。
  static const double cardRadius = 64;

  /// 单张图最高画到多少像素。手机 GPU 纹理上限最低 4096，留余量取 4000。
  static const double maxHeight = 4000;

  /// 白卡 + 两层影子。
  static void paintCard(Canvas canvas, Rect rect) {
    final RRect rrect = RRect.fromRectAndRadius(
      rect,
      const Radius.circular(cardRadius),
    );
    canvas.drawRRect(
      rrect.shift(const Offset(0, 16)),
      Paint()
        ..color = const Color(0x0D000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24),
    );
    canvas.drawRRect(
      rrect.shift(const Offset(0, 2)),
      Paint()
        ..color = const Color(0x08000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawRRect(rrect, Paint()..color = card);
  }
}