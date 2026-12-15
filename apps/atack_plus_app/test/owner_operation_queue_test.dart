import 'dart:io';

import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:atack_plus/src/owner_operation_queue.dart';
import 'package:atack_plus/src/sync_operation_type.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/data.dart';
import 'package:uuid/uuid.dart';

const _storeId = '123e4567-e89b-42d3-a456-426614174040';
const _ownerId = '123e4567-e89b-42d3-a456-426614174041';
const _supplierId = '123e4567-e89b-42d3-a456-426614174042';
const _productId = '123e4567-e89b-42d3-a456-426614174043';
const _locationId = '123e4567-e89b-42d3-a456-426614174044';
const _customerId = '123e4567-e89b-42d3-a456-426614174045';

void main() {
  late Directory temporaryDirectory;
  late AtackDatabase database;
  late OfflineStore store;
  late OwnerOperationQueue queue;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'atack-plus-owner-operations-',
    );
    database = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: p.join(temporaryDirectory.path, 'owner.db'),
    );
    await database.open();
    store = OfflineStore(database);
    queue = OwnerOperationQueue(
      store: store,
      storeId: _storeId,
      userId: _ownerId,
      uuid: _SequenceUuid(),
    );
  });

  tearDown(() async {
    await database.close();
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test(
    'queues customer and supplier create/update operations in the local Outbox',
    () async {
      await queue.createCustomer(
        code: 'C-100',
        name: 'Customer One',
        phone: '0550000000',
      );
      await queue.createSupplier(
        code: 'S-100',
        name: 'Supplier One',
        phone: '0660000000',
      );

      final customer = (await store.records(
        storeId: _storeId,
        tableName: 'customers',
      )).single;
      final supplier = (await store.records(
        storeId: _storeId,
        tableName: 'suppliers',
      )).single;
      await queue.updateCustomer(
        existing: customer.cast<String, Object?>(),
        changes: {'name': 'Customer Updated'},
      );
      await queue.updateSupplier(
        existing: supplier.cast<String, Object?>(),
        changes: {'name': 'Supplier Updated'},
      );

      final operations = await store.pendingOperations(_storeId);
      expect(operations.map((operation) => operation.operationType).toList(), [
        SyncOperationType.customerCreate,
        SyncOperationType.supplierCreate,
        SyncOperationType.customerUpdate,
        SyncOperationType.supplierUpdate,
      ]);
      expect(
        (await store.records(
          storeId: _storeId,
          tableName: 'customers',
        )).single['name'],
        'Customer Updated',
      );
      expect(
        (await store.records(
          storeId: _storeId,
          tableName: 'suppliers',
        )).single['name'],
        'Supplier Updated',
      );
    },
  );

  test(
    'a partial customer update keeps the untouched address, city and tax fields',
    () async {
      await queue.createCustomer(
        code: 'C-PART',
        name: 'Customer Partial',
        phone: '0550000000',
        address: 'Street 1',
        city: 'Algiers',
        taxNumber: '1234567890',
      );
      final created = (await store.records(
        storeId: _storeId,
        tableName: 'customers',
      )).single;

      await queue.updateCustomer(
        existing: created.cast<String, Object?>(),
        changes: {'phone': '0661111111'},
      );

      final operation = (await store.pendingOperations(
        _storeId,
      )).last;
      expect(operation.operationType, SyncOperationType.customerUpdate);
      expect(operation.payload['phone'], '0661111111');
      expect(operation.payload.containsKey('address'), isFalse);
      expect(operation.payload.containsKey('city'), isFalse);
      expect(operation.payload.containsKey('tax_number'), isFalse);

      final updated = (await store.records(
        storeId: _storeId,
        tableName: 'customers',
      )).single;
      expect(updated['phone'], '0661111111');
      expect(updated['address'], 'Street 1');
      expect(updated['city'], 'Algiers');
      expect(updated['tax_number'], '1234567890');
    },
  );

  test(
    'queues a purchase and its local projection in one offline operation',
    () async {
      await queue.createPurchase(
        purchaseNumber: 'PO-001',
        supplierId: _supplierId,
        productId: _productId,
        unitId: 'pcs',
        quantity: '2.5000',
        unitPrice: '3.2000',
        locationId: _locationId,
      );

      final pending = await store.pendingOperations(_storeId);
      expect(pending.single.operationType, SyncOperationType.purchaseCreate);
      expect(pending.single.payload['purchase_number'], 'PO-001');
      final purchase = (await store.records(
        storeId: _storeId,
        tableName: 'purchases',
      )).single;
      expect(purchase['status'], 'PENDING_SYNC');
      expect(purchase['total_amount'], '8.0000');
      final item = (await store.records(
        storeId: _storeId,
        tableName: 'purchase_items',
      )).single;
      expect(item['received_quantity'], '0.0000');
    },
  );

  test(
    'queues customer payments using the customer-payment RPC type',
    () async {
      await queue.recordCustomerPayment(
        customerId: _customerId,
        amount: '0.1000',
        paymentMethod: 'CASH',
      );

      final pending = (await store.pendingOperations(_storeId)).single;
      expect(pending.operationType, SyncOperationType.customerPayment);
      expect(pending.operationType.rpcName, 'process_customer_payment');
      expect(pending.payload['customer_id'], _customerId);
      expect(
        (await store.records(
          storeId: _storeId,
          tableName: 'customer_payments',
        )).single['amount'],
        '0.1000',
      );
    },
  );

  test(
    'sends the local customer and supplier debt as the payment base balance',
    () async {
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'customers',
        records: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': _customerId,
            'store_id': _storeId,
            'code': 'C-DEBT',
            'name': 'Customer With Debt',
            'current_debt': '25.0000',
            'is_active': true,
          },
        ],
      );
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'suppliers',
        records: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': _supplierId,
            'store_id': _storeId,
            'code': 'S-DEBT',
            'name': 'Supplier With Debt',
            'current_debt': '40.0000',
            'is_active': true,
          },
        ],
      );

      await queue.recordCustomerPayment(
        customerId: _customerId,
        amount: '5.0000',
        paymentMethod: 'CASH',
      );
      await queue.recordSupplierPayment(
        supplierId: _supplierId,
        amount: '6.0000',
        paymentMethod: 'BANK_TRANSFER',
      );

      final pending = await store.pendingOperations(_storeId);
      expect(pending, hasLength(2));
      expect(pending.first.operationType, SyncOperationType.customerPayment);
      expect(pending.first.payload['expected_customer_debt'], '25.0000');
      expect(pending.last.operationType, SyncOperationType.supplierPayment);
      expect(pending.last.payload['expected_supplier_debt'], '40.0000');
      expect(pending.last.payload['amount'], '6.0000');
    },
  );

  test(
    'queues selected expense and payment accounts without a local journal',
    () async {
      await queue.recordExpense(
        category: 'Utilities',
        amount: '12.3400',
        expenseAccountId: 'expense-account-id',
        paymentAccountId: 'bank-subaccount-id',
        description: 'Electricity',
      );

      final pending = (await store.pendingOperations(_storeId)).single;
      expect(pending.operationType, SyncOperationType.expenseCreate);
      expect(pending.operationType.rpcName, 'process_expense');
      expect(pending.payload['expense_account_id'], 'expense-account-id');
      expect(pending.payload['payment_account_id'], 'bank-subaccount-id');
      expect(
        await store.records(storeId: _storeId, tableName: 'journal_entries'),
        isEmpty,
      );
      final expense = (await store.records(
        storeId: _storeId,
        tableName: 'expenses',
      )).single;
      expect(expense['amount'], '12.3400');
      expect(expense['sync_status'], 'PENDING');
    },
  );

  test(
    'queues selected revenue and payment accounts without a local journal',
    () async {
      await queue.recordRevenue(
        category: 'Other income',
        amount: '8.2500',
        revenueAccountId: 'income-account-id',
        paymentAccountId: 'cash-subaccount-id',
        source: 'Manual',
      );

      final pending = (await store.pendingOperations(_storeId)).single;
      expect(pending.operationType, SyncOperationType.revenueCreate);
      expect(pending.operationType.rpcName, 'process_revenue');
      expect(pending.payload['revenue_account_id'], 'income-account-id');
      expect(pending.payload['payment_account_id'], 'cash-subaccount-id');
      expect(
        await store.records(storeId: _storeId, tableName: 'journal_entries'),
        isEmpty,
      );
      final revenue = (await store.records(
        storeId: _storeId,
        tableName: 'revenues',
      )).single;
      expect(revenue['amount'], '8.2500');
      expect(revenue['sync_status'], 'PENDING');
    },
  );

  test(
    'creates a product and queues its base sale price after the insert',
    () async {
      await queue.createProduct(
        name: 'Detergent',
        primaryUnitId: 'liter',
        defaultSalePrice: '125.5000',
      );
      final pending = await store.pendingOperations(_storeId);
      expect(pending, hasLength(2));
      expect(pending[0].operationType, SyncOperationType.productCreate);
      expect(pending[0].payload, isNot(contains('default_sale_price')));
      expect(pending[1].operationType, SyncOperationType.productPriceUpdate);
      expect(pending[1].payload['expected_default_sale_price'], '0.0000');
      expect(pending[1].payload['default_sale_price'], '125.5000');
      final product = (await store.records(
        storeId: _storeId,
        tableName: 'products',
      )).single;
      expect(product['default_sale_price'], '125.5000');
    },
  );

  test('keeps product metadata pushes separate from price changes', () async {
    await queue.createProduct(
      name: 'Coffee',
      primaryUnitId: 'pcs',
      barcode: '12345',
    );
    var pending = (await store.pendingOperations(_storeId)).single;
    expect(pending.operationType, SyncOperationType.productCreate);
    expect(pending.operationType.usesGenericPush, isTrue);
    expect(pending.operationType.genericPushTable, 'products');
    expect(pending.operationType.genericPushOperation, 'INSERT');
    expect(pending.payload, isNot(contains('default_sale_price')));

    final product = (await store.records(
      storeId: _storeId,
      tableName: 'products',
    )).single;
    await queue.updateProduct(
      existing: product.cast<String, Object?>(),
      changes: const {'name': 'Coffee beans'},
    );
    pending = (await store.pendingOperations(_storeId)).last;
    expect(pending.operationType, SyncOperationType.productUpdate);
    expect(pending.operationType.genericPushOperation, 'UPDATE');
    var localProduct = (await store.records(
      storeId: _storeId,
      tableName: 'products',
    )).single;
    expect(localProduct['name'], 'Coffee beans');
    expect(localProduct['local_sync_status'], 'PENDING');

    await expectLater(
      queue.updateProduct(
        existing: product.cast<String, Object?>(),
        changes: const {'default_sale_price': '99.0000'},
      ),
      throwsArgumentError,
    );
    final operationId = await queue.updateProductBasePrice(
      existing: product.cast<String, Object?>(),
      newPrice: '45.6700',
    );
    pending = (await store.pendingOperations(_storeId)).last;
    expect(pending.operationId, operationId);
    expect(pending.operationType, SyncOperationType.productPriceUpdate);
    expect(pending.payload['expected_default_sale_price'], '0.0000');
    expect(pending.payload['default_sale_price'], '45.6700');
    expect(pending.payload, isNot(contains('device_token')));
    localProduct = (await store.records(
      storeId: _storeId,
      tableName: 'products',
    )).single;
    expect(localProduct['default_sale_price'], '45.6700');
    expect(localProduct['local_sync_status'], 'PENDING');
    await expectLater(
      queue.updateProductBasePrice(
        existing: product.cast<String, Object?>(),
        newPrice: '45.67001',
      ),
      throwsFormatException,
    );
  });

  test(
    'queues product unit changes without optimistic catalog mutation',
    () async {
      final product = <String, Object?>{
        'id': _productId,
        'store_id': _storeId,
        'primary_unit_id': 'pcs',
      };
      final operationId = await queue.upsertProductUnit(
        product: product,
        unitId: 'box',
        conversionFactor: '12',
        salePrice: '99.5000',
      );
      final operation = (await store.pendingOperations(_storeId)).single;
      expect(operation.operationId, operationId);
      expect(operation.operationType, SyncOperationType.productUnitUpsert);
      expect(operation.payload['expected_exists'], isFalse);
      expect(operation.payload['conversion_factor'], '12.000000');
      expect(operation.payload['sale_price'], '99.5000');
      expect(operation.payload['purchase_price'], isNull);
      expect(
        await store.records(storeId: _storeId, tableName: 'product_units'),
        isEmpty,
      );

      await expectLater(
        queue.upsertProductUnit(
          product: product,
          unitId: 'pcs',
          conversionFactor: '1',
        ),
        throwsArgumentError,
      );
      await expectLater(
        queue.upsertProductUnit(
          product: product,
          unitId: 'kg',
          conversionFactor: '0',
        ),
        throwsArgumentError,
      );
      await expectLater(
        queue.upsertProductUnit(
          product: product,
          unitId: 'kg',
          conversionFactor: '1',
          salePrice: '-1',
        ),
        throwsArgumentError,
      );
    },
  );

  test('does not alter authoritative stock before adjustment sync', () async {
    await queue.adjustStock(
      productId: _productId,
      adjustmentType: 'INCREASE',
      reason: 'Opening correction',
      quantity: '1.2500',
      unitId: 'pcs',
      locationId: _locationId,
    );

    final pending = (await store.pendingOperations(_storeId)).single;
    expect(pending.operationType, SyncOperationType.stockAdjustment);
    expect(pending.payload['quantity'], '1.2500');
    expect(pending.payload, isNot(contains('device_token')));
    expect(await store.records(storeId: _storeId, tableName: 'stock'), isEmpty);
  });

  test('rejects invalid quantities before writing to the Outbox', () async {
    await expectLater(
      queue.adjustStock(
        productId: _productId,
        adjustmentType: 'DECREASE',
        reason: 'Invalid quantity',
        quantity: '0',
        unitId: 'pcs',
        locationId: _locationId,
      ),
      throwsArgumentError,
    );
    expect(await store.pendingOperations(_storeId), isEmpty);
  });

  test(
    'queues partial purchase receipt without changing local stock',
    () async {
      await queue.receivePurchase(
        purchaseId: '123e4567-e89b-42d3-a456-426614174050',
        purchaseItemId: '123e4567-e89b-42d3-a456-426614174051',
        quantity: '1.2500',
        locationId: _locationId,
      );

      final pending = (await store.pendingOperations(_storeId)).single;
      expect(pending.operationType, SyncOperationType.purchaseReceipt);
      expect(pending.operationType.rpcName, 'process_purchase_receipt');
      expect(pending.payload['items'], [
        {
          'purchase_item_id': '123e4567-e89b-42d3-a456-426614174051',
          'accepted_quantity': '1.2500',
        },
      ]);
      expect(
        await store.records(storeId: _storeId, tableName: 'stock'),
        isEmpty,
      );
    },
  );

  test(
    'queues stock transfer with explicit source destination and RPC',
    () async {
      await queue.createStockTransfer(
        transferNumber: 'TR-TEST',
        sourceLocationId: _locationId,
        destinationLocationId: '123e4567-e89b-42d3-a456-426614174052',
        reason: 'Store replenishment',
        items: const [
          StockTransferLine(
            productId: _productId,
            unitId: 'pcs',
            quantity: '3.0000',
          ),
        ],
      );

      final pending = (await store.pendingOperations(_storeId)).single;
      expect(pending.operationType, SyncOperationType.stockTransferCreate);
      expect(pending.operationType.rpcName, 'create_stock_transfer');
      expect(pending.payload, isNot(contains('device_token')));
      expect(pending.payload['source_location_id'], _locationId);
      final transfer = (await store.records(
        storeId: _storeId,
        tableName: 'stock_transfers',
      )).single;
      expect(transfer['status'], 'PENDING_SYNC');
    },
  );

  test(
    'queues inventory count lifecycle operations by explicit RPC types',
    () async {
      await queue.createInventoryCount(
        locationId: _locationId,
        countMode: 'PARTIAL',
        reason: 'Cycle count',
        productIds: const [_productId],
      );
      var pending = (await store.pendingOperations(_storeId)).single;
      expect(pending.operationType, SyncOperationType.inventoryCountCreate);
      expect(pending.operationType.rpcName, 'create_inventory_count_session');

      await queue.recordInventoryCount(
        sessionId: pending.entityId,
        itemId: '123e4567-e89b-42d3-a456-426614174053',
        countedQuantity: '4.0000',
        reason: 'Physical count',
      );
      pending = (await store.pendingOperations(_storeId)).last;
      expect(pending.operationType, SyncOperationType.inventoryCountRecord);
      expect(pending.operationType.rpcName, 'record_inventory_count');

      await queue.submitInventoryCount(pending.entityId);
      pending = (await store.pendingOperations(_storeId)).last;
      expect(pending.operationType, SyncOperationType.inventoryCountSubmit);
      expect(pending.operationType.rpcName, 'submit_inventory_count_session');
    },
  );
}

class _SequenceUuid extends Uuid {
  var _counter = 0;

  @override
  String v4({V4Options? config, Map<String, dynamic>? options}) =>
      '123e4567-e89b-42d3-a456-${(_counter++ + 4600).toString().padLeft(12, '0')}';
}
