import 'dart:async';

import 'package:flutter/material.dart';

import '../data/backup_service.dart';
import '../data/event_db.dart';
import '../data/lesson_repository.dart';
import '../data/record_db.dart';
import '../models/record_tag.dart';
import '../update/app_update_config.dart';
import '../update/app_update_service.dart';
import '../update/app_update_ui.dart';
import 'lesson_lookup_page.dart';
import 'record_list_page.dart';

/// 底部导航只有两个入口：我的记录 / 灵课查阅。
class MainPage extends StatefulWidget {
  const MainPage({
    super.key,
    required this.repository,
    this.store,
    this.tagSource,
    this.eventSource,
    this.fileIo,
    this.clock,
  });

  final LessonRepository repository;
  final RecordStore? store;
  final TagSource? tagSource;
  final EventSource? eventSource;
  final BackupFileIo? fileIo;
  final DateTime Function()? clock;

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> with WidgetsBindingObserver {
  int _index = 0;
  Timer? _updateTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
            repository: widget.repository,
            store: widget.store,
            tagSource: widget.tagSource,
            eventSource: widget.eventSource,
            clock: widget.clock,
          ),
          LessonLookupPage(repository: widget.repository),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (int value) => setState(() => _index = value),
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.article_outlined),
            selectedIcon: Icon(Icons.article),
            label: '我的记录',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: '灵课查阅',
          ),
        ],
      ),
    );
  }
}
