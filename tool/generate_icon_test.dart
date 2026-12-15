import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart'
    show TextPainter, TextSpan, TextStyle;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

/// 生成「课字印」应用图标（方案 C）到各 Android mipmap 目录。
///
/// 运行：flutter test tool/generate_icon_test.dart
Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();

  const List<int> sizes = <int>[48, 72, 96, 144, 192];
  const Map<int, String> dirs = <int, String>{
    48: 'mipmap-mdpi',
    72: 'mipmap-hdpi',
    96: 'mipmap-xhdpi',
    144: 'mipmap-xxhdpi',
    192: 'mipmap-xxxhdpi',
  };

  const String fontPath = 'C:/Windows/Fonts/simkai.ttf';
  final Uint8List fontBytes = File(fontPath).readAsBytesSync();
  final FontLoader loader = FontLoader('LingkeIconKai')
    ..addFont(Future<ByteData>.value(ByteData.sublistView(fontBytes)));
  await loader.load();

  Future<Uint8List> render(int size) async {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final ui.Canvas canvas = ui.Canvas(recorder);
    final double s = size.toDouble();

    // 底色：黛青圆角方印
    final ui.Rect full = ui.Rect.fromLTWH(0, 0, s, s);
    final ui.RRect background = ui.RRect.fromRectAndRadius(
      full,
      ui.Radius.circular(s * 0.22),
    );
    final ui.Paint bgPaint = ui.Paint()
      ..shader = ui.Gradient.linear(
        ui.Offset(0, 0),
        ui.Offset(0, s),
        <ui.Color>[const ui.Color(0xFF3C7079), const ui.Color(0xFF2C565D)],
      );
    canvas.drawRRect(background, bgPaint);

    // 内框：仿印章边栏
    final ui.Paint borderPaint = ui.Paint()
      ..color = const ui.Color(0xFFEFE3C4)
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = s * 0.034;
    final ui.RRect border = ui.RRect.fromRectAndRadius(
      ui.Rect.fromLTWH(s * 0.19, s * 0.19, s * 0.62, s * 0.62),
      ui.Radius.circular(s * 0.075),
    );
    canvas.drawRRect(border, borderPaint);

    // 「课」字
    final TextPainter scaled = TextPainter(
      text: TextSpan(
        text: '课',
        style: TextStyle(
          fontFamily: 'LingkeIconKai',
          fontSize: s * 0.44,
          color: const ui.Color(0xFFEFE3C4),
          height: 1.0,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    scaled.paint(
      canvas,
      ui.Offset(
        (s - scaled.width) / 2,
        (s - scaled.height) / 2 - s * 0.01,
      ),
    );
    scaled.dispose();

    final ui.Image image = await recorder.endRecording().toImage(size, size);
    final ByteData? data =
        await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) throw StateError('无法编码 PNG');
    return data.buffer.asUint8List();
  }

  test('生成课字印图标', () async {
    for (final int size in sizes) {
      final Uint8List png = await render(size);
      final File file = File(
        'android/app/src/main/res/${dirs[size]}/ic_launcher.png',
      );
      file.writeAsBytesSync(png);
      expect(file.existsSync(), isTrue);
    }
    final Uint8List preview = await render(512);
    final File previewFile = File('docs/app_icon.png');
    previewFile.writeAsBytesSync(preview);
    expect(previewFile.existsSync(), isTrue);
  });
}
