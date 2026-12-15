/// 应用内更新用到的地址和节奏，集中放一处，改的时候不用满仓库找。
///
/// 观音灵课暂时还没有自己的发布仓库：地址默认留空，检查更新会明确返回
/// 「未配置更新源」，不会误拿到别的应用或别的包的安装包。以后配好
/// `latest.json` 后，通过构建参数注入或修改下面的常量即可接通。
library;

const String _manifestUrlOverride = String.fromEnvironment(
  'UPDATE_MANIFEST_URL',
);

const String _cnbManifestUrl = String.fromEnvironment('UPDATE_MANIFEST_CNB');

const String _r2ManifestUrl = String.fromEnvironment('UPDATE_MANIFEST_R2');

/// 公开下载仓库里最新 Release 的 latest.json 地址，配置后再填。
const String kMirrorManifestUrl = String.fromEnvironment(
  'UPDATE_MANIFEST_MIRROR',
);

/// 下载页地址，留空时设置页不显示「在浏览器打开下载页」。
const String kDownloadPageUrl = String.fromEnvironment('UPDATE_DOWNLOAD_PAGE');

List<String> buildManifestUrls({
  required String primary,
  required String cnb,
  required String r2,
  required String mirror,
}) {
  return <String>[
    if (primary.isNotEmpty) primary,
    if (cnb.isNotEmpty) cnb,
    if (r2.isNotEmpty) r2,
    if (mirror.isNotEmpty) mirror,
  ];
}

/// 按顺序试的清单地址：主源、CNB、R2、公开下载仓库兜底。
List<String> get manifestUrls => buildManifestUrls(
      primary: _manifestUrlOverride,
      cnb: _cnbManifestUrl,
      r2: _r2ManifestUrl,
      mirror: kMirrorManifestUrl,
    );

bool get updateConfigured => manifestUrls.isNotEmpty;

const Duration kCheckInterval = Duration(hours: 1);
const Duration kCheckRetryAfterFailure = Duration(minutes: 10);
const Duration kManifestTimeout = Duration(seconds: 5);
const Duration kFallbackManifestTimeout = Duration(seconds: 6);
const Duration kStallTimeout = Duration(seconds: 30);
const Duration kStartupCheckDelay = Duration(seconds: 3);
