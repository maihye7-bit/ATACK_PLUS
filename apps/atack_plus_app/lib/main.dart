import 'dart:async';
import 'dart:io';

import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/account_login_page.dart';
import 'package:atack_plus/src/app_config.dart';
import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/owner_business_module_page.dart';
import 'package:atack_plus/src/owner_dashboard_page.dart';
import 'package:atack_plus/src/owner_seller_management_page.dart';
import 'package:atack_plus/src/owner_sales_management_page.dart';
import 'package:atack_plus/src/secure_auth_local_storage.dart';
import 'package:atack_plus/src/seller_business_page.dart';
import 'package:atack_plus/src/sync_device_credential_storage.dart';
import 'package:atack_plus/src/sync_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = AppConfig.fromEnvironment();
  final configError = config.validationError;
  if (configError != null) {
    runApp(AtackPlusApp(configurationError: configError));
    return;
  }

  await Supabase.initialize(
    url: config.supabaseUrl,
    publishableKey: config.supabasePublishableKey,
    authOptions: FlutterAuthClientOptions(
      localStorage: SecureAuthLocalStorage(),
      detectSessionInUri: false,
    ),
  );
  final database = await AtackDatabase.openInApplicationSupport(
    factory: sqfliteDatabaseFactoryFfi,
  );
  runApp(
    AtackPlusApp(
      service: AccountAuthService(Supabase.instance.client),
      database: database,
    ),
  );
}

class AtackPlusApp extends StatelessWidget {
  const AtackPlusApp({
    this.service,
    this.database,
    this.configurationError,
    super.key,
  });

  static const Color brandColor = Color(0xFF087E78);

  final AccountAuthService? service;
  final AtackDatabase? database;
  final String? configurationError;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: brandColor,
      brightness: Brightness.light,
    );
    return MaterialApp(
      title: 'ATACK PLUS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        scaffoldBackgroundColor: const Color(0xFFF3F6F7),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 17,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFDCE5E7)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFDCE5E7)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: brandColor, width: 1.6),
          ),
        ),
      ),
      home: configurationError != null
          ? _ConfigurationErrorPage(message: configurationError!)
          : service == null
          ? const _ConfigurationErrorPage(message: 'خدمة المصادقة غير مهيأة.')
          : database == null
          ? const _ConfigurationErrorPage(
              message: 'قاعدة البيانات المحلية غير مهيأة.',
            )
          : _AuthGate(service: service!, database: database!),
    );
  }
}

class _AuthGate extends StatefulWidget {
  const _AuthGate({required this.service, required this.database});

  final AccountAuthService service;
  final AtackDatabase database;

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  late Future<AuthenticatedAccount?> _initialAccount;
  AuthenticatedAccount? _account;

  @override
  void initState() {
    super.initState();
    _initialAccount = widget.service.currentAccount();
  }

  void _authenticated(AuthenticatedAccount account) {
    setState(() => _account = account);
  }

  Future<void> _signedOut() async {
    await widget.service.signOut();
    if (!mounted) return;
    setState(() {
      _account = null;
      _initialAccount = Future<AuthenticatedAccount?>.value();
    });
  }

  @override
  Widget build(BuildContext context) {
    final account = _account;
    if (account != null) {
      if (account.isOwner) {
        return OwnerDashboardPage(
          account: account,
          loadDeviceCredential: () => widget.service.deviceCredential(account),
          synchronize: (credential) => SyncEngine(
            client: widget.service.client,
            database: widget.database,
            credential: credential,
            includeOwnerModuleData: true,
          ).synchronize(),
          onSignedOut: _signedOut,
          onOpenSales: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => OwnerSalesManagementPage(
                storeId: account.storeId,
                ownerUserId: account.userId,
                database: widget.database,
                loadSellers: () => widget.service.listSellers(account.storeId),
              ),
            ),
          ),
          onOpenModule: (module) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => OwnerBusinessModulePage(
                module: module,
                storeId: account.storeId,
                ownerUserId: account.userId,
                database: widget.database,
              ),
            ),
          ),
          onOpenSellerManagement: () async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => OwnerSellerManagementPage(
                  account: account,
                  service: widget.service,
                  onSignedOut: _signedOut,
                ),
              ),
            );
          },
        );
      }
      return _SellerHomePage(
        account: account,
        service: widget.service,
        database: widget.database,
        onSignedOut: _signedOut,
      );
    }

    return FutureBuilder<AuthenticatedAccount?>(
      future: _initialAccount,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.hasError) {
          return _SessionErrorPage(
            onRetry: () {
              setState(() {
                _initialAccount = widget.service.currentAccount();
              });
            },
            onSignOut: _signedOut,
          );
        }
        final initial = snapshot.data;
        if (initial != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _account == null) {
              setState(() => _account = initial);
            }
          });
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return AccountLoginPage(
          authGateway: widget.service,
          onAuthenticated: _authenticated,
        );
      },
    );
  }
}

class _SellerHomePage extends StatefulWidget {
  const _SellerHomePage({
    required this.account,
    required this.service,
    required this.database,
    required this.onSignedOut,
  });

  final AuthenticatedAccount account;
  final AccountAuthService service;
  final AtackDatabase database;
  final VoidCallback onSignedOut;

