# 灵课记

独立 Android 应用（Flutter / Dart + SQLite），用于记录与查阅三个占卜课种：《观世音菩萨感应灵课》三十二课、文殊占筮法三十六卦、关帝灵签一百签。

- 应用名：灵课记
- 工程名：`lingkeji`
- 包名：`com.zhanbu.lingkeji`
- 数据库：`lingkeji.db`（SQLite v3：`lesson_record`、`tag`、`record_tag`、`event`、`app_setting`）
- 内容资料：`assets/data/guanyin_lingke.json`（观音灵课 32 课）、`assets/data/wenshu_gua.json`（文殊卦 36 卦）、`assets/data/guandi_lingqian.json`（关帝灵签 100 签），随安装包提供
- 无账号、无云同步、无随机抽签、无模拟投币；仅在检查应用更新或用户主动配置 WebDAV 备份时联网

## 功能

- **我的记录**：按求课时间倒序的列表，搜索课号 / 卦名 / 所问事项 / 备注；新增与编辑共用页面；详情页可直接修改应验状态（点击即保存，失败回退原状态）；删除前确认。
- **五钱卦象输入**：固定顺序金、木、水、火、土，每个位置独立切换「未输入 → 字面 → 幕面（○）→ 未输入」，支持重置；与课号输入同步，五个位置全部确定后自动匹配对应灵课。未输入与全部幕面（`00000`，第三十二课绝迹卦）严格区分。
- **灵课查阅**：按课号顺序浏览三十二课、课号精确查询、卦名 / 偈语 / 释卦词关键词搜索、五钱卦象反查、完整课文展示；只读，不产生个人记录。顶部「原书说明」收录石印流通序、占卜铜钱制作及使用方法、印光大师法语、三十二感应课偈、制版流通缘起。
- **应验状态**：应验（0）/ 待验证（1，默认）/ 不应验（2），编码固定不依赖枚举顺序。
- **事件与标签**：一条记录可以归属一个事件、挂多个标签。编辑页选择已有或现场新建；列表按事件和标签（并集）筛选，事件项带条数；长按进入多选，批量归属事件、批量加/去标签；设置页「事件管理」支持新建、编辑、归档、删除（删除事件不删记录）。
- **整份备份与恢复**：设置 → 备份与恢复。
  - 手动备份：写进 `Download/灵课记备份`，或通过系统分享面板存到其他位置。
  - 备份内容：记录、标签、事件、设置（WebDAV 密码、自动备份与更新状态只留在本机，不写入备份）。
  - 两种恢复：**覆盖恢复**（先在公共目录保存 `lingkeji-before-restore-` 副本，失败落应用内目录，两边都失败需二次确认；SQLite 单事务替换，失败整体回滚）和**只导入记录**（按时间到分钟、课号、所问事项、备注、应验状态判重，按名称复用标签和事件）。
  - 旧版 `lingqianji.backup`、`guanyinLingke.backup` v1 与 `lingqianji.fullBackup`、`guanyinLingke.fullBackup` 备份文件仍可读取并走恢复流程。
  - **WebDAV 云端备份**：配置自己的 WebDAV（坚果云、Nextcloud 等），支持测试连接、上传、列出、下载、删除；默认目录 `/lingkeji`。
  - **自动备份**：每次打开 / 每天 / 每 3 天 / 每周，可分别开启本机与云端；内容没变不重复写；退后台没传完下次启动补传；本机自动备份保留 180 天、最多 300 份，云端保留 30 天、最多 60 份，手动备份不参与自动清理。
- **应用内更新**：设置页底部版本行可手动检查更新，启动后延迟自动检查；支持清单解析、多源下载、断点续传、大小与 sha256 校验、系统安装和下载完成通知。**更新源地址目前留空占位**：未配置时检查更新会提示「尚未配置更新源」，不会误下载其他应用的包。

## 数据底本

主底本为华藏净宗学会《观世音菩萨感应灵课》电子书（书籍编号 CH40-001-01），逐页校对三十二课原文后录入；《观音感应灵课石印流通序》据石印流通本补录。与其它整理版的差异及校对记录见 [docs/lesson_source_notes.md](docs/lesson_source_notes.md)。

数据校验：32 课、课号 1–32、32 个五位 0/1 卦象互不重复且覆盖全部五位组合、偈语四句、释卦词四段；由 `LessonRepository.fromJsonString` 在加载时强制校验，并有自动化测试覆盖。

关帝灵签以泉州通淮关岳庙《关圣灵签》一百签为底本（泉州历史网文字整理本，参校台湾通行本），每签收录签题、干支与吉格，以及签诗、圣意、东坡解、碧仙注、解曰、释义、占验、故事八个分区。底本处理规则、校改清单与异文说明见 [docs/guandi_source_notes.md](docs/guandi_source_notes.md)。

## 工程结构

```text
lib/
  main.dart / app.dart / app_theme.dart
  models/      lesson.dart, lesson_record.dart, verification_status.dart,
               coin_pattern.dart, record_tag.dart, record_event.dart
  data/        lesson_repository.dart, record_db.dart, tag_storage.dart, tag_db.dart,
               event_db.dart, app_settings_db.dart, backup_service.dart（旧 v1 兼容）,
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
               settings_page.dart, backup_page.dart, local_backup_page.dart,
               cloud_backup_page.dart, webdav_settings_page.dart, event_list_page.dart
  widgets/     coin_pattern_input.dart, coin_pattern_display.dart, lesson_content.dart,
               record_card.dart, verification_selector.dart, tag_editor.dart,
               event_picker.dart, progress_dialog.dart, action_sheet.dart,
               inline_error_banner.dart, settings_widgets.dart,
               app_card.dart, lesson_preview_card.dart
  utils/       date_time_format.dart
assets/data/guanyin_lingke.json, wenshu_gua.json, guandi_lingqian.json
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
- 网络权限：`INTERNET` 用于检查更新和用户主动配置的 WebDAV；`usesCleartextTraffic` 仅为局域网 `http://` WebDAV，更新清单与安装包只接受 `https://`。旧系统备份到 `Download` 需要存储权限（已按系统版本封顶）。
- 应用内更新配置：在 `lib/update/app_update_config.dart` 或构建参数 `--dart-define=UPDATE_MANIFEST_URL=...`、`UPDATE_MANIFEST_CNB=...`、`UPDATE_MANIFEST_R2=...`、`UPDATE_MANIFEST_MIRROR=...`、`UPDATE_DOWNLOAD_PAGE=...` 填入自己的 `latest.json` 与下载页地址。清单沿用 zhanchaApp 的 `latest.json` 约定：按 ABI 列出版本 code、大小、sha256 和下载地址，安装包地址只接受 https；下载时校验大小，提供 sha256 时强制校验。
- **签名注意**：当前 `android/app/build.gradle.kts` 的 release 仍使用 debug 签名。正式发布并启用应用内覆盖升级前，必须改用固定 keystore 签名，否则新包无法覆盖安装旧包。
- 构建环境说明：`android/` 使用腾讯云 Gradle 镜像与阿里云 Maven 镜像，并固定 `buildToolsVersion = "35.0.0"` 以复用本机已安装的 Android SDK 组件；在其它网络环境可改回官方源或按本机 SDK 调整。
