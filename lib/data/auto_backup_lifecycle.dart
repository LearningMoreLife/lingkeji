import 'dart:async';

import 'package:flutter/widgets.dart';

import 'auto_backup.dart';

/// 自动备份的两个触发点：App 冷启动、退到后台。
///
/// 不做后台定时任务：数据本来就只在用户使用 App 时变化，退到后台那一下
/// 备份，效果和「实时」几乎一样；而 WorkManager 那套要额外的插件、通知
/// 权限和厂商省电策略，结果还不可预期。
///
/// 「数据一改就备份」那套已经去掉：它要一个 15 秒的防抖计时器、各 DAO 到处
/// 发信号、还要在退后台时把攒下的改动交出去，换来的只是把覆盖窗口从一天
/// 缩到十几秒，代价和收益不成比例。
class AutoBackupLifecycle with WidgetsBindingObserver {
  AutoBackupLifecycle._();

  static final AutoBackupLifecycle instance = AutoBackupLifecycle._();

  /// 冷启动后等多久再备份：让首页先把数据读出来，别和它抢数据库连接
  static const Duration startDelay = Duration(seconds: 3);

  AutoBackupController get _controller => AutoBackupController.instance;

  bool _installed = false;

  void install() {
    if (_installed) return;
    _installed = true;
    WidgetsBinding.instance.addObserver(this);
    Timer(startDelay, () {
      unawaited(_controller.runIfDue(AutoBackupTrigger.launch));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.paused) return;
    // 退到后台后进程随时可能被挂起：定时档在这里补一次检查，
    // 否则「今天用过但没到点」的那次会拖到下一次启动
    unawaited(_controller.runIfDue(AutoBackupTrigger.pause));
  }
}
