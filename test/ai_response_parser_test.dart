import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/ai/ai_response_parser.dart';

void main() {
  test('解析三段固定结构：标题、段落、无序列表与编号列表', () {
    const String raw = '''
## 卦意直解
这一课讲的是**得禄**，所求之事有望推进。
不必急于一时。

## 关键提示
- 宜：稳中求进
- 忌：四处张扬
- 时机：入秋之后

## 行动建议
1. 先把简历和作品整理好。
2. 找两位信得过的前辈聊一聊。
''';
    final List<AiSection> sections = parseAiResponse(raw);
    expect(sections.length, 3);
    expect(sections[0].title, '卦意直解');
    expect(sections[0].blocks.length, 2);
    expect(sections[0].blocks[0].kind, AiBlockKind.paragraph);
    expect(sections[0].blocks[0].text, '这一课讲的是得禄，所求之事有望推进。');
    expect(sections[0].blocks[1].text, '不必急于一时。');

    expect(sections[1].title, '关键提示');
    expect(
      sections[1].blocks.map((AiBlock b) => b.kind).toSet(),
      <AiBlockKind>{AiBlockKind.bullet},
    );
    expect(sections[1].blocks.map((AiBlock b) => b.text).toList(), <String>[
      '宜：稳中求进',
      '忌：四处张扬',
      '时机：入秋之后',
    ]);

    expect(sections[2].title, '行动建议');
    expect(
      sections[2].blocks.map((AiBlock b) => b.kind).toSet(),
      <AiBlockKind>{AiBlockKind.numbered},
    );
    expect(sections[2].blocks[0].text, '先把简历和作品整理好。');
    expect(sections[2].blocks[1].text, '找两位信得过的前辈聊一聊。');
  });

  test('容忍不同级别的标题、编号写法与行内标记', () {
    const String raw = '''
# 卦意直解
此卦主`平稳`。
### 关键提示
* 宜守旧
2、多听少说
''';
    final List<AiSection> sections = parseAiResponse(raw);
    expect(sections.length, 2);
    expect(sections[0].title, '卦意直解');
    expect(sections[0].blocks.single.text, '此卦主平稳。');
    expect(sections[1].title, '关键提示');
    expect(sections[1].blocks[0].kind, AiBlockKind.bullet);
    expect(sections[1].blocks[1].kind, AiBlockKind.numbered);
    expect(sections[1].blocks[1].text, '多听少说');
  });

  test('模型没按格式输出标题时整段按段落返回', () {
    const String raw = '这一课整体顺利，\n\n只是不宜冒进。';
    final List<AiSection> sections = parseAiResponse(raw);
    expect(sections.length, 1);
    expect(sections[0].title, '');
    expect(sections[0].blocks.length, 2);
    expect(sections[0].blocks.every((AiBlock b) => b.kind == AiBlockKind.paragraph), isTrue);
  });

  test('流式半截文本也能解析，空串返回空列表', () {
    expect(parseAiResponse(''), isEmpty);
    expect(parseAiResponse('   \n\n'), isEmpty);
    final List<AiSection> partial = parseAiResponse('## 卦意\n正在写');
    expect(partial.length, 1);
    expect(partial.single.title, '卦意');
    expect(partial.single.blocks.single.text, '正在写');
    // 刚写到标题符号、内容还没来时不崩
    expect(parseAiResponse('##'), isEmpty);
    expect(parseAiResponse('## '), isEmpty);
  });
}