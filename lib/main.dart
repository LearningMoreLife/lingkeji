import 'package:flutter/material.dart';

import 'app.dart';
import 'data/auto_backup_lifecycle.dart';
import 'data/lesson_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final LessonRepository repository = await LessonRepository.load();
    // 自动备份只跟着 App 走：冷启动后检查一次，退到后台再检查一次。
    AutoBackupLifecycle.instance.install();
    runApp(LingkeApp(repository: repository));
  } catch (error) {
    debugPrint('加载灵课资料失败：$error');
    runApp(const _DataErrorApp());
  }
}

/// 随包灵课资料损坏时的最低限度兜底页，避免启动白屏。
class _DataErrorApp extends StatelessWidget {
  const _DataErrorApp();

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              '灵课资料损坏，请重新安装应用。',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}
