import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../models/coin_pattern.dart';

/// 五钱卦象输入组件：新增记录与灵课查阅共用。
///
/// 每个位置独立点按切换：未输入 → 字面 → 幕面 → 未输入。
/// 未输入用虚线空圆表示，幕面用空心圆 ○ 表示，两者严格区分。
/// 不使用随机数，也不提供任何模拟投币交互。
class CoinPatternInput extends StatefulWidget {
  const CoinPatternInput({
    super.key,
    required this.values,
    required this.onChanged,
    this.showReset = true,
    this.enabled = true,
  });

  final List<CoinState> values;
  final ValueChanged<List<CoinState>> onChanged;
  final bool showReset;
  final bool enabled;

  @override
  State<CoinPatternInput> createState() => _CoinPatternInputState();
}

class _CoinPatternInputState extends State<CoinPatternInput> {
  late List<CoinState> _values = List<CoinState>.of(widget.values);

  @override
  void didUpdateWidget(covariant CoinPatternInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(widget.values, oldWidget.values)) {
      _values = List<CoinState>.of(widget.values);
    }
  }

  void _toggle(int index) {
    if (!widget.enabled) return;
    final List<CoinState> next = toggleCoinState(_values, index);
    setState(() => _values = next);
    widget.onChanged(next);
  }

  void _reset() {
    if (!widget.enabled) return;
    setState(() => _values = kUnsetCoins);
    widget.onChanged(kUnsetCoins);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            for (int index = 0; index < 5; index++)
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Semantics(
                      button: true,
                      label:
                          '${kCoinElements[index]}位，${switch (_values[index]) {
                        CoinState.unset => '未输入',
                        CoinState.face => '字面',
                        CoinState.back => '幕面',
                      }}，点按切换',
                      excludeSemantics: true,
                      child: InkResponse(
                        key: ValueKey<String>('coin-slot-$index'),
                        onTap: widget.enabled ? () => _toggle(index) : null,
                        radius: 30,
                        child: _CoinCircle(
                          state: _values[index],
                          element: kCoinElements[index],
                          colors: colors,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      kCoinElements[index],
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '点按循环：未输入 → 字面 → 幕面（○）',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            if (widget.showReset)
              TextButton(
                key: const ValueKey<String>('coin-reset'),
                onPressed: widget.enabled &&
                        _values.any((CoinState s) => s != CoinState.unset)
                    ? _reset
                    : null,
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('重置'),
              ),
          ],
        ),
      ],
    );
  }
}

class _CoinCircle extends StatelessWidget {
  const _CoinCircle({
    required this.state,
    required this.element,
    required this.colors,
  });

  final CoinState state;
  final String element;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    if (state == CoinState.unset) {
      return SizedBox(
        width: 48,
        height: 48,
        child: CustomPaint(
          painter: _DashedCirclePainter(color: colors.outline),
          child: Center(
            child: Text(
              '—',
              style: TextStyle(
                fontSize: 14,
                color: colors.onSurfaceVariant.withValues(alpha: 0.65),
                height: 1,
              ),
            ),
          ),
        ),
      );
    }
    return Container(
      width: 48,
      height: 48,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: state == CoinState.face
            ? colors.primary.withValues(alpha: 0.12)
            : LingkeSurface.card(colors),
        border: Border.all(color: colors.primary, width: 1.6),
      ),
      child: Text(
        state == CoinState.face ? element : '○',
        style: TextStyle(
          fontSize: 20,
          fontWeight: state == CoinState.face ? FontWeight.w600 : FontWeight.normal,
          color: state == CoinState.face ? colors.primary : colors.onSurface,
          height: 1,
        ),
      ),
    );
  }
}

class _DashedCirclePainter extends CustomPainter {
  const _DashedCirclePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final Rect rect = Offset.zero & size;
    final Path path = Path()..addOval(rect.deflate(1));
    const double dash = 4;
    const double gap = 3.5;
    for (final PathMetric metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final double next = math.min(distance + dash, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedCirclePainter oldDelegate) =>
      oldDelegate.color != color;
}
