import 'dart:io';

import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:atack_plus/l10n/app_localizations.dart';
import 'package:atack_plus/src/owner_sales_management_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _storeId = '123e4567-e89b-42d3-a456-426614174012';
const _ownerId = '123e4567-e89b-42d3-a456-426614174011';

void main() {
  late Directory temporaryDirectory;
  late AtackDatabase database;
  late OfflineStore store;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'atack-plus-owner-sales-',
    );
    database = AtackDatabase(
      dbFactory: databaseFactoryFfi,
      databasePath: p.join(temporaryDirectory.path, 'owner-sales.db'),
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

  Future<void> pumpUntilSalesSnapshotLoads(WidgetTester tester) async {
    for (var attempt = 0; attempt < 200; attempt++) {
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    throw TestFailure('Owner sales snapshot did not finish loading');
  }

  testWidgets('owner sales page lists seller invoices and opens details', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'users',
        records: [
          {
            'id': 'seller-a',
            'store_id': _storeId,
            'full_name': 'البائع الأول',
            'phone': '0550000000',
            'is_active': true,
          },
        ],
      );
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'customers',
        records: [
          {'id': 'customer-a', 'store_id': _storeId, 'name': 'عميل الاختبار'},
        ],
      );
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'products',
        records: [
          {'id': 'product-a', 'store_id': _storeId, 'name': 'منظف أرضيات'},
        ],
      );
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'invoices',
        records: [
          {
            'id': 'invoice-a',
            'store_id': _storeId,
            'invoice_number': 'INV-0001',
            'type': 'SALE',
            'customer_id': 'customer-a',
            'invoice_date': '2026-12-05T10:00:00Z',
            'total_amount': '120.0000',
            'paid_amount': '20.0000',
            'remaining_amount': '100.0000',
            'created_by': 'seller-a',
            'status': 'PARTIAL',
          },
        ],
      );
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'invoice_items',
        records: [
          {
            'id': 'invoice-item-a',
            'invoice_id': 'invoice-a',
            'product_id': 'product-a',
            'quantity': '2.0000',
            'unit_price': '60.0000',
            'line_total': '120.0000',
          },
        ],
      );
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'sales_returns',
        records: [
          {
            'id': 'return-a',
            'store_id': _storeId,
            'return_number': 'RET-0001',
            'original_invoice_id': 'invoice-a',
            'reason': 'تالف',
            'total_amount': '10.0000',
            'refund_method': 'CREDIT',
          },
        ],
      );
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'return_items',
        records: [
          {
            'id': 'return-item-a',
            'return_id': 'return-a',
            'product_id': 'product-a',
            'quantity': '1.0000',
          },
        ],
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ar'),
        home: OwnerSalesManagementPage(
          storeId: _storeId,
          ownerUserId: _ownerId,
          database: database,
          loadSellers: () async => const [
            SellerProfile(
              userId: 'seller-a',
              fullName: 'البائع الأول',
              phone: '0550000000',
              isActive: true,
            ),
          ],
        ),
      ),
    );
    await pumpUntilSalesSnapshotLoads(tester);

    expect(find.text('إدارة المبيعات والفواتير'), findsOneWidget);
    expect(find.text('INV-0001'), findsOneWidget);
    expect(find.text('البائع الأول'), findsWidgets);
    expect(find.text('120'), findsWidgets);

    await tester.tap(find.text('INV-0001'));
    // Wait for the dialog route transition with bounded pumps; do not require
    // every scrollable or overlay animation to become idle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('الفاتورة INV-0001'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('عميل الاختبار'),
      ),
      findsOneWidget,
    );
    expect(find.text('منظف أرضيات'), findsOneWidget);
    expect(find.text('RET-0001'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('المتبقي: 100'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('owner sales uses cached seller names while offline', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'owner_seller_profiles',
        records: [
          {
            'id': 'seller-a',
            'store_id': _storeId,
            'full_name': 'بائع محفوظ محلياً',
            'phone': '0550000000',
            'is_active': true,
          },
        ],
      );
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'invoices',
        records: [
          {
            'id': 'invoice-offline',
            'store_id': _storeId,
            'invoice_number': 'INV-OFFLINE',
            'type': 'SALE',
            'invoice_date': '2026-12-05T10:00:00Z',
            'total_amount': '15.0000',
            'created_by': 'seller-a',
            'status': 'PAID',
          },
        ],
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ar'),
        home: OwnerSalesManagementPage(
          storeId: _storeId,
          ownerUserId: _ownerId,
          database: database,
          loadSellers: () async => throw StateError('offline'),
        ),
      ),
    );
    await pumpUntilSalesSnapshotLoads(tester);

    expect(find.text('INV-OFFLINE'), findsOneWidget);
    expect(find.text('بائع محفوظ محلياً'), findsWidgets);
  });

  testWidgets('owner sales search filters invoice rows', (tester) async {
    await tester.runAsync(() async {
      await store.applySnapshotRecords(
        storeId: _storeId,
        tableName: 'invoices',
        records: [
          {
            'id': 'invoice-a',
            'store_id': _storeId,
            'invoice_number': 'INV-1001',
            'type': 'SALE',
            'invoice_date': '2026-12-05T10:00:00Z',
            'total_amount': '10.0000',
            'created_by': 'seller-a',
            'status': 'PAID',
          },
          {
            'id': 'invoice-b',
            'store_id': _storeId,
            'invoice_number': 'INV-2002',
            'type': 'SALE',
            'invoice_date': '2026-12-05T11:00:00Z',
            'total_amount': '20.0000',
            'created_by': 'seller-a',
            'status': 'PAID',
          },
        ],
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ar'),
        home: OwnerSalesManagementPage(
          storeId: _storeId,
          ownerUserId: _ownerId,
          database: database,
          loadSellers: () async => const <SellerProfile>[],
        ),
      ),
    );
    await pumpUntilSalesSnapshotLoads(tester);

    await tester.enterText(find.byKey(const Key('owner-sales-search')), '2002');
    await tester.pumpAndSettle();

    expect(find.text('INV-2002'), findsOneWidget);
    expect(find.text('INV-1001'), findsNothing);
  });
}
