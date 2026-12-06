import 'dart:io';

import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:atack_plus/src/sync_operation_type.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory temporaryDirectory;
  late AtackDatabase database;
  late OfflineStore store;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'atack-plus-offline-store-',
    );
    database = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: p.join(temporaryDirectory.path, 'offline.db'),
    );
    await database.open();
    store = OfflineStore(database);
  });

  tearDown(() async {
    await database.close();
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test(
    'applies snapshot records and newer change events idempotently',
    () async {
      await store.applySnapshotRecords(
        storeId: 'store-a',
        tableName: 'products',
        records: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'product-a',
            'store_id': 'store-a',
            'name': 'Dish soap',
          },
        ],
      );

      await store.applyPullPage(
        storeId: 'store-a',
        tableName: 'products',
        page: <String, dynamic>{
          'delivery_id': 'delivery-1',
          'events': <Map<String, dynamic>>[
            <String, dynamic>{
              'table_name': 'products',
              'record_uuid': 'product-a',
              'event_type': 'UPDATE',
              'sync_cursor': 5,
              'record_json': <String, dynamic>{
                'id': 'product-a',
                'store_id': 'store-a',
                'name': 'Updated name',
              },
            },
          ],
        },
      );
      await store.applyPullPage(
        storeId: 'store-a',
        tableName: 'products',
        page: <String, dynamic>{
          'delivery_id': 'delivery-2',
          'events': <Map<String, dynamic>>[
            <String, dynamic>{
              'table_name': 'products',
              'record_uuid': 'product-a',
              'event_type': 'UPDATE',
              'sync_cursor': 4,
              'record_json': <String, dynamic>{
                'id': 'product-a',
                'store_id': 'store-a',
                'name': 'Stale name',
              },
            },
          ],
        },
      );

      final records = await store.records(
        storeId: 'store-a',
        tableName: 'products',
      );
      expect(records.single['name'], 'Updated name');
    },
  );

  test(
    'tombstones prevent replayed updates from resurrecting deleted data',
    () async {
      await store.applyPullPage(
        storeId: 'store-a',
        tableName: 'tombstones',
        page: <String, dynamic>{
          'delivery_id': 'delivery-delete',
          'events': <Map<String, dynamic>>[
            <String, dynamic>{
              'table_name': 'products',
              'record_uuid': 'product-a',
              'event_type': 'DELETE',
              'operation': 'DELETE',
              'tombstone_id': 'tombstone-a',
              'sync_cursor': 5,
              'record_json': <String, dynamic>{
                'event_type': 'DELETE',
                'store_id': 'store-a',
                'table_name': 'products',
                'record_uuid': 'product-a',
                'tombstone_id': 'tombstone-a',
                'deleted_at': '2026-01-01T00:00:00Z',
              },
            },
          ],
        },
      );
      await store.applyPullPage(
        storeId: 'store-a',
        tableName: 'products',
        page: <String, dynamic>{
          'delivery_id': 'delivery-replay',
          'events': <Map<String, dynamic>>[
            <String, dynamic>{
              'table_name': 'products',
              'record_uuid': 'product-a',
              'event_type': 'INSERT',
              'sync_cursor': 6,
              'record_json': <String, dynamic>{
                'id': 'product-a',
                'store_id': 'store-a',
                'name': 'Resurrected',
              },
            },
          ],
        },
      );

      expect(
        await store.records(storeId: 'store-a', tableName: 'products'),
        isEmpty,
      );
    },
  );

  test('offline sale outbox entry survives reopening SQLite', () async {
    const invoiceId = 'invoice-reopen-a';
    await store.enqueueOperation(
      operationId: 'operation-reopen-a',
      storeId: 'store-a',
      userId: 'seller-a',
      operationType: SyncOperationType.saleInvoice,
      entityId: invoiceId,
      payload: <String, Object?>{
        'id': invoiceId,
        'location_id': 'location-a',
        'items': <Object>[
          <String, Object?>{'product_id': 'product-a', 'quantity': '2'},
        ],
      },
    );

    await database.close();
    database = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: p.join(temporaryDirectory.path, 'offline.db'),
    );
    await database.open();
    store = OfflineStore(database);

    final pending = await store.pendingOperations('store-a');
    expect(pending, hasLength(1));
    expect(pending.single.operationId, 'operation-reopen-a');
    expect(pending.single.userId, 'seller-a');
    expect(pending.single.operationType, SyncOperationType.saleInvoice);
    expect(pending.single.entityId, invoiceId);
    expect(pending.single.payload['location_id'], 'location-a');
    expect(pending.single.payload['items'], hasLength(1));
  });

  test(
    'offline purchase operation survives reopening without device secrets',
    () async {
      await store.enqueueOperation(
        operationId: 'purchase-operation',
        storeId: 'store-a',
        userId: 'owner-a',
        operationType: SyncOperationType.purchaseCreate,
        entityId: 'purchase-a',
        payload: <String, Object?>{'id': 'purchase-a', 'items': <Object>[]},
      );

      await database.close();
      database = AtackDatabase(
        dbFactory: databaseFactoryFfi,
        databasePath: p.join(temporaryDirectory.path, 'offline.db'),
      );
      await database.open();
      store = OfflineStore(database);

      final pending = await store.pendingOperations('store-a');
      expect(pending.single.operationType, SyncOperationType.purchaseCreate);
      expect(pending.single.payload, isNot(contains('device_token')));
    },
  );

  test('rejects device secrets in persisted Outbox payloads', () async {
    await expectLater(
      store.enqueueOperation(
        operationId: 'secret-operation',
        storeId: 'store-a',
        userId: 'owner-a',
        operationType: SyncOperationType.stockTransferCreate,
        entityId: 'transfer-a',
        payload: <String, Object?>{
          'id': 'transfer-a',
          'device_token': 'must-not-be-persisted',
        },
      ),
      throwsArgumentError,
    );

    expect(await store.pendingOperations('store-a'), isEmpty);
  });

  test(
    'commits a business operation and its local records atomically',
    () async {
      await store.enqueueOperation(
        operationId: 'purchase-with-local-records',
        storeId: 'store-a',
        userId: 'owner-a',
        operationType: SyncOperationType.purchaseCreate,
        entityId: 'purchase-local',
        payload: <String, Object?>{'id': 'purchase-local'},
        localRecords: <String, List<Map<String, Object?>>>{
          'purchases': [
            <String, Object?>{
              'id': 'purchase-local',
              'store_id': 'store-a',
              'status': 'PENDING_SYNC',
            },
          ],
        },
      );

      expect(await store.pendingOperations('store-a'), hasLength(1));
      expect(
        (await store.records(
          storeId: 'store-a',
          tableName: 'purchases',
        )).single['status'],
        'PENDING_SYNC',
      );
    },
  );

  test(
    'rolls back both Outbox and local records when enqueue validation fails',
    () async {
      await expectLater(
        store.enqueueOperation(
          operationId: 'invalid-purchase',
          storeId: 'store-a',
          userId: 'owner-a',
          operationType: SyncOperationType.purchaseCreate,
          entityId: 'purchase-invalid',
          payload: <String, Object?>{'id': 'purchase-invalid'},
          localRecords: <String, List<Map<String, Object?>>>{
            'purchases': [
              <String, Object?>{'store_id': 'store-a'},
            ],
          },
        ),
        throwsFormatException,
      );

      expect(await store.pendingOperations('store-a'), isEmpty);
      expect(
        await store.records(storeId: 'store-a', tableName: 'purchases'),
        isEmpty,
      );
    },
  );

  test(
    'conflicted business operations remain durable and are not retried',
    () async {
      await store.enqueueOperation(
        operationId: 'operation-a',
        storeId: 'store-a',
        userId: 'seller-a',
        operationType: SyncOperationType.saleInvoice,
        entityId: 'invoice-a',
        payload: <String, Object?>{'id': 'invoice-a', 'items': <Object>[]},
      );

      await store.markOperationConflict(
        operationId: 'operation-a',
        errorCode: 'BUSINESS_REJECTED',
      );

      expect(await store.pendingOperations('store-a'), isEmpty);
      expect(await store.countOperations('store-a', 'CONFLICT'), 1);
      final databaseConnection = await database.open();
      final conflicts = await databaseConnection.query('sync_conflicts');
      final outbox = await databaseConnection.query('sync_outbox');
      expect(conflicts.single['error_code'], 'BUSINESS_REJECTED');
      expect(outbox.single['payload_json'], contains('invoice-a'));
    },
  );

  test(
    'applies a pull page atomically when a later event is invalid',
    () async {
      await expectLater(
        store.applyPullPage(
          storeId: 'store-a',
          tableName: 'products',
          page: <String, dynamic>{
            'delivery_id': 'delivery-invalid',
            'events': <Object>[
              <String, dynamic>{
                'table_name': 'products',
                'record_uuid': 'product-a',
                'event_type': 'INSERT',
                'sync_cursor': 1,
                'record_json': <String, dynamic>{
                  'id': 'product-a',
                  'store_id': 'store-a',
                },
              },
              'not-an-event',
            ],
          },
        ),
        throwsA(isA<FormatException>()),
      );

      expect(
        await store.records(storeId: 'store-a', tableName: 'products'),
        isEmpty,
      );
    },
  );

  test('queues an owner edit and upserts the existing local record atomically', () async {
    await store.applySnapshotRecords(
      storeId: 'store-a',
      tableName: 'customers',
      records: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'customer-a',
          'store_id': 'store-a',
          'code': 'C-001',
          'name': 'Old name',
        },
      ],
    );

    await store.applyPullPage(
      storeId: 'store-a',
      tableName: 'customers',
      page: <String, dynamic>{
        'delivery_id': 'customer-before-edit',
        'events': <Map<String, dynamic>>[
          <String, dynamic>{
            'table_name': 'customers',
            'record_uuid': 'customer-a',
            'event_type': 'UPDATE',
            'sync_cursor': 5,
            'record_json': <String, dynamic>{
              'id': 'customer-a',
              'store_id': 'store-a',
              'code': 'C-001',
              'name': 'Synced name',
            },
          },
        ],
      },
    );

    await store.enqueueOperation(
      operationId: 'operation-customer-edit',
      storeId: 'store-a',
      userId: 'owner-a',
      operationType: SyncOperationType.customerUpdate,
      entityId: 'customer-a',
      payload: <String, Object?>{
        'id': 'customer-a',
        'store_id': 'store-a',
        'name': 'New name',
      },
      localRecords: <String, List<Map<String, Object?>>>{
        'customers': [
          <String, Object?>{
            'id': 'customer-a',
            'store_id': 'store-a',
            'code': 'C-001',
            'name': 'New name',
          },
        ],
      },
    );

    await store.applyPullPage(
      storeId: 'store-a',
      tableName: 'customers',
      page: <String, dynamic>{
        'delivery_id': 'stale-customer-after-edit',
        'events': <Map<String, dynamic>>[
          <String, dynamic>{
            'table_name': 'customers',
            'record_uuid': 'customer-a',
            'event_type': 'UPDATE',
            'sync_cursor': 4,
            'record_json': <String, dynamic>{
              'id': 'customer-a',
              'store_id': 'store-a',
              'code': 'C-001',
              'name': 'Stale name',
            },
          },
        ],
      },
    );

    final customers = await store.records(
      storeId: 'store-a',
      tableName: 'customers',
    );
    expect(customers, hasLength(1));
    expect(customers.single['name'], 'New name');
    expect(await store.pendingOperations('store-a'), hasLength(1));
  });

  test('counts an operation attempt once when it becomes a conflict', () async {
    await store.enqueueOperation(
      operationId: 'operation-b',
      storeId: 'store-a',
      userId: 'seller-a',
      operationType: SyncOperationType.saleInvoice,
      entityId: 'invoice-b',
      payload: <String, Object?>{'id': 'invoice-b', 'items': <Object>[]},
    );

    await store.recordOperationAttempt('operation-b');
    await store.markOperationConflict(
      operationId: 'operation-b',
      errorCode: 'BUSINESS_REJECTED',
    );

    final connection = await database.open();
    final outbox = await connection.query(
      'sync_outbox',
      where: 'operation_id = ?',
      whereArgs: <Object?>['operation-b'],
    );
    expect(outbox.single['attempt_count'], 1);
  });
}
