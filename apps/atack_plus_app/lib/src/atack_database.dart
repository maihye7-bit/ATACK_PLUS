import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_ffi/sqflite_ffi.dart';

import 'sync_operation_type.dart';

/// Owns the single application SQLite connection.
///
/// The caller must retain this instance and close it during controlled
/// application shutdown. Repositories must receive [database] from this
/// owner rather than opening the same file independently.
class AtackDatabase {
  AtackDatabase({required this.dbFactory, required this.databasePath});

  static const int schemaVersion = 5;
  static const String databaseFileName = 'atack_plus.db';
  static const String _metadataTable = '_atack_runtime_metadata';

  final DatabaseFactory dbFactory;
  final String databasePath;
  Database? _database;
  Future<Database>? _opening;

  /// Opens the database inside the OS application-support directory.
  ///
  /// The database is never placed in the process working directory or a
  /// cache/temp directory. The factory is injected to make the lifecycle
  /// testable with a real SQLite FFI database.
  static Future<AtackDatabase> openInApplicationSupport({
    required DatabaseFactory factory,
    String fileName = databaseFileName,
  }) async {
    if (fileName.isEmpty || p.basename(fileName) != fileName) {
      throw ArgumentError.value(fileName, 'fileName', 'Must be a file name');
    }
    final supportDirectory = await getApplicationSupportDirectory();
    final databaseDirectory = Directory(
      p.join(supportDirectory.path, 'databases'),
    );
    await databaseDirectory.create(recursive: true);
    final databasePath = p.join(databaseDirectory.path, fileName);
    final owner = AtackDatabase(dbFactory: factory, databasePath: databasePath);
    await owner.open();
    return owner;
  }

  bool get isOpen => _database != null;

  /// Returns the one owned connection. Concurrent first calls share a single
  /// open operation; subsequent calls reuse the same connection.
  Future<Database> open() async {
    final existing = _database;
    if (existing != null) {
      return existing;
    }

    final pending = _opening;
    if (pending != null) {
      return pending;
    }

    final opening = _openInternal();
    _opening = opening;
    try {
      final database = await opening;
      _database = database;
      return database;
    } finally {
      _opening = null;
    }
  }

