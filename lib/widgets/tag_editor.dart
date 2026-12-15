import 'package:flutter/material.dart';

import '../data/tag_db.dart';
import '../models/lesson_record.dart';
import '../models/record_tag.dart';
import 'app_card.dart';

/// 手动补录与计数页共用；选择只改表单，关联等保存记录时再提交。
class TagEditor extends StatelessWidget {
  const TagEditor({
    super.key,
    required this.tags,
    required this.onChanged,
    this.source,
    this.enabled = true,
    this.pickerStyle,
  });

  final List<RecordTag> tags;
  final ValueChanged<List<RecordTag>> onChanged;
  final TagSource? source;
  final bool enabled;
  final ButtonStyle? pickerStyle;

  @override
  Widget build(BuildContext context) {
    // 「选择标签」并进标签流里：没有标签时只剩一行按钮，有标签时跟标签同一行，
    // 不再像以前那样按钮独占一行、下面再排一排标签。
    final Widget picker = TextButton.icon(
      onPressed: enabled
          ? () => showTagPicker(
                context,
                source: source ?? TagDb.instance,
                selected: tags,
                onChanged: onChanged,
              )
          : null,
      icon: const Icon(Icons.label_outline, size: 18),
      label: const Text('选择 / 管理标签'),
      // 只压视觉大小，不压触控区：minimumSize 归零、保留默认的 padded 触控目标，
      // 按钮看着紧凑，点起来仍有 40 高（M3 按钮的标准高度），和旁边 48 高的
      // 标签芯片排一行也不别扭。别再设 tapTargetSize: shrinkWrap，那会把可点
      // 高度压到 20，几乎点不中。
      // 自定义表单样式优先；merge 只拿另一方填补未指定的属性。
      style: (pickerStyle ?? const ButtonStyle()).merge(TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: Size.zero,
      )),
    );
    if (tags.isEmpty) {
      return Align(alignment: Alignment.centerLeft, child: picker);
    }
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        for (final RecordTag tag in tags)
          InputChip(
            label: Text(tag.name, overflow: TextOverflow.ellipsis),
            onDeleted: enabled
                ? () => onChanged(tags
                    .where((RecordTag value) => value.id != tag.id)
                    .toList())
                : null,
          ),
        picker,
      ],
    );
  }
}

Future<void> showTagPicker(
  BuildContext context, {
  required TagSource source,
  required List<RecordTag> selected,
  required ValueChanged<List<RecordTag>> onChanged,
  String title = '选择标签',
}) =>
    showDialog<void>(
      context: context,
      builder: (BuildContext context) => _TagPicker(
        source: source,
        selected: selected,
        onChanged: onChanged,
        title: title,
      ),
    );

class _TagPicker extends StatefulWidget {
  const _TagPicker({
    required this.source,
    required this.selected,
    required this.onChanged,
    required this.title,
  });

  final TagSource source;
  final List<RecordTag> selected;
  final ValueChanged<List<RecordTag>> onChanged;
  final String title;

  @override
  State<_TagPicker> createState() => _TagPickerState();
}

class _TagPickerState extends State<_TagPicker> {
  List<RecordTag> tags = <RecordTag>[];
  late final Set<int> selected =
      widget.selected.map((RecordTag tag) => tag.id).toSet();
  bool loading = true;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  void notifySelection() {
    widget.onChanged(
        tags.where((RecordTag tag) => selected.contains(tag.id)).toList());
  }

