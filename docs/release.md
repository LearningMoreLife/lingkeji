# 发布流程

版本号写在 `pubspec.yaml` 的 `version: 1.0.0+1`：前面是版本名（跟 tag 对应），`+` 后面是
versionCode（只增不减）。设置页底部显示的那行（`版本 v1.0.0（arm64-v8a）`）是 App 用
`package_info_plus` 从安装包里读的 versionName——也就是这个 `version:` 的前半段，
不用另外维护常量；括号里是 `Abi.current()` 读到的安装包 ABI，正好对上 Release 里
`lingkeji-arm64-v8a-release-v1.0.0.apk` 这个文件名。这里特意不拼 versionCode：
`--split-per-abi` 打出来的包会被 AGP 加上 ABI 偏移（1 → armeabi-v7a 1001、
arm64-v8a 2001、x86_64 4001），显示成 `v1.0.0+2001` 只会让人以为版本号错了。
发版只有三步：

```text
改 pubspec 版本 → 提交并推送 main → 打 tag 并推送
```

推 tag 之后，`.github/workflows/release.yml` 会依次：校验 tag 和 pubspec 版本是否一致 →
`flutter analyze` + `flutter test` → 构建三种 ABI 的 release APK →
传包到 R2（配了才做）→ 生成 `latest.json` → 发 CNB 的 Release →
传 `latest.json` 到 R2（配了才做）→ 发 GitHub Release（公开仓库本身）→
切换缤纷云桶里的 `latest.json` → 清理 R2 旧版本。
应用内更新这一整套的来龙去脉见 [in-app-update.md](in-app-update.md)。还没装的
人怎么拿到包（扫码 → 落地页 → 最新版）是另一条线，那个页面不随发版变化，见
[download-page.md](download-page.md)。

```bash
git push origin main
git tag v1.0.0
git push origin v1.0.0
```

tag 前缀大小写都行（workflow 会把 `v` / `V` 都剥掉再和 pubspec 比对），但仓库里维持一种写法更好读。

产物名：`lingkeji-arm64-v8a-release-v1.0.0.apk`、`lingkeji-armeabi-v7a-release-v1.0.0.apk`、
`lingkeji-x86_64-release-v1.0.0.apk`。

（Flutter 自己输出的文件名仍是 `app-<abi>-release.apk`，`lingkeji-` 这个前缀是
workflow 在拷进 `dist/` 时加上的，改动点见 `release.yml` 的「构建 APK」步骤。）

也可以在 GitHub 的 Actions 页面手动触发 `Release`，填一个**已经存在**的 tag，
用来重跑失败的任务或补发某个版本。

## 签名（已配置）

| 项目 | 值 |
| --- | --- |
| keystore | `D:\02_software_data\lingkeji-signing\upload-keystore.jks`（刻意放在仓库外，`git clean -xdf` 不会误删） |
| 密码与别名 | `D:\02_software_data\lingkeji-signing\keystore-info.txt`（同样在仓库外，别提交） |
| 别名 | `upload` |
| 证书 DN | `CN=lingkeji, O=LearningMoreLife, C=CN` |
| 证书 SHA-256 | `84:6D:EA:DE:7A:39:C7:0C:20:05:32:94:07:0A:DC:FD:55:2B:96:20:78:89:20:0D:0D:D9:07:99:A4:96:CB:A6` |
| 仓库 secrets | `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`（已写入） |
| 本地 | `android/key.properties` 指向上面的 keystore（已被 `android/.gitignore` 忽略） |

**务必各备份一份 keystore 和密码**（密码管理器 + 离线/网盘）。文件丢了就无法再发布同包名的
更新，只能换 `applicationId` 重新发一个 App。

本地构建后可以用 `apksigner` 核对签名，指纹应等于上表的 SHA-256：

```powershell
& "D:\02_software_data\AndroidSdk\build-tools\37.0.0\apksigner.bat" verify --print-certs `
  build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
