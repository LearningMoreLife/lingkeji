import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/data/backup_settings.dart';
import 'package:lingkeji/data/full_backup_service.dart';
import 'package:lingkeji/data/local_backup_store.dart';
import 'package:lingkeji/pages/backup_page.dart';

class _FakeBackup implements FullBackupApi {
  int collectCalls = 0;

  @override
  Future<BackupSummary> currentSummary() async => BackupSummary(
    exportedAt: DateTime(2026, 12, 15, 15, 30),
    appVersion: '1.0.0',
    formatVersion: kFullBackupFormatVersion,
    records: 2,
    tags: 1,
    events: 0,
  );

  @override
  Future<FullBackupData> collect({String appVersion = ''}) async {
    collectCalls++;
    return FullBackupData(
      tables: <String, List<Map<String, Object?>>>{
        'lesson_record': <Map<String, Object?>>[],
      },
      exportedAt: DateTime(2026, 12, 15, 15, 30),
      appVersion: appVersion,
    );
  }

  @override
  Future<RestoreResult> restoreReplace(FullBackupData data) async =>
      const RestoreResult(records: 0, tags: 0, events: 0);

  @override
  Future<BackupMergeResult> mergeRecords(FullBackupData data) async =>
      const BackupMergeResult(
        imported: 0,
        duplicates: 0,
        createdTags: 0,
        createdEvents: 0,
      );
}

class _FakeAutoStore implements AutoBackupStore {
  AutoBackupSettings settings = const AutoBackupSettings();
  AutoBackupStatus status = const AutoBackupStatus();

  @override
  Future<AutoBackupSettings> loadSettings() async => settings;

  @override
  Future<void> saveSettings(AutoBackupSettings next) async => settings = next;

  @override
  Future<AutoBackupStatus> loadStatus() async => status;

  @override
  Future<void> saveStatus(AutoBackupStatus next) async => status = next;
}

class _FakeLocal implements LocalBackupApi {
  final List<String> writes = <String>[];
  final List<String> contents = <String>[];

  @override
  Future<void> write(String fileName, List<int> bytes) async {
    writes.add(fileName);
    contents.add(utf8.decode(bytes));
  }

  @override
  Future<List<LocalBackupEntry>> list() async => const <LocalBackupEntry>[];

  @override
  Future<List<int>> read(LocalBackupEntry entry) async => const <int>[];

  @override
  Future<void> delete(LocalBackupEntry entry) async {}

  @override
  Future<String> folderLabel() async => 'Download/灵课记备份';

  @override
  Future<bool> hasFolderAccess() async => false;

  @override
  Future<bool> requestFolderAccess() async => false;

  @override
  Future<bool> needsStoragePermission() async => false;

  @override
  Future<bool> requestStoragePermission() async => true;
}

void main() {
  testWidgets('备份页显示概况、入口与未配置云端提示', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final _FakeBackup fake = _FakeBackup();
    await tester.pumpWidget(
      MaterialApp(
        home: BackupPage(
          service: fake,
          loadSettings: () async => const BackupSettings(),
          loadAppVersion: () async => '1.0.0',
          autoBackupStore: _FakeAutoStore(),
          localStore: _FakeLocal(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2 条记录 · 1 个标签 · 0 个事件'), findsOneWidget);
    expect(find.text('未开启，数据只在你手动备份时保存'), findsOneWidget);
    expect(find.text('备份到本机'), findsOneWidget);
    expect(find.text('分享备份文件'), findsOneWidget);
    expect(find.text('恢复本机备份'), findsOneWidget);
    expect(find.text('还没有配置，备份只留在手机里'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('backup-cloud-restore')),
      findsNothing,
    );
    expect(fake.collectCalls, 0);
  });

  testWidgets('分享备份生成带日期的 lingkeji-backup 全量快照', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? fileName;
    String? content;
    final _FakeBackup fake = _FakeBackup();
    await tester.pumpWidget(
      MaterialApp(
        home: BackupPage(
          service: fake,
          loadSettings: () async => const BackupSettings(),
          loadAppVersion: () async => '1.0.0',
          autoBackupStore: _FakeAutoStore(),
          localStore: _FakeLocal(),
          shareBackup: (String name, String text) async {
            fileName = name;
            content = text;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('backup-share-tile')));
    await tester.pumpAndSettle();

    expect(fake.collectCalls, 1);
    expect(fileName, startsWith('lingkeji-backup-'));
    expect(fileName, endsWith('.json'));
    expect(content, contains(kFullBackupKind));
  });

  testWidgets('备份到本机写入 lingkeji-backup 文件并提示文件名', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final _FakeLocal local = _FakeLocal();
    await tester.pumpWidget(
      MaterialApp(
        home: BackupPage(
          service: _FakeBackup(),
          loadSettings: () async => const BackupSettings(),
          loadAppVersion: () async => '1.0.0',
          autoBackupStore: _FakeAutoStore(),
          localStore: local,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('backup-save-local-tile')),
    );
    await tester.pumpAndSettle();

    expect(local.writes, hasLength(1));
    expect(local.writes.single, startsWith('lingkeji-backup-'));
    expect(find.textContaining('已备份到本机：lingkeji-backup-'), findsOneWidget);
  });

  testWidgets('本机成功、云端失败时，概览里显示云端失败原因', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final _FakeAutoStore auto = _FakeAutoStore()
      ..settings = const AutoBackupSettings(
        localEnabled: true,
        cloudEnabled: true,
        localConsent: true,
      )
      ..status = const AutoBackupStatus(
        lastErrorLocal: '',
        lastErrorCloud: '服务器返回 500',
      );
    await tester.pumpWidget(
      MaterialApp(
        home: BackupPage(
          service: _FakeBackup(),
          loadSettings: () async => const BackupSettings(),
          loadAppVersion: () async => '1.0.0',
          autoBackupStore: auto,
          localStore: _FakeLocal(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('有去向失败：服务器返回 500'), findsOneWidget);
    expect(find.text('有去向失败：'), findsNothing);
  });
}
