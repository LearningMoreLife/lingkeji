import 'package:flutter/material.dart';

import '../data/backup_settings.dart';
import '../data/webdav_client.dart';

/// WebDAV 设置页：填服务器地址、账号、密码和备份目录。
///
/// 进出都在备份页里：保存成功退回上一页并带 `true`，备份页据此重读配置。
/// 「测试连接」的结果留在页面内，不用 SnackBar 顶掉：用户还要对照着改字段，
/// 一句话留在原地才方便边看边改。
class WebDavSettingsPage extends StatefulWidget {
  const WebDavSettingsPage({
    super.key,
    required this.initialSettings,
    this.saveSettings,
    this.clearSettings,
    this.clientFactory,
    this.autoBackupStore,
  });

  /// 打开页面时回填的配置
  final BackupSettings initialSettings;

  /// 保存配置；测试里换成捕获参数的假实现
  final Future<void> Function(BackupSettings settings)? saveSettings;

  /// 清空配置；测试里换成捕获参数的假实现
  final Future<void> Function()? clearSettings;

  /// 造一个只用一次的客户端做连接测试；测试里换成假实现
  final WebDavApi Function(BackupSettings settings)? clientFactory;

  /// 移除配置时要顺手关掉云端自动备份
  final AutoBackupStore? autoBackupStore;

  @override
  State<WebDavSettingsPage> createState() => _WebDavSettingsPageState();
}

class _WebDavSettingsPageState extends State<WebDavSettingsPage> {
  /// 一键填坚果云：真正要记的只是那串地址，别把字段结构改成「预设/自定义」两套状态
  static const String _jianguoYunUrl = 'https://dav.jianguoyun.com/dav/';

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _urlController;
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  late final TextEditingController _directoryController;

  /// 填完地址把光标送到用户名：下一步就是填坚果云的账号
  final FocusNode _usernameFocus = FocusNode();

  /// 密码默认遮住：设置页常在别人面前打开
  bool _obscurePassword = true;

  bool _saving = false;
  bool _testing = false;
  bool _removing = false;

  /// null 表示还没测过；true 成功，false 失败
  bool? _testOk;
  String? _testError;

  /// 表单改过没有：离开时要问一句，别让用户白填一长串地址
  bool get _isDirty {
    final BackupSettings initial = widget.initialSettings;
    return _urlController.text.trim() != initial.serverUrl.trim() ||
        _usernameController.text.trim() != initial.username.trim() ||
        _passwordController.text != initial.password ||
        normalizeWebDavDirectory(_directoryController.text) !=
            normalizeWebDavDirectory(initial.directory);
  }

  /// 保存/放弃这类程序化返回要先放行 PopScope，否则连自己的 pop 都会被拦
  bool _allowPop = false;

  /// 地址栏是不是明文 HTTP：要在表单里就地提醒
  bool get _isPlainHttp =>
      _urlController.text.trim().toLowerCase().startsWith('http://');

  @override
  void initState() {
    super.initState();
    final BackupSettings initial = widget.initialSettings;
    _urlController = TextEditingController(text: initial.serverUrl);
    _usernameController = TextEditingController(text: initial.username);
    _passwordController = TextEditingController(text: initial.password);
    _directoryController = TextEditingController(text: initial.directory);
  }

  @override
  void dispose() {
    _urlController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _directoryController.dispose();
    _usernameFocus.dispose();
    super.dispose();
  }

