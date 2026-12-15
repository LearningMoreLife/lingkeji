/// 更新清单 `latest.json` 的解析结果。
///
/// 清单是这套机制里唯一「从网络上来、又能直接改变行为」的输入，所以解析
/// 一律宽松失败：任何一处结构不对就返回 null，调用方按「没有更新」处理。
/// 宁可少更新一次，也不能因为一个坏字段让 App 起不来或者装错包。
class UpdateManifest {
  const UpdateManifest({
    required this.version,
    required this.rollback,
    required this.notes,
    required this.artifacts,
  });

  /// 版本名，例如 `2.5.0`；只用来展示，判断新旧靠 [UpdateArtifact.code]
  final String version;

  /// true 表示这是主动降级（坏版本回滚），允许装 versionCode 比当前更低的包。
  /// 平时是 false，客户端默认拒绝降级——不然域名被劫持就能把用户推回有漏洞的旧版。
  final bool rollback;

  /// 更新说明原文（Markdown），弹窗里按标题 / 列表 / 正文分样式展示
  final String notes;

  /// ABI -> 产物，键就是 `arm64-v8a` 这种写法，和 Release 里的文件名对得上
  final Map<String, UpdateArtifact> artifacts;

  /// 按设备 ABI 挑产物。
  ///
  /// Android 上 ABI 一定读得到；读不到时（桌面调试、单元测试）退回 arm64-v8a——
  /// 真机里 arm64 占绝大多数，猜错了最多是这一次下载失败，不会装坏东西。
  UpdateArtifact? artifactFor(String? abi) {
    if (abi != null) return artifacts[abi];
    return artifacts['arm64-v8a'];
  }

  static UpdateManifest? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final Object? version = raw['version'];
    final Object? abi = raw['abi'];
    if (version is! String || version.isEmpty) return null;
    if (abi is! Map) return null;

    final Map<String, UpdateArtifact> artifacts = <String, UpdateArtifact>{};
    for (final MapEntry<Object?, Object?> entry in abi.entries) {
      final Object? label = entry.key;
      if (label is! String || label.isEmpty) continue;
      final UpdateArtifact? artifact = _parseArtifact(entry.value);
      // 某一个 ABI 的条目坏了只丢这一条，别的还能用
      if (artifact == null) continue;
      artifacts[label] = artifact;
    }
    if (artifacts.isEmpty) return null;

    final Object? notes = raw['notes'];
    return UpdateManifest(
      version: version,
      rollback: raw['rollback'] == true,
      notes: notes is String ? notes : '',
      artifacts: artifacts,
    );
  }

  static UpdateArtifact? _parseArtifact(Object? raw) {
    if (raw is! Map) return null;
    final Object? code = raw['code'];
    if (code is! int || code <= 0) return null;

    final Object? urlsRaw = raw['urls'];
    if (urlsRaw is! List) return null;
    final List<String> urls = <String>[];
    for (final Object? url in urlsRaw) {
      // 只认 https：清单在降级攻击里是能被改的那一环，明文地址等于
      // 把「装什么包」交给中间人，sha256 也一起被改掉了
      if (url is String && url.startsWith('https://')) urls.add(url);
    }
    if (urls.isEmpty) return null;

    final Object? size = raw['size'];
    final Object? sha256 = raw['sha256'];
    return UpdateArtifact(
      code: code,
      size: size is int && size > 0 ? size : 0,
      sha256: sha256 is String ? sha256.trim() : '',
      urls: urls,
    );
  }
}

/// 清单里这个包值不值得提示安装。
///
/// 三条规则叠在一起，缺一条就会出事：
/// 1. 比当前装的版本高 → 提示；
/// 2. 比「见过的最高版本」低、而且清单没写 `rollback` → 不提示。
///    这条挡的是「清单被改回旧版本」——域名被劫持时不能把人推回有漏洞的版本；
/// 3. 比当前装的版本低、但清单写了 `rollback` → 提示，这是撤回坏版本。
///
/// [highestSeenCode] 是本机见过的最高 versionCode（0 表示没记录过）。
bool shouldOfferUpdate({
  required int currentCode,
  required int highestSeenCode,
  required int artifactCode,
  required bool rollbackAllowed,
}) {
  if (artifactCode == currentCode) return false;
  if (artifactCode < highestSeenCode && !rollbackAllowed) return false;
  if (artifactCode > currentCode) return true;
  // 走到这里必然是 artifact < current：只有显式回滚才允许降级安装
  return rollbackAllowed;
}

/// 某个 ABI 对应的一个安装包
class UpdateArtifact {
  const UpdateArtifact({
    required this.code,
    required this.size,
    required this.sha256,
    required this.urls,
  });

  /// 这个 APK 真正的 versionCode（`--split-per-abi` 之后带 ABI 偏移，
  /// 例如 pubspec 的 16 在 arm64-v8a 包里是 2016）。
  /// 客户端拿 `package_info_plus` 读到的也是这个值，两边才对得上。
  final int code;

  /// 字节数；0 表示清单没写，进度条就按下载结果自己算
  final int size;

  /// 小写十六进制 sha256；空串表示清单没提供，只能按大小判断
  final String sha256;

  /// 按速度排好的下载地址，第一个是测出来最快的
  final List<String> urls;
}
