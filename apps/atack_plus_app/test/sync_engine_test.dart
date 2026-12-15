import 'dart:convert';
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

  test('recovers from a real HTTP disconnect after server commit without duplicate mutation', () async {
    const operationId = '123e4567-e89b-42d3-a456-426614174060';
    const productId = '123e4567-e89b-42d3-a456-426614174061';
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.productCreate,
      entityId: productId,
      payload: <String, Object?>{
        'id': productId,
        'store_id': storeId,
        'name': 'Transport recovery product',
        'primary_unit_id': 'pcs',
        'is_active': true,
      },
    );

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final outboxIdsByKey = <String, String>{};
    final receivedIdempotencyKeys = <String>[];
    final appliedOutboxIds = <String>{};
    final serverErrors = <Object>[];
    var businessMutationCount = 0;
    var applyRequestCount = 0;

    server.listen((request) async {
      try {
        final function = request.uri.pathSegments.last;
        final decoded = jsonDecode(await utf8.decoder.bind(request).join());
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('RPC request body must be a JSON object');
        }
        final parameters = decoded;
        Object? response;

        if (function == 'create_outbox_entry') {
          final key = parameters['p_idempotency_key']! as String;
          receivedIdempotencyKeys.add(key);
          response = outboxIdsByKey.putIfAbsent(key, () => 'outbox-$key');
        } else if (function == 'apply_outbox_operation') {
          applyRequestCount++;
          final outboxId = parameters['p_outbox_id']! as String;
          if (appliedOutboxIds.add(outboxId)) {
            // Commit the simulated business mutation, then sever the TCP
            // connection before the client can receive its ACK.
            businessMutationCount++;
            final socket = await request.response.detachSocket(
              writeHeaders: false,
            );
            socket.destroy();
            return;
          }
          response = <String, Object?>{'success': true, 'duplicate': true};
        } else if (function == 'get_unsynced_records_page') {
          response = <String, Object?>{
            'events': <Object>[],
            'delivery_id': null,
            'has_more': false,
          };
        } else if (function == 'acknowledge_sync_cursor') {
          response = true;
        } else {
          throw StateError('Unexpected local RPC: $function');
        }

        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(response));
        await request.response.close();
      } catch (error) {
        serverErrors.add(error);
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      }
    });

    final gateway = _HttpSyncRpcGateway(
      'http://${server.address.address}:${server.port}',
    );
    final engine = _engine(database, credential, client, gateway);

    try {
      await expectLater(
        engine.synchronize(),
        throwsA(anyOf(isA<SocketException>(), isA<HttpException>())),
      );

      expect(businessMutationCount, 1);
      expect(applyRequestCount, 1);
      expect(receivedIdempotencyKeys, [operationId]);
      expect(await store.countOperations(storeId, 'PENDING'), 1);
      expect(await store.countOperations(storeId, 'FAILED'), 0);
      expect((await store.pendingOperations(storeId)).single.attemptCount, 1);

      // The server remains available: the next sync is the reconnect.
      final result = await engine.synchronize();

      expect(receivedIdempotencyKeys, [operationId, operationId]);
      expect(outboxIdsByKey, {operationId: 'outbox-$operationId'});
      expect(applyRequestCount, 2);
      expect(businessMutationCount, 1);
      expect(appliedOutboxIds, {'outbox-$operationId'});
      expect(serverErrors, isEmpty);
      expect(result.syncedOperations, 1);
      expect(result.pendingOperations, 0);
      expect(result.conflictedOperations, 0);

      final rows = await (await database.open()).query('sync_outbox');
      expect(rows.single['status'], 'SYNCED');
      expect(rows.single['attempt_count'], 2);
    } finally {
      gateway.close();
      await server.close(force: true);
    }
  });

  test(
    'retries a deadlock and completes the operation without a conflict',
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

      final result = await engine.synchronize();

      expect(result.syncedOperations, 1);
      expect(result.pendingOperations, 0);
      expect(result.conflictedOperations, 0);
      expect(attempts, 2);
      expect(await store.countOperations(storeId, 'PENDING'), 0);
      expect(await store.countOperations(storeId, 'CONFLICT'), 0);
      final connection = await database.open();
      final outbox = await connection.query('sync_outbox');
      expect(outbox.single['status'], 'SYNCED');
      expect(outbox.single['attempt_count'], 2);
    },
  );

  test(
    'retries an ambiguously committed purchase with the same operation ID',
    () async {
      const operationId = '123e4567-e89b-42d3-a456-426614174022';
      await store.enqueueOperation(
        operationId: operationId,
        storeId: storeId,
        userId: userId,
        operationType: SyncOperationType.purchaseCreate,
        entityId: 'purchase-$operationId',
        payload: <String, Object?>{'id': 'purchase-$operationId', 'items': []},
      );
      var serverApplied = false;
      final pushIds = <String>[];
      final gateway = _FakeSyncRpcGateway((function, parameters) async {
        if (function == 'process_purchase') {
          pushIds.add(parameters['p_operation_id']! as String);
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
      expect(await store.countOperations(storeId, 'PENDING'), 1);
      expect((await store.pendingOperations(storeId)).single.attemptCount, 1);

      final result = await engine.synchronize();

      expect(pushIds, [operationId, operationId]);
      expect(result.syncedOperations, 1);
      expect(result.pendingOperations, 0);
      expect(await store.countOperations(storeId, 'SYNCED'), 1);
    },
  );

  test('keeps rejected inventory operations visible as failed', () async {
    await store.enqueueOperation(
      operationId: 'rejected-stock-adjustment',
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.stockAdjustment,
      entityId: 'adjustment-a',
      payload: <String, Object?>{'id': 'adjustment-a'},
    );
    final gateway = _FakeSyncRpcGateway((function, parameters) async {
      if (function == 'process_stock_adjustment') {
        throw const PostgrestException(
          message: 'A business precondition was rejected',
          code: '23514',
        );
      }
      return _emptySyncPage(function, parameters);
    });

    final result = await _engine(
      database,
      credential,
      client,
      gateway,
    ).synchronize();

    expect(result.syncedOperations, 0);
    expect(result.conflictedOperations, 0);
    expect(result.pendingOperations, 0);
    final rows = await (await database.open()).query('sync_outbox');
    expect(rows.single['status'], 'FAILED');
    expect(rows.single['last_error_code'], '23514');
  });

  test(
    'retries SQLSTATE 40001 and succeeds without creating a conflict',
    () async {
      const operationId = '123e4567-e89b-42d3-a456-426614174099';
      await _enqueueSale(store, operationId, userId);
      var attempts = 0;
      final observedDelays = <Duration>[];
      final gateway = _FakeSyncRpcGateway((function, parameters) async {
        if (function == 'process_sale_invoice') {
          attempts++;
          if (attempts == 1) {
            throw const PostgrestException(
              message: 'serialization failure',
              code: '40001',
            );
          }
          return {'success': true, 'replayed': false};
        }
        return _emptySyncPage(function, parameters);
      });

      final result = await _engine(
        database,
        credential,
        client,
        gateway,
        delay: (duration) async => observedDelays.add(duration),
      ).synchronize();

      expect(attempts, 2);
      expect(observedDelays, [const Duration(milliseconds: 500)]);
      expect(result.syncedOperations, 1);
      expect(result.conflictedOperations, 0);
      expect(result.pendingOperations, 0);
      final row = (await (await database.open()).query('sync_outbox')).single;
      expect(row['status'], 'SYNCED');
      expect(row['attempt_count'], 2);
    },
  );

  test(
    'defers the rest of the push batch after a serialization failure exhausts retries',
    () async {
      const firstOperationId = '123e4567-e89b-42d3-a456-426614174100';
      const secondOperationId = '123e4567-e89b-42d3-a456-426614174101';
      await _enqueueSale(store, firstOperationId, userId);
      await _enqueueSale(store, secondOperationId, userId);
      var firstAttempts = 0;
      var secondAttempts = 0;
      final observedDelays = <Duration>[];
      final gateway = _FakeSyncRpcGateway((function, parameters) async {
        if (function == 'process_sale_invoice') {
          final operationId = parameters['p_operation_id']! as String;
          if (operationId == firstOperationId) {
            firstAttempts++;
            throw const PostgrestException(
              message: 'Serialization failure',
              code: '40001',
            );
          }
          secondAttempts++;
          return {'success': true, 'replayed': false};
        }
        return _emptySyncPage(function, parameters);
      });

      final result = await _engine(
        database,
        credential,
        client,
        gateway,
        delay: (duration) async => observedDelays.add(duration),
      ).synchronize();

      expect(firstAttempts, 4);
      expect(secondAttempts, 0);
      expect(observedDelays, [
        const Duration(milliseconds: 500),
        const Duration(seconds: 2),
        const Duration(seconds: 8),
      ]);
      expect(result.syncedOperations, 0);
      expect(result.conflictedOperations, 0);
      expect(result.pendingOperations, 2);
      expect(await store.countOperations(storeId, 'FAILED'), 0);
      final rows = await (await database.open()).query(
        'sync_outbox',
        orderBy: 'created_at, operation_id',
      );
      expect(rows, hasLength(2));
      expect(rows.every((row) => row['status'] == 'PENDING'), isTrue);
      expect(rows.first['attempt_count'], 4);
      expect(rows.last['attempt_count'], 0);

      // The next run reuses the same operation ID for the deferred operation,
      // then continues with the operation that was waiting behind it.
      firstAttempts = 0;
      secondAttempts = 0;
      observedDelays.clear();
      final recoveryGateway = _FakeSyncRpcGateway((function, parameters) async {
        if (function == 'process_sale_invoice') {
          final operationId = parameters['p_operation_id']! as String;
          if (operationId == firstOperationId) {
            firstAttempts++;
            return {'success': true, 'replayed': false};
          }
          secondAttempts++;
          return {'success': true, 'replayed': false};
        }
        return _emptySyncPage(function, parameters);
      });
      final recoveryResult = await _engine(
        database,
        credential,
        client,
        recoveryGateway,
      ).synchronize();
      expect(firstAttempts, 1);
      expect(secondAttempts, 1);
      expect(recoveryResult.syncedOperations, 2);
      expect(recoveryResult.pendingOperations, 0);
    },
  );

  test(
    'defers the push batch on a retryable response and recovers without loss or duplicate',
    () async {
      const firstOperationId = '123e4567-e89b-42d3-a456-426614174110';
      const secondOperationId = '123e4567-e89b-42d3-a456-426614174111';
      await _enqueueSale(store, firstOperationId, userId);
      await _enqueueSale(store, secondOperationId, userId);
      final before = await store.pendingOperations(storeId);
      final beforePayloads = <String, Map<String, Object?>>{
        for (final operation in before)
          operation.operationId: operation.payload,
      };
      final sentPayloads = <String, Map<String, Object?>>{};
      var firstAttempts = 0;
      var secondAttempts = 0;
      final observedDelays = <Duration>[];
      final gateway = _FakeSyncRpcGateway((function, parameters) async {
        if (function == 'process_sale_invoice') {
          final operationId = parameters['p_operation_id']! as String;
          sentPayloads[operationId] =
              (parameters['p_payload']! as Map).cast<String, Object?>();
          if (operationId == firstOperationId) {
            firstAttempts++;
            return <String, Object?>{
              'success': false,
              'retryable': true,
              'error_code': '40001',
              'error': 'serialization failure',
            };
          }
          secondAttempts++;
          return {'success': true, 'replayed': false};
        }
        return _emptySyncPage(function, parameters);
      });

      final result = await _engine(
        database,
        credential,
        client,
        gateway,
        delay: (duration) async => observedDelays.add(duration),
      ).synchronize();

      expect(firstAttempts, 4);
      expect(secondAttempts, 0);
      expect(observedDelays, [
        const Duration(milliseconds: 500),
        const Duration(seconds: 2),
        const Duration(seconds: 8),
      ]);
      expect(result.syncedOperations, 0);
      expect(result.conflictedOperations, 0);
      expect(result.failedOperations, 0);
      expect(result.pendingOperations, 2);
      expect(sentPayloads.keys.toSet(), {firstOperationId});
      expect(sentPayloads[firstOperationId], beforePayloads[firstOperationId]);
      final rows = await (await database.open()).query(
        'sync_outbox',
        orderBy: 'created_at, operation_id',
      );
      expect(rows, hasLength(2));
      expect(
        rows.map((row) => row['operation_id']).toSet(),
        {firstOperationId, secondOperationId},
      );
      expect(rows.every((row) => row['status'] == 'PENDING'), isTrue);
      expect(rows.first['attempt_count'], 4);
      expect(rows.last['attempt_count'], 0);
      final after = await store.pendingOperations(storeId);
      for (final operation in after) {
        expect(operation.payload, beforePayloads[operation.operationId]);
      }

      // Recovery uses the same operation IDs and applies each operation once.
      final applied = <String>{};
      final recoveryCalls = <String>[];
      final recoveryGateway = _FakeSyncRpcGateway((function, parameters) async {
        if (function == 'process_sale_invoice') {
          final operationId = parameters['p_operation_id']! as String;
          recoveryCalls.add(operationId);
          final firstApplication = applied.add(operationId);
          return {
            'success': true,
            'replayed': !firstApplication,
          };
        }
        return _emptySyncPage(function, parameters);
      });
      final recoveryResult = await _engine(
        database,
        credential,
        client,
        recoveryGateway,
      ).synchronize();

      expect(recoveryCalls, [firstOperationId, secondOperationId]);
      expect(applied, {firstOperationId, secondOperationId});
      expect(recoveryResult.syncedOperations, 2);
      expect(recoveryResult.pendingOperations, 0);
      expect(recoveryResult.conflictedOperations, 0);
      final finalRows = await (await database.open()).query('sync_outbox');
      expect(finalRows.every((row) => row['status'] == 'SYNCED'), isTrue);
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

  test('pushes each Outbox type to its explicit RPC contract', () async {
    final calls = <String, Map<String, Object?>>{};
    final genericPushTables = <String>[];
    // One entry per generic Push route, keyed by table and operation.
    final genericPushRoutes = <String, Map<String, Object?>>{};
    var index = 0;
    for (final operationType in SyncOperationType.values) {
      final operationId = 'outbox-operation-${index++}';
      await store.enqueueOperation(
        operationId: operationId,
        storeId: storeId,
        userId: userId,
        operationType: operationType,
        entityId: 'entity-$operationId',
        payload: <String, Object?>{'id': 'entity-$operationId'},
      );
    }

    final gateway = _FakeSyncRpcGateway((function, parameters) async {
      if (function == 'create_outbox_entry') {
        genericPushTables.add(parameters['p_table_name']! as String);
        genericPushRoutes['${parameters['p_table_name']}.${parameters['p_operation']}'] =
            parameters;
        calls[function] = parameters;
        return 'server-outbox-id';
      }
      if (function == 'apply_outbox_operation') {
        calls[function] = parameters;
        return {'success': true, 'replayed': false};
      }
      if (function != 'get_unsynced_records_page' &&
          function != 'acknowledge_sync_cursor') {
        calls[function] = parameters;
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

    expect(calls.keys.toSet(), {
      for (final operationType in SyncOperationType.values)
        if (!operationType.usesGenericPush) operationType.rpcName,
      'create_outbox_entry',
      'apply_outbox_operation',
    });
    expect(result.syncedOperations, SyncOperationType.values.length);
    expect(result.pendingOperations, 0);
    expect(calls['process_sale_invoice']!['p_device_token'], deviceToken);
    for (final function in <String>[
      'process_customer_payment',
      'process_supplier_payment',
      'process_product_price_update',
    ]) {
      expect(calls[function]!['p_device_id'], deviceId, reason: function);
      expect(calls[function]!['p_device_token'], deviceToken, reason: function);
    }
    expect(calls['create_stock_transfer']!['p_device_token'], isNull);
    expect(
      (calls['create_stock_transfer']!['p_payload']
          as Map<String, Object?>)['device_token'],
      deviceToken,
    );
    expect(calls['process_purchase']!['p_device_token'], isNull);
    expect(genericPushTables.toSet(), {'products', 'customers', 'suppliers'});

    // Every generic Push type must reach exactly one SQL Outbox route.
    final expectedGenericPushRoutes = <String, SyncOperationType>{
      for (final operationType in SyncOperationType.values)
        if (operationType.usesGenericPush)
          '${operationType.genericPushTable}.${operationType.genericPushOperation}':
              operationType,
    };
    expect(
      genericPushRoutes.keys.toSet(),
      expectedGenericPushRoutes.keys.toSet(),
    );

    // The Dart parameter names must match the SQL signature exactly.
    expect(calls['create_outbox_entry']!.keys.toSet(), {
      'p_store_id',
      'p_device_id',
      'p_table_name',
      'p_operation',
      'p_record_uuid',
      'p_idempotency_key',
      'p_record_json',
      'p_device_token',
    });
    expect(calls['apply_outbox_operation']!.keys.toSet(), {
      'p_outbox_id',
      'p_device_id',
      'p_device_token',
    });

    for (final entry in expectedGenericPushRoutes.entries) {
      final operationType = entry.value;
      final parameters = genericPushRoutes[entry.key]!;
      final operationId = parameters['p_idempotency_key'];
      expect(parameters['p_store_id'], storeId, reason: entry.key);
      expect(parameters['p_device_id'], deviceId, reason: entry.key);
      expect(parameters['p_device_token'], deviceToken, reason: entry.key);
      expect(parameters['p_table_name'], operationType.genericPushTable);
      expect(parameters['p_operation'], operationType.genericPushOperation);
      expect(operationId, isNotNull, reason: entry.key);
      expect(
        parameters['p_record_uuid'],
        'entity-$operationId',
        reason: entry.key,
      );
      expect(parameters['p_record_json'], {
        'id': 'entity-$operationId',
      }, reason: entry.key);
    }

    expect(calls['create_outbox_entry']!['p_device_token'], deviceToken);
    expect(calls['apply_outbox_operation']!['p_outbox_id'], 'server-outbox-id');
    expect(calls['apply_outbox_operation']!['p_device_id'], deviceId);
    expect(calls['apply_outbox_operation']!['p_device_token'], deviceToken);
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

  test('retries expense posting with the same idempotency key after a lost response', () async {
    const operationId = '123e4567-e89b-42d3-a456-426614174023';
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.expenseCreate,
      entityId: 'expense-$operationId',
      payload: <String, Object?>{
        'id': 'expense-$operationId',
        'amount': '1.0000',
      },
    );
    final operationIds = <String>[];
    var first = true;
    final gateway = _FakeSyncRpcGateway((function, parameters) async {
      if (function == 'process_expense') {
        operationIds.add(parameters['p_operation_id']! as String);
        if (first) {
          first = false;
          throw const SocketException('response lost after server commit');
        }
        return {'success': true, 'replayed': true};
      }
      return _emptySyncPage(function, parameters);
    });

    final engine = _engine(database, credential, client, gateway);
    await expectLater(engine.synchronize(), throwsA(isA<SocketException>()));
    expect(await store.countOperations(storeId, 'PENDING'), 1);
    final result = await engine.synchronize();

    expect(operationIds, [operationId, operationId]);
    expect(result.syncedOperations, 1);
    expect(await store.countOperations(storeId, 'SYNCED'), 1);
  });

  test('retries revenue posting with the same idempotency key after a lost response', () async {
    const operationId = '123e4567-e89b-42d3-a456-426614174033';
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.revenueCreate,
      entityId: 'revenue-$operationId',
      payload: <String, Object?>{
        'id': 'revenue-$operationId',
        'amount': '1.0000',
      },
    );
    final operationIds = <String>[];
    var first = true;
    final gateway = _FakeSyncRpcGateway((function, parameters) async {
      if (function == 'process_revenue') {
        operationIds.add(parameters['p_operation_id']! as String);
        if (first) {
          first = false;
          throw const SocketException(
            'revenue response lost after server commit',
          );
        }
        return {'success': true, 'replayed': true};
      }
      return _emptySyncPage(function, parameters);
    });

    final engine = _engine(database, credential, client, gateway);
    await expectLater(engine.synchronize(), throwsA(isA<SocketException>()));
    expect(await store.countOperations(storeId, 'PENDING'), 1);
    final result = await engine.synchronize();

    expect(operationIds, [operationId, operationId]);
    expect(result.syncedOperations, 1);
    expect(await store.countOperations(storeId, 'SYNCED'), 1);
  });

  test(
    'retries generic product Push using the same server Outbox idempotency key',
    () async {
      const operationId = '123e4567-e89b-42d3-a456-426614174024';
      const productId = '123e4567-e89b-42d3-a456-426614174025';
      await store.enqueueOperation(
        operationId: operationId,
        storeId: storeId,
        userId: userId,
        operationType: SyncOperationType.productCreate,
        entityId: productId,
        payload: <String, Object?>{
          'id': productId,
          'store_id': storeId,
          'name': 'Coffee',
          'primary_unit_id': 'pcs',
          'is_active': true,
        },
      );
      final idempotencyKeys = <String>[];
      var applyAttempts = 0;
      final gateway = _FakeSyncRpcGateway((function, parameters) async {
        if (function == 'create_outbox_entry') {
          idempotencyKeys.add(parameters['p_idempotency_key']! as String);
          return 'stable-outbox-id';
        }
        if (function == 'apply_outbox_operation') {
          applyAttempts++;
          if (applyAttempts == 1) {
            throw const SocketException('apply response lost');
          }
          return {'success': true, 'duplicate': true};
        }
        return _emptySyncPage(function, parameters);
      });

      final engine = _engine(database, credential, client, gateway);
      await expectLater(engine.synchronize(), throwsA(isA<SocketException>()));
      expect(await store.countOperations(storeId, 'PENDING'), 1);
      final result = await engine.synchronize();

      expect(idempotencyKeys, [operationId, operationId]);
      expect(applyAttempts, 2);
      expect(result.syncedOperations, 1);
      expect(await store.countOperations(storeId, 'SYNCED'), 1);
    },
  );

  test('retries product price updates with the same operation ID', () async {
    const operationId = '123e4567-e89b-42d3-a456-426614174029';
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.productPriceUpdate,
      entityId: 'product-$operationId',
      payload: <String, Object?>{
        'id': 'product-$operationId',
        'expected_default_sale_price': '10.0000',
        'default_sale_price': '12.5000',
      },
    );
    final operationIds = <String>[];
    var first = true;
    final gateway = _FakeSyncRpcGateway((function, parameters) async {
      if (function == 'process_product_price_update') {
        operationIds.add(parameters['p_operation_id']! as String);
        if (first) {
          first = false;
          throw const SocketException('price response lost after commit');
        }
        return {'success': true, 'replayed': true};
      }
      return _emptySyncPage(function, parameters);
    });

    final engine = _engine(database, credential, client, gateway);
    await expectLater(engine.synchronize(), throwsA(isA<SocketException>()));
    expect(await store.countOperations(storeId, 'PENDING'), 1);
    final result = await engine.synchronize();

    expect(operationIds, [operationId, operationId]);
    expect(result.syncedOperations, 1);
    expect(await store.countOperations(storeId, 'SYNCED'), 1);
  });

  test('does not overwrite a stale product base price', () async {
    const operationId = '123e4567-e89b-42d3-a456-426614174032';
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.productPriceUpdate,
      entityId: 'product-$operationId',
      payload: <String, Object?>{
        'id': 'product-$operationId',
        'expected_default_sale_price': '10.0000',
        'default_sale_price': '12.5000',
      },
    );
    final gateway = _FakeSyncRpcGateway((function, parameters) async {
      if (function == 'process_product_price_update') {
        // Phase A / C3: the server records the PRICE conflict and returns it.
        return <String, Object?>{
          'success': false,
          'conflict': true,
          'conflict_id': '123e4567-e89b-42d3-a456-426614174099',
          'conflict_type': 'PRICE',
          'error_code': 'COMMERCIAL_CONFLICT',
          'error': 'Operation conflicts with a committed change',
        };
      }
      return _emptySyncPage(function, parameters);
    });

    final result = await _engine(
      database,
      credential,
      client,
      gateway,
    ).synchronize();

    expect(result.syncedOperations, 0);
    expect(result.conflictedOperations, 1);
    expect(result.pendingOperations, 0);
    final row = (await (await database.open()).query('sync_outbox')).single;
    expect(row['status'], 'CONFLICT');
    expect(row['last_error_code'], 'COMMERCIAL_CONFLICT');
  });

  test('retries a product unit update with the same operation ID after a lost response', () async {
    const operationId = '123e4567-e89b-42d3-a456-426614174033';
    const unitId = '123e4567-e89b-42d3-a456-426614174034';
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.productUnitUpsert,
      entityId: unitId,
      payload: <String, Object?>{
        'id': unitId,
        'product_id': '123e4567-e89b-42d3-a456-426614174035',
        'unit_id': 'box',
        'expected_exists': false,
        'expected_conversion_factor': null,
        'expected_sale_price': null,
        'expected_purchase_price': null,
        'conversion_factor': '12.000000',
        'sale_price': '99.0000',
        'purchase_price': null,
      },
    );
    final operationIds = <String>[];
    var first = true;
    final gateway = _FakeSyncRpcGateway((function, parameters) async {
      if (function == 'process_product_unit_upsert') {
        operationIds.add(parameters['p_operation_id']! as String);
        if (first) {
          first = false;
          throw const SocketException('Response lost after request');
        }
        return {'success': true, 'replayed': false};
      }
      return _emptySyncPage(function, parameters);
    });
    final engine = _engine(database, credential, client, gateway);

    await expectLater(engine.synchronize(), throwsA(isA<SocketException>()));
    final result = await engine.synchronize();

    expect(operationIds, [operationId, operationId]);
    expect(result.syncedOperations, 1);
    expect(result.pendingOperations, 0);
    expect(await store.countOperations(storeId, 'SYNCED'), 1);
  });

  test(
    'routes product metadata updates only through generic Push UPDATE',
    () async {
      const operationId = '123e4567-e89b-42d3-a456-426614174026';
      const productId = '123e4567-e89b-42d3-a456-426614174027';
      await store.enqueueOperation(
        operationId: operationId,
        storeId: storeId,
        userId: userId,
        operationType: SyncOperationType.productUpdate,
        entityId: productId,
        payload: <String, Object?>{
          'id': productId,
          'store_id': storeId,
          'name': 'Coffee beans',
        },
      );
      final pushCalls = <String, Map<String, Object?>>{};
      final gateway = _FakeSyncRpcGateway((function, parameters) async {
        if (function == 'create_outbox_entry') {
          pushCalls[function] = parameters;
          return 'product-update-outbox';
        }
        if (function == 'apply_outbox_operation') {
          pushCalls[function] = parameters;
          return {'success': true, 'replayed': false};
        }
        if (function != 'get_unsynced_records_page' &&
            function != 'acknowledge_sync_cursor') {
          fail('Unexpected RPC route for product update: $function');
        }
        return _emptySyncPage(function, parameters);
      });

      final result = await _engine(
        database,
        credential,
        client,
        gateway,
      ).synchronize();

      expect(result.syncedOperations, 1);
      expect(pushCalls['create_outbox_entry']!['p_operation'], 'UPDATE');
      expect(pushCalls['create_outbox_entry']!['p_record_uuid'], productId);
      expect(
        pushCalls['create_outbox_entry']!['p_idempotency_key'],
        operationId,
      );
      expect(pushCalls['create_outbox_entry']!['p_device_token'], deviceToken);
    },
  );

  test(
    'keeps rejected expense posting visible as a permanent failure',
    () async {
      const operationId = '123e4567-e89b-42d3-a456-426614174028';
      await store.enqueueOperation(
        operationId: operationId,
        storeId: storeId,
        userId: userId,
        operationType: SyncOperationType.expenseCreate,
        entityId: 'expense-$operationId',
        payload: <String, Object?>{
          'id': 'expense-$operationId',
          'amount': '1.0000',
        },
      );
      final gateway = _FakeSyncRpcGateway((function, parameters) async {
        if (function == 'process_expense') {
          throw const PostgrestException(
            message: 'Operating expense account 6000 is required',
            code: '23514',
          );
        }
        return _emptySyncPage(function, parameters);
      });

      final result = await _engine(
        database,
        credential,
        client,
        gateway,
      ).synchronize();

      expect(result.syncedOperations, 0);
      expect(result.pendingOperations, 0);
      expect(result.conflictedOperations, 0);
      final row = (await (await database.open()).query('sync_outbox')).single;
      expect(row['operation_type'], 'EXPENSE_CREATE');
      expect(row['status'], 'FAILED');
      expect(row['last_error_code'], '23514');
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
  test(
    'retries a retryable generic Push rejection with the same idempotency key',
    () async {
      const operationId = '123e4567-e89b-42d3-a456-426614174050';
      const productId = '123e4567-e89b-42d3-a456-426614174051';
      await store.enqueueOperation(
        operationId: operationId,
        storeId: storeId,
        userId: userId,
        operationType: SyncOperationType.productCreate,
        entityId: productId,
        payload: <String, Object?>{
          'id': productId,
          'store_id': storeId,
          'name': 'Tea',
          'primary_unit_id': 'pcs',
          'is_active': true,
        },
      );
      final idempotencyKeys = <String>[];
      var applyAttempts = 0;
      final observedDelays = <Duration>[];
      final gateway = _FakeSyncRpcGateway((function, parameters) async {
        if (function == 'create_outbox_entry') {
          idempotencyKeys.add(parameters['p_idempotency_key']! as String);
          return 'transient-outbox-id';
        }
        if (function == 'apply_outbox_operation') {
          applyAttempts++;
          if (applyAttempts == 1) {
            return {
              'success': false,
              'retryable': true,
              'error_code': '40001',
              'error': 'serialization failure inside apply',
            };
          }
          return {'success': true, 'duplicate': true};
        }
        return _emptySyncPage(function, parameters);
      });
      final result = await _engine(
        database,
        credential,
        client,
        gateway,
        delay: (duration) async => observedDelays.add(duration),
      ).synchronize();
      expect(applyAttempts, 2);
      expect(idempotencyKeys, [operationId, operationId]);
      expect(observedDelays, [const Duration(milliseconds: 500)]);
      expect(result.syncedOperations, 1);
      expect(result.conflictedOperations, 0);
      final row = (await (await database.open()).query('sync_outbox')).single;
      expect(row['status'], 'SYNCED');
      expect(row['attempt_count'], 2);
    },
  );

  test(
    'keeps a retryable generic Push failure pending after the retry budget',
    () async {
      const operationId = '123e4567-e89b-42d3-a456-426614174052';
      const productId = '123e4567-e89b-42d3-a456-426614174053';
      await store.enqueueOperation(
        operationId: operationId,
        storeId: storeId,
        userId: userId,
        operationType: SyncOperationType.productCreate,
        entityId: productId,
        payload: <String, Object?>{
          'id': productId,
          'store_id': storeId,
          'name': 'Coffee',
          'primary_unit_id': 'pcs',
          'is_active': true,
        },
      );
      var applyAttempts = 0;
      final observedDelays = <Duration>[];
      final gateway = _FakeSyncRpcGateway((function, parameters) async {
        if (function == 'create_outbox_entry') {
          return 'busy-outbox-id';
        }
        if (function == 'apply_outbox_operation') {
          applyAttempts++;
          return {
            'success': false,
            'retryable': true,
            'error_code': '40P01',
            'error': 'deadlock detected inside apply',
          };
        }
        return _emptySyncPage(function, parameters);
      });
      final result = await _engine(
        database,
        credential,
        client,
        gateway,
        delay: (duration) async => observedDelays.add(duration),
      ).synchronize();
      expect(applyAttempts, 4);
      expect(observedDelays, [
        const Duration(milliseconds: 500),
        const Duration(seconds: 2),
        const Duration(seconds: 8),
      ]);
      expect(result.syncedOperations, 0);
      expect(result.conflictedOperations, 0);
      expect(result.pendingOperations, 1);
      expect(await store.countOperations(storeId, 'FAILED'), 0);
      final row = (await (await database.open()).query('sync_outbox')).single;
      expect(row['status'], 'PENDING');
      expect(row['attempt_count'], 4);
    },
  );

  test('reports permanent push failures separately from conflicts', () async {
    const operationId = '123e4567-e89b-42d3-a456-426614174070';
    await _enqueueSale(store, operationId, userId);
    final gateway = _FakeSyncRpcGateway((function, parameters) async {
      if (function == 'process_sale_invoice') {
        return {'success': false, 'error_code': 'BUSINESS_REJECTED'};
      }
      return _emptySyncPage(function, parameters);
    });

    final result = await _engine(
      database,
      credential,
      client,
      gateway,
    ).synchronize();

    expect(result.syncedOperations, 0);
    expect(result.failedOperations, 1);
    expect(result.conflictedOperations, 0);
    expect(result.pendingOperations, 0);
    expect(result.stageDiagnostics.map((diagnostic) => diagnostic.stage), [
      'snapshot',
      'push',
      'pull',
    ]);
    expect(result.stageDiagnostics[0].status, 'skipped');
    expect(result.stageDiagnostics[1].status, 'completed_with_attention');
    expect(result.stageDiagnostics[1].detail, contains('failed=1'));
    expect(result.stageDiagnostics[2].status, 'completed');
    expect(await store.countOperations(storeId, 'FAILED'), 1);
  });

  test('keeps an Outbox idempotency conflict out of the local conflict state', () async {
    const operationId = '123e4567-e89b-42d3-a456-426614174054';
    const productId = '123e4567-e89b-42d3-a456-426614174055';
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.productCreate,
      entityId: productId,
      payload: <String, Object?>{
        'id': productId,
        'store_id': storeId,
        'name': 'Sugar',
        'primary_unit_id': 'pcs',
        'is_active': true,
      },
    );
    final gateway = _FakeSyncRpcGateway((function, parameters) async {
      if (function == 'create_outbox_entry') {
        return 'conflict-outbox-id';
      }
      if (function == 'apply_outbox_operation') {
        return {
          'success': false,
          'conflict': true,
          'error_code': 'IDEMPOTENCY_CONFLICT',
          'error': 'Idempotency key reused with different payload',
        };
      }
      return _emptySyncPage(function, parameters);
    });
    final result = await _engine(
      database,
      credential,
      client,
      gateway,
    ).synchronize();
    // ATK01 is an idempotency-key defect, not a money or inventory conflict.
    expect(result.syncedOperations, 0);
    expect(result.conflictedOperations, 0);
    expect(result.failedOperations, 1);
    expect(result.pendingOperations, 0);
    final row = (await (await database.open()).query('sync_outbox')).single;
    expect(row['status'], 'FAILED');
    expect(row['last_error_code'], 'IDEMPOTENCY_CONFLICT');
  });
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
  SyncRpcGateway gateway, {
  Future<void> Function(Duration)? delay,
}) => SyncEngine(
  client: client,
  database: database,
  credential: credential,
  rpcGateway: gateway,
  delay: delay ?? (_) async {},
);

Object? _emptySyncPage(String function, Map<String, Object?> _) {
  if (function == 'get_unsynced_records_page') {
    return {'events': <Object>[], 'delivery_id': null, 'has_more': false};
  }
  if (function == 'acknowledge_sync_cursor') return true;
  throw StateError('Unexpected RPC: $function');
}

class _HttpSyncRpcGateway implements SyncRpcGateway {
  _HttpSyncRpcGateway(this.baseUrl);

  final String baseUrl;
  final HttpClient _httpClient = HttpClient();

  @override
  bool get isAuthenticated => true;

  @override
  Future<Object?> rpc(String function, Map<String, Object?> parameters) async {
    final request = await _httpClient.postUrl(
      Uri.parse('$baseUrl/rpc/$function'),
    );
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(parameters));
    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        'Local RPC $function returned HTTP ${response.statusCode}: $body',
      );
    }
    return jsonDecode(body);
  }

  void close() => _httpClient.close(force: true);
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
