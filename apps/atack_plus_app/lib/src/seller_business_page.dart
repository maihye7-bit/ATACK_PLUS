import 'package:atack_plus/l10n/app_localizations.dart';
import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/display_format.dart';
import 'package:atack_plus/src/fixed4.dart';
import 'package:atack_plus/src/fixed_decimal.dart';
import 'package:atack_plus/src/local_business_store.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:atack_plus/src/sync_operation_type.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

class SellerBusinessPage extends StatefulWidget {
  const SellerBusinessPage({
    required this.storeId,
    required this.userId,
    required this.database,
    super.key,
  });

  final String storeId;
  final String userId;
  final AtackDatabase database;

  @override
  State<SellerBusinessPage> createState() => _SellerBusinessPageState();
}

class _SellerBusinessPageState extends State<SellerBusinessPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late final OfflineStore _store;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _store = OfflineStore(widget.database);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context).sellerSalesReturns),
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: AppLocalizations.of(context).sellerNewSale),
            Tab(child: Text(AppLocalizations.of(context).sellerReturnProcess)),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _SaleTab(
            storeId: widget.storeId,
            userId: widget.userId,
            store: _store,
            database: widget.database,
          ),
          _ReturnTab(
            storeId: widget.storeId,
            userId: widget.userId,
            store: _store,
          ),
        ],
      ),
    );
  }
}

class _LocalBusinessData {
  const _LocalBusinessData({
    required this.products,
    required this.units,
    required this.customers,
    required this.stock,
    required this.locations,
    required this.invoices,
    required this.invoiceItems,
    required this.returns,
    required this.returnItems,
    required this.pending,
  });

  final List<Map<String, dynamic>> products;
  final List<Map<String, dynamic>> units;
  final List<Map<String, dynamic>> customers;
  final List<Map<String, dynamic>> stock;
  final List<Map<String, dynamic>> locations;
  final List<Map<String, dynamic>> invoices;
  final List<Map<String, dynamic>> invoiceItems;
  final List<Map<String, dynamic>> returns;
  final List<Map<String, dynamic>> returnItems;
  final List<PendingOperation> pending;

  _LocalBusinessData withPendingOperations(List<PendingOperation> pending) {
    return _LocalBusinessData(
      products: products,
      units: units,
      customers: customers,
      stock: stock,
      locations: locations,
      invoices: invoices,
      invoiceItems: invoiceItems,
      returns: returns,
      returnItems: returnItems,
      pending: pending,
    );
  }
}

Future<_LocalBusinessData> _loadBusinessData(
  OfflineStore store,
  String storeId,
) async {
  final products = await store.records(storeId: storeId, tableName: 'products');
  final units = await store.records(
    storeId: storeId,
    tableName: 'product_units',
  );
  final customers = await store.records(
    storeId: storeId,
    tableName: 'customers',
  );
  final stock = await store.records(storeId: storeId, tableName: 'stock');
  final locations = await store.records(
    storeId: storeId,
    tableName: 'locations',
  );
  final invoices = await store.records(storeId: storeId, tableName: 'invoices');
  final invoiceItems = await store.records(
    storeId: storeId,
    tableName: 'invoice_items',
  );
  final returns = await store.records(
    storeId: storeId,
    tableName: 'sales_returns',
  );
  final returnItems = await store.records(
    storeId: storeId,
    tableName: 'return_items',
  );
  final pending = await store.pendingOperations(storeId);
  return _LocalBusinessData(
    products: products,
    units: units,
    customers: customers,
    stock: stock,
    locations: locations,
    invoices: invoices,
    invoiceItems: invoiceItems,
    returns: returns,
    returnItems: returnItems,
    pending: pending,
  );
}

class _SaleTab extends StatefulWidget {
  const _SaleTab({
    required this.storeId,
    required this.userId,
    required this.store,
    required this.database,
  });

  final String storeId;
  final String userId;
  final OfflineStore store;
  final AtackDatabase database;

  @override
  State<_SaleTab> createState() => _SaleTabState();
}

class _SaleTabState extends State<_SaleTab> {
  late Future<_LocalBusinessData> _data;
  late final LocalBusinessStore _localStore;

  @override
  void initState() {
    super.initState();
    _localStore = LocalBusinessStore(widget.database);
    _data = _loadBusinessData(widget.store, widget.storeId);
  }

  Future<void> _refresh() async {
    final refreshedData = _loadBusinessData(widget.store, widget.storeId);
    setState(() {
      _data = refreshedData;
    });
    await refreshedData;
  }

