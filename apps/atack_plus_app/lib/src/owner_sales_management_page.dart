import 'package:atack_plus/l10n/app_localizations.dart';
import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/src/display_format.dart';
import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/fixed_decimal.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:material_ui/material_ui.dart';

typedef _LoadedSellers = ({List<SellerProfile> profiles, bool unavailable});

typedef _OwnerSalesData = ({
  OwnerModuleSnapshot snapshot,
  _LoadedSellers sellers,
});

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
  late Future<_OwnerSalesData> _data;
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
    _data = _loadData();
  }

  Future<_LoadedSellers> _loadSellers() async {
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
      return (profiles: sellers, unavailable: false);
    } catch (_) {
      final cached = await store.records(
        storeId: widget.storeId,
        tableName: 'owner_seller_profiles',
      );
      final profiles = cached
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
      return (profiles: profiles, unavailable: true);
    }
  }

  Future<OwnerModuleSnapshot> _loadSnapshot() => OfflineStore(widget.database)
      .ownerModuleSnapshot(storeId: widget.storeId, tableNames: _tableNames);

  // Resolve seller identities and the SQLite dashboard snapshot as one value.
  // This avoids rendering a completed invoice snapshot with a still-pending
  // nested seller FutureBuilder for one frame.
  Future<_OwnerSalesData> _loadData() async {
    final sellers = await _loadSellers();
    final snapshot = await _loadSnapshot();
    return (snapshot: snapshot, sellers: sellers);
  }

  void _reload() {
    setState(() => _data = _loadData());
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
    return formatDisplayDecimal(total);
  }

  String _number(Map<String, dynamic> row, String key) =>
      formatDisplayNumber(row[key]);

  String _statusLabel(String status) {
    final l10n = AppLocalizations.of(context);
    return switch (status) {
      'DRAFT' => l10n.businessStatusDraft,
      'CANCELLED' => l10n.businessStatusCancelled,
      'DELETED' => l10n.businessStatusDeleted,
      'PAID' => l10n.businessStatusPaid,
      'PARTIAL' => l10n.businessStatusPartial,
      'CREDIT' => l10n.businessStatusCredit,
      'UNPAID' => l10n.businessStatusUnpaid,
      'REFUNDED' => l10n.businessStatusRefunded,
      _ => status,
    };
  }

  String _refundMethodLabel(String method) {
    final l10n = AppLocalizations.of(context);
    return switch (method) {
      'CASH' => l10n.businessCash,
      'CREDIT' => l10n.salesRefundCredit,
      'OWNER_SETTLEMENT' => l10n.salesRefundOwnerSettlement,
      _ => method,
    };
  }

  String _text(Map<String, dynamic> row, String key) {
    final value = row[key];
    return value == null || value.toString().isEmpty ? '—' : value.toString();
  }

  Map<String, dynamic>? _findById(List<Map<String, dynamic>> rows, Object? id) {
    for (final row in rows) {
      if (row['id'] == id) return row;
    }
    return null;
  }

  String _sellerName(Object? sellerId, List<SellerProfile> sellers) {
    if (sellerId == widget.ownerUserId) return AppLocalizations.of(context).salesOwner;
    for (final seller in sellers) {
      if (seller.userId == sellerId) return seller.fullName;
    }
    return AppLocalizations.of(context).salesUnknownSeller;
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
    }).toList()..sort((left, right) {
      final leftDate = DateTime.tryParse(
        left['invoice_date']?.toString() ?? '',
      );
      final rightDate = DateTime.tryParse(
        right['invoice_date']?.toString() ?? '',
      );
      return (rightDate ?? DateTime.fromMillisecondsSinceEpoch(0)).compareTo(
        leftDate ?? DateTime.fromMillisecondsSinceEpoch(0),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context).salesManagementTitle),
        actions: [
          IconButton(
            tooltip: AppLocalizations.of(context).salesUpdateLocalData,
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<_OwnerSalesData>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(AppLocalizations.of(context).salesReadSalesError),
                  OutlinedButton(
                    onPressed: _reload,
                    child: Text(AppLocalizations.of(context).salesRetry),
                  ),
                ],
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final loaded = snapshot.data!;
          final records = loaded.snapshot.records;
          return _buildSalesList(
            invoices: records['invoices'] ?? [],
            invoiceItems: records['invoice_items'] ?? [],
            products: records['products'] ?? [],
            customers: records['customers'] ?? [],
            returns: records['sales_returns'] ?? [],
            returnItems: records['return_items'] ?? [],
            sellers: loaded.sellers.profiles,
            sellerProfilesUnavailable: loaded.sellers.unavailable,
          );
        },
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
    final sellerIds =
        invoices
            .where((row) => row['type'] == 'SALE')
            .map((row) => row['created_by']?.toString())
            .whereType<String>()
            .toSet()
            .toList()
          ..sort();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
                      AppLocalizations.of(context).salesManagementSubtitle,
        ),
        if (sellerProfilesUnavailable)
          Text(
            AppLocalizations.of(context).salesLoadSellersError,
          ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            title: Text(AppLocalizations.of(context).salesInvoicesCount),
            trailing: Text(sales.length.toString()),
          ),
        ),
        Card(
          child: ListTile(
            title: Text(AppLocalizations.of(context).salesTotalValue),
            subtitle: Text(AppLocalizations.of(context).salesBeforeDiscount),
            trailing: Text(_sum(sales.map((row) => row['total_amount']))),
          ),
        ),
        TextField(
          key: const Key('owner-sales-search'),
          decoration: InputDecoration(
            prefixIcon: Icon(Icons.search),
            labelText: AppLocalizations.of(context).salesSearchPlaceholder,
            border: OutlineInputBorder(),
          ),
          onChanged: (value) => setState(() => _query = value.trim()),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: const Key('owner-sales-seller-filter'),
          initialValue: _sellerFilter,
          isExpanded: true,
          decoration: InputDecoration(labelText: AppLocalizations.of(context).salesFilterBySeller),
          items: [
            DropdownMenuItem(value: '', child: Text(AppLocalizations.of(context).salesAllSellers)),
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
        Text(AppLocalizations.of(context).salesSummaryByUser),
        ..._sellerSummary(invoices, sellers),
        const SizedBox(height: 12),
        Text(AppLocalizations.of(context).salesInvoices),
        if (sales.isEmpty)
          Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(AppLocalizations.of(context).salesNoMatchingInvoices),
            ),
          ),
        ...sales.map((invoice) {
          final customer = _findById(customers, invoice['customer_id']);
          return Card(
            child: ListTile(
              title: Text(_text(invoice, 'invoice_number')),
              subtitle: Text(
                AppLocalizations.of(context).salesCustomer +
                    ': ' +
                    (customer == null ? '—' : _text(customer, 'name')) +
                    ' · ' +
                    AppLocalizations.of(context).salesSeller +
                    ': ' +
                    _sellerName(invoice['created_by'], sellers) +
                    '\n' +
                    AppLocalizations.of(context).salesDate +
                    ': ' +
                    formatLtrIdentifier(
                      formatDisplayDateTime(invoice['invoice_date']),
                    ) +
                    ' · ' +
                    AppLocalizations.of(context).salesStatus +
                    ': ' +
                    _statusLabel(_text(invoice, 'status')),
              ),
              isThreeLine: true,
              trailing: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(_number(invoice, 'total_amount')),
                  Text(
                    AppLocalizations.of(context).salesRemaining +
                        ': ' +
                        _number(invoice, 'remaining_amount'),
                  ),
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
          subtitle: Text(
            AppLocalizations.of(context).salesCount +
                ': ' +
                rows.length.toString(),
          ),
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
        title: Text(
          AppLocalizations.of(context).salesInvoice +
              ' ' +
              _text(invoice, 'invoice_number'),
        ),
        content: SizedBox(
          width: MediaQuery.of(context).size.width < 720
              ? MediaQuery.of(context).size.width - 48
              : 680,
          height: MediaQuery.of(context).size.height < 720
              ? MediaQuery.of(context).size.height * 0.7
              : 460,
          child: ListView(
            children: [
              Text(
                AppLocalizations.of(context).salesCustomer +
                    ': ' +
                    (customer == null ? '—' : _text(customer, 'name')),
              ),
              Text(
                AppLocalizations.of(context).salesSeller +
                    ': ' +
                    _sellerName(invoice['created_by'], sellers),
              ),
              Text(
                AppLocalizations.of(context).salesStatus +
                    ': ' +
                    _statusLabel(_text(invoice, 'status')),
              ),
              Text(
                AppLocalizations.of(context).salesTotal +
                    ': ' +
                    _number(invoice, 'total_amount'),
              ),
              Text(
                AppLocalizations.of(context).salesPaid +
                    ': ' +
                    _number(invoice, 'paid_amount'),
              ),
              Text(
                AppLocalizations.of(context).salesRemaining +
                    ': ' +
                    _number(invoice, 'remaining_amount'),
              ),
              const Divider(),
              Text(AppLocalizations.of(context).salesItems),
              if (lines.isEmpty) Text(AppLocalizations.of(context).salesNoItems),
              ...lines.map((line) {
                final product = _findById(products, line['product_id']);
                return ListTile(
                  title: Text(
                    product == null
                        ? AppLocalizations.of(context).salesUnknownProduct
                        : _text(product, 'name'),
                  ),
                  subtitle: Text(
                    AppLocalizations.of(context).salesQuantity +
                        ': ' +
                        _number(line, 'quantity') +
                        ' · ' +
                        AppLocalizations.of(context).salesUnitPrice +
                        ': ' +
                        _number(line, 'unit_price'),
                  ),
                  trailing: Text(_number(line, 'line_total')),
                );
              }),
              const Divider(),
              Text(AppLocalizations.of(context).salesRelatedReturns),
              if (invoiceReturns.isEmpty)
                Text(AppLocalizations.of(context).salesNoReturns),
              ...invoiceReturns.map((returnRow) {
                final returnId = returnRow['id']?.toString();
                final count = returnItems
                    .where((row) => row['return_id']?.toString() == returnId)
                    .length;
                return ListTile(
                  title: Text(_text(returnRow, 'return_number')),
                  subtitle: Text(
                    '${_text(returnRow, 'reason')} · '
                    '${AppLocalizations.of(context).salesItems}: $count\n'
                    '${_refundMethodLabel(_text(returnRow, 'refund_method'))}',
                  ),
                  isThreeLine: true,
                  trailing: Text(_number(returnRow, 'total_amount')),
                );
              }),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(AppLocalizations.of(context).salesClose),
          ),
        ],
      ),
    );
  }
}
