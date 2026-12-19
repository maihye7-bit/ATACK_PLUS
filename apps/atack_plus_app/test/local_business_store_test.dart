import 'dart:io';

import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/fixed4.dart';
import 'package:atack_plus/src/local_business_store.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temporaryDirectory;
  late String databasePath;
  late AtackDatabase database;
  late OfflineStore store;

  const storeId = 'store-a';
  const userId = 'seller-a';

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'atack-plus-local-business-',
    );
    databasePath = p.join(temporaryDirectory.path, 'offline.db');
    database = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: databasePath,
    );
    await database.open();
    store = OfflineStore(database);
    await _seed(store);
  });

  tearDown(() async {
    await database.close();
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test('creates the normalized local tables with foreign keys', () async {
    final connection = await database.open();
    final tables = await connection.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name LIKE 'local_%'",
    );
    final names = tables.map((row) => row['name']).toSet();
    expect(
      names,
      containsAll(<String>[
        'local_products',
        'local_product_units',
        'local_customers',
        'local_locations',
        'local_stock',
        'local_invoices',
        'local_invoice_items',
        'local_stock_movements',
        'local_sales_returns',
        'local_return_items',
        'local_customer_ledgers',
      ]),
    );

    await expectLater(
      connection.insert('local_stock', <String, Object?>{
        'id': 'orphan',
        'store_id': storeId,
        'product_id': 'missing-product',
        'location_id': 'location-a',
        'quantity': 10000,
        'reserved_quantity': 0,
      }),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('projects synchronized records into the normalized tables', () async {
    final connection = await database.open();
    final products = await connection.query('local_products');
    expect(products, hasLength(2));
    final stock = await connection.query(
      'local_stock',
      where: 'product_id = ?',
      whereArgs: <Object?>['product-a'],
    );
    expect(stock.single['quantity'], 100000);
    expect(stock.single['reserved_quantity'], 0);
    final invoices = await connection.query('local_invoices');
    expect(invoices.single['invoice_number'], 'S-1');
    final items = await connection.query('local_invoice_items');
    expect(items.single['quantity'], 20000);
  });

  test('records an offline sale atomically', () async {
    final local = LocalBusinessStore(database);
    final receipt = await local.recordSale(
      storeId: storeId,
      userId: userId,
      operationId: 'op-1',
      invoiceId: 'invoice-local-1',
      invoiceNumber: 'S-LOCAL-1',
      locationId: 'location-a',
      lines: <LocalSaleLine>[
        LocalSaleLine(
          id: 'line-1',
          productId: 'product-a',
          unitId: 'pcs',
          quantity: Fixed4.parse('2'),
          unitPrice: '12.50',
        ),
      ],
      paidAmount: Fixed4.parse('25'),
    );

    expect(receipt.total, Fixed4.parse('25'));
    expect(receipt.remaining, Fixed4.zero);

    final connection = await database.open();
    final stock = await connection.query(
      'local_stock',
      where: 'product_id = ?',
      whereArgs: <Object?>['product-a'],
    );
    expect(stock.single['quantity'], 80000);

    final invoices = await connection.query(
      'local_invoices',
      where: 'id = ?',
      whereArgs: <Object?>['invoice-local-1'],
    );
    expect(invoices.single['total_amount'], 250000);
    expect(invoices.single['sync_status'], 'PENDING');

    final items = await connection.query(
      'local_invoice_items',
      where: 'invoice_id = ?',
      whereArgs: <Object?>['invoice-local-1'],
    );
    expect(items.single['unit_price'], 125000);

    final movements = await connection.query(
      'local_stock_movements',
      where: 'operation_id = ? AND type = ?',
      whereArgs: <Object?>['op-1', 'OUT'],
    );
    expect(movements.single['quantity'], 20000);

    final pending = await store.pendingOperations(storeId);
    expect(pending.single.operationId, 'op-1');
    final payloadItem = (pending.single.payload['items']! as List).single;
    expect(payloadItem['unit_price'], '12.50');
    expect(payloadItem['quantity'], '2.0000');
    expect(payloadItem['expected_available_quantity'], '10.0000');
  });

  test('rejects an insufficient sale without writing anything', () async {
    final local = LocalBusinessStore(database);
    await expectLater(
      local.recordSale(
        storeId: storeId,
        userId: userId,
        operationId: 'op-2',
        invoiceId: 'invoice-local-2',
        invoiceNumber: 'S-LOCAL-2',
        locationId: 'location-a',
        lines: <LocalSaleLine>[
          LocalSaleLine(
            id: 'line-2',
            productId: 'product-a',
            unitId: 'pcs',
            quantity: Fixed4.parse('11'),
            unitPrice: '12.50',
          ),
        ],
        paidAmount: Fixed4.parse('137.50'),
      ),
      throwsA(
        isA<LocalSaleException>().having(
          (error) => error.code,
          'code',
          LocalBusinessStore.insufficientStockCode,
        ),
      ),
    );

    final connection = await database.open();
    final stock = await connection.query(
      'local_stock',
      where: 'product_id = ?',
      whereArgs: <Object?>['product-a'],
    );
    expect(stock.single['quantity'], 100000);
    expect(
      await connection.query(
        'local_invoices',
        where: 'id = ?',
        whereArgs: <Object?>['invoice-local-2'],
      ),
      isEmpty,
    );
    expect(await store.pendingOperations(storeId), isEmpty);
  });

  test('two sales cannot consume the same last unit', () async {
    final local = LocalBusinessStore(database);
    Future<LocalSaleReceipt> sale(String suffix, String quantity, String paid) {
      return local.recordSale(
        storeId: storeId,
        userId: userId,
        operationId: 'op-$suffix',
        invoiceId: 'invoice-$suffix',
        invoiceNumber: 'S-$suffix',
        locationId: 'location-a',
        lines: <LocalSaleLine>[
          LocalSaleLine(
            id: 'line-$suffix',
            productId: 'product-a',
            unitId: 'pcs',
            quantity: Fixed4.parse(quantity),
            unitPrice: '12.50',
          ),
        ],
        paidAmount: Fixed4.parse(paid),
      );
    }

    await sale('first', '9.5000', '118.75');
    await expectLater(
      sale('second', '1', '12.50'),
      throwsA(
        isA<LocalSaleException>().having(
          (error) => error.code,
          'code',
          LocalBusinessStore.insufficientStockCode,
        ),
      ),
    );

    final connection = await database.open();
    final stock = await connection.query(
      'local_stock',
      where: 'product_id = ?',
      whereArgs: <Object?>['product-a'],
    );
    expect(stock.single['quantity'], 5000);
    expect(await store.pendingOperations(storeId), hasLength(1));
  });

  test('a pending sale survives an application restart', () async {
    final local = LocalBusinessStore(database);
    await local.recordSale(
      storeId: storeId,
      userId: userId,
      operationId: 'op-restart',
      invoiceId: 'invoice-restart',
      invoiceNumber: 'S-RESTART',
      locationId: 'location-a',
      lines: <LocalSaleLine>[
        LocalSaleLine(
          id: 'line-restart',
          productId: 'product-a',
          unitId: 'pcs',
          quantity: Fixed4.parse('1'),
          unitPrice: '12.50',
        ),
      ],
      paidAmount: Fixed4.parse('12.50'),
    );

    await database.close();
    database = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: databasePath,
    );
    await database.open();
    store = OfflineStore(database);

    final pending = await store.pendingOperations(storeId);
    expect(pending.single.operationId, 'op-restart');
    final connection = await database.open();
    final stock = await connection.query(
      'local_stock',
      where: 'product_id = ?',
      whereArgs: <Object?>['product-a'],
    );
    expect(stock.single['quantity'], 90000);
  });

  test('a confirmed sale marks the local invoice synced', () async {
    final local = LocalBusinessStore(database);
    await local.recordSale(
      storeId: storeId,
      userId: userId,
      operationId: 'op-synced',
      invoiceId: 'invoice-synced',
      invoiceNumber: 'S-SYNCED',
      locationId: 'location-a',
      lines: <LocalSaleLine>[
        LocalSaleLine(
          id: 'line-synced',
          productId: 'product-a',
          unitId: 'pcs',
          quantity: Fixed4.parse('1'),
          unitPrice: '12.50',
        ),
      ],
      paidAmount: Fixed4.parse('12.50'),
    );

    await store.markOperationSynced(
      operationId: 'op-synced',
      serverResult: <String, Object?>{
        'success': true,
        'total': '12.5000',
        'paid': '12.5000',
        'remaining': '0.0000',
      },
    );

    final connection = await database.open();
    final invoice = await connection.query(
      'local_invoices',
      where: 'id = ?',
      whereArgs: <Object?>['invoice-synced'],
    );
    expect(invoice.single['sync_status'], 'SYNCED');
    expect(invoice.single['synced_at'], isNotNull);
    final stock = await connection.query(
      'local_stock',
      where: 'product_id = ?',
      whereArgs: <Object?>['product-a'],
    );
    expect(stock.single['quantity'], 90000);
  });

  test('a rejected sale keeps the invoice and releases stock once', () async {
    final local = LocalBusinessStore(database);
    await local.recordSale(
      storeId: storeId,
      userId: userId,
      operationId: 'op-conflict',
      invoiceId: 'invoice-conflict',
      invoiceNumber: 'S-CONFLICT',
      locationId: 'location-a',
      lines: <LocalSaleLine>[
        LocalSaleLine(
          id: 'line-conflict',
          productId: 'product-a',
          unitId: 'pcs',
          quantity: Fixed4.parse('2'),
          unitPrice: '12.50',
        ),
      ],
      paidAmount: Fixed4.parse('25'),
    );

    await store.markOperationConflict(
      operationId: 'op-conflict',
      errorCode: 'INVENTORY_SHORTFALL_AFTER_COMMITTED_MOVEMENT',
    );
    await store.markOperationConflict(
      operationId: 'op-conflict',
      errorCode: 'INVENTORY_SHORTFALL_AFTER_COMMITTED_MOVEMENT',
    );

    final connection = await database.open();
    final invoice = await connection.query(
      'local_invoices',
      where: 'id = ?',
      whereArgs: <Object?>['invoice-conflict'],
    );
    expect(invoice, hasLength(1));
    expect(invoice.single['sync_status'], 'CONFLICT');
    expect(invoice.single['stock_released'], 1);
    final stock = await connection.query(
      'local_stock',
      where: 'product_id = ?',
      whereArgs: <Object?>['product-a'],
    );
    expect(stock.single['quantity'], 100000);
    final releases = await connection.query(
      'local_stock_movements',
      where: 'operation_id = ? AND type = ?',
      whereArgs: <Object?>['op-conflict', 'RETURN_IN'],
    );
    expect(releases, hasLength(1));
    final original = await connection.query(
      'local_stock_movements',
      where: 'operation_id = ? AND type = ?',
      whereArgs: <Object?>['op-conflict', 'OUT'],
    );
    expect(original, hasLength(1));
  });

  test('keeps exact decimal precision for fractional quantities', () async {
    final local = LocalBusinessStore(database);
    final receipt = await local.recordSale(
      storeId: storeId,
      userId: userId,
      operationId: 'op-fraction',
      invoiceId: 'invoice-fraction',
      invoiceNumber: 'S-FRACTION',
      locationId: 'location-a',
      lines: <LocalSaleLine>[
        LocalSaleLine(
          id: 'line-fraction',
          productId: 'product-b',
          unitId: 'box',
          quantity: Fixed4.parse('0.3333'),
          unitPrice: '12.3456',
        ),
      ],
      paidAmount: Fixed4.parse('4.1148'),
    );

    // 0.3333 × 12.3456 = 4.1147... rounded to four places away from zero.
    expect(receipt.total, Fixed4.parse('4.1148'));
    final connection = await database.open();
    final stock = await connection.query(
      'local_stock',
      where: 'product_id = ?',
      whereArgs: <Object?>['product-b'],
    );
    // 0.3333 boxes × 1.5 pieces per box = 0.49995 → 0.5000 base units.
    expect(stock.single['quantity'], 20000 - 5000);
  });
}

Future<void> _seed(OfflineStore store) async {
  await store.applySnapshotRecords(
    storeId: 'store-a',
    tableName: 'products',
    records: <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'product-a',
        'store_id': 'store-a',
        'name': 'Dish soap',
        'barcode': '6130001234567',
        'primary_unit_id': 'pcs',
        'default_sale_price': '12.50',
        'is_active': true,
      },
      <String, dynamic>{
        'id': 'product-b',
        'store_id': 'store-a',
        'name': 'Boxed soap',
        'primary_unit_id': 'pcs',
        'default_sale_price': '12.3456',
        'is_active': true,
      },
    ],
  );
  await store.applySnapshotRecords(
    storeId: 'store-a',
    tableName: 'product_units',
    records: <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'unit-b-box',
        'product_id': 'product-b',
        'unit_id': 'box',
        'conversion_factor': '1.500000',
        'sale_price': '12.3456',
        'is_primary': false,
        'is_default': true,
      },
    ],
  );
  await store.applySnapshotRecords(
    storeId: 'store-a',
    tableName: 'locations',
    records: <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'location-a',
        'store_id': 'store-a',
        'code': 'main',
        'is_default': true,
        'is_active': true,
      },
    ],
  );
  await store.applySnapshotRecords(
    storeId: 'store-a',
    tableName: 'customers',
    records: <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'customer-a',
        'store_id': 'store-a',
        'code': 'C-1',
        'name': 'Shop',
        'is_active': true,
      },
    ],
  );
  await store.applySnapshotRecords(
    storeId: 'store-a',
    tableName: 'stock',
    records: <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'stock-a',
        'store_id': 'store-a',
        'product_id': 'product-a',
        'location_id': 'location-a',
        'quantity': '10',
        'reserved_quantity': '0',
      },
      <String, dynamic>{
        'id': 'stock-b',
        'store_id': 'store-a',
        'product_id': 'product-b',
        'location_id': 'location-a',
        'quantity': '2',
        'reserved_quantity': '0',
      },
    ],
  );
  await store.applySnapshotRecords(
    storeId: 'store-a',
    tableName: 'invoices',
    records: <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'invoice-1',
        'store_id': 'store-a',
        'invoice_number': 'S-1',
        'type': 'SALE',
        'invoice_date': '2026-12-01T10:00:00Z',
        'total_amount': '25',
        'paid_amount': '25',
        'remaining_amount': '0',
        'status': 'PAID',
        'created_by': 'seller-a',
      },
    ],
  );
  await store.applySnapshotRecords(
    storeId: 'store-a',
    tableName: 'invoice_items',
    records: <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'invoice-item-1',
        'invoice_id': 'invoice-1',
        'product_id': 'product-a',
        'quantity': '2',
        'quantity_unit_id': 'pcs',
        'unit_price': '12.50',
        'discount_amount': '0',
        'line_total': '25',
      },
    ],
  );
}
