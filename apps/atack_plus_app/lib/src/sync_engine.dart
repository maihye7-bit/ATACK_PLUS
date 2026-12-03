import 'dart:convert';

import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:atack_plus/src/sync_device_credential_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SyncRunResult {
  const SyncRunResult({
    required this.syncedOperations,
    required this.conflictedOperations,
    required this.pendingOperations,
    required this.pulledEvents,
  });

  final int syncedOperations;
  final int conflictedOperations;
  final int pendingOperations;
  final int pulledEvents;
}

class _SnapshotTable {
  const _SnapshotTable(this.name, this.columns, {this.hasStoreId = true});

  final String name;
  final String columns;
  final bool hasStoreId;
}

abstract interface class SyncRpcGateway {
  bool get isAuthenticated;

  Future<Object?> rpc(String function, Map<String, Object?> parameters);
}

class _SupabaseSyncRpcGateway implements SyncRpcGateway {
  _SupabaseSyncRpcGateway(this._client);

  final SupabaseClient _client;

  @override
  bool get isAuthenticated => _client.auth.currentUser != null;

  @override
  Future<Object?> rpc(String function, Map<String, Object?> parameters) =>
      _client.rpc(function, params: parameters);
}

class SyncEngine {
  SyncEngine({
    required SupabaseClient client,
    required AtackDatabase database,
    required this.credential,
    SyncRpcGateway? rpcGateway,
  }) : _client = client,
       _rpcGateway = rpcGateway ?? _SupabaseSyncRpcGateway(client),
       _store = OfflineStore(database);

  static const _pageSize = 500;
  static const _snapshotTables = <_SnapshotTable>[
    _SnapshotTable(
      'products',
      'id,store_id,name,sku,barcode,category_id,brand_id,primary_unit_id,'
          'default_sale_price,is_active,deleted_at',
    ),
    _SnapshotTable(
      'product_units',
      'id,product_id,unit_id,conversion_factor,sale_price,is_primary,is_default',
      hasStoreId: false,
    ),
    _SnapshotTable(
      'customers',
      'id,store_id,code,name,phone,credit_limit,current_debt,credit_balance,'
          'is_active',
    ),
    _SnapshotTable('locations', 'id,store_id,code,name,is_default,is_active'),
    _SnapshotTable(
      'stock',
      'id,product_id,location_id,quantity,reserved_quantity',
      hasStoreId: false,
    ),
    _SnapshotTable(
      'invoices',
      'id,store_id,invoice_number,type,customer_id,invoice_date,due_date,'
          'total_amount,paid_amount,remaining_amount,status,created_by',
    ),
    _SnapshotTable(
      'invoice_items',
      'id,invoice_id,product_id,quantity,quantity_unit_id,unit_price,'
          'discount_amount,line_total,batch_number,expiry_date',
      hasStoreId: false,
    ),
    _SnapshotTable(
      'sales_returns',
      'id,store_id,return_number,original_invoice_id,reason,refund_method,'
          'total_amount,created_by',
    ),
    _SnapshotTable(
      'return_items',
      'id,return_id,product_id,quantity,unit_price,line_total,invoice_item_id,'
          'quantity_unit_id,return_condition',
      hasStoreId: false,
    ),
    _SnapshotTable(
      'customer_ledgers',
      'id,store_id,customer_id,type,amount,description,reference_id,created_by,'
          'created_at',
    ),
  ];

  static const _pullTables = <String>[
    'products',
    'product_units',
    'customers',
    'locations',
    'stock',
    'invoices',
    'invoice_items',
    'sales_returns',
    'return_items',
    'customer_ledgers',
    'tombstones',
  ];

  final SupabaseClient _client;
  final OfflineStore _store;
  final SyncDeviceCredential credential;
  final SyncRpcGateway _rpcGateway;

