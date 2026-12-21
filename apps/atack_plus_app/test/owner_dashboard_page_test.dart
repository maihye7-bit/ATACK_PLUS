import 'dart:async' show TimeoutException;
import 'dart:io' show SocketException;
import 'dart:ui' show Size;

import 'package:atack_plus/l10n/app_localizations.dart';
import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/app_locale.dart';
import 'package:atack_plus/src/owner_business_module_page.dart';
import 'package:atack_plus/src/owner_dashboard_page.dart';
import 'package:atack_plus/src/sync_device_credential_storage.dart';
import 'package:atack_plus/src/sync_engine.dart';
import 'package:flutter/foundation.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show BuildContext, Icons, ListView, Locale, MaterialApp, State, StatefulWidget, Widget;
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;


class _MemoryLocaleStore implements LocalePreferenceStore {
  AppLocaleMode mode = AppLocaleMode.system;

  @override
  Future<AppLocaleMode> load() async => mode;

  @override
  Future<void> save(AppLocaleMode value) async {
    mode = value;
  }
}

class _LocalizedApp extends StatefulWidget {
  const _LocalizedApp({required this.home});

  final Widget home;

  @override
  State<_LocalizedApp> createState() => _LocalizedAppState();
}

class _LocalizedAppState extends State<_LocalizedApp> {
  late final AppLocaleSettings _settings;

  @override
  void initState() {
    super.initState();
    _settings = AppLocaleSettings(store: _MemoryLocaleStore());
  }

  @override
  void dispose() {
    _settings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppLocaleScope(
      controller: _settings,
      child: MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: widget.home,
      ),
    );
  }
}