  Future<void> load() async {
    try {
      final List<RecordTag> loaded = await widget.source.queryAll();
      if (!mounted) return;
      setState(() {
        tags = loaded;
        loading = false;
        error = null;
        selected.retainAll(loaded.map((RecordTag tag) => tag.id));
      });
      notifySelection();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = '读取标签失败，请重试';
      });
    }
  }

  Future<void> editName([RecordTag? tag]) async {
    final String? name = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => _TagNameDialog(initial: tag?.name),
    );
    if (name == null || !mounted) return;
    await change(() async {
      if (tag == null) {
        final RecordTag created = await widget.source.create(name);
        selected.add(created.id);
      } else {
        await widget.source.rename(tag.id, name);
      }
    });
  }

  Future<void> deleteTag(RecordTag tag) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('删除标签「${tag.name}」？'),
        content: const Text('会解除所有记录与此标签的关联，不会删除求课记录。'),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await change(() => widget.source.delete(tag.id));
  }

  Future<void> change(Future<void> Function() action) async {
    setState(() => busy = true);
    try {
      await action();
      await load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e is FormatException ? e.message : '标签修改失败，请重试';
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Text(widget.title),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text('可多选；改名和删除会影响所有使用该标签的记录。'),
                const SizedBox(height: 8),
                if (loading) const LinearProgressIndicator(),
                if (error != null) ...<Widget>[
                  Text(error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                  TextButton(
                      onPressed: busy ? null : load, child: const Text('重试')),
                ],
                if (!loading && tags.isEmpty && error == null)
                  const Text('还没有标签，点下方新建'),
                for (final RecordTag tag in tags)
                  buildTagRow(colors, tag),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
              onPressed: busy || loading ? null : () => editName(),
              child: const Text('新建标签')),
          FilledButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: const Text('完成')),
        ],
      ),
    );
  }

  Widget buildTagRow(ColorScheme colors, RecordTag tag) {
    final bool checked = selected.contains(tag.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: checked ? colors.secondaryContainer : colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: <Widget>[
            Checkbox(
              key: ValueKey<String>('tag-select-${tag.id}'),
              semanticLabel: tag.name,
              value: checked,
              onChanged: busy ? null : (bool? _) => toggleTag(tag.id),
            ),
            Expanded(child: InkWell(
              excludeFromSemantics: true,
              onTap: busy ? null : () => toggleTag(tag.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(tag.name),
              ),
            )),
            IconButton(
              tooltip: '改名 ${tag.name}',
              onPressed: busy ? null : () => editName(tag),
              icon: const Icon(Icons.edit_outlined, size: 20),
            ),
            IconButton(
              tooltip: '删除 ${tag.name}',
              onPressed: busy ? null : () => deleteTag(tag),
              icon: const Icon(Icons.delete_outline, size: 20),
            ),
          ],
        ),
      ),
    );
  }

  void toggleTag(int id) {
    setState(() {
      if (!selected.remove(id)) selected.add(id);
    });
    notifySelection();
  }
}

class _TagNameDialog extends StatefulWidget {
  const _TagNameDialog({this.initial});

  final String? initial;

  @override
  State<_TagNameDialog> createState() => _TagNameDialogState();
}

class _TagNameDialogState extends State<_TagNameDialog> {
  late final TextEditingController controller =
      TextEditingController(text: widget.initial);
  String? error;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.initial == null ? '新建标签' : '标签改名'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: lingkeFieldDecoration(context).copyWith(
            hintText: '标签名称', errorText: error,
          ),
        ),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              try {
                Navigator.pop(context, parseTagName(controller.text));
              } on FormatException catch (e) {
                setState(() => error = e.message);
              }
            },
            child: const Text('确定'),
          ),
        ],
      );
}

/// 多选批量改标签的结果：要加给所有所选记录的，和要从所有所选记录移除的。
class TagBatchChange {
  const TagBatchChange({
    this.add = const <RecordTag>[],
    this.remove = const <RecordTag>[],
  });

  final List<RecordTag> add;
  final List<RecordTag> remove;

  bool get isEmpty => add.isEmpty && remove.isEmpty;
}

/// 批量标签弹窗：勾选＝给所选记录都加上，取消勾选＝从全部移除。
///
/// 一条标签只有部分所选记录有时显示半选（−），右侧写 1/3 让用户看清现状。
/// 点一下先「全部加上」，再点变成「将移除」，再点回到不动它——三态都能到，
/// 不会出现“部分记录有”时永远去不掉的情况。
Future<TagBatchChange?> showTagBatchEditor(
  BuildContext context, {
  required TagSource source,
  required List<LessonRecord> targets,
}) =>
    showDialog<TagBatchChange>(
      context: context,
      builder: (BuildContext context) =>
          _TagBatchEditor(source: source, targets: targets),
    );

class _TagBatchEditor extends StatefulWidget {
  const _TagBatchEditor({required this.source, required this.targets});

  final TagSource source;
  final List<LessonRecord> targets;

  @override
  State<_TagBatchEditor> createState() => _TagBatchEditorState();
}

class _TagBatchEditorState extends State<_TagBatchEditor> {
  List<RecordTag> tags = const <RecordTag>[];
  Map<int, int> counts = const <int, int>{};
  final Set<int> pendingAdd = <int>{};
  final Set<int> pendingRemove = <int>{};
  bool loading = true;
  bool busy = false;
  String? error;

