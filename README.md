# 灵课记

独立 Android 应用（Flutter / Dart + SQLite），用于记录与查阅三个占卜课种：《观世音菩萨感应灵课》三十二课、文殊占筮法三十六卦、关帝灵签一百签。

- 应用名：灵课记
- 工程名：`lingkeji`
- 包名：`com.zhanbu.lingkeji`
- 数据库：`lingkeji.db`（SQLite v4：`lesson_record`、`tag`、`record_tag`、`event`、`app_setting`、`ai_analysis`）
- 内容资料：`assets/data/guanyin_lingke_honghuashe.json`（观音灵课 32 课，弘化社藏版，默认）、`assets/data/guanyin_lingke_lingyan.json`（观音灵课 32 课，灵岩山寺流通版）、`assets/data/guanyin_lingke_huazang.json`（观音灵课 32 课，华藏净宗学会版），三版可在「我的 → 课本版本」切换；`assets/data/wenshu_gua.json`（文殊卦 36 卦）、`assets/data/guandi_lingqian.json`（关帝灵签 100 签），随安装包提供
- 无账号、无云同步、无随机抽签、无模拟投币；本地记录工具，仅在检查应用更新、用户主动配置 WebDAV 备份或用户主动点「请 AI 解读」时联网

## 功能

- **我的记录**：按求课时间倒序的列表，搜索课号 / 卦名 / 所问事项 / 备注；新增与编辑共用页面；详情页可直接修改应验状态（点击即保存，失败回退原状态）；删除前确认。
- **五钱卦象输入**：固定顺序金、木、水、火、土，每个位置独立切换「未输入 → 字面 → 幕面（○）→ 未输入」，支持重置；与课号输入同步，五个位置全部确定后自动匹配对应灵课。未输入与全部幕面（`00000`，第三十二课绝迹卦）严格区分。
- **灵课查阅**：按课号顺序浏览三十二课、课号精确查询、卦名 / 偈语 / 释卦词关键词搜索、五钱卦象反查、完整课文展示；只读，不产生个人记录。顶部「原书说明」收录石印流通序（据石印流通本附录）、印光大师法语、三十二感应课偈、制版流通缘起；灵岩山寺流通版与华藏净宗学会版另收「占卜铜钱制作」，弘化社版无此篇。
- **应验状态**：应验（0）/ 待验证（1，默认）/ 不应验（2），编码固定不依赖枚举顺序。
- **事件与标签**：一条记录可以归属一个事件、挂多个标签。编辑页选择已有或现场新建；列表按事件和标签（并集）筛选，事件项带条数；长按进入多选，批量归属事件、批量加/去标签；设置页「事件管理」支持新建、编辑、归档、删除（删除事件不删记录）。
- **分享记录**：详情页右上角「分享记录」可选择分享为图片（1080 宽浅色记录卡片）、保存图片到相册、分享为纯文本或复制文字，可勾选是否带上事件、标签和备注；多选记录后点「分享」可按时间正序/倒序生成汇总长图或保存到相册（不含备注）。图片存进相册「灵课记」文件夹，内容过长或条数过多时自动截断并提示。
- **整份备份与恢复**：设置 → 备份与恢复。
  - 手动备份：写进 `Download/灵课记备份`，或通过系统分享面板存到其他位置。
  - 备份内容：记录、标签、事件、设置（WebDAV 密码、自动备份、更新状态与 AI 模型配置只留在本机，不写入备份）、AI 解读（每条记录最新一份；只导入记录不合并解读）。
  - 两种恢复：**覆盖恢复**（先在公共目录保存 `lingkeji-before-restore-` 副本，失败落应用内目录，两边都失败需二次确认；SQLite 单事务替换，失败整体回滚）和**只导入记录**（按时间到分钟、课号、所问事项、备注、应验状态判重，按名称复用标签和事件）。
  - 旧版 `lingqianji.backup`、`guanyinLingke.backup` v1 与 `lingqianji.fullBackup`、`guanyinLingke.fullBackup` 备份文件仍可读取并走恢复流程。
  - **WebDAV 云端备份**：配置自己的 WebDAV（坚果云、Nextcloud 等），支持测试连接、上传、列出、下载、删除；默认目录 `/lingkeji`。
  - **自动备份**：每次打开 / 每天 / 每 3 天 / 每周，可分别开启本机与云端；内容没变不重复写；退后台没传完下次启动补传；本机自动备份保留 180 天、最多 300 份，云端保留 30 天、最多 60 份，手动备份不参与自动清理。
