import 'dart:async';

import 'package:flutter/material.dart';

/// 不可关闭的进度框：动作期间用户只能等着，也就不会把同一份备份传两遍。
///
/// 弹和关都走根 Navigator：页面自己的路由在它下面，关错一层会把页面带走。
Future<T> runWithProgress<T>(
  BuildContext context,
  String label,
  Future<T> Function() task,
) async {
  bool dialogOpen = true;
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (BuildContext dialogContext) => PopScope(
        canPop: false,
        child: Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                const SizedBox(width: 16),
                Flexible(
                  child: Text(
                    label,
                    style: const TextStyle(fontSize: 15, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).then((_) {
      dialogOpen = false;
    }),
  );

  try {
    return await task();
  } finally {
    // 用户自己没法关掉它，这里必须关：否则一个异常就把整页卡在进度框下面
    if (dialogOpen && context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }
  }
}

/// 可以关掉的等待：用于读取、下载这类还没动数据的动作。
///
/// 用户点「关闭」时立刻返回 null，请求本身仍在后台跑完，但结果直接丢弃；
/// 也就是说「不想等了」不会变成「卡住」，也不会在几秒后突然弹出确认面板。
Future<T?> runCancellable<T>(
  BuildContext context,
  String label,
  Future<T> Function() task,
) async {
  final Completer<T?> done = Completer<T?>();
  bool dialogOpen = true;

  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (BuildContext dialogContext) => PopScope(
        canPop: false,
        child: Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                    const SizedBox(width: 16),
                    Flexible(
                      child: Text(
                        label,
                        style: const TextStyle(fontSize: 15, height: 1.4),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextButton(
                  key: const ValueKey<String>('progress-cancel'),
                  onPressed: () {
                    if (!done.isCompleted) done.complete(null);
                    if (dialogOpen) {
                      dialogOpen = false;
                      Navigator.of(context, rootNavigator: true).pop();
                    }
                  },
                  child: const Text('不想等了'),
                ),
              ],
            ),
          ),
        ),
      ),
    ).then((_) {
      dialogOpen = false;
    }),
  );

  unawaited(
    task().then((T value) {
      if (!done.isCompleted) done.complete(value);
    }).catchError((Object error, StackTrace stack) {
      if (!done.isCompleted) done.completeError(error, stack);
    }).whenComplete(() {
      if (dialogOpen && context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }),
  );

  return done.future;
}
