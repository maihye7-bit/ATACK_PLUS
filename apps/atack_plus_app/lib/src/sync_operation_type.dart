enum SyncDeviceCredentialDelivery { none, rpcParameters, payload }

enum SyncOperationType {
  productCreate(
    'PRODUCT_CREATE',
    'apply_outbox_operation',
    genericPushTable: 'products',
    genericPushOperation: 'INSERT',
  ),
  productUpdate(
    'PRODUCT_UPDATE',
    'apply_outbox_operation',
    genericPushTable: 'products',
    genericPushOperation: 'UPDATE',
  ),
  productPriceUpdate(
    'PRODUCT_PRICE_UPDATE',
    'process_product_price_update',
    deviceCredentialDelivery: SyncDeviceCredentialDelivery.rpcParameters,
  ),
  productUnitUpsert('PRODUCT_UNIT_UPSERT', 'process_product_unit_upsert'),
  customerCreate(
    'CUSTOMER_CREATE',
    'apply_outbox_operation',
    genericPushTable: 'customers',
    genericPushOperation: 'INSERT',
  ),
  customerUpdate(
    'CUSTOMER_UPDATE',
    'apply_outbox_operation',
    genericPushTable: 'customers',
    genericPushOperation: 'UPDATE',
  ),
  supplierCreate(
    'SUPPLIER_CREATE',
    'apply_outbox_operation',
    genericPushTable: 'suppliers',
    genericPushOperation: 'INSERT',
  ),
  supplierUpdate(
    'SUPPLIER_UPDATE',
    'apply_outbox_operation',
    genericPushTable: 'suppliers',
    genericPushOperation: 'UPDATE',
  ),
  expenseCreate('EXPENSE_CREATE', 'process_expense'),
  revenueCreate('REVENUE_CREATE', 'process_revenue'),
  saleInvoice(
    'SALE_INVOICE',
    'process_sale_invoice',
    deviceCredentialDelivery: SyncDeviceCredentialDelivery.rpcParameters,
  ),
  saleReturn(
    'SALE_RETURN',
    'process_sale_return',
    deviceCredentialDelivery: SyncDeviceCredentialDelivery.rpcParameters,
  ),
  purchaseCreate('PURCHASE_CREATE', 'process_purchase'),
  purchaseReceipt('PURCHASE_RECEIPT', 'process_purchase_receipt'),
  purchaseReturn('PURCHASE_RETURN', 'process_purchase_return'),
  purchaseAmendment('PURCHASE_AMENDMENT', 'process_purchase_amendment'),
  purchaseCloseRemaining(
    'PURCHASE_CLOSE_REMAINING',
    'process_purchase_close_remaining',
  ),
  customerPayment(
    'CUSTOMER_PAYMENT',
    'process_customer_payment',
    deviceCredentialDelivery: SyncDeviceCredentialDelivery.rpcParameters,
  ),
  supplierPayment(
    'SUPPLIER_PAYMENT',
    'process_supplier_payment',
    deviceCredentialDelivery: SyncDeviceCredentialDelivery.rpcParameters,
  ),
  customerReturnSettlement(
    'CUSTOMER_RETURN_SETTLEMENT',
    'process_customer_return_settlement',
  ),
  stockAdjustment(
    'STOCK_ADJUSTMENT',
    'process_stock_adjustment',
    deviceCredentialDelivery: SyncDeviceCredentialDelivery.payload,
  ),
  stockTransferCreate(
    'STOCK_TRANSFER_CREATE',
    'create_stock_transfer',
    deviceCredentialDelivery: SyncDeviceCredentialDelivery.payload,
  ),
  stockTransferSend(
    'STOCK_TRANSFER_SEND',
    'send_stock_transfer',
    deviceCredentialDelivery: SyncDeviceCredentialDelivery.payload,
  ),
  stockTransferReceive(
    'STOCK_TRANSFER_RECEIVE',
    'receive_stock_transfer',
    deviceCredentialDelivery: SyncDeviceCredentialDelivery.payload,
  ),
  stockTransferCancel(
    'STOCK_TRANSFER_CANCEL',
    'cancel_stock_transfer',
    deviceCredentialDelivery: SyncDeviceCredentialDelivery.payload,
  ),
  inventoryCountCreate(
    'INVENTORY_COUNT_CREATE',
    'create_inventory_count_session',
    deviceCredentialDelivery: SyncDeviceCredentialDelivery.payload,
  ),
  inventoryCountRecord(
    'INVENTORY_COUNT_RECORD',
    'record_inventory_count',
    deviceCredentialDelivery: SyncDeviceCredentialDelivery.payload,
  ),
  inventoryCountSubmit(
    'INVENTORY_COUNT_SUBMIT',
    'submit_inventory_count_session',
    deviceCredentialDelivery: SyncDeviceCredentialDelivery.payload,
  ),
  inventoryCountApprove(
    'INVENTORY_COUNT_APPROVE',
    'approve_inventory_count_session',
    deviceCredentialDelivery: SyncDeviceCredentialDelivery.payload,
  ),
  inventoryCountCancel(
    'INVENTORY_COUNT_CANCEL',
    'cancel_inventory_count_session',
    deviceCredentialDelivery: SyncDeviceCredentialDelivery.payload,
  );

  const SyncOperationType(
    this.storageValue,
    this.rpcName, {
    this.deviceCredentialDelivery = SyncDeviceCredentialDelivery.none,
    this.genericPushTable,
    this.genericPushOperation,
  });

  final String storageValue;
  final String rpcName;
  final SyncDeviceCredentialDelivery deviceCredentialDelivery;
  final String? genericPushTable;
  final String? genericPushOperation;

  bool get usesGenericPush => genericPushTable != null;

  Map<String, Object?> rpcParameters({
    required String storeId,
    required String operationId,
    required Map<String, Object?> payload,
    required String deviceId,
    required String deviceToken,
  }) {
    if (usesGenericPush) {
      throw StateError(
        'Generic Push operations require their two-step Outbox contract',
      );
    }
    final parameters = <String, Object?>{
      'p_store_id': storeId,
      'p_operation_id': operationId,
      'p_payload': payload,
    };
    switch (deviceCredentialDelivery) {
      case SyncDeviceCredentialDelivery.none:
        break;
      case SyncDeviceCredentialDelivery.rpcParameters:
        parameters
          ..['p_device_id'] = deviceId
          ..['p_device_token'] = deviceToken;
      case SyncDeviceCredentialDelivery.payload:
        parameters['p_payload'] = <String, Object?>{
          ...payload,
          'device_id': deviceId,
          'device_token': deviceToken,
        };
    }
    return parameters;
  }

  static SyncOperationType fromStorage(String value) {
    for (final operationType in values) {
      if (operationType.storageValue == value) return operationType;
    }
    throw FormatException('Unsupported stored sync operation type: $value');
  }
}
