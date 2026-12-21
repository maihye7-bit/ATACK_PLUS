import 'package:atack_plus/l10n/app_localizations.dart';
import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/account_login_page.dart';
import 'package:flutter/foundation.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Locale, MaterialApp;

class _FakeAuthGateway implements AccountAuthGateway {
  String? signedInPhone;
  String? signedInEmail;

  @override
  Future<AuthenticatedAccount> signInOwner({
    required String email,
    required String password,
  }) async {
    signedInEmail = email;
    return const AuthenticatedAccount(
      authUserId: '123e4567-e89b-42d3-a456-426614174010',
      userId: '123e4567-e89b-42d3-a456-426614174011',
      storeId: '123e4567-e89b-42d3-a456-426614174000',
      fullName: 'Owner',
      roleId: 'owner',
    );
  }

  @override
  Future<AuthenticatedAccount> signInSeller({
    required String phone,
    required String password,
  }) async {
    signedInPhone = phone;
    return const AuthenticatedAccount(
      authUserId: '123e4567-e89b-42d3-a456-426614174012',
      userId: '123e4567-e89b-42d3-a456-426614174013',
      storeId: '123e4567-e89b-42d3-a456-426614174000',
      fullName: 'Seller',
      roleId: 'cashier',
      phone: '+213550123456',
    );
  }

  @override
  Future<AuthenticatedAccount?> currentAccount() async => null;

  @override
  Future<void> signOut() async {}
}

void main() {
  testWidgets('displays seller login and validates empty credentials', (
    tester,
  ) async {
    final gateway = _FakeAuthGateway();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AccountLoginPage(authGateway: gateway, onAuthenticated: (_) {}),
      ),
    );

    expect(find.text('ATACK PLUS'), findsOneWidget);
    expect(find.byKey(const Key('phone-field')), findsOneWidget);
    expect(find.byKey(const Key('password-field')), findsOneWidget);

    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pumpAndSettle();

    expect(find.text('تحقق من صيغة رقم الهاتف'), findsOneWidget);
    expect(gateway.signedInPhone, isNull);
  });

  testWidgets('seller login forwards entered phone to the auth gateway', (
    tester,
  ) async {
    final gateway = _FakeAuthGateway();
    AuthenticatedAccount? authenticated;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AccountLoginPage(
          authGateway: gateway,
          onAuthenticated: (account) => authenticated = account,
        ),
      ),
    );

    await tester.enterText(find.byKey(const Key('phone-field')), '0550123456');
    await tester.enterText(
      find.byKey(const Key('password-field')),
      'test-password',
    );
    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pumpAndSettle();

    expect(gateway.signedInPhone, '0550123456');
    expect(authenticated?.roleId, 'cashier');
  });

  testWidgets('owner login accepts and forwards a real email address', (
    tester,
  ) async {
    final gateway = _FakeAuthGateway();
    AuthenticatedAccount? authenticated;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AccountLoginPage(
          authGateway: gateway,
          onAuthenticated: (account) => authenticated = account,
        ),
      ),
    );

    await tester.tap(find.text('مالك'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('owner-email-field')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('owner-email-field')),
      'maihye7@gmail.com',
    );
    await tester.enterText(
      find.byKey(const Key('password-field')),
      'test-password',
    );
    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pumpAndSettle();

    expect(gateway.signedInEmail, 'maihye7@gmail.com');
    expect(authenticated?.roleId, 'owner');
  });

  testWidgets('owner login rejects an invalid email before authentication', (
    tester,
  ) async {
    final gateway = _FakeAuthGateway();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AccountLoginPage(authGateway: gateway, onAuthenticated: (_) {}),
      ),
    );

    await tester.tap(find.text('مالك'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('owner-email-field')),
      'not-an-email',
    );
    await tester.enterText(
      find.byKey(const Key('password-field')),
      'test-password',
    );
    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pumpAndSettle();

    expect(find.text('أدخل بريداً إلكترونياً صالحاً'), findsOneWidget);
    expect(gateway.signedInEmail, isNull);
  });

  testWidgets('password visibility toggle remains available', (tester) async {
    final gateway = _FakeAuthGateway();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AccountLoginPage(authGateway: gateway, onAuthenticated: (_) {}),
      ),
    );

    await tester.tap(find.byKey(const Key('password-visibility-toggle')));
    await tester.pump();

    expect(find.byKey(const Key('password-field')), findsOneWidget);
  });
}