- **AI 解读（可选，默认关闭）**：先在「我的 → AI 解读」配置自己的模型：预设 DeepSeek / 通义千问 / Kimi / 硅基流动 / 自定义，填接口地址（OpenAI 兼容，只接受 `https://`，本机回环地址可用 `http://`）、API Key、模型名，可点「获取模型」用同一 Key 拉 `GET /models` 列表挑一个，支持「开启思考」开关（仅对 DeepSeek 预设下发 `thinking` 参数）与「测试连接」。配置只保存在本机 `app_setting`（`ai_` 前缀），不随备份导出，也不进日志。记录详情页原书课文之后多出 AI 解读区块：未配置时只显示引导卡、不联网；已配置时点「请 AI 解读」先弹出「发送前确认」面板——预览的就是将要发送的全文（课种与底本、课号卦名、原文课文，所问事项默认勾选、个人备注默认关闭，标签 / 事件 / 应验状态 / 其它记录永不发送），按接口域名首次勾选同意并记住；确认后由手机直连服务商流式生成（SSE `choices[0].delta.content`，`reasoning_content` 不展示不保存），固定三段输出「卦意直解 / 关键提示 / 行动建议」，卡片带 ✨「AI 生成」标记和固定免责声明。每条记录只保留最新一份解读（重新解读覆盖），中途停止或返回会保留已生成部分并保存；分享长图和纯文本分享不带 AI 摘要；解读随完整备份导出与覆盖恢复。
- **应用内更新**：设置页底部版本行可手动检查更新，启动后延迟自动检查；支持清单解析、多源下载、断点续传、大小与 sha256 校验、系统安装和下载完成通知。更新地址与 zhanchaApp 同一套约定：主清单在缤纷云 `lingkeji-packages` 桶，安装包走 CNB `letcodeflyaway/lingkeji-release` / R2（可选）/ 本仓库 GitHub Release，落地页在 <https://learningmorelife.github.io/lingkeji/>。详见 [docs/in-app-update.md](docs/in-app-update.md)。

## 数据底本

默认底本为《观世音菩萨感应灵课》弘化社藏版（依印光大师永久纪念会、苏州报国寺弘化社藏版及流通处民国三十六年四月初版，繁体字转成简体字），逐字校对三十二课与卷首说明后录入，该底本卷首无「占卜铜钱制作」一篇；另两版为灵岩山寺流通版（依灵岩山寺流通影印本繁体字转成简体字，卷首四篇含「占卜铜钱制作」）与华藏净宗学会版（据 CH40-001-01 电子书录入）；《观音感应灵课石印流通序》据石印流通本附录。应用内「我的 → 内容包 → 观音灵课 → 课本版本」可在三版间切换，切换只改变课文与卷首说明用字，不影响已有记录和备份；该选择保存在 `app_setting.guanyin_edition`（缺失或未知值回退默认弘化社版），并随完整备份导出/恢复。校对记录、底本异文及 PDF 排版异常的处理见 [docs/lesson_source_notes.md](docs/lesson_source_notes.md)。

数据校验：32 课、课号 1–32、32 个五位 0/1 卦象互不重复且覆盖全部五位组合、偈语四句、释卦词四段；由 `LessonRepository.fromJsonString` 在加载时强制校验，并有自动化测试覆盖。

关帝灵签以泉州通淮关岳庙《关圣灵签》一百签为底本（泉州历史网文字整理本，参校台湾通行本），每签收录签题、干支与吉格，以及签诗、圣意、东坡解、碧仙注、解曰、释义、占验、故事八个分区。底本处理规则、校改清单与异文说明见 [docs/guandi_source_notes.md](docs/guandi_source_notes.md)。

## 工程结构

