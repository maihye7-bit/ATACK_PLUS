import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_ffi/sqflite_ffi.dart';

/// Owns the single application SQLite connection.
///
/// The caller must retain this instance and close it during controlled
/// application shutdown. Repositories must receive [database] from this
/// owner rather than opening the same file independently.
class AtackDatabase {
  AtackDatabase({
    required DatabaseFactory factory,
    required String databasePath,
  })  : _factory = factory,
        _databasePath = databasePath;

  static const int schemaVersion = 1;
  static const String databaseFileName = 'atack_plus.db';
  static const String _metadataTable = '_atack_runtime_metadata';

  final DatabaseFactory _factory;
  final String _databasePath;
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
    final owner = AtackDatabase(
      factory: factory,
      databasePath: databasePath,
    );
    await owner.open();
    return owner;
  }

  String get databasePath => _databasePath;

  bool get isOpen => _database != null;

  /// Returns the one owned connection. Concurrent first calls share a single
  /// open operation; subsequent calls reuse the same connection.
  Future<Database> open() async {
    final existing = _database;
    if (existing != null) return existing;

    final pending = _opening;
    if (pending != null) return pending;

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
    return _factory.openDatabase(
      _databasePath,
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
          await database.insert(
            _metadataTable,
            <String, Object?>{
              'key': 'database_format',
              'value': 'atack_plus_sqlite_v1',
            },
          );
        },
        onUpgrade: (database, oldVersion, newVersion) async {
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

  /// Runs a transaction on the owned connection.
  ///
  /// sqflite serializes transaction callbacks for this connection. Do not
  /// open a second connection to this file while a transaction is active.
  Future<T> transaction<T>(
    Future<T> Function(Transaction transaction) action,
  ) async {
    final database = await open();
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
