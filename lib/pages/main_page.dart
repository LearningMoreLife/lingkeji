import 'package:flutter/material.dart';

import '../data/backup_service.dart';
import '../data/lesson_repository.dart';
import '../data/record_db.dart';
import 'lesson_lookup_page.dart';
import 'record_list_page.dart';

/// 底部导航只有两个入口：我的记录 / 灵课查阅。
class MainPage extends StatefulWidget {
  const MainPage({
    super.key,
    required this.repository,
    this.store,
    this.fileIo,
    this.clock,
  });

  final LessonRepository repository;
  final RecordStore? store;
  final BackupFileIo? fileIo;
  final DateTime Function()? clock;

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: <Widget>[
          RecordListPage(
            repository: widget.repository,
            store: widget.store,
            fileIo: widget.fileIo,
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
