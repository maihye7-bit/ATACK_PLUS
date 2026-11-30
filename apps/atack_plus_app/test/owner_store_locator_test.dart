import 'package:flutter_test/flutter_test.dart';
import 'package:atack_plus/src/owner_store_locator.dart';

void main() {
  const storeId = '550e8400-e29b-41d4-a716-446655440000';
  const validPayload =
      '{"v":1,"store_id":"550e8400-e29b-41d4-a716-446655440000"}';

  group('OwnerStoreLocator', () {
    test('parses v1 and derives the internal Auth email', () {
      final locator = OwnerStoreLocator.parseQrPayload(validPayload);
      expect(locator.storeId, storeId);
      expect(locator.internalAuthEmail, 'owner-$storeId@auth.atack.invalid');
    });

    test('encodes canonical v1 payload and round-trips', () {
      expect(OwnerStoreLocator.encodeQrPayload(storeId), validPayload);
      expect(
        OwnerStoreLocator.parseQrPayload(
          OwnerStoreLocator.encodeQrPayload(storeId),
        ).storeId,
        storeId,
      );
    });

    test('rejects malformed and non-object JSON', () {
      expect(
        () => OwnerStoreLocator.parseQrPayload('{not-json'),
        throwsFormatException,
      );
      expect(
        () => OwnerStoreLocator.parseQrPayload('[]'),
        throwsFormatException,
      );
    });

    test('rejects unsupported version', () {
      expect(
        () => OwnerStoreLocator.parseQrPayload('{"v":2,"store_id":"$storeId"}'),
        throwsFormatException,
      );
    });

    test('rejects missing and extra fields', () {
      expect(
        () => OwnerStoreLocator.parseQrPayload('{"v":1}'),
        throwsFormatException,
      );
      expect(
        () => OwnerStoreLocator.parseQrPayload(
          '{"v":1,"store_id":"$storeId","token":"secret"}',
        ),
        throwsFormatException,
      );
    });

    test('rejects wrong field types', () {
      expect(
        () =>
            OwnerStoreLocator.parseQrPayload('{"v":"1","store_id":"$storeId"}'),
        throwsFormatException,
      );
      expect(
        () =>
            OwnerStoreLocator.parseQrPayload('{"v":1.0,"store_id":"$storeId"}'),
        throwsFormatException,
      );
      expect(
        () => OwnerStoreLocator.parseQrPayload('{"v":1,"store_id":123}'),
        throwsFormatException,
      );
    });

    test('rejects uppercase and non-v4 UUIDs', () {
      expect(
        () => OwnerStoreLocator.parseQrPayload(
          '{"v":1,"store_id":"${storeId.toUpperCase()}"}',
        ),
        throwsFormatException,
      );
      expect(
        () => OwnerStoreLocator.encodeQrPayload(
          '550e8400-e29b-11d4-a716-446655440000',
        ),
        throwsFormatException,
      );
    });

    test('rejects invalid UUID variant bits', () {
      expect(
        () => OwnerStoreLocator.encodeQrPayload(
          '550e8400-e29b-41d4-7116-446655440000',
        ),
        throwsFormatException,
      );
    });

    test('locator remains a non-secret identifier', () {
      final locator = OwnerStoreLocator.parseQrPayload(validPayload);
      expect(locator.internalAuthEmail, startsWith('owner-'));
      expect(locator.internalAuthEmail, endsWith('@auth.atack.invalid'));
    });
  });
}
