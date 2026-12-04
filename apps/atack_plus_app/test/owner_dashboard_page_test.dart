import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/owner_dashboard_page.dart';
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
    await tester.pumpWidget(
      MaterialApp(
        home: OwnerDashboardPage(
          account: account,
          onOpenSales: () => salesOpened = true,
          onOpenSellerManagement: () => sellerManagementOpened = true,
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
    expect(find.text('المصاريف والأرباح'), findsOneWidget);
    expect(find.text('التقارير المحاسبية'), findsOneWidget);
    expect(find.text('إدارة البائعين والأجهزة'), findsOneWidget);
    expect(find.text('قيد التنفيذ'), findsNWidgets(6));

    await tester.tap(find.byKey(const Key('owner-section-sales')));
    await tester.pump();
    expect(salesOpened, isTrue);
    expect(sellerManagementOpened, isFalse);
  });

  testWidgets('opens the existing seller and device management section', (
    tester,
  ) async {
    var sellerManagementOpened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: OwnerDashboardPage(
          account: account,
          onOpenSales: () {},
          onOpenSellerManagement: () => sellerManagementOpened = true,
          onSignedOut: () {},
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('owner-section-sellers')));
    await tester.pump();
    expect(sellerManagementOpened, isTrue);
  });
}
