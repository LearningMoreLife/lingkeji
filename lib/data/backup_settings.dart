import 'app_settings_db.dart';

/// WebDAV 备份配置在 app_setting 表里的四个键。
/// 密码是明文，不写日志，也不会跟着完整备份文件导出。
const String kBackupWebDavUrlKey = 'backup_webdav_url';
const String kBackupWebDavUsernameKey = 'backup_webdav_username';
const String kBackupWebDavPasswordKey = 'backup_webdav_password';
const String kBackupWebDavDirectoryKey = 'backup_webdav_dir';

/// 默认放一个独立目录，不跟用户在 WebDAV 里存的其它东西混在一起。
const String kBackupWebDavDefaultDirectory = '/lingkeji';

const List<String> kBackupSettingKeys = <String>[
  kBackupWebDavUrlKey,
  kBackupWebDavUsernameKey,
  kBackupWebDavPasswordKey,
  kBackupWebDavDirectoryKey,
];

/// 自动备份的开关、节奏和每次的结果。
const String kBackupAutoLocalEnabledKey = 'backup_auto_local_enabled';
const String kBackupAutoCloudEnabledKey = 'backup_auto_cloud_enabled';
const String kBackupAutoScheduleKey = 'backup_auto_schedule';
const String kBackupAutoLocalConsentKey = 'backup_auto_local_consent';
const String kBackupAutoLastOkLocalKey = 'backup_auto_last_ok_local_at';
const String kBackupAutoLastOkCloudKey = 'backup_auto_last_ok_cloud_at';
const String kBackupAutoLastOkLocalManualKey =
    'backup_auto_last_ok_local_manual';
const String kBackupAutoLastOkCloudManualKey =
    'backup_auto_last_ok_cloud_manual';
const String kBackupAutoLastErrorLocalKey = 'backup_auto_last_error_local';
const String kBackupAutoLastErrorCloudKey = 'backup_auto_last_error_cloud';
const String kBackupAutoLastCheckedKey = 'backup_auto_last_checked_at';
const String kBackupAutoLastHashKey = 'backup_auto_last_hash';
const String kBackupAutoLastFileNameKey = 'backup_auto_last_file';
const String kBackupAutoPendingCloudKey = 'backup_auto_pending_cloud';

const List<String> kBackupAutoSettingKeys = <String>[
  kBackupAutoLocalEnabledKey,
  kBackupAutoCloudEnabledKey,
  kBackupAutoScheduleKey,
  kBackupAutoLocalConsentKey,
  kBackupAutoLastOkLocalKey,
  kBackupAutoLastOkCloudKey,
  kBackupAutoLastOkLocalManualKey,
  kBackupAutoLastOkCloudManualKey,
  kBackupAutoLastErrorLocalKey,
  kBackupAutoLastErrorCloudKey,
  kBackupAutoLastCheckedKey,
  kBackupAutoLastHashKey,
  kBackupAutoLastFileNameKey,
  kBackupAutoPendingCloudKey,
];

/// 这个设置键是不是「只属于这台设备」。
/// AI 模型配置（接口地址、Key、是否已同意发送）全部以 `ai_` 开头，也不进备份。
bool isDeviceLocalSettingKey(String key) =>
    kBackupSettingKeys.contains(key) ||
    kBackupAutoSettingKeys.contains(key) ||
    key.startsWith('update_') ||
    key.startsWith('ai_');

/// 自动备份的节奏。存进 app_setting 的是 [id]，改文案不影响已存的配置。
enum AutoBackupSchedule {
  launch('launch', '每次打开'),
  daily('daily', '每天'),
  every3Days('every3days', '每 3 天'),
  weekly('weekly', '每周');

  const AutoBackupSchedule(this.id, this.label);

  final String id;
  final String label;

  Duration? get interval {
    switch (this) {
      case AutoBackupSchedule.launch:
        return null;
      case AutoBackupSchedule.daily:
        return const Duration(hours: 24);
      case AutoBackupSchedule.every3Days:
        return const Duration(hours: 72);
      case AutoBackupSchedule.weekly:
        return const Duration(hours: 168);
    }
  }

  String get description {
    switch (this) {
      case AutoBackupSchedule.launch:
        return '重新启动 App 时检查一次';
      case AutoBackupSchedule.daily:
        return '使用期间，距上次检查满 24 小时';
      case AutoBackupSchedule.every3Days:
        return '使用期间，距上次检查满 3 天';
      case AutoBackupSchedule.weekly:
        return '使用期间，距上次检查满 7 天';
    }
  }

  static AutoBackupSchedule fromId(String? id) {
    for (final AutoBackupSchedule schedule in values) {
      if (schedule.id == id) return schedule;
    }
    return AutoBackupSchedule.daily;
  }
}

class AutoBackupSettings {
  const AutoBackupSettings({
    this.localEnabled = false,
    this.cloudEnabled = false,
    this.schedule = AutoBackupSchedule.daily,
    this.localConsent = false,
  });

