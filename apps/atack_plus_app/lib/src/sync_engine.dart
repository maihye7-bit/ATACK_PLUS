import 'dart:convert';

import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:atack_plus/src/sync_device_credential_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SyncStageDiagnostic {
  const SyncStageDiagnostic({
    required this.stage,
    required this.status,
    required this.processedItems,
    required this.detail,
  });

  final String stage;
  final String status;
  final int processedItems;
  final String detail;
}

class SyncRunResult {
  const SyncRunResult({
    required this.syncedOperations,
    required this.conflictedOperations,
    required this.pendingOperations,
    required this.pulledEvents,
    this.failedOperations = 0,
    this.stageDiagnostics = const <SyncStageDiagnostic>[],
  });

  final int syncedOperations;
  final int conflictedOperations;
  final int pendingOperations;
  final int pulledEvents;
  final int failedOperations;
  final List<SyncStageDiagnostic> stageDiagnostics;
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
    this.includeOwnerModuleData = false,
    SyncRpcGateway? rpcGateway,
    Future<void> Function(Duration)? delay,
  }) : _client = client,
       _rpcGateway = rpcGateway ?? _SupabaseSyncRpcGateway(client),
       _store = OfflineStore(database),
       _delay = delay ?? _defaultSyncDelay;

  static const _pageSize = 500;
  static const _snapshotTables = <_SnapshotTable>[
    _SnapshotTable(
      'products',
      'id,store_id,name,barcode,description,category_id,brand_id,primary_unit_id,'
          'default_sale_price,is_active,deleted_at',
    ),
    _SnapshotTable(
      'product_units',
      'id,product_id,unit_id,conversion_factor,sale_price,is_primary,is_default',
      hasStoreId: false,
    ),
    _SnapshotTable(
      'customers',
      'id,store_id,code,name,email,phone,address,city,tax_number,credit_limit,'
          'current_debt,credit_balance,is_active',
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
      'id,customer_id,type,amount,description,reference_id,created_by,'
          'created_at',
      hasStoreId: false,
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

  static const _ownerSnapshotTables = <_SnapshotTable>[
    _SnapshotTable(
      'categories',
      'id,store_id,parent_id,name,code,sort_order,is_active',
    ),
    _SnapshotTable('brands', 'id,store_id,name,scent,size,is_active'),
    _SnapshotTable(
      'suppliers',
      'id,store_id,code,name,email,phone,address,city,tax_number,contact_person,'
          'payment_terms,current_debt,credit_balance,is_active',
    ),
    _SnapshotTable(
      'purchases',
      'id,store_id,purchase_number,supplier_id,purchase_date,total_amount,'
          'paid_amount,remaining_amount,payment_method,notes,created_by,status,deleted_at',
    ),
    _SnapshotTable(
      'purchase_items',
      'id,purchase_id,product_id,quantity,quantity_unit_id,unit_price,'
          'cost_per_unit,line_total,batch_number,expiry_date,received',
      hasStoreId: false,
    ),
    _SnapshotTable(
      'customer_payments',
      'id,customer_id,amount,payment_method,reference_no,notes,created_by,created_at',
      hasStoreId: false,
    ),
    _SnapshotTable(
      'payment_allocations',
      'id,payment_id,invoice_id,allocated_amount,created_at',
      hasStoreId: false,
    ),
    _SnapshotTable(
      'supplier_ledger',
      'id,supplier_id,type,amount,balance,reference_id,description,created_by,created_at',
      hasStoreId: false,
    ),
    _SnapshotTable(
      'supplier_payments',
      'id,supplier_id,amount,payment_method,reference_no,notes,created_by,created_at',
      hasStoreId: false,
    ),
    _SnapshotTable(
      'stock_movements',
      'id,product_id,location_id,type,quantity,unit_id,total_value,reference_id,'
          'reference_type,reason,user_id,created_at',
      hasStoreId: false,
    ),
    _SnapshotTable(
      'expenses',
      'id,store_id,category,description,amount,expense_date,payment_method,'
          'receipt_number,created_by,created_at',
    ),
    _SnapshotTable(
      'revenues',
      'id,store_id,category,description,amount,revenue_date,source,created_by,created_at',
    ),
    _SnapshotTable(
      'purchase_returns',
      'id,store_id,return_number,original_purchase_id,reason,total_amount,'
          'refund_method,created_by,created_at',
    ),
    _SnapshotTable(
      'purchase_return_items',
      'id,return_id,product_id,quantity,quantity_unit_id,unit_price,line_total,'
          'batch_number,expiry_date',
      hasStoreId: false,
    ),
    _SnapshotTable(
      'stock_adjustments',
      'id,store_id,adjustment_number,product_id,adjustment_type,reason,quantity,'
          'unit_id,total_value,created_by,created_at',
    ),
    _SnapshotTable(
      'inventory_batches',
      'id,store_id,product_id,batch_number,quantity,reserved_quantity,'
          'available_quantity,expiry_date,created_at',
    ),
    _SnapshotTable(
      'stock_alerts',
      'id,store_id,product_id,alert_type,current_quantity,threshold,message,'
          'is_acknowledged,created_at',
    ),
    _SnapshotTable(
      'chart_of_accounts',
      'id,store_id,account_code,account_name,account_type,parent_id,is_active,sort_order',
    ),
    _SnapshotTable(
      'journal_entries',
      'id,store_id,entry_number,entry_date,description,source_type,source_id,'
          'total_debit,total_credit,is_posted,posted_by',
    ),
    _SnapshotTable(
      'general_ledger',
      'id,store_id,journal_entry_id,account_id,entry_type,amount,currency,'
          'description,reference_id,reference_table,created_by,created_at',
      hasStoreId: false,
    ),
    _SnapshotTable(
      'purchase_receipts',
      'id,store_id,purchase_id,receipt_number,operation_id,received_by,approved_by,'
          'notes,received_at,created_at',
    ),
    _SnapshotTable(
      'purchase_receipt_items',
      'id,store_id,receipt_id,purchase_item_id,original_product_id,actual_product_id,'
          'ordered_quantity,accepted_quantity,excess_quantity,rejected_quantity,'
          'quantity_unit_id,unit_cost,unit_price,excess_reason,rejection_reason,'
          'packaging_condition,photo_paths,substitute_reason,batch_number,expiry_date,created_at',
    ),
    _SnapshotTable(
      'purchase_closures',
      'id,store_id,purchase_id,operation_id,reason,closed_by,closed_at',
    ),
    _SnapshotTable(
      'purchase_closure_items',
      'id,store_id,closure_id,purchase_item_id,quantity,reason',
    ),
    _SnapshotTable(
      'purchase_amendments',
      'id,store_id,purchase_id,operation_id,reason,old_values_json,new_values_json,'
          'changed_by,changed_at',
    ),
    _SnapshotTable(
      'stock_transfers',
      'id,store_id,transfer_number,source_location_id,destination_location_id,'
          'status,reason,created_by,sent_by,completed_by,device_id,operation_id,'
          'sent_at,completed_at,cancelled_at,created_at,updated_at',
    ),
    _SnapshotTable(
      'stock_transfer_items',
      'id,transfer_id,store_id,product_id,unit_id,quantity,sent_quantity,'
          'received_quantity,cancelled_quantity,total_value,created_by,created_at',
    ),
    _SnapshotTable(
      'stock_transfer_events',
      'id,transfer_id,store_id,action,operation_id,device_id,created_by,details,created_at',
    ),
    _SnapshotTable(
      'stock_count_sessions',
      'id,store_id,location_id,count_number,count_mode,status,reason,snapshot_at,'
          'snapshot_sequence,created_by,submitted_by,approved_by,approved_at,device_id,'
          'operation_id,approval_operation_id,created_at,updated_at',
    ),
    _SnapshotTable(
      'stock_count_items',
      'id,session_id,store_id,product_id,unit_id,system_quantity,reserved_quantity,'
          'counted_quantity,variance_quantity,reason,counted_by,counted_at,'
          'approved_adjustment_id,created_at',
    ),
    _SnapshotTable(
      'stock_count_events',
      'id,session_id,store_id,action,operation_id,device_id,created_by,details,created_at',
    ),
  ];

  static const _ownerPullTables = <String>[
    'categories',
    'brands',
    'suppliers',
    'purchases',
    'purchase_items',
    'customer_payments',
    'payment_allocations',
    'supplier_ledger',
    'supplier_payments',
    'stock_movements',
    'expenses',
    'revenues',
    'purchase_returns',
    'purchase_return_items',
    'stock_adjustments',
    'inventory_batches',
    'stock_alerts',
    'chart_of_accounts',
    'journal_entries',
    'general_ledger',
    'purchase_receipts',
    'purchase_receipt_items',
    'purchase_closures',
    'purchase_closure_items',
    'purchase_amendments',
    'stock_transfers',
    'stock_transfer_items',
    'stock_transfer_events',
    'stock_count_sessions',
    'stock_count_items',
    'stock_count_events',
  ];

  final SupabaseClient _client;
  final OfflineStore _store;
  final SyncDeviceCredential credential;
  final SyncRpcGateway _rpcGateway;
  final bool includeOwnerModuleData;
  final Future<void> Function(Duration) _delay;

  Future<SyncRunResult> synchronize() async {
    if (!_rpcGateway.isAuthenticated) {
      throw const AccountAuthFailure(
        'سجّل الدخول قبل بدء المزامنة.',
        code: 'syncNotAuthenticated',
      );
    }

    final stageDiagnostics = <SyncStageDiagnostic>[];
    final hasCompletedSnapshot = await _store.hasCompletedSnapshot(
      credential.storeId,
    );
    if (!hasCompletedSnapshot) {
      await _createInitialSnapshot();
      stageDiagnostics.add(
        const SyncStageDiagnostic(
          stage: 'snapshot',
          status: 'completed',
          processedItems: 0,
          detail: 'Initial local snapshot created; row count is not collected.',
        ),
      );
    } else {
      // An existing device database may hold a snapshot from before the
      // normalized local tables existed. Rebuilding from the JSON cache keeps
      // one local truth without touching the server.
      final projected = await _store.ensureLocalProjection(credential.storeId);
      stageDiagnostics.add(
        SyncStageDiagnostic(
          stage: 'snapshot',
          status: 'skipped',
          processedItems: projected,
          detail: projected == 0
              ? 'Initial snapshot was already complete.'
              : 'Local business projection rebuilt from the JSON cache.',
        ),
      );
    }

    final operationsToPush =
        (await _store.pendingOperations(credential.storeId))
            .where((operation) => operation.userId == credential.userId)
            .toList(growable: false);
    var synced = 0;
    var deferred = false;
    for (final operation in operationsToPush) {
      const retryDelays = <Duration>[
        Duration(milliseconds: 500),
        Duration(seconds: 2),
        Duration(seconds: 8),
      ];
      var retryIndex = 0;
      var terminalFailure = false;
      Object? response;

      while (true) {
        await _store.recordOperationAttempt(operation.operationId);
        try {
          response = operation.operationType.usesGenericPush
              ? await _applyGenericPush(operation)
              : await _rpcGateway.rpc(
                  operation.operationType.rpcName,
                  operation.operationType.rpcParameters(
                    storeId: operation.storeId,
                    operationId: operation.operationId,
                    payload: operation.payload,
                    deviceId: credential.deviceId,
                    deviceToken: credential.deviceToken,
                  ),
                );
        } on PostgrestException catch (error) {
          final code = error.code;
          if (!_isRetryablePostgrestCode(code)) {
            await _store.markOperationFailed(
              operationId: operation.operationId,
              errorCode: code ?? 'POSTGREST_ERROR',
            );
            terminalFailure = true;
            break;
          }
          if (retryIndex >= retryDelays.length) {
            // A serialization or transient failure means the server applied
            // nothing. Keep the operation PENDING with the same operation ID
            // and defer the rest of this batch: later Outbox operations may
            // depend on this one, so applying them now would be unsafe.
            deferred = true;
            break;
          }
          await _delay(retryDelays[retryIndex]);
          retryIndex++;
          continue;
        }

        // The server explicitly reported a transient, rolled-back failure
        // (retryable=true). It must never become a terminal FAILED mark:
        // retry on the same schedule, then leave the operation PENDING so
        // the next sync run reuses the same idempotency key.
        if (response is Map<String, dynamic> &&
            response['success'] != true &&
            response['retryable'] == true) {
          if (retryIndex >= retryDelays.length) {
            deferred = true;
            break;
          }
          await _delay(retryDelays[retryIndex]);
          retryIndex++;
          continue;
        }
        break;
      }

      if (deferred) break;
      if (terminalFailure) continue;
      if (response is! Map<String, dynamic> || response['success'] != true) {
        final errorCode =
            response is Map<String, dynamic> && response['error_code'] is String
            ? response['error_code']! as String
            : 'RPC_REJECTED';
        // Only a recorded server conflict becomes a local commercial CONFLICT.
        // The Outbox idempotency-key conflict (ATK01) is a client payload defect,
        // not a money or inventory conflict, and stays a terminal failure.
        if (response is Map<String, dynamic> &&
            response['conflict'] == true &&
            errorCode != 'IDEMPOTENCY_CONFLICT') {
          await _store.markOperationConflict(
            operationId: operation.operationId,
            errorCode: errorCode,
          );
        } else {
          await _store.markOperationFailed(
            operationId: operation.operationId,
            errorCode: errorCode,
          );
        }
        continue;
      }
      await _store.markOperationSynced(
        operationId: operation.operationId,
        serverResult: response.cast<String, Object?>(),
      );
      synced++;
    }

    final failed = await _store.countOperations(credential.storeId, 'FAILED');
    final conflicted = await _store.countOperations(
      credential.storeId,
      'CONFLICT',
    );
    final pending = await _store.countOperations(credential.storeId, 'PENDING');
    stageDiagnostics.add(
      SyncStageDiagnostic(
        stage: 'push',
        status: failed + conflicted + pending == 0
            ? 'completed'
            : 'completed_with_attention',
        processedItems: operationsToPush.length,
        detail:
            'synced=$synced; failed=$failed; conflicts=$conflicted; pending=$pending',
      ),
    );

    var pulled = 0;
    final pullTables = includeOwnerModuleData
        ? <String>[..._pullTables, ..._ownerPullTables]
        : _pullTables;
    for (final tableName in pullTables) {
      pulled += await _pullTable(tableName);
    }
    stageDiagnostics.add(
      SyncStageDiagnostic(
        stage: 'pull',
        status: 'completed',
        processedItems: pulled,
        detail: 'Completed pull across ${pullTables.length} tables.',
      ),
    );

    return SyncRunResult(
      syncedOperations: synced,
      conflictedOperations: conflicted,
      pendingOperations: pending,
      pulledEvents: pulled,
      failedOperations: failed,
      stageDiagnostics: List<SyncStageDiagnostic>.unmodifiable(
        stageDiagnostics,
      ),
    );
  }

  Future<Object?> _applyGenericPush(PendingOperation operation) async {
    final operationType = operation.operationType;
    final tableName = operationType.genericPushTable;
    final operationName = operationType.genericPushOperation;
    if (tableName == null || operationName == null) {
      throw StateError('Generic Push operation has an incomplete route');
    }
    final outboxId = await _rpcGateway.rpc('create_outbox_entry', {
      'p_store_id': operation.storeId,
      'p_device_id': credential.deviceId,
      'p_table_name': tableName,
      'p_operation': operationName,
      'p_record_uuid': operation.entityId,
      'p_idempotency_key': operation.operationId,
      'p_record_json': operation.payload,
      'p_device_token': credential.deviceToken,
    });
    if (outboxId is! String || outboxId.isEmpty) {
      throw const FormatException('Generic Push did not return an Outbox ID');
    }
    return _rpcGateway.rpc('apply_outbox_operation', {
      'p_outbox_id': outboxId,
      'p_device_id': credential.deviceId,
      'p_device_token': credential.deviceToken,
    });
  }

  Future<void> _createInitialSnapshot() async {
    final snapshotTables = includeOwnerModuleData
        ? <_SnapshotTable>[..._snapshotTables, ..._ownerSnapshotTables]
        : _snapshotTables;
    for (final table in snapshotTables) {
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
  if (code == null) return true;

  if (code == '40001') return true;

  if (code.length == 3 &&
      const {'408', '425', '429', '500', '502', '503', '504'}.contains(code)) {
    return true;
  }

  if (code.length == 5) {
    const nonRetryableSqlStateClasses = {'22', '23', '28', '42'};
    if (nonRetryableSqlStateClasses.contains(code.substring(0, 2))) {
      return false;
    }
  }

  if (code.length < 2) return false;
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

Future<void> _defaultSyncDelay(Duration duration) =>
    Future<void>.delayed(duration);
