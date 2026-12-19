import 'dart:convert';

import 'package:atack_plus/src/sync_operation_type.dart';
import 'package:sqflite_ffi/sqflite_ffi.dart';

/// Writes one Outbox row and, in the same executor, the local records that
/// belong to the same business operation.
///
/// The caller must supply an active transaction when the Outbox row and the
/// business rows must commit or roll back together.
Future<void> insertOutboxOperation(
  DatabaseExecutor executor, {
  required String operationId,
  required String storeId,
  required String userId,
  required SyncOperationType operationType,
  required String entityId,
  required Map<String, Object?> payload,
  Map<String, List<Map<String, Object?>>> localRecords =
      const <String, List<Map<String, Object?>>>{},
  DateTime? createdAt,
}) async {
  if (payload.containsKey('device_token') ||
      payload.containsKey('p_device_token')) {
    throw ArgumentError.value(
      payload,
      'payload',
      'Device credentials must not be persisted in the Outbox',
    );
  }
  final now = (createdAt ?? DateTime.now()).toUtc().toIso8601String();
  await executor.insert('sync_outbox', <String, Object?>{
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
        throw const FormatException('Local business record is missing its ID');
      }
      if (recordStoreId != null && recordStoreId != storeId) {
        throw const FormatException(
          'Local business record belongs to another store',
        );
      }
      final tombstones = await executor.query(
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
      await upsertSyncRecord(
        executor,
        storeId: storeId,
        tableName: entry.key,
        recordId: recordId,
        record: record,
        updatedAt: now,
        overwriteSynced: true,
      );
    }
  }
}

/// Writes or refreshes the JSON cache row for one business record.
Future<void> upsertSyncRecord(
  DatabaseExecutor executor, {
  required String storeId,
  required String tableName,
  required String recordId,
  required Map<String, Object?> record,
  required String updatedAt,
  bool overwriteSynced = false,
}) async {
  final guard = overwriteSynced ? '' : 'WHERE sync_records.sync_cursor = 0';
  await executor.rawInsert(
    '''
    INSERT INTO sync_records(
      store_id, table_name, record_uuid, record_json, sync_cursor, updated_at
    ) VALUES (?, ?, ?, ?, 0, ?)
    ON CONFLICT(store_id, table_name, record_uuid) DO UPDATE SET
      record_json = excluded.record_json,
      updated_at = excluded.updated_at
    $guard
    ''',
    <Object?>[storeId, tableName, recordId, jsonEncode(record), updatedAt],
  );
}
