import 'package:atack_plus/src/owner_store_locator.dart';
import 'package:atack_plus/src/seller_identity.dart';
import 'package:atack_plus/src/sync_device_credential_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SellerProfile {
  const SellerProfile({
    required this.userId,
    required this.fullName,
    required this.phone,
    required this.isActive,
  });

  final String userId;
  final String fullName;
  final String? phone;
  final bool isActive;
}

class SellerProvisioningResult {
  const SellerProvisioningResult({
    required this.userId,
    required this.fullName,
    required this.phone,
    required this.temporaryPassword,
  });

  final String userId;
  final String fullName;
  final String phone;
  final String temporaryPassword;
}

class AuthenticatedAccount {
  const AuthenticatedAccount({
    required this.authUserId,
    required this.userId,
    required this.storeId,
    required this.fullName,
    required this.roleId,
    this.phone,
  });

  final String authUserId;
  final String userId;
  final String storeId;
  final String fullName;
  final String roleId;
  final String? phone;

  bool get isOwner => roleId == 'owner';
  bool get isSeller => roleId == 'cashier';
}

class AccountAuthFailure implements Exception {
  const AccountAuthFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class AccountAuthGateway {
  Future<AuthenticatedAccount> signInOwner({
    required String qrPayload,
    required String password,
  });

  Future<AuthenticatedAccount> signInSeller({
    required String phone,
    required String password,
  });

  Future<AuthenticatedAccount?> currentAccount();

  Future<void> signOut();
}

class AccountAuthService implements AccountAuthGateway {
  AccountAuthService(this._client, {SyncDeviceCredentialStorage? deviceStorage})
    : _deviceStorage = deviceStorage ?? SyncDeviceCredentialStorage();

  final SupabaseClient _client;
  final SyncDeviceCredentialStorage _deviceStorage;

  SupabaseClient get client => _client;

  @override
  Future<AuthenticatedAccount> signInOwner({
    required String qrPayload,
    required String password,
  }) async {
    final locator = OwnerStoreLocator.parseQrPayload(qrPayload);
    final user = await _signIn(
      email: locator.internalAuthEmail,
      password: password,
    );
    final account = await _loadAccount(user);
    if (!account.isOwner || account.storeId != locator.storeId) {
      await _client.auth.signOut();
      throw const AccountAuthFailure('بيانات المتجر لا تطابق حساب مالك نشطاً.');
    }
    return account;
  }

  @override
  Future<AuthenticatedAccount> signInSeller({
    required String phone,
    required String password,
  }) async {
    final normalizedPhone = SellerIdentity.normalizePhone(phone);
    final user = await _signIn(
      email: SellerIdentity.authEmail(normalizedPhone),
      password: password,
    );
    final account = await _loadAccount(user);
    if (!account.isSeller || account.phone == null) {
      await _client.auth.signOut();
      throw const AccountAuthFailure('حساب البائع غير نشط أو غير مهيأ.');
    }
    return account;
  }

  @override
  Future<AuthenticatedAccount?> currentAccount() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;
    return _loadAccount(user);
  }

  @override
  Future<void> signOut() => _client.auth.signOut();

  Future<List<SellerProfile>> listSellers(String storeId) async {
    final roleRows = await _client
        .from('user_roles')
        .select('user_id')
        .eq('role_id', 'cashier');
    final sellerIds = roleRows
        .map((row) => row['user_id'])
        .whereType<String>()
        .toList();
    if (sellerIds.isEmpty) return const [];

    final rows = await _client
        .from('users')
        .select('id, full_name, phone, is_active')
        .eq('store_id', storeId)
        .inFilter('id', sellerIds)
        .order('full_name');
    return rows.map((row) {
      final id = row['id'];
      final fullName = row['full_name'];
      final phone = row['phone'];
      final isActive = row['is_active'];
      if (id is! String ||
          fullName is! String ||
          (phone != null && phone is! String) ||
          isActive is! bool) {
        throw const AccountAuthFailure('بيانات قائمة البائعين غير صالحة.');
      }
      return SellerProfile(
        userId: id,
        fullName: fullName,
        phone: phone is String ? phone : null,
        isActive: isActive,
      );
    }).toList();
  }

