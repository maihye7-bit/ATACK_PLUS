import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:atack_plus/l10n/app_localizations.dart';
import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/app_design_system.dart';
import 'package:atack_plus/src/app_locale.dart';
import 'package:atack_plus/src/owner_business_module_page.dart';
import 'package:atack_plus/src/sync_device_credential_storage.dart';
import 'package:atack_plus/src/sync_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class OwnerDashboardPage extends StatefulWidget {
  const OwnerDashboardPage({
    required this.account,
    required this.loadDeviceCredential,
    required this.synchronize,
    required this.onOpenSales,
    required this.onOpenModule,
    required this.onOpenSellerManagement,
    required this.onSignedOut,
    super.key,
  });

  final AuthenticatedAccount account;
  final Future<SyncDeviceCredential?> Function() loadDeviceCredential;
  final Future<SyncRunResult> Function(SyncDeviceCredential) synchronize;
  final VoidCallback onOpenSales;
  final ValueChanged<OwnerBusinessModule> onOpenModule;
  final Future<void> Function() onOpenSellerManagement;
  final VoidCallback onSignedOut;

  @override
  State<OwnerDashboardPage> createState() => _OwnerDashboardPageState();
}

class _OwnerDashboardPageState extends State<OwnerDashboardPage> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late Future<SyncDeviceCredential?> _deviceCredential;
  SyncRunResult? _syncResult;
  String? _syncMessage;
  bool _isSyncing = false;

  @override
  void initState() {
    super.initState();
    _deviceCredential = widget.loadDeviceCredential();
  }

  Future<void> _openSellerManagement() async {
    await widget.onOpenSellerManagement();
    if (!mounted) return;
    setState(() {
      _deviceCredential = widget.loadDeviceCredential();
    });
  }

  Future<void> _synchronize(SyncDeviceCredential credential) async {
    if (_isSyncing) return;
    setState(() {
      _isSyncing = true;
      _syncMessage = null;
      _syncResult = null;
    });
    developer.log(
      'Owner sync started (storeId=${widget.account.storeId}).',
      name: 'ATACK_PLUS.sync.owner',
    );
    try {
      final result = await widget.synchronize(credential);
      if (!mounted) return;
      developer.log(
        'Owner sync completed (synced=${result.syncedOperations}, '
        'conflicts=${result.conflictedOperations}, '
        'failed=${result.failedOperations}, '
        'pending=${result.pendingOperations}, '
        'pulled=${result.pulledEvents}).',
        name: 'ATACK_PLUS.sync.owner',
      );
      setState(() {
        _syncResult = result;
        _syncMessage = result.conflictedOperations > 0
            ? AppLocalizations.of(context).syncErrorConflicts(result.conflictedOperations)
            : result.pendingOperations > 0
            ? AppLocalizations.of(context).syncPendingOperations(result.pendingOperations)
            : result.failedOperations > 0
            ? AppLocalizations.of(context).syncErrorOperationsRefused(result.failedOperations)
            : AppLocalizations.of(context).syncCompletedNoPendingNoConflict;
      });
    } on PostgrestException catch (error, stackTrace) {
      developer.log(
        'Owner sync failed with PostgrestException '
        '(code=${error.code}, message=${error.message}).',
        name: 'ATACK_PLUS.sync.owner',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(
        () => _syncMessage = error.code == '401' || error.code == '403'
            ? AppLocalizations.of(context).syncSessionExpired
            : AppLocalizations.of(context).syncServerFailed,
      );
    } on AccountAuthFailure catch (error, stackTrace) {
      developer.log(
        'Owner sync failed with AccountAuthFailure: ${error.message}',
        name: 'ATACK_PLUS.sync.owner',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        setState(
          () => _syncMessage = error.code == 'syncNotAuthenticated'
              ? AppLocalizations.of(context).syncSessionExpired
              : AppLocalizations.of(context).syncUnexpectedError,
        );
      }
    } on SocketException catch (error, stackTrace) {
      developer.log(
        'Owner sync failed with SocketException.',
        name: 'ATACK_PLUS.sync.owner',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        setState(
          () => _syncMessage =
              AppLocalizations.of(context).syncNoConnection,
        );
      }
    } on TimeoutException catch (error, stackTrace) {
      developer.log(
        'Owner sync failed with TimeoutException.',
        name: 'ATACK_PLUS.sync.owner',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        setState(
          () => _syncMessage =
              AppLocalizations.of(context).syncTimeout,
        );
      }
    } on FormatException catch (error, stackTrace) {
      developer.log(
        'Owner sync failed with FormatException: ${error.message}',
        name: 'ATACK_PLUS.sync.owner',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        setState(() => _syncMessage = AppLocalizations.of(context).syncUnexpectedError);
      }
    } on StateError catch (error, stackTrace) {
      developer.log(
        'Owner sync failed with StateError: ${error.message}',
        name: 'ATACK_PLUS.sync.owner',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        setState(() => _syncMessage = AppLocalizations.of(context).syncUnexpectedError);
      }
    } catch (error, stackTrace) {
      developer.log(
        'Owner sync failed with an unexpected error.',
        name: 'ATACK_PLUS.sync.owner',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        setState(
          () => _syncMessage =
              AppLocalizations.of(context).syncUnexpectedError,
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  Future<void> _showNotice(String title, String message) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(AppLocalizations.of(context).businessClose),
          ),
        ],
      ),
    );
  }

  Locale _effectiveLocale(AppLocaleSettings settings, AppLocaleMode mode) {
    return switch (mode) {
      AppLocaleMode.french => const Locale('fr'),
      AppLocaleMode.arabic => const Locale('ar'),
      AppLocaleMode.system =>
        settings.locale ??
            resolveAppLocale(WidgetsBinding.instance.platformDispatcher.locales),
    };
  }

  Future<void> _showLanguagePicker() async {
    final settings = AppLocaleScope.of(context);
    final selected = await showDialog<AppLocaleMode>(
      context: context,
      builder: (dialogContext) {
        final l10n = AppLocalizations.of(dialogContext);
        final current = settings.mode;
        return AlertDialog(
          key: const Key('language-dialog'),
          title: Text(l10n.languagePickerTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final mode in AppLocaleMode.values)
                _LanguageOptionTile(
                  key: Key('language-option-${mode.storageValue}'),
                  label: switch (mode) {
                    AppLocaleMode.system => l10n.languageOptionSystem,
                    AppLocaleMode.french => l10n.languageOptionFrench,
                    AppLocaleMode.arabic => l10n.languageOptionArabic,
                  },
                  selected: mode == current,
                  onTap: () => Navigator.of(dialogContext).pop(mode),
                ),
            ],
          ),
          actions: [
            TextButton(
              key: const Key('language-dialog-close'),
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.close),
            ),
          ],
        );
      },
    );
    if (!mounted || selected == null || selected == settings.mode) return;
    final saved = await settings.setMode(selected);
    if (!mounted) return;
    final l10n = await AppLocalizations.delegate.load(
      saved ? _effectiveLocale(settings, selected) : _effectiveLocale(settings, settings.mode),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            saved ? l10n.languageChangeConfirmed : l10n.languageSaveError,
          ),
        ),
      );
  }

  Future<void> _showAppInfo() {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(AppLocalizations.of(context).menuAppInfo),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'ATACK PLUS',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(AppLocalizations.of(context).appVersion, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(
              AppLocalizations.of(context).appDescription,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(AppLocalizations.of(context).businessClose),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sections = <_OwnerSection>[
      _OwnerSection(
        key: const Key('owner-section-sales'),
        title: AppLocalizations.of(context).ownerSectionSales,
        icon: Icons.point_of_sale,
        onTap: widget.onOpenSales,
      ),
      _OwnerSection(
        key: const Key('owner-section-products'),
        title: AppLocalizations.of(context).ownerSectionProducts,
        icon: Icons.inventory_2_outlined,
        onTap: () => widget.onOpenModule(OwnerBusinessModule.products),
      ),
      _OwnerSection(
        key: const Key('owner-section-inventory'),
        title: AppLocalizations.of(context).ownerSectionInventory,
        icon: Icons.warehouse_outlined,
        onTap: () => widget.onOpenModule(OwnerBusinessModule.inventory),
      ),
      _OwnerSection(
        key: const Key('owner-section-customers'),
        title: AppLocalizations.of(context).ownerSectionCustomers,
        icon: Icons.groups_outlined,
        onTap: () => widget.onOpenModule(OwnerBusinessModule.customers),
      ),
      _OwnerSection(
        key: const Key('owner-section-purchases'),
        title: AppLocalizations.of(context).ownerSectionPurchases,
        icon: Icons.local_shipping_outlined,
        onTap: () => widget.onOpenModule(OwnerBusinessModule.purchases),
      ),
      _OwnerSection(
        key: const Key('owner-section-finance'),
        title: AppLocalizations.of(context).ownerSectionFinance,
        icon: Icons.account_balance_wallet_outlined,
        onTap: () => widget.onOpenModule(OwnerBusinessModule.finance),
      ),
      _OwnerSection(
        key: const Key('owner-section-reports'),
        title: AppLocalizations.of(context).ownerSectionReports,
        icon: Icons.assessment_outlined,
        onTap: () => widget.onOpenModule(OwnerBusinessModule.reports),
      ),
      _OwnerSection(
        key: const Key('owner-section-sellers'),
        title: AppLocalizations.of(context).ownerSectionSellers,
        icon: Icons.manage_accounts_outlined,
        onTap: _openSellerManagement,
      ),
    ];

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: AppColors.background,
      drawer: _OwnerMenu(
        ownerName: widget.account.fullName,
        onOpenSellers: _openSellerManagement,
        onOpenDevices: _openSellerManagement,
        onShowSettings: () => _showNotice(
          AppLocalizations.of(context).noSettings,
          '',
        ),
                  onShowLanguage: _showLanguagePicker,
        onShowBackup: () =>
            _showNotice(AppLocalizations.of(context).menuBackup, AppLocalizations.of(context).backupNotAvailable),
        onShowAppInfo: _showAppInfo,
      ),
      appBar: AppBar(
        leading: IconButton(
          key: const Key('owner-menu-button'),
          tooltip: AppLocalizations.of(context).dashboardMenu,
          onPressed: () => _scaffoldKey.currentState?.openDrawer(),
          icon: const Icon(Icons.menu),
        ),
        title: Text(AppLocalizations.of(context).ownerDashboard),
        actions: [
          IconButton(
            tooltip: AppLocalizations.of(context).sellerLogoutTooltip,
            onPressed: widget.onSignedOut,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: AppGradients.page),
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1440),
              child: LayoutBuilder(
                builder: (context, pageConstraints) {
                  final width = pageConstraints.maxWidth;
                  final horizontal = width >= 1100
                      ? 32.0
                      : width >= 680
                      ? 24.0
                      : 16.0;
                  return ListView(
                    padding: EdgeInsets.symmetric(
                      horizontal: horizontal,
                      vertical: 20,
                    ),
                    children: [
                      Text(
                        AppLocalizations.of(context).greetingName(widget.account.fullName),
                        style: Theme.of(context).textTheme.headlineSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _buildSyncPanel(),
                      const SizedBox(height: AppSpacing.xl),
                      _SectionLabel(label: AppLocalizations.of(context).sectionLabel),
                      const SizedBox(height: AppSpacing.md),
                      _buildSectionGrid(sections, width - horizontal * 2),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionGrid(List<_OwnerSection> sections, double width) {
    final columnCount = width >= 1200
        ? 4
        : width >= 680
        ? 3
        : 2;
    final spacing = width >= 680 ? 14.0 : 10.0;
    // Round down so floating-point error never wraps a tile to a new row.
    final tileWidth =
        ((width - spacing * (columnCount - 1)) / columnCount).floorToDouble() -
        1;
    final tileHeight = width >= 680 ? 124.0 : 116.0;
    return Wrap(
      spacing: spacing,
      runSpacing: spacing,
      children: [
        for (final section in sections)
          SizedBox(
            width: tileWidth,
            height: tileHeight,
            child: _ModuleTile(section: section),
          ),
      ],
    );
  }

  String _stageTitle(String stage) => switch (stage) {
    'snapshot' => AppLocalizations.of(context).syncPhaseInit,
    'push' => AppLocalizations.of(context).syncPhasePush,
    'pull' => AppLocalizations.of(context).syncPhasePull,
    _ => stage,
  };

  String _stageStatus(String status) => switch (status) {
    'completed' => AppLocalizations.of(context).syncStatusCompleted,
    'skipped' => AppLocalizations.of(context).syncStatusSkipped,
    'completed_with_attention' => AppLocalizations.of(context).syncStatusCompletedAttention,
    'failed' => AppLocalizations.of(context).syncStatusFailed,
    'pending' => AppLocalizations.of(context).syncStatusPending,
    _ => status,
  };

  Widget _statusBadge(IconData icon, {Color? color}) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: AppColors.glass,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.glassBorder, width: 1.2),
      ),
      child: Icon(icon, color: color ?? AppColors.primaryStrong, size: 21),
    );
  }

  Widget _buildSyncPanel() {
    return AppGlassPanel(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: FutureBuilder<SyncDeviceCredential?>(
        future: _deviceCredential,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Row(
              children: [
                _statusBadge(Icons.error_outline, color: AppColors.error),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    AppLocalizations.of(context).deviceCredentialReadError,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.error,
                    ),
                  ),
                ),
              ],
            );
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(AppRadius.sm)),
              child: LinearProgressIndicator(minHeight: 4),
            );
          }
          final credential = snapshot.data;
          if (credential == null) {
            return LayoutBuilder(
              builder: (context, constraints) {
                final stacked = constraints.maxWidth < 520;
                final status = Row(
                  children: [
                    _statusBadge(Icons.cloud_off_outlined),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppLocalizations.of(context).syncButtonLabel,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            AppLocalizations.of(context).sellerDeviceNotApproved,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                );
                final action = OutlinedButton.icon(
                  key: const Key('owner-sync-manage-devices'),
                  onPressed: _openSellerManagement,
                  icon: const Icon(Icons.devices_other, size: 18),
                  label: Text(AppLocalizations.of(context).devicesManagementLabel),
                );
                if (stacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [status, const SizedBox(height: AppSpacing.md), action],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: status),
                    const SizedBox(width: AppSpacing.md),
                    action,
                  ],
                );
              },
            );
          }
          return _buildApprovedSyncContent(context, credential);
        },
      ),
    );
  }

  Widget _buildApprovedSyncContent(
    BuildContext context,
    SyncDeviceCredential credential,
  ) {
    final syncButton = FilledButton.icon(
      onPressed: _isSyncing ? null : () => _synchronize(credential),
      icon: _isSyncing
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.sync, size: 19),
      label: Text(_isSyncing ? AppLocalizations.of(context).syncInProgress : AppLocalizations.of(context).actionSync),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final status = Row(
              children: [
                _statusBadge(Icons.cloud_done_outlined),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    AppLocalizations.of(context).deviceAuthorized,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            );
            if (constraints.maxWidth < 520) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [status, const SizedBox(height: AppSpacing.md), syncButton],
              );
            }
            return Row(
              children: [
                Expanded(child: status),
                const SizedBox(width: AppSpacing.md),
                syncButton,
              ],
            );
          },
        ),
        if (_syncMessage != null) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            _syncMessage!,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: _syncResult != null &&
                      (_syncResult!.conflictedOperations > 0 ||
                          _syncResult!.failedOperations > 0)
                  ? AppColors.warning
                  : AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (_syncResult case final result?) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            AppLocalizations.of(context).syncResultSummary(
              result.syncedOperations,
              result.failedOperations,
              result.conflictedOperations,
              result.pendingOperations,
              result.pulledEvents,
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (result.stageDiagnostics.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              AppLocalizations.of(context).syncDiagnostics,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: AppSpacing.xs),
            for (final diagnostic in result.stageDiagnostics)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${_stageTitle(diagnostic.stage)}: '
                  '${_stageStatus(diagnostic.status)} '
                  '(${diagnostic.processedItems}) — '
                  '${diagnostic.detail}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ],
      ],
    );
  }
}

