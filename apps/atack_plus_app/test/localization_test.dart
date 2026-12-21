import 'package:atack_plus/l10n/app_localizations.dart';
import 'package:atack_plus/main.dart';
import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/app_locale.dart';
import 'dart:async';

import 'package:atack_plus/src/owner_dashboard_page.dart';
import 'package:atack_plus/src/owner_seller_management_page.dart';
import 'package:atack_plus/src/sync_engine.dart';
import 'package:flutter/foundation.dart' show Key;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        Directionality,
        Icons,
        ListenableBuilder,
        Locale,
        Localizations,
        MaterialApp,
        Scaffold,
        SizedBox,
        TextDirection,
        TextField,
        TextInputType,
        UniqueKey,
        VoidCallback,
        Widget;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, SupabaseClient;

class _MemoryLocaleStore implements LocalePreferenceStore {
  _MemoryLocaleStore([this.mode = AppLocaleMode.system]);

  AppLocaleMode mode;

  @override
  Future<AppLocaleMode> load() async => mode;

  @override
  Future<void> save(AppLocaleMode value) async {
    mode = value;
  }
}

class _FailingLocaleStore implements LocalePreferenceStore {
  @override
  Future<AppLocaleMode> load() async => AppLocaleMode.system;

  @override
  Future<void> save(AppLocaleMode mode) async {
    throw StateError('storage unavailable');
  }
}

class _ReadFailingLocaleStore implements LocalePreferenceStore {
  @override
  Future<AppLocaleMode> load() async {
    throw StateError('storage unavailable');
  }

  @override
  Future<void> save(AppLocaleMode mode) async {}
}

class _DelayedLoadStore implements LocalePreferenceStore {
  _DelayedLoadStore(this.savedMode);

  final AppLocaleMode savedMode;
  final Completer<AppLocaleMode> loadCompleter = Completer<AppLocaleMode>();
  AppLocaleMode? savedOnDisk;

  @override
  Future<AppLocaleMode> load() => loadCompleter.future;

  @override
  Future<void> save(AppLocaleMode mode) async {
    savedOnDisk = mode;
  }
}

class _ManualSaveStore implements LocalePreferenceStore {
  AppLocaleMode savedMode = AppLocaleMode.system;
  int saveCalls = 0;
  final List<Completer<void>> pendingSaves = <Completer<void>>[];

  @override
  Future<AppLocaleMode> load() async => savedMode;

  @override
  Future<void> save(AppLocaleMode mode) {
    saveCalls++;
    final completer = Completer<void>();
    pendingSaves.add(completer);
    return completer.future.then((_) {
      savedMode = mode;
    });
  }
}

Widget _sellerManagementShell(
  AppLocaleSettings settings,
  AccountAuthService service,
) {
  return AppLocaleScope(
    controller: settings,
    child: ListenableBuilder(
      listenable: settings,
      builder: (context, _) => MaterialApp(
        locale: settings.locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        localeListResolutionCallback: (locales, supportedLocales) =>
            resolveAppLocale(locales),
        home: OwnerSellerManagementPage(
          account: _account,
          service: service,
          onSignedOut: () {},
        ),
      ),
    ),
  );
}

TextField _phoneField(WidgetTester tester) {
  return tester.widget<TextField>(
    find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.keyboardType == TextInputType.phone,
    ),
  );
}

const _account = AuthenticatedAccount(
  authUserId: '123e4567-e89b-42d3-a456-426614174010',
  userId: '123e4567-e89b-42d3-a456-426614174011',
  storeId: '123e4567-e89b-42d3-a456-426614174012',
  fullName: 'Owner',
  roleId: 'owner',
);

Widget _dashboardShell(
  AppLocaleSettings settings, {
  VoidCallback? onOpenSellerManagement,
}) {
  return AppLocaleScope(
    controller: settings,
    child: ListenableBuilder(
      listenable: settings,
      builder: (context, _) => MaterialApp(
        locale: settings.locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        localeListResolutionCallback: (locales, supportedLocales) =>
            resolveAppLocale(locales),
        home: OwnerDashboardPage(
          account: _account,
          loadDeviceCredential: () async => null,
          synchronize: (_) async => const SyncRunResult(
            syncedOperations: 0,
            conflictedOperations: 0,
            pendingOperations: 0,
            pulledEvents: 0,
          ),
          onOpenSales: () {},
          onOpenModule: (_) {},
          onOpenSellerManagement: () async => onOpenSellerManagement?.call(),
          onSignedOut: () {},
        ),
      ),
    ),
  );
}

