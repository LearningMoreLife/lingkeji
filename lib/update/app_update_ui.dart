import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_update_config.dart';
import 'app_update_downloader.dart';
import 'app_update_installer.dart';
import 'app_update_service.dart';
import 'app_update_store.dart';

/// 用户在更新弹窗里的选择
enum _UpdateChoice { update, later, skip }

/// 这一版「已经问过安装」的 versionCode。
///
/// 只在内存里：每次冷启动重置一次。用来避免用户切出去再回来就被同一个弹窗
/// 再问一遍；而失败、去开权限之后会清掉，好让用户回来能接着装。
int? _pendingPromptedCode;

/// 设置页里点「检查更新」走这条：用户主动发起的，什么结果都得给个回话。
Future<void> runUpdateCheck(
  BuildContext context, {
  required bool fromSettings,
}) async {
  final UpdateCheck check =
      await UpdateService.instance.check(force: fromSettings);
  if (!context.mounted) return;

  switch (check.status) {
    case UpdateCheckStatus.available:
      UpdateService.pendingNotice.value = null;
      await _showAvailable(context, check.info!, allowSkip: false);
      break;
    case UpdateCheckStatus.upToDate:
      if (fromSettings) _toast(context, '当前已经是最新版本');
      break;
    case UpdateCheckStatus.failed:
      if (fromSettings) _toast(context, '暂时连不上更新服务器，请稍后再试');
      break;
    case UpdateCheckStatus.notConfigured:
      if (fromSettings) _toast(context, '尚未配置更新源，暂时无法检查更新');
      break;
    case UpdateCheckStatus.throttled:
      // 自动检查被节流是正常情况，不出声
      break;
  }
}

/// 启动时的自动检查：安静地查，查到新版本再弹窗。
///
/// 只在用户停在首页时弹：他可能正在计数，也可能正在看记录，这时候弹一个
/// 更新框很破坏体验。弹不了就把消息挂到设置页的入口上，等他自己进来。
Future<void> autoCheckForUpdate(BuildContext context) async {
  final UpdateService service = UpdateService.instance;
  if (service.isTestEnvironment) return;

  await service.sweepOnLaunch();
  final UpdateCheck check = await service.check();
  if (!context.mounted) return;
  if (check.status != UpdateCheckStatus.available) return;

  final UpdateInfo info = check.info!;
  if (await UpdateStore.instance.skippedCode() == info.artifact.code) {
    // 用户明确说过这个版本先不要，那就只在设置页留个标记
    UpdateService.pendingNotice.value = info;
    return;
  }
  if (!context.mounted) return;
  if (!(ModalRoute.of(context)?.isCurrent ?? false)) {
    UpdateService.pendingNotice.value = info;
    return;
  }
  await _showAvailable(context, info, allowSkip: true);
}

/// 上次下好但没装的包：回到 App 时问一句。
Future<void> promptPendingInstall(BuildContext context) async {
  final UpdateService service = UpdateService.instance;
  if (service.isTestEnvironment) return;

  final PendingInstall? pending = await service.pendingInstall();
  if (pending == null || !context.mounted) return;
  if (_pendingPromptedCode == pending.code) return;
  if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
  _pendingPromptedCode = pending.code;

  final bool? install = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: Text(
        pending.version.isEmpty ? '新版本已下载' : '新版本 v${pending.version} 已下载',
      ),
      content: const Text('下载已经完成，点「安装」交给系统装上去，记录和数据都会保留。'),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('稍后'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('安装'),
        ),
      ],
    ),
  );
  if (install != true || !context.mounted) return;
  await promptInstallApk(context, pending.file);
}