class _ModuleTile extends StatelessWidget {
  const _ModuleTile({required this.section});

  final _OwnerSection section;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.lg);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: AppGradients.tile,
        borderRadius: radius,
        border: Border.all(color: AppColors.glassBorder, width: 1.4),
        boxShadow: AppShadows.card,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          key: section.key,
          onTap: section.onTap,
          borderRadius: radius,
          splashColor: AppColors.primary.withValues(alpha: 0.16),
          highlightColor: AppColors.glass.withValues(alpha: 0.5),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppColors.glass,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(
                          color: AppColors.white.withValues(alpha: 0.9),
                          width: 1.2,
                        ),
                      ),
                      child: Icon(
                        section.icon,
                        color: AppColors.primaryStrong,
                        size: 22,
                      ),
                    ),
                    const Spacer(),
                    const Icon(
                      Icons.chevron_left,
                      size: 20,
                      color: AppColors.textMuted,
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  section.title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                    height: 1.3,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 16,
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(label, style: Theme.of(context).textTheme.titleMedium),
      ],
    );
  }
}

class _OwnerMenu extends StatelessWidget {
  const _OwnerMenu({
    required this.ownerName,
    required this.onOpenDevices,
    required this.onOpenSellers,
    required this.onShowSettings,
    required this.onShowLanguage,
    required this.onShowBackup,
    required this.onShowAppInfo,
  });

