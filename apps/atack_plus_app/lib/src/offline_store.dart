import 'dart:convert';

import 'package:atack_plus/src/atack_database.dart';
import 'package:sqflite_ffi/sqflite_ffi.dart';

import 'sync_operation_type.dart';

class PendingOperation {
  const PendingOperation({
    required this.operationId,
    required this.storeId,
    required this.userId,
    required this.operationType,
    required this.entityId,
    required this.payload,
    required this.attemptCount,
    required this.status,
    required this.lastErrorCode,
  });

  final String operationId;
  final String storeId;
  final String userId;
  final SyncOperationType operationType;
  final String entityId;
  final Map<String, Object?> payload;
  final int attemptCount;
  final String status;
  final String? lastErrorCode;
}

class OwnerModuleSnapshot {
  const OwnerModuleSnapshot({required this.records, required this.operations});

  final Map<String, List<Map<String, dynamic>>> records;
  final List<PendingOperation> operations;
}

class OfflineStore {
  OfflineStore(this._database);

  final AtackDatabase _database;

  Future<bool> hasCompletedSnapshot(String storeId) async {
    final database = await _database.open();
    final rows = await database.query(
      'sync_metadata',
      columns: <String>['value'],
      where: 'key = ?',
      whereArgs: <Object?>['snapshot_complete_$storeId'],
      limit: 1,
    );
    return rows.isNotEmpty && rows.single['value'] == 'true';
  }

