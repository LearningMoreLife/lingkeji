# 应用内更新

用户不用再自己去 GitHub 找安装包：App 启动时查一下 `latest.json`，有新版本就提示，
下载、校验、交给系统安装。这份文档记录的是**为什么这么做**，以及出事时怎么收拾。

## 一、先把两件事拆开

「告诉用户有新版本」和「把 19MB 的包送到他手机上」是两件完全不同的事：

| | 体积 | 要求 | 放哪 |
| --- | --- | --- | --- |
| 清单 `latest.json` | 几百字节 | 必须取得到、够新 | 对象存储（主）→ CNB → R2 → 公开仓库 |
| 安装包 APK | 17~21MB | 国内下载要快、别白花钱 | CNB → R2 → 公开仓库（按顺序试，前面能用就不往后走） |

把这两件事绑在一起，就只能在「GitHub 慢」和「换托管要发版」之间二选一。
拆开以后，清单里的 `urls` 是一个**按优先级排的数组**，换托管只要改 JSON，
连发版都不用。

注意这两行不一样，这是故意的：

- **清单**的主源是对象存储。它只有几百字节，走它不花钱，而且它是那个「开关」——
  想撤回版本时，改一个 JSON 对象就完事，比去 CNB 上重传附件省事得多。
- **安装包**按 CNB → R2 → GitHub 试。前两个免费或出站免费，GitHub 不计费。
  **前面一个能下，就不碰后面的**，于是「这次用哪家」是发版时写死的。

**它为什么不在安装包列表里：缤纷云的 S4 不能对外提供 APK。**
2026-05-15 起平台策略改了，S4 域名直接 GET 一个 `.apk` 会返回
`FileTypeForbidden: Downloading .apk/.ipa files is forbidden`——而 `HEAD` 却是
200，很容易误判成「配好了」。官方公告的说法是改用「静态 CDN」，但静态 CDN 要绑
自有域名、域名要备案。所以在有备案域名之前，它只能放清单（JSON 不受限制）。

三个源各自的作用：

| 源 | 位置 | 成本 | 角色 |
| --- | --- | --- | --- |
| CNB（腾讯云） | 国内 | 存储 100GiB 免费、目前不计流量 | **下载首选**：国内快、免费 |
| Cloudflare R2 | 海外 | 存储 10GB 免费、**出站免费** | 第二选择，海外用户也受益 |
| 公开仓库 | GitHub | 免费 | 第三，不依赖任何国内服务商 |
| 缤纷云对象存储 | 常州 | 流量按量（约 0.1~0.3 元/GB） | **只放 `latest.json`**，不放安装包 |

CNB 和 R2 不配也能发版：没配就不会出现在清单里，App 也不会去试——
不会留一个「看起来有兜底、其实是 404」的假象。

清单的前三个地址是**编译进包里**的，第四个是常量：所以以后新增或更换
「清单源」必须发一个版本。但清单里的 `urls`（下载源）不用——那是 JSON，
改完重新发一次清单就行。

清单的主源是缤纷云的公开桶（默认桶域名，免备案），后面依次是 CNB、R2、
公开仓库。那三个备用地址分别是：

```
https://cnb.cool/<CNB 仓库路径>/-/releases/latest/download/latest.json
<R2 公开前缀>/latest.json
https://github.com/LearningMoreLife/lingkeji/releases/latest/download/latest.json
```

灵课记的 `lingkeji` 仓库是公开的，GitHub 的 Release 附件匿名就能下载，所以
兜底地址直接指向仓库自己，不再另开一个「只放产物」的公开仓库。

仓库地址在 App 里是写死的（`lib/update/app_update_config.dart` 的
`kMirrorManifestUrl`），CI 里默认的 `RELEASE_MIRROR` 是 `LearningMoreLife/lingkeji`。
**改仓库名要两边一起改，并且发一个版本**，否则老用户手机里写死的还是旧地址。

### CNB 和 R2 各自的脾气

**CNB（腾讯云云原生构建）**：它是个构建平台，没有「对象存储桶」这种直接对外
的入口，用的是 **Release 附件**——这恰好就是官方推荐的用法（插件文档里写着
「想公开构建产物但源码私有，就单开一个公开仓库」）。

- 上传要靠 `cnbcool/attachments` 镜像，从 GitHub Actions 里 `docker run` 调它，
  所以需要一个 CNB 访问令牌（`repo-release:rw`，够的话再加 `repo-contents:rw`）
- 上传前得先有 Release：CI 用 `POST /{repo}/-/releases` 建，tag 不存在会按
  `target_commitish` 自动创建
