import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/fixed_decimal.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:material_ui/material_ui.dart';

class OwnerSalesManagementPage extends StatefulWidget {
  const OwnerSalesManagementPage({
    required this.storeId,
    required this.ownerUserId,
    required this.database,
    required this.loadSellers,
    super.key,
  });

  final String storeId;
  final String ownerUserId;
  final AtackDatabase database;
  final Future<List<SellerProfile>> Function() loadSellers;

  @override
  State<OwnerSalesManagementPage> createState() =>
      _OwnerSalesManagementPageState();
}

class _OwnerSalesManagementPageState extends State<OwnerSalesManagementPage> {
  late Future<OwnerModuleSnapshot> _snapshot;
  late Future<List<SellerProfile>> _sellers;
  String _query = '';
  String _sellerFilter = '';

  static const _tableNames = <String>[
    'invoices',
    'invoice_items',
    'products',
    'customers',
    'sales_returns',
    'return_items',
  ];

  @override
  void initState() {
    super.initState();
    _sellers = _loadSellers();
    // Serialize local SQLite access: seller refresh/cache writes must finish
    // before the dashboard snapshot reads the same database connection.
    _snapshot = _sellers.then((_) => _loadSnapshot());
  }

  Future<List<SellerProfile>> _loadSellers() async {
    final store = OfflineStore(widget.database);
    try {
      final sellers = await widget.loadSellers();
      await store.applySnapshotRecords(
        storeId: widget.storeId,
        tableName: 'owner_seller_profiles',
        records: sellers
            .map(
              (seller) => <String, dynamic>{
                'id': seller.userId,
                'store_id': widget.storeId,
                'full_name': seller.fullName,
                'phone': seller.phone,
                'is_active': seller.isActive,
              },
            )
            .toList(),
      );
      return sellers;
    } catch (_) {
      final cached = await store.records(
        storeId: widget.storeId,
        tableName: 'owner_seller_profiles',
      );
      return cached
          .where(
            (row) =>
                row['id'] is String &&
                row['full_name'] is String &&
                row['is_active'] is bool,
          )
          .map(
            (row) => SellerProfile(
              userId: row['id']! as String,
              fullName: row['full_name']! as String,
              phone: row['phone'] as String?,
              isActive: row['is_active']! as bool,
            ),
          )
          .toList();
    }
  }

  Future<OwnerModuleSnapshot> _loadSnapshot() =>
      OfflineStore(widget.database).ownerModuleSnapshot(
        storeId: widget.storeId,
        tableNames: _tableNames,
      );

  void _reload() {
    setState(() {
      _sellers = _loadSellers();
      // Keep reload ordering identical to initial load to avoid overlapping
      // SQLite reads and seller-cache writes.
      _snapshot = _sellers.then((_) => _loadSnapshot());
    });
  }

  FixedDecimal _decimal(Object? value) {
    final text = switch (value) {
      null => '0',
      final num number => number.toStringAsFixed(4),
      _ => value.toString(),
    };
    return FixedDecimal.parse(text, scale: 4, precision: 18);
  }

  String _sum(Iterable<Object?> values) {
    var total = _decimal(0);
    for (final value in values) {
      total += _decimal(value);
    }
    return total.toString();
  }

  String _text(Map<String, dynamic> row, String key) {
    final value = row[key];
    return value == null || value.toString().isEmpty ? '—' : value.toString();
  }

  Map<String, dynamic>? _findById(
    List<Map<String, dynamic>> rows,
    Object? id,
  ) {
    for (final row in rows) {
      if (row['id'] == id) return row;
    }
    return null;
  }

  String _sellerName(Object? sellerId, List<SellerProfile> sellers) {
    if (sellerId == widget.ownerUserId) return 'المالك';
    for (final seller in sellers) {
      if (seller.userId == sellerId) return seller.fullName;
    }
    return 'بائع غير معروف (' + (sellerId?.toString() ?? '—') + ')';
  }

