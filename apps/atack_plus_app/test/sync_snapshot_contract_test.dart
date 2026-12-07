import 'dart:convert';
import 'dart:io';

import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/sync_device_credential_storage.dart';
import 'package:atack_plus/src/sync_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const storeId = '123e4567-e89b-42d3-a456-426614174000';
  const userId = '123e4567-e89b-42d3-a456-426614174001';
  const deviceId = '123e4567-e89b-42d3-a456-426614174002';

  late Directory temporaryDirectory;
  late AtackDatabase database;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'atack-plus-sync-snapshot-',
    );
    database = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: p.join(temporaryDirectory.path, 'snapshot.db'),
    );
    await database.open();
  });

  tearDown(() async {
    await database.close();
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test(
    'initial snapshot uses the verified product and ledger column contracts',
    () async {
      final requests = <Uri>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final subscription = server.listen((request) async {
        requests.add(request.requestedUri);
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<Object>[]));
        await request.response.close();
      });
      final client = SupabaseClient(
        'http://${server.address.address}:${server.port}',
        'test-key',
      );

      try {
        final gateway = _AuthenticatedEmptySyncGateway();
        final engine = SyncEngine(
          client: client,
          database: database,
          credential: SyncDeviceCredential(
            storeId: storeId,
            userId: userId,
            deviceId: deviceId,
            deviceToken: List<String>.filled(64, 'a').join(),
          ),
          includeOwnerModuleData: true,
          rpcGateway: gateway,
        );

        await engine.synchronize();

        final productsQuery = requests.singleWhere(
          (uri) => uri.path.endsWith('/products'),
        );
        final productColumns = productsQuery.queryParameters['select']!.split(
          ',',
        );
        expect(
          productColumns,
          containsAll(['id', 'store_id', 'name', 'barcode']),
        );
        expect(productColumns, isNot(contains('sku')));

        final customerLedgerQuery = requests.singleWhere(
          (uri) => uri.path.endsWith('/customer_ledgers'),
        );
        final ledgerColumns = customerLedgerQuery.queryParameters['select']!
            .split(',');
        expect(
          ledgerColumns,
          containsAll(['id', 'customer_id', 'type', 'amount']),
        );
        expect(ledgerColumns, isNot(contains('store_id')));
        expect(
          customerLedgerQuery.queryParameters,
          isNot(contains('store_id')),
        );
        expect(
          gateway.pulledTables,
          containsAll([
            'stock_movements',
            'purchase_receipts',
            'stock_transfers',
            'stock_count_sessions',
            'expenses',
            'journal_entries',
          ]),
        );
      } finally {
        await client.dispose();
        await subscription.cancel();
        await server.close(force: true);
      }
    },
  );

  test('reports the exact initial-snapshot table when PostgREST rejects it', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final subscription = server.listen((request) async {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'code': '42703',
          'details': null,
          'hint': null,
          'message': 'column products.invalid_column does not exist',
        }),
      );
      await request.response.close();
    });
    final client = SupabaseClient(
      'http://${server.address.address}:${server.port}',
      'test-key',
    );

    try {
      final engine = SyncEngine(
        client: client,
        database: database,
        credential: SyncDeviceCredential(
          storeId: storeId,
          userId: userId,
          deviceId: deviceId,
          deviceToken: List<String>.filled(64, 'a').join(),
        ),
        rpcGateway: _AuthenticatedEmptySyncGateway(),
      );

      await expectLater(
        engine.synchronize(),
        throwsA(
          isA<SyncStageFailure>()
              .having((error) => error.stage, 'stage', 'snapshot:products')
              .having((error) => error.errorCode, 'errorCode', '42703'),
        ),
      );
    } finally {
      await client.dispose();
      await subscription.cancel();
      await server.close(force: true);
    }
  });
}

class _AuthenticatedEmptySyncGateway implements SyncRpcGateway {
  final pulledTables = <String>[];

  @override
  bool get isAuthenticated => true;

  @override
  Future<Object?> rpc(String function, Map<String, Object?> parameters) async {
    if (function == 'get_unsynced_records_page') {
      pulledTables.add(parameters['p_table_name']! as String);
      return {'events': <Object>[], 'delivery_id': null, 'has_more': false};
    }
    if (function == 'acknowledge_sync_cursor') return true;
    throw StateError('Unexpected RPC: $function');
  }
}