- 下载是匿名的，实测 **支持 Range**（断点续传没问题），路径是
  `cnb.cool/<org>/<repo>/-/releases/download/<tag>/<file>`
- 免费额度是 **对象存储 100GiB**，超出 1 元/GiB/月；单附件上限 64GB
- **定价表里没有流量这一项**——目前就是不计费。但这毕竟是个构建平台的附属能力，
  别当成签了合同的 CDN：真跑出很大的分发量，谁也不知道它会不会限速。所以它排在
  下载顺序第一位：正常走它省钱，真出问题客户端会自己退到 R2

**Cloudflare R2**：标准 S3 接口，rclone 直接传。

- 出站流量免费，存储 10GB 免费，是这套方案里唯一「越用越不花钱」的
- 公开访问有两条路：绑**自定义域名**（推荐，能上缓存和 WAF），或者开 `r2.dev`
  开发域名（官方明确写了**限流、只适合开发**）。没有域名的话它只能当尽力而为的源
- 国内访问时快时慢——它在这套体系里的价值就是「快的时候省对象存储的流量钱」，
  以及海外用户

## 二、清单长什么样

```json
{
  "version": "2.5.0",
  "released_at": "2026-11-20T10:00:00Z",
  "rollback": false,
  "notes": "2.5.0 的更新说明全文，取自 release-notes/2.5.0.md",
  "abi": {
    "arm64-v8a": {
      "code": 2016,
      "size": 19470077,
      "sha256": "…",
      "urls": [
        "https://cnb.cool/<CNB 仓库路径>/-/releases/download/v2.5.0/lingkeji-arm64-v8a-release-v2.5.0.apk",
        "https://<R2 公开前缀>/releases/2.5.0/lingkeji-arm64-v8a-release-v2.5.0.apk",
        "https://github.com/LearningMoreLife/lingkeji/releases/download/v2.5.0/lingkeji-arm64-v8a-release-v2.5.0.apk"
      ]
    },
    "armeabi-v7a": { "…": "…" },
    "x86_64": { "…": "…" }
  }
}
```

几个字段都有来由，改之前先看完这几段：

**`code` 是包里真实的 versionCode，不是 pubspec 里那个数。**
`--split-per-abi` 会让 AGP 给 versionCode 加 ABI 偏移：pubspec 写 `16`，
arm64-v8a 的包里是 `2016`、armeabi-v7a 是 `1016`、x86_64 是 `4016`。
而 `package_info_plus` 在手机上读到的也是这个偏移后的值。
CI 用 `aapt2 dump badging` 读每个包的真实值——**这里抄 pubspec 就会永远判成「已最新」**。

**没有 `minSupported`，也就是没有强制更新。**
数据全在本地、没有服务端，老版本读不到「新数据」这件事不会发生：老用户就是他
那个版本的数据库，只是收不到新功能。所以强制更新换不来什么，反而会在某次发版时
把用户挡在门外。

**`rollback` 默认 false。**
客户端记着「见过的最高 versionCode」，清单里的版本比它低时默认不认——
否则清单被劫持就能把用户推回有漏洞的旧版本。只有显式写 `"rollback": true`
才允许降级安装。

**`urls` 只接受 https。**
清单本身是能被改的那一环，明文地址等于把「装什么包」交给中间人，
sha256 也会一起被改掉。

## 三、发版时 CI 做的顺序

```
构建 APK
  → 传 3 个包到 R2（配了 R2 才做）
  → 生成 latest.json（列上这次真的传成功的源）
  → 发 CNB 的 Release（含 latest.json）
  → 传 latest.json 到 R2
  → 发 GitHub Release（源码仓库本身，含安装包和 latest.json）
  → 切换桶里的 latest.json          ← 原子开关
  → 清理 R2 上的旧版本（留两个）
```

顺序是有意的：**桶里那份 `latest.json` 是那个原子开关**。它出现之前，用户什么
都看不到；它出现之后，各个下载源都已经就位。任何一步失败都直接让 job 挂掉——这时候
桶里的清单还是旧的，重跑一遍不会留下半个版本。

所有备用源的清单都排在「切桶」之前，道理一样：它们现在就是兜底腿，必须在用户
能看到新清单之前就已经可下载。它们挂了 job 就红，而桶里还是旧清单，用户什么都
没发生。

只保留最近两个版本的包：上一个版本是回滚要用的，更早的用户永远用不到
（他们拉到的 `latest.json` 永远指向最新版），留着只是增加被盗刷的面积。
历史版本在 GitHub Release 里长期存档。

### 需要的仓库配置

仓库 Settings → Secrets and variables → Actions：

