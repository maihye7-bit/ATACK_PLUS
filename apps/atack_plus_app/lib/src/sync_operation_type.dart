enum SyncOperationType {
  saleInvoice('SALE_INVOICE', 'process_sale_invoice'),
  saleReturn('SALE_RETURN', 'process_sale_return');

  const SyncOperationType(this.storageValue, this.rpcName);

  final String storageValue;
  final String rpcName;

  static SyncOperationType fromStorage(String value) {
    for (final operationType in values) {
      if (operationType.storageValue == value) return operationType;
    }
    throw FormatException('Unsupported stored sync operation type: $value');
  }
}