Future<void> _showAvailable(
  BuildContext context,
  UpdateInfo info, {
  required bool allowSkip,
}) async {
  final _UpdateChoice? choice = await showDialog<_UpdateChoice>(
    context: context,
    builder: (BuildContext dialogContext) => _UpdateDialog(
      info: info,
      allowSkip: allowSkip,
    ),
  );
  if (choice == null || !context.mounted) return;

  switch (choice) {
    case _UpdateChoice.update:
      await startDownload(context, info);
      break;
    case _UpdateChoice.skip:
      await UpdateStore.instance.setSkippedCode(info.artifact.code);
      if (!context.mounted) return;
      _toast(context, '这个版本不再提示，下次出新版本时还会提醒');
      break;
    case _UpdateChoice.later:
      break;
  }
}

/// 开始下载：先问一次通知权限，再进下载页。
Future<void> startDownload(BuildContext context, UpdateInfo update) async {
  // 通知权限只在真的开始下载时问，理由最充分（下载完成时告诉你），
  // 而且只问一次。用户拒绝也不影响安装，最多是切出去以后要自己回来。
  if (!await UpdateInstaller.canNotify() &&
      !await UpdateStore.instance.notifyAsked()) {
    await UpdateStore.instance.setNotifyAsked();
    await UpdateInstaller.requestNotificationPermission();
  }
  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (BuildContext context) => UpdateDownloadPage(update: update),
    ),
  );
}

/// 把下载好的包交给系统安装，顺手处理权限和「装不上」这两种情况。
Future<void> promptInstallApk(BuildContext context, File apk) async {
  if (!await UpdateInstaller.canInstall()) {
    if (!context.mounted) return;
    await _showPermissionDialog(context);
    return;
  }

  final InstallResult result = await UpdateService.instance.install(apk);
  if (!context.mounted) return;
  switch (result) {
    case InstallResult.ok:
      // 系统安装界面已经起来了，进程随时会被杀掉，这里什么都不用做
      break;
    case InstallResult.noPermission:
      await _showPermissionDialog(context);
      break;
    case InstallResult.noHandler:
    case InstallResult.failed:
      _pendingPromptedCode = null;
      await _showInstallFailedDialog(context);
      break;
  }
}

Future<void> _showPermissionDialog(BuildContext context) async {
  final bool? go = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('还需要一步'),
      content: const Text(
        '安卓要求先在系统设置里允许「观音灵课」安装其他应用。\n\n'
        '打开开关后回到这里，再点一次「安装」就好。',
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('去设置'),
        ),
      ],
    ),
  );
  if (go != true) return;
  // 从设置回来时要能再次提示，否则用户开了权限却找不到安装入口
  _pendingPromptedCode = null;
  await UpdateInstaller.openInstallSettings();
}

Future<void> _showInstallFailedDialog(BuildContext context) async {
  final bool? openPage = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('安装没有开始'),
      content: const Text(
        '如果系统提示「签名不一致」或「应用未安装」，说明这个手机上装着一个'
        '不同签名的旧版本。\n\n'
        '请先在设置里导出数据，再卸载旧版重新安装。',
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('知道了'),
        ),
        if (kDownloadPageUrl.isNotEmpty)
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('打开下载页'),
          ),
      ],
    ),
  );
  if (openPage == true && kDownloadPageUrl.isNotEmpty) {
    await openDownloadPage();
  }
}

/// 设置页那个兜底入口：清单主备全挂时，用户还能自己去下载。
///
/// 落地页比发版列表更好用：它只摆最新版本，还能按当前手机挑安装包。
Future<void> openDownloadPage() async {
  if (kDownloadPageUrl.isEmpty) return;
  try {
    await launchUrl(
      Uri.parse(kDownloadPageUrl),
      mode: LaunchMode.externalApplication,
    );
  } catch (e) {
    debugPrint('打开下载页失败：$e');
  }
}

/// 下载页：进度、取消、装。
class UpdateDownloadPage extends StatefulWidget {
  const UpdateDownloadPage({super.key, required this.update});

  final UpdateInfo update;

  @override
  State<UpdateDownloadPage> createState() => _UpdateDownloadPageState();
}

class _UpdateDownloadPageState extends State<UpdateDownloadPage> {
  int received = 0;
  int total = 0;
  bool finished = false;
  bool cancelled = false;
  bool installing = false;
  String? error;
  File? apk;

