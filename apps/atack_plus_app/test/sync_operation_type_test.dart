import 'package:atack_plus/src/sync_operation_type.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('maps every persisted operation type to one explicit RPC', () {
    const expected = <SyncOperationType, String>{
      SyncOperationType.productCreate: 'apply_outbox_operation',
      SyncOperationType.productUpdate: 'apply_outbox_operation',
      SyncOperationType.customerCreate: 'apply_outbox_operation',
      SyncOperationType.customerUpdate: 'apply_outbox_operation',
      SyncOperationType.supplierCreate: 'apply_outbox_operation',
      SyncOperationType.supplierUpdate: 'apply_outbox_operation',
      SyncOperationType.productPriceUpdate: 'process_product_price_update',
      SyncOperationType.productUnitUpsert: 'process_product_unit_upsert',
      SyncOperationType.expenseCreate: 'process_expense',
      SyncOperationType.revenueCreate: 'process_revenue',
      SyncOperationType.saleInvoice: 'process_sale_invoice',
      SyncOperationType.saleReturn: 'process_sale_return',
      SyncOperationType.purchaseCreate: 'process_purchase',
      SyncOperationType.purchaseReceipt: 'process_purchase_receipt',
      SyncOperationType.purchaseReturn: 'process_purchase_return',
      SyncOperationType.purchaseAmendment: 'process_purchase_amendment',
      SyncOperationType.purchaseCloseRemaining:
          'process_purchase_close_remaining',
      SyncOperationType.customerPayment: 'process_customer_payment',
      SyncOperationType.supplierPayment: 'process_supplier_payment',
      SyncOperationType.customerReturnSettlement:
          'process_customer_return_settlement',
      SyncOperationType.stockAdjustment: 'process_stock_adjustment',
      SyncOperationType.stockTransferCreate: 'create_stock_transfer',
      SyncOperationType.stockTransferSend: 'send_stock_transfer',
      SyncOperationType.stockTransferReceive: 'receive_stock_transfer',
      SyncOperationType.stockTransferCancel: 'cancel_stock_transfer',
      SyncOperationType.inventoryCountCreate: 'create_inventory_count_session',
      SyncOperationType.inventoryCountRecord: 'record_inventory_count',
      SyncOperationType.inventoryCountSubmit: 'submit_inventory_count_session',
      SyncOperationType.inventoryCountApprove:
          'approve_inventory_count_session',
      SyncOperationType.inventoryCountCancel: 'cancel_inventory_count_session',
    };

    expect(SyncOperationType.values, hasLength(expected.length));
    for (final entry in expected.entries) {
      expect(SyncOperationType.fromStorage(entry.key.storageValue), entry.key);
      expect(entry.key.rpcName, entry.value);
    }
    expect(SyncOperationType.productCreate.genericPushTable, 'products');
    expect(SyncOperationType.productCreate.genericPushOperation, 'INSERT');
    expect(SyncOperationType.productUpdate.genericPushOperation, 'UPDATE');
    expect(SyncOperationType.expenseCreate.usesGenericPush, isFalse);
  });

  test('rejects unknown persisted operation types', () {
    expect(
      () => SyncOperationType.fromStorage('PURCHASE'),
      throwsFormatException,
    );
  });

  test('does not allow generic Push to use the domain RPC parameter shape', () {
    expect(
      () => SyncOperationType.productCreate.rpcParameters(
        storeId: 'store',
        operationId: 'operation',
        payload: const {'id': 'product'},
        deviceId: 'device',
        deviceToken: 'secret-token',
      ),
      throwsStateError,
    );
  });

  test('adds device credentials only at the RPC boundary', () {
    final payload = <String, Object?>{'id': 'operation-entity'};
    final saleParameters = SyncOperationType.saleInvoice.rpcParameters(
      storeId: 'store',
      operationId: 'operation',
      payload: payload,
      deviceId: 'device',
      deviceToken: 'secret-token',
    );
    final transferParameters = SyncOperationType.stockTransferCreate
        .rpcParameters(
          storeId: 'store',
          operationId: 'operation',
          payload: payload,
          deviceId: 'device',
          deviceToken: 'secret-token',
        );

    expect(saleParameters['p_device_id'], 'device');
    expect(saleParameters['p_device_token'], 'secret-token');
    expect(transferParameters, isNot(contains('p_device_token')));
    expect(
      transferParameters['p_payload'],
      containsPair('device_token', 'secret-token'),
    );
    expect(payload, isNot(contains('device_token')));
  });

  test('sends device credentials to the money and price RPCs as parameters', () {
    final payload = <String, Object?>{'id': 'operation-entity'};
    for (final operationType in <SyncOperationType>[
      SyncOperationType.productPriceUpdate,
      SyncOperationType.customerPayment,
      SyncOperationType.supplierPayment,
    ]) {
      expect(
        operationType.deviceCredentialDelivery,
        SyncDeviceCredentialDelivery.rpcParameters,
        reason: operationType.storageValue,
      );
      final parameters = operationType.rpcParameters(
        storeId: 'store',
        operationId: 'operation',
        payload: payload,
        deviceId: 'device',
        deviceToken: 'secret-token',
      );
      expect(parameters['p_device_id'], 'device', reason: operationType.storageValue);
      expect(
        parameters['p_device_token'],
        'secret-token',
        reason: operationType.storageValue,
      );
      expect(parameters['p_payload'], payload);
    }
  });
}
