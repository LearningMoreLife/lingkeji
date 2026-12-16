/// 文殊占筮法的六字双骰：文殊心咒「阿 Ra 巴 匝 那 德」六个音节。
///
/// 索引 0–5 同时对应六个方位：下、东、北、西、南、上。
/// 两枚骰子（佛父黄、佛母白）各掷一次，得到两位编码 `00`–`55`，
/// 共 6 × 6 = 36 种卦象。
library;

/// 六个音节的藏文写法。
const List<String> kSixSyllables = <String>['ཨ', 'ར', 'པ', 'ཙ', 'ན', 'དྷིཿ'];

/// 六个音节的中文音译。
const List<String> kSixSyllableNames = <String>['阿', 'Ra', '巴', '匝', '那', '德'];

/// 六个音节对应的方位：下、东、北、西、南、上。
const List<String> kSixDirections = <String>['下', '东', '北', '西', '南', '上'];

/// 两个骰面（0–5）组成两位卦象编码；任一未选时返回空串。
String dicePairPattern(int? father, int? mother) {
  if (father == null || mother == null) return '';
  return '$father$mother';
}

/// 是否为合法的双骰卦象编码（两位 0–5）。
bool isValidDicePairPattern(String pattern) {
  return RegExp(r'^[0-5]{2}$').hasMatch(pattern);
}

/// 解析双骰编码为 [佛父, 佛母]；非法时返回 null。
List<int>? parseDicePairPattern(String pattern) {
  if (!isValidDicePairPattern(pattern)) return null;
  return <int>[
    int.parse(pattern[0]),
    int.parse(pattern[1]),
  ];
}

/// 两位编码对应的方位组合名，如 `01` → 「下东」。
String diceDirectionLabel(String pattern) {
  final List<int>? pair = parseDicePairPattern(pattern);
  if (pair == null) return '';
  return '${kSixDirections[pair[0]]}${kSixDirections[pair[1]]}';
}

/// 两位编码对应的藏文音节组合，如 `01` → 「ཨ་ར」。
String diceMantraLabel(String pattern) {
  final List<int>? pair = parseDicePairPattern(pattern);
  if (pair == null) return '';
  return '${kSixSyllables[pair[0]]} · ${kSixSyllables[pair[1]]}';
}

/// 第 [index] 个骰面对应的完整文字，如「ཨ 阿 · 下」。
String diceFaceLabel(int index) {
  return '${kSixSyllables[index]} ${kSixSyllableNames[index]} · '
      '${kSixDirections[index]}';
}