  /// 进度每来一块就 setState 一次会被刷爆，按时间节流一下
  int lastPaint = 0;

  @override
  void initState() {
    super.initState();
    total = widget.update.artifact.size;
    _start();
  }

  @override
  void dispose() {
    // 退出这个页面等于取消下载：循环下一次检查就停，半截文件留着下次续传。
    // 按 Home 键不会走到这里——那种情况下载继续，下完发通知。
    cancelled = true;
    super.dispose();
  }

  Future<void> _start() async {
    try {
      final File file = await UpdateService.instance.download(
        widget.update,
        onProgress: _onProgress,
        isCancelled: () => cancelled,
      );
      if (!mounted) return;
      setState(() {
        apk = file;
        finished = true;
        received = total;
      });
      await _afterDownload(file);
    } on UpdateCancelled {
      // 用户自己退的，不用提示
    } catch (e) {
      debugPrint('下载更新包失败：$e');
      if (!mounted) return;
      setState(() {
        error = '下载没有完成，请检查网络后重试';
      });
    }
  }

  /// 失败后重来一次。半截文件会被 `UpdateDownloader` 自动接上续传，
  /// 所以这里只把界面拨回「下载中」，不用清任何文件。
  void _retry() {
    setState(() {
      error = null;
      received = 0;
      total = widget.update.artifact.size;
    });
    _start();
  }

  void _onProgress(int receivedBytes, int totalBytes) {
    if (!mounted) return;
    final int now = DateTime.now().millisecondsSinceEpoch;
    final bool done = totalBytes > 0 && receivedBytes >= totalBytes;
    if (!done && now - lastPaint < 200) return;
    lastPaint = now;
    setState(() {
      received = receivedBytes;
      total = totalBytes;
    });
  }

  Future<void> _afterDownload(File file) async {
    // 切到别的应用去了：系统不允许后台拉起安装页，只能发通知让用户点回来
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      await UpdateInstaller.notifyDownloaded(
        version: widget.update.version,
        path: file.path,
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      installing = true;
    });
    await promptInstallApk(context, file);
    if (!mounted) return;
    setState(() {
      installing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final double progress =
        total > 0 ? (received / total).clamp(0.0, 1.0).toDouble() : 0.0;

    return Scaffold(
      appBar: AppBar(title: Text('更新到 v${widget.update.version}')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Icon(
                finished ? Icons.check_circle_outline : Icons.system_update_alt,
                size: 56,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 20),
              Text(
                _headline(),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _subline(),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 28),
              if (!finished && error == null) ...<Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: total > 0 ? progress : null,
                    minHeight: 8,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  total > 0
                      ? '${formatBytes(received)} / ${formatBytes(total)}'
                      : formatBytes(received),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
              const Spacer(),
              if (!finished && error == null)
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消下载'),
                ),
              if (finished)
                FilledButton(
                  onPressed: installing || apk == null
                      ? null
                      : () async {
                          setState(() {
                            installing = true;
                          });
                          await promptInstallApk(context, apk!);
                          if (!mounted) return;
                          setState(() {
                            installing = false;
                          });
                        },
                  child: const Text('安装'),
                ),
              if (error != null) ...<Widget>[
                FilledButton(
                  onPressed: _retry,
                  child: const Text('重试'),
                ),
                if (kDownloadPageUrl.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  const OutlinedButton(
                    onPressed: openDownloadPage,
                    child: Text('在浏览器打开下载页'),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _headline() {
    if (error != null) return '下载没有完成';
    if (finished) return '下载完成';
    return '正在下载新版本';
  }

  String _subline() {
    if (error != null) return error!;
    if (finished) {
      return '安装过程中应用会自动关闭，记录和数据都不会丢。';
    }
    return '安装包 ${formatBytes(widget.update.artifact.size)}，'
        '下载完由系统安装，记录和数据都会保留。';
  }
}

/// 发现新版本时的弹窗：说明可滚动，按钮固定。
class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog({required this.info, required this.allowSkip});

  final UpdateInfo info;
  final bool allowSkip;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<NoteLine> notes = parseNotes(info.manifest.notes);
    return AlertDialog(
      title: Text('发现新版本 v${info.version}'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 340),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '安装包 ${formatBytes(info.artifact.size)}，下载完由系统安装，'
                '记录和数据都会保留。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.6,
                ),
              ),
              if (notes.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                UpdateNotesView(lines: notes),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(_UpdateChoice.later),
          child: const Text('稍后'),
        ),
        if (allowSkip)
          TextButton(
            onPressed: () => Navigator.of(context).pop(_UpdateChoice.skip),
            child: const Text('跳过此版本'),
          ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_UpdateChoice.update),
          child: const Text('更新'),
        ),
      ],
    );
  }
}