  int get targetCount => widget.targets.length;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final List<RecordTag> loaded = await widget.source.queryAll();
      final Map<int, int> next = <int, int>{
        for (final RecordTag tag in loaded)
          tag.id: widget.targets
              .where((LessonRecord record) =>
                  record.tags.any((RecordTag value) => value.id == tag.id))
              .length,
      };
      if (!mounted) return;
      setState(() {
        tags = loaded;
        counts = next;
        loading = false;
        error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = '读取标签失败，请重试';
      });
    }
  }

  /// true＝所有所选记录都有，false＝都没有，null＝只有部分有
  bool? stateFor(RecordTag tag) {
    if (pendingAdd.contains(tag.id)) return true;
    if (pendingRemove.contains(tag.id)) return false;
    final int count = counts[tag.id] ?? 0;
    if (count == 0) return false;
    if (count >= targetCount) return true;
    return null;
  }

  void toggle(RecordTag tag) {
    setState(() {
      final bool? current = stateFor(tag);
      pendingAdd.remove(tag.id);
      pendingRemove.remove(tag.id);
      if (current == null) {
        // 半选：第一次点表示“全部加上”
        pendingAdd.add(tag.id);
      } else if (current) {
        pendingRemove.add(tag.id);
      } else if ((counts[tag.id] ?? 0) == 0) {
        // 原本一条都没有：在“加上 / 移除”之间切换
        pendingAdd.add(tag.id);
      }
      // 其余情况是从“将移除”再点一下：回到原来的半选，表示这次不动它。
    });
  }

  Future<void> createTag() async {
    final String? name = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => const _TagNameDialog(),
    );
    if (name == null || !mounted) return;
    setState(() => busy = true);
    try {
      final RecordTag created = await widget.source.create(name);
      await load();
      if (mounted) setState(() => pendingAdd.add(created.id));
    } catch (e) {
      if (!mounted) return;
      setState(() =>
          error = e is FormatException ? e.message : '标签修改失败，请重试');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void complete() {
    Navigator.pop(
      context,
      TagBatchChange(
        add: tags.where((RecordTag tag) => pendingAdd.contains(tag.id)).toList(),
        remove: tags
            .where((RecordTag tag) => pendingRemove.contains(tag.id))
            .toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: const Text('批量标签'),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('已选 $targetCount 条记录；勾选＝给全部加上，取消勾选＝从全部移除。'),
                const SizedBox(height: 8),
                if (loading) const LinearProgressIndicator(),
                if (error != null) ...<Widget>[
                  Text(error!, style: TextStyle(color: colors.error)),
                  TextButton(
                      onPressed: busy ? null : load, child: const Text('重试')),
                ],
                if (!loading && tags.isEmpty && error == null)
                  const Text('还没有标签，点下方新建'),
                for (final RecordTag tag in tags) buildTagRow(colors, tag),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
              onPressed: busy || loading ? null : createTag,
              child: const Text('新建标签')),
          FilledButton(
              onPressed: busy ? null : complete, child: const Text('完成')),
        ],
      ),
    );
  }

  Widget buildTagRow(ColorScheme colors, RecordTag tag) {
    final int count = counts[tag.id] ?? 0;
    final bool willAdd = pendingAdd.contains(tag.id);
    final bool willRemove = pendingRemove.contains(tag.id);
    // 将移除的行用淡红底，别让批量删除标签看起来像一次普通勾选。
    final Color background = willRemove
        ? Color.alphaBlend(colors.error.withValues(alpha: 0.08), colors.surface)
        : willAdd
            ? colors.secondaryContainer
            : colors.surfaceContainerLow;
    final TextStyle small =
        TextStyle(fontSize: 12, color: colors.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: <Widget>[
            Checkbox(
              key: ValueKey<String>('tag-batch-${tag.id}'),
              semanticLabel: tag.name,
              tristate: true,
              value: stateFor(tag),
              onChanged: busy ? null : (bool? _) => toggle(tag),
            ),
            Expanded(
              child: InkWell(
                excludeFromSemantics: true,
                onTap: busy ? null : () => toggle(tag),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(tag.name),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text('$count/$targetCount', style: small),
                  if (willAdd || willRemove)
                    Text(
                      willAdd ? '将加上' : '将移除',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: willRemove ? colors.error : colors.primary,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