  List<Map<String, dynamic>> _visibleSales(
    List<Map<String, dynamic>> invoices,
    List<Map<String, dynamic>> customers,
    List<SellerProfile> sellers,
  ) {
    final query = _query.trim().toLowerCase();
    return invoices.where((invoice) {
      if (invoice['type'] != 'SALE' ||
          invoice['status'] == 'CANCELLED' ||
          invoice['status'] == 'DELETED') {
        return false;
      }
      if (_sellerFilter.isNotEmpty &&
          invoice['created_by']?.toString() != _sellerFilter) {
        return false;
      }
      if (query.isEmpty) return true;
      final customer = _findById(customers, invoice['customer_id']);
      return <String>[
        _text(invoice, 'invoice_number'),
        _text(invoice, 'status'),
        customer == null ? '' : _text(customer, 'name'),
        _sellerName(invoice['created_by'], sellers),
        _text(invoice, 'created_by'),
      ].any((value) => value.toLowerCase().contains(query));
    }).toList()
      ..sort((left, right) {
        final leftDate = DateTime.tryParse(
          left['invoice_date']?.toString() ?? '',
        );
        final rightDate = DateTime.tryParse(
          right['invoice_date']?.toString() ?? '',
        );
        return (rightDate ?? DateTime.fromMillisecondsSinceEpoch(0))
            .compareTo(leftDate ?? DateTime.fromMillisecondsSinceEpoch(0));
      });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('إدارة المبيعات والفواتير'),
          actions: [
            IconButton(
              tooltip: 'تحديث البيانات المحلية',
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: FutureBuilder<OwnerModuleSnapshot>(
          future: _snapshot,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('تعذر قراءة المبيعات المحلية.'),
                    OutlinedButton(
                      onPressed: _reload,
                      child: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final records = snapshot.data!.records;
            return FutureBuilder<List<SellerProfile>>(
              future: _sellers,
              builder: (context, sellerSnapshot) {
                final sellers = sellerSnapshot.data ?? const <SellerProfile>[];
                return _buildSalesList(
                  invoices: records['invoices'] ?? [],
                  invoiceItems: records['invoice_items'] ?? [],
                  products: records['products'] ?? [],
                  customers: records['customers'] ?? [],
                  returns: records['sales_returns'] ?? [],
                  returnItems: records['return_items'] ?? [],
                  sellers: sellers,
                  sellerProfilesUnavailable: sellerSnapshot.hasError,
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildSalesList({
    required List<Map<String, dynamic>> invoices,
    required List<Map<String, dynamic>> invoiceItems,
    required List<Map<String, dynamic>> products,
    required List<Map<String, dynamic>> customers,
    required List<Map<String, dynamic>> returns,
    required List<Map<String, dynamic>> returnItems,
    required List<SellerProfile> sellers,
    required bool sellerProfilesUnavailable,
  }) {
    final sales = _visibleSales(invoices, customers, sellers);
    final sellerIds = invoices
        .where((row) => row['type'] == 'SALE')
        .map((row) => row['created_by']?.toString())
        .whereType<String>()
        .toSet()
        .toList()
      ..sort();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'عرض إداري لفواتير المتجر المحلية. الأرقام تعكس آخر بيانات '
          'وصلت إلى هذا الجهاز، وليست دليلاً على اكتمال المزامنة.',
        ),
        if (sellerProfilesUnavailable)
          const Text(
            'تعذر تحميل أسماء البائعين؛ تظهر معرفاتهم حتى يتوفر الاتصال.',
          ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            title: const Text('عدد الفواتير المعروضة'),
            trailing: Text(sales.length.toString()),
          ),
        ),
        Card(
          child: ListTile(
            title: const Text('إجمالي قيمة الفواتير المعروضة'),
            subtitle: const Text('قبل خصم المرتجعات'),
            trailing: Text(_sum(sales.map((row) => row['total_amount']))),
          ),
        ),
        TextField(
          key: const Key('owner-sales-search'),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            labelText: 'بحث برقم الفاتورة أو العميل أو البائع',
            border: OutlineInputBorder(),
          ),
          onChanged: (value) => setState(() => _query = value.trim()),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: const Key('owner-sales-seller-filter'),
          initialValue: _sellerFilter,
          decoration: const InputDecoration(labelText: 'تصفية حسب البائع'),
          items: [
            const DropdownMenuItem(
              value: '',
              child: Text('جميع البائعين'),
            ),
            ...sellerIds.map(
              (id) => DropdownMenuItem(
                value: id,
                child: Text(_sellerName(id, sellers)),
              ),
            ),
          ],
          onChanged: (value) => setState(() => _sellerFilter = value ?? ''),
        ),
        const SizedBox(height: 12),
        const Text('ملخص المبيعات حسب المستخدم'),
        ..._sellerSummary(invoices, sellers),
        const SizedBox(height: 12),
        const Text('فواتير البيع'),
        if (sales.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('لا توجد فواتير مطابقة في البيانات المحلية.'),
            ),
          ),
        ...sales.map((invoice) {
          final customer = _findById(customers, invoice['customer_id']);
          return Card(
            child: ListTile(
              title: Text(_text(invoice, 'invoice_number')),
              subtitle: Text(
                'العميل: ' +
                (customer == null ? '—' : _text(customer, 'name')) +
                ' · البائع: ' +
                _sellerName(invoice['created_by'], sellers) +
                '\nالتاريخ: ' + _text(invoice, 'invoice_date') +
                ' · الحالة: ' + _text(invoice, 'status'),
              ),
              isThreeLine: true,
              trailing: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(_text(invoice, 'total_amount')),
                  Text('متبقي: ' + _text(invoice, 'remaining_amount')),
                ],
              ),
              onTap: () => _showInvoiceDetails(
                invoice: invoice,
                customer: customer,
                sellers: sellers,
                products: products,
                items: invoiceItems,
                returns: returns,
                returnItems: returnItems,
              ),
            ),
          );
        }),
      ],
    );
  }

