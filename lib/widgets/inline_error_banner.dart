import 'package:flutter/material.dart';

/// 非阻断的读取失败条：说明失败事实，右侧给一个重试入口。
///
/// 手里还有旧数据时用它，不要把整页盖住；一条数据都没有时，由页面自己
/// 决定要不要整页报错。颜色取主题的 errorContainer，深浅色都能看清。
class InlineErrorBanner extends StatelessWidget {
  const InlineErrorBanner({
    super.key,
    required this.message,
    this.onRetry,
    this.compact = false,
  });

  final String message;

  /// 为空时只显示说明，不给按钮（例如保存校验的错误条）。
  final VoidCallback? onRetry;

  /// 放在卡片或列表顶部时用紧凑一点的内边距。
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 9 : 12,
          vertical: compact ? 6 : 9,
        ),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.error_outline,
              size: compact ? 16 : 18,
              color: scheme.onErrorContainer,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: compact ? 12 : 13,
                  height: 1.35,
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
            if (onRetry != null) ...<Widget>[
              const SizedBox(width: 6),
              TextButton(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  foregroundColor: scheme.onErrorContainer,
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('重试'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
