import 'package:flutter_test/flutter_test.dart';
import 'package:lingqianji/data/auto_backup.dart';
import 'package:lingqianji/data/backup_settings.dart';
import 'package:lingqianji/data/full_backup_service.dart';
import 'package:lingqianji/data/local_backup_store.dart';
import 'package:lingqianji/data/record_db.dart';
import 'package:lingqianji/data/webdav_client.dart';

class _MemoryStore implements AutoBackupStore {
  _MemoryStore({
    this.settings = const AutoBackupSettings(),
    this.status = const AutoBackupStatus(),
  });

  AutoBackupSettings settings;
  AutoBackupStatus status;

  @override
  Future<AutoBackupSettings> loadSettings() async => settings;

  @override
  Future<void> saveSettings(AutoBackupSettings next) async {
    settings = next;
  }

  @override
  Future<AutoBackupStatus> loadStatus() async => status;

  @override
  Future<void> saveStatus(AutoBackupStatus next) async {
    status = next;
  }
}

class _FakeBackup implements FullBackupApi {
  _FakeBackup(this.tables);

  Map<String, List<Map<String, Object?>>> tables;
  int collects = 0;

  @override
  Future<BackupSummary> currentSummary() async => _data().summary;

  @override
  Future<FullBackupData> collect({String appVersion = ''}) async {
    collects++;
    return _data(version: appVersion);
  }

  FullBackupData _data({String version = '1.0.0'}) => FullBackupData(
    tables: tables,
    exportedAt: DateTime(2026, 12, 8, 14, 25, 30),
    appVersion: version,
  );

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

class _FakeLocal implements LocalBackupApi {
  final List<String> writes = <String>[];
  final List<String> deleted = <String>[];
  List<LocalBackupEntry> entries = <LocalBackupEntry>[];
  Object? writeError;

  @override
  Future<void> write(String fileName, List<int> bytes) async {
    final Object? error = writeError;
    if (error != null) throw error;
    writes.add(fileName);
    entries = <LocalBackupEntry>[
      ...entries,
      LocalBackupEntry(
        id: fileName,
        name: fileName,
        modifiedAt: backupFileTimeFromName(fileName),
      ),
    ];
  }

  @override
  Future<List<LocalBackupEntry>> list() async =>
      List<LocalBackupEntry>.of(entries);

  @override
  Future<List<int>> read(LocalBackupEntry entry) async => const <int>[];

  @override
  Future<void> delete(LocalBackupEntry entry) async {
    deleted.add(entry.name);
    entries = entries
        .where((LocalBackupEntry item) => item.name != entry.name)
        .toList();
  }

  @override
  Future<String> folderLabel() async => 'Download/灵签记备份';

  @override
  Future<bool> hasFolderAccess() async => false;

  @override
  Future<bool> requestFolderAccess() async => false;

  @override
  Future<bool> needsStoragePermission() async => false;

  @override
  Future<bool> requestStoragePermission() async => true;
}

class _FakeCloud implements WebDavApi {
  final List<String> uploads = <String>[];
  Object? uploadError;

  @override
  Future<void> testConnection() async {}

  @override
  Future<List<CloudBackupEntry>> listBackups() async =>
      const <CloudBackupEntry>[];

  @override
  Future<void> upload(String fileName, List<int> bytes) async {
    final Object? error = uploadError;
    if (error != null) throw error;
    uploads.add(fileName);
  }

  @override
  Future<List<int>> download(CloudBackupEntry entry) async => const <int>[];

