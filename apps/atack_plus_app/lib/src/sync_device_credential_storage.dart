import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SyncDeviceCredential {
  const SyncDeviceCredential({
    required this.storeId,
    required this.userId,
    required this.deviceId,
    required this.deviceToken,
  });

  final String storeId;
  final String userId;
  final String deviceId;
  final String deviceToken;

  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );
  static final _token = RegExp(r'^[0-9a-f]{64}$');

  void validate() {
    if (!_uuid.hasMatch(storeId) ||
        !_uuid.hasMatch(userId) ||
        !_uuid.hasMatch(deviceId) ||
        !_token.hasMatch(deviceToken)) {
      throw const FormatException('Invalid sync device credential');
    }
  }

  Map<String, Object> toJson() => {
    'v': 1,
    'store_id': storeId,
    'user_id': userId,
    'device_id': deviceId,
    'device_token': deviceToken,
  };

  static SyncDeviceCredential fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.length != 5 ||
        value['v'] != 1 ||
        value['store_id'] is! String ||
        value['user_id'] is! String ||
        value['device_id'] is! String ||
        value['device_token'] is! String) {
      throw const FormatException('Stored sync device credential is invalid');
    }
    final credential = SyncDeviceCredential(
      storeId: value['store_id'] as String,
      userId: value['user_id'] as String,
      deviceId: value['device_id'] as String,
      deviceToken: value['device_token'] as String,
    );
    credential.validate();
    return credential;
  }
}

class SyncDeviceCredentialStorage {
  SyncDeviceCredentialStorage({FlutterSecureStorage? storage})
    : _storage = storage ?? FlutterSecureStorage();

  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  final FlutterSecureStorage _storage;

  Future<void> write(SyncDeviceCredential credential) async {
    credential.validate();
    await _storage.write(
      key: _key(credential.storeId, credential.userId),
      value: jsonEncode(credential.toJson()),
    );
  }

  Future<SyncDeviceCredential?> read(String storeId, String userId) async {
    final encoded = await _storage.read(key: _key(storeId, userId));
    if (encoded == null) return null;

    final Object? decoded;
    try {
      decoded = jsonDecode(encoded);
    } on FormatException {
      throw const FormatException('Stored sync device credential is corrupted');
    }
    final credential = SyncDeviceCredential.fromJson(decoded);
    if (credential.storeId != storeId || credential.userId != userId) {
      throw const FormatException('Stored sync device identity does not match');
    }
    return credential;
  }

  String _key(String storeId, String userId) {
    if (!_uuid.hasMatch(storeId) || !_uuid.hasMatch(userId)) {
      throw const FormatException('Invalid sync device account identity');
    }
    return 'atack_plus.sync_device.v1.$storeId.$userId';
  }
}
