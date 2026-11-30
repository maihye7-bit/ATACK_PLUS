import 'package:atack_plus/src/owner_device_secure_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const credential = OwnerDeviceCredential(
    storeId: '123e4567-e89b-42d3-a456-426614174000',
    deviceId: '123e4567-e89b-42d3-a456-426614174001',
    deviceToken:
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
  );

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('round-trips a validated device credential', () async {
    final storage = OwnerDeviceSecureStorage();

    await storage.write(credential);

    expect(await storage.read(), isA<OwnerDeviceCredential>());
    final restored = await storage.read();
    expect(restored?.storeId, credential.storeId);
    expect(restored?.deviceId, credential.deviceId);
    expect(restored?.deviceToken, credential.deviceToken);
  });

  test('returns null when no device has been paired', () async {
    expect(await OwnerDeviceSecureStorage().read(), isNull);
  });

  test('rejects malformed device tokens before persistence', () async {
    final storage = OwnerDeviceSecureStorage();
    const invalid = OwnerDeviceCredential(
      storeId: credential.storeId,
      deviceId: credential.deviceId,
      deviceToken: 'not-a-token',
    );

    expect(() => storage.write(invalid), throwsFormatException);
    expect(await storage.read(), isNull);
  });

  test('does not silently accept corrupted stored data', () async {
    FlutterSecureStorage.setMockInitialValues({
      'owner_device_pairing_v1': 'not-json',
    });

    expect(
      () => OwnerDeviceSecureStorage().read(),
      throwsFormatException,
    );
  });

  test('clears only the ATACK PLUS device credential entry', () async {
    FlutterSecureStorage.setMockInitialValues({
      'unrelated_app_value': 'keep-me',
    });
    final storage = OwnerDeviceSecureStorage();
    await storage.write(credential);

    await storage.clear();

    expect(await storage.read(), isNull);
    expect(
      await const FlutterSecureStorage().read(key: 'unrelated_app_value'),
      'keep-me',
    );
  });
}
