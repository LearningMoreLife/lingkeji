import 'dart:async';

import 'package:flutter/material.dart';

import '../data/backup_service.dart';
import '../data/data_revision.dart';
import '../data/display_settings.dart';
import '../data/event_db.dart';
import '../data/pack_catalog.dart';
import '../data/pack_registry.dart';
import '../data/pack_settings.dart';
import '../data/record_db.dart';
import '../models/record_tag.dart';
import '../update/app_update_config.dart';
import '../update/app_update_service.dart';
import '../update/app_update_ui.dart';
import 'lesson_lookup_page.dart';
import 'record_list_page.dart';
import 'settings_page.dart';

/// 底部导航三个入口：记录 / 查阅 / 我的（设置与内容包）。
class MainPage extends StatefulWidget {
  const MainPage({
    super.key,
    required this.catalog,
    this.store,
    this.tagSource,
    this.eventSource,
    this.fileIo,
    this.clock,
    this.packSettings,
    this.displaySettings,
    required this.onSelectGuanyinEdition,
  });

  final PackCatalog catalog;
  final RecordStore? store;
  final TagSource? tagSource;
  final EventSource? eventSource;
  final BackupFileIo? fileIo;
  final DateTime Function()? clock;
  final PackSettingsSource? packSettings;
  final DisplaySettingsSource? displaySettings;
  final Future<bool> Function(String editionId) onSelectGuanyinEdition;

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> with WidgetsBindingObserver {
  int _index = 0;
  Timer? _updateTimer;
  Set<String> _enabledPackIds = kAllPackIds.toSet();

  /// 数据整体变化（覆盖恢复 / 只导入）时递增，传给记录页触发重新加载
  int _dataRevision = kDataRevision.value;

  PackSettingsSource get _packSettings =>
      widget.packSettings ?? const AppPackSettings();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    kDataRevision.addListener(_onDataRevisionChanged);
    _loadEnabledPacks();
    _scheduleUpdateWork();
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    kDataRevision.removeListener(_onDataRevisionChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onDataRevisionChanged() {
    if (!mounted) return;
    // 恢复会连同「内容包开关」一起换掉，所以两样都要重读
    _loadEnabledPacks();
    setState(() => _dataRevision = kDataRevision.value);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    promptPendingInstall(context);
  }

  Future<void> _loadEnabledPacks() async {
    try {
      final Set<String>? ids = await _packSettings.loadEnabledPackIds();
      if (!mounted || ids == null || ids.isEmpty) return;
      setState(() => _enabledPackIds = ids);
    } catch (e) {
      debugPrint('读取内容包开关失败：$e');
    }
  }

  Future<bool> _setPackEnabled(String packId, bool enabled) async {
    final Set<String> next = Set<String>.of(_enabledPackIds);
    if (enabled) {
      next.add(packId);
    } else {
      next.remove(packId);
    }
    if (next.isEmpty) return false;
    try {
      await _packSettings.saveEnabledPackIds(next);
    } catch (e) {
      debugPrint('保存内容包开关失败：$e');
      return false;
    }
    if (mounted) setState(() => _enabledPackIds = next);
    return true;
  }

  void _scheduleUpdateWork() {
    if (UpdateService.instance.isTestEnvironment) return;
    _updateTimer = Timer(kStartupCheckDelay, () async {
      if (!mounted) return;
      await promptPendingInstall(context);
      if (!mounted) return;
      await autoCheckForUpdate(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: <Widget>[
          RecordListPage(
            catalog: widget.catalog,
            enabledPackIds: _enabledPackIds,
            revision: _dataRevision,
            store: widget.store,
            tagSource: widget.tagSource,
            eventSource: widget.eventSource,
            clock: widget.clock,
            displaySettings: widget.displaySettings,
          ),
          LessonLookupPage(
            catalog: widget.catalog,
            enabledPackIds: _enabledPackIds,
          ),
          SettingsPage(
            catalog: widget.catalog,
            enabledPackIds: _enabledPackIds,
            onTogglePack: _setPackEnabled,
            onSelectGuanyinEdition: widget.onSelectGuanyinEdition,
            store: widget.store,
            tagSource: widget.tagSource,
            eventSource: widget.eventSource,
            clock: widget.clock,
            displaySettings: widget.displaySettings,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (int value) => setState(() => _index = value),
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.article_outlined),
            selectedIcon: Icon(Icons.article),
            label: '记录',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: '查阅',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: '我的',
          ),
        ],
      ),
    );
  }
}
