import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/account_login_page.dart';
import 'package:atack_plus/src/app_config.dart';
import 'package:atack_plus/l10n/app_localizations.dart';
import 'package:atack_plus/src/app_design_system.dart';
import 'package:atack_plus/src/app_locale.dart';
import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/owner_business_module_page.dart';
import 'package:atack_plus/src/owner_dashboard_page.dart';
import 'package:atack_plus/src/owner_sales_management_page.dart';
import 'package:atack_plus/src/owner_seller_management_page.dart';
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
  final configIssue = config.validationIssue;
  if (configIssue != null) {
    runApp(AtackPlusApp(configIssue: configIssue));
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

class AtackPlusApp extends StatefulWidget {
  const AtackPlusApp({
    this.service,
    this.database,
    this.configurationError,
    this.configIssue,
    this.localeStore,
    super.key,
  });

  final AccountAuthService? service;
  final AtackDatabase? database;
  final String? configurationError;
  final AppConfigIssue? configIssue;

  /// Override for tests. Defaults to the platform preferences store.
  final LocalePreferenceStore? localeStore;

  @override
  State<AtackPlusApp> createState() => _AtackPlusAppState();
}

class _AtackPlusAppState extends State<AtackPlusApp> {

  late final AppLocaleSettings _localeSettings;
  bool _localeReady = false;

  @override
  void initState() {
    super.initState();
    _localeSettings = AppLocaleSettings(
      store: widget.localeStore ?? SharedPreferencesLocalePreferenceStore(),
    );
    _loadLocale();
  }

  Future<void> _loadLocale() async {
    try {
      await _localeSettings.load();
    } catch (_) {
      // Keep the default mode when the preference cannot be read.
    }
    if (!mounted) return;
    setState(() => _localeReady = true);
  }

  @override
  void dispose() {
    _localeSettings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = buildAppTheme();
    return AppLocaleScope(
      controller: _localeSettings,
      child: ListenableBuilder(
        listenable: _localeSettings,
        builder: (context, _) {
          if (!_localeReady) {
            // Hold the first frame until the saved language is known, so the
            // app never shows a wrong-language frame.
            return const SizedBox.expand(key: Key('app-locale-loading'));
          }
          return MaterialApp(
            onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
            debugShowCheckedModeBanner: false,
            theme: theme,
            themeMode: ThemeMode.light,
            locale: _localeSettings.locale,
            localizationsDelegates: <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            localeListResolutionCallback: (locales, supportedLocales) =>
                resolveAppLocale(locales),
            home: widget.configurationError != null
                ? _ConfigurationErrorPage(rawMessage: widget.configurationError!)
                : widget.configIssue != null
                ? _ConfigurationErrorPage(
                    kind: widget.configIssue == AppConfigIssue.invalidUrl
                        ? _ConfigurationErrorKind.invalidUrl
                        : _ConfigurationErrorKind.missingKey,
                  )
                : widget.service == null
                ? const _ConfigurationErrorPage(
                    kind: _ConfigurationErrorKind.missingAuthService,
                  )
                : widget.database == null
                ? const _ConfigurationErrorPage(
                    kind: _ConfigurationErrorKind.missingDatabase,
                  )
                : _AuthGate(
                    service: widget.service!,
                    database: widget.database!,
                  ),
          );
        },
      ),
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
          onSignedOut: _signedOut,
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

  void _reloadDeviceCredential() {
    setState(() {
      _deviceCredential = widget.service.deviceCredential(widget.account);
    });
  }

  Future<void> _synchronize(SyncDeviceCredential credential) async {
    if (_isSyncing) return;
    final l10n = AppLocalizations.of(context);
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
          _syncMessage = l10n.syncCompleted;
        });
      }
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(
          () => _syncMessage = error.code == '401' || error.code == '403'
              ? l10n.syncSessionExpired
              : l10n.syncServerFailed,
        );
      }
    } on AccountAuthFailure catch (error) {
      developer.log(
        'Seller sync failed with AccountAuthFailure: ${error.message}',
        name: 'ATACK_PLUS.sync.seller',
        error: error,
      );
      if (mounted) {
        setState(
          () => _syncMessage = error.code == 'syncNotAuthenticated'
              ? AppLocalizations.of(context).syncSessionExpired
              : AppLocalizations.of(context).syncUnexpectedError,
        );
      }
    } on SocketException {
      if (mounted) {
        setState(
          () => _syncMessage =
              l10n.syncNoConnection,
        );
      }
    } on TimeoutException {
      if (mounted) {
        setState(
          () => _syncMessage =
              l10n.syncTimeout,
        );
      }
    } on FormatException {
      if (mounted) setState(() => _syncMessage = l10n.syncUnexpectedError);
    } on StateError {
      if (mounted) setState(() => _syncMessage = l10n.syncUnexpectedError);
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context).sellerAccountTitle),
        actions: [
          IconButton(
            tooltip: AppLocalizations.of(context).logout,
            onPressed: widget.onSignedOut,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: FutureBuilder<SyncDeviceCredential?>(
        future: _deviceCredential,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text(AppLocalizations.of(context).deviceCredentialReadError),
            );
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final credential = snapshot.data;
          if (credential == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off_outlined, size: 48),
                      const SizedBox(height: 12),
                      Text(
                        AppLocalizations.of(context).sellerDeviceNotApproved,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        AppLocalizations.of(context).sellerDeviceApprovalHint,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        onPressed: _reloadDeviceCredential,
                        icon: const Icon(Icons.refresh),
                        label: Text(AppLocalizations.of(context).retry),
                      ),
                    ],
                  ),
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
                      AppLocalizations.of(context).greetingName(widget.account.fullName),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.check_circle_outline, size: 18),
                        const SizedBox(width: 6),
                        Text(
                          AppLocalizations.of(context).sellerDeviceApproved,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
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
                        _isSyncing ? AppLocalizations.of(context).syncing : AppLocalizations.of(context).syncNow,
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
                      label: Text(AppLocalizations.of(context).salesReturnsTitle),
                    ),
                    if (_syncMessage != null) ...[
                      const SizedBox(height: 12),
                      Text(_syncMessage!, textAlign: TextAlign.center),
                    ],
                    if (_syncResult case final result?) ...[
                      const SizedBox(height: 8),
                      Text(
                        AppLocalizations.of(context).sellerSyncSummary(result.syncedOperations, result.conflictedOperations, result.pendingOperations, result.pulledEvents),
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
    );
  }
}