| 类型 | 名字 | 值 |
| --- | --- | --- |
| variable | `S4_PUBLIC_BASE` | 桶的公开访问前缀，默认 `https://lingkeji-packages.s3.bitiful.net`，不带结尾斜杠 |
| variable | `S4_BUCKET` | 桶名，默认 `lingkeji-packages` |
| variable | `S4_ENDPOINT` | 可选，默认 `https://s3.bitiful.net` |
| variable | `S4_REGION` | 可选，默认 `cn-east-1` |
| secret | `S4_ACCESS_KEY_ID` | 对象存储的子账户 AccessKey |
| secret | `S4_SECRET_ACCESS_KEY` | 对应的 SecretKey |
| variable | `RELEASE_MIRROR` | 公开仓库，默认 `LearningMoreLife/lingkeji`（就是源码仓库本身） |
| variable（可选） | `CNB_REPO` | CNB 上的公开仓库路径，默认 `letcodeflyaway/lingkeji-release` |
| secret | `CNB_TOKEN` | CNB 访问令牌，`repo-release:rw`（够的话再加 `repo-contents:rw`），只授权该仓库 |
| variable（可选） | `R2_BUCKET` | R2 桶名 |
| variable（可选） | `R2_ENDPOINT` | `https://<account_id>.r2.cloudflarestorage.com` |
| variable（可选） | `R2_PUBLIC_BASE` | 桶的公开前缀：自定义域名，或 `https://pub-xxxx.r2.dev` |
| secret（可选） | `R2_ACCESS_KEY_ID` / `R2_SECRET_ACCESS_KEY` | R2 的 S3 凭证 |

`S4_PUBLIC_BASE`、`CNB_REPO`、`R2_PUBLIC_BASE` 都会被写进构建参数
（`UPDATE_MANIFEST_URL` / `UPDATE_MANIFEST_CNB` / `UPDATE_MANIFEST_R2`）。
**所以改了其中任何一个地址，必须发一个版本**，已有用户才会改走新地址——
换地址的那次发版，老用户还能从另外几条路收到更新。

当前 workflow 里必填的是 `S4_ACCESS_KEY_ID / S4_SECRET_ACCESS_KEY` 和配了 CNB
仓库时的 `CNB_TOKEN`；R2 没配就跳过。公开仓库就是源码仓库本身，发 Release 用
Actions 自带的 `GITHUB_TOKEN`（`permissions: contents: write`），不再需要
`RELEASE_MIRROR_TOKEN` 那种 fine-grained PAT。CNB 的令牌只授权那一个仓库，
过期了 CI 会在「发布到 CNB」那一步报错。

### 桶的权限

- 匿名**只读**，不需要签名 URL：更新包本来就是公开分发的
- **禁止 list**：公开读不等于让别人能遍历你所有的文件
- CI 用的子账户只对 `releases/` 前缀和 `latest.json` 有写权限
- 桶里只放 release 产物，别把 keystore、备份、内部文档丢进去

## 四、客户端怎么走

1. **检查**：启动后延迟 3 秒，且用户停在首页时才查——可能正在计数，
   这时候弹窗很破坏体验。查到但当下不能弹（在别的页面、或者用户点过跳过），
   就在设置页的版本号下面挂一句「有新版本 vX」。
   自动检查 1 小时一次，失败后 10 分钟再试，避免离线时每次冷启动都干等一次超时。
   拉清单时**先单独试主源**（它是唯一会被人为回滚的一份，只要活着就以它为准），
   主源不通才把其余几个源并发去抢——四个源顺序试的话，全挂时要干等二十秒。
2. **选源**：按清单里的顺序从上往下试，**前一个能下就不碰后面的**，不做测速。
   顺序是发版时 CI 写进去的（CNB → R2 → GitHub → 对象存储），好处是「这次用哪家、
   花谁的钱」是确定的；代价是某一家慢但没断的时候，用户会跟着慢一点，
   靠「30 秒没有数据就换源」兜底。
3. **下载**：Dart 侧自己写 HTTP，支持 Range 断点续传。中途卡住 30 秒判定失效，
   自动换下一个源；换源时半截文件留着，接着下。
4. **校验**：大小 + sha256 都对上才算数。校验不过就删掉重下，绝不留着续传。
5. **安装**：先过「允许安装未知应用」这一关（没开就引导去系统设置，回来再点一次），
   然后用 FileProvider 把 `content://` 交给系统安装器。
6. **下载完成时人已经切走**：发一条通知，点回来接着装。
   Android 10 之后系统不允许后台直接拉起安装页面，通知是唯一合法的路径。

