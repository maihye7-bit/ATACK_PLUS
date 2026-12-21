import 'dart:io';

import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:atack_plus/l10n/app_localizations.dart';
import 'package:atack_plus/src/owner_business_module_page.dart';
import 'package:atack_plus/src/sync_operation_type.dart';
import 'package:flutter/foundation.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:material_ui/material_ui.dart'
    show
        AlertDialog,
        CircularProgressIndicator,
        DropdownButtonFormField,
        MaterialApp,
        TextField,
        TextFormField;

const _storeId = '123e4567-e89b-42d3-a456-426614174012';

void main() {
  late Directory temporaryDirectory;
  late AtackDatabase database;
  late OfflineStore store;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'atack-plus-owner-modules-',
    );
    database = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: p.join(temporaryDirectory.path, 'modules.db'),
    );
    await database.open();
    store = OfflineStore(database);
  });

  tearDown(() async {
    await database.close();
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  Future<void> pumpOwnerPage(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  }

  Future<void> pumpUntilPartyEditorCloses(WidgetTester tester) async {
    for (var attempt = 0; attempt < 200; attempt++) {
      // Advance the route transition as well as real asynchronous SQLite
      // work. A zero-duration pump leaves a popped dialog in its reverse
      // animation forever, even after the save has completed.
      await tester.pump(const Duration(milliseconds: 50));
      if (find.byType(AlertDialog).evaluate().isEmpty) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    throw TestFailure('Party editor did not finish its asynchronous save');
  }

  Future<void> pumpUntilDialogCloses(WidgetTester tester) async {
    for (var attempt = 0; attempt < 200; attempt++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.byType(AlertDialog).evaluate().isEmpty) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    throw TestFailure('Product dialog did not finish its asynchronous save');
  }

  Future<void> mountOwnerModule(
    WidgetTester tester,
    OwnerBusinessModule module, {
    OwnerModuleSnapshot? snapshot,
  }) async {
    final tableNames = switch (module) {
      OwnerBusinessModule.products => const [
        'products',
        'product_units',
        'categories',
        'brands',
        'stock',
      ],
      OwnerBusinessModule.inventory => const [
        'products',
        'locations',
        'stock',
        'stock_movements',
        'stock_adjustments',
        'stock_alerts',
        'inventory_batches',
        'stock_transfers',
        'stock_transfer_items',
        'stock_count_sessions',
        'stock_count_items',
      ],
      OwnerBusinessModule.customers => const [
        'customers',
        'invoices',
        'customer_ledgers',
        'customer_payments',
        'payment_allocations',
        'sales_returns',
      ],
      OwnerBusinessModule.purchases => const [
        'products',
        'locations',
        'suppliers',
        'purchases',
        'purchase_items',
        'purchase_returns',
        'purchase_return_items',
        'supplier_ledger',
        'supplier_payments',
        'purchase_receipts',
        'purchase_receipt_items',
        'purchase_closures',
        'purchase_closure_items',
        'purchase_amendments',
      ],
      OwnerBusinessModule.finance => const [
        'expenses',
        'revenues',
        'journal_entries',
        'general_ledger',
        'chart_of_accounts',
      ],
      _ => throw UnsupportedError('No test snapshot for $module'),
    };
    final initialSnapshot =
        snapshot ??
        (await tester.runAsync(
          () => store.ownerModuleSnapshot(
            storeId: _storeId,
            tableNames: tableNames,
          ),
        )) ??
        (throw StateError('SQLite snapshot read failed'));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: OwnerBusinessModulePage(
          module: module,
          storeId: _storeId,
          ownerUserId: 'owner-test',
          database: database,
          initialSnapshot: initialSnapshot,
        ),
      ),
    );
  }

  testWidgets('customer module opens a statement from stored ledger rows', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'customers',
        records: [
          {
            'id': 'customer-a',
            'store_id': _storeId,
            'name': 'عميل الجملة',
            'phone': '0550000000',
            'current_debt': '125.0000',
            'credit_balance': '0.0000',
          },
        ],
      );
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'customer_ledgers',
        records: [
          {
            'id': 'customer-ledger-a',
            'customer_id': 'customer-a',
            'type': 'SALE',
            'amount': '150.0000',
            'balance': '150.0000',
            'description': 'فاتورة بيع C-001',
            'reference_id': 'invoice-a',
            'created_at': '2026-12-05T10:00:00Z',
          },
          {
            'id': 'customer-ledger-b',
            'customer_id': 'customer-a',
            'type': 'PAYMENT',
            'amount': '-25.0000',
            'balance': '125.0000',
            'description': 'دفعة نقدية',
            'reference_id': 'payment-a',
            'created_at': '2026-12-06T10:00:00Z',
          },
        ],
      );
    });
    await mountOwnerModule(tester, OwnerBusinessModule.customers);
    await pumpOwnerPage(tester);

    expect(find.text('عميل الجملة'), findsOneWidget);
    await tester.tap(find.byKey(const Key('customer-statement-customer-a')));
    await tester.pumpAndSettle();

    expect(find.text('كشف حساب العميل — عميل الجملة'), findsOneWidget);
    expect(find.textContaining('فاتورة بيع C-001'), findsOneWidget);
    expect(find.textContaining('دفعة نقدية'), findsOneWidget);
    expect(find.textContaining('الرصيد: 125'), findsOneWidget);
  });

  testWidgets('supplier module searches suppliers and opens ledger statement', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'suppliers',
        records: [
          {
            'id': 'supplier-a',
            'store_id': _storeId,
            'name': 'مورد المنظفات',
            'phone': '0660000000',
            'current_debt': '80.0000',
          },
          {
            'id': 'supplier-b',
            'store_id': _storeId,
            'name': 'مورد آخر',
            'phone': '0770000000',
            'current_debt': '0.0000',
          },
        ],
      );
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'supplier_ledger',
        records: [
          {
            'id': 'supplier-ledger-a',
            'supplier_id': 'supplier-a',
            'type': 'PURCHASE',
            'amount': '100.0000',
            'balance': '100.0000',
            'description': 'شراء P-001',
            'reference_id': 'purchase-a',
            'created_at': '2026-12-05T10:00:00Z',
          },
          {
            'id': 'supplier-ledger-b',
            'supplier_id': 'supplier-a',
            'type': 'PAYMENT',
            'amount': '-20.0000',
            'balance': '80.0000',
            'description': 'دفعة للمورد',
            'reference_id': 'payment-b',
            'created_at': '2026-12-06T10:00:00Z',
          },
        ],
      );
    });
    await mountOwnerModule(tester, OwnerBusinessModule.purchases);
    await pumpOwnerPage(tester);

    expect(find.text('مورد المنظفات'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('owner-account-search')),
      '0660',
    );
    await tester.pumpAndSettle();
    expect(find.text('مورد المنظفات'), findsOneWidget);
    expect(find.text('مورد آخر'), findsNothing);

    await tester.tap(find.byKey(const Key('supplier-statement-supplier-a')));
    await tester.pumpAndSettle();
    expect(find.text('كشف حساب المورد — مورد المنظفات'), findsOneWidget);
    expect(find.textContaining('شراء P-001'), findsOneWidget);
    expect(find.textContaining('دفعة للمورد'), findsOneWidget);
    expect(find.textContaining('الرصيد: 80'), findsOneWidget);
  });

  testWidgets('products module reads product and stock data from SQLite', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'products',
        records: [
          {
            'id': '123e4567-e89b-42d3-a456-426614174020',
            'store_id': _storeId,
            'name': 'Coffee',
            'barcode': '123456',
            'category_id': '123e4567-e89b-42d3-a456-426614174021',
            'default_sale_price': 12.5,
            'is_active': true,
          },
        ],
      );
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'categories',
        records: [
          {
            'id': '123e4567-e89b-42d3-a456-426614174021',
            'store_id': _storeId,
            'name': 'Drinks',
          },
        ],
      );
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'stock',
        records: [
          {
            'id': '123e4567-e89b-42d3-a456-426614174022',
            'product_id': '123e4567-e89b-42d3-a456-426614174020',
            'location_id': 'main',
            'quantity': 4,
            'reserved_quantity': '0.5000',
          },
        ],
      );
    });
    final initialSnapshot = await tester.runAsync(
      () => store.ownerModuleSnapshot(
        storeId: _storeId,
        tableNames: const [
          'products',
          'product_units',
          'categories',
          'brands',
          'stock',
        ],
      ),
    );
    await mountOwnerModule(
      tester,
      OwnerBusinessModule.products,
      snapshot: initialSnapshot,
    );
    await pumpOwnerPage(tester);

    expect(find.text('Coffee'), findsOneWidget);
    expect(find.textContaining('التصنيف: Drinks'), findsOneWidget);
    expect(find.textContaining('المخزون: 4'), findsOneWidget);
  });

  testWidgets('product creation is saved locally through the generic Outbox', (
    tester,
  ) async {
    await mountOwnerModule(tester, OwnerBusinessModule.products);
    await pumpOwnerPage(tester);
    await tester.tap(find.text('إضافة منتج دون اتصال'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('product-name-field')),
      'Coffee',
    );
    await tester.enterText(
      find.byKey(const Key('product-sale-price-field')),
      '45.6700',
    );
    final unitDropdown = find.byType(DropdownButtonFormField<String>);
    await tester.tap(unitDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('كيلو (kg)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ محلي'));
    await pumpUntilDialogCloses(tester);

    final operations = (await tester.runAsync(
      () => store.pendingOperations(_storeId),
    ))!;
    expect(operations, hasLength(2));
    expect(operations.first.operationType.storageValue, 'PRODUCT_CREATE');
    expect(operations.first.payload['name'], 'Coffee');
    expect(operations.first.payload['primary_unit_id'], 'kg');
    expect(operations.first.payload, isNot(contains('default_sale_price')));
    expect(operations.last.operationType, SyncOperationType.productPriceUpdate);
    expect(operations.last.payload['expected_default_sale_price'], '0.0000');
    expect(operations.last.payload['default_sale_price'], '45.6700');
    final localProduct = (await tester.runAsync(
      () => store.records(storeId: _storeId, tableName: 'products'),
    ))!.single;
    expect(localProduct['default_sale_price'], '45.6700');
  });

  testWidgets('product base price changes are queued as a separate RPC', (
    tester,
  ) async {
    const productId = '123e4567-e89b-42d3-a456-426614174030';
    await tester.runAsync(
      () => store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'products',
        records: [
          {
            'id': productId,
            'store_id': _storeId,
            'name': 'Coffee',
            'default_sale_price': '10.0000',
            'is_active': true,
          },
        ],
      ),
    );
    await mountOwnerModule(tester, OwnerBusinessModule.products);
    await pumpOwnerPage(tester);
    await tester.tap(find.byTooltip('تعديل السعر الأساسي'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('product-base-price-field')),
      '12.5000',
    );
    await tester.tap(find.text('حفظ محلي'));
    await pumpUntilDialogCloses(tester);

    final operation = (await tester.runAsync(
      () => store.pendingOperations(_storeId),
    ))!.single;
    expect(operation.operationType.rpcName, 'process_product_price_update');
    expect(operation.payload['expected_default_sale_price'], '10.0000');
    expect(operation.payload['default_sale_price'], '12.5000');
  });

  testWidgets('owner queues a secondary product unit with expected values', (
    tester,
  ) async {
    const productId = '123e4567-e89b-42d3-a456-426614174032';
    await tester.runAsync(
      () => store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'products',
        records: [
          {
            'id': productId,
            'store_id': _storeId,
            'name': 'Coffee',
            'primary_unit_id': 'pcs',
            'default_sale_price': '10.0000',
            'is_active': true,
          },
        ],
      ),
    );
    await mountOwnerModule(tester, OwnerBusinessModule.products);
    await pumpOwnerPage(tester);
    await tester.tap(find.byTooltip('إدارة وحدات البيع والشراء'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة وحدة'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('كيلو (kg)'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '12');
    await tester.enterText(fields.at(1), '115.5000');
    await tester.enterText(fields.at(2), '80.2500');
    await tester.tap(find.text('حفظ محلي'));
    await tester.pumpAndSettle();

    final operation = (await tester.runAsync(
      () => store.pendingOperations(_storeId),
    ))!.single;
    expect(operation.operationType, SyncOperationType.productUnitUpsert);
    expect(operation.operationType.rpcName, 'process_product_unit_upsert');
    expect(operation.payload['product_id'], productId);
    expect(operation.payload['unit_id'], 'kg');
    expect(operation.payload['expected_exists'], isFalse);
    expect(operation.payload['conversion_factor'], '12.000000');
    expect(operation.payload['sale_price'], '115.5000');
    expect(operation.payload['purchase_price'], '80.2500');
    expect(
      await tester.runAsync(
        () => store.records(storeId: _storeId, tableName: 'product_units'),
      ),
      isEmpty,
    );
  });

  testWidgets('inventory availability subtracts reserved stock exactly', (
    tester,
  ) async {
    await tester.runAsync(
      () => store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'stock',
        records: [
          {
            'id': '123e4567-e89b-42d3-a456-426614174022',
            'product_id': '123e4567-e89b-42d3-a456-426614174020',
            'location_id': 'main',
            'quantity': '4.0000',
            'reserved_quantity': '0.5000',
          },
        ],
      ),
    );

    await mountOwnerModule(tester, OwnerBusinessModule.inventory);
    await pumpOwnerPage(tester);

    expect(find.textContaining('المتاح: 3.5'), findsOneWidget);
    expect(find.textContaining('المحجوز: 0.5'), findsOneWidget);
  });

  testWidgets('owner creates a customer through the offline Outbox', (
    tester,
  ) async {
    await mountOwnerModule(tester, OwnerBusinessModule.customers);
    await pumpOwnerPage(tester);

    await tester.tap(find.text('إضافة عميل دون اتصال'));
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(fields.at(0), 'C-100');
    await tester.enterText(fields.at(1), 'عميل جديد');
    await tester.enterText(fields.at(2), '0551234567');
    await tester.tap(find.text('حفظ محلي'));
    await pumpUntilPartyEditorCloses(tester);

    final operation = (await tester.runAsync(
      () => store.pendingOperations(_storeId),
    ))!.single;
    expect(operation.operationType, SyncOperationType.customerCreate);
    expect(operation.payload['code'], 'C-100');
    expect(operation.payload['name'], 'عميل جديد');
    final customers = (await tester.runAsync(
      () => store.records(storeId: _storeId, tableName: 'customers'),
    ))!;
    expect(customers.single['name'], 'عميل جديد');
  });

  testWidgets('owner creates a supplier through the offline Outbox', (
    tester,
  ) async {
    await mountOwnerModule(tester, OwnerBusinessModule.purchases);
    await pumpOwnerPage(tester);

    await tester.tap(find.text('إضافة مورد دون اتصال'));
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(fields.at(0), 'S-100');
    await tester.enterText(fields.at(1), 'مورد جديد');
    await tester.enterText(fields.at(2), '0661234567');
    await tester.tap(find.text('حفظ محلي'));
    await pumpUntilPartyEditorCloses(tester);

    final operation = (await tester.runAsync(
      () => store.pendingOperations(_storeId),
    ))!.single;
    expect(operation.operationType, SyncOperationType.supplierCreate);
    expect(operation.payload['code'], 'S-100');
    expect(operation.payload['name'], 'مورد جديد');
    final suppliers = (await tester.runAsync(
      () => store.records(storeId: _storeId, tableName: 'suppliers'),
    ))!;
    expect(suppliers.single['name'], 'مورد جديد');
  });

  testWidgets('owner edits customer metadata through the offline Outbox', (
    tester,
  ) async {
    await tester.runAsync(
      () => store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'customers',
        records: [
          {
            'id': 'customer-edit-a',
            'store_id': _storeId,
            'code': 'C-OLD',
            'name': 'الاسم القديم',
            'phone': '0550000000',
            'current_debt': '0.0000',
            'credit_balance': '0.0000',
            'is_active': true,
          },
        ],
      ),
    );
    await mountOwnerModule(tester, OwnerBusinessModule.customers);
    await pumpOwnerPage(tester);

    await tester.tap(find.byKey(const Key('customer-edit-customer-edit-a')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextFormField),
          )
          .at(1),
      'الاسم الجديد',
    );
    await tester.tap(find.text('حفظ محلي'));
    await pumpUntilPartyEditorCloses(tester);

    final operation = (await tester.runAsync(
      () => store.pendingOperations(_storeId),
    ))!.single;
    expect(operation.operationType, SyncOperationType.customerUpdate);
    expect(operation.payload['name'], 'الاسم الجديد');
    final customers = (await tester.runAsync(
      () => store.records(storeId: _storeId, tableName: 'customers'),
    ))!;
    expect(customers.single['name'], 'الاسم الجديد');
  });

  testWidgets(
    'editing only the phone keeps the stored customer address, city and tax number',
    (tester) async {
      await tester.runAsync(
        () => store.applySnapshotRecords(
          storeId: _storeId,
          tableName: 'customers',
          records: [
            {
              'id': 'customer-partial-a',
              'store_id': _storeId,
              'code': 'C-PART',
              'name': 'عميل',
              'phone': '0550000000',
              'address': 'شارع 1',
              'city': 'الجزائر',
              'tax_number': '1234567890',
              'current_debt': '0.0000',
              'credit_balance': '0.0000',
              'is_active': true,
            },
          ],
        ),
      );
      await mountOwnerModule(tester, OwnerBusinessModule.customers);
      await pumpOwnerPage(tester);

      await tester.tap(
        find.byKey(const Key('customer-edit-customer-partial-a')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextFormField),
            )
            .at(2),
        '0661111111',
      );
      await tester.tap(find.text('حفظ محلي'));
      await pumpUntilPartyEditorCloses(tester);

      final operation = (await tester.runAsync(
        () => store.pendingOperations(_storeId),
      ))!.single;
      expect(operation.operationType, SyncOperationType.customerUpdate);
      expect(operation.payload['phone'], '0661111111');
      expect(operation.payload.containsKey('address'), isFalse);
      expect(operation.payload.containsKey('city'), isFalse);
      expect(operation.payload.containsKey('tax_number'), isFalse);

      final customer = (await tester.runAsync(
        () => store.records(storeId: _storeId, tableName: 'customers'),
      ))!.single;
      expect(customer['phone'], '0661111111');
      expect(customer['address'], 'شارع 1');
      expect(customer['city'], 'الجزائر');
      expect(customer['tax_number'], '1234567890');
    },
  );

  testWidgets('owner edits supplier metadata through the offline Outbox', (
    tester,
  ) async {
    await tester.runAsync(
      () => store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'suppliers',
        records: [
          {
            'id': 'supplier-edit-a',
            'store_id': _storeId,
            'code': 'S-OLD',
            'name': 'المورد القديم',
            'phone': '0660000000',
            'current_debt': '0.0000',
            'credit_balance': '0.0000',
            'is_active': true,
          },
        ],
      ),
    );
    await mountOwnerModule(tester, OwnerBusinessModule.purchases);
    await pumpOwnerPage(tester);

    await tester.tap(find.byKey(const Key('supplier-edit-supplier-edit-a')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextFormField),
          )
          .at(1),
      'المورد الجديد',
    );
    await tester.tap(find.text('حفظ محلي'));
    await pumpUntilPartyEditorCloses(tester);

    final operation = (await tester.runAsync(
      () => store.pendingOperations(_storeId),
    ))!.single;
    expect(operation.operationType, SyncOperationType.supplierUpdate);
    expect(operation.payload['name'], 'المورد الجديد');
    final suppliers = (await tester.runAsync(
      () => store.records(storeId: _storeId, tableName: 'suppliers'),
    ))!;
    expect(suppliers.single['name'], 'المورد الجديد');
  });

  testWidgets('finance module offers chart accounts for expense and payment', (
    tester,
  ) async {
    await tester.runAsync(
      () => store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'chart_of_accounts',
        records: [
          {
            'id': '123e4567-e89b-42d3-a456-426614174061',
            'store_id': _storeId,
            'account_code': '6000',
            'account_name': 'Operating Expenses',
            'account_type': 'EXPENSE',
            'is_active': true,
          },
          {
            'id': '123e4567-e89b-42d3-a456-426614174062',
            'store_id': _storeId,
            'account_code': '1000',
            'account_name': 'Cash',
            'account_type': 'CURRENT_ASSET',
            'is_active': true,
          },
          {
            'id': '123e4567-e89b-42d3-a456-426614174063',
            'store_id': _storeId,
            'account_code': '6099',
            'account_name': 'Utilities',
            'account_type': 'EXPENSE',
            'parent_id': '123e4567-e89b-42d3-a456-426614174061',
            'is_active': true,
          },
          {
            'id': '123e4567-e89b-42d3-a456-426614174064',
            'store_id': _storeId,
            'account_code': '1001',
            'account_name': 'Front desk cash',
            'account_type': 'CURRENT_ASSET',
            'parent_id': '123e4567-e89b-42d3-a456-426614174062',
            'is_active': true,
          },
        ],
      ),
    );
    await mountOwnerModule(tester, OwnerBusinessModule.finance);
    await pumpOwnerPage(tester);
    await tester.tap(find.text('تسجيل مصروف دون اتصال'));
    await tester.pumpAndSettle();
    expect(find.text('6000 · Operating Expenses'), findsOneWidget);
    expect(find.text('1000 · Cash'), findsOneWidget);
    final accountDropdowns = find.byType(DropdownButtonFormField<String>);
    await tester.tap(accountDropdowns.at(0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('6099 · Utilities').last);
    await tester.pumpAndSettle();
    await tester.tap(accountDropdowns.at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1001 · Front desk cash').last);
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Utilities');
    await tester.enterText(fields.at(2), '4.5000');
    await tester.tap(find.text('حفظ محلي'));
    await tester.pumpAndSettle();

    final operation = (await tester.runAsync(
      () => store.pendingOperations(_storeId),
    ))!.single;
    expect(operation.operationType.storageValue, 'EXPENSE_CREATE');
    expect(
      operation.payload['expense_account_id'],
      '123e4567-e89b-42d3-a456-426614174063',
    );
    expect(
      operation.payload['payment_account_id'],
      '123e4567-e89b-42d3-a456-426614174064',
    );
    final journalEntries = (await tester.runAsync(
      () => store.records(storeId: _storeId, tableName: 'journal_entries'),
    ))!;
    expect(journalEntries, isEmpty);
  });

  testWidgets('finance module queues a manually selected revenue entry', (
    tester,
  ) async {
    await tester.runAsync(
      () => store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'chart_of_accounts',
        records: [
          {
            'id': '123e4567-e89b-42d3-a456-426614174071',
            'store_id': _storeId,
            'account_code': '4000',
            'account_name': 'Sales Revenue',
            'account_type': 'REVENUE',
            'is_active': true,
          },
          {
            'id': '123e4567-e89b-42d3-a456-426614174072',
            'store_id': _storeId,
            'account_code': '1000',
            'account_name': 'Cash',
            'account_type': 'CURRENT_ASSET',
            'is_active': true,
          },
        ],
      ),
    );
    await mountOwnerModule(tester, OwnerBusinessModule.finance);
    await pumpOwnerPage(tester);
    await tester.tap(find.text('تسجيل إيراد آخر دون اتصال'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Other income');
    await tester.enterText(fields.at(2), '8.2500');
    await tester.tap(find.text('حفظ محلي'));
    await tester.pumpAndSettle();

    final operation = (await tester.runAsync(
      () => store.pendingOperations(_storeId),
    ))!.single;
    expect(operation.operationType, SyncOperationType.revenueCreate);
    expect(
      operation.payload['revenue_account_id'],
      '123e4567-e89b-42d3-a456-426614174071',
    );
    expect(
      operation.payload['payment_account_id'],
      '123e4567-e89b-42d3-a456-426614174072',
    );
    final journalEntries = (await tester.runAsync(
      () => store.records(storeId: _storeId, tableName: 'journal_entries'),
    ))!;
    expect(journalEntries, isEmpty);
  });

  testWidgets('finance totals use exact fixed-point arithmetic on local data', (
    tester,
  ) async {
    await tester.runAsync(
      () => store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'expenses',
        records: [
          {
            'id': '123e4567-e89b-42d3-a456-426614174030',
            'store_id': _storeId,
            'category': 'Utilities',
            'amount': 0.1,
          },
          {
            'id': '123e4567-e89b-42d3-a456-426614174031',
            'store_id': _storeId,
            'category': 'Utilities',
            'amount': 0.2,
          },
        ],
      ),
    );

    await mountOwnerModule(tester, OwnerBusinessModule.finance);
    await pumpOwnerPage(tester);

    expect(find.text('0.3'), findsOneWidget);
  });
  testWidgets('partial inventory count allows selecting multiple products', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'products',
        records: [
          {
            'id': '123e4567-e89b-42d3-a456-426614174031',
            'store_id': _storeId,
            'name': 'منظف أرضيات',
            'primary_unit_id': 'liter',
            'is_active': true,
          },
          {
            'id': '123e4567-e89b-42d3-a456-426614174032',
            'store_id': _storeId,
            'name': 'سائل جلي',
            'primary_unit_id': 'liter',
            'is_active': true,
          },
        ],
      );
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'locations',
        records: [
          {
            'id': '123e4567-e89b-42d3-a456-426614174033',
            'name': 'المستودع الرئيسي',
            'is_default': true,
          },
        ],
      );
    });
    await mountOwnerModule(tester, OwnerBusinessModule.inventory);
    await pumpOwnerPage(tester);

    await tester.tap(find.text('بدء جرد'));
    await tester.pumpAndSettle();
    final countModeDropdown = find
        .byType(DropdownButtonFormField<String>)
        .at(1);
    await tester.tap(countModeDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('جرد جزئي'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        const Key(
          'inventory-count-product-123e4567-e89b-42d3-a456-426614174031',
        ),
      ),
    );
    await tester.tap(
      find.byKey(
        const Key(
          'inventory-count-product-123e4567-e89b-42d3-a456-426614174032',
        ),
      ),
    );
    // The count workflow requires a reason before it can be queued.
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'جرد دوري',
    );
    await tester.tap(find.text('حفظ محلي'));
    await tester.pumpAndSettle();

    final operations = await tester.runAsync(
      () => store.pendingOperations(_storeId),
    );
    final countOperation = operations!.single;
    expect(
      countOperation.operationType,
      SyncOperationType.inventoryCountCreate,
    );
    expect((countOperation.payload['product_ids'] as List).toSet(), {
      '123e4567-e89b-42d3-a456-426614174031',
      '123e4567-e89b-42d3-a456-426614174032',
    });
  });

  testWidgets(
    'purchase details show accepted rejected closed and returned quantities',
    (tester) async {
      await tester.runAsync(() async {
        await store.applySnapshotRecords(
          storeId: _storeId,
          tableName: 'products',
          records: [
            {
              'id': 'product-a',
              'store_id': _storeId,
              'name': 'منظف متعدد الاستعمالات',
              'is_active': true,
            },
          ],
        );
        await store.applySnapshotRecords(
          storeId: _storeId,
          tableName: 'suppliers',
          records: [
            {
              'id': 'supplier-a',
              'store_id': _storeId,
              'name': 'المورد الرئيسي',
              'current_debt': '0.0000',
            },
          ],
        );
        await store.applySnapshotRecords(
          storeId: _storeId,
          tableName: 'purchases',
          records: [
            {
              'id': 'purchase-a',
              'store_id': _storeId,
              'purchase_number': 'PO-TEST-01',
              'supplier_id': 'supplier-a',
              'total_amount': '100.0000',
              'remaining_amount': '20.0000',
              'status': 'PARTIALLY_RECEIVED',
            },
          ],
        );
        await store.applySnapshotRecords(
          storeId: _storeId,
          tableName: 'purchase_items',
          records: [
            {
              'id': 'purchase-item-a',
              'purchase_id': 'purchase-a',
              'product_id': 'product-a',
              'quantity': '10.0000',
              'unit_price': '10.0000',
            },
          ],
        );
        await store.applySnapshotRecords(
          storeId: _storeId,
          tableName: 'purchase_receipts',
          records: [
            {
              'id': 'receipt-a',
              'store_id': _storeId,
              'purchase_id': 'purchase-a',
              'receipt_number': 'RC-01',
            },
          ],
        );
        await store.applySnapshotRecords(
          storeId: _storeId,
          tableName: 'purchase_receipt_items',
          records: [
            {
              'id': 'receipt-item-a',
              'store_id': _storeId,
              'receipt_id': 'receipt-a',
              'purchase_item_id': 'purchase-item-a',
              'accepted_quantity': '6.0000',
              'rejected_quantity': '2.0000',
            },
          ],
        );
        await store.applySnapshotRecords(
          storeId: _storeId,
          tableName: 'purchase_closures',
          records: [
            {
              'id': 'closure-a',
              'store_id': _storeId,
              'purchase_id': 'purchase-a',
              'reason': 'المتبقي غير متاح',
            },
          ],
        );
        await store.applySnapshotRecords(
          storeId: _storeId,
          tableName: 'purchase_closure_items',
          records: [
            {
              'id': 'closure-item-a',
              'store_id': _storeId,
              'closure_id': 'closure-a',
              'purchase_item_id': 'purchase-item-a',
              'quantity': '2.0000',
              'reason': 'نفد لدى المورد',
            },
          ],
        );
        await store.applySnapshotRecords(
          storeId: _storeId,
          tableName: 'purchase_returns',
          records: [
            {
              'id': 'return-a',
              'store_id': _storeId,
              'return_number': 'RET-01',
              'original_purchase_id': 'purchase-a',
              'total_amount': '10.0000',
            },
          ],
        );
        await store.applySnapshotRecords(
          storeId: _storeId,
          tableName: 'purchase_return_items',
          records: [
            {
              'id': 'return-item-a',
              'return_id': 'return-a',
              'product_id': 'product-a',
              'quantity': '1.0000',
              'line_total': '10.0000',
            },
          ],
        );
      });

      await mountOwnerModule(tester, OwnerBusinessModule.purchases);
      await pumpOwnerPage(tester);
      expect(find.text('PO-TEST-01'), findsOneWidget);
      await tester.tap(
        find.byKey(const Key('owner-purchase-details-purchase-a')),
      );
      await tester.pumpAndSettle();

      expect(find.text('منظف متعدد الاستعمالات'), findsOneWidget);
      expect(find.textContaining('المقبول: 6'), findsOneWidget);
      expect(find.textContaining('المرفوض: 2'), findsOneWidget);
      expect(find.textContaining('المغلق: 2'), findsOneWidget);
      expect(find.textContaining('إغلاقات المتبقي: 1'), findsOneWidget);
      expect(find.textContaining('مرتجعات المشتريات: 1'), findsOneWidget);
      expect(find.textContaining('10'), findsWidgets);
    },
  );
}