```text
lib/
  main.dart / app.dart / app_theme.dart
  ai/          ai_config.dart（预设与地址校验）, ai_error.dart（错误映射）,
               ai_settings.dart（本机配置读写）, ai_prompt.dart（提示词与发送正文）,
               ai_client.dart（OpenAI 兼容直连 + SSE 流式 + /models）,
               ai_response_parser.dart（三段正文解析）
  models/      lesson.dart, lesson_record.dart, verification_status.dart,
               coin_pattern.dart, record_tag.dart, record_event.dart,
               divination_pack.dart, pack_registry.dart, pack_labels.dart
  data/        lesson_repository.dart, record_db.dart, tag_storage.dart, tag_db.dart,
               event_db.dart, app_settings_db.dart, ai_analysis_store.dart,
               backup_service.dart（旧 v1 兼容）,
               full_backup_service.dart, restore_flow.dart, backup_settings.dart,
               backup_io.dart, local_backup_store.dart, recovery_copy.dart,
               auto_backup.dart, auto_backup_lifecycle.dart, webdav_client.dart
  update/      app_update_config.dart, app_update_manifest.dart,
               app_update_downloader.dart, app_update_service.dart,
               app_update_installer.dart, app_update_store.dart, app_update_ui.dart,
               app_version_info.dart
  pages/       main_page.dart, record_list_page.dart, record_edit_page.dart,
               record_detail_page.dart, lesson_lookup_page.dart,
               lesson_detail_page.dart, original_notes_page.dart,
               settings_page.dart, ai_settings_page.dart, ai_analysis_page.dart,
               backup_page.dart, local_backup_page.dart,
               cloud_backup_page.dart, webdav_settings_page.dart, event_list_page.dart
  widgets/     coin_pattern_input.dart, coin_pattern_display.dart, lesson_content.dart,
               record_card.dart, verification_selector.dart, tag_editor.dart,
               event_picker.dart, progress_dialog.dart, action_sheet.dart,
               inline_error_banner.dart, settings_widgets.dart,
               app_card.dart, lesson_preview_card.dart,
               ai_card.dart, ai_analysis_panel.dart, ai_consent_sheet.dart
  share/       share_image_style.dart, image_saver.dart, record_share.dart
  utils/       date_time_format.dart
assets/data/guanyin_lingke_honghuashe.json, guanyin_lingke_lingyan.json,
              guanyin_lingke_huazang.json, wenshu_gua.json, guandi_lingqian.json
android/       原生通道：LocalBackupStore.java（Download/灵课记备份）、
               MainActivity.kt（更新安装/通知、备份权限回调）、FileProvider 配置
docs/          lesson_source_notes.md, guandi_source_notes.md, app_icon.png
tool/          generate_icon_test.dart（生成「课字印」应用图标，Windows 下使用）
test/          数据、卦象、SQLite 升级、标签事件、整份备份、自动备份、WebDAV、更新、界面测试
```

## 开发与验证

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

- 当前依赖：`flutter_localizations`（SDK）、`sqflite`、`path`、`file_picker`、`crypto`、`package_info_plus`、`path_provider`、`share_plus`、`url_launcher`、`xml`；测试额外使用 `sqflite_common_ffi`。
- 应用图标为方案 C「课字印」，`docs/app_icon.png` 为 512px 预览；各密度 `android/app/src/main/res/mipmap-*/ic_launcher.png` 已生成。
- 网络权限：`INTERNET` 用于检查更新、用户主动配置的 WebDAV 和用户主动发起的 AI 解读（直连用户填写的接口地址）；`usesCleartextTraffic` 仅为局域网 `http://` WebDAV 与本机回环 http 模型接口，更新清单与安装包只接受 `https://`，AI 接口也只接受 `https://`（`localhost` / `127.0.0.1` / `10.0.2.2` 例外）。旧系统备份到 `Download` 需要存储权限（已按系统版本封顶）。
- 应用内更新配置：`lib/update/app_update_config.dart` 里写死兜底清单（`LearningMoreLife/lingkeji` 仓库最新 Release 的 `latest.json`）和下载页地址（`https://learningmorelife.github.io/lingkeji/`）；主清单与 CNB/R2 备用清单由 CI 通过构建参数 `--dart-define=UPDATE_MANIFEST_URL=...`、`UPDATE_MANIFEST_CNB=...`、`UPDATE_MANIFEST_R2=...` 注入。清单沿用 zhanchaApp 的 `latest.json` 约定：按 ABI 列出版本 code、大小、sha256 和下载地址，安装包地址只接受 https；下载时校验大小，提供 sha256 时强制校验。
- **签名与发版**：正式包使用独立 keystore（`D:\02_software_data\lingkeji-signing\upload-keystore.jks`），`android/app/build.gradle.kts` 会读 `android/key.properties` 用正式签名，本机没有该文件时退回 debug 签名；仓库 Actions secrets 已配置，打 tag `v*` 即触发 `.github/workflows/release.yml` 发布。详见 [docs/release.md](docs/release.md)。
- 构建环境说明：`android/` 使用腾讯云 Gradle 镜像与阿里云 Maven 镜像，并固定 `buildToolsVersion = "35.0.0"` 以复用本机已安装的 Android SDK 组件；在其它网络环境可改回官方源或按本机 SDK 调整。