```

### 与已发布版本的关系

灵课记从 v1.0.0 起就用这套签名。如果本机之前装过用 debug 证书构建的同包名版本，
需要先卸载再装（签名不同，系统不允许覆盖）；之后每个版本都能正常覆盖升级。

### 换 key / 重建签名（一般用不到）

1. 生成 keystore：

   ```powershell
   keytool -genkey -v -keystore upload-keystore.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000 -storetype PKCS12
   ```

2. 转成 base64：

   ```powershell
   [Convert]::ToBase64String([IO.File]::ReadAllBytes("upload-keystore.jks")) | Set-Clipboard
   ```

3. 写进仓库 secrets（会提示粘贴值）：

   ```powershell
   gh secret set ANDROID_KEYSTORE_BASE64 --repo LearningMoreLife/lingkeji
   gh secret set ANDROID_KEYSTORE_PASSWORD --repo LearningMoreLife/lingkeji
   gh secret set ANDROID_KEY_ALIAS --repo LearningMoreLife/lingkeji
   gh secret set ANDROID_KEY_PASSWORD --repo LearningMoreLife/lingkeji
   ```

4. 本地 `android/key.properties`：

   ```properties
   storePassword=密码
   keyPassword=密码
   keyAlias=upload
   storeFile=D:/02_software_data/lingkeji-signing/upload-keystore.jks
   ```

   密码里如果有反斜杠，要写成两个 `\\`——Java 的 `.properties` 会把单个反斜杠当转义符，
   写一个的话 Gradle 读到的密码就和实际的不一样（会报 `keystore password was incorrect`）。
   workflow 里已经自动做了这层转义。

没有 `android/key.properties` 时，Gradle 会自动退回 debug 签名，本机随手构建 release
仍然可用；CI 则会在缺签名 secrets 时直接失败，不会发出装不上的 debug 包。

## 手写更新说明

建一个 `release-notes/<版本号>.md`（例如 `release-notes/1.0.0.md`），workflow 会把它作为
GitHub Release 的正文，同时内联进 `latest.json` 的 `notes` 字段，成为 App 更新弹窗和下载页里
显示的内容——只写一份，两处都用。文件不存在时 Release 正文只写 `v<版本号>`，不影响发布。

## 应用内更新需要的仓库配置（一次性）

清单的主源放在缤纷云的公开桶 `lingkeji-packages` 里（默认 `https://lingkeji-packages.s3.bitiful.net`）；
安装包发到 CNB（`letcodeflyaway/lingkeji-release`）、Cloudflare R2（可选）和
GitHub Release（源码仓库 `LearningMoreLife/lingkeji` 已公开，附件匿名可下，不再另开镜像仓库）。

**缤纷云只放 `latest.json`，不放安装包**：S4 从 2026-05-15 起不再直接对外提供
apk/ipa 下载（GET 返回 `FileTypeForbidden`，HEAD 却还是 200，很容易误判成配好了）。
要下 APK 得走它的「静态 CDN」，而那需要绑自有域名、域名还得备案。

仓库 Settings → Secrets and variables → Actions 里现在的配置：

| 类型 | 名字 | 值 / 说明 |
| --- | --- | --- |
| variable | `S4_PUBLIC_BASE` | `https://lingkeji-packages.s3.bitiful.net`（workflow 里同值兜底） |
| variable | `S4_BUCKET` | `lingkeji-packages`（workflow 里同值兜底） |
| variable | `S4_ENDPOINT` | `https://s3.bitiful.net` |
| variable | `S4_REGION` | `cn-east-1` |
| secret | `S4_ACCESS_KEY_ID` / `S4_SECRET_ACCESS_KEY` | 对象存储子账户凭证（需要对 `lingkeji-packages` 有写权限） |
| variable | `CNB_REPO` | `letcodeflyaway/lingkeji-release`（workflow 里同值兜底） |
| secret | `CNB_TOKEN` | CNB 访问令牌，`repo-release:rw`（够的话再加 `repo-contents:rw`），只授权该仓库 |
| variable（可选） | `R2_BUCKET`、`R2_ENDPOINT`、`R2_PUBLIC_BASE` | 目前不配，R2 相关步骤会跳过 |
| secret（可选） | `R2_ACCESS_KEY_ID` / `R2_SECRET_ACCESS_KEY` | 同上 |

公开仓库就是源码仓库本身，发 GitHub Release 用 Actions 自带的 `GITHUB_TOKEN`，
不需要 `RELEASE_MIRROR_TOKEN`。S4 主源和 CNB 的密钥目前是必填的（缺了 workflow 在
「检查配置」就会报错）；R2 可以缺，缺了就跳过、清单里也不出现。

注意 `S4_PUBLIC_BASE`、`CNB_REPO`、`R2_PUBLIC_BASE` 和公开仓库地址都会被写进构建参数/包里，
**换地址或改名字必须发一个版本**，已有用户才会改走新地址。桶的权限、回滚操作、
CNB/R2 的坑见 [in-app-update.md](in-app-update.md)。

## 常见问题

