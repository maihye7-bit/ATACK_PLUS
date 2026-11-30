import 'dart:convert';

/// A non-secret locator for one ATACK PLUS store.
/// It identifies an account; it never authenticates or authorizes access.
final class OwnerStoreLocator {
  const OwnerStoreLocator._(this.storeId);

  static const int currentVersion = 1;
  static const String authEmailDomain = 'auth.atack.invalid';
  static final RegExp _uuidV4 = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  final String storeId;
  String get internalAuthEmail => 'owner-$storeId@$authEmailDomain';

  static OwnerStoreLocator parseQrPayload(String payload) {
    final Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } on FormatException {
      throw const FormatException('Invalid store QR payload');
    }

    if (decoded is! Map<String, dynamic> ||
        decoded.length != 2 ||
        !decoded.containsKey('v') ||
        !decoded.containsKey('store_id') ||
        decoded['v'] is! int ||
        decoded['v'] != currentVersion ||
        decoded['store_id'] is! String) {
      throw const FormatException('Unsupported or invalid store QR payload');
    }

    final storeId = decoded['store_id'] as String;
    if (!_uuidV4.hasMatch(storeId)) {
      throw const FormatException('Store locator must be a lowercase UUIDv4');
    }
    return OwnerStoreLocator._(storeId);
  }

  /// Canonical encoder for tests and trusted setup/export code only.
  /// This does not create or provision a store from the client.
  static String encodeQrPayload(String storeId) {
    if (!_uuidV4.hasMatch(storeId)) {
      throw const FormatException('Store locator must be a lowercase UUIDv4');
    }
    return jsonEncode(<String, Object>{
      'v': currentVersion,
      'store_id': storeId,
    });
  }

  @override
  bool operator ==(Object other) =>
      other is OwnerStoreLocator && other.storeId == storeId;

  @override
  int get hashCode => storeId.hashCode;
}
