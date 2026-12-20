import 'dart:async';
import 'dart:io';

import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/app_design_system.dart';
import 'package:atack_plus/src/seller_identity.dart';
import 'package:atack_plus/src/seller_provisioning_request_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class OwnerSellerManagementPage extends StatefulWidget {
  const OwnerSellerManagementPage({
    required this.account,
    required this.service,
    required this.onSignedOut,
    this.provisioningRequestStorage,
    super.key,
  });

  final AuthenticatedAccount account;
  final AccountAuthService service;
  final VoidCallback onSignedOut;
  final SellerProvisioningRequestStorage? provisioningRequestStorage;

  @override
  State<OwnerSellerManagementPage> createState() =>
      _OwnerSellerManagementPageState();
}

class _OwnerSellerManagementPageState extends State<OwnerSellerManagementPage> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _uuid = const Uuid();
  late final SellerProvisioningRequestStorage _provisioningRequestStorage;

  late Future<List<SellerProfile>> _sellers;
  late Future<List<Map<String, dynamic>>> _pendingReturnSettlements;
  late Future<PendingSellerProvisioningRequest?> _pendingSellerRequest;
  final Map<String, String> _settlementOperationIds = {};
  String? _settlingReturnId;
  bool _isCreating = false;
  bool _isRegisteringDevice = false;
  String? _deviceMessage;
  String? _deviceError;

  @override
  void initState() {
    super.initState();
    _provisioningRequestStorage =
        widget.provisioningRequestStorage ?? SellerProvisioningRequestStorage();
    _sellers = widget.service.listSellers(widget.account.storeId);
    _pendingReturnSettlements = _loadPendingReturnSettlements();
    _pendingSellerRequest = _loadPendingSellerRequest();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<PendingSellerProvisioningRequest?> _loadPendingSellerRequest() {
    return _provisioningRequestStorage
        .read(
          storeId: widget.account.storeId,
          ownerUserId: widget.account.userId,
        )
        .then((request) {
          if (request != null && mounted) {
            _nameController.text = request.fullName;
            _phoneController.text = request.phone;
          }
          return request;
        });
  }

  void _retryLoadingPendingSellerRequest() {
    setState(() {
      _pendingSellerRequest = _loadPendingSellerRequest();
    });
  }

  Future<void> _refreshSellers() async {
    setState(() {
      _sellers = widget.service.listSellers(widget.account.storeId);
    });
    await _sellers;
  }

  Future<List<Map<String, dynamic>>> _loadPendingReturnSettlements() async {
    final rows = await Supabase.instance.client
        .from('sales_returns')
        .select('id,return_number,original_invoice_id,total_amount,created_at')
        .eq('store_id', widget.account.storeId)
        .eq('refund_method', 'OWNER_SETTLEMENT')
        .eq('settled_amount', 0)
        .gt('total_amount', 0)
        .order('created_at');
    return rows;
  }

  Future<void> _refreshPendingReturnSettlements() async {
    setState(() {
      _pendingReturnSettlements = _loadPendingReturnSettlements();
    });
    await _pendingReturnSettlements;
  }

  Future<void> _settleAnonymousReturn(Map<String, dynamic> returnRecord) async {
    final returnId = returnRecord['id'];
    if (returnId is! String || _settlingReturnId != null) return;
    final returnNumber = returnRecord['return_number']?.toString() ?? returnId;
    final amount = returnRecord['total_amount']?.toString() ?? '—';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تأكيد صرف المرتجع'),
        content: Text(
          'سيُصرف مبلغ $amount نقداً للمرتجع $returnNumber. '
          'لا يمكن صرف هذا الالتزام مرة أخرى.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('تأكيد الصرف'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final operationId = _settlementOperationIds.putIfAbsent(returnId, _uuid.v4);
    setState(() => _settlingReturnId = returnId);
    try {
      final result = await Supabase.instance.client.rpc(
        'process_customer_return_settlement',
        params: {
          'p_store_id': widget.account.storeId,
          'p_operation_id': operationId,
          'p_payload': {'return_id': returnId},
        },
      );
      if (!mounted) return;
      if (result is! Map<String, dynamic> || result['success'] != true) {
        _showMessage(
          'لم يؤكد الخادم صرف المرتجع؛ راجع الحالة قبل المحاولة مجدداً.',
        );
        return;
      }
      _settlementOperationIds.remove(returnId);
      setState(() {
        _pendingReturnSettlements = _loadPendingReturnSettlements();
      });
      if (mounted) _showMessage('تم تسجيل صرف المرتجع وتوازنه محاسبياً.');
    } on PostgrestException catch (error) {
      _showMessage('تعذر صرف المرتجع: ${error.message}');
    } finally {
      if (mounted) setState(() => _settlingReturnId = null);
    }
  }

  Future<void> _createSeller() async {
    if (_isCreating) return;
    setState(() => _isCreating = true);
    try {
      final restoredRequest = await _pendingSellerRequest;
      late final PendingSellerProvisioningRequest request;
      if (restoredRequest != null) {
        request = restoredRequest;
      } else {
        final fullName = _nameController.text.trim();
        if (fullName.length < 2 || fullName.length > 160) {
          _showMessage('أدخل اسماً من حرفين إلى 160 حرفاً.');
          return;
        }
        request = PendingSellerProvisioningRequest(
          idempotencyKey: _uuid.v4(),
          storeId: widget.account.storeId,
          ownerUserId: widget.account.userId,
          fullName: fullName,
          phone: SellerIdentity.normalizePhone(_phoneController.text.trim()),
        );
      }

      final result = await _provisioningRequestStorage.persistBeforeSend(
        request,
        () {
          if (restoredRequest == null && mounted) {
            setState(() {
              _pendingSellerRequest = Future.value(request);
            });
          }
          return widget.service.createSeller(
            idempotencyKey: request.idempotencyKey,
            fullName: request.fullName,
            phone: request.phone,
          );
        },
      );
      if (!mounted) return;
      final acknowledged = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: const Text('تم إنشاء حساب البائع'),
            content: SelectableText(
              'الاسم: ${result.fullName}\n'
              'الهاتف: ${result.phone}\n\n'
              'كلمة المرور المؤقتة:\n'
              '${result.temporaryPassword}\n\n'
              'احفظها وسلّمها للبائع بأمان. لا تُرسل عبر SMS. '
              'إذا اخترت المتابعة لاحقاً، يمكنك استعادة النتيجة من هذا الجهاز.',
              textDirection: TextDirection.ltr,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('المتابعة لاحقاً'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('حفظت كلمة المرور بأمان'),
              ),
            ],
          ),
        ),
      );
      if (!mounted) return;
      if (acknowledged == true) {
        await _clearPendingSellerRequest(clearFields: true);
      }
      if (!mounted) return;
      try {
        await _refreshSellers();
      } on PostgrestException {
        _showMessage(
          'تم إنشاء الحساب وتسليم نتيجة كلمة المرور، لكن تعذر تحديث قائمة البائعين.',
        );
      }
    } on SocketException {
      _showMessage(
        'لم يصل رد الخادم. حُفظ الطلب؛ أعد المحاولة بالبيانات نفسها لاستعادة النتيجة.',
      );
    } on TimeoutException {
      _showMessage(
        'انتهت مهلة الخادم. حُفظ الطلب؛ أعد المحاولة بالبيانات نفسها لاستعادة النتيجة.',
      );
    } on AccountAuthFailure catch (error) {
      _showMessage(error.message);
    } on FormatException catch (error) {
      _showMessage(error.message);
    } on FunctionException catch (error) {
      if (_functionErrorCode(error) == 'seller_phone_in_use') {
        await _clearPendingSellerRequest(clearFields: false);
      }
      _showMessage(_functionErrorMessage(error));
    } on PostgrestException {
      _showMessage(
        'تعذر إنشاء الحساب من الخادم. أعد المحاولة بعد التحقق من الاتصال.',
      );
    } on PlatformException {
      _showMessage(
        'تعذر حفظ أو استرجاع طلب إنشاء البائع بأمان. لم يبدأ طلب جديد دون حفظه.',
      );
    } finally {
      if (mounted) setState(() => _isCreating = false);
    }
  }

  Future<void> _clearPendingSellerRequest({required bool clearFields}) async {
    try {
      await _provisioningRequestStorage.delete(
        storeId: widget.account.storeId,
        ownerUserId: widget.account.userId,
      );
    } on PlatformException {
      if (mounted) {
        _showMessage(
          'تعذر حذف سجل الطلب الآمن؛ سيبقى قابلاً للاستعادة للمالك نفسه.',
        );
      }
      return;
    }

    if (!mounted) return;
    if (clearFields) {
      _nameController.clear();
      _phoneController.clear();
    }
    setState(() {
      _pendingSellerRequest = Future.value(null);
    });
  }

  String? _functionErrorCode(FunctionException error) {
    final details = error.details;
    return details is Map<String, dynamic> && details['error'] is String
        ? details['error'] as String
        : null;
  }

  String _functionErrorMessage(FunctionException error) {
    switch (_functionErrorCode(error)) {
      case 'seller_phone_in_use':
        return 'رقم الهاتف مرتبط مسبقاً بحساب في ATACK PLUS.';
      case 'idempotency_key_reused':
        return 'تغيرت بيانات الطلب. راجع البيانات وأعد المحاولة.';
      case 'owner_permission_required':
        return 'هذه العملية متاحة لمالك المتجر فقط.';
      case 'auth_identity_conflict':
        return 'تعذر التحقق من هوية الهاتف؛ لم يتم تغيير الحساب الموجود.';
    }
    return 'تعذر إنشاء الحساب. احتفظ بالبيانات وأعد المحاولة.';
  }

  Future<void> _registerDevice({
    required String userId,
    required String userName,
  }) async {
    if (_isRegisteringDevice) return;
    setState(() {
      _isRegisteringDevice = true;
      _deviceError = null;
      _deviceMessage = null;
    });
    try {
      final existing = await widget.service.deviceCredential(widget.account);
      if (userId == widget.account.userId && existing != null) {
        setState(() => _deviceMessage = 'هذا الجهاز مسجل لحساب المالك.');
        return;
      }
      final type = switch (defaultTargetPlatform) {
        TargetPlatform.android || TargetPlatform.iOS => 'PHONE',
        TargetPlatform.windows ||
        TargetPlatform.linux ||
        TargetPlatform.macOS => 'DESKTOP',
        _ => 'DESKTOP',
      };
      final suffix = _uuid.v4().replaceAll('-', '').substring(0, 10);
      await widget.service.registerDevice(
        storeId: widget.account.storeId,
        targetUserId: userId,
        deviceName: 'ATACK PLUS $suffix',
        deviceType: type,
      );
      if (mounted) {
        setState(
          () => _deviceMessage =
              'تم ربط هذا الجهاز بـ$userName. سجّل خروج المالك ثم ادخل بحساب البائع.',
        );
      }
    } on AccountAuthFailure catch (error) {
      if (mounted) setState(() => _deviceError = error.message);
    } on PostgrestException {
      if (mounted) {
        setState(
          () => _deviceError =
              'تعذر ربط الجهاز. تحقق من صلاحية sync.manage والاتصال.',
        );
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _deviceError = error.message);
    } finally {
      if (mounted) setState(() => _isRegisteringDevice = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Widget _buildSellerProvisioningForm() {
    return FutureBuilder<PendingSellerProvisioningRequest?>(
      future: _pendingSellerRequest,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _MessageCard(
                message: 'تعذر استرجاع طلب إنشاء سابق. لن يبدأ طلب جديد حتى يُقرأ الطلب بأمان.',
                isError: true,
              ),
              OutlinedButton(
                onPressed: _retryLoadingPendingSellerRequest,
                child: const Text('إعادة محاولة استرجاع الطلب'),
              ),
            ],
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }

        final pendingRequest = snapshot.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (pendingRequest != null) ...[
              const _MessageCard(
                message: 'يوجد طلب سابق غير مكتمل. ستُعاد محاولة الطلب نفسه لاسترجاع النتيجة؛ لا يمكن تغيير بياناته الآن.',
                isError: false,
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _nameController,
              readOnly: pendingRequest != null,
              decoration: const InputDecoration(labelText: 'الاسم الكامل'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phoneController,
              readOnly: pendingRequest != null,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'رقم الهاتف',
                hintText: '0550123456 أو +213...',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _isCreating ? null : _createSeller,
              icon: const Icon(Icons.person_add_alt_1),
              label: Text(
                _isCreating
                    ? 'جارٍ الإنشاء...'
                    : pendingRequest == null
                    ? 'إنشاء حساب'
                    : 'استعادة كلمة المرور',
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _signOut() async {
    await widget.service.signOut();
    if (mounted) widget.onSignedOut();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('إدارة البائعين'),
          actions: [
            IconButton(
              tooltip: 'تسجيل الخروج',
              onPressed: _signOut,
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'مرحباً ${widget.account.fullName}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            const Text(
              'إنشاء حسابات البائعين وربط أجهزة العمل. لا تُرسل كلمات المرور المؤقتة عبر SMS.',
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'التزامات المرتجعات المجهولة',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'تحديث الالتزامات',
                  onPressed: _refreshPendingReturnSettlements,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _pendingReturnSettlements,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const _MessageCard(
                    message: 'تعذر تحميل التزامات المرتجعات. تحقق من الاتصال والصلاحيات.',
                    isError: true,
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final returns = snapshot.data!;
                if (returns.isEmpty) {
                  return const Card(
                    child: Padding(
                      padding: EdgeInsets.all(18),
                      child: Text('لا توجد التزامات مرتجعات معلقة.'),
                    ),
                  );
                }
                return Column(
                  children: returns.map((returnRecord) {
                    final returnId = returnRecord['id']! as String;
                    final isSettling = _settlingReturnId == returnId;
                    return Card(
                      child: ListTile(
                        title: Text(
                          returnRecord['return_number']?.toString() ??
                              'مرتجع $returnId',
                        ),
                        subtitle: Text(
                          'المبلغ: ${returnRecord['total_amount']}',
                        ),
                        trailing: FilledButton(
                          onPressed: _settlingReturnId == null
                              ? () => _settleAnonymousReturn(returnRecord)
                              : null,
                          child: Text(
                            isSettling ? 'جارٍ الصرف...' : 'صرف نقداً',
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
            const SizedBox(height: 20),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'جهاز المالك',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    const Text('يسجل المالك الجهاز من حسابه وصلاحية المزامنة.'),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _isRegisteringDevice
                          ? null
                          : () => _registerDevice(
                              userId: widget.account.userId,
                              userName: 'المالك',
                            ),
                      icon: const Icon(Icons.phonelink_lock_outlined),
                      label: const Text('تسجيل جهاز المالك'),
                    ),
                  ],
                ),
              ),
            ),
            if (_deviceMessage != null)
              _MessageCard(message: _deviceMessage!, isError: false),
            if (_deviceError != null)
              _MessageCard(message: _deviceError!, isError: true),
            const SizedBox(height: 20),
            Text(
              'إنشاء حساب بائع',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            _buildSellerProvisioningForm(),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'حسابات البائعين',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'تحديث القائمة',
                  onPressed: _refreshSellers,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            FutureBuilder<List<SellerProfile>>(
              future: _sellers,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return _MessageCard(
                    message: 'تعذر تحميل قائمة البائعين. تحقق من الاتصال والصلاحيات.',
                    isError: true,
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final sellers = snapshot.data!;
                if (sellers.isEmpty) {
                  return const Card(
                    child: Padding(
                      padding: EdgeInsets.all(18),
                      child: Text('لا توجد حسابات بائعين حتى الآن.'),
                    ),
                  );
                }
                return Column(
                  children: sellers.map((seller) {
                    return Card(
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.person_outline),
                        ),
                        title: Text(seller.fullName),
                        subtitle: Text(
                          '${seller.phone ?? 'بدون رقم'} · '
                          '${seller.isActive ? 'نشط' : 'معطل'}',
                        ),
                        trailing: IconButton(
                          tooltip: 'ربط هذا الجهاز بالبائع',
                          onPressed: seller.isActive && !_isRegisteringDevice
                              ? () => _registerDevice(
                                  userId: seller.userId,
                                  userName: seller.fullName,
                                )
                              : null,
                          icon: const Icon(Icons.phonelink_setup),
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: isError ? AppColors.errorLight : AppColors.glass,
      child: Padding(padding: const EdgeInsets.all(14), child: Text(message)),
    );
  }
}
