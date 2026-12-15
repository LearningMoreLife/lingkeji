import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../models/coin_pattern.dart';

/// 五钱卦象展示：固定按金、木、水、火、土排列。
///
/// 字面显示五行文字，幕面显示空心圆 ○；用于记录详情、灵课详情等只读场景。
class CoinPatternDisplay extends StatelessWidget {
  const CoinPatternDisplay({
    super.key,
    required this.states,
    this.showLabels = true,
    this.coinSize = 40,
  });

  /// 由 0/1 编码构造完整展示。
  CoinPatternDisplay.pattern(
    String pattern, {
    super.key,
    this.showLabels = true,
    this.coinSize = 40,
  }) : states = statesForPattern(pattern);

  final List<CoinState> states;
  final bool showLabels;
  final double coinSize;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Row(
      children: <Widget>[
        for (int index = 0; index < 5; index++)
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Semantics(
                  label:
                      '${kCoinElements[index]}位：${switch (states[index]) {
                    CoinState.face => kCoinElements[index],
                    CoinState.back => '幕面',
                    CoinState.unset => '未输入',
                  }}',
                  excludeSemantics: true,
                  child: Container(
                    width: coinSize,
                    height: coinSize,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: states[index] == CoinState.face
                          ? colors.primary.withValues(alpha: 0.10)
                          : LingkeSurface.card(colors),
                      border: Border.all(
                        color: states[index] == CoinState.unset
                            ? colors.outlineVariant
                            : colors.primary.withValues(alpha: 0.55),
                        width: 1.4,
                      ),
                    ),
                    child: switch (states[index]) {
                      CoinState.face => Text(
                          kCoinElements[index],
                          style: TextStyle(
                            fontSize: coinSize * 0.42,
                            fontWeight: FontWeight.w600,
                            color: colors.primary,
                            height: 1,
                          ),
                        ),
                      CoinState.back => Text(
                          '○',
                          style: TextStyle(
                            fontSize: coinSize * 0.42,
                            color: colors.onSurface,
                            height: 1,
                          ),
                        ),
                      CoinState.unset => Text(
                          '—',
                          style: TextStyle(
                            fontSize: coinSize * 0.32,
                            color: colors.onSurfaceVariant.withValues(alpha: 0.6),
                            height: 1,
                          ),
                        ),
                    },
                  ),
                ),
                if (showLabels) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    kCoinElements[index],
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontSize: 11,
                        ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
