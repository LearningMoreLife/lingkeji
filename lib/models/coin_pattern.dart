/// 五个位置固定按照金、木、水、火、土排列。
const List<String> kCoinElements = <String>['金', '木', '水', '火', '土'];

/// 单个位置的状态。
///
/// 未输入和全部无字面（00000，第三十二课绝迹卦）必须严格区分。
enum CoinState {
  /// 尚未输入
  unset,

  /// 字面：显示对应的五行文字，编码为 1
  face,

  /// 幕面：显示空心圆 ○，编码为 0
  back,
}

const List<CoinState> kUnsetCoins = <CoinState>[
  CoinState.unset,
  CoinState.unset,
  CoinState.unset,
  CoinState.unset,
  CoinState.unset,
];

/// 未输入位置按 [index] 循环切换：未输入 → 字面 → 幕面 → 未输入。
List<CoinState> toggleCoinState(List<CoinState> states, int index) {
  final List<CoinState> next = List<CoinState>.of(states);
  next[index] = switch (next[index]) {
    CoinState.unset => CoinState.face,
    CoinState.face => CoinState.back,
    CoinState.back => CoinState.unset,
  };
  return next;
}

/// 五个位置全部确定时返回 5 位 0/1 编码，否则返回 null。
String? patternForStates(List<CoinState> states) {
  if (states.length != kCoinElements.length) return null;
  if (states.any((CoinState state) => state == CoinState.unset)) return null;
  return states
      .map((CoinState state) => state == CoinState.face ? '1' : '0')
      .join();
}

/// 把合法 0/1 编码还原成五个位置的状态。
List<CoinState> statesForPattern(String pattern) {
  if (pattern.length != kCoinElements.length ||
      pattern.contains(RegExp(r'[^01]'))) {
    throw ArgumentError.value(pattern, 'pattern', '应为 5 位 0/1 编码');
  }
  return pattern
      .split('')
      .map((String bit) => bit == '1' ? CoinState.face : CoinState.back)
      .toList(growable: false);
}

/// 例如 `金 ○ 水 ○ 土`。
String formatPatternText(String pattern) {
  final List<CoinState> states = statesForPattern(pattern);
  return List<String>.generate(
    kCoinElements.length,
    (int index) =>
        states[index] == CoinState.face ? kCoinElements[index] : '○',
  ).join(' ');
}