/// 更新说明里一行的类型：章节标题、列表项、普通正文。
enum NoteLineKind { heading, bullet, paragraph }

/// 从 release notes 的 Markdown 里拆出的一行。
///
/// 保留 [kind]，渲染时才能给标题单独加粗、上色，而不是全靠一段纯文本。
class NoteLine {
  const NoteLine(this.kind, this.text);

  final NoteLineKind kind;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is NoteLine && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);

  @override
  String toString() => 'NoteLine(${kind.name}, $text)';
}

/// 把 release-notes 里的 Markdown 收拾成「带类型的一行行文字」。
///
/// 不为这点文案引一个 Markdown 渲染库：更新说明真正用到的只有标题、列表
/// 和加粗，把符号去掉就够了。空行不保留：留白由渲染时按行的类型决定，
/// 这样标题和列表之间就不会再空出一大块。
List<NoteLine> parseNotes(String markdown) {
  final List<NoteLine> lines = <NoteLine>[];
  for (final String raw in markdown.split('\n')) {
    final String line = raw.trim();
    if (line.isEmpty) continue;

    final NoteLineKind kind;
    String text;
    if (line.startsWith('#')) {
      kind = NoteLineKind.heading;
      text = line.replaceFirst(RegExp(r'^#+\s*'), '');
    } else if (line.startsWith('- ') || line.startsWith('* ')) {
      kind = NoteLineKind.bullet;
      text = line.substring(2);
    } else {
      kind = NoteLineKind.paragraph;
      text = line;
    }

    text = text.replaceAll('**', '').replaceAll('`', '').trim();
    if (text.isEmpty) continue;
    lines.add(NoteLine(kind, text));
  }
  return lines;
}

/// 按行的类型渲染更新说明：标题加粗、放大、用主题色；列表和正文保持正文
/// 样式，行与行之间只留紧凑的间距。
class UpdateNotesView extends StatelessWidget {
  const UpdateNotesView({super.key, required this.lines});

  final List<NoteLine> lines;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle? body = theme.textTheme.bodyMedium?.copyWith(height: 1.5);
    final TextStyle? heading = theme.textTheme.bodyLarge?.copyWith(
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.primary,
      height: 1.35,
    );

    final List<Widget> widgets = <Widget>[];
    for (int i = 0; i < lines.length; i++) {
      final NoteLine line = lines[i];
      final bool first = i == 0;
      switch (line.kind) {
        case NoteLineKind.heading:
          widgets.add(Padding(
            padding: EdgeInsets.only(top: first ? 0 : 12, bottom: 2),
            child: Text(line.text, style: heading),
          ));
          break;
        case NoteLineKind.bullet:
          widgets.add(Padding(
            padding: EdgeInsets.only(top: first ? 0 : 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: 14,
                  child: Text('•', style: body),
                ),
                Expanded(child: Text(line.text, style: body)),
              ],
            ),
          ));
          break;
        case NoteLineKind.paragraph:
          widgets.add(Padding(
            padding: EdgeInsets.only(top: first ? 0 : 6),
            child: Text(line.text, style: body),
          ));
          break;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: widgets,
    );
  }
}

/// 19.5 MB / 812 KB / 0 B
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '$bytes B';
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
