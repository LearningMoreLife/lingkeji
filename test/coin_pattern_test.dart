import 'package:flutter_test/flutter_test.dart';
import 'package:guanyin_lingke/models/coin_pattern.dart';

void main() {
  test('全部无字面是有效编码，未输入不算完整', () {
    const List<CoinState> allBack = <CoinState>[
      CoinState.back,
      CoinState.back,
      CoinState.back,
      CoinState.back,
      CoinState.back,
    ];
    expect(patternForStates(kUnsetCoins), isNull);
    expect(patternForStates(allBack), '00000');
    expect(statesForPattern('00000'), allBack);
  });

  test('部分输入不产生完整编码', () {
    final List<CoinState> states = toggleCoinState(kUnsetCoins, 0);
    expect(states[0], CoinState.face);
    expect(patternForStates(states), isNull);
  });

  test('单个位置按 未输入 → 字面 → 幕面 → 未输入 循环', () {
    List<CoinState> states = toggleCoinState(kUnsetCoins, 2);
    expect(states[2], CoinState.face);
    states = toggleCoinState(states, 2);
    expect(states[2], CoinState.back);
    states = toggleCoinState(states, 2);
    expect(states[2], CoinState.unset);
  });

  test('编码与显示文本', () {
    expect(patternForStates(statesForPattern('10101')), '10101');
    expect(formatPatternText('10101'), '金 ○ 水 ○ 土');
    expect(formatPatternText('11111'), '金 木 水 火 土');
    expect(formatPatternText('00000'), '○ ○ ○ ○ ○');
    expect(() => statesForPattern('10201'), throwsArgumentError);
    expect(() => statesForPattern('1010'), throwsArgumentError);
  });
}
