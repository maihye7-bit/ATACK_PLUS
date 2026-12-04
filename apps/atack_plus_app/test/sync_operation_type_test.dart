import 'package:atack_plus/src/sync_operation_type.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('maps persisted sale operation types to explicit RPCs', () {
    expect(
      SyncOperationType.fromStorage('SALE_INVOICE'),
      SyncOperationType.saleInvoice,
    );
    expect(SyncOperationType.saleInvoice.rpcName, 'process_sale_invoice');
    expect(
      SyncOperationType.fromStorage('SALE_RETURN'),
      SyncOperationType.saleReturn,
    );
    expect(SyncOperationType.saleReturn.rpcName, 'process_sale_return');
  });

  test('rejects unknown persisted operation types', () {
    expect(
      () => SyncOperationType.fromStorage('PURCHASE'),
      throwsFormatException,
    );
  });
}
