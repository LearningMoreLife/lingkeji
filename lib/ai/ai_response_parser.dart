/// AI 返回正文的最小结构：一个分区下面是段落、无序列表或编号列表。
enum AiBlockKind { paragraph, bullet, numbered }

class AiBlock {
  const AiBlock(this.kind, this.text);

  final AiBlockKind kind;
  final String text;
}

class AiSection {
  const AiSection({required this.title, required this.blocks});

  /// 二级标题；模型没按格式输出标题时为空串。
  final String title;
  final List<AiBlock> blocks;
}

final RegExp _headingPattern = RegExp(r'^#{1,4}\s+(.+)$');
final RegExp _hashOnlyPattern = RegExp(r'^#+$');
final RegExp _bulletPattern = RegExp(r'^[-*•·]\s*(.+)$');
final RegExp _numberedPattern = RegExp(r'^\d+\s*[.、)）]\s*(.+)$');

/// 去掉模型偶尔自带的 Markdown 行内标记，避免界面上出现 `**` 之类的符号。
String cleanAiInlineMarkdown(String text) {
  return text
      .replaceAll('**', '')
      .replaceAll('__', '')
      .replaceAll('`', '')
      .trim();
}

/// 把模型返回的 Markdown 文本解析成分区 + 段落/列表。
///
/// 流式生成期间可以对半截文本反复调用：还没写完的行也按段落显示，不报错。
List<AiSection> parseAiResponse(String raw) {
  final List<AiSection> sections = <AiSection>[];
  String title = '';
  List<AiBlock> blocks = <AiBlock>[];

  void flush() {
    if (title.isEmpty && blocks.isEmpty) return;
    sections.add(
      AiSection(title: title, blocks: List<AiBlock>.unmodifiable(blocks)),
    );
  }

  final List<String> lines =
      raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  for (final String rawLine in lines) {
    final String line = rawLine.trim();
    if (line.isEmpty) continue;
    if (_hashOnlyPattern.hasMatch(line)) continue;

    final RegExpMatch? heading = _headingPattern.firstMatch(line);
    if (heading != null) {
      flush();
      title = cleanAiInlineMarkdown(
        heading.group(1)!.replaceAll(RegExp(r'#+$'), ''),
      );
      blocks = <AiBlock>[];
      continue;
    }

    final RegExpMatch? bullet = _bulletPattern.firstMatch(line);
    if (bullet != null) {
      blocks.add(AiBlock(AiBlockKind.bullet, cleanAiInlineMarkdown(bullet.group(1)!)));
      continue;
    }

    final RegExpMatch? numbered = _numberedPattern.firstMatch(line);
    if (numbered != null) {
      blocks.add(
        AiBlock(AiBlockKind.numbered, cleanAiInlineMarkdown(numbered.group(1)!)),
      );
      continue;
    }

    final String text = cleanAiInlineMarkdown(line);
    if (text.isEmpty) continue;
    blocks.add(AiBlock(AiBlockKind.paragraph, text));
  }
  flush();
  return sections;
}