  Future<Database> _openInternal() {
    return dbFactory.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (database) async {
          await database.execute('PRAGMA foreign_keys = ON');
          await database.execute('PRAGMA journal_mode = WAL');
          await database.execute('PRAGMA synchronous = NORMAL');

          final foreignKeys = await database.rawQuery('PRAGMA foreign_keys');
          if (foreignKeys.single.values.single != 1) {
            throw StateError('SQLite foreign-key enforcement is not enabled');
          }
        },
        onCreate: (database, version) async {
          await database.execute('''
            CREATE TABLE $_metadataTable (
              key TEXT PRIMARY KEY NOT NULL,
              value TEXT NOT NULL
            )
          ''');
          await database.insert(_metadataTable, <String, Object?>{
            'key': 'database_format',
            'value': 'atack_plus_sqlite_v$schemaVersion',
          });
          await _createSyncSchema(database);
        },
        onUpgrade: (database, oldVersion, newVersion) async {
          if (oldVersion == 1 && newVersion >= 2) {
            await _createSyncSchema(database);
            await database.update(
              _metadataTable,
              <String, Object?>{'value': 'atack_plus_sqlite_v$schemaVersion'},
              where: 'key = ?',
              whereArgs: <Object?>['database_format'],
            );
            return;
          }
          if (oldVersion == 2 && newVersion >= 3) {
            await _migrateOutboxOperationTypes(database);
            await database.update(
              _metadataTable,
              <String, Object?>{'value': 'atack_plus_sqlite_v$schemaVersion'},
              where: 'key = ?',
              whereArgs: <Object?>['database_format'],
            );
            return;
          }
          if (oldVersion == 3 && newVersion >= 4) {
            await _migrateOutboxOperationTypes(database);
            await database.update(
              _metadataTable,
              <String, Object?>{'value': 'atack_plus_sqlite_v$schemaVersion'},
              where: 'key = ?',
              whereArgs: <Object?>['database_format'],
            );
            return;
          }
          if (oldVersion == 4 && newVersion >= 5) {
            await _migrateOutboxOperationTypes(database);
            await database.update(
              _metadataTable,
              <String, Object?>{'value': 'atack_plus_sqlite_v$schemaVersion'},
              where: 'key = ?',
              whereArgs: <Object?>['database_format'],
            );
            return;
          }
          throw StateError(
            'No approved SQLite migration exists from '
            'version $oldVersion to $newVersion',
          );
        },
        onDowngrade: (database, oldVersion, newVersion) async {
          throw StateError(
            'SQLite downgrade is not supported: '
            '$oldVersion to $newVersion',
          );
        },
      ),
    );
  }

  static Future<void> _createSyncSchema(DatabaseExecutor database) async {
    final operationTypes = SyncOperationType.values
        .map((operationType) => "'${operationType.storageValue}'")
        .join(', ');
    await database.execute('''
      CREATE TABLE sync_metadata (
        key TEXT PRIMARY KEY NOT NULL,
        value TEXT NOT NULL
      )
    ''');
    await database.execute('''
      CREATE TABLE sync_records (
        store_id TEXT NOT NULL,
        table_name TEXT NOT NULL,
        record_uuid TEXT NOT NULL,
        record_json TEXT NOT NULL,
        sync_cursor INTEGER NOT NULL DEFAULT 0 CHECK (sync_cursor >= 0),
        updated_at TEXT NOT NULL,
        PRIMARY KEY (store_id, table_name, record_uuid)
      )
    ''');
    await database.execute('''
      CREATE INDEX idx_sync_records_by_table
      ON sync_records(store_id, table_name, record_uuid)
    ''');
    await database.execute('''
      CREATE TABLE sync_tombstones (
        store_id TEXT NOT NULL,
        table_name TEXT NOT NULL,
        record_uuid TEXT NOT NULL,
        tombstone_id TEXT NOT NULL,
        sync_cursor INTEGER NOT NULL CHECK (sync_cursor >= 0),
        deleted_at TEXT,
        PRIMARY KEY (store_id, table_name, record_uuid)
      )
    ''');
    await database.execute('''
      CREATE TABLE sync_outbox (
        operation_id TEXT PRIMARY KEY NOT NULL,
        store_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        operation_type TEXT NOT NULL
          CHECK (operation_type IN ($operationTypes)),
        entity_id TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'PENDING'
          CHECK (status IN ('PENDING', 'SYNCED', 'CONFLICT', 'FAILED')),
        attempt_count INTEGER NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
        last_error_code TEXT,
        server_result_json TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await database.execute('''
      CREATE INDEX idx_sync_outbox_pending
      ON sync_outbox(store_id, status, created_at)
    ''');
    await database.execute('''
      CREATE TABLE sync_conflicts (
        operation_id TEXT PRIMARY KEY NOT NULL
          REFERENCES sync_outbox(operation_id) ON DELETE RESTRICT,
        error_code TEXT NOT NULL,
        created_at TEXT NOT NULL,
        resolved_at TEXT
      )
    ''');
  }

  static Future<void> _migrateOutboxOperationTypes(
    DatabaseExecutor database,
  ) async {
    final operationTypes = SyncOperationType.values
        .map((operationType) => "'${operationType.storageValue}'")
        .join(', ');

    await database.execute('''
CREATE TABLE sync_outbox_new (
operation_id TEXT PRIMARY KEY NOT NULL,
store_id TEXT NOT NULL,
user_id TEXT NOT NULL,
operation_type TEXT NOT NULL
CHECK (operation_type IN ($operationTypes)),
entity_id TEXT NOT NULL,
payload_json TEXT NOT NULL,
status TEXT NOT NULL DEFAULT 'PENDING'
CHECK (status IN ('PENDING', 'SYNCED', 'CONFLICT', 'FAILED')),
attempt_count INTEGER NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
last_error_code TEXT,
server_result_json TEXT,
created_at TEXT NOT NULL,
updated_at TEXT NOT NULL
)
''');

    await database.execute('''
CREATE TABLE sync_conflicts_new (
operation_id TEXT PRIMARY KEY NOT NULL
REFERENCES sync_outbox_new(operation_id) ON DELETE RESTRICT,
error_code TEXT NOT NULL,
created_at TEXT NOT NULL,
resolved_at TEXT
)
''');

    final outboxCountResult = await database.rawQuery(
      'SELECT COUNT(*) AS cnt FROM sync_outbox',
    );
    final originalOutboxCount = (outboxCountResult.first['cnt'] as int?) ?? 0;

    final conflictsCountResult = await database.rawQuery(
      'SELECT COUNT(*) AS cnt FROM sync_conflicts',
    );
    final originalConflictsCount =
        (conflictsCountResult.first['cnt'] as int?) ?? 0;

    await database.execute('''
INSERT INTO sync_outbox_new
SELECT operation_id, store_id, user_id, operation_type, entity_id,
payload_json, status, attempt_count, last_error_code,
server_result_json, created_at, updated_at
FROM sync_outbox
''');

    await database.execute('''
INSERT INTO sync_conflicts_new
SELECT operation_id, error_code, created_at, resolved_at
FROM sync_conflicts
''');

    final newOutboxCountResult = await database.rawQuery(
      'SELECT COUNT(*) AS cnt FROM sync_outbox_new',
    );
    final newOutboxCount = (newOutboxCountResult.first['cnt'] as int?) ?? 0;

    final newConflictsCountResult = await database.rawQuery(
      'SELECT COUNT(*) AS cnt FROM sync_conflicts_new',
    );
    final newConflictsCount =
        (newConflictsCountResult.first['cnt'] as int?) ?? 0;

    if (newOutboxCount != originalOutboxCount ||
        newConflictsCount != originalConflictsCount) {
      throw StateError(
        'Migration data integrity check failed: '
        'outbox ($newOutboxCount != $originalOutboxCount), '
        'conflicts ($newConflictsCount != $originalConflictsCount).',
      );
    }

    await database.execute('DROP TABLE IF EXISTS sync_conflicts_backup');
    await database.execute('DROP TABLE IF EXISTS sync_outbox_backup');
    await database.execute(
      'ALTER TABLE sync_conflicts RENAME TO sync_conflicts_backup',
    );
    await database.execute(
      'ALTER TABLE sync_outbox RENAME TO sync_outbox_backup',
    );

    await database.execute(
      'ALTER TABLE sync_outbox_new RENAME TO sync_outbox',
    );
    await database.execute(
      'ALTER TABLE sync_conflicts_new RENAME TO sync_conflicts',
    );

    // The old index name remains attached to the renamed backup table.
    // Drop it before recreating the index on the replacement table.
    await database.execute('DROP INDEX IF EXISTS idx_sync_outbox_pending');
    await database.execute('''
CREATE INDEX idx_sync_outbox_pending
ON sync_outbox(store_id, status, created_at)
''');

    await database.execute('DROP TABLE sync_conflicts_backup');
    await database.execute('DROP TABLE sync_outbox_backup');
  }

  /// Runs a transaction on the owned connection.
  ///
  /// sqflite serializes transaction callbacks for this connection. Do not
  /// open a second connection to this file while a transaction is active.
  Future<T> transaction<T>(
    Future<T> Function(Transaction transaction) action,
  ) async {
    final database = _database ?? await open();
    return database.transaction<T>(action);
  }

  Future<void> close() async {
    final pending = _opening;
    if (pending != null) {
      final openedDatabase = await pending;
      _database ??= openedDatabase;
    }
    final database = _database;
    _database = null;
    if (database != null) {
      await database.close();
    }
  }
}
