import 'dart:developer' as developer;
import 'dart:io';

import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:atack_plus/src/seller_business_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart' show SizedBox;
import 'package:material_ui/material_ui.dart' show MaterialApp;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory temporaryDirectory;
  late AtackDatabase database;
  late OfflineStore store;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'atack-plus-seller-sale-',
    );
    database = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: p.join(temporaryDirectory.path, 'offline.db'),
    );
    await database.open();
    store = OfflineStore(database);
    await store.applySnapshotRecords(
      storeId: 'store-a',
      tableName: 'products',
      records: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'product-a',
          'store_id': 'store-a',
          'name': 'Dish soap',
          'primary_unit_id': 'piece',
          'default_sale_price': '12.50',
          'is_active': true,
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
      ],
    );
  });

  tearDown(() async {
    await database.close();
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  Future<void> waitForSellerPageData(WidgetTester tester) async {
    developer.log('waitForSellerPageData:start');
    await tester.runAsync(() async {
      for (final tableName in <String>[
        'products',
        'product_units',
        'customers',
        'stock',
        'locations',
        'invoices',
        'invoice_items',
        'sales_returns',
        'return_items',
      ]) {
        await store.records(storeId: 'store-a', tableName: tableName);
      }
      await store.pendingOperations('store-a');
    });
    await tester.pump();
    developer.log('waitForSellerPageData:done');
  }

  Future<void> finishRouteAnimation(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> pumpUntilFound(WidgetTester tester, Finder finder) async {
    for (var attempt = 0; attempt < 40; attempt++) {
      if (finder.evaluate().isNotEmpty) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(finder, findsOneWidget);
  }

  testWidgets(
    'seller creates an offline sale and restores its pending invoice after SQLite restart',
    (tester) async {
      developer.log('sellerFlow:mount');
      await tester.pumpWidget(
        MaterialApp(
          home: SellerBusinessPage(
            storeId: 'store-a',
            userId: 'seller-a',
            database: database,
          ),
        ),
      );
      await waitForSellerPageData(tester);

      developer.log('sellerFlow:loaded');
      await pumpUntilFound(tester, find.text('فواتير بانتظار المزامنة: 0'));
      developer.log('sellerFlow:initial-pending-state');
      await tester.tap(find.text('إنشاء فاتورة بيع دون اتصال'));
      await finishRouteAnimation(tester);
      developer.log('sellerFlow:dialog-open');
      expect(find.text('فاتورة بيع جديدة'), findsOneWidget);

      await tester.tap(find.byTooltip('إضافة الصنف'));
      await tester.pump();
      developer.log('sellerFlow:line-added');
      expect(find.textContaining('1.0000 × 12.50'), findsOneWidget);
      await tester.tap(find.text('حفظ محلياً'));
      await tester.pump();
      developer.log('sellerFlow:save-tapped');
      final saved = await tester.runAsync(
        () => store.pendingOperations('store-a'),
      );
      developer.log('sellerFlow:pending-read');
      await pumpUntilFound(tester, find.text('فواتير بانتظار المزامنة: 1'));
      if (saved == null) fail('Could not read the saved sale from SQLite.');
      expect(saved, hasLength(1));
      final operation = saved.single;
      final invoiceId = operation.entityId;
      final item = (operation.payload['items']! as List).single;
      expect(operation.operationType, 'SALE_INVOICE');
      expect(operation.userId, 'seller-a');
      expect(operation.attemptCount, 0);
      expect(operation.payload['id'], invoiceId);
      expect(operation.payload['invoice_number'], startsWith('S-'));
      expect(operation.payload['location_id'], 'location-a');
      expect(operation.payload['paid_amount'], '12.5000');
      expect(item, isA<Map<String, dynamic>>());
      expect((item as Map<String, dynamic>)['product_id'], 'product-a');
      expect(item['quantity'], '1.0000');
      expect(item['unit_price'], '12.50');
      expect(await store.countOperations('store-a', 'PENDING'), 1);
      final savedRows = await (await database.open()).query(
        'sync_outbox',
        where: 'store_id = ?',
        whereArgs: <Object?>['store-a'],
      );
      expect(savedRows, hasLength(1));

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();
      developer.log('sellerFlow:page-disposed');
      await database.close();
      developer.log('sellerFlow:database-closed');

      database = AtackDatabase(
        dbFactory: databaseFactoryFfi,
        databasePath: p.join(temporaryDirectory.path, 'offline.db'),
      );
      await database.open();
      store = OfflineStore(database);
      developer.log('sellerFlow:database-reopened');
      await tester.pumpWidget(
        MaterialApp(
          home: SellerBusinessPage(
            storeId: 'store-a',
            userId: 'seller-a',
            database: database,
          ),
        ),
      );
      await waitForSellerPageData(tester);
      developer.log('sellerFlow:reopened-page-loaded');

      await pumpUntilFound(tester, find.text('فواتير بانتظار المزامنة: 1'));
      final restored = await store.pendingOperations('store-a');
      expect(restored, hasLength(1));
      expect(restored.single.operationId, operation.operationId);
      expect(restored.single.entityId, invoiceId);
      expect(restored.single.payload, operation.payload);
      expect(restored.single.attemptCount, 0);
      expect(await store.countOperations('store-a', 'PENDING'), 1);
      final restoredRows = await (await database.open()).query(
        'sync_outbox',
        where: 'store_id = ?',
        whereArgs: <Object?>['store-a'],
      );
      expect(restoredRows, hasLength(1));
    },
  );
}
