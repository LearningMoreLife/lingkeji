# 观音灵课

独立、完全离线的 Android 应用（Flutter / Dart + SQLite），用于记录与查阅印光大师作序的《观世音菩萨感应灵课》三十二课本。

- 应用名：观音灵课
- 工程名：`guanyin_lingke`
- 包名：`com.guanyin.lingke`
- 数据库：`guanyin_lingke.db`（SQLite v1，单表 `lesson_record`）
- 灵课资料：`assets/data/guanyin_lingke.json`（随安装包提供）
- 无账号、无联网、无随机抽签、无模拟投币

## 功能

- **我的记录**：按求课时间倒序的列表，搜索课号 / 卦名 / 所问事项 / 备注；新增与编辑共用页面；详情页可直接修改应验状态（点击即保存，失败回退原状态）；删除前确认。
- **五钱卦象输入**：固定顺序金、木、水、火、土，每个位置独立切换「未输入 → 字面 → 幕面（○）→ 未输入」，支持重置；与课号输入同步，五个位置全部确定后自动匹配对应灵课。未输入与全部幕面（`00000`，第三十二课绝迹卦）严格区分。
- **灵课查阅**：按课号顺序浏览三十二课、课号精确查询、卦名 / 偈语 / 释卦词关键词搜索、五钱卦象反查、完整课文展示；只读，不产生个人记录。顶部「原书说明」收录石印流通序、占卜铜钱制作及使用方法、印光大师法语、三十二感应课偈、制版流通缘起。
- **应验状态**：应验（0）/ 待验证（1，默认）/ 不应验（2），编码固定不依赖枚举顺序。
- **本地备份与恢复**：我的记录 → 右上角操作 → 备份与恢复；通过系统文件选择器导出/选择 JSON。恢复前完整校验应用标识、格式版本、课本次版本、字段类型、课号 1–32、应验状态、主键唯一，并展示备份时间、备份条数、当前条数与覆盖警告（空备份覆盖非空数据库有额外提醒）；确认后在 SQLite 事务中清空并写入，失败整体回滚。

## 数据底本

主底本为华藏净宗学会《观世音菩萨感应灵课》电子书（书籍编号 CH40-001-01），逐页校对三十二课原文后录入；《观音感应灵课石印流通序》据石印流通本补录。与其它整理版的差异及校对记录见 [docs/lesson_source_notes.md](docs/lesson_source_notes.md)。

数据校验：32 课、课号 1–32、32 个五位 0/1 卦象互不重复且覆盖全部五位组合、偈语四句、释卦词四段；由 `LessonRepository.fromJsonString` 在加载时强制校验，并有自动化测试覆盖。

## 工程结构

```text
lib/
  main.dart / app.dart / app_theme.dart
  models/      lesson.dart, lesson_record.dart, verification_status.dart, coin_pattern.dart
  data/        lesson_repository.dart, record_db.dart, backup_service.dart
  pages/       main_page.dart, record_list_page.dart, record_edit_page.dart,
               record_detail_page.dart, lesson_lookup_page.dart,
               lesson_detail_page.dart, original_notes_page.dart
  widgets/     coin_pattern_input.dart, coin_pattern_display.dart, lesson_content.dart,
               record_card.dart, verification_selector.dart, backup_sheet.dart,
               app_card.dart, lesson_preview_card.dart
  utils/       date_time_format.dart
assets/data/guanyin_lingke.json
docs/          lesson_source_notes.md, app_icon.png
tool/          generate_icon_test.dart（生成「课字印」应用图标，Windows 下使用）
test/          数据、卦象、SQLite、备份、界面流程自动化测试
```

## 开发与验证

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

- 当前依赖：`flutter_localizations`（SDK）、`sqflite`、`path`、`file_picker`；测试额外使用 `sqflite_common_ffi`。
- 应用图标为方案 C「课字印」，`docs/app_icon.png` 为 512px 预览；各密度 `android/app/src/main/res/mipmap-*/ic_launcher.png` 已生成。
- 应用不申请网络权限，所有功能离线可用。
- 构建环境说明：`android/` 使用腾讯云 Gradle 镜像与阿里云 Maven 镜像，并固定 `buildToolsVersion = "35.0.0"` 以复用本机已安装的 Android SDK 组件；在其它网络环境可改回官方源或按本机 SDK 调整。
- `app-release.apk` 目前使用 debug 签名，适合自用侧载；如需对外分发或保证换机后可覆盖升级，请先配置正式 keystore。
