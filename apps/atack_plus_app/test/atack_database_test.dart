import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:atack_plus/src/atack_database.dart';

void main() {
  late Directory temporaryDirectory;
  late String databasePath;

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'atack-plus-sqlite-',
    );
    databasePath = '${temporaryDirectory.path}/atack_plus_test.db';
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test('creates, closes, and reopens a persistent database', () async {
    final owner = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: databasePath,
    );

    final first = await owner.open();
    await first.execute(
      'CREATE TABLE sample (id INTEGER PRIMARY KEY, value INTEGER NOT NULL)',
    );
    await first.insert('sample', <String, Object?>{'value': 12345});
    final sqliteVersion = await first.rawQuery('SELECT sqlite_version() AS v');
    expect(sqliteVersion.single['v'], isA<String>());

    await owner.close();
    expect(owner.isOpen, isFalse);

    final reopened = await owner.open();
    final rows = await reopened.query('sample');
    expect(rows, hasLength(1));
    expect(rows.single['value'], 12345);
    final journalMode = await reopened.rawQuery('PRAGMA journal_mode');
    expect(journalMode.single.values.single.toString().toLowerCase(), 'wal');

    await owner.close();
  });

  test('enables foreign keys for every opened database', () async {
    final owner = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: databasePath,
    );
    final database = await owner.open();

    await database.execute('CREATE TABLE parent (id INTEGER PRIMARY KEY)');
    await database.execute('''
      CREATE TABLE child (
        id INTEGER PRIMARY KEY,
        parent_id INTEGER NOT NULL REFERENCES parent(id)
      )
    ''');

    await expectLater(
      database.insert('child', <String, Object?>{'parent_id': 999}),
      throwsA(isA<DatabaseException>()),
    );

    final pragma = await database.rawQuery('PRAGMA foreign_keys');
    expect(pragma.single.values.single, 1);
    await owner.close();
  });

  test(
    'migrates the metadata-only v1 database without losing metadata',
    () async {
      final fixture = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (database, version) async {
            await database.execute('''
            CREATE TABLE _atack_runtime_metadata (
              key TEXT PRIMARY KEY NOT NULL,
              value TEXT NOT NULL
            )
          ''');
            await database.insert('_atack_runtime_metadata', <String, Object?>{
              'key': 'database_format',
              'value': 'atack_plus_sqlite_v1',
            });
          },
        ),
      );
      await fixture.close();

      final owner = AtackDatabase(
        dbFactory: databaseFactoryFfi,
        databasePath: databasePath,
      );
      final database = await owner.open();

      expect(await database.getVersion(), AtackDatabase.schemaVersion);
      expect(await database.query('sync_outbox'), isEmpty);
      expect(await database.query('sync_records'), isEmpty);
      final metadata = await database.query(
        '_atack_runtime_metadata',
        where: 'key = ?',
        whereArgs: <Object?>['database_format'],
      );
      expect(metadata.single['value'], 'atack_plus_sqlite_v6');
      final localTables = await database.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name IN ('local_products', 'local_stock', 'local_invoices')",
      );
      expect(localTables, hasLength(3));
      await owner.close();
    },
  );

  test(
    'migrates v2 Outbox rows and conflicts to the expanded type set',
    () async {
      final fixture = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (database, version) async {
            await database.execute('''
            CREATE TABLE _atack_runtime_metadata (
              key TEXT PRIMARY KEY NOT NULL,
              value TEXT NOT NULL
            )
          ''');
            await database.insert('_atack_runtime_metadata', <String, Object?>{
              'key': 'database_format',
              'value': 'atack_plus_sqlite_v2',
            });
            await database.execute('''
            CREATE TABLE sync_outbox (
              operation_id TEXT PRIMARY KEY NOT NULL,
              store_id TEXT NOT NULL,
              user_id TEXT NOT NULL,
              operation_type TEXT NOT NULL
                CHECK (operation_type IN ('SALE_INVOICE', 'SALE_RETURN')),
              entity_id TEXT NOT NULL,
              payload_json TEXT NOT NULL,
              status TEXT NOT NULL DEFAULT 'PENDING'
                CHECK (status IN ('PENDING', 'SYNCED', 'CONFLICT')),
              attempt_count INTEGER NOT NULL DEFAULT 0,
              last_error_code TEXT,
              server_result_json TEXT,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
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
            await database.insert('sync_outbox', <String, Object?>{
              'operation_id': 'op-sale',
              'store_id': 'store',
              'user_id': 'user',
              'operation_type': 'SALE_INVOICE',
              'entity_id': 'invoice',
              'payload_json': '{}',
              'status': 'CONFLICT',
              'attempt_count': 3,
              'last_error_code': '23514',
              'created_at': '2026-12-04T00:00:00Z',
              'updated_at': '2026-12-04T00:00:01Z',
            });
            await database.insert('sync_conflicts', <String, Object?>{
              'operation_id': 'op-sale',
              'error_code': '23514',
              'created_at': '2026-12-04T00:00:01Z',
            });
          },
        ),
      );
      await fixture.close();

      final owner = AtackDatabase(
        dbFactory: databaseFactoryFfi,
        databasePath: databasePath,
      );
      final database = await owner.open();

      final operation = (await database.query('sync_outbox')).single;
      expect(operation['operation_type'], 'SALE_INVOICE');
      expect(operation['attempt_count'], 3);
      expect(
        (await database.query('sync_conflicts')).single['error_code'],
        '23514',
      );

      await database.insert('sync_outbox', <String, Object?>{
        'operation_id': 'op-transfer',
        'store_id': 'store',
        'user_id': 'user',
        'operation_type': 'STOCK_TRANSFER_SEND',
        'entity_id': 'transfer',
        'payload_json': '{}',
        'created_at': '2026-12-04T00:00:02Z',
        'updated_at': '2026-12-04T00:00:02Z',
      });
      expect(await database.query('sync_outbox'), hasLength(2));
      await owner.close();
    },
  );

  test(
    'rolls back v2 migration when copying an orphan conflict fails',
    () async {
      final fixture = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (database, version) async {
            await database.execute('''
              CREATE TABLE _atack_runtime_metadata (
                key TEXT PRIMARY KEY NOT NULL,
                value TEXT NOT NULL
              )
            ''');
            await database.insert('_atack_runtime_metadata', <String, Object?>{
              'key': 'database_format',
              'value': 'atack_plus_sqlite_v2',
            });
            await database.execute('''
              CREATE TABLE sync_outbox (
                operation_id TEXT PRIMARY KEY NOT NULL,
                store_id TEXT NOT NULL,
                user_id TEXT NOT NULL,
                operation_type TEXT NOT NULL
                  CHECK (operation_type IN ('SALE_INVOICE', 'SALE_RETURN')),
                entity_id TEXT NOT NULL,
                payload_json TEXT NOT NULL,
                status TEXT NOT NULL DEFAULT 'PENDING'
                  CHECK (status IN ('PENDING', 'SYNCED', 'CONFLICT')),
                attempt_count INTEGER NOT NULL DEFAULT 0,
                last_error_code TEXT,
                server_result_json TEXT,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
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
            await database.execute('''
              CREATE INDEX idx_sync_outbox_pending
              ON sync_outbox(store_id, status, created_at)
            ''');
            await database.insert('sync_outbox', <String, Object?>{
              'operation_id': 'preserve-me',
              'store_id': 'store',
              'user_id': 'user',
              'operation_type': 'SALE_INVOICE',
              'entity_id': 'invoice',
              'payload_json': '{}',
              'status': 'PENDING',
              'attempt_count': 0,
              'created_at': '2026-12-04T00:00:00Z',
              'updated_at': '2026-12-04T00:00:00Z',
            });
            // This legacy orphan simulates damaged historical data. The v4
            // replacement table enforces the FK during the copy operation.
            await database.insert('sync_conflicts', <String, Object?>{
              'operation_id': 'missing-operation',
              'error_code': '23514',
              'created_at': '2026-12-04T00:00:01Z',
            });
          },
        ),
      );
      await fixture.close();

      final owner = AtackDatabase(
        dbFactory: databaseFactoryFfi,
        databasePath: databasePath,
      );
      await expectLater(owner.open(), throwsA(isA<DatabaseException>()));

      // Reopen at the original version without invoking the application
      // migration. If onUpgrade is transactional, the original tables,
      // index, version and Outbox operation remain intact.
      final recovered = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(version: 2),
      );
      expect(await recovered.getVersion(), 2);
      expect(
        (await recovered.query('sync_outbox')).single['operation_id'],
        'preserve-me',
      );
      expect(
        (await recovered.query('sync_conflicts')).single['operation_id'],
        'missing-operation',
      );
      final temporaryTables = await recovered.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN "
        "('sync_outbox_new', 'sync_conflicts_new', 'sync_outbox_backup', "
        "'sync_conflicts_backup')",
      );
      expect(temporaryTables, isEmpty);
      final index = await recovered.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index' "
        "AND name = 'idx_sync_outbox_pending'",
      );
      expect(index, hasLength(1));
      await recovered.close();
    },
  );

  test('configures WAL journaling and normal synchronous mode', () async {
    final owner = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: databasePath,
    );
    final database = await owner.open();

    final journalMode = await database.rawQuery('PRAGMA journal_mode');
    final actualJournalMode = journalMode.single.values.single
        .toString()
        .toLowerCase();
    expect(actualJournalMode, 'wal');

    final synchronous = await database.rawQuery('PRAGMA synchronous');
    expect(synchronous.single.values.single, 1);

    await owner.close();
  });

  test('commits successful transactions and rolls back failures', () async {
    final owner = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: databasePath,
    );
    final database = await owner.open();
    await database.execute(
      'CREATE TABLE ledger_probe (id INTEGER PRIMARY KEY, amount INTEGER NOT NULL)',
    );

    await owner.transaction((transaction) async {
      await transaction.insert('ledger_probe', <String, Object?>{
        'amount': 50000,
      });
    });

    await expectLater(
      owner.transaction<void>((transaction) async {
        await transaction.insert('ledger_probe', <String, Object?>{
          'amount': 70000,
        });
        throw StateError('injected failure');
      }),
      throwsA(isA<StateError>()),
    );

    final rows = await database.query('ledger_probe');
    expect(rows, hasLength(1));
    expect(rows.single['amount'], 50000);
    await owner.close();
  });

  test(
    'serializes concurrent write transactions on the owned connection',
    () async {
      final owner = AtackDatabase(
        dbFactory: databaseFactoryFfi,
        databasePath: databasePath,
      );
      final database = await owner.open();
      await database.execute(
        'CREATE TABLE transaction_order (id INTEGER PRIMARY KEY, value TEXT NOT NULL)',
      );

      final firstEntered = Completer<void>();
      final releaseFirst = Completer<void>();
      var secondEntered = false;

      final first = owner.transaction<void>((transaction) async {
        firstEntered.complete();
        await releaseFirst.future;
        await transaction.insert('transaction_order', <String, Object?>{
          'value': 'first',
        });
      });

      await firstEntered.future;
      final second = owner.transaction<void>((transaction) async {
        secondEntered = true;
        await transaction.insert('transaction_order', <String, Object?>{
          'value': 'second',
        });
      });

      await Future<void>.delayed(Duration.zero);
      expect(secondEntered, isFalse);

      releaseFirst.complete();
      await Future.wait(<Future<void>>[first, second]);

      final rows = await database.query('transaction_order', orderBy: 'id');
      expect(rows.map((row) => row['value']).toList(), <String>[
        'first',
        'second',
      ]);
      await owner.close();
    },
  );

  test(
    'migrates v3 owner operations and adds permanent-failure status',
    () async {
      final fixture = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (database, version) async {
            await database.execute('''
              CREATE TABLE _atack_runtime_metadata (
                key TEXT PRIMARY KEY NOT NULL,
                value TEXT NOT NULL
              )
            ''');
            await database.insert('_atack_runtime_metadata', <String, Object?>{
              'key': 'database_format',
              'value': 'atack_plus_sqlite_v3',
            });
            await database.execute('''
              CREATE TABLE sync_outbox (
                operation_id TEXT PRIMARY KEY NOT NULL,
                store_id TEXT NOT NULL,
                user_id TEXT NOT NULL,
                operation_type TEXT NOT NULL
                  CHECK (operation_type IN ('SALE_INVOICE', 'SALE_RETURN')),
                entity_id TEXT NOT NULL,
                payload_json TEXT NOT NULL,
                status TEXT NOT NULL DEFAULT 'PENDING'
                  CHECK (status IN ('PENDING', 'SYNCED', 'CONFLICT')),
                attempt_count INTEGER NOT NULL DEFAULT 0,
                last_error_code TEXT,
                server_result_json TEXT,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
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
            await database.insert('sync_outbox', <String, Object?>{
              'operation_id': 'op-purchase',
              'store_id': 'store',
              'user_id': 'user',
              'operation_type': 'SALE_INVOICE',
              'entity_id': 'invoice',
              'payload_json': '{}',
              'status': 'PENDING',
              'attempt_count': 2,
              'created_at': '2026-12-04T00:00:00Z',
              'updated_at': '2026-12-04T00:00:00Z',
            });
          },
        ),
      );
      await fixture.close();

      final owner = AtackDatabase(
        dbFactory: databaseFactoryFfi,
        databasePath: databasePath,
      );
      final upgraded = await owner.open();
      expect(await upgraded.getVersion(), AtackDatabase.schemaVersion);
      final preserved = (await upgraded.query('sync_outbox')).single;
      expect(preserved['operation_id'], 'op-purchase');
      expect(preserved['attempt_count'], 2);
      await upgraded.insert('sync_outbox', <String, Object?>{
        'operation_id': 'op-failed',
        'store_id': 'store',
        'user_id': 'user',
        'operation_type': 'EXPENSE_CREATE',
        'entity_id': 'expense',
        'payload_json': '{}',
        'status': 'FAILED',
        'created_at': '2026-12-04T00:00:01Z',
        'updated_at': '2026-12-04T00:00:01Z',
      });
      expect(await upgraded.query('sync_outbox'), hasLength(2));
      await owner.close();
    },
  );

  test('migrates v4 Outbox constraints to include customer and supplier operations', () async {
    final fixture = await databaseFactoryFfi.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (database, version) async {
          await database.execute('''
              CREATE TABLE _atack_runtime_metadata (
                key TEXT PRIMARY KEY NOT NULL,
                value TEXT NOT NULL
              )
            ''');
          await database.insert('_atack_runtime_metadata', <String, Object?>{
            'key': 'database_format',
            'value': 'atack_plus_sqlite_v4',
          });
          await database.execute('''
              CREATE TABLE sync_outbox (
                operation_id TEXT PRIMARY KEY NOT NULL,
                store_id TEXT NOT NULL,
                user_id TEXT NOT NULL,
                operation_type TEXT NOT NULL
                  CHECK (operation_type IN ('SALE_INVOICE', 'SALE_RETURN')),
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
          await database.insert('sync_outbox', <String, Object?>{
            'operation_id': 'v4-sale',
            'store_id': 'store',
            'user_id': 'user',
            'operation_type': 'SALE_INVOICE',
            'entity_id': 'invoice',
            'payload_json': '{}',
            'status': 'CONFLICT',
            'attempt_count': 2,
            'last_error_code': '23514',
            'created_at': '2026-12-12T00:00:00Z',
            'updated_at': '2026-12-12T00:00:01Z',
          });
          await database.insert('sync_conflicts', <String, Object?>{
            'operation_id': 'v4-sale',
            'error_code': '23514',
            'created_at': '2026-12-12T00:00:01Z',
          });
        },
      ),
    );
    await fixture.close();

    final owner = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: databasePath,
    );
    final database = await owner.open();

    expect(await database.getVersion(), AtackDatabase.schemaVersion);
    final preserved = (await database.query('sync_outbox')).single;
    expect(preserved['operation_id'], 'v4-sale');
    expect(preserved['status'], 'CONFLICT');
    expect(preserved['attempt_count'], 2);
    expect(
      (await database.query('sync_conflicts')).single['error_code'],
      '23514',
    );
    final metadata = await database.query(
      '_atack_runtime_metadata',
      where: 'key = ?',
      whereArgs: <Object?>['database_format'],
    );
    expect(metadata.single['value'], 'atack_plus_sqlite_v6');

    for (final operationType in [
      'CUSTOMER_CREATE',
      'CUSTOMER_UPDATE',
      'SUPPLIER_CREATE',
      'SUPPLIER_UPDATE',
    ]) {
      await database.insert('sync_outbox', <String, Object?>{
        'operation_id': operationType,
        'store_id': 'store',
        'user_id': 'owner',
        'operation_type': operationType,
        'entity_id': operationType,
        'payload_json': '{}',
        'created_at': '2026-12-12T00:00:02Z',
        'updated_at': '2026-12-12T00:00:02Z',
      });
    }
    expect(await database.query('sync_outbox'), hasLength(5));
    await owner.close();
  });

  test('concurrent first opens share one connection', () async {
    final owner = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: databasePath,
    );

    final results = await Future.wait(<Future<Database>>[
      owner.open(),
      owner.open(),
      owner.open(),
    ]);

    expect(identical(results[0], results[1]), isTrue);
    expect(identical(results[1], results[2]), isTrue);
    await owner.close();
  });

  test('repeated close is safe', () async {
    final owner = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: databasePath,
    );
    await owner.open();
    await owner.close();
    await owner.close();
    expect(owner.isOpen, isFalse);
  });
}