  final bool localEnabled;
  final bool cloudEnabled;
  final AutoBackupSchedule schedule;
  final bool localConsent;

  bool get anyEnabled => localEnabled || cloudEnabled;

  AutoBackupSettings copyWith({
    bool? localEnabled,
    bool? cloudEnabled,
    AutoBackupSchedule? schedule,
    bool? localConsent,
  }) {
    return AutoBackupSettings(
      localEnabled: localEnabled ?? this.localEnabled,
      cloudEnabled: cloudEnabled ?? this.cloudEnabled,
      schedule: schedule ?? this.schedule,
      localConsent: localConsent ?? this.localConsent,
    );
  }
}

class AutoBackupStatus {
  const AutoBackupStatus({
    this.lastOkLocalAt,
    this.lastOkCloudAt,
    this.lastOkLocalManual = false,
    this.lastOkCloudManual = false,
    this.lastErrorLocal = '',
    this.lastErrorCloud = '',
    this.lastCheckedAt,
    this.lastHash = '',
    this.lastFileName = '',
    this.pendingCloud = false,
  });

  final DateTime? lastOkLocalAt;
  final DateTime? lastOkCloudAt;
  final bool lastOkLocalManual;
  final bool lastOkCloudManual;
  final String lastErrorLocal;
  final String lastErrorCloud;
  final DateTime? lastCheckedAt;
  final String lastHash;
  final String lastFileName;
  final bool pendingCloud;

  AutoBackupStatus copyWith({
    DateTime? lastOkLocalAt,
    DateTime? lastOkCloudAt,
    bool? lastOkLocalManual,
    bool? lastOkCloudManual,
    String? lastErrorLocal,
    String? lastErrorCloud,
    DateTime? lastCheckedAt,
    String? lastHash,
    String? lastFileName,
    bool? pendingCloud,
  }) {
    return AutoBackupStatus(
      lastOkLocalAt: lastOkLocalAt ?? this.lastOkLocalAt,
      lastOkCloudAt: lastOkCloudAt ?? this.lastOkCloudAt,
      lastOkLocalManual: lastOkLocalManual ?? this.lastOkLocalManual,
      lastOkCloudManual: lastOkCloudManual ?? this.lastOkCloudManual,
      lastErrorLocal: lastErrorLocal ?? this.lastErrorLocal,
      lastErrorCloud: lastErrorCloud ?? this.lastErrorCloud,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      lastHash: lastHash ?? this.lastHash,
      lastFileName: lastFileName ?? this.lastFileName,
      pendingCloud: pendingCloud ?? this.pendingCloud,
    );
  }
}

abstract class AutoBackupStore {
  Future<AutoBackupSettings> loadSettings();
  Future<void> saveSettings(AutoBackupSettings settings);
  Future<AutoBackupStatus> loadStatus();
  Future<void> saveStatus(AutoBackupStatus status);
}

class AutoBackupSettingStore implements AutoBackupStore {
  const AutoBackupSettingStore();

  static const String _true = '1';
  static const String _false = '0';

  AppSettingsDb get _db => AppSettingsDb.instance;

  static Future<bool> _readBool(AppSettingsDb db, String key) async {
    return (await db.getString(key)) == _true;
  }

