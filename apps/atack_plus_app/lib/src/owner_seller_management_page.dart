import 'dart:async';
import 'dart:io';

import 'package:atack_plus/l10n/app_localizations.dart';
import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/display_format.dart';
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
    final returnNumber = returnRecord['return_number']?.toString() ??
        AppLocalizations.of(context).sellerUnknownReturn;
    final amount = formatDisplayNumber(returnRecord['total_amount']);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context).sellerConfirmSettlement),
        content: Text(
           AppLocalizations.of(context).dialogContentSettlement(amount, returnNumber),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(AppLocalizations.of(context).sellerCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(AppLocalizations.of(context).sellerConfirmRefund),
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
          AppLocalizations.of(context).sellerServerDidNotConfirm,
        );
        return;
      }
      _settlementOperationIds.remove(returnId);
      setState(() {
        _pendingReturnSettlements = _loadPendingReturnSettlements();
      });
      if (mounted) _showMessage(AppLocalizations.of(context).sellerRefundRegistered);
    } on PostgrestException catch (error) {
      _showMessage('${AppLocalizations.of(context).sellerRefundError}: ${error.message}');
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
          _showMessage(AppLocalizations.of(context).sellerNameLengthError);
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
            title: Text(AppLocalizations.of(context).sellerCreateAccount),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(AppLocalizations.of(context).sellerNameLabel),
                SelectableText(
                  result.fullName,
                  textDirection: TextDirection.ltr,
                ),
                const SizedBox(height: 8),
                Text(AppLocalizations.of(context).sellerPhoneLabel),
                SelectableText(result.phone, textDirection: TextDirection.ltr),
                const SizedBox(height: 8),
                Text(AppLocalizations.of(context).sellerTemporaryPassword),
                SelectableText(
                  result.temporaryPassword,
                  textDirection: TextDirection.ltr,
                ),
                const SizedBox(height: 12),
                Text(
                   AppLocalizations.of(context).sellerPersistError,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(AppLocalizations.of(context).sellerContinueLater),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(AppLocalizations.of(context).sellerSavedPassword),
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
          AppLocalizations.of(context).sellerRefreshListError,
        );
      }
    } on SocketException {
      _showMessage(
        AppLocalizations.of(context).sellerNoServerResponse,
      );
    } on TimeoutException {
      _showMessage(
        AppLocalizations.of(context).sellerServerTimeout,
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
        AppLocalizations.of(context).sellerAccountCreateError,
      );
    } on PlatformException {
      _showMessage(
        AppLocalizations.of(context).sellerPersistRequestError,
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
        AppLocalizations.of(context).sellerClearRequestError,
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
        return AppLocalizations.of(context).sellerPhoneInUse;
      case 'idempotency_key_reused':
        return AppLocalizations.of(context).sellerRequestChanged;
      case 'owner_permission_required':
        return AppLocalizations.of(context).sellerOwnerOnly;
      case 'auth_identity_conflict':
        return AppLocalizations.of(context).sellerPhoneVerifyError;
    }
    return AppLocalizations.of(context).sellerAccountCreateGenericError;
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
        setState(() => _deviceMessage = AppLocalizations.of(context).sellerDeviceOwnerMessage);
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
              AppLocalizations.of(context).sellerDeviceLinked(userName),
        );
      }
    } on AccountAuthFailure catch (error) {
      if (mounted) setState(() => _deviceError = error.message);
    } on PostgrestException {
      if (mounted) {
        setState(
          () => _deviceError =
              AppLocalizations.of(context).sellerDeviceLinkError,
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
              _MessageCard(
                message: AppLocalizations.of(context).sellerLoadRequestError2,
                isError: true,
              ),
              OutlinedButton(
                onPressed: _retryLoadingPendingSellerRequest,
                child: Text(AppLocalizations.of(context).sellerRetryLoadRequest),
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
              _MessageCard(
        message: AppLocalizations.of(context).sellerPendingRequestNote,
                isError: false,
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _nameController,
              readOnly: pendingRequest != null,
              decoration: InputDecoration(labelText: AppLocalizations.of(context).sellerNameFullLabel),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phoneController,
              readOnly: pendingRequest != null,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: AppLocalizations.of(context).sellerPhoneLabel,
                hintText: AppLocalizations.of(context).sellerPhonePlaceholder,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _isCreating ? null : _createSeller,
              icon: const Icon(Icons.person_add_alt_1),
              label: Text(
                _isCreating
                    ? AppLocalizations.of(context).sellerCreating
                    : pendingRequest == null
                    ? AppLocalizations.of(context).sellerCreateAccountBtn2
                    : AppLocalizations.of(context).sellerRecoverPassword,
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
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context).sellerManagementTitle),
        actions: [
          IconButton(
            tooltip: AppLocalizations.of(context).sellerLogoutTooltip,
            onPressed: _signOut,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            AppLocalizations.of(context).sellerAccountHello(widget.account.fullName),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            AppLocalizations.of(context).sellerManagementSubtitle,
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  AppLocalizations.of(context).sellerUnknownReturnsTitle,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: AppLocalizations.of(context).sellerRefreshReturns,
                onPressed: _refreshPendingReturnSettlements,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _pendingReturnSettlements,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return _MessageCard(
                  message: AppLocalizations.of(context).sellerLoadReturnsError,
                  isError: true,
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final returns = snapshot.data!;
              if (returns.isEmpty) {
                return Card(
                  child: Padding(
                    padding: EdgeInsets.all(18),
                    child: Text(AppLocalizations.of(context).sellerRefundNoPending),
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
                            AppLocalizations.of(context).sellerUnknownReturn,
                      ),
                      subtitle: Text(
                        AppLocalizations.of(context).sellerReturnAmount + ' ' + formatDisplayNumber(returnRecord['total_amount']),
                      ),
                      trailing: FilledButton(
                        onPressed: _settlingReturnId == null
                            ? () => _settleAnonymousReturn(returnRecord)
                            : null,
                        child: Text(
                          isSettling ? AppLocalizations.of(context).sellerRefundInProgress : AppLocalizations.of(context).sellerRefundCash,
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
                    AppLocalizations.of(context).sellerDeviceOwner,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(AppLocalizations.of(context).sellerDeviceOwnerDesc),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _isRegisteringDevice
                        ? null
                        : () => _registerDevice(
                            userId: widget.account.userId,
                            userName: AppLocalizations.of(context).sellerOwner,
                          ),
                    icon: const Icon(Icons.phonelink_lock_outlined),
                    label: Text(AppLocalizations.of(context).sellerRegisterDevice),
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
            AppLocalizations.of(context).sellerCreateSellerAccount,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          _buildSellerProvisioningForm(),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(
                  AppLocalizations.of(context).sellerSellerAccountsTitle,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: AppLocalizations.of(context).sellerRefreshList,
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
                  message: AppLocalizations.of(context).sellerLoadSellersError,
                  isError: true,
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final sellers = snapshot.data!;
              if (sellers.isEmpty) {
                return Card(
                  child: Padding(
                    padding: EdgeInsets.all(18),
                    child: Text(AppLocalizations.of(context).sellerNoSellers),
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
      AppLocalizations.of(context).sellerPhoneLabel +
          ': ' +
          (seller.phone == null
              ? AppLocalizations.of(context).sellerNoPhone
              : formatLtrIdentifier(seller.phone!)) +
          ' · ' +
          (seller.isActive
              ? AppLocalizations.of(context).sellerActive
              : AppLocalizations.of(context).sellerInactive),
                      ),
                      trailing: OutlinedButton.icon(
                        onPressed: seller.isActive && !_isRegisteringDevice
                            ? () => _registerDevice(
                                userId: seller.userId,
                                userName: seller.fullName,
                              )
                            : null,
                        icon: const Icon(Icons.phonelink_setup, size: 18),
                        label: Text(AppLocalizations.of(context).sellerLinkDevice),
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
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
