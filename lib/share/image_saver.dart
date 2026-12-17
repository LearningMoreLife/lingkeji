import 'dart:typed_data';

import 'package:gal/gal.dart';

/// 把生成好的分享图单独存进系统相册。
class ImageSaver {
  ImageSaver._();

  /// 相册里的文件夹名。
  static const String album = '灵课记';

  /// [bytes] 是 PNG 数据，[name] 不带扩展名——相册插件按图片内容判断格式。
  static Future<void> save(Uint8List bytes, {required String name}) async {
    await Gal.putImageBytes(bytes, name: name, album: album);
  }

  /// 保存失败时给用户看的话。权限被拒和别的错分开说。
  static String describeError(Object error) {
    if (error is GalException &&
        error.type == GalExceptionType.permissionDenied) {
      return '没有相册权限，请在系统设置里允许「灵课记」访问照片';
    }
    return '保存失败，请稍后重试';
  }
}