Future<void> _scrollUntilVisible(WidgetTester tester, Finder finder) async {
  final list = find.byType(ListView);
  for (var attempt = 0; attempt < 12; attempt++) {
    final listRect = tester.getRect(list);
    final targetRect = tester.getRect(finder);
    if (targetRect.top >= listRect.top &&
        targetRect.bottom <= listRect.bottom) {
      return;
    }
    final dragUp = targetRect.bottom > listRect.bottom;
    await tester.drag(list, Offset(0, dragUp ? -300 : 300));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(finder);
}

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
      _LocalizedApp(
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
    await tester.pumpAndSettle();

    expect(find.text('لوحة المالك'), findsOneWidget);
    expect(find.text('قيد التنفيذ'), findsNothing);
    expect(find.text('الجهاز غير معتمد للمزامنة.'), findsOneWidget);

    for (final section in [
      'المبيعات والفواتير',
      'المنتجات',
      'المخزون والمستودعات',
      'العملاء والديون',
      'المشتريات والموردون',
      'المصروفات والإيرادات',
      'التقارير المحاسبية',
      'إدارة البائعين والأجهزة',
    ]) {
      await _scrollUntilVisible(tester, find.text(section));
      expect(find.text(section), findsOneWidget);
    }

    await _scrollUntilVisible(
      tester,
      find.byKey(const Key('owner-section-sales')),
    );
    await tester.tap(find.byKey(const Key('owner-section-sales')));
    await tester.pump();
    expect(salesOpened, isTrue);
    expect(sellerManagementOpened, isFalse);
    await _scrollUntilVisible(
      tester,
      find.byKey(const Key('owner-section-products')),
    );
    await tester.tap(find.byKey(const Key('owner-section-products')));
    await tester.pump();
    expect(openedModule, OwnerBusinessModule.products);
  });

  testWidgets('reflows owner sections for phone, tablet, and desktop widths', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      _LocalizedApp(
        home: OwnerDashboardPage(
          account: account,
          loadDeviceCredential: () async => null,
          synchronize: (_) async => const SyncRunResult(
            syncedOperations: 0,
            conflictedOperations: 0,
            pendingOperations: 0,
            pulledEvents: 0,
          ),
          onOpenSales: () {},
          onOpenModule: (_) {},
          onOpenSellerManagement: () async {},
          onSignedOut: () {},
        ),
      ),
    );

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    var salesRect = tester.getRect(
      find.byKey(const Key('owner-section-sales')),
    );
    var productsRect = tester.getRect(
      find.byKey(const Key('owner-section-products')),
    );
    var inventoryRect = tester.getRect(
      find.byKey(const Key('owner-section-inventory')),
    );
    expect(productsRect.top, salesRect.top);
    expect(productsRect.left, isNot(salesRect.left));
    expect(inventoryRect.top, greaterThan(salesRect.top));

    tester.view.physicalSize = const Size(800, 1000);
    await tester.pumpAndSettle();
    salesRect = tester.getRect(find.byKey(const Key('owner-section-sales')));
    productsRect = tester.getRect(
      find.byKey(const Key('owner-section-products')),
    );
    inventoryRect = tester.getRect(
      find.byKey(const Key('owner-section-inventory')),
    );
    final customersRect = tester.getRect(
      find.byKey(const Key('owner-section-customers')),
    );
    expect(productsRect.top, salesRect.top);
    expect(inventoryRect.top, salesRect.top);
    expect(customersRect.top, greaterThan(salesRect.top));

    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpAndSettle();
    salesRect = tester.getRect(find.byKey(const Key('owner-section-sales')));
    productsRect = tester.getRect(
      find.byKey(const Key('owner-section-products')),
    );
    inventoryRect = tester.getRect(
      find.byKey(const Key('owner-section-inventory')),
    );
    final customersWideRect = tester.getRect(
      find.byKey(const Key('owner-section-customers')),
    );
    final financeRect = tester.getRect(
      find.byKey(const Key('owner-section-finance')),
    );
    final purchasesRect = tester.getRect(
      find.byKey(const Key('owner-section-purchases')),
    );
    expect(productsRect.top, salesRect.top);
    expect(inventoryRect.top, salesRect.top);
    expect(customersWideRect.top, salesRect.top);
    expect(productsRect.left, isNot(salesRect.left));
    expect(purchasesRect.top, greaterThan(salesRect.top));
    expect(financeRect.top, purchasesRect.top);
  });

  testWidgets('opens the existing seller and device management section', (
    tester,
  ) async {
    var sellerManagementOpened = false;
    var credentialLoaded = false;
    await tester.pumpWidget(
      _LocalizedApp(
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
    await _scrollUntilVisible(
      tester,
      find.byKey(const Key('owner-section-sellers')),
    );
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
      _LocalizedApp(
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
              failedOperations: 1,
              stageDiagnostics: <SyncStageDiagnostic>[
                SyncStageDiagnostic(
                  stage: 'snapshot',
                  status: 'skipped',
                  processedItems: 0,
                  detail: 'Snapshot already complete.',
                ),
                SyncStageDiagnostic(
                  stage: 'push',
                  status: 'completed_with_attention',
                  processedItems: 3,
                  detail: 'synced=2; failed=1; conflicts=0; pending=0',
                ),
                SyncStageDiagnostic(
                  stage: 'pull',
                  status: 'completed',
                  processedItems: 7,
                  detail: 'Completed pull across 11 tables.',
                ),
              ],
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
    expect(
      find.text('انتهت المزامنة مع 1 عمليات مرفوضة تحتاج إلى تصحيح.'),
      findsOneWidget,
    );
    expect(find.textContaining('عمليات أُرسلت: 2'), findsOneWidget);
    expect(find.textContaining('فاشلة: 1'), findsOneWidget);
    expect(find.text('تشخيص مراحل المزامنة'), findsOneWidget);
    expect(
      find.textContaining('إرسال العمليات: مكتملة مع عناصر تحتاج متابعة'),
      findsOneWidget,
    );
    expect(
      find.textContaining('استقبال تحديثات الخادم: مكتملة'),
      findsOneWidget,
    );
    expect(find.textContaining(credential.deviceToken), findsNothing);
  });

  testWidgets('does not report plain success when conflicts are stored', (
    tester,
  ) async {
    const credential = SyncDeviceCredential(
      storeId: '123e4567-e89b-42d3-a456-426614174012',
      userId: '123e4567-e89b-42d3-a456-426614174011',
      deviceId: '123e4567-e89b-42d3-a456-426614174013',
      deviceToken:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    );
    await tester.pumpWidget(
      _LocalizedApp(
        home: OwnerDashboardPage(
          account: account,
          loadDeviceCredential: () async => credential,
          synchronize: (_) async => const SyncRunResult(
            syncedOperations: 1,
            conflictedOperations: 2,
            pendingOperations: 1,
            pulledEvents: 0,
          ),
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

    expect(
      find.text('انتهت المزامنة مع 2 تعارضات تحتاج إلى مراجعة.'),
      findsOneWidget,
    );
    expect(
      find.text('اكتملت المزامنة دون عمليات معلقة أو تعارضات.'),
      findsNothing,
    );
  });

  testWidgets('reports stuck pending operations without claiming success', (
    tester,
  ) async {
    const credential = SyncDeviceCredential(
      storeId: '123e4567-e89b-42d3-a456-426614174012',
      userId: '123e4567-e89b-42d3-a456-426614174011',
      deviceId: '123e4567-e89b-42d3-a456-426614174013',
      deviceToken:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    );
    await tester.pumpWidget(
      _LocalizedApp(
        home: OwnerDashboardPage(
          account: account,
          loadDeviceCredential: () async => credential,
          synchronize: (_) async => const SyncRunResult(
            syncedOperations: 0,
            conflictedOperations: 0,
            pendingOperations: 3,
            pulledEvents: 0,
            stageDiagnostics: <SyncStageDiagnostic>[
              SyncStageDiagnostic(
                stage: 'push',
                status: 'completed_with_attention',
                processedItems: 3,
                detail: 'synced=0; failed=0; conflicts=0; pending=3',
              ),
            ],
          ),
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

    expect(
      find.text('انتهت دورة المزامنة وبقيت 3 عمليات قيد الانتظار.'),
      findsOneWidget,
    );
    expect(find.textContaining('قيد الانتظار: 3'), findsOneWidget);
  });

  testWidgets('shows the device binding message on authorization failures', (
    tester,
  ) async {
    const credential = SyncDeviceCredential(
      storeId: '123e4567-e89b-42d3-a456-426614174012',
      userId: '123e4567-e89b-42d3-a456-426614174011',
      deviceId: '123e4567-e89b-42d3-a456-426614174013',
      deviceToken:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    );
    await tester.pumpWidget(
      _LocalizedApp(
        home: OwnerDashboardPage(
          account: account,
          loadDeviceCredential: () async => credential,
          synchronize: (_) async =>
              throw const PostgrestException(message: 'denied', code: '403'),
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

    expect(
      find.textContaining('انتهت صلاحية الجلسة أو اعتماد الجهاز.'),
      findsOneWidget,
    );
    expect(find.textContaining('تعذرت المزامنة من الخادم.'), findsNothing);
  });

  testWidgets('shows the server error message on non authorization failures', (
    tester,
  ) async {
    const credential = SyncDeviceCredential(
      storeId: '123e4567-e89b-42d3-a456-426614174012',
      userId: '123e4567-e89b-42d3-a456-426614174011',
      deviceId: '123e4567-e89b-42d3-a456-426614174013',
      deviceToken:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    );
    await tester.pumpWidget(
      _LocalizedApp(
        home: OwnerDashboardPage(
          account: account,
          loadDeviceCredential: () async => credential,
          synchronize: (_) async =>
              throw const PostgrestException(message: 'boom', code: '500'),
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

    expect(find.textContaining('تعذرت المزامنة من الخادم.'), findsOneWidget);
  });

  testWidgets('keeps the queue message when the device is offline', (
    tester,
  ) async {
    const credential = SyncDeviceCredential(
      storeId: '123e4567-e89b-42d3-a456-426614174012',
      userId: '123e4567-e89b-42d3-a456-426614174011',
      deviceId: '123e4567-e89b-42d3-a456-426614174013',
      deviceToken:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    );
    await tester.pumpWidget(
      _LocalizedApp(
        home: OwnerDashboardPage(
          account: account,
          loadDeviceCredential: () async => credential,
          synchronize: (_) async => throw const SocketException('offline'),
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

    expect(
      find.text('لا يوجد اتصال. بقيت العمليات المحلية في قائمة الانتظار.'),
      findsOneWidget,
    );
  });

  testWidgets('reports a timeout as a retryable local queue', (tester) async {
    const credential = SyncDeviceCredential(
      storeId: '123e4567-e89b-42d3-a456-426614174012',
      userId: '123e4567-e89b-42d3-a456-426614174011',
      deviceId: '123e4567-e89b-42d3-a456-426614174013',
      deviceToken:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    );
    await tester.pumpWidget(
      _LocalizedApp(
        home: OwnerDashboardPage(
          account: account,
          loadDeviceCredential: () async => credential,
          synchronize: (_) async => throw TimeoutException('slow'),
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

    expect(
      find.text('انتهت مهلة الاتصال. بقيت العمليات المحلية في قائمة الانتظار.'),
      findsOneWidget,
    );
  });

  testWidgets('hides unexpected error details from the owner', (tester) async {
    const credential = SyncDeviceCredential(
      storeId: '123e4567-e89b-42d3-a456-426614174012',
      userId: '123e4567-e89b-42d3-a456-426614174011',
      deviceId: '123e4567-e89b-42d3-a456-426614174013',
      deviceToken:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    );
    await tester.pumpWidget(
      _LocalizedApp(
        home: OwnerDashboardPage(
          account: account,
          loadDeviceCredential: () async => credential,
          synchronize: (_) async => throw Exception('internal_table_9f3'),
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

    expect(
      find.text('حدث خطأ غير متوقع أثناء المزامنة. راجع سجل التشخيص.'),
      findsOneWidget,
    );
    expect(find.textContaining('internal_table_9f3'), findsNothing);
    expect(find.textContaining(credential.deviceToken), findsNothing);
  });

  testWidgets('shows the secondary features in the hamburger menu', (
    tester,
  ) async {
    var sellerManagementOpened = false;
    await tester.pumpWidget(
      _LocalizedApp(
        home: OwnerDashboardPage(
          account: account,
          loadDeviceCredential: () async => null,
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

    await tester.tap(find.byKey(const Key('owner-menu-button')));
    await tester.pumpAndSettle();
    for (final label in [
      'الإعدادات',
      'اللغة',
      'إدارة الأجهزة والمزامنة',
      'إدارة البائعين والصلاحيات',
      'النسخ الاحتياطي',
      'معلومات التطبيق',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('يعمل الآن'), findsOneWidget);
    expect(find.text('مؤجل — غير متاح بعد'), findsOneWidget);
    expect(find.text('قريباً'), findsNWidgets(2));

    await tester.tap(find.byKey(const Key('menu-language')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('language-dialog')), findsOneWidget);
    expect(find.text('لغة الواجهة'), findsOneWidget);
    expect(find.text('اتباع لغة الجهاز'), findsOneWidget);
    expect(find.text('Français'), findsOneWidget);
    expect(find.text('العربية'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('language-option-system')),
        matching: find.byIcon(Icons.radio_button_checked),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('language-dialog-close')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('owner-menu-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-settings')));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد إعدادات عامة متاحة بعد.'), findsOneWidget);
    await tester.tap(find.text('إغلاق'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('owner-menu-button')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('menu-backup')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-backup')));
    await tester.pumpAndSettle();
    expect(find.text('النسخ الاحتياطي غير متاح بعد.'), findsOneWidget);
    await tester.tap(find.text('إغلاق'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('owner-menu-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-app-info')));
    await tester.pumpAndSettle();
    expect(find.text('الإصدار 1.0.0 (1)'), findsOneWidget);
    await tester.tap(find.text('إغلاق'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('owner-menu-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-sellers')));
    await tester.pumpAndSettle();
    expect(sellerManagementOpened, isTrue);
  });
}
