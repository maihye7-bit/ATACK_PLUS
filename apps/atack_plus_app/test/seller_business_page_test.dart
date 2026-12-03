import 'dart:io';

import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:atack_plus/src/seller_business_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  const storeId = 'store-a';
  const userId = 'seller-a';
  const productId = 'product-a';
  const locationId = 'location-a';

  late Directory temporaryDirectory;
  late AtackDatabase database;
  late OfflineStore store;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    await _trace('fixture start');
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'atack-plus-offline-sale-',
    );
    database = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: p.join(temporaryDirectory.path, 'offline.db'),
    );
    await database.open();
    store = OfflineStore(database);
    await store.applySnapshotRecords(
      storeId: storeId,
      tableName: 'products',
      records: [
        {
          'id': productId,
          'store_id': storeId,
          'name': 'Soap',
          'primary_unit_id': 'piece',
          'default_sale_price': '12.5',
          'is_active': true,
        },
      ],
    );
    await store.applySnapshotRecords(
      storeId: storeId,
      tableName: 'locations',
      records: [
        {
          'id': locationId,
          'store_id': storeId,
          'code': 'main',
          'name': 'Main',
          'is_default': true,
          'is_active': true,
        },
      ],
    );
    await store.applySnapshotRecords(
      storeId: storeId,
      tableName: 'stock',
      records: [
        {
          'id': 'stock-a',
          'product_id': productId,
          'location_id': locationId,
          'quantity': '5',
          'reserved_quantity': '0',
        },
      ],
    );
    await _trace('fixture ready');
  });

  tearDown(() async {
    await database.close();
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  testWidgets('sale is queued offline and survives reopening SQLite', (
    tester,
  ) async {
    await _trace('pump widget');
    await tester.pumpWidget(
      MaterialApp(
        home: SellerBusinessPage(
          storeId: storeId,
          userId: userId,
          database: database,
        ),
      ),
    );
    await _trace('wait for sale button');
    await _waitForSaleButton(tester);
    await _trace('open dialog');
    await tester.tap(find.text('إنشاء فاتورة بيع دون اتصال'));
    await tester.pumpAndSettle();
    await _trace('dialog opened');
    await tester.tap(find.byTooltip('إضافة الصنف'));
    await tester.pumpAndSettle();
    await _trace('item added');
    await tester.tap(find.text('حفظ محلياً'));
    await tester.pump();
    await _trace('save tapped');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pump();

    await _trace('read pending operations');
    var pending = await store.pendingOperations(storeId);
    await _trace('pending operations read');
    expect(pending, hasLength(1));
    expect(pending.single.userId, userId);
    expect(pending.single.operationType, 'SALE_INVOICE');
    expect(pending.single.payload['location_id'], locationId);
    expect(pending.single.payload['items'], hasLength(1));

    await _trace('unmount widget');
    await tester.pumpWidget(const SizedBox.shrink());
    await _trace('widget disposed');
    await database.close();
    await _trace('database closed');
    database = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: p.join(temporaryDirectory.path, 'offline.db'),
    );
    await database.open();
    store = OfflineStore(database);

    await _trace('read pending after reopen');
    pending = await store.pendingOperations(storeId);
    await _trace('test complete');
    expect(pending, hasLength(1));
    expect(pending.single.operationId, isNotEmpty);
    expect(pending.single.entityId, pending.single.payload['id']);
    expect(pending.single.payload['items'], hasLength(1));
  });
}

Future<void> _trace(String message) async {
  stdout.writeln('OFFLINE_SALE_TRACE: $message');
  await stdout.flush();
}

Future<void> _waitForSaleButton(WidgetTester tester) async {
  final saleButton = find.text('إنشاء فاتورة بيع دون اتصال');
  for (var attempt = 0; attempt < 50; attempt++) {
    if (saleButton.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
  final visibleText = tester
      .widgetList<Text>(find.byType(Text))
      .map((widget) => widget.data)
      .whereType<String>()
      .join(' | ');
  fail('Offline sale screen did not load. Visible text: $visibleText');
}