  @override
  Future<void> delete(CloudBackupEntry entry) async {}
}

Map<String, List<Map<String, Object?>>> _tables(int records) =>
    <String, List<Map<String, Object?>>>{
      RecordDb.tableName: <Map<String, Object?>>[
        for (int i = 1; i <= records; i++)
          <String, Object?>{
            'id': i,
            'lesson_id': 20,
            'question': '问题 $i',
            'divined_at': 1796800000000 + i * 60000,
            'verification': 1,
            'note': '',
            'event_id': null,
            'created_at': 1796800000000 + i * 60000,
            'updated_at': 1796800000000 + i * 60000,
          },
      ],
    };

const BackupSettings _webdav = BackupSettings(
  serverUrl: 'https://dav.example.com/dav/',
  username: 'guanyin',
  directory: '/lingqianji',
);

void main() {
  test('自动备份没开启时什么都不做', () async {
    final _MemoryStore store = _MemoryStore();
    final _FakeBackup backup = _FakeBackup(_tables(1));
    final _FakeLocal local = _FakeLocal();
    final AutoBackupController controller = AutoBackupController(
      store: store,
      backupApi: backup,
      localApi: local,
      appVersion: () async => '1.0.0',
      clock: () => DateTime(2026, 12, 8, 9),
    );
    final AutoBackupResult result = await controller.runIfDue(
      AutoBackupTrigger.launch,
    );
    expect(result.ran, isFalse);
    expect(backup.collects, 0);
    expect(local.writes, isEmpty);
  });

  test('每天档没到点不备份，到点写一份 lingqianji-auto 文件', () async {
    final _MemoryStore store = _MemoryStore(
      settings: const AutoBackupSettings(localEnabled: true),
      status: AutoBackupStatus(lastCheckedAt: DateTime(2026, 12, 8, 8)),
    );
    final _FakeBackup backup = _FakeBackup(_tables(1));
    final _FakeLocal local = _FakeLocal();
    final AutoBackupController controller = AutoBackupController(
      store: store,
      backupApi: backup,
      localApi: local,
      appVersion: () async => '1.0.0',
      clock: () => DateTime(2026, 12, 8, 9),
    );

    await controller.runIfDue(AutoBackupTrigger.pause);
    expect(local.writes, isEmpty);

    store.status = AutoBackupStatus(lastCheckedAt: DateTime(2026, 12, 7, 9));
    final AutoBackupResult result = await controller.runIfDue(
      AutoBackupTrigger.pause,
    );
    expect(result.ran, isTrue);
    expect(local.writes, <String>['lingqianji-auto-20261208_142530.json']);
    expect(store.status.lastOkLocalAt, DateTime(2026, 12, 8, 9));
    expect(store.status.lastHash, isNotEmpty);
  });

  test('内容没有变化不再写新文件，强制备份除外', () async {
    final _MemoryStore store = _MemoryStore(
      settings: const AutoBackupSettings(localEnabled: true),
    );
    final _FakeBackup backup = _FakeBackup(_tables(1));
    final _FakeLocal local = _FakeLocal();
    final AutoBackupController controller = AutoBackupController(
      store: store,
      backupApi: backup,
      localApi: local,
      appVersion: () async => '1.0.0',
      clock: () => DateTime(2026, 12, 8, 9),
    );
    await controller.runIfDue(AutoBackupTrigger.launch);
    expect(local.writes, hasLength(1));
    final AutoBackupResult second = await controller.runIfDue(
      AutoBackupTrigger.launch,
    );
    expect(second.ran, isFalse);
    expect(local.writes, hasLength(1));
    final AutoBackupResult forced = await controller.runIfDue(
      AutoBackupTrigger.launch,
      force: true,
    );
    expect(forced.ran, isTrue);
    expect(local.writes, hasLength(2));
  });

  test('两个去向都写；云端失败不推翻本机写入并留下待上传标记', () async {
    final _MemoryStore store = _MemoryStore(
      settings: const AutoBackupSettings(
        localEnabled: true,
        cloudEnabled: true,
      ),
    );
    final _FakeBackup backup = _FakeBackup(_tables(1));
    final _FakeLocal local = _FakeLocal();
    final _FakeCloud cloud = _FakeCloud();
    final AutoBackupController controller = AutoBackupController(
      store: store,
      backupApi: backup,
      localApi: local,
      webDavClientFactory: (BackupSettings s) => cloud,
      loadWebDavSettings: () async => _webdav,
      appVersion: () async => '1.0.0',
      clock: () => DateTime(2026, 12, 8, 9),
    );
    await controller.runIfDue(AutoBackupTrigger.launch, force: true);
    expect(local.writes, hasLength(1));
    expect(cloud.uploads, hasLength(1));
    expect(store.status.pendingCloud, isFalse);

    cloud.uploadError = const WebDavException('连不上服务器');
    final AutoBackupController second = AutoBackupController(
      store: store,
      backupApi: backup,
      localApi: local,
      webDavClientFactory: (BackupSettings s) => cloud,
      loadWebDavSettings: () async => _webdav,
      appVersion: () async => '1.0.0',
      clock: () => DateTime(2026, 12, 8, 10),
    );
    backup.tables = _tables(2);
    final AutoBackupResult result = await second.runIfDue(
      AutoBackupTrigger.pause,
      force: true,
    );
    expect(result.localError, isEmpty);
    expect(result.cloudError, '连不上服务器');
    expect(local.writes, hasLength(2));
    expect(store.status.pendingCloud, isTrue);
  });

  test('恢复期间挂起，不生成备份', () async {
    final _MemoryStore store = _MemoryStore(
      settings: const AutoBackupSettings(localEnabled: true),
    );
    final _FakeBackup backup = _FakeBackup(_tables(1));
    final _FakeLocal local = _FakeLocal();
    final AutoBackupController controller = AutoBackupController(
      store: store,
      backupApi: backup,
      localApi: local,
      appVersion: () async => '1.0.0',
      clock: () => DateTime(2026, 12, 8, 9),
    );
    controller.suspend();
    final AutoBackupResult result = await controller.runIfDue(
      AutoBackupTrigger.launch,
      force: true,
    );
    expect(result.ran, isFalse);
    expect(local.writes, isEmpty);
    controller.resume();
    final AutoBackupResult resumed = await controller.runIfDue(
      AutoBackupTrigger.launch,
      force: true,
    );
    expect(resumed.ran, isTrue);
  });
}