  Future<SyncRunResult> synchronize() async {
    if (!_rpcGateway.isAuthenticated) {
      throw const AccountAuthFailure('سجّل الدخول قبل بدء المزامنة.');
    }

    if (!await _store.hasCompletedSnapshot(credential.storeId)) {
      await _createInitialSnapshot();
    }

    var synced = 0;
    for (final operation in await _store.pendingOperations(
      credential.storeId,
    )) {
      if (operation.userId != credential.userId) continue;
      await _store.recordOperationAttempt(operation.operationId);
      try {
        final response = await _rpcGateway.rpc(
          operation.operationType == 'SALE_INVOICE'
              ? 'process_sale_invoice'
              : 'process_sale_return',
          {
            'p_store_id': operation.storeId,
            'p_operation_id': operation.operationId,
            'p_payload': operation.payload,
            'p_device_id': credential.deviceId,
            'p_device_token': credential.deviceToken,
          },
        );
        if (response is! Map<String, dynamic> || response['success'] != true) {
          throw const FormatException(
            'Business RPC returned an invalid success response',
          );
        }
        await _store.markOperationSynced(
          operationId: operation.operationId,
          serverResult: response.cast<String, Object?>(),
        );
        synced++;
      } on PostgrestException catch (error) {
        final code = error.code;
        if (code != null && !_isRetryablePostgrestCode(code)) {
          await _store.markOperationConflict(
            operationId: operation.operationId,
            errorCode: code,
          );
          continue;
        }
        rethrow;
      }
    }

    var pulled = 0;
    for (final tableName in _pullTables) {
      pulled += await _pullTable(tableName);
    }

    return SyncRunResult(
      syncedOperations: synced,
      conflictedOperations: await _store.countOperations(
        credential.storeId,
        'CONFLICT',
      ),
      pendingOperations: await _store.countOperations(
        credential.storeId,
        'PENDING',
      ),
      pulledEvents: pulled,
    );
  }

  Future<void> _createInitialSnapshot() async {
    for (final table in _snapshotTables) {
      var offset = 0;
      while (true) {
        final List<dynamic> rows;
        if (table.hasStoreId) {
          rows = await _client
              .from(table.name)
              .select(table.columns)
              .eq('store_id', credential.storeId)
              .order('id')
              .range(offset, offset + _pageSize - 1);
        } else {
          rows = await _client
              .from(table.name)
              .select(table.columns)
              .order('id')
              .range(offset, offset + _pageSize - 1);
        }
        final records = rows.whereType<Map<String, dynamic>>().toList(
          growable: false,
        );
        await _store.applySnapshotRecords(
          storeId: credential.storeId,
          tableName: table.name,
          records: records,
        );
        if (rows.length < _pageSize) break;
        offset += rows.length;
      }
    }
    await _store.markSnapshotComplete(credential.storeId);
  }

  Future<int> _pullTable(String tableName) async {
    var eventCount = 0;
    while (true) {
      final response = await _rpcGateway.rpc('get_unsynced_records_page', {
        'p_store_id': credential.storeId,
        'p_device_id': credential.deviceId,
        'p_table_name': tableName,
        'p_device_token': credential.deviceToken,
      });
      if (response is! Map<String, dynamic>) {
        throw const FormatException('Sync pull response is invalid');
      }
      final events = response['events'];
      if (events is! List) {
        throw const FormatException('Sync pull response has no event list');
      }
      final deliveryId = await _store.applyPullPage(
        storeId: credential.storeId,
        tableName: tableName,
        page: response,
      );
      if (deliveryId != null) {
        final acknowledged = await _rpcGateway.rpc('acknowledge_sync_cursor', {
          'p_store_id': credential.storeId,
          'p_device_id': credential.deviceId,
          'p_table_name': tableName,
          'p_delivery_id': deliveryId,
          'p_device_token': credential.deviceToken,
        });
        if (acknowledged != true) {
          throw StateError('Server did not acknowledge a committed sync page');
        }
      }
      eventCount += events.length;
      final hasMore = response['has_more'];
      if (hasMore is! bool) {
        throw const FormatException(
          'Sync pull response has invalid pagination',
        );
      }
      if (!hasMore) return eventCount;
      if (events.isEmpty || deliveryId == null) {
        throw const FormatException('Sync pagination made no progress');
      }
    }
  }
}

bool _isRetryablePostgrestCode(String? code) {
  if (code == null ||
      code.length != 5 ||
      RegExp(r'^[0-9]{3}$').hasMatch(code)) {
    return true;
  }
  const retryableSqlStateClasses = {'08', '40', '53', '55', '57', '58', 'XX'};
  return retryableSqlStateClasses.contains(code.substring(0, 2));
}

Map<String, Object?> decodeRecordJson(String encoded) {
  final decoded = jsonDecode(encoded);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Stored business record is invalid');
  }
  return decoded.cast<String, Object?>();
}
