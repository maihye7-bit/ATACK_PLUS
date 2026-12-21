import 'dart:io';

import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:atack_plus/src/seller_business_page.dart';
import 'package:atack_plus/src/sync_operation_type.dart';
import 'package:flutter/foundation.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart' show Locale, SizedBox;
import 'package:atack_plus/l10n/app_localizations.dart';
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
          'barcode': '6130001234567',
          'primary_unit_id': 'pcs',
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
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ar'),
          home: SellerBusinessPage(
            storeId: 'store-a',
            userId: 'seller-a',
            database: database,
          ),
        ),
      );
      await waitForSellerPageData(tester);

      await pumpUntilFound(tester, find.text('فواتير بانتظار المزامنة: 0'));
      await tester.tap(find.text('إنشاء فاتورة بيع دون اتصال'));
      await finishRouteAnimation(tester);
      expect(find.text('فاتورة بيع جديدة'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('seller-product-search')),
        'Dish soap',
      );
      await tester.pump();
      expect(find.text('سعر البيع المعتمد: 12.5 دج'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('seller-product-search')),
        '6130001234567',
      );
      await tester.pump();
      expect(find.text('سعر البيع المعتمد: 12.5 دج'), findsOneWidget);

      await tester.tap(find.byTooltip('إضافة الصنف'));
      await tester.pump();
      expect(find.textContaining('1 × 12.5'), findsOneWidget);
      await tester.tap(find.text('حفظ محلي'));
      await finishRouteAnimation(tester);
      final savedState = await tester.runAsync(() async {
        final pending = await store.pendingOperations('store-a');
        final pendingCount = await store.countOperations('store-a', 'PENDING');
        final rows = await (await database.open()).query(
          'sync_outbox',
          where: 'store_id = ?',
          whereArgs: <Object?>['store-a'],
        );
        return (pending, pendingCount, rows);
      });
      await tester.pump();
      if (savedState == null) {
        fail('Could not read the saved sale from SQLite.');
      }
      final saved = savedState.$1;
      expect(saved, hasLength(1));
      final operation = saved.single;
      final invoiceId = operation.entityId;
      final item = (operation.payload['items']! as List).single;
      expect(operation.operationType, SyncOperationType.saleInvoice);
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
      expect(item['expected_available_quantity'], '10.0000');
      expect(savedState.$2, 1);
      expect(savedState.$3, hasLength(1));

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();
      await tester.runAsync(database.close);

      database = AtackDatabase(
        dbFactory: databaseFactoryFfi,
        databasePath: p.join(temporaryDirectory.path, 'offline.db'),
      );
      await tester.runAsync(database.open);
      store = OfflineStore(database);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ar'),
          home: SellerBusinessPage(
            storeId: 'store-a',
            userId: 'seller-a',
            database: database,
          ),
        ),
      );
      await waitForSellerPageData(tester);

      await pumpUntilFound(tester, find.text('فواتير بانتظار المزامنة: 1'));
      final restoredState = await tester.runAsync(() async {
        final pending = await store.pendingOperations('store-a');
        final pendingCount = await store.countOperations('store-a', 'PENDING');
        final rows = await (await database.open()).query(
          'sync_outbox',
          where: 'store_id = ?',
          whereArgs: <Object?>['store-a'],
        );
        return (pending, pendingCount, rows);
      });
      if (restoredState == null) {
        fail('Could not restore the saved sale from SQLite.');
      }
      final restored = restoredState.$1;
      expect(restored, hasLength(1));
      expect(restored.single.operationId, operation.operationId);
      expect(restored.single.entityId, invoiceId);
      expect(restored.single.payload, operation.payload);
      expect(restored.single.attemptCount, 0);
      expect(restoredState.$2, 1);
      expect(restoredState.$3, hasLength(1));
    },
  );

  testWidgets('seller can add an offline sale line by scanned barcode', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ar'),
        home: SellerBusinessPage(
          storeId: 'store-a',
          userId: 'seller-a',
          database: database,
        ),
      ),
    );
    await waitForSellerPageData(tester);
    await pumpUntilFound(tester, find.text('إنشاء فاتورة بيع دون اتصال'));
    await tester.tap(find.text('إنشاء فاتورة بيع دون اتصال'));
    await finishRouteAnimation(tester);

    final barcodeField = find.byKey(const Key('seller-product-search'));
    await tester.enterText(barcodeField, 'unknown-code');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(
      find.text('الباركود غير موجود في بيانات المتجر المحلية.'),
      findsOneWidget,
    );
    expect(
      await tester.runAsync(() => store.pendingOperations('store-a')),
      isEmpty,
    );

    await tester.enterText(barcodeField, '6130001234567');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(find.text('Dish soap'), findsOneWidget);
    expect(find.textContaining('1 × 12.5'), findsOneWidget);
    await tester.tap(find.text('حفظ محلي'));
    await finishRouteAnimation(tester);

    final pending = await tester.runAsync(
      () => store.pendingOperations('store-a'),
    );
    expect(pending, hasLength(1));
    final operation = pending!.single;
    expect(operation.operationType, SyncOperationType.saleInvoice);
    final item = (operation.payload['items']! as List).single;
    expect((item as Map<String, dynamic>)['product_id'], 'product-a');
    expect(item['unit_id'], 'pcs');
    expect(item['unit_price'], '12.50');
  });
}