- **构建失败说版本对不上**：tag `v1.0.0` 要求 `pubspec.yaml` 是 `1.0.0+<构建号>`。
- **versionCode 冲突**：每次发版把 `+` 后面的数字加一，Android 不允许同号或倒退。
- **secrets 没配**：workflow 会在「检查配置」或「准备签名文件」这一步报错退出。
- **发布那一步 403**：仓库 Settings → Actions → General → Workflow permissions
  选 **Read and write permissions**。workflow 里虽然写了 `contents: write`，
  但仓库的默认权限设置有时会把它压住。
- **想升级 Flutter**：改 workflow 里的 `flutter-version`，和本地开发版本保持一致（当前 3.44.1）。
- **发布后用户没收到更新提示**：先确认这个 Release 里带了 `latest.json`，
  再看 `abi.<对方 ABI>.code` 是否比对方版本大（那是 `aapt2` 读出来的、带 ABI 偏移的值），
  最后看 CI 里「切换对象存储里的 latest.json」那一步有没有过——它挂了，桶里就还是旧清单。
- **CI 报找不到 aapt2**：生成清单时要从 `$ANDROID_HOME/build-tools/*/aapt2` 读每个包真实的
  versionCode，runner 上缺了就没法继续。这是刻意的：读不到就停，总比发出去一份对不上的清单好。
- **缤纷云里的 APK 下载返回 403**：不是权限没开，是平台策略——S4 域名不再允许
  直接分发 apk/ipa（错误码 `FileTypeForbidden: Downloading .apk/.ipa files is
  forbidden`）。用 `HEAD` 测会返回 200，只有 `GET` 被拦，很容易误判成配好了。
  安装包只发 CNB / R2 / GitHub Release，桶里只留 `latest.json`。
- **CI 报「runner 上没有 rclone」**：ubuntu-latest 镜像不再自带 rclone。workflow 里
  已经有一步「准备 rclone」，会自己下静态二进制；如果那一步也失败，通常是
  `downloads.rclone.org` 被挡了。
- **CI 的「准备 rclone」报退出码 141**：不是 rclone 坏了。`rclone version | head -n1`
  里 head 读完第一行就关管道，rclone 还在写剩下的行，被 SIGPIPE 杀掉（141 = 128 + 13），
  再叠上 `set -o pipefail`，整步就失败。改用 `| sed -n '1p'`：sed 读完整段输入，
  rclone 正常退出，日志也只留第一行。
- **CNB 建 Release 回 406**：`either of 'application/json' or
  'application/vnd.cnb.api+json' content type supported` 这句说的是 **Accept** 头，
  不是 Content-Type。CNB 的 openapi 靠 Accept 协商响应格式，curl 默认的
  `Accept: */*` 会被它拒掉，必须显式发 `Accept: application/vnd.cnb.api+json`。
- **CNB 传附件回 404 / `请求失败: status:404`**：附件插件要先找到 tag 对应的
  Release 才能传，404 基本都是「Release 没建成」——回去看建 Release 那一步的响应体，
  别只看它有没有报错。
- **CNB 那一步失败**：先看是不是令牌过期（`repo-release:rw` 且授权范围包含该仓库），
  再看 CNB 仓库有没有 `main` 分支——建 Release 时 tag 是挂在目标分支上的，
  空仓库建不出来。CNB 的令牌在 <https://cnb.cool/profile/token> 创建。
- **CNB 步骤报红，但日志里附件全「上传成功」**：附件插件收尾会打一行老式的
  `##[set-output FILES=...]`（少了 `name=`），runner 拿它当工作流命令解析、失败，
  于是给整步打上 failure，后面的步骤全被 skip。workflow 里用 `scrub()` 把这种行
  改写成普通文本了；以后换插件或升级插件时留意别又把这类行放出去。
- **R2 报 `CreateBucket ... AccessDenied`**：token 只授权了单个桶，rclone 传文件前
  想确认桶存在、发现「不存在」就去建桶，被拒。所有 rclone 命令都要带
  `--s3-no-check-bucket`。
- **R2 那一步失败**：`R2_ENDPOINT` 要写成
  `https://<account_id>.r2.cloudflarestorage.com`，不是桶的公开域名；
  凭证需要 Object Read & Write 权限。`R2_PUBLIC_BASE` 是**下载地址的前缀**
  （自定义域名或 `https://pub-xxx.r2.dev`），填错的话清单里的链接会 404，
  但 CI 是能传成功的——这类错只有装到手机上才发现。
- **GitHub Release 里没有新版本**：看「发布 GitHub Release」这一步的日志。它失败时
  job 会整体失败、桶里的清单不会被切换，所以用户看不到一个下载不了的版本——
  这是故意的。
