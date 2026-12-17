import 'package:flutter/material.dart';

import 'app.dart';
import 'data/auto_backup_lifecycle.dart';
import 'data/display_settings.dart';
import 'data/edition_settings.dart';
import 'data/pack_catalog.dart';
import 'data/pack_registry.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    String editionId = kGuanyinDefaultEditionId;
    try {
      editionId = await const AppEditionSettings().loadGuanyinEditionId();
    } catch (error) {
      debugPrint('读取观音灵课底本失败，使用默认版本：$error');
    }
    final PackCatalog catalog = await PackCatalog.load(
      editionIds: <String, String>{kGuanyinPackId: editionId},
    );
    // 主题、字号、列表行数先读回全局状态，首帧就是用户上次选好的样子
    await loadDisplayIntoNotifiers(const AppDisplaySettings());
    // 自动备份只跟着 App 走：冷启动后检查一次，退到后台再检查一次。
    AutoBackupLifecycle.instance.install();
    runApp(LingkeApp(
      catalog: catalog,
      editionSettings: const AppEditionSettings(),
      displaySettings: const AppDisplaySettings(),
    ));
  } catch (error) {
    debugPrint('加载内容资料失败：$error');
    runApp(const _DataErrorApp());
  }
}

/// 随包内容资料损坏时的最低限度兜底页，避免启动白屏。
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
              '内容资料损坏，请重新安装应用。',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}