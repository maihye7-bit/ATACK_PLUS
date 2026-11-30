import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The device-bound credential returned once by register_sync_device.
///
/// The raw token is a secret and must only be persisted through
/// [OwnerDeviceSecureStorage], never in SQLite, logs, preferences, or QR data.
final class OwnerDeviceCredential {
  const OwnerDeviceCredential({
    required this.storeId,
    required this.deviceId,
    required this.deviceToken,
  });

  final String storeId;
  final String deviceId;
  final String deviceToken;

  static final RegExp _storeUuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );
  static final RegExp _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );
  static final RegExp _token = RegExp(r'^[0-9a-f]{64}$');

  void validate() {
    if (!_storeUuid.hasMatch(storeId)) {
      throw const FormatException('Invalid store locator');
    }
    if (!_uuid.hasMatch(deviceId)) {
      throw const FormatException('Invalid device identifier');
    }
    if (!_token.hasMatch(deviceToken)) {
      throw const FormatException('Invalid device credential');
    }
  }

  Map<String, Object> toJson() => {
        'v': 1,
        'store_id': storeId,
        'device_id': deviceId,
        'device_token': deviceToken,
      };

  static OwnerDeviceCredential fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.length != 4 ||
        value['v'] is! int ||
        value['v'] != 1 ||
        value['store_id'] is! String ||
        value['device_id'] is! String ||
        value['device_token'] is! String) {
      throw const FormatException('Invalid stored device credential');
    }

    final credential = OwnerDeviceCredential(
      storeId: value['store_id'] as String,
      deviceId: value['device_id'] as String,
      deviceToken: value['device_token'] as String,
    );
    credential.validate();
    return credential;
  }
}

/// Platform-protected persistence for the device's one-time-issued token.
///
/// Android uses the plugin's encrypted Android Keystore-backed defaults;
/// Windows uses its platform implementation. Actual native behavior still
/// requires platform build and device-level verification.
final class OwnerDeviceSecureStorage {
  OwnerDeviceSecureStorage({FlutterSecureStorage? storage})
      : _storage = storage ?? FlutterSecureStorage();

  static const String _credentialKey = 'owner_device_pairing_v1';

  final FlutterSecureStorage _storage;

  Future<void> write(OwnerDeviceCredential credential) async {
    credential.validate();
    await _storage.write(
      key: _credentialKey,
      value: jsonEncode(credential.toJson()),
    );
  }

  Future<OwnerDeviceCredential?> read() async {
    final encoded = await _storage.read(key: _credentialKey);
    if (encoded == null) return null;

    final Object? decoded;
    try {
      decoded = jsonDecode(encoded);
    } on FormatException {
      throw const FormatException('Stored device credential is corrupted');
    }
    return OwnerDeviceCredential.fromJson(decoded);
  }

  Future<void> clear() => _storage.delete(key: _credentialKey);
}
