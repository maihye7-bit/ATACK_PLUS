import 'package:atack_plus/src/seller_provisioning_request_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

const _storeId = '123e4567-e89b-42d3-a456-426614174000';
const _ownerUserId = '123e4567-e89b-42d3-a456-426614174001';
const _otherOwnerUserId = '123e4567-e89b-42d3-a456-426614174002';
const _request = PendingSellerProvisioningRequest(
  idempotencyKey: '123e4567-e89b-42d3-a456-426614174003',
  storeId: _storeId,
  ownerUserId: _ownerUserId,
  fullName: 'Test Seller',
  phone: '+213550123456',
);

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  test(
    'persists the original request before invoking the network callback',
    () async {
      final storage = SellerProvisioningRequestStorage();

      final result = await storage.persistBeforeSend(_request, () async {
        final saved = await storage.read(
          storeId: _storeId,
          ownerUserId: _ownerUserId,
        );
        expect(saved?.idempotencyKey, _request.idempotencyKey);
        expect(saved?.fullName, _request.fullName);
        expect(saved?.phone, _request.phone);
        return 'sent';
      });

      expect(result, 'sent');
    },
  );

  test('retains the request when the network callback fails', () async {
    final storage = SellerProvisioningRequestStorage();

    await expectLater(
      storage.persistBeforeSend(_request, () async {
        throw StateError('simulated lost response');
      }),
      throwsStateError,
    );

    final restored = await storage.read(
      storeId: _storeId,
      ownerUserId: _ownerUserId,
    );
    expect(restored?.idempotencyKey, _request.idempotencyKey);
  });

  test('scopes pending requests to the owner and store', () async {
    final storage = SellerProvisioningRequestStorage();
    await storage.write(_request);

    expect(
      await storage.read(storeId: _storeId, ownerUserId: _otherOwnerUserId),
      isNull,
    );
    expect(
      await storage.read(
        storeId: '223e4567-e89b-42d3-a456-426614174000',
        ownerUserId: _ownerUserId,
      ),
      isNull,
    );
  });

  test('rejects invalid and corrupted pending requests', () async {
    final storage = SellerProvisioningRequestStorage();
    const invalid = PendingSellerProvisioningRequest(
      idempotencyKey: '123e4567-e89b-42d3-a456-426614174003',
      storeId: _storeId,
      ownerUserId: _ownerUserId,
      fullName: 'Test Seller',
      phone: 'not-a-phone',
    );
    await expectLater(storage.write(invalid), throwsFormatException);

    FlutterSecureStorage.setMockInitialValues({
      'atack_plus.seller_provisioning_request.v1.$_storeId.$_ownerUserId':
          'not-json',
    });
    await expectLater(
      SellerProvisioningRequestStorage().read(
        storeId: _storeId,
        ownerUserId: _ownerUserId,
      ),
      throwsFormatException,
    );
  });
}
