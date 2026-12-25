import 'package:sqflite/sqflite.dart';

import 'record_db.dart';

/// 每条记录的最新一份 AI 解读；record_id 作主键，重新解读直接覆盖旧结果。
const String kAiAnalysisTable = 'ai_analysis';

const String createAiAnalysisTableSql = '''
CREATE TABLE IF NOT EXISTS $kAiAnalysisTable (
    record_id INTEGER PRIMARY KEY,
    content TEXT NOT NULL,
    model TEXT NOT NULL DEFAULT '',
    provider_host TEXT NOT NULL DEFAULT '',
    prompt_version INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL
)''';

Future<void> createAiAnalysisTable(DatabaseExecutor db) async {
  await db.execute(createAiAnalysisTableSql);
}

class AiAnalysis {
  const AiAnalysis({
    required this.recordId,
    required this.content,
    this.model = '',
    this.providerHost = '',
    this.promptVersion = 1,
    required this.createdAt,
  });

  final int recordId;
  final String content;
  final String model;
  final String providerHost;
  final int promptVersion;
  final DateTime createdAt;

  Map<String, Object?> toDbMap() => <String, Object?>{
    'record_id': recordId,
    'content': content,
    'model': model,
    'provider_host': providerHost,
    'prompt_version': promptVersion,
    'created_at': createdAt.millisecondsSinceEpoch,
  };

  factory AiAnalysis.fromDbMap(Map<String, Object?> row) {
    final Object? rawTime = row['created_at'];
    final int milliseconds = rawTime is int
        ? rawTime
        : (rawTime is num ? rawTime.toInt() : 0);
    return AiAnalysis(
      recordId: _readInt(row['record_id']),
      content: (row['content'] as String?) ?? '',
      model: (row['model'] as String?) ?? '',
      providerHost: (row['provider_host'] as String?) ?? '',
      promptVersion: _readInt(row['prompt_version'], fallback: 1),
      createdAt: DateTime.fromMillisecondsSinceEpoch(milliseconds),
    );
  }

  static int _readInt(Object? value, {int fallback = 0}) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }
}

abstract class AiAnalysisStore {
  Future<AiAnalysis?> queryByRecord(int recordId);

  Future<void> save(AiAnalysis analysis);

  Future<void> deleteByRecord(int recordId);
}

/// 与记录共用同一个 SQLite 连接；可注入数据库入口，测试不需要原生插件。
class AiAnalysisDb implements AiAnalysisStore {
  AiAnalysisDb({Future<Database> Function()? database})
    : _database = database ?? (() => RecordDb.instance.database);

  static final AiAnalysisDb instance = AiAnalysisDb();

  final Future<Database> Function() _database;

  Future<Database> get _db => _database();

  @override
  Future<AiAnalysis?> queryByRecord(int recordId) async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows = await db.query(
      kAiAnalysisTable,
      where: 'record_id = ?',
      whereArgs: <Object?>[recordId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return AiAnalysis.fromDbMap(rows.first);
  }

  @override
  Future<void> save(AiAnalysis analysis) async {
    final Database db = await _db;
    await db.insert(
      kAiAnalysisTable,
      analysis.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteByRecord(int recordId) async {
    final Database db = await _db;
    await db.delete(
      kAiAnalysisTable,
      where: 'record_id = ?',
      whereArgs: <Object?>[recordId],
    );
  }
}