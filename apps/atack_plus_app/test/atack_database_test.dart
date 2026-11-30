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