  static Future<DateTime?> _readTime(AppSettingsDb db, String key) async {
    final String? raw = await db.getString(key);
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  static Future<String> _readString(AppSettingsDb db, String key) async {
    return (await db.getString(key)) ?? '';
  }

  @override
  Future<AutoBackupSettings> loadSettings() async {
    final AppSettingsDb db = _db;
    final bool consent = await _readBool(db, kBackupAutoLocalConsentKey);
    final bool localEnabled =
        await _readBool(db, kBackupAutoLocalEnabledKey) && consent;
    return AutoBackupSettings(
      localEnabled: localEnabled,
      cloudEnabled: await _readBool(db, kBackupAutoCloudEnabledKey),
      schedule: AutoBackupSchedule.fromId(
        await db.getString(kBackupAutoScheduleKey),
      ),
      localConsent: consent,
    );
  }

  @override
  Future<void> saveSettings(AutoBackupSettings settings) async {
    final AppSettingsDb db = _db;
    await db.setString(
      kBackupAutoLocalEnabledKey,
      settings.localEnabled ? _true : _false,
    );
    await db.setString(
      kBackupAutoCloudEnabledKey,
      settings.cloudEnabled ? _true : _false,
    );
    await db.setString(kBackupAutoScheduleKey, settings.schedule.id);
    await db.setString(
      kBackupAutoLocalConsentKey,
      settings.localConsent ? _true : _false,
    );
  }

  @override
  Future<AutoBackupStatus> loadStatus() async {
    final AppSettingsDb db = _db;
    return AutoBackupStatus(
      lastOkLocalAt: await _readTime(db, kBackupAutoLastOkLocalKey),
      lastOkCloudAt: await _readTime(db, kBackupAutoLastOkCloudKey),
      lastOkLocalManual: await _readBool(db, kBackupAutoLastOkLocalManualKey),
      lastOkCloudManual: await _readBool(db, kBackupAutoLastOkCloudManualKey),
      lastErrorLocal: await _readString(db, kBackupAutoLastErrorLocalKey),
      lastErrorCloud: await _readString(db, kBackupAutoLastErrorCloudKey),
      lastCheckedAt: await _readTime(db, kBackupAutoLastCheckedKey),
      lastHash: await _readString(db, kBackupAutoLastHashKey),
      lastFileName: await _readString(db, kBackupAutoLastFileNameKey),
      pendingCloud: await _readBool(db, kBackupAutoPendingCloudKey),
    );
  }

  @override
  Future<void> saveStatus(AutoBackupStatus status) async {
    final AppSettingsDb db = _db;
    Future<void> writeTime(String key, DateTime? value) async {
      if (value == null) {
        await db.removeString(key);
      } else {
        await db.setString(key, value.toIso8601String());
      }
    }

    Future<void> writeBool(String key, bool value) async {
      await db.setString(key, value ? _true : _false);
    }

    await writeTime(kBackupAutoLastOkLocalKey, status.lastOkLocalAt);
    await writeTime(kBackupAutoLastOkCloudKey, status.lastOkCloudAt);
    await writeBool(kBackupAutoLastOkLocalManualKey, status.lastOkLocalManual);
    await writeBool(kBackupAutoLastOkCloudManualKey, status.lastOkCloudManual);
    await db.setString(kBackupAutoLastErrorLocalKey, status.lastErrorLocal);
    await db.setString(kBackupAutoLastErrorCloudKey, status.lastErrorCloud);
    await writeTime(kBackupAutoLastCheckedKey, status.lastCheckedAt);
    await db.setString(kBackupAutoLastHashKey, status.lastHash);
    await db.setString(kBackupAutoLastFileNameKey, status.lastFileName);
    await db.setString(
      kBackupAutoPendingCloudKey,
      status.pendingCloud ? _true : _false,
    );
  }
}

enum BackupDestination { local, cloud }

DateTime? lastBackupAt(AutoBackupStatus status, BackupDestination destination) {
  switch (destination) {
    case BackupDestination.local:
      return status.lastOkLocalAt;
    case BackupDestination.cloud:
      return status.lastOkCloudAt;
  }
}

String lastBackupError(
  AutoBackupStatus status,
  BackupDestination destination,
) {
  switch (destination) {
    case BackupDestination.local:
      return status.lastErrorLocal;
    case BackupDestination.cloud:
      return status.lastErrorCloud;
  }
}

String normalizeWebDavDirectory(String raw) {
  final List<String> segments = raw
      .split('/')
      .map((String segment) => segment.trim())
      .where((String segment) => segment.isNotEmpty)
      .toList();
  if (segments.isEmpty) return '/';
  return '/${segments.join('/')}';
}

class BackupSettings {
  const BackupSettings({
    this.serverUrl = '',
    this.username = '',
    this.password = '',
    this.directory = kBackupWebDavDefaultDirectory,
  });

  final String serverUrl;
  final String username;
  final String password;
  final String directory;

  bool get isConfigured => serverUrl.trim().isNotEmpty;

  BackupSettings copyWith({
    String? serverUrl,
    String? username,
    String? password,
    String? directory,
  }) {
    return BackupSettings(
      serverUrl: serverUrl ?? this.serverUrl,
      username: username ?? this.username,
      password: password ?? this.password,
      directory: directory ?? this.directory,
    );
  }
}

Future<BackupSettings> loadBackupSettings() async {
  final AppSettingsDb db = AppSettingsDb.instance;
  final String? url = await db.getString(kBackupWebDavUrlKey);
  final String? username = await db.getString(kBackupWebDavUsernameKey);
  final String? password = await db.getString(kBackupWebDavPasswordKey);
  final String? directory = await db.getString(kBackupWebDavDirectoryKey);
  final String rawDirectory = directory == null || directory.trim().isEmpty
      ? kBackupWebDavDefaultDirectory
      : directory;
  return BackupSettings(
    serverUrl: (url ?? '').trim(),
    username: (username ?? '').trim(),
    password: password ?? '',
    directory: normalizeWebDavDirectory(rawDirectory),
  );
}

Future<void> saveBackupSettings(BackupSettings settings) async {
  final AppSettingsDb db = AppSettingsDb.instance;
  await db.setString(kBackupWebDavUrlKey, settings.serverUrl.trim());
  await db.setString(kBackupWebDavUsernameKey, settings.username.trim());
  await db.setString(kBackupWebDavPasswordKey, settings.password);
  await db.setString(
    kBackupWebDavDirectoryKey,
    normalizeWebDavDirectory(settings.directory),
  );
}

Future<void> clearBackupSettings() async {
  final AppSettingsDb db = AppSettingsDb.instance;
  for (final String key in kBackupSettingKeys) {
    await db.removeString(key);
  }
}
