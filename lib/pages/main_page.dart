import 'dart:async';

import 'package:flutter/material.dart';

import '../data/backup_service.dart';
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
  });

  final PackCatalog catalog;
  final RecordStore? store;
  final TagSource? tagSource;
  final EventSource? eventSource;
  final BackupFileIo? fileIo;
  final DateTime Function()? clock;
  final PackSettingsSource? packSettings;

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> with WidgetsBindingObserver {
  int _index = 0;
  Timer? _updateTimer;
  Set<String> _enabledPackIds = kAllPackIds.toSet();

  PackSettingsSource get _packSettings =>
      widget.packSettings ?? const AppPackSettings();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadEnabledPacks();
    _scheduleUpdateWork();
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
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
            store: widget.store,
            tagSource: widget.tagSource,
            eventSource: widget.eventSource,
            clock: widget.clock,
          ),
          LessonLookupPage(
            catalog: widget.catalog,
            enabledPackIds: _enabledPackIds,
          ),
          SettingsPage(
            catalog: widget.catalog,
            enabledPackIds: _enabledPackIds,
            onTogglePack: _setPackEnabled,
            store: widget.store,
            tagSource: widget.tagSource,
            eventSource: widget.eventSource,
            clock: widget.clock,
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