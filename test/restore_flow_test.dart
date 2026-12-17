import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/data/auto_backup.dart';
import 'package:lingkeji/data/backup_settings.dart';
import 'package:lingkeji/data/data_revision.dart';
import 'package:lingkeji/data/full_backup_service.dart';
import 'package:lingkeji/data/local_backup_store.dart';
import 'package:lingkeji/data/recovery_copy.dart';
import 'package:lingkeji/data/restore_flow.dart';

class _FakeBackupApi implements FullBackupApi {
  int mergeCalls = 0;
  int replaceCalls = 0;

  @override
  Future<BackupSummary> currentSummary() async => BackupSummary(
    exportedAt: DateTime(2026, 12, 15, 15, 30),
    appVersion: '1.0.0',
    formatVersion: kFullBackupFormatVersion,
    records: 1,
    tags: 0,
    events: 0,
  );

  @override
  Future<FullBackupData> collect({String appVersion = ''}) async =>
      FullBackupData(
        tables: const <String, List<Map<String, Object?>>>{},
        exportedAt: DateTime(2026, 12, 15, 15, 30),
        appVersion: appVersion,
      );

  @override
  Future<RestoreResult> restoreReplace(FullBackupData data) async {
    replaceCalls++;
    return const RestoreResult(records: 1, tags: 0, events: 0);
  }

  @override
  Future<BackupMergeResult> mergeRecords(FullBackupData data) async {
    mergeCalls++;
    return const BackupMergeResult(
      imported: 1,
      duplicates: 0,
      createdTags: 0,
      createdEvents: 0,
    );
  }
}

class _FakeAutoStore implements AutoBackupStore {
  @override
  Future<AutoBackupSettings> loadSettings() async => const AutoBackupSettings();

  @override
  Future<void> saveSettings(AutoBackupSettings settings) async {}

  @override
  Future<AutoBackupStatus> loadStatus() async => const AutoBackupStatus();

  @override
  Future<void> saveStatus(AutoBackupStatus status) async {}
}

class _FakeCopies implements RecoveryCopyApi {
  @override
  Future<RecoveryCopyPlacement> write(String fileName, List<int> bytes) async =>
      RecoveryCopyPlacement(
        fileName: fileName,
        place: RecoveryCopyPlace.download,
      );

  @override
  Future<List<LocalBackupEntry>> listPrivate() async =>
      const <LocalBackupEntry>[];

  @override
  Future<List<int>> readPrivate(LocalBackupEntry entry) async => const <int>[];

  @override
  Future<void> deletePrivate(LocalBackupEntry entry) async {}
}

FullBackupData _backupData() => FullBackupData(
  tables: const <String, List<Map<String, Object?>>>{},
  exportedAt: DateTime(2026, 12, 15, 15, 30),
  appVersion: '1.0.0',
);

Future<void> _startFlow(
  WidgetTester tester,
  RestoreFlow flow,
  FullBackupData data,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => TextButton(
            key: const ValueKey<String>('start-restore'),
            onPressed: () =>
                flow.run(context, data: data, sourceLabel: 'backup.json'),
            child: const Text('恢复'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey<String>('start-restore')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('只导入记录成功后，通知首页刷新数据', (WidgetTester tester) async {
    final _FakeBackupApi api = _FakeBackupApi();
    final RestoreFlow flow = RestoreFlow(
      api: api,
      recoveryCopies: _FakeCopies(),
      autoBackup: AutoBackupController(store: _FakeAutoStore()),
    );
    final int before = kDataRevision.value;

    await _startFlow(tester, flow, _backupData());
    await tester.tap(find.text('只导入记录'));
    await tester.pumpAndSettle();
    expect(api.mergeCalls, 1);
    // 数据在弹「导入完成」之前就已经变了，长驻页面此时收到通知
    expect(kDataRevision.value, before + 1);

    await tester.tap(find.text('回到首页'));
    await tester.pumpAndSettle();
    expect(kDataRevision.value, before + 1);
  });

  testWidgets('覆盖恢复成功后，通知首页刷新数据', (WidgetTester tester) async {
    final _FakeBackupApi api = _FakeBackupApi();
    final RestoreFlow flow = RestoreFlow(
      api: api,
      recoveryCopies: _FakeCopies(),
      autoBackup: AutoBackupController(store: _FakeAutoStore()),
    );
    final int before = kDataRevision.value;

    await _startFlow(tester, flow, _backupData());
    await tester.tap(find.text('覆盖恢复'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('覆盖并恢复'));
    await tester.pumpAndSettle();
    expect(api.replaceCalls, 1);
    expect(kDataRevision.value, before + 1);

    await tester.tap(find.text('回到首页'));
    await tester.pumpAndSettle();
    expect(kDataRevision.value, before + 1);
  });

  testWidgets('恢复失败时不会通知刷新', (WidgetTester tester) async {
    final _FailingBackupApi api = _FailingBackupApi();
    final RestoreFlow flow = RestoreFlow(
      api: api,
      recoveryCopies: _FakeCopies(),
      autoBackup: AutoBackupController(store: _FakeAutoStore()),
    );
    final int before = kDataRevision.value;

    await _startFlow(tester, flow, _backupData());
    await tester.tap(find.text('只导入记录'));
    await tester.pumpAndSettle();
    expect(find.text('导入失败'), findsOneWidget);
    expect(kDataRevision.value, before);

    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(kDataRevision.value, before);
  });
}

class _FailingBackupApi extends _FakeBackupApi {
  @override
  Future<BackupMergeResult> mergeRecords(FullBackupData data) async {
    throw const FullBackupException('导入记录失败，本机数据没有改动。');
  }
}