  final String ownerName;
  final VoidCallback onOpenDevices;
  final VoidCallback onOpenSellers;
  final VoidCallback onShowSettings;
  final VoidCallback onShowLanguage;
  final VoidCallback onShowBackup;
  final VoidCallback onShowAppInfo;

  @override
  Widget build(BuildContext context) {
    return Drawer(
      width: 300,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: AppGlassPanel(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        gradient: AppGradients.brandMark,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        boxShadow: AppShadows.card,
                      ),
                      child: const Icon(
                        Icons.storefront_outlined,
                        color: AppColors.white,
                        size: 23,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'ATACK PLUS',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            AppLocalizations.of(context).ownerDashboardName(
                              ownerName,
                            ),
                            style: Theme.of(context).textTheme.bodySmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                children: [
                  _MenuSectionLabel(label: AppLocalizations.of(context).workingNow),
                  _MenuTile(
                    tileKey: const Key('menu-devices-sync'),
                    icon: Icons.devices_other_outlined,
                    label: AppLocalizations.of(context).menuDevicesSync,
                    onTap: onOpenDevices,
                  ),
                  _MenuTile(
                    tileKey: const Key('menu-sellers'),
                    icon: Icons.manage_accounts_outlined,
                    label: AppLocalizations.of(context).menuSellersPermissions,
                    onTap: onOpenSellers,
                  ),
                  _MenuTile(
                    tileKey: const Key('menu-language'),
                    icon: Icons.translate,
                    label: AppLocalizations.of(context).languageMenuLabel,
                    onTap: onShowLanguage,
                  ),
                  _MenuTile(
                    tileKey: const Key('menu-app-info'),
                    icon: Icons.info_outline,
                    label: AppLocalizations.of(context).menuAppInfo,
                    onTap: onShowAppInfo,
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Divider(height: 1),
                  ),
                  _MenuSectionLabel(label: AppLocalizations.of(context).deferredNotAvailable),
                  _MenuTile(
                    tileKey: const Key('menu-settings'),
                    icon: Icons.settings_outlined,
                    label: AppLocalizations.of(context).menuSettings,
                    deferred: true,
                    onTap: onShowSettings,
                  ),
                  _MenuTile(
                    tileKey: const Key('menu-backup'),
                    icon: Icons.backup_outlined,
                    label: AppLocalizations.of(context).menuBackup,
                    deferred: true,
                    onTap: onShowBackup,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LanguageOptionTile extends StatelessWidget {
  const _LanguageOptionTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      selected: selected,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
        color: selected ? AppColors.primaryStrong : AppColors.textMuted,
      ),
      title: Text(label),
      onTap: onTap,
    );
  }
}

class _MenuSectionLabel extends StatelessWidget {
  const _MenuSectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: AppColors.textMuted,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.tileKey,
    required this.icon,
    required this.label,
    required this.onTap,
    this.deferred = false,
  });

  final Key tileKey;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool deferred;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.md);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          key: tileKey,
          borderRadius: radius,
          onTap: () {
            Navigator.of(context).pop();
            onTap();
          },
          splashColor: AppColors.primary.withValues(alpha: 0.16),
          highlightColor: AppColors.glass.withValues(alpha: 0.5),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.glass,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Icon(icon, size: 20, color: AppColors.primaryStrong),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (deferred) ...[
                  const SizedBox(width: AppSpacing.sm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.warningLight,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Text(
                      AppLocalizations.of(context).syncPending,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.warning,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OwnerSection {
  const _OwnerSection({
    required this.key,
    required this.title,
    required this.icon,
    required this.onTap,
  });

  final Key key;
  final String title;
  final IconData icon;
  final VoidCallback onTap;
}
