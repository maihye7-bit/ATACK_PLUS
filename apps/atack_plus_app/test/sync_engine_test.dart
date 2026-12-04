import 'dart:io';

import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:atack_plus/src/sync_device_credential_storage.dart';
import 'package:atack_plus/src/sync_engine.dart';
import 'package:atack_plus/src/sync_operation_type.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const storeId = '123e4567-e89b-42d3-a456-426614174000';

void main() {
  const userId = '123e4567-e89b-42d3-a456-426614174001';
  const otherUserId = '123e4567-e89b-42d3-a456-426614174002';
  const deviceId = '123e4567-e89b-42d3-a456-426614174003';
  const otherDeviceId = '123e4567-e89b-42d3-a456-426614174004';
  final deviceToken = List<String>.filled(64, 'a').join();

  late Directory temporaryDirectory;
  late AtackDatabase database;
  late OfflineStore store;
  late SupabaseClient client;
  late SyncDeviceCredential credential;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'atack-plus-sync-engine-',
    );
    database = _databaseAt(temporaryDirectory, 'device-a.db');
    await database.open();
    store = OfflineStore(database);
    await store.markSnapshotComplete(storeId);
    client = SupabaseClient('http://127.0.0.1:1', 'test-key');
    credential = SyncDeviceCredential(
      storeId: storeId,
      userId: userId,
      deviceId: deviceId,
      deviceToken: deviceToken,
    );
  });

  tearDown(() async {
    await database.close();
    await client.dispose();
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test(
    'retries an ambiguously committed sale with the same operation ID',
    () async {
      const operationId = '123e4567-e89b-42d3-a456-426614174010';
      await _enqueueSale(store, operationId, userId);
      var serverApplied = false;
      final pushIds = <String>[];
      final gateway = _FakeSyncRpcGateway((function, parameters) async {
        if (function == 'process_sale_invoice') {
          final id = parameters['p_operation_id']! as String;
          pushIds.add(id);
          if (!serverApplied) {
            serverApplied = true;
            throw const SocketException('response lost after server commit');
          }
          return {'success': true, 'replayed': true};
        }
        return _emptySyncPage(function, parameters);
      });
      final engine = _engine(database, credential, client, gateway);

      await expectLater(engine.synchronize(), throwsA(isA<SocketException>()));
      var pending = await store.pendingOperations(storeId);
      expect(pending.single.attemptCount, 1);

      await database.close();
      await database.open();
      final result = await engine.synchronize();

      expect(pushIds, [operationId, operationId]);
      expect(serverApplied, isTrue);
      expect(result.syncedOperations, 1);
      expect(result.pendingOperations, 0);
      final connection = await database.open();
      final outbox = await connection.query('sync_outbox');
      expect(outbox.single['status'], 'SYNCED');
      expect(outbox.single['attempt_count'], 2);
    },
  );

  test(
    'keeps deadlock retries pending instead of marking a conflict',
    () async {
      const operationId = '123e4567-e89b-42d3-a456-426614174020';
      await _enqueueSale(store, operationId, userId);
      var attempts = 0;
      final gateway = _FakeSyncRpcGateway((function, parameters) async {
        if (function == 'process_sale_invoice') {
          attempts++;
          if (attempts == 1) {
            throw const PostgrestException(
              message: 'deadlock detected',
              code: '40P01',
            );
          }
          return {'success': true, 'replayed': false};
        }
        return _emptySyncPage(function, parameters);
      });
      final engine = _engine(database, credential, client, gateway);

      await expectLater(
        engine.synchronize(),
        throwsA(isA<PostgrestException>()),
      );
      expect(await store.countOperations(storeId, 'PENDING'), 1);
      expect(await store.countOperations(storeId, 'CONFLICT'), 0);
      expect((await store.pendingOperations(storeId)).single.attemptCount, 1);

      final result = await engine.synchronize();
      expect(result.syncedOperations, 1);
      expect(attempts, 2);
    },
  );

  test('sends sale returns to the sale-return RPC', () async {
    const operationId = '123e4567-e89b-42d3-a456-426614174021';
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.saleReturn,
      entityId: 'return-$operationId',
      payload: <String, Object?>{'id': 'return-$operationId'},
    );
    final pushedFunctions = <String>[];
    final gateway = _FakeSyncRpcGateway((function, parameters) async {
      if (function == 'process_sale_return') {
        pushedFunctions.add(function);
        expect(parameters['p_operation_id'], operationId);
        return {'success': true, 'replayed': false};
      }
      return _emptySyncPage(function, parameters);
    });

    final result = await _engine(
      database,
      credential,
      client,
      gateway,
    ).synchronize();

    expect(pushedFunctions, ['process_sale_return']);
    expect(result.syncedOperations, 1);
    expect(await store.countOperations(storeId, 'PENDING'), 0);
  });

  test('does not push an outbox operation owned by another seller', () async {
    const matchingOperationId = '123e4567-e89b-42d3-a456-426614174030';
    const otherOperationId = '123e4567-e89b-42d3-a456-426614174031';
    await _enqueueSale(store, matchingOperationId, userId);
    await _enqueueSale(store, otherOperationId, otherUserId);
    final pushedIds = <String>[];
    final gateway = _FakeSyncRpcGateway((function, parameters) async {
      if (function == 'process_sale_invoice') {
        pushedIds.add(parameters['p_operation_id']! as String);
        return {'success': true, 'replayed': false};
      }
      return _emptySyncPage(function, parameters);
    });

    await _engine(database, credential, client, gateway).synchronize();

    expect(pushedIds, [matchingOperationId]);
    final pending = await store.pendingOperations(storeId);
    expect(pending.single.operationId, otherOperationId);
    expect(pending.single.userId, otherUserId);
  });

  test('rolls back a malformed pull page and never acknowledges it', () async {
    var acknowledgements = 0;
    final gateway = _FakeSyncRpcGateway((function, parameters) async {
      if (function == 'get_unsynced_records_page' &&
          parameters['p_table_name'] == 'products') {
        return {
          'delivery_id': 'delivery-invalid',
          'has_more': false,
          'events': [
            {
              'table_name': 'products',
              'record_uuid': 'product-a',
              'event_type': 'INSERT',
              'sync_cursor': 1,
              'record_json': {'id': 'product-a', 'store_id': storeId},
            },
            'not-an-event',
          ],
        };
      }
      if (function == 'acknowledge_sync_cursor') {
        acknowledgements++;
        return true;
      }
      return _emptySyncPage(function, parameters);
    });

    await expectLater(
      _engine(database, credential, client, gateway).synchronize(),
      throwsA(isA<FormatException>()),
    );

    expect(acknowledgements, 0);
    expect(
      await store.records(storeId: storeId, tableName: 'products'),
      isEmpty,
    );
  });

  test(
    'acknowledges a pull page only after its records are committed',
    () async {
      var pageSent = false;
      var recordsVisibleAtAck = 0;
      final gateway = _FakeSyncRpcGateway((function, parameters) async {
        if (function == 'get_unsynced_records_page' &&
            parameters['p_table_name'] == 'products' &&
            !pageSent) {
          pageSent = true;
          return {
            'delivery_id': 'delivery-products',
            'has_more': false,
            'events': [
              {
                'table_name': 'products',
                'record_uuid': 'product-a',
                'event_type': 'INSERT',
                'sync_cursor': 1,
                'record_json': {'id': 'product-a', 'store_id': storeId},
              },
            ],
          };
        }
        if (function == 'acknowledge_sync_cursor') {
          recordsVisibleAtAck = (await store.records(
            storeId: storeId,
            tableName: 'products',
          )).length;
          return true;
        }
        return _emptySyncPage(function, parameters);
      });

      await _engine(database, credential, client, gateway).synchronize();

      expect(recordsVisibleAtAck, 1);
    },
  );

  test(
    'two offline devices push distinct operations with their own credentials',
    () async {
      const operationA = '123e4567-e89b-42d3-a456-426614174040';
      const operationB = '123e4567-e89b-42d3-a456-426614174041';
      await _enqueueSale(store, operationA, userId);

      final databaseB = _databaseAt(temporaryDirectory, 'device-b.db');
      await databaseB.open();
      final storeB = OfflineStore(databaseB);
      await storeB.markSnapshotComplete(storeId);
      await _enqueueSale(storeB, operationB, userId);
      final credentialB = SyncDeviceCredential(
        storeId: storeId,
        userId: userId,
        deviceId: otherDeviceId,
        deviceToken: List<String>.filled(64, 'b').join(),
      );
      final pushedDevices = <String, String>{};
      final appliedOperations = <String>{};
      final gateway = _FakeSyncRpcGateway((function, parameters) async {
        if (function == 'process_sale_invoice') {
          final operationId = parameters['p_operation_id']! as String;
          pushedDevices[operationId] = parameters['p_device_id']! as String;
          appliedOperations.add(operationId);
          return {'success': true, 'replayed': false};
        }
        return _emptySyncPage(function, parameters);
      });

      await Future.wait([
        _engine(database, credential, client, gateway).synchronize(),
        _engine(databaseB, credentialB, client, gateway).synchronize(),
      ]);

      expect(appliedOperations, {operationA, operationB});
      expect(pushedDevices[operationA], deviceId);
      expect(pushedDevices[operationB], otherDeviceId);
      await databaseB.close();
    },
  );
}

