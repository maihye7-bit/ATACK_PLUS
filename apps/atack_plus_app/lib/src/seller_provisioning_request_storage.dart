import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'seller_identity.dart';

class PendingSellerProvisioningRequest {
  const PendingSellerProvisioningRequest({
    required this.idempotencyKey,
    required this.storeId,
    required this.ownerUserId,
    required this.fullName,
    required this.phone,
  });

  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  final String idempotencyKey;
  final String storeId;
  final String ownerUserId;
  final String fullName;
  final String phone;

  void validate() {
    if (!_uuid.hasMatch(idempotencyKey) ||
        !_uuid.hasMatch(storeId) ||
        !_uuid.hasMatch(ownerUserId)) {
      throw const FormatException('Invalid pending seller request identity');
    }
    if (fullName.trim() != fullName ||
        fullName.length < 2 ||
        fullName.length > 160 ||
        SellerIdentity.normalizePhone(phone) != phone) {
      throw const FormatException('Invalid pending seller request data');
    }
  }

  Map<String, Object> toJson() => {
    'v': 1,
    'idempotency_key': idempotencyKey,
    'store_id': storeId,
    'owner_user_id': ownerUserId,
    'full_name': fullName,
    'phone': phone,
  };

  static PendingSellerProvisioningRequest fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.length != 6 ||
        value['v'] != 1 ||
        value['idempotency_key'] is! String ||
        value['store_id'] is! String ||
        value['owner_user_id'] is! String ||
        value['full_name'] is! String ||
        value['phone'] is! String) {
      throw const FormatException('Stored pending seller request is invalid');
    }
    final request = PendingSellerProvisioningRequest(
      idempotencyKey: value['idempotency_key'] as String,
      storeId: value['store_id'] as String,
      ownerUserId: value['owner_user_id'] as String,
      fullName: value['full_name'] as String,
      phone: value['phone'] as String,
    );
    request.validate();
    return request;
  }
}

class SellerProvisioningRequestStorage {
  SellerProvisioningRequestStorage({FlutterSecureStorage? storage})
    : _storage = storage ?? FlutterSecureStorage();

  static const _keyPrefix = 'atack_plus.seller_provisioning_request.v1';

  final FlutterSecureStorage _storage;

  Future<PendingSellerProvisioningRequest?> read({
    required String storeId,
    required String ownerUserId,
  }) async {
    final encoded = await _storage.read(
      key: _key(storeId: storeId, ownerUserId: ownerUserId),
    );
    if (encoded == null) return null;

    final Object? decoded;
    try {
      decoded = jsonDecode(encoded);
    } on FormatException {
      throw const FormatException('Stored pending seller request is corrupted');
    }
    final request = PendingSellerProvisioningRequest.fromJson(decoded);
    if (request.storeId != storeId || request.ownerUserId != ownerUserId) {
      throw const FormatException(
        'Stored pending seller request belongs to another account',
      );
    }
    return request;
  }

  Future<void> write(PendingSellerProvisioningRequest request) async {
    request.validate();
    await _storage.write(
      key: _key(storeId: request.storeId, ownerUserId: request.ownerUserId),
      value: jsonEncode(request.toJson()),
    );
  }

  Future<T> persistBeforeSend<T>(
    PendingSellerProvisioningRequest request,
    Future<T> Function() send,
  ) async {
    await write(request);
    return send();
  }

  Future<void> delete({required String storeId, required String ownerUserId}) =>
      _storage.delete(
        key: _key(storeId: storeId, ownerUserId: ownerUserId),
      );

  String _key({required String storeId, required String ownerUserId}) {
    if (!PendingSellerProvisioningRequest._uuid.hasMatch(storeId) ||
        !PendingSellerProvisioningRequest._uuid.hasMatch(ownerUserId)) {
      throw const FormatException('Invalid seller request storage identity');
    }
    return '$_keyPrefix.$storeId.$ownerUserId';
  }
}