  /// 填入坚果云地址；字段里已经有别的地址时先问一声，别把用户的服务器换掉
  Future<void> _fillJianguoYun() async {
    final String current = _urlController.text.trim();
    if (current.isNotEmpty && current != _jianguoYunUrl) {
      final bool? replace = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: const Text('换成坚果云地址？'),
          content: Text(
            '地址会从\n$current\n换成坚果云，原来的服务器地址不再使用。',
            style: const TextStyle(fontSize: 15, height: 1.5),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              child: const Text('换成坚果云'),
            ),
          ],
        ),
      );
      if (replace != true || !mounted) return;
    }
    setState(() {
      _urlController.text = _jianguoYunUrl;
      // 目录留空时给默认位置；用户自己填过的目录不动
      if (_directoryController.text.trim().isEmpty) {
        _directoryController.text = kBackupWebDavDefaultDirectory;
      }
      // 地址换了，上一轮的测试结论不再适用
      _testOk = null;
      _testError = null;
    });
    _usernameFocus.requestFocus();
  }

  /// 地址必须能解析出主机，并且是 http/https。
  ///
  /// 先在这里拦下来，别等发请求才发现：用户看到的会是一句「找不到地址」，
  /// 反而以为是服务器或目录填错了。
  String? _validateServerUrl(String? value) {
    final String text = (value ?? '').trim();
    if (text.isEmpty) return '请填写服务器地址';
    final Uri? uri = Uri.tryParse(text);
    if (uri == null ||
        uri.host.isEmpty ||
        !(uri.isScheme('http') || uri.isScheme('https'))) {
      return '请填写以 http:// 或 https:// 开头的完整地址';
    }
    return null;
  }

  /// 校验通过后组装一份配置；校验没过返回 null，调用方直接停住
  BackupSettings? _collectSettings() {
    if (!(_formKey.currentState?.validate() ?? false)) return null;
    return BackupSettings(
      serverUrl: _urlController.text.trim(),
      username: _usernameController.text.trim(),
      // 密码原样交出：首尾空格也可能是密码的一部分，这里不 trim
      password: _passwordController.text,
      directory: normalizeWebDavDirectory(_directoryController.text),
    );
  }

  Future<void> _save() async {
    final BackupSettings? next = _collectSettings();
    if (next == null) return;
    setState(() {
      _saving = true;
    });
    try {
      await (widget.saveSettings ?? saveBackupSettings)(next);
      if (!mounted) return;
      _allowPop = true;
      Navigator.pop(context, true);
    } catch (e) {
      debugPrint('保存 WebDAV 配置失败：$e');
      if (!mounted) return;
      setState(() {
        _saving = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('设置没能保存，请再试一次')));
    }
  }

  /// 移除配置：只删这台手机上的连接信息，云端文件一个都不动
  Future<void> _removeConfig() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('移除 WebDAV 配置？'),
        scrollable: true,
        content: const Text(
          '只删除这台手机上的地址、账号、密码和目录，云端已有的备份文件不会删除。\n\n'
          '自动备份到 WebDAV 会一起关掉，手机里的备份不受影响。',
          style: TextStyle(fontSize: 15, height: 1.5),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext, false);
            },
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext, true);
            },
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _removing = true;
    });
    try {
      await (widget.clearSettings ?? clearBackupSettings)();
      final AutoBackupStore store =
          widget.autoBackupStore ?? const AutoBackupSettingStore();
      final AutoBackupSettings auto = await store.loadSettings();
      if (auto.cloudEnabled) {
        await store.saveSettings(auto.copyWith(cloudEnabled: false));
      }
      if (!mounted) return;
      _allowPop = true;
      Navigator.pop(context, true);
    } catch (e) {
      debugPrint('移除 WebDAV 配置失败：$e');
      if (!mounted) return;
      setState(() {
        _removing = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('没能移除配置，请再试一次')));
    }
  }

  /// 返回时有未保存的改动：问一句保存、放弃还是继续编辑
  Future<void> _handleBack() async {
    if (!_isDirty) {
      _allowPop = true;
      Navigator.pop(context);
      return;
    }
    final String? action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('还没保存'),
        scrollable: true,
        content: const Text(
          '地址、账号或目录改过但还没有保存。现在返回，这些改动会丢掉。',
          style: TextStyle(fontSize: 15, height: 1.5),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext, 'keep');
            },
            child: const Text('继续编辑'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext, 'discard');
            },
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('放弃修改'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(dialogContext, 'save');
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'save':
        await _save();
      case 'discard':
        _allowPop = true;
        Navigator.pop(context, false);
      default:
        break;
    }
  }

  /// 字段一改，上一轮的测试结论就不再适用，先收起来，
  /// 免得用户改完地址还看到「连接成功」。
  ///
  /// 每次都 setState 还有一个作用：PopScope 的 canPop 依据「改没改」，
  /// 不在输入时重建的话，用户改完再返回就不会被问到。
  void _onFieldChanged(String _) {
    setState(() {
      _testOk = null;
      _testError = null;
    });
  }

  Future<void> _testConnection() async {
    final BackupSettings? next = _collectSettings();
    if (next == null) return;
    setState(() {
      _testing = true;
      _testOk = null;
      _testError = null;
    });
    try {
      final WebDavApi client =
          (widget.clientFactory ?? (BackupSettings s) => WebDavClient(s))(next);
      await client.testConnection();
      if (!mounted) return;
      setState(() {
        _testOk = true;
      });
    } catch (e) {
      debugPrint('测试 WebDAV 连接失败：$e');
      if (!mounted) return;
      setState(() {
        _testOk = false;
        _testError = e is WebDavException ? e.message : '连接失败，请检查地址和网络。';
      });
    } finally {
      if (mounted) {
        setState(() {
          _testing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    // 亮暗两套主题下绿色都要看得清，所以各取一档
    final Color successColor = theme.brightness == Brightness.dark
        ? Colors.green.shade300
        : Colors.green.shade700;
    final TextStyle noteStyle =
        theme.textTheme.bodySmall?.copyWith(
          color: colors.onSurfaceVariant,
          height: 1.5,
        ) ??
        const TextStyle(fontSize: 12, height: 1.5);

    return PopScope(
      canPop: _allowPop || (!_isDirty && !_saving && !_removing),
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        _handleBack();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('WebDAV 设置'),
          actions: <Widget>[
            TextButton(
              key: const ValueKey<String>('webdav-save'),
              onPressed: (_saving || _testing || _removing) ? null : _save,
              child: const Text('保存'),
            ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TextFormField(
                  key: const ValueKey<String>('webdav-url'),
                  controller: _urlController,
                  enabled: !_testing && !_saving,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  onChanged: _onFieldChanged,
                  decoration: const InputDecoration(
                    labelText: '服务器地址',
                    hintText: 'https://dav.jianguoyun.com/dav/',
                    border: OutlineInputBorder(),
                  ),
                  validator: _validateServerUrl,
                ),
                if (_isPlainHttp)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 2),
                    child: Text(
                      '这个地址没有加密：账号和备份会在网络里明文传输，'
                      '只建议在自己信任的局域网里使用。',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: colors.error,
                      ),
                    ),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const ValueKey<String>('webdav-jianguoyun'),
                    onPressed: (_saving || _testing) ? null : _fillJianguoYun,
                    icon: const Icon(Icons.bolt_outlined, size: 18),
                    label: const Text('填入坚果云地址'),
                  ),
                ),
                TextFormField(
                  key: const ValueKey<String>('webdav-username'),
                  controller: _usernameController,
                  focusNode: _usernameFocus,
                  enabled: !_testing && !_saving,
                  autocorrect: false,
                  onChanged: _onFieldChanged,
                  decoration: const InputDecoration(
                    labelText: '用户名',
                    hintText: '留空表示匿名连接',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const ValueKey<String>('webdav-password'),
                  controller: _passwordController,
                  enabled: !_testing && !_saving,
                  obscureText: _obscurePassword,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: _onFieldChanged,
                  decoration: InputDecoration(
                    labelText: '密码',
                    hintText: '坚果云请填应用密码',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                      onPressed: () {
                        setState(() {
                          _obscurePassword = !_obscurePassword;
                        });
                      },
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const ValueKey<String>('webdav-directory'),
                  controller: _directoryController,
                  enabled: !_testing && !_saving,
                  autocorrect: false,
                  onChanged: _onFieldChanged,
                  decoration: const InputDecoration(
                    labelText: '备份目录',
                    hintText: '/lingqianji',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '坚果云请在「账户信息 → 安全选项」里添加应用密码，不要填登录密码。'
                  '账号密码留空可以连接匿名 WebDAV。',
                  style: noteStyle,
                ),
                const SizedBox(height: 18),
                OutlinedButton(
                  key: const ValueKey<String>('webdav-test'),
                  onPressed: (_saving || _testing || _removing)
                      ? null
                      : _testConnection,
                  child: _testing
                      ? const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            SizedBox(width: 10),
                            Text('正在测试…'),
                          ],
                        )
                      : const Text('测试连接'),
                ),
                if (_testOk == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.check_circle_outline,
                          size: 18,
                          color: successColor,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '连接成功，目录可用',
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.4,
                              color: successColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (_testOk == false)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.error_outline,
                          size: 18,
                          color: colors.error,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _testError ?? '连接失败，请检查地址和网络。',
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.4,
                              color: colors.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 24),
                Text(
                  '账号和密码只用于连接你填写的服务器，保存在这台手机上，'
                  '不会写进备份文件，也不会发给别人。',
                  style: noteStyle,
                ),
                if (widget.initialSettings.isConfigured) ...<Widget>[
                  const SizedBox(height: 24),
                  TextButton(
                    key: const ValueKey<String>('webdav-remove'),
                    onPressed: (_saving || _testing || _removing)
                        ? null
                        : _removeConfig,
                    style: TextButton.styleFrom(foregroundColor: colors.error),
                    child: const Text('移除 WebDAV 配置'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