AtackDatabase _databaseAt(Directory directory, String fileName) =>
    AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: p.join(directory.path, fileName),
    );

Future<void> _enqueueSale(
  OfflineStore store,
  String operationId,
  String ownerId,
) => store.enqueueOperation(
  operationId: operationId,
  storeId: storeId,
  userId: ownerId,
  operationType: SyncOperationType.saleInvoice,
  entityId: 'invoice-$operationId',
  payload: {'id': 'invoice-$operationId', 'items': <Object>[]},
);

SyncEngine _engine(
  AtackDatabase database,
  SyncDeviceCredential credential,
  SupabaseClient client,
  SyncRpcGateway gateway,
) => SyncEngine(
  client: client,
  database: database,
  credential: credential,
  rpcGateway: gateway,
);

Object? _emptySyncPage(String function, Map<String, Object?> _) {
  if (function == 'get_unsynced_records_page') {
    return {'events': <Object>[], 'delivery_id': null, 'has_more': false};
  }
  if (function == 'acknowledge_sync_cursor') return true;
  throw StateError('Unexpected RPC: $function');
}

class _FakeSyncRpcGateway implements SyncRpcGateway {
  _FakeSyncRpcGateway(this._handler);

  final Future<Object?> Function(
    String function,
    Map<String, Object?> parameters,
  )
  _handler;

  @override
  bool get isAuthenticated => true;

  @override
  Future<Object?> rpc(String function, Map<String, Object?> parameters) =>
      _handler(function, parameters);
}
