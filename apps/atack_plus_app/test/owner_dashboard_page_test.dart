import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/owner_business_module_page.dart';
import 'package:atack_plus/src/owner_dashboard_page.dart';
import 'package:atack_plus/src/sync_device_credential_storage.dart';
import 'package:atack_plus/src/sync_engine.dart';
import 'package:flutter/foundation.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;

void main() {
  const account = AuthenticatedAccount(
    authUserId: '123e4567-e89b-42d3-a456-426614174010',
    userId: '123e4567-e89b-42d3-a456-426614174011',
    storeId: '123e4567-e89b-42d3-a456-426614174012',
    fullName: 'Owner',
    roleId: 'owner',
  );

  testWidgets('shows owner modules without requiring device registration', (
    tester,
  ) async {
    var salesOpened = false;
    var sellerManagementOpened = false;
    OwnerBusinessModule? openedModule;
    await tester.pumpWidget(
      MaterialApp(
        home: OwnerDashboardPage(
          account: account,
          loadDeviceCredential: () async => null,
          synchronize: (_) async => const SyncRunResult(
            syncedOperations: 0,
            conflictedOperations: 0,
            pendingOperations: 0,
            pulledEvents: 0,
          ),
          onOpenSales: () => salesOpened = true,
          onOpenModule: (module) => openedModule = module,
          onOpenSellerManagement: () async {
            sellerManagementOpened = true;
          },
          onSignedOut: () {},
        ),
      ),
    );

    expect(find.text('لوحة المالك'), findsOneWidget);
    expect(find.text('المبيعات والفواتير'), findsOneWidget);
    expect(find.text('المنتجات'), findsOneWidget);
    expect(find.text('المخزون والمستودعات'), findsOneWidget);
    expect(find.text('العملاء والديون'), findsOneWidget);
    expect(find.text('المشتريات والموردون'), findsOneWidget);
    expect(find.text('المصروفات والإيرادات'), findsOneWidget);
    expect(find.text('التقارير المحاسبية'), findsOneWidget);
    expect(find.text('إدارة البائعين والأجهزة'), findsOneWidget);
    expect(find.text('قيد التنفيذ'), findsNothing);
    expect(
      find.textContaining('اعتماد جهاز المالك غير مطلوب لفتح اللوحة.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('owner-section-sales')));
    await tester.pump();
    expect(salesOpened, isTrue);
    expect(sellerManagementOpened, isFalse);
    await tester.tap(find.byKey(const Key('owner-section-products')));
    await tester.pump();
    expect(openedModule, OwnerBusinessModule.products);
  });

  testWidgets('opens the existing seller and device management section', (
    tester,
  ) async {
    var sellerManagementOpened = false;
    var credentialLoaded = false;
    await tester.pumpWidget(
      MaterialApp(
        home: OwnerDashboardPage(
          account: account,
          loadDeviceCredential: () async {
            credentialLoaded = true;
            return null;
          },
          synchronize: (_) async => const SyncRunResult(
            syncedOperations: 0,
            conflictedOperations: 0,
            pendingOperations: 0,
            pulledEvents: 0,
          ),
          onOpenSales: () {},
          onOpenModule: (_) {},
          onOpenSellerManagement: () async => sellerManagementOpened = true,
          onSignedOut: () {},
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(credentialLoaded, isTrue);
    await tester.tap(find.byKey(const Key('owner-section-sellers')));
    await tester.pump();
    expect(sellerManagementOpened, isTrue);
  });

  testWidgets('uses the owner device credential for manual synchronization', (
    tester,
  ) async {
    const credential = SyncDeviceCredential(
      storeId: '123e4567-e89b-42d3-a456-426614174012',
      userId: '123e4567-e89b-42d3-a456-426614174011',
      deviceId: '123e4567-e89b-42d3-a456-426614174013',
      deviceToken:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    );
    SyncDeviceCredential? synchronizedCredential;
    await tester.pumpWidget(
      MaterialApp(
        home: OwnerDashboardPage(
          account: account,
          loadDeviceCredential: () async => credential,
          synchronize: (value) async {
            synchronizedCredential = value;
            return const SyncRunResult(
              syncedOperations: 2,
              conflictedOperations: 0,
              pendingOperations: 0,
              pulledEvents: 7,
            );
          },
          onOpenSales: () {},
          onOpenModule: (_) {},
          onOpenSellerManagement: () async {},
          onSignedOut: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('مزامنة الآن'));
    await tester.pumpAndSettle();

    expect(synchronizedCredential, credential);
    expect(find.text('اكتملت المزامنة.'), findsOneWidget);
    expect(find.textContaining('عمليات أُرسلت: 2'), findsOneWidget);
  });
}
