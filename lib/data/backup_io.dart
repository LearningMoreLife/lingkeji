import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

/// 把一份备份交给系统分享面板：用户可以存到文件、发给自己或传到网盘。
///
/// 明确声明 application/json 和文件名：接收端（网盘、邮件、微信）才会把它
/// 当成一个可以保存的 JSON 文件，而不是一段被改名的文本。
Future<void> shareBackupFile(String fileName, String content) async {
  final XFile file = XFile.fromData(
    Uint8List.fromList(utf8.encode(content)),
    mimeType: 'application/json',
    name: fileName,
  );
  await SharePlus.instance.share(
    ShareParams(
      files: <XFile>[file],
      fileNameOverrides: <String>[fileName],
      subject: '观音灵课备份',
    ),
  );
}

/// 默认的文件选择：不用扩展名过滤，部分 Android 文件提供方会把 .json
/// 标成 application/octet-stream 导致文件变灰无法选择。内容由解析完整校验。
Future<PlatformFile?> pickBackupFile() {
  return FilePicker.pickFile(
    dialogTitle: '选择要恢复的备份文件',
    type: FileType.any,
  );
}