  List<Widget> _sellerSummary(
    List<Map<String, dynamic>> invoices,
    List<SellerProfile> sellers,
  ) {
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final invoice in invoices) {
      if (invoice['type'] != 'SALE' ||
          invoice['status'] == 'CANCELLED' ||
          invoice['status'] == 'DELETED') {
        continue;
      }
      final sellerId = invoice['created_by']?.toString() ?? '';
      grouped.putIfAbsent(sellerId, () => []).add(invoice);
    }
    final ids = grouped.keys.toList()..sort();
    return ids.map((id) {
      final rows = grouped[id]!;
      return Card(
        child: ListTile(
          title: Text(_sellerName(id, sellers)),
          subtitle: Text('عدد الفواتير: ' + rows.length.toString()),
          trailing: Text(_sum(rows.map((row) => row['total_amount']))),
        ),
      );
    }).toList();
  }

  Future<void> _showInvoiceDetails({
    required Map<String, dynamic> invoice,
    required Map<String, dynamic>? customer,
    required List<SellerProfile> sellers,
    required List<Map<String, dynamic>> products,
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> returns,
    required List<Map<String, dynamic>> returnItems,
  }) async {
    final invoiceId = invoice['id']?.toString();
    final lines = items
        .where((row) => row['invoice_id']?.toString() == invoiceId)
        .toList();
    final invoiceReturns = returns
        .where((row) => row['original_invoice_id']?.toString() == invoiceId)
        .toList();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('الفاتورة ' + _text(invoice, 'invoice_number')),
        content: SizedBox(
          width: 680,
          height: 460,
          child: ListView(
            children: [
              Text(
                'العميل: ' +
                (customer == null ? '—' : _text(customer, 'name')),
              ),
              Text('البائع: ' + _sellerName(invoice['created_by'], sellers)),
              Text('الحالة: ' + _text(invoice, 'status')),
              Text('الإجمالي: ' + _text(invoice, 'total_amount')),
              Text('المدفوع: ' + _text(invoice, 'paid_amount')),
              Text('المتبقي: ' + _text(invoice, 'remaining_amount')),
              const Divider(),
              const Text('الأصناف'),
              if (lines.isEmpty) const Text('لا توجد تفاصيل أصناف محلية.'),
              ...lines.map((line) {
                final product = _findById(products, line['product_id']);
                return ListTile(
                  title: Text(
                    product == null
                        ? _text(line, 'product_id')
                        : _text(product, 'name'),
                  ),
                  subtitle: Text(
                    'الكمية: ' + _text(line, 'quantity') +
                    ' · سعر الوحدة: ' + _text(line, 'unit_price'),
                  ),
                  trailing: Text(_text(line, 'line_total')),
                );
              }),
              const Divider(),
              const Text('المرتجعات المرتبطة'),
              if (invoiceReturns.isEmpty)
                const Text('لا توجد مرتجعات مسجلة محلياً لهذه الفاتورة.'),
              ...invoiceReturns.map((returnRow) {
                final returnId = returnRow['id']?.toString();
                final count = returnItems
                    .where((row) => row['return_id']?.toString() == returnId)
                    .length;
                return ListTile(
                  title: Text(_text(returnRow, 'return_number')),
                  subtitle: Text(
                    _text(returnRow, 'reason') + ' · أصناف: ' +
                    count.toString() + ' · ' +
                    _text(returnRow, 'refund_method'),
                  ),
                  trailing: Text(_text(returnRow, 'total_amount')),
                );
              }),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }
}