  Future<void> _composeSale(_LocalBusinessData data) async {
    final locationId = _defaultLocationId(data);
    if (locationId == null) {
      _showMessage(AppLocalizations.of(context).sellerNoWarehouse);
      return;
    }
    final draft = await showDialog<_SaleDraft>(
      context: context,
      builder: (context) => _SaleDialog(
        products: data.products,
        units: data.units,
        customers: data.customers,
        locationId: locationId,
      ),
    );
    if (draft == null || !mounted) return;

    final lines = draft.items
        .map(
          (item) => LocalSaleLine(
            id: item['id']! as String,
            productId: item['product_id']! as String,
            unitId: item['unit_id']! as String,
            quantity: Fixed4.parse(item['quantity']! as String),
            unitPrice: item['unit_price']! as String,
            discountAmount: (item['discount_amount'] ?? '0').toString(),
          ),
        )
        .toList(growable: false);
    try {
      // Stock validation, the local stock decrement, the invoice, its lines,
      // the stock movement and the Outbox row commit as one transaction.
      await _localStore.recordSale(
        storeId: widget.storeId,
        userId: widget.userId,
        operationId: draft.operationId,
        invoiceId: draft.entityId,
        invoiceNumber: draft.payload['invoice_number']! as String,
        locationId: locationId,
        lines: lines,
        customerId: draft.payload['customer_id'] as String?,
        paymentMethod: (draft.payload['payment_method'] ?? 'CASH').toString(),
        paidAmount: Fixed4.parse(draft.payload['paid_amount']! as String),
      );
    } on LocalSaleException catch (error) {
      _showMessage(_localSaleMessage(context, error.code));
      return;
    }
    final pending = await widget.store.pendingOperations(widget.storeId);
    if (!mounted) return;
    setState(() {
      _data = Future.value(data.withPendingOperations(pending));
    });
    _showMessage(AppLocalizations.of(context).sellerSaveInvoiceSuccess);
  }