Locale _appLocale(WidgetTester tester) {
  return Localizations.localeOf(tester.element(find.byType(Scaffold).first));
}

TextDirection _appDirection(WidgetTester tester) {
  return Directionality.of(tester.element(find.byType(Scaffold).first));
}

Future<void> _pumpApp(WidgetTester tester) async {
  await tester.pumpWidget(
    AtackPlusApp(
      configurationError: 'missing configuration',
      key: UniqueKey(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openLanguagePicker(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('owner-menu-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('menu-language')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  test('resolves the device language to a supported locale', () {
    expect(resolveAppLocale(const [Locale('fr')]), const Locale('fr'));
    expect(resolveAppLocale(const [Locale('fr', 'FR')]), const Locale('fr'));
    expect(resolveAppLocale(const [Locale('ar')]), const Locale('ar'));
    expect(resolveAppLocale(const [Locale('ar', 'DZ')]), const Locale('ar'));
    expect(resolveAppLocale(const [Locale('de')]), const Locale('fr'));
    expect(resolveAppLocale(const [Locale('en', 'US')]), const Locale('fr'));
    expect(resolveAppLocale(const []), const Locale('fr'));
    expect(resolveAppLocale(null), const Locale('fr'));
  });

  test('picks the first supported language in a device language list', () {
    expect(
      resolveAppLocale(const [Locale('de'), Locale('ar'), Locale('fr')]),
      const Locale('ar'),
    );
    expect(
      resolveAppLocale(const [Locale('de'), Locale('en'), Locale('fr')]),
      const Locale('fr'),
    );
    expect(
      resolveAppLocale(const [Locale('ja'), Locale('fr'), Locale('ar')]),
      const Locale('fr'),
    );
    expect(
      resolveAppLocale(const [Locale('en'), Locale('es')]),
      const Locale('fr'),
    );
  });

  test('treats an invalid saved language value as following the device', () async {
    expect(AppLocaleMode.fromStorage('xx'), AppLocaleMode.system);
    expect(AppLocaleMode.fromStorage(''), AppLocaleMode.system);
    expect(AppLocaleMode.fromStorage(null), AppLocaleMode.system);

    SharedPreferences.setMockInitialValues({
      SharedPreferencesLocalePreferenceStore.storageKey: 'invalid-value',
    });
    final store = SharedPreferencesLocalePreferenceStore();
    expect(await store.load(), AppLocaleMode.system);
  });

  test('keeps the system mode when reading the preference fails', () async {
    final settings = AppLocaleSettings(store: _ReadFailingLocaleStore());
    addTearDown(settings.dispose);

    await settings.load();

    expect(settings.mode, AppLocaleMode.system);
    expect(settings.locale, isNull);
  });

  test('returns false and keeps the mode when saving fails', () async {
    final settings = AppLocaleSettings(store: _FailingLocaleStore());
    addTearDown(settings.dispose);

    expect(await settings.setMode(AppLocaleMode.arabic), isFalse);
    expect(settings.mode, AppLocaleMode.system);
  });

  test('ignores a preference loaded after a newer user choice', () async {
    final store = _DelayedLoadStore(AppLocaleMode.arabic);
    final settings = AppLocaleSettings(store: store);
    addTearDown(settings.dispose);

    final loadFuture = settings.load();
    expect(settings.mode, AppLocaleMode.system);

    expect(await settings.setMode(AppLocaleMode.french), isTrue);
    expect(store.savedOnDisk, AppLocaleMode.french);

    store.loadCompleter.complete(AppLocaleMode.arabic);
    await loadFuture;

    expect(settings.mode, AppLocaleMode.french);
    expect(settings.locale, const Locale('fr'));
  });

  test('serializes saves and ignores an older failed save', () async {
    final store = _ManualSaveStore();
    final settings = AppLocaleSettings(store: store);
    addTearDown(settings.dispose);

    final first = settings.setMode(AppLocaleMode.french);
    final second = settings.setMode(AppLocaleMode.arabic);
    await Future<void>.delayed(Duration.zero);

    expect(store.saveCalls, 1);
    expect(settings.mode, AppLocaleMode.arabic);

    store.pendingSaves[0].completeError(StateError('first save failed'));
    expect(await first, isFalse);
    await Future<void>.delayed(Duration.zero);

    expect(settings.mode, AppLocaleMode.arabic);
    expect(store.saveCalls, 2);

    store.pendingSaves[1].complete();
    expect(await second, isTrue);
    expect(settings.mode, AppLocaleMode.arabic);
    expect(store.savedMode, AppLocaleMode.arabic);
  });

  test('reverts to the last saved mode when the latest save fails', () async {
    final store = _ManualSaveStore();
    final settings = AppLocaleSettings(store: store);
    addTearDown(settings.dispose);

    final first = settings.setMode(AppLocaleMode.french);
    await Future<void>.delayed(Duration.zero);
    store.pendingSaves[0].complete();
    expect(await first, isTrue);

    final second = settings.setMode(AppLocaleMode.arabic);
    await Future<void>.delayed(Duration.zero);
    store.pendingSaves[1].completeError(StateError('second save failed'));
    expect(await second, isFalse);

    expect(settings.mode, AppLocaleMode.french);
    expect(store.savedMode, AppLocaleMode.french);
  });

  test('stores and restores the language preference', () async {
    final store = SharedPreferencesLocalePreferenceStore();
    expect(await store.load(), AppLocaleMode.system);

    await store.save(AppLocaleMode.arabic);
    expect(await store.load(), AppLocaleMode.arabic);

    await store.save(AppLocaleMode.french);
    expect(await store.load(), AppLocaleMode.french);

    await store.save(AppLocaleMode.system);
    expect(await store.load(), AppLocaleMode.system);

    SharedPreferences.setMockInitialValues({
      SharedPreferencesLocalePreferenceStore.storageKey: 'ar',
    });
    expect(await store.load(), AppLocaleMode.arabic);
  });

  testWidgets('uses French and LTR for a French device', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('fr')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    await _pumpApp(tester);

    expect(_appLocale(tester), const Locale('fr'));
    expect(_appDirection(tester), TextDirection.ltr);
  });

  testWidgets('uses Arabic and RTL for an Arabic device', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ar')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    await _pumpApp(tester);

    expect(_appLocale(tester), const Locale('ar'));
    expect(_appDirection(tester), TextDirection.rtl);
  });

  testWidgets('falls back to French for an unsupported device language', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('de')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    await _pumpApp(tester);

    expect(_appLocale(tester), const Locale('fr'));
    expect(_appDirection(tester), TextDirection.ltr);
  });

  testWidgets('restores a saved manual language after app recreation', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ar')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    SharedPreferences.setMockInitialValues({
      SharedPreferencesLocalePreferenceStore.storageKey: 'fr',
    });

    await _pumpApp(tester);
    expect(_appLocale(tester), const Locale('fr'));
    expect(_appDirection(tester), TextDirection.ltr);

    await tester.pumpWidget(const SizedBox());
    await _pumpApp(tester);

    expect(_appLocale(tester), const Locale('fr'));
    expect(_appDirection(tester), TextDirection.ltr);
  });

  testWidgets('selects French manually and applies it immediately', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ar')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final settings = AppLocaleSettings(
      store: SharedPreferencesLocalePreferenceStore(),
    );
    await settings.load();
    addTearDown(settings.dispose);
    var sellerManagementOpened = false;

    await tester.pumpWidget(
      _dashboardShell(
        settings,
        onOpenSellerManagement: () => sellerManagementOpened = true,
      ),
    );
    await tester.pumpAndSettle();

    expect(_appLocale(tester), const Locale('ar'));
    expect(_appDirection(tester), TextDirection.rtl);

    await _openLanguagePicker(tester);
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

    await tester.tap(find.byKey(const Key('language-option-fr')));
    await tester.pumpAndSettle();

    expect(_appLocale(tester), const Locale('fr'));
    expect(_appDirection(tester), TextDirection.ltr);
    expect(find.text("Langue de l'interface modifiée."), findsOneWidget);
    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getString(SharedPreferencesLocalePreferenceStore.storageKey),
      'fr',
    );

    await tester.tap(find.byKey(const Key('owner-menu-button')));
    await tester.pumpAndSettle();
    expect(find.text('Langue'), findsOneWidget);
    await tester.tap(find.byKey(const Key('menu-sellers')));
    await tester.pumpAndSettle();
    expect(sellerManagementOpened, isTrue);
  });

  testWidgets('returns to following the device language', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('fr')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final settings = AppLocaleSettings(
      store: SharedPreferencesLocalePreferenceStore(),
    );
    await settings.load();
    addTearDown(settings.dispose);

    await tester.pumpWidget(_dashboardShell(settings));
    await tester.pumpAndSettle();
    expect(_appLocale(tester), const Locale('fr'));

    await _openLanguagePicker(tester);
    await tester.tap(find.byKey(const Key('language-option-ar')));
    await tester.pumpAndSettle();
    expect(_appLocale(tester), const Locale('ar'));
    expect(_appDirection(tester), TextDirection.rtl);

    await _openLanguagePicker(tester);
    expect(
      find.descendant(
        of: find.byKey(const Key('language-option-ar')),
        matching: find.byIcon(Icons.radio_button_checked),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('language-option-system')));
    await tester.pumpAndSettle();

    expect(_appLocale(tester), const Locale('fr'));
    expect(_appDirection(tester), TextDirection.ltr);
    expect(find.text("Langue de l'interface modifiée."), findsOneWidget);
    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getString(SharedPreferencesLocalePreferenceStore.storageKey),
      'system',
    );
  });

  testWidgets('keeps the current language when saving fails', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('fr')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final settings = AppLocaleSettings(store: _FailingLocaleStore());
    addTearDown(settings.dispose);

    await tester.pumpWidget(_dashboardShell(settings));
    await tester.pumpAndSettle();

    await _openLanguagePicker(tester);
    expect(find.text("Langue de l'interface"), findsOneWidget);
    expect(find.text("Suivre la langue de l'appareil"), findsOneWidget);

    await tester.tap(find.byKey(const Key('language-option-ar')));
    await tester.pumpAndSettle();

    expect(settings.mode, AppLocaleMode.system);
    expect(_appLocale(tester), const Locale('fr'));
    expect(_appDirection(tester), TextDirection.ltr);
    expect(
      find.text("Impossible d'enregistrer le choix de la langue. Réessayez."),
      findsOneWidget,
    );
  });

  testWidgets('loads the saved language with the real app shell', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('fr')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final store = _MemoryLocaleStore(AppLocaleMode.arabic);

    await tester.pumpWidget(
      AtackPlusApp(configurationError: 'missing configuration', localeStore: store),
    );
    await tester.pumpAndSettle();

    expect(_appLocale(tester), const Locale('ar'));
    expect(_appDirection(tester), TextDirection.rtl);
  });

  testWidgets('waits for a slow saved preference before showing the app', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('fr')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final store = _DelayedLoadStore(AppLocaleMode.arabic);

    await tester.pumpWidget(
      AtackPlusApp(configurationError: 'missing configuration', localeStore: store),
    );
    await tester.pump();

    expect(find.byKey(const Key('app-locale-loading')), findsOneWidget);
    expect(find.byType(Scaffold), findsNothing);
    expect(find.text('ATACK PLUS'), findsNothing);

    store.loadCompleter.complete(AppLocaleMode.arabic);
    await tester.pumpAndSettle();

    expect(_appLocale(tester), const Locale('ar'));
    expect(_appDirection(tester), TextDirection.rtl);
  });

  testWidgets('shows the app in device mode when reading the preference fails', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ar')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    await tester.pumpWidget(
      AtackPlusApp(
        configurationError: 'missing configuration',
        localeStore: _ReadFailingLocaleStore(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('app-locale-loading')), findsNothing);
    expect(_appLocale(tester), const Locale('ar'));
    expect(_appDirection(tester), TextDirection.rtl);
  });

  testWidgets('seller management follows the language and keeps codes LTR', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('fr')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final settings = AppLocaleSettings(
      store: _MemoryLocaleStore(AppLocaleMode.arabic),
    );
    await settings.load();
    addTearDown(settings.dispose);
    final client = SupabaseClient(
      'http://127.0.0.1:1',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    final service = AccountAuthService(client);

    await tester.pumpWidget(_sellerManagementShell(settings, service));
    await tester.pump();
    await tester.pump();
    expect(_appLocale(tester), const Locale('ar'));
    expect(_appDirection(tester), TextDirection.rtl);
    expect(_phoneField(tester).textDirection, TextDirection.ltr);

    expect(await settings.setMode(AppLocaleMode.french), isTrue);
    await tester.pump();
    expect(_appLocale(tester), const Locale('fr'));
    expect(_appDirection(tester), TextDirection.ltr);
    expect(_phoneField(tester).textDirection, TextDirection.ltr);

    expect(await settings.setMode(AppLocaleMode.arabic), isTrue);
    await tester.pump();
    expect(_appDirection(tester), TextDirection.rtl);
    expect(_phoneField(tester).textDirection, TextDirection.ltr);
    await tester.pumpWidget(const SizedBox());
  });
}