enum _ConfigurationErrorKind {
  invalidUrl,
  missingKey,
  missingAuthService,
  missingDatabase,
}

class _ConfigurationErrorPage extends StatelessWidget {

  const _ConfigurationErrorPage({this.kind, this.rawMessage});

  final _ConfigurationErrorKind? kind;
  final String? rawMessage;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final message = rawMessage ?? switch (kind) {
      _ConfigurationErrorKind.invalidUrl => l10n.configErrorInvalidUrl,
      _ConfigurationErrorKind.missingKey => l10n.configErrorMissingKey,
      _ConfigurationErrorKind.missingAuthService => l10n.configErrorMissingAuth,
      _ConfigurationErrorKind.missingDatabase =>
        l10n.configErrorMissingDatabase,
      null => '',
    };
    return Scaffold(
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
                      AppLocalizations.of(context).configRequiredTitle,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(message, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    Text(
                      AppLocalizations.of(context).configRequiredHint,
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
    );
  }
}

class _SessionErrorPage extends StatelessWidget {

  const _SessionErrorPage({required this.onRetry, required this.onSignOut});

  final VoidCallback onRetry;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                AppLocalizations.of(context).sessionCheckError,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: onRetry,
                child: Text(AppLocalizations.of(context).retry),
              ),
              TextButton(
                onPressed: onSignOut,
                child: Text(AppLocalizations.of(context).logout),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