  Future<SellerProvisioningResult> createSeller({
    required String idempotencyKey,
    required String fullName,
    required String phone,
  }) async {
    final normalizedPhone = SellerIdentity.normalizePhone(phone);
    final response = await _client.functions.invoke(
      'create-seller-account',
      body: {
        'idempotency_key': idempotencyKey,
        'full_name': fullName.trim(),
        'phone': normalizedPhone,
      },
    );
    final data = response.data;
    if (data is! Map<String, dynamic> ||
        data['user_id'] is! String ||
        data['full_name'] is! String ||
        data['phone'] is! String ||
        data['temporary_password'] is! String) {
      throw const AccountAuthFailure('استجابة إنشاء حساب البائع غير مكتملة.');
    }
    return SellerProvisioningResult(
      userId: data['user_id'] as String,
      fullName: data['full_name'] as String,
      phone: data['phone'] as String,
      temporaryPassword: data['temporary_password'] as String,
    );
  }

  Future<SyncDeviceCredential> registerDevice({
    required String storeId,
    required String targetUserId,
    required String deviceName,
    required String deviceType,
  }) async {
    final response = await _client.rpc(
      'register_sync_device',
      params: {
        'p_target_user_id': targetUserId,
        'p_device_name': deviceName,
        'p_device_type': deviceType,
      },
    );
    if (response is! Map<String, dynamic> ||
        response['success'] != true ||
        response['device_id'] is! String ||
        response['assigned_user_id'] != targetUserId ||
        response['device_token'] is! String) {
      throw const AccountAuthFailure(
        'لم يرجع الخادم بيانات اعتماد جهاز صالحة.',
      );
    }

    final credential = SyncDeviceCredential(
      storeId: storeId,
      userId: targetUserId,
      deviceId: response['device_id'] as String,
      deviceToken: response['device_token'] as String,
    );
    await _deviceStorage.write(credential);
    return credential;
  }

  Future<SyncDeviceCredential?> deviceCredential(
    AuthenticatedAccount account,
  ) => _deviceStorage.read(account.storeId, account.userId);

  Future<User> _signIn({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signInWithPassword(
        email: email,
        password: password,
      );
      final user = response.user;
      if (user == null) {
        throw const AccountAuthFailure('تعذر التحقق من الحساب.');
      }
      return user;
    } on AuthException {
      throw const AccountAuthFailure(
        'تعذر تسجيل الدخول. تحقق من البيانات والاتصال ثم أعد المحاولة.',
      );
    }
  }

  Future<AuthenticatedAccount> _loadAccount(User user) async {
    final Object? response;
    try {
      response = await _client.rpc('get_my_account_context');
    } on PostgrestException {
      throw const AccountAuthFailure(
        'تعذر تحميل صلاحيات الحساب. تحقق من إعداد قاعدة البيانات.',
      );
    }

    if (response is! Map<String, dynamic>) {
      throw const AccountAuthFailure('بيانات الحساب غير مكتملة.');
    }
    final userId = response['user_id'];
    final storeId = response['store_id'];
    final fullName = response['full_name'];
    final roleId = response['role_id'];
    final phone = response['phone'];
    if (userId is! String ||
        storeId is! String ||
        fullName is! String ||
        roleId is! String ||
        (phone != null && phone is! String) ||
        (roleId != 'owner' && roleId != 'cashier')) {
      throw const AccountAuthFailure('بيانات الحساب غير صالحة.');
    }

    return AuthenticatedAccount(
      authUserId: user.id,
      userId: userId,
      storeId: storeId,
      fullName: fullName,
      roleId: roleId,
      phone: phone is String ? phone : null,
    );
  }
}
