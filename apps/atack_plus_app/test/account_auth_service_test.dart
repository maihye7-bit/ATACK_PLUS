import 'dart:convert';

import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/secure_auth_local_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const authUserId = '123e4567-e89b-42d3-a456-426614174010';
  const account = AuthenticatedAccount(
    authUserId: authUserId,
    userId: '123e4567-e89b-42d3-a456-426614174011',
    storeId: '123e4567-e89b-42d3-a456-426614174012',
    fullName: 'Offline seller',
    roleId: 'cashier',
    phone: '+213555123456',
  );

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  test(
    'restores matching account context with an offline auth session',
    () async {
      final accountStorage = AuthenticatedAccountLocalStorage();
      await accountStorage.write(account);

      final client = SupabaseClient('http://127.0.0.1:1', 'test-key');
      final expiresAt =
          DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
          1000;
      final jwtPayload = base64Url
          .encode(
            utf8.encode(jsonEncode({'sub': authUserId, 'exp': expiresAt})),
          )
          .replaceAll('=', '');
      final sessionJson = jsonEncode({
        'access_token': 'e30.$jwtPayload.test-signature',
        'expires_in': 3600,
        'refresh_token': 'offline-refresh-token',
        'token_type': 'bearer',
        'user': {
          'id': authUserId,
          'app_metadata': <String, Object?>{},
          'user_metadata': <String, Object?>{},
          'aud': 'authenticated',
          'created_at': '2026-01-01T00:00:00Z',
        },
      });
      final authStorage = SecureAuthLocalStorage();
      await authStorage.persistSession(sessionJson);
      final restoredSession = await authStorage.accessToken();
      expect(restoredSession, isNotNull);
      await client.auth.setInitialSession(restoredSession!);

      try {
        final service = AccountAuthService(
          client,
          accountStorage: accountStorage,
        );
        final restored = await service.currentAccount();

        expect(restored?.authUserId, authUserId);
        expect(restored?.userId, account.userId);
        expect(restored?.storeId, account.storeId);
        expect(restored?.roleId, 'cashier');
        expect(restored?.phone, account.phone);
      } finally {
        await client.dispose();
      }
    },
  );

  test('rejects a corrupt cached account context', () async {
    final secureStorage = FlutterSecureStorage();
    await secureStorage.write(
      key: 'atack_plus.account_context.v1',
      value: '{"v":1,"role_id":"owner"}',
    );

    await expectLater(
      AuthenticatedAccountLocalStorage(storage: secureStorage).read(),
      throwsA(isA<FormatException>()),
    );
  });

  test(
    'does not restore cached context without an authenticated session',
    () async {
      final accountStorage = AuthenticatedAccountLocalStorage();
      await accountStorage.write(account);
      final client = SupabaseClient('http://127.0.0.1:1', 'test-key');

      try {
        final restored = await AccountAuthService(
          client,
          accountStorage: accountStorage,
        ).currentAccount();
        expect(restored, isNull);
      } finally {
        await client.dispose();
      }
    },
  );
}
