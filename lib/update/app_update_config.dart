/// 应用内更新用到的地址和节奏，集中放一处，改的时候不用满仓库找。
///
/// 清单地址是构建时注入的：CI 里拼几个
/// `--dart-define=UPDATE_MANIFEST_*=...`。没注入也不会坏——公开仓库
/// 那个地址是写死的，只要它最新那个 Release 里带了 latest.json 就能取到。
library;

/// 主源：缤纷云对象存储里的 latest.json；没配置构建参数时是空串
const String _manifestUrlOverride = String.fromEnvironment(
  'UPDATE_MANIFEST_URL',
);

/// 国内备用源：CNB 的 Release 附件地址，构建时注入。
const String _cnbManifestUrl = String.fromEnvironment('UPDATE_MANIFEST_CNB');

/// 海外备用源：Cloudflare R2，构建时注入。
const String _r2ManifestUrl = String.fromEnvironment('UPDATE_MANIFEST_R2');

/// 最后的兜底：公开仓库最新 Release 的同名附件。
///
/// 灵课记的源码仓库就是公开的（LearningMoreLife/lingkeji），不再另开镜像仓库，
/// Release 里直接附上安装包和 latest.json。改仓库名要连 CI 里默认仓库一起改，
/// 并且发一个版本，否则老用户手机里写死的还是旧地址。
const String kMirrorManifestUrl =
    'https://github.com/LearningMoreLife/lingkeji/releases/latest/download/latest.json';

/// 设置页「在浏览器打开下载页」指的地址，也是二维码扫开的那个落地页。
///
/// 落地页和仓库在同一个 GitHub Pages 站点上（仓库根目录的 index.html），
/// 页面源码是 `tool/download-page/download.html`。
const String kDownloadPageUrl = 'https://learningmorelife.github.io/lingkeji/';

/// 把构建参数和常量拼成按优先级排的清单地址。
///
/// 抽成函数是为了能单测：dart-define 在测试里永远是空串，
/// 直接测 [manifestUrls] 只能测到兜底那一条。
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
    mirror,
  ];
}

/// 按顺序试的清单地址：自家桶优先，然后 CNB、R2，公开仓库兜底。
List<String> get manifestUrls => buildManifestUrls(
  primary: _manifestUrlOverride,
  cnb: _cnbManifestUrl,
  r2: _r2ManifestUrl,
  mirror: kMirrorManifestUrl,
);

bool get updateConfigured => manifestUrls.isNotEmpty;

/// 两次自动检查之间至少隔一小时。
const Duration kCheckInterval = Duration(hours: 1);

/// 检查失败后十分钟内不再重试：离线启动时别每开一次就干等一次超时。
const Duration kCheckRetryAfterFailure = Duration(minutes: 10);

/// 主源清单的超时，同时也是「主源挂了以后多久开始兜底」。
const Duration kManifestTimeout = Duration(seconds: 5);

/// 主源不通时，其余几个源并发去抢，最多等这么久。
const Duration kFallbackManifestTimeout = Duration(seconds: 6);

/// 下载中途连续这么久没收到数据就判定卡住，换下一个源
const Duration kStallTimeout = Duration(seconds: 30);

/// 启动后等一会儿再检查：首屏、读库和检查更新别挤在一起
const Duration kStartupCheckDelay = Duration(seconds: 3);
