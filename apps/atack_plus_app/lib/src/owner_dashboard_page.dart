import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:atack_plus/src/account_auth_service.dart';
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
            ? 'انتهت المزامنة مع ${result.conflictedOperations} تعارضات تحتاج إلى مراجعة.'
            : result.pendingOperations > 0
            ? 'انتهت دورة المزامنة وبقيت ${result.pendingOperations} عمليات قيد الانتظار.'
            : result.failedOperations > 0
            ? 'انتهت المزامنة مع ${result.failedOperations} عمليات مرفوضة تحتاج إلى تصحيح.'
            : 'اكتملت المزامنة دون عمليات معلقة أو تعارضات.';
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
            ? 'انتهت صلاحية الجلسة أو اعتماد الجهاز. سجّل الدخول مجدداً واطلب من المالك إعادة الربط.'
            : 'تعذرت المزامنة من الخادم. بقيت العمليات المحلية محفوظة لإعادة المحاولة.',
      );
    } on AccountAuthFailure catch (error, stackTrace) {
      developer.log(
        'Owner sync failed with AccountAuthFailure: ${error.message}',
        name: 'ATACK_PLUS.sync.owner',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) setState(() => _syncMessage = error.message);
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
              'لا يوجد اتصال. بقيت العمليات المحلية في قائمة الانتظار.',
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
              'انتهت مهلة الاتصال. بقيت العمليات المحلية في قائمة الانتظار.',
        );
      }
    } on FormatException catch (error, stackTrace) {
      developer.log(
        'Owner sync failed with FormatException: ${error.message}',
        name: 'ATACK_PLUS.sync.owner',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) setState(() => _syncMessage = error.message);
    } on StateError catch (error, stackTrace) {
      developer.log(
        'Owner sync failed with StateError: ${error.message}',
        name: 'ATACK_PLUS.sync.owner',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) setState(() => _syncMessage = error.message);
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
              'حدث خطأ غير متوقع أثناء المزامنة. راجع سجل التشخيص.',
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sections = <_OwnerSection>[
      _OwnerSection(
        key: const Key('owner-section-sales'),
        title: 'المبيعات والفواتير',
        subtitle: 'المبيعات والمرتجعات المتاحة حالياً',
        icon: Icons.point_of_sale,
        onTap: widget.onOpenSales,
      ),
      _OwnerSection(
        key: const Key('owner-section-products'),
        title: 'المنتجات',
        subtitle: 'عرض المنتجات والفئات والأسعار من البيانات المحلية',
        icon: Icons.inventory_2_outlined,
        onTap: () => widget.onOpenModule(OwnerBusinessModule.products),
      ),
      _OwnerSection(
        key: const Key('owner-section-inventory'),
        title: 'المخزون والمستودعات',
        subtitle: 'الأرصدة والحركات والتنبيهات والمستودعات',
        icon: Icons.warehouse_outlined,
        onTap: () => widget.onOpenModule(OwnerBusinessModule.inventory),
      ),
      _OwnerSection(
        key: const Key('owner-section-customers'),
        title: 'العملاء والديون',
        subtitle: 'أرصدة العملاء والدفعات المسجلة',
        icon: Icons.groups_outlined,
        onTap: () => widget.onOpenModule(OwnerBusinessModule.customers),
      ),
      _OwnerSection(
        key: const Key('owner-section-purchases'),
        title: 'المشتريات والموردون',
        subtitle: 'المشتريات والموردون والدفعات المسجلة',
        icon: Icons.local_shipping_outlined,
        onTap: () => widget.onOpenModule(OwnerBusinessModule.purchases),
      ),
      _OwnerSection(
        key: const Key('owner-section-finance'),
        title: 'المصروفات والإيرادات',
        subtitle: 'المصروفات والإيرادات وقيود الأستاذ',
        icon: Icons.account_balance_wallet_outlined,
        onTap: () => widget.onOpenModule(OwnerBusinessModule.finance),
      ),
      _OwnerSection(
        key: const Key('owner-section-reports'),
        title: 'التقارير المحاسبية',
        subtitle: 'ملخص محلي للمبيعات والمرتجعات والمصروفات',
        icon: Icons.assessment_outlined,
        onTap: () => widget.onOpenModule(OwnerBusinessModule.reports),
      ),
      _OwnerSection(
        key: const Key('owner-section-sellers'),
        title: 'إدارة البائعين والأجهزة',
        subtitle: 'إنشاء الحسابات وربط الأجهزة وتسوية المرتجعات',
        icon: Icons.manage_accounts_outlined,
        onTap: _openSellerManagement,
      ),
    ];

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('لوحة المالك'),
          actions: [
            IconButton(
              tooltip: 'تسجيل الخروج',
              onPressed: widget.onSignedOut,
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1440),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  'مرحباً ${widget.account.fullName}',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  'تسجيل جهاز المالك غير مطلوب لعرض لوحة التحكم. '
                  'بعض العمليات والمزامنة تتطلب اعتماد جهاز.',
                ),
                const SizedBox(height: 20),
                _buildSyncCard(),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columnCount = constraints.maxWidth >= 1100
                        ? 3
                        : constraints.maxWidth >= 680
                        ? 2
                        : 1;
                    const spacing = 12.0;
                    final tileWidth =
                        (constraints.maxWidth - spacing * (columnCount - 1)) /
                        columnCount;
                    return Wrap(
                      spacing: spacing,
                      runSpacing: 8,
                      children: [
                        for (final section in sections)
                          SizedBox(
                            width: tileWidth,
                            child: Card(
                              child: ListTile(
                                key: section.key,
                                enabled: section.onTap != null,
                                onTap: section.onTap,
                                leading: Icon(section.icon),
                                title: Text(section.title),
                                subtitle: Text(section.subtitle),
                                trailing: section.onTap == null
                                    ? const Icon(Icons.lock_clock_outlined)
                                    : const Icon(Icons.chevron_left),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _stageTitle(String stage) => switch (stage) {
    'snapshot' => 'تهيئة البيانات المحلية',
    'push' => 'إرسال العمليات',
    'pull' => 'استقبال تحديثات الخادم',
    _ => stage,
  };

  String _stageStatus(String status) => switch (status) {
    'completed' => 'مكتملة',
    'skipped' => 'تم تجاوزها',
    'completed_with_attention' => 'مكتملة مع عناصر تحتاج متابعة',
    'failed' => 'فاشلة',
    'pending' => 'قيد الانتظار',
    _ => status,
  };

  Widget _buildSyncCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FutureBuilder<SyncDeviceCredential?>(
          future: _deviceCredential,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Text('تعذر قراءة بيانات اعتماد الجهاز الآمنة.');
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            final credential = snapshot.data;
            if (credential == null) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'اعتماد جهاز المالك غير مطلوب لفتح اللوحة. يلزم اعتماد '
                    'الجهاز لمزامنة البيانات، ووجود بيانات محلية مسبقة للبيع '
                    'دون اتصال.',
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _openSellerManagement,
                    icon: const Icon(Icons.devices_other),
                    label: const Text('إدارة الأجهزة'),
                  ),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('هذا الجهاز معتمد لمزامنة بيانات المتجر.'),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _isSyncing ? null : () => _synchronize(credential),
                  icon: _isSyncing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync),
                  label: Text(_isSyncing ? 'جارٍ المزامنة...' : 'مزامنة الآن'),
                ),
                if (_syncMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(_syncMessage!),
                ],
                if (_syncResult case final result?) ...[
                  const SizedBox(height: 8),
                  Text(
                    'عمليات أُرسلت: ${result.syncedOperations} · '
                    'فاشلة: ${result.failedOperations} · '
                    'تعارضات محفوظة: ${result.conflictedOperations} · '
                    'قيد الانتظار: ${result.pendingOperations} · '
                    'أحداث مستلمة: ${result.pulledEvents}',
                  ),
                  if (result.stageDiagnostics.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'تشخيص مراحل المزامنة',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    for (final diagnostic in result.stageDiagnostics)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          '${_stageTitle(diagnostic.stage)}: '
                          '${_stageStatus(diagnostic.status)} '
                          '(${diagnostic.processedItems}) — '
                          '${diagnostic.detail}',
                        ),
                      ),
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _OwnerSection {
  const _OwnerSection({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.onTap,
  });

  final Key key;
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback? onTap;
}