### 为什么不用后台任务库、不做静默下载

包只有 19MB，4G 下十几秒到半分钟。`targetSdk 36` 下 `dataSync` 前台服务每天
还有时长上限，为这点体积引一套后台任务栈不划算。

静默下载也省不掉「用户回来点一下安装」这一步（后台不能弹安装页），
只省掉等待，却要多一份存储、一次流量和一堆「为什么偷跑流量」的投诉。
所以是**用户点了「更新」才开始下**。

### 退出下载页 ≠ 停止下载

按返回键退出下载页会取消下载（半截文件留着，下次点了续传）；
按 Home 键切到别的应用不会取消，下完发通知。

## 五、出事怎么办

### 发了坏版本，要撤回

1. 从公开仓库的上一个 Release 里取它自带的 `latest.json`（就是那个版本的清单）
2. 把 `rollback` 改成 `true`
3. 用 rclone 或控制台覆盖桶里的 `latest.json`

保留的「上一个版本」的包还在桶里（`releases/<version>/` 只留了两个版本），
所以清单里的地址仍然有效。客户端看到 `rollback: true` 才会允许降级安装，
同时会弹窗说明。

**只要桶还活着，改这一份就够了**：客户端会先读主源，主源读到什么就是什么。
另外三份（CNB、R2、公开仓库）只有在桶不可达时才会被用到——真到了那种
时候，它们还指着坏版本。要彻底撤干净，把那三份也换掉：CNB 重新上传同名附件、
R2 覆盖 `latest.json`、GitHub 用 `gh release upload --clobber`。

**注意：涉及数据库表结构变更的版本不能靠降级救。** 降回去的旧版本读不了被
新版本迁移过的库。这种版本只能往前发补丁。

### 想临时强制某个版本

没有这个机制（见第二节）。真要拦，只能发一个所有老版本都读不了的新版本，
但那已经是另一回事了——正常发版不需要它。

### 用户点了检查更新，还是提示「已最新」

- 确认这个 Release 的 `latest.json` 里 `abi.<对方 ABI>.code` 大于对方版本号
- 手动检查会带 `?t=` 时间戳，但如果对象存储前面还套了一层 CDN，
  检查它的缓存规则（CI 写的是 `Cache-Control: max-age=60`）
- 清单里的 `urls` 只认 https，被过滤光的条目会被整条丢弃

### 用户提示「签名不一致 / 应用未安装」

这个手机上装的是另一个签名的包（2.0.0 及更早是 debug 签名）。
引导他先在设置里导出数据，再卸载旧版重新安装。

顺带一提，这也意味着 **2.1.0 之前的用户永远收不到应用内更新**：
那些版本里没有更新器。签名校验在这里反过来是好事——攻击者拿不到 keystore，
就没法让用户装上一个伪造的更新包，最多是让更新失败。

### 流量和额度

现在没有「按流量收费」的源了，账单风险基本消失：

- **CNB**：存储 100GiB 免费、目前不计流量。一个版本约 56MB，攒到一百多个版本
  才会碰到存储上限，而且旧的可以在 CNB 上手工删
- **R2**：出站免费、存储 10GB 免费；只留最近两个版本
- **GitHub**：免费
- **缤纷云**：只放几 KB 的 `latest.json`，一个月花不到一分钱

真要说风险，只剩 CNB 那句「不计流量」是没写进 SLA 的临时状态。它哪天开始收费或
限速，客户端会自己退到 R2——毕竟下载源是按顺序试的。

### CNB / R2 发不出去

- **CNB 报 401/403**：令牌过期或权限不够（要 `repo-release:rw`），
  或者令牌的「使用范围」没勾到那个仓库
- **CNB 报 tag 相关错误**：仓库得先有 `main` 分支（建仓库时勾 README 即可），
  release 的接口能自动建 tag，但目标分支不存在就没法建
- **R2 报 403**：`R2_ENDPOINT` 里的 account id 和凭证不匹配，或者 token 只有读权限
- **R2 配了但没生效**：检查 `R2_PUBLIC_BASE` 有没有填——它是清单里那个下载地址的
  前缀，空了 CI 会直接报错，不会猜

## 六、已知限制

- **只有装了带更新器的版本才会更新**，之前的版本永远不会收到提示
- **没有真正的推送**：FCM 国内不可用，厂商推送要么要求上架要么逐个接 SDK，
  所以「主动提示」只能是启动时拉清单
- **通知是可选的**：用户拒绝通知权限不影响安装，只是切出去以后要自己回来
- **不做灰度、不做热更新**：坏了就回滚，热更新在侧载场景没有合规且可靠的路子