  Future<void> markSnapshotComplete(String storeId) async {
    await _database.transaction((transaction) async {
      await transaction.insert('sync_metadata', <String, Object?>{
        'key': 'snapshot_complete_$storeId',
        'value': 'true',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<void> applySnapshotRecords({
    required String storeId,
    required String tableName,
    required List<Map<String, dynamic>> records,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await _database.transaction((transaction) async {
      for (final record in records) {
        final recordId = record['id'];
        if (recordId is! String || recordId.isEmpty) {
          throw const FormatException('Snapshot record is missing its ID');
        }
        final rowStoreId = record['store_id'];
        if (rowStoreId is String && rowStoreId != storeId) {
          throw const FormatException(
            'Snapshot record belongs to another store',
          );
        }
        final tombstones = await transaction.query(
          'sync_tombstones',
          columns: <String>['record_uuid'],
          where: 'store_id = ? AND table_name = ? AND record_uuid = ?',
          whereArgs: <Object?>[storeId, tableName, recordId],
          limit: 1,
        );
        if (tombstones.isNotEmpty) continue;

        await transaction.rawInsert(
          '''
          INSERT INTO sync_records(
            store_id, table_name, record_uuid, record_json, sync_cursor, updated_at
          ) VALUES (?, ?, ?, ?, 0, ?)
          ON CONFLICT(store_id, table_name, record_uuid) DO UPDATE SET
            record_json = excluded.record_json,
            updated_at = excluded.updated_at
          WHERE sync_records.sync_cursor = 0
          ''',
          <Object?>[storeId, tableName, recordId, jsonEncode(record), now],
        );
      }
    });
  }

  Future<String?> applyPullPage({
    required String storeId,
    required String tableName,
    required Map<String, dynamic> page,
  }) async {
    final events = page['events'];
    if (events is! List) {
      throw const FormatException('Sync page has no event list');
    }
    final deliveryId = page['delivery_id'];
    if (events.isEmpty) {
      if (deliveryId != null) {
        throw const FormatException('Empty sync page has a delivery ID');
      }
      return null;
    }
    if (deliveryId is! String || deliveryId.isEmpty) {
      throw const FormatException('Sync page is missing its delivery ID');
    }
    final now = DateTime.now().toUtc().toIso8601String();
    await _database.transaction((transaction) async {
      for (final eventValue in events) {
        if (eventValue is! Map<String, dynamic>) {
          throw const FormatException('Sync event is not an object');
        }
        final eventTable = eventValue['table_name'];
        final recordId = eventValue['record_uuid'];
        final eventType = eventValue['event_type'] ?? eventValue['operation'];
        final cursorValue = eventValue['sync_cursor'];
        final record = eventValue['record_json'];
        final tombstoneId = eventValue['tombstone_id'];
        if (eventTable is! String ||
            eventTable.isEmpty ||
            recordId is! String ||
            recordId.isEmpty ||
            eventType is! String ||
            cursorValue is! int ||
            cursorValue < 0) {
          throw const FormatException('Sync event identity is invalid');
        }
        if (eventTable != tableName && tableName != 'tombstones') {
          throw const FormatException(
            'Sync event table does not match its page',
          );
        }

        if (eventType == 'DELETE') {
          if (record is! Map<String, dynamic> ||
              (record['store_id'] is String && record['store_id'] != storeId)) {
            throw const FormatException('Delete event identity is invalid');
          }
          final effectiveTombstoneId = tombstoneId is String
              ? tombstoneId
              : record['tombstone_id'];
          if (effectiveTombstoneId is! String || effectiveTombstoneId.isEmpty) {
            throw const FormatException(
              'Delete event has no tombstone identity',
            );
          }
          await transaction.rawInsert(
            '''
            INSERT INTO sync_tombstones(
              store_id, table_name, record_uuid, tombstone_id, sync_cursor, deleted_at
            ) VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(store_id, table_name, record_uuid) DO UPDATE SET
              tombstone_id = excluded.tombstone_id,
              sync_cursor = excluded.sync_cursor,
              deleted_at = excluded.deleted_at
            WHERE sync_tombstones.sync_cursor < excluded.sync_cursor
            ''',
            <Object?>[
              storeId,
              eventTable,
              recordId,
              effectiveTombstoneId,
              cursorValue,
              record['deleted_at']?.toString(),
            ],
          );
          await transaction.delete(
            'sync_records',
            where: 'store_id = ? AND table_name = ? AND record_uuid = ? AND sync_cursor <= ?',
            whereArgs: <Object?>[storeId, eventTable, recordId, cursorValue],
          );
          continue;
        }

        if (eventType != 'INSERT' && eventType != 'UPDATE') {
          throw const FormatException('Sync event operation is unsupported');
        }
        if (record is! Map<String, dynamic>) {
          throw const FormatException('Sync record body is invalid');
        }
        final recordStoreId = record['store_id'];
        if (recordStoreId is String && recordStoreId != storeId) {
          throw const FormatException('Sync record belongs to another store');
        }
        final existingTombstones = await transaction.query(
          'sync_tombstones',
          columns: <String>['record_uuid'],
          where: 'store_id = ? AND table_name = ? AND record_uuid = ?',
          whereArgs: <Object?>[storeId, eventTable, recordId],
          limit: 1,
        );
        if (existingTombstones.isNotEmpty) continue;

        await transaction.rawInsert(
          '''
          INSERT INTO sync_records(
            store_id, table_name, record_uuid, record_json, sync_cursor, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?)
          ON CONFLICT(store_id, table_name, record_uuid) DO UPDATE SET
            record_json = excluded.record_json,
            sync_cursor = excluded.sync_cursor,
            updated_at = excluded.updated_at
          WHERE sync_records.sync_cursor < excluded.sync_cursor
          ''',
          <Object?>[
            storeId,
            eventTable,
            recordId,
            jsonEncode(record),
            cursorValue,
            now,
          ],
        );
      }
    });
    return deliveryId;
  }

  Future<void> enqueueOperation({
    required String operationId,
    required String storeId,
    required String userId,
    required SyncOperationType operationType,
    required String entityId,
    required Map<String, Object?> payload,
    Map<String, List<Map<String, Object?>>> localRecords =
        const <String, List<Map<String, Object?>>>{},
  }) async {
    if (payload.containsKey('device_token') ||
        payload.containsKey('p_device_token')) {
      throw ArgumentError.value(
        payload,
        'payload',
        'Device credentials must not be persisted in the Outbox',
      );
    }
    final now = DateTime.now().toUtc().toIso8601String();
    await _database.transaction((transaction) async {
      await transaction.insert('sync_outbox', <String, Object?>{
        'operation_id': operationId,
        'store_id': storeId,
        'user_id': userId,
        'operation_type': operationType.storageValue,
        'entity_id': entityId,
        'payload_json': jsonEncode(payload),
        'status': 'PENDING',
        'attempt_count': 0,
        'created_at': now,
        'updated_at': now,
      });
      for (final entry in localRecords.entries) {
        if (entry.key.isEmpty) {
          throw ArgumentError.value(
            localRecords,
            'localRecords',
            'Table names must not be empty',
          );
        }
        for (final record in entry.value) {
          final recordId = record['id'];
          final recordStoreId = record['store_id'];
          if (recordId is! String || recordId.isEmpty) {
            throw const FormatException(
              'Local business record is missing its ID',
            );
          }
          if (recordStoreId != null && recordStoreId != storeId) {
            throw const FormatException(
              'Local business record belongs to another store',
            );
          }
          final tombstones = await transaction.query(
            'sync_tombstones',
            columns: <String>['record_uuid'],
            where: 'store_id = ? AND table_name = ? AND record_uuid = ?',
            whereArgs: <Object?>[storeId, entry.key, recordId],
            limit: 1,
          );
          if (tombstones.isNotEmpty) {
            throw StateError(
              'Cannot enqueue a local record for a tombstoned entity',
            );
          }
          await transaction.rawInsert(
            '''
            INSERT INTO sync_records(
              store_id, table_name, record_uuid, record_json, sync_cursor, updated_at
            ) VALUES (?, ?, ?, ?, 0, ?)
            ON CONFLICT(store_id, table_name, record_uuid) DO UPDATE SET
              record_json = excluded.record_json,
              updated_at = excluded.updated_at
            ''',
            <Object?>[
              storeId,
              entry.key,
              recordId,
              jsonEncode(record),
              now,
            ],
          );
        }
      }
    });
  }

  Future<List<PendingOperation>> pendingOperations(String storeId) async {
    final database = await _database.open();
    final rows = await database.query(
      'sync_outbox',
      where: 'store_id = ? AND status = ?',
      whereArgs: <Object?>[storeId, 'PENDING'],
      orderBy: 'created_at, operation_id',
    );
    return _decodeOperations(rows);
  }

  Future<List<PendingOperation>> operationsRequiringAttention(
    String storeId,
  ) async {
    final database = await _database.open();
    final rows = await database.query(
      'sync_outbox',
      where: 'store_id = ? AND status IN (?, ?, ?)',
      whereArgs: <Object?>[storeId, 'PENDING', 'CONFLICT', 'FAILED'],
      orderBy: 'created_at, operation_id',
    );
    return _decodeOperations(rows);
  }

  Future<OwnerModuleSnapshot> ownerModuleSnapshot({
    required String storeId,
    required List<String> tableNames,
  }) async {
    if (tableNames.isEmpty || tableNames.toSet().length != tableNames.length) {
      throw ArgumentError.value(
        tableNames,
        'tableNames',
        'Must contain unique table names',
      );
    }

    final placeholders = List.filled(tableNames.length, '?').join(', ');
    final database = await _database.open();
    final rows = await database.rawQuery(
      '''
      SELECT 'record' AS row_kind, table_name, record_json,
             NULL AS operation_id, NULL AS store_id, NULL AS user_id,
             NULL AS operation_type,
             NULL AS entity_id, NULL AS payload_json, NULL AS attempt_count,
             NULL AS status, NULL AS last_error_code, record_uuid AS sort_key
        FROM sync_records
       WHERE store_id = ? AND table_name IN ($placeholders)
      UNION ALL
      SELECT 'operation', NULL, NULL, operation_id, store_id, user_id,
             operation_type, entity_id, payload_json, attempt_count, status,
             last_error_code, created_at || operation_id
        FROM sync_outbox
       WHERE store_id = ? AND status IN (?, ?, ?)
       ORDER BY row_kind, sort_key
      ''',
      <Object?>[
        storeId,
        ...tableNames,
        storeId,
        'PENDING',
        'CONFLICT',
        'FAILED',
      ],
    );
    final records = <String, List<Map<String, dynamic>>>{
      for (final tableName in tableNames) tableName: <Map<String, dynamic>>[],
    };
    final operationRows = <Map<String, Object?>>[];
    for (final row in rows) {
      if (row['row_kind'] == 'operation') {
        operationRows.add(row);
        continue;
      }
      final tableName = row['table_name']! as String;
      final decoded = jsonDecode(row['record_json']! as String);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Stored sync record is invalid');
      }
      records[tableName]!.add(decoded);
    }
    return OwnerModuleSnapshot(
      records: records,
      operations: _decodeOperations(operationRows),
    );
  }

  List<PendingOperation> _decodeOperations(List<Map<String, Object?>> rows) {
    return rows.map((row) {
      final payload = jsonDecode(row['payload_json']! as String);
      if (payload is! Map<String, dynamic>) {
        throw const FormatException('Stored outbox payload is invalid');
      }
      return PendingOperation(
        operationId: row['operation_id']! as String,
        storeId: row['store_id']! as String,
        userId: row['user_id']! as String,
        operationType: SyncOperationType.fromStorage(
          row['operation_type']! as String,
        ),
        entityId: row['entity_id']! as String,
        payload: payload.cast<String, Object?>(),
        attemptCount: row['attempt_count']! as int,
        status: row['status']! as String,
        lastErrorCode: row['last_error_code'] as String?,
      );
    }).toList();
  }

  Future<void> markOperationSynced({
    required String operationId,
    required Map<String, Object?> serverResult,
  }) async {
    await _database.transaction((transaction) async {
      await transaction.rawUpdate(
        '''
        UPDATE sync_outbox
           SET status = 'SYNCED',
               server_result_json = ?,
               last_error_code = NULL,
               updated_at = ?
         WHERE operation_id = ? AND status = 'PENDING'
        ''',
        <Object?>[
          jsonEncode(serverResult),
          DateTime.now().toUtc().toIso8601String(),
          operationId,
        ],
      );
      await transaction.delete(
        'sync_conflicts',
        where: 'operation_id = ?',
        whereArgs: <Object?>[operationId],
      );
    });
  }

  Future<void> markOperationConflict({
    required String operationId,
    required String errorCode,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await _database.transaction((transaction) async {
      await transaction.rawUpdate(
        '''
        UPDATE sync_outbox
           SET status = 'CONFLICT',
               last_error_code = ?,
               updated_at = ?
         WHERE operation_id = ? AND status = 'PENDING'
        ''',
        <Object?>[errorCode, now, operationId],
      );
      await transaction.insert('sync_conflicts', <String, Object?>{
        'operation_id': operationId,
        'error_code': errorCode,
        'created_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<void> markOperationFailed({
    required String operationId,
    required String errorCode,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await _database.transaction((transaction) async {
      await transaction.rawUpdate(
        '''
        UPDATE sync_outbox
           SET status = 'FAILED',
               last_error_code = ?,
               updated_at = ?
         WHERE operation_id = ? AND status = 'PENDING'
        ''',
        <Object?>[errorCode, now, operationId],
      );
      await transaction.delete(
        'sync_conflicts',
        where: 'operation_id = ?',
        whereArgs: <Object?>[operationId],
      );
    });
  }

  Future<void> recordOperationAttempt(String operationId) async {
    final database = await _database.open();
    await database.rawUpdate(
      '''
      UPDATE sync_outbox
         SET attempt_count = attempt_count + 1, updated_at = ?
       WHERE operation_id = ? AND status = 'PENDING'
      ''',
      <Object?>[DateTime.now().toUtc().toIso8601String(), operationId],
    );
  }

  Future<List<Map<String, dynamic>>> records({
    required String storeId,
    required String tableName,
  }) async {
    final database = await _database.open();
    final rows = await database.query(
      'sync_records',
      columns: <String>['record_json'],
      where: 'store_id = ? AND table_name = ?',
      whereArgs: <Object?>[storeId, tableName],
      orderBy: 'record_uuid',
    );
    return rows.map((row) {
      final decoded = jsonDecode(row['record_json']! as String);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Stored sync record is invalid');
      }
      return decoded;
    }).toList();
  }

  Future<int> countOperations(String storeId, String status) async {
    final database = await _database.open();
    final result = await database.rawQuery(
      'SELECT COUNT(*) AS count FROM sync_outbox WHERE store_id = ? AND status = ?',
      <Object?>[storeId, status],
    );
    return result.single['count']! as int;
  }
}
