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
      expect(metadata.single['value'], 'atack_plus_sqlite_v2');
      await owner.close();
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
    'failed version upgrade preserves the original fixture atomically',
    () async {
      final fixture = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (database, version) async {
            await database.execute(
              'CREATE TABLE legacy_fixture (id INTEGER PRIMARY KEY, value TEXT NOT NULL)',
            );
            await database.insert('legacy_fixture', <String, Object?>{
              'value': 'must-survive',
            });
          },
        ),
      );
      expect(await fixture.getVersion(), 3);
      await fixture.close();

      final owner = AtackDatabase(
        dbFactory: databaseFactoryFfi,
        databasePath: databasePath,
      );
      await expectLater(
        owner.open(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('SQLite downgrade is not supported'),
          ),
        ),
      );

      final unchanged = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(version: 3),
      );
      expect(await unchanged.getVersion(), 3);
      final rows = await unchanged.query('legacy_fixture');
      expect(rows, hasLength(1));
      expect(rows.single['value'], 'must-survive');
      expect(
        await unchanged.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='_atack_runtime_metadata'",
        ),
        isEmpty,
      );
      await unchanged.close();
      await owner.close();
    },
  );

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
