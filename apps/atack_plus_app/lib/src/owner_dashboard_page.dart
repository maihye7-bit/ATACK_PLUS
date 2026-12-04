import 'package:atack_plus/src/account_auth_service.dart';
import 'package:material_ui/material_ui.dart';

class OwnerDashboardPage extends StatelessWidget {
  const OwnerDashboardPage({
    required this.account,
    required this.onOpenSales,
    required this.onOpenSellerManagement,
    required this.onSignedOut,
    super.key,
  });

  final AuthenticatedAccount account;
  final VoidCallback onOpenSales;
  final VoidCallback onOpenSellerManagement;
  final VoidCallback onSignedOut;

  @override
  Widget build(BuildContext context) {
    final sections = <_OwnerSection>[
      _OwnerSection(
        key: const Key('owner-section-sales'),
        title: 'المبيعات والفواتير',
        subtitle: 'المبيعات والمرتجعات المتاحة حالياً',
        icon: Icons.point_of_sale,
        onTap: onOpenSales,
      ),
      const _OwnerSection(
        key: Key('owner-section-products'),
        title: 'المنتجات',
        subtitle: 'قيد التنفيذ',
        icon: Icons.inventory_2_outlined,
      ),
      const _OwnerSection(
        key: Key('owner-section-inventory'),
        title: 'المخزون والمستودعات',
        subtitle: 'قيد التنفيذ',
        icon: Icons.warehouse_outlined,
      ),
      const _OwnerSection(
        key: Key('owner-section-customers'),
        title: 'العملاء والديون',
        subtitle: 'قيد التنفيذ',
        icon: Icons.groups_outlined,
      ),
      const _OwnerSection(
        key: Key('owner-section-purchases'),
        title: 'المشتريات والموردون',
        subtitle: 'قيد التنفيذ',
        icon: Icons.local_shipping_outlined,
      ),
      const _OwnerSection(
        key: Key('owner-section-finance'),
        title: 'المصاريف والأرباح',
        subtitle: 'قيد التنفيذ',
        icon: Icons.account_balance_wallet_outlined,
      ),
      const _OwnerSection(
        key: Key('owner-section-reports'),
        title: 'التقارير المحاسبية',
        subtitle: 'قيد التنفيذ',
        icon: Icons.assessment_outlined,
      ),
      _OwnerSection(
        key: const Key('owner-section-sellers'),
        title: 'إدارة البائعين والأجهزة',
        subtitle: 'إنشاء الحسابات وربط الأجهزة وتسوية المرتجعات',
        icon: Icons.manage_accounts_outlined,
        onTap: onOpenSellerManagement,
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
              onPressed: onSignedOut,
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'مرحباً ${account.fullName}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            const Text(
              'تسجيل جهاز المالك غير مطلوب لعرض لوحة التحكم. '
              'بعض العمليات والمزامنة تتطلب اعتماد جهاز.',
            ),
            const SizedBox(height: 20),
            ...sections.map(
              (section) => Card(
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
