import 'package:atack_plus/src/sync_device_credential_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const storeId = '123e4567-e89b-42d3-a456-426614174000';
  const ownerId = '123e4567-e89b-42d3-a456-426614174001';
  const sellerId = '123e4567-e89b-42d3-a456-426614174002';
  const credential = SyncDeviceCredential(
    storeId: storeId,
    userId: sellerId,
    deviceId: '123e4567-e89b-42d3-a456-426614174003',
    deviceToken:
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
  );

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('stores credentials independently for each account on one device', () async {
    final storage = SyncDeviceCredentialStorage();
    await storage.write(credential);
    await storage.write(
      const SyncDeviceCredential(
        storeId: storeId,
        userId: ownerId,
        deviceId: '123e4567-e89b-42d3-a456-426614174004',
        deviceToken:
            'abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789',
      ),
    );

    final restoredSeller = await storage.read(storeId, sellerId);
    expect(restoredSeller?.storeId, credential.storeId);
    expect(restoredSeller?.userId, credential.userId);
    expect(restoredSeller?.deviceId, credential.deviceId);
    expect(restoredSeller?.deviceToken, credential.deviceToken);
    expect(
      (await storage.read(storeId, ownerId))?.deviceId,
      '123e4567-e89b-42d3-a456-426614174004',
    );
  });

  test('does not accept malformed or corrupted device credentials', () async {
    final storage = SyncDeviceCredentialStorage();
    const invalid = SyncDeviceCredential(
      storeId: storeId,
      userId: sellerId,
      deviceId: 'invalid',
      deviceToken: 'invalid',
    );
    await expectLater(storage.write(invalid), throwsFormatException);

    FlutterSecureStorage.setMockInitialValues({
      'atack_plus.sync_device.v1.$storeId.$sellerId': 'not-json',
    });
    await expectLater(
      SyncDeviceCredentialStorage().read(storeId, sellerId),
      throwsFormatException,
    );
  });
}