  String? _defaultLocationId(_LocalBusinessData data) {
    final activeLocations = data.locations
        .where((location) => location['is_active'] != false)
        .toList(growable: false);
    Map<String, dynamic>? defaultLocation;
    for (final location in activeLocations) {
      if (location['is_default'] == true) {
        defaultLocation = location;
        break;
      }
    }
    defaultLocation ??= activeLocations
        .cast<Map<String, dynamic>?>()
        .firstWhere(
          (location) => location?['code'] == 'main',
          orElse: () => null,
        );
    return defaultLocation?['id']?.toString();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_LocalBusinessData>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
                      return Center(child: Text(AppLocalizations.of(context).sellerReadCatalogError));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snapshot.data!;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            FilledButton.icon(
              onPressed: () => _composeSale(data),
              icon: const Icon(Icons.point_of_sale),
              label: Text(AppLocalizations.of(context).sellerOfflineInvoice),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
              label: Text(AppLocalizations.of(context).sellerUpdateLocalData),
            ),
            const SizedBox(height: 12),
            Text(
              AppLocalizations.of(context).sellerLocalProductsCount(data.products.where((row) => row['is_active'] != false).length),
            ),
            Text(
              AppLocalizations.of(context).sellerPendingInvoicesCount(data.pending.where((op) => op.operationType == SyncOperationType.saleInvoice).length),
            ),
            if (data.products.isEmpty)
              Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    AppLocalizations.of(context).sellerNoLocalCatalog,
                  ),
                ),
              )
            else
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppLocalizations.of(context).sellerLocalProductsCount(
                          data.products.where((row) => row['is_active'] != false).length,
                        ),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 220),
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: data.products
                              .where((row) => row['is_active'] != false)
                              .length,
                          itemBuilder: (context, index) {
                            final product = data.products
                                .where((row) => row['is_active'] != false)
                                .elementAt(index);
                            final name = product['name']?.toString() ?? '';
                            final price = product['default_sale_price']?.toString() ?? '';
                            final barcode = product['barcode']?.toString() ?? '';
                            return ListTile(
                              dense: true,
                              title: Text(name),
                              subtitle: Text(
                                barcode.isEmpty ? '' : barcode,
                              ),
                              trailing: Text(price),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SaleDialog extends StatefulWidget {
  const _SaleDialog({
    required this.products,
    required this.units,
    required this.customers,
    required this.locationId,
  });

  final List<Map<String, dynamic>> products;
  final List<Map<String, dynamic>> units;
  final List<Map<String, dynamic>> customers;
  final String locationId;

  @override
  State<_SaleDialog> createState() => _SaleDialogState();
}

class _SaleDialogState extends State<_SaleDialog> {
  final _productSearchController = TextEditingController();
  final _quantityController = TextEditingController(text: '1');
  final _paidController = TextEditingController(text: '0');
  final _uuid = const Uuid();

  String? _selectedUnitKey;
  String? _selectedCustomerId;
  String _productQuery = '';
  final List<_SaleLine> _cart = [];
  String? _error;

  List<_CatalogUnit> get _catalogUnits =>
      _buildCatalogUnits(widget.products, widget.units);

  List<_CatalogUnit> get _visibleUnits => _filterUnits(_productQuery);

  String? get _visibleSelectedUnitKey {
    final key = _selectedUnitKey;
    if (key == null) return null;
    return _visibleUnits.any((unit) => unit.key == key) ? key : null;
  }

  List<_CatalogUnit> _filterUnits(String value) {
    final query = value.trim().toLowerCase();
    if (query.isEmpty) return _catalogUnits;
    return _catalogUnits
        .where((unit) {
          return unit.productName.toLowerCase().contains(query) ||
              unit.unitId.toLowerCase().contains(query) ||
              unit.barcode.toLowerCase().contains(query);
        })
        .toList(growable: false);
  }

  _CatalogUnit? get _selectedUnit {
    final key = _selectedUnitKey;
    if (key == null) return null;
    for (final unit in _catalogUnits) {
      if (unit.key == key) return unit;
    }
    return null;
  }

  Fixed4 get _total {
    var total = Fixed4.zero;
    for (final line in _cart) {
      total += Fixed4.parse(line.quantity)
          .multiply(Fixed4.parse(line.unitPrice));
    }
    return total;
  }

  @override
  void dispose() {
    _productSearchController.dispose();
    _quantityController.dispose();
    _paidController.dispose();
    super.dispose();
  }

  void _addLine() {
    final unit = _selectedUnit;
    if (unit == null) {
      setState(() => _error = AppLocalizations.of(context).sellerSelectProductAndUnit);
      return;
    }
    _addUnitLine(unit);
  }

  void _addBarcodeLine() {
    final barcode = _productSearchController.text.trim();
    if (barcode.isEmpty) {
      setState(() => _error = AppLocalizations.of(context).sellerScanBarcodeFirst);
      return;
    }
    final matches = widget.products
        .where(
          (product) =>
              product['barcode']?.toString().trim() == barcode &&
              product['is_active'] != false &&
              product['deleted_at'] == null,
        )
        .toList();
    if (matches.length != 1) {
      setState(
        () => _error = matches.isEmpty
            ? AppLocalizations.of(context).sellerBarcodeNotFound
            : AppLocalizations.of(context).sellerBarcodeDuplicate
      );
      return;
    }
    final productId = matches.single['id'];
    final primaryUnitId = matches.single['primary_unit_id'];
    final unit = _catalogUnits.where(
      (candidate) =>
          candidate.productId == productId && candidate.unitId == primaryUnitId,
    );
    if (unit.length != 1) {
      setState(() => _error = AppLocalizations.of(context).sellerUnitNotConfigured);
      return;
    }
    _addUnitLine(unit.single);
    if (_error == null) {
      _productSearchController.clear();
      setState(() {
        _productQuery = '';
        _selectedUnitKey = unit.single.key;
      });
    }
  }

  void _addUnitLine(_CatalogUnit unit) {
    try {
      final quantity = Fixed4.parse(_quantityController.text);
      if (quantity <= Fixed4.zero) {
        setState(() => _error = AppLocalizations.of(context).sellerQuantityPositive);
        return;
      }
      setState(() {
        _selectedUnitKey = unit.key;
        _cart.add(
          _SaleLine(
            productId: unit.productId,
            productName: unit.productName,
            unitId: unit.unitId,
            unitFactor: unit.conversionFactor,
            unitPrice: unit.price,
            quantity: quantity.toString(),
          ),
        );
        _quantityController.text = '1';
        _paidController.text = formatDisplayNumber(_total);
        _error = null;
      });
    } on FormatException {
      setState(() => _error = AppLocalizations.of(context).sellerQuantityDecimal);
    } on RangeError {
      setState(() => _error = AppLocalizations.of(context).sellerQuantityRange);
    }
  }

  void _removeLine(int index) {
    setState(() {
      _cart.removeAt(index);
      _paidController.text = formatDisplayNumber(_total);
    });
  }

  void _submit() {
    if (_cart.isEmpty) {
      setState(() => _error = AppLocalizations.of(context).sellerAtLeastOneItem);
      return;
    }
    try {
      final total = _total;
      final paid = Fixed4.parse(
        _paidController.text.trim().isEmpty
            ? total.toString()
            : _paidController.text,
      );
      if (paid < Fixed4.zero || paid > total) {
        setState(
          () => _error = AppLocalizations.of(context).sellerPaidRange,
        );
        return;
      }
      if (paid < total && _selectedCustomerId == null) {
        setState(() => _error = AppLocalizations.of(context).sellerSelectCustomer);
        return;
      }

      final operationId = _uuid.v4();
      final invoiceId = _uuid.v4();
      final now = DateTime.now().toUtc().toIso8601String();
      final payload = <String, Object?>{
        'id': invoiceId,
        'invoice_number':
            'S-${operationId.replaceAll('-', '').substring(0, 20)}',
        'customer_id': _selectedCustomerId,
        'invoice_date': now,
        'location_id': widget.locationId,
        'paid_amount': paid.toString(),
        'payment_method': 'CASH',
        'items': _cart
            .map(
              (line) => <String, Object?>{
                'id': _uuid.v4(),
                'product_id': line.productId,
                'quantity': line.quantity,
                'unit_id': line.unitId,
                'unit_price': line.unitPrice,
                'discount_amount': '0',
                'tax_rate': '0',
              },
            )
            .toList(),
      };
      Navigator.of(context).pop(
        _SaleDraft(
          operationId: operationId,
          entityId: invoiceId,
          payload: payload,
          items: payload['items']! as List<Map<String, Object?>>,
        ),
      );
    } on FormatException {
      setState(() => _error = AppLocalizations.of(context).sellerAmountDecimal);
    } on RangeError {
      setState(() => _error = AppLocalizations.of(context).sellerAmountRange);
    }
  }

  @override
  Widget build(BuildContext context) {
    final units = _catalogUnits;
    final visibleUnits = _visibleUnits;
    if (_selectedUnitKey == null && units.isNotEmpty && _productQuery.isEmpty) {
      _selectedUnitKey = units.first.key;
      _paidController.text = formatDisplayNumber(_total);
    }
    final selectedUnit = _selectedUnit;
    return AlertDialog(
      title: Text(AppLocalizations.of(context).sellerNewInvoice),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('seller-product-search'),
                controller: _productSearchController,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context).sellerSearchProduct,
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (value) {
                  final matches = _filterUnits(value);
                  setState(() {
                    _productQuery = value;
                    _selectedUnitKey = matches.length == 1
                        ? matches.single.key
                        : null;
                  });
                },
                onSubmitted: (_) => _addBarcodeLine(),
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: _addBarcodeLine,
                  icon: const Icon(Icons.barcode_reader),
                  label: Text(AppLocalizations.of(context).sellerAddByBarcode),
                ),
              ),
              DropdownButtonFormField<String>(
                initialValue: _visibleSelectedUnitKey,
                isExpanded: true,
                decoration: InputDecoration(labelText: AppLocalizations.of(context).sellerUnitPrice),
                items: visibleUnits
                    .map(
                      (unit) => DropdownMenuItem(
                        value: unit.key,
                        child: Text(
                          '${unit.productName} · ${unit.unitId} · ${formatDisplayNumber(unit.price)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() {
                  _selectedUnitKey = value;
                }),
              ),
              const SizedBox(height: 6),
              Text(
                                  AppLocalizations.of(context).sellerApprovedPrice(selectedUnit == null ? '—' : formatDisplayNumber(selectedUnit.price)),
                key: const Key('seller-approved-sale-price'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _quantityController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(labelText: AppLocalizations.of(context).businessQuantity),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: AppLocalizations.of(context).sellerAddItem,
                    onPressed: _addLine,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ..._cart.indexed.map(
                (entry) => ListTile(
                  dense: true,
                  title: Text(entry.$2.productName),
                  subtitle: Text(
                    '${formatDisplayNumber(entry.$2.quantity)} × ${formatDisplayNumber(entry.$2.unitPrice)} '
                    '(${entry.$2.unitId})',
                  ),
                  trailing: IconButton(
                    onPressed: () => _removeLine(entry.$1),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                AppLocalizations.of(context).sellerTotalAmount(
                  formatDisplayNumber(_total),
                ),
              ),
              if (_cart.isEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  AppLocalizations.of(context).sellerCartEmptyHint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _selectedCustomerId ?? '',
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context).sellerCustomerCreditLabel,
                ),
                items: [
                  DropdownMenuItem(value: '', child: Text(AppLocalizations.of(context).sellerCash)),
                  ...widget.customers
                      .where((customer) => customer['is_active'] != false)
                      .map(
                        (customer) => DropdownMenuItem(
                          value: customer['id']! as String,
                          child: Text(
                            customer['name']! as String,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                ],
                onChanged: (value) => setState(() {
                  _selectedCustomerId = value == null || value.isEmpty
                      ? null
                      : value;
                }),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _paidController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context).sellerPaidAmount,
                  suffixText: AppLocalizations.of(context).currencySymbol,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(AppLocalizations.of(context).sellerCancel),
        ),
        FilledButton(onPressed: _submit, child: Text(AppLocalizations.of(context).businessSave)),
      ],
    );
  }
}

class _ReturnTab extends StatefulWidget {
  const _ReturnTab({
    required this.storeId,
    required this.userId,
    required this.store,
  });

  final String storeId;
  final String userId;
  final OfflineStore store;

  @override
  State<_ReturnTab> createState() => _ReturnTabState();
}

class _ReturnTabState extends State<_ReturnTab> {
  late Future<_LocalBusinessData> _data;

  @override
  void initState() {
    super.initState();
    _data = _loadBusinessData(widget.store, widget.storeId);
  }

  Future<void> _composeReturn(_LocalBusinessData data) async {
    final draft = await showDialog<_ReturnDraft>(
      context: context,
      builder: (context) => _ReturnDialog(
        invoices: data.invoices,
        invoiceItems: data.invoiceItems,
        products: data.products,
        returns: data.returns,
        returnItems: data.returnItems,
        pending: data.pending,
      ),
    );
    if (draft == null || !mounted) return;

    await widget.store.enqueueOperation(
      operationId: draft.operationId,
      storeId: widget.storeId,
      userId: widget.userId,
      operationType: SyncOperationType.saleReturn,
      entityId: draft.entityId,
      payload: draft.payload,
    );
    final pending = await widget.store.pendingOperations(widget.storeId);
    if (!mounted) return;
    setState(() {
      _data = Future.value(data.withPendingOperations(pending));
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context).sellerReturnSuccess),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_LocalBusinessData>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text(AppLocalizations.of(context).sellerReadInvoicesError));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snapshot.data!;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            FilledButton.icon(
              onPressed: () => _composeReturn(data),
              icon: const Icon(Icons.assignment_return_outlined),
              label: Text(AppLocalizations.of(context).sellerRegisterReturn),
            ),
            const SizedBox(height: 12),
            Text(
              AppLocalizations.of(context).sellerAvailableInvoicesCount(data.invoices.where((row) => row['type'] == 'SALE' && row['status'] != 'CANCELLED').length),
            ),
            if (data.invoices.isEmpty)
              Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(AppLocalizations.of(context).sellerNoInvoices),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ReturnDialog extends StatefulWidget {
  const _ReturnDialog({
    required this.invoices,
    required this.invoiceItems,
    required this.products,
    required this.returns,
    required this.returnItems,
    required this.pending,
  });

  final List<Map<String, dynamic>> invoices;
  final List<Map<String, dynamic>> invoiceItems;
  final List<Map<String, dynamic>> products;
  final List<Map<String, dynamic>> returns;
  final List<Map<String, dynamic>> returnItems;
  final List<PendingOperation> pending;

  @override
  State<_ReturnDialog> createState() => _ReturnDialogState();
}

class _ReturnDialogState extends State<_ReturnDialog> {
  final _quantityController = TextEditingController(text: '1');
  final _reasonController = TextEditingController();
  final _uuid = const Uuid();

  String? _invoiceId;
  String? _invoiceItemId;
  String _condition = 'GOOD';
  String _refundMethod = 'CREDIT';
  String? _error;

  List<Map<String, dynamic>> get _eligibleInvoices => widget.invoices
      .where(
        (invoice) =>
            invoice['type'] == 'SALE' && invoice['status'] != 'CANCELLED',
      )
      .toList();

  List<Map<String, dynamic>> get _eligibleLines {
    final invoiceId = _invoiceId;
    if (invoiceId == null) return const [];
    final returnedByLine = <String, Fixed4>{};
    final invoiceByReturnId = <String, String>{};
    for (final returnRecord in widget.returns) {
      final returnId = returnRecord['id'];
      final originalInvoiceId = returnRecord['original_invoice_id'];
      if (returnId is String && originalInvoiceId is String) {
        invoiceByReturnId[returnId] = originalInvoiceId;
      }
    }
    for (final returnedItem in widget.returnItems) {
      final itemId = returnedItem['invoice_item_id'];
      final returnId = returnedItem['return_id'];
      final quantity = returnedItem['quantity'];
      if (itemId is String &&
          returnId is String &&
          invoiceByReturnId[returnId] == invoiceId &&
          quantity != null) {
        returnedByLine[itemId] =
            (returnedByLine[itemId] ?? Fixed4.zero) + _fixed4(quantity);
      }
    }
    for (final operation in widget.pending.where(
      (pending) => pending.operationType == SyncOperationType.saleReturn,
    )) {
      if (operation.payload['invoice_id'] != invoiceId) continue;
      final items = operation.payload['items'];
      if (items is! List) continue;
      for (final item in items) {
        if (item is! Map<String, dynamic>) continue;
        final itemId = item['invoice_item_id'];
        final quantity = item['quantity'];
        if (itemId is String && quantity != null) {
          returnedByLine[itemId] =
              (returnedByLine[itemId] ?? Fixed4.zero) + _fixed4(quantity);
        }
      }
    }

    return widget.invoiceItems.where((line) {
      if (line['invoice_id'] != invoiceId) return false;
      final id = line['id'];
      final quantity = line['quantity'];
      if (id is! String || quantity == null) return false;
      return _fixed4(quantity) > (returnedByLine[id] ?? Fixed4.zero);
    }).toList();
  }

  bool get _anonymousInvoice {
    final invoice = widget.invoices.firstWhere(
      (row) => row['id'] == _invoiceId,
      orElse: () => const <String, dynamic>{},
    );
    final customerId = invoice['customer_id'];
    return customerId is! String || customerId.isEmpty;
  }

  String get _effectiveRefundMethod =>
      _anonymousInvoice ? 'OWNER_SETTLEMENT' : _refundMethod;

  String _remaining(Map<String, dynamic> line) {
    final id = line['id']! as String;
    final sold = _fixed4(line['quantity']);
    var returned = Fixed4.zero;
    final returnIds = widget.returns
        .where((record) => record['original_invoice_id'] == _invoiceId)
        .map((record) => record['id'])
        .whereType<String>()
        .toSet();
    for (final row in widget.returnItems.where(
      (record) =>
          record['invoice_item_id'] == id &&
          returnIds.contains(record['return_id']),
    )) {
      returned += _fixed4(row['quantity']);
    }
    for (final operation in widget.pending.where(
      (pending) =>
          pending.operationType == SyncOperationType.saleReturn &&
          pending.payload['invoice_id'] == _invoiceId,
    )) {
      final items = operation.payload['items'];
      if (items is! List) continue;
      for (final item in items) {
        if (item is Map<String, dynamic> &&
            item['invoice_item_id'] == id &&
            item['quantity'] != null) {
          returned += _fixed4(item['quantity']);
        }
      }
    }
    return (sold - returned).toString();
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  void _submit() {
    final invoiceId = _invoiceId;
    final lineId = _invoiceItemId;
    final reason = _reasonController.text.trim();
    if (invoiceId == null || lineId == null || reason.isEmpty) {
      setState(() => _error = AppLocalizations.of(context).sellerReturnSelect);
      return;
    }
    try {
      final quantity = Fixed4.parse(_quantityController.text);
      final line = _eligibleLines.firstWhere((item) => item['id'] == lineId);
      final remaining = Fixed4.parse(_remaining(line));
      if (quantity <= Fixed4.zero || quantity > remaining) {
      setState(() => _error = AppLocalizations.of(context).sellerReturnQtyExceeds);
        return;
      }
      final product = widget.products.firstWhere(
        (item) => item['id'] == line['product_id'],
        orElse: () => const <String, dynamic>{},
      );
      final productId = line['product_id'];
      if (productId is! String || product.isEmpty) {
        setState(() => _error = AppLocalizations.of(context).sellerItemUnavailable);
        return;
      }
      final operationId = _uuid.v4();
      final returnId = _uuid.v4();
      final payload = <String, Object?>{
        'id': returnId,
        'invoice_id': invoiceId,
        'return_number':
            'R-${operationId.replaceAll('-', '').substring(0, 20)}',
        'reason': reason,
        'refund_method': _effectiveRefundMethod,
        'items': [
          <String, Object?>{
            'invoice_item_id': lineId,
            'product_id': productId,
            'quantity': quantity.toString(),
            'unit_id': line['quantity_unit_id'],
            'return_condition': _condition,
          },
        ],
      };
      Navigator.of(context).pop(
        _ReturnDraft(
          operationId: operationId,
          entityId: returnId,
          payload: payload,
        ),
      );
    } on FormatException {
      setState(() => _error = AppLocalizations.of(context).sellerQuantityDecimal);
    } on RangeError {
      setState(() => _error = AppLocalizations.of(context).sellerQuantityRange);
    } on StateError {
      setState(() => _error = AppLocalizations.of(context).sellerMatchInvoiceLineError);
    }
  }

  @override
  Widget build(BuildContext context) {
    final invoices = _eligibleInvoices;
    if (_invoiceId == null && invoices.isNotEmpty) {
      _invoiceId = invoices.first['id']! as String;
    }
    final lines = _eligibleLines;
    if (_invoiceItemId == null && lines.isNotEmpty) {
      _invoiceItemId = lines.first['id']! as String;
    } else if (_invoiceItemId != null &&
        !lines.any((line) => line['id'] == _invoiceItemId)) {
      _invoiceItemId = lines.isEmpty ? null : lines.first['id']! as String;
    }
    return AlertDialog(
              title: Text(AppLocalizations.of(context).sellerReturnTitle),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _invoiceId,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context).salesInvoice,
                ),
                items: invoices
                    .map(
                      (invoice) => DropdownMenuItem(
                        value: invoice['id']! as String,
                        child: Text(
                          invoice['invoice_number']! as String,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() {
                  _invoiceId = value;
                  _invoiceItemId = null;
                  _refundMethod = 'CREDIT';
                }),
              ),
              const SizedBox(height: 8),
              if (_anonymousInvoice)
                InputDecorator(
                  decoration: InputDecoration(labelText: AppLocalizations.of(context).sellerReturnSettle),
                  child: Text(
                    AppLocalizations.of(context).sellerSettlementNote,
                  ),
                )
              else
                DropdownButtonFormField<String>(
                  initialValue: _refundMethod,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: AppLocalizations.of(context).sellerSettlementType),
                  items: [
                    DropdownMenuItem(
                      value: 'CREDIT',
                      child: Text(AppLocalizations.of(context).sellerCreditCustomer),
                    ),
                    DropdownMenuItem(
                      value: 'CASH',
                      child: Text(AppLocalizations.of(context).sellerDiscountThenCash),
                    ),
                  ],
                  onChanged: (value) =>
                      setState(() => _refundMethod = value ?? 'CREDIT'),
                ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _invoiceItemId,
                isExpanded: true,
                isDense: false,
                decoration: InputDecoration(labelText: AppLocalizations.of(context).sellerInvoiceLine),
                items: lines.map((line) {
                  final product = widget.products.firstWhere(
                    (item) => item['id'] == line['product_id'],
                    orElse: () => const <String, dynamic>{},
                  );
                  return DropdownMenuItem(
                    value: line['id']! as String,
                    child: Text(
                      AppLocalizations.of(context).sellerRemainingQty(product['name'] ?? AppLocalizations.of(context).sellerProduct, formatDisplayNumber(_remaining(line))),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: (value) => setState(() => _invoiceItemId = value),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _quantityController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(labelText: AppLocalizations.of(context).sellerReturnQty),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _condition,
                isExpanded: true,
                decoration: InputDecoration(labelText: AppLocalizations.of(context).sellerReturnCondition),
                items: [
                  DropdownMenuItem(value: 'GOOD', child: Text(AppLocalizations.of(context).sellerGoodCondition)),
                  DropdownMenuItem(value: 'DEFECTIVE', child: Text(AppLocalizations.of(context).sellerDefective)),
                  DropdownMenuItem(
                    value: 'UNSALEABLE',
                    child: Text(AppLocalizations.of(context).sellerUnusable),
                  ),
                ],
                onChanged: (value) =>
                    setState(() => _condition = value ?? 'GOOD'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _reasonController,
                maxLines: 2,
                decoration: InputDecoration(labelText: AppLocalizations.of(context).sellerReturnReason),
              ),
              const SizedBox(height: 8),
              Text(
                _effectiveRefundMethod == 'CASH'
                    ? AppLocalizations.of(context).sellerReturnDeductThenCash
                    : _effectiveRefundMethod == 'OWNER_SETTLEMENT'
                    ? AppLocalizations.of(context).sellerReturnStoreCommitment
                    : AppLocalizations.of(context).sellerReturnDeductDebt,
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(AppLocalizations.of(context).sellerCancel),
        ),
        FilledButton(onPressed: _submit, child: Text(AppLocalizations.of(context).businessSave)),
      ],
    );
  }
}

class _CatalogUnit {
  const _CatalogUnit({
    required this.productId,
    required this.productName,
    required this.unitId,
    required this.conversionFactor,
    required this.price,
    required this.barcode,
  });

  final String productId;
  final String productName;
  final String unitId;
  final String conversionFactor;
  final String price;
  final String barcode;

  String get key => '$productId::$unitId';
}

class _SaleLine {
  const _SaleLine({
    required this.productId,
    required this.productName,
    required this.unitId,
    required this.unitFactor,
    required this.unitPrice,
    required this.quantity,
  });

  final String productId;
  final String productName;
  final String unitId;
  final String unitFactor;
  final String unitPrice;
  final String quantity;
}

class _SaleDraft {
  const _SaleDraft({
    required this.operationId,
    required this.entityId,
    required this.payload,
    required this.items,
  });

  final String operationId;
  final String entityId;
  final Map<String, Object?> payload;
  final List<Map<String, Object?>> items;
}

class _ReturnDraft {
  const _ReturnDraft({
    required this.operationId,
    required this.entityId,
    required this.payload,
  });

  final String operationId;
  final String entityId;
  final Map<String, Object?> payload;
}

List<_CatalogUnit> _buildCatalogUnits(
  List<Map<String, dynamic>> products,
  List<Map<String, dynamic>> units,
) {
  final result = <_CatalogUnit>[];
  for (final product in products.where(
    (row) => row['is_active'] != false && row['deleted_at'] == null,
  )) {
    final productId = product['id'];
    final productName = product['name'];
    final primaryUnitId = product['primary_unit_id'];
    if (productId is! String ||
        productName is! String ||
        primaryUnitId is! String) {
      continue;
    }
    final defaultPrice = (product['default_sale_price'] ?? '0').toString();
    final productUnits = units
        .where((row) => row['product_id'] == productId)
        .toList();
    if (!productUnits.any((unit) => unit['unit_id'] == primaryUnitId)) {
      productUnits.add(<String, dynamic>{
        'unit_id': primaryUnitId,
        'conversion_factor': '1',
        'sale_price': defaultPrice,
        'is_primary': true,
      });
    }

    for (final unit in productUnits) {
      final unitId = unit['unit_id'];
      if (unitId is! String) continue;
      final factor = (unit['conversion_factor'] ?? '1').toString();
      final explicitPrice = unit['sale_price'];
      final price = explicitPrice != null
          ? explicitPrice.toString()
          : unitId == primaryUnitId
          ? defaultPrice
          : _multiplyPrice(defaultPrice, factor);
      result.add(
        _CatalogUnit(
          productId: productId,
          productName: productName,
          unitId: unitId,
          conversionFactor: factor,
          price: price,
          barcode: (product['barcode'] ?? '').toString(),
        ),
      );
    }
  }
  return result;
}

String _multiplyPrice(String price, String factor) {
  final parsedPrice = FixedDecimal.parse(price, scale: 4, precision: 18);
  final parsedFactor = FixedDecimal.parse(factor, scale: 6, precision: 18);
  return parsedPrice
      .multiplyTo(parsedFactor, outputScale: 4, outputPrecision: 18)
      .toString();
}

String _localSaleMessage(BuildContext context, String code) {
  switch (code) {
    case LocalBusinessStore.insufficientStockCode:
      return AppLocalizations.of(context).sellerStockInsufficient;
    case LocalBusinessStore.missingStockCode:
      return AppLocalizations.of(context).sellerNoStockAvailable;
    case LocalBusinessStore.unknownProductCode:
      return AppLocalizations.of(context).sellerCatalogUnavailable;
    case LocalBusinessStore.unknownUnitCode:
      return AppLocalizations.of(context).sellerUnitUnavailable;
    case LocalBusinessStore.creditRequiresCustomerCode:
      return AppLocalizations.of(context).sellerSelectCustomer;
    default:
      return AppLocalizations.of(context).sellerSaveInvoiceError;
  }
}

Fixed4 _fixed4(Object? value) => Fixed4.parse(value.toString());