  @override
  State<_SellerHomePage> createState() => _SellerHomePageState();
}

class _SellerHomePageState extends State<_SellerHomePage> {
  late Future<SyncDeviceCredential?> _deviceCredential;
  String? _pairedDeviceId;
  bool _isSyncing = false;
  String? _syncMessage;
  SyncRunResult? _syncResult;

  @override
  void initState() {
    super.initState();
    _deviceCredential = widget.service.deviceCredential(widget.account);
  }

  Future<void> _synchronize(SyncDeviceCredential credential) async {
    if (_isSyncing) return;
    setState(() {
      _isSyncing = true;
      _syncMessage = null;
    });
    try {
      final result = await SyncEngine(
        client: widget.service.client,
        database: widget.database,
        credential: credential,
      ).synchronize();
      if (mounted) {
        setState(() {
          _syncResult = result;
          _syncMessage = result.failedOperations > 0
              ? 'انتهت المزامنة مع ${result.failedOperations} عمليات مرفوضة تحتاج إلى تصحيح.'
              : result.conflictedOperations > 0
              ? 'انتهت المزامنة مع ${result.conflictedOperations} تعارضات تحتاج إلى مراجعة.'
              : result.pendingOperations > 0
              ? 'انتهت دورة المزامنة وبقيت ${result.pendingOperations} عمليات قيد الانتظار.'
              : 'اكتملت المزامنة دون عمليات معلقة أو تعارضات.';
        });
      }
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(
          () => _syncMessage = error.code == '401' || error.code == '403'
              ? 'انتهت صلاحية الجلسة أو اعتماد الجهاز. سجّل الدخول مجدداً واطلب من المالك إعادة الربط.'
              : 'تعذرت المزامنة من الخادم. بقيت العمليات المحلية محفوظة لإعادة المحاولة.',
        );
      }
    } on AccountAuthFailure catch (error) {
      if (mounted) setState(() => _syncMessage = error.message);
    } on SocketException {
      if (mounted) {
        setState(
          () => _syncMessage =
              'لا يوجد اتصال. بقيت العمليات المحلية في قائمة الانتظار.',
        );
      }
    } on TimeoutException {
      if (mounted) {
        setState(
          () => _syncMessage =
              'انتهت مهلة الاتصال. بقيت العمليات المحلية في قائمة الانتظار.',
        );
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _syncMessage = error.message);
    } on StateError catch (error) {
      if (mounted) setState(() => _syncMessage = error.message);
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('حساب البائع'),
          actions: [
            IconButton(
              tooltip: 'تسجيل الخروج',
              onPressed: widget.onSignedOut,
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        body: FutureBuilder<SyncDeviceCredential?>(
          future: _deviceCredential,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(
                child: Text('تعذر قراءة بيانات اعتماد الجهاز الآمنة.'),
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final credential = snapshot.data;
            if (credential == null) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'لم يعتمد مالك المتجر هذا الجهاز بعد. سجّل خروجك واطلب من المالك تسجيل الدخول هنا وربط الجهاز بحسابك.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            if (_pairedDeviceId != credential.deviceId) {
              _pairedDeviceId = credential.deviceId;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _synchronize(credential);
              });
            }
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.verified_user, size: 52),
                      const SizedBox(height: 12),
                      Text(
                        'مرحباً ${widget.account.fullName}',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _isSyncing
                            ? null
                            : () => _synchronize(credential),
                        icon: _isSyncing
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.sync),
                        label: Text(
                          _isSyncing ? 'جارٍ المزامنة...' : 'مزامنة الآن',
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => SellerBusinessPage(
                              storeId: widget.account.storeId,
                              userId: widget.account.userId,
                              database: widget.database,
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.point_of_sale),
                        label: const Text('المبيعات والمرتجعات'),
                      ),
                      if (_syncMessage != null) ...[
                        const SizedBox(height: 12),
                        Text(_syncMessage!, textAlign: TextAlign.center),
                      ],
                      if (_syncResult case final result?) ...[
                        const SizedBox(height: 8),
                        Text(
                          'عمليات أُرسلت: ${result.syncedOperations} · '
                          'تعارضات: ${result.conflictedOperations} · '
                          'مرفوضة: ${result.failedOperations} · '
                          'قيد الانتظار: ${result.pendingOperations} · '
                          'أحداث مستلمة: ${result.pulledEvents}',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ConfigurationErrorPage extends StatelessWidget {
  const _ConfigurationErrorPage({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.settings_outlined, size: 48),
                      const SizedBox(height: 16),
                      Text(
                        'إعداد الاتصال مطلوب',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text(message, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      const Text(
                        'شغّل التطبيق مع --dart-define=SUPABASE_URL=... و --dart-define=SUPABASE_PUBLISHABLE_KEY=... .',
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.ltr,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SessionErrorPage extends StatelessWidget {
  const _SessionErrorPage({required this.onRetry, required this.onSignOut});

  final VoidCallback onRetry;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'تعذر التحقق من الحساب. تحقق من الاتصال وإعدادات الخادم.',
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: onRetry,
                  child: const Text('إعادة المحاولة'),
                ),
                TextButton(
                  onPressed: onSignOut,
                  child: const Text('تسجيل الخروج'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
