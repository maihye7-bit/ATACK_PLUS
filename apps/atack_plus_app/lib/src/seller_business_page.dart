import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/fixed4.dart';
import 'package:atack_plus/src/fixed_decimal.dart';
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
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('المبيعات والمرتجعات'),
          bottom: TabBar(
            controller: _tabs,
            tabs: const [
              Tab(text: 'بيع جديد'),
              Tab(text: 'مرتجع مبيعات'),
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
            ),
            _ReturnTab(
              storeId: widget.storeId,
              userId: widget.userId,
              store: _store,
            ),
          ],
        ),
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
  });

  final String storeId;
  final String userId;
  final OfflineStore store;

  @override
  State<_SaleTab> createState() => _SaleTabState();
}

class _SaleTabState extends State<_SaleTab> {
  late Future<_LocalBusinessData> _data;

  @override
  void initState() {
    super.initState();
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
      _showMessage('لا يوجد مستودع نشط متاح محلياً. نفّذ المزامنة أولاً.');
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

    final stockError = _stockValidationError(draft, data, locationId);
    if (stockError != null) {
      _showMessage(stockError);
      return;
    }

    // The base stock balance is the unreserved quantity the device held when it
    // validated the sale. It is sent per item so the server can detect a
    // shortfall caused by a committed movement without guessing a base state.
    final expectedByProduct = <String, String>{};
    for (final item in draft.items) {
      final productId = item['product_id']! as String;
      expectedByProduct.putIfAbsent(productId, () {
        var available = _decimal4('0');
        for (final row in data.stock.where(
          (record) =>
              record['product_id'] == productId &&
              record['location_id']?.toString() == locationId,
        )) {
          available +=
              _decimal4(row['quantity'] ?? '0') -
              _decimal4(row['reserved_quantity'] ?? '0');
        }
        return available.toString();
      });
    }
    final payloadItems = draft.items
        .map(
          (item) => <String, Object?>{
            ...item,
            'expected_available_quantity':
                expectedByProduct[item['product_id']! as String],
          },
        )
        .toList();
    final payload = <String, Object?>{
      ...draft.payload,
      'items': payloadItems,
    };

    await widget.store.enqueueOperation(
      operationId: draft.operationId,
      storeId: widget.storeId,
      userId: widget.userId,
      operationType: SyncOperationType.saleInvoice,
      entityId: draft.entityId,
      payload: payload,
    );
    final pending = await widget.store.pendingOperations(widget.storeId);
    if (!mounted) return;
    setState(() {
      _data = Future.value(data.withPendingOperations(pending));
    });
    _showMessage('حُفظت الفاتورة محلياً وستُرسل عند المزامنة.');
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

  String? _stockValidationError(
    _SaleDraft draft,
    _LocalBusinessData data,
    String locationId,
  ) {
    final demands = <String, FixedDecimal>{};
    for (final item in draft.items) {
      final productId = item['product_id']! as String;
      final quantity = _decimal4(item['quantity']!);
      final unitId = item['unit_id']! as String;
      final factor = _unitFactor(data.products, data.units, productId, unitId);
      final baseQuantity = quantity.multiplyTo(
        factor,
        outputScale: 4,
        outputPrecision: 18,
      );
      demands[productId] =
          (demands[productId] ?? _decimal4('0')) + baseQuantity;
    }

    for (final entry in demands.entries) {
      var available = _decimal4('0');
      for (final row in data.stock.where(
        (record) =>
            record['product_id'] == entry.key &&
            record['location_id']?.toString() == locationId,
      )) {
        available +=
            _decimal4(row['quantity'] ?? '0') -
            _decimal4(row['reserved_quantity'] ?? '0');
      }

      for (final operation in data.pending.where(
        (item) => item.operationType == SyncOperationType.saleInvoice,
      )) {
        final pendingItems = operation.payload['items'];
        if (pendingItems is! List) continue;
        for (final pendingValue in pendingItems) {
          if (pendingValue is! Map<String, dynamic> ||
              pendingValue['product_id'] != entry.key) {
            continue;
          }
          final unitId = pendingValue['unit_id'];
          final quantity = pendingValue['quantity'];
          if (unitId is! String || quantity == null) continue;
          available -= _decimal4(quantity).multiplyTo(
            _unitFactor(data.products, data.units, entry.key, unitId),
            outputScale: 4,
            outputPrecision: 18,
          );
        }
      }
      if (entry.value.compareTo(available) > 0) {
        return 'المخزون المحلي المتاح غير كافٍ لهذا الصنف. حدّث المزامنة قبل تسجيل البيع.';
      }
    }
    return null;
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
          return const Center(child: Text('تعذر قراءة الكتالوج المحلي.'));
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
              label: const Text('إنشاء فاتورة بيع دون اتصال'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
              label: const Text('تحديث البيانات المحلية'),
            ),
            const SizedBox(height: 12),
            Text(
              'المنتجات المحلية: ${data.products.where((row) => row['is_active'] != false).length}',
            ),
            Text(
              'فواتير بانتظار المزامنة: ${data.pending.where((op) => op.operationType == SyncOperationType.saleInvoice).length}',
            ),
            if (data.products.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'لا يوجد كتالوج محلي. اتصل بالإنترنت ونفّذ المزامنة أولاً.',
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
      setState(() => _error = 'اختر صنفاً ووحدة بيع.');
      return;
    }
    _addUnitLine(unit);
  }

  void _addBarcodeLine() {
    final barcode = _productSearchController.text.trim();
    if (barcode.isEmpty) {
      setState(() => _error = 'امسح باركود المنتج أو أدخله أولاً.');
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
            ? 'الباركود غير موجود في بيانات المتجر المحلية.'
            : 'الباركود مكرر في البيانات المحلية؛ حدّث قائمة المنتجات.',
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
      setState(() => _error = 'الوحدة أو السعر الأساسي غير متاح محلياً.');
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
        setState(() => _error = 'يجب أن تكون الكمية أكبر من صفر.');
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
        _paidController.text = _total.toString();
        _error = null;
      });
    } on FormatException {
      setState(() => _error = 'أدخل كمية عشرية صحيحة حتى أربع منازل.');
    } on RangeError {
      setState(() => _error = 'قيمة الكمية خارج النطاق المسموح.');
    }
  }

  void _removeLine(int index) {
    setState(() {
      _cart.removeAt(index);
      _paidController.text = _total.toString();
    });
  }

  void _submit() {
    if (_cart.isEmpty) {
      setState(() => _error = 'أضف صنفاً واحداً على الأقل.');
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
          () => _error = 'المبلغ المدفوع يجب أن يكون بين صفر والإجمالي.',
        );
        return;
      }
      if (paid < total && _selectedCustomerId == null) {
        setState(() => _error = 'اختر عميلاً للبيع الآجل.');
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
      setState(() => _error = 'أدخل مبلغاً عشرياً صحيحاً حتى أربع منازل.');
    } on RangeError {
      setState(() => _error = 'قيمة المبلغ خارج النطاق المسموح.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final units = _catalogUnits;
    final visibleUnits = _visibleUnits;
    if (_selectedUnitKey == null && units.isNotEmpty && _productQuery.isEmpty) {
      _selectedUnitKey = units.first.key;
      _paidController.text = _total.toString();
    }
    final selectedUnit = _selectedUnit;
    return AlertDialog(
      title: const Text('فاتورة بيع جديدة'),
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
                decoration: const InputDecoration(
                  labelText: 'ابحث عن المنتج أو امسح الباركود',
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
                  label: const Text('إضافة بالباركود'),
                ),
              ),
              DropdownButtonFormField<String>(
                initialValue: _visibleSelectedUnitKey,
                decoration: const InputDecoration(labelText: 'الصنف والوحدة'),
                items: visibleUnits
                    .map(
                      (unit) => DropdownMenuItem(
                        value: unit.key,
                        child: Text(
                          '${unit.productName} · ${unit.unitId} · ${unit.price}',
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
                'سعر البيع المعتمد: ${selectedUnit?.price ?? '—'} دج',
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
                      decoration: const InputDecoration(labelText: 'الكمية'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: 'إضافة الصنف',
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
                    '${entry.$2.quantity} × ${entry.$2.unitPrice} '
                    '(${entry.$2.unitId})',
                  ),
                  trailing: IconButton(
                    onPressed: () => _removeLine(entry.$1),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text('الإجمالي: ${_total.toString()} دج'),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _selectedCustomerId ?? '',
                decoration: const InputDecoration(
                  labelText: 'العميل (مطلوب للبيع الآجل)',
                ),
                items: [
                  const DropdownMenuItem(value: '', child: Text('بيع نقدي')),
                  ...widget.customers
                      .where((customer) => customer['is_active'] != false)
                      .map(
                        (customer) => DropdownMenuItem(
                          value: customer['id']! as String,
                          child: Text(customer['name']! as String),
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
                decoration: const InputDecoration(
                  labelText: 'المبلغ المقبوض',
                  suffixText: 'دج',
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
          child: const Text('إلغاء'),
        ),
        FilledButton(onPressed: _submit, child: const Text('حفظ محلياً')),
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
      const SnackBar(
        content: Text('حُفظ المرتجع محلياً وسيُرسل عند المزامنة.'),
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
          return const Center(child: Text('تعذر قراءة سجل الفواتير المحلي.'));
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
              label: const Text('تسجيل مرتجع مبيعات'),
            ),
            const SizedBox(height: 12),
            Text(
              'فواتير البيع المتاحة محلياً: ${data.invoices.where((row) => row['type'] == 'SALE' && row['status'] != 'CANCELLED').length}',
            ),
            if (data.invoices.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('لا توجد فواتير محلية. نفّذ المزامنة أولاً.'),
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
      setState(() => _error = 'اختر الفاتورة والصنف وأدخل سبب المرتجع.');
      return;
    }
    try {
      final quantity = Fixed4.parse(_quantityController.text);
      final line = _eligibleLines.firstWhere((item) => item['id'] == lineId);
      final remaining = Fixed4.parse(_remaining(line));
      if (quantity <= Fixed4.zero || quantity > remaining) {
        setState(() => _error = 'الكمية تتجاوز المتبقي غير المرتجع.');
        return;
      }
      final product = widget.products.firstWhere(
        (item) => item['id'] == line['product_id'],
        orElse: () => const <String, dynamic>{},
      );
      final productId = line['product_id'];
      if (productId is! String || product.isEmpty) {
        setState(() => _error = 'بيانات المنتج غير متاحة محلياً.');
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
      setState(() => _error = 'أدخل كمية عشرية صحيحة حتى أربع منازل.');
    } on RangeError {
      setState(() => _error = 'قيمة الكمية خارج النطاق المسموح.');
    } on StateError {
      setState(() => _error = 'تعذر مطابقة سطر الفاتورة.');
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
      title: const Text('مرتجع مبيعات'),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _invoiceId,
                decoration: const InputDecoration(
                  labelText: 'الفاتورة الأصلية',
                ),
                items: invoices
                    .map(
                      (invoice) => DropdownMenuItem(
                        value: invoice['id']! as String,
                        child: Text(invoice['invoice_number']! as String),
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
                const InputDecorator(
                  decoration: InputDecoration(labelText: 'تسوية المرتجع'),
                  child: Text(
                    'التزام على المتجر — يسوّيه المالك نقداً مرة واحدة',
                  ),
                )
              else
                DropdownButtonFormField<String>(
                  initialValue: _refundMethod,
                  decoration: const InputDecoration(labelText: 'تسوية المرتجع'),
                  items: const [
                    DropdownMenuItem(
                      value: 'CREDIT',
                      child: Text('رصيد دائن للعميل'),
                    ),
                    DropdownMenuItem(
                      value: 'CASH',
                      child: Text('خصم الدين ثم صرف المتبقي نقداً'),
                    ),
                  ],
                  onChanged: (value) =>
                      setState(() => _refundMethod = value ?? 'CREDIT'),
                ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _invoiceItemId,
                decoration: const InputDecoration(labelText: 'سطر الفاتورة'),
                items: lines.map((line) {
                  final product = widget.products.firstWhere(
                    (item) => item['id'] == line['product_id'],
                    orElse: () => const <String, dynamic>{},
                  );
                  return DropdownMenuItem(
                    value: line['id']! as String,
                    child: Text(
                      '${product['name'] ?? 'منتج'} · متبقٍ ${_remaining(line)}',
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
                decoration: const InputDecoration(labelText: 'كمية المرتجع'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _condition,
                decoration: const InputDecoration(labelText: 'حالة البضاعة'),
                items: const [
                  DropdownMenuItem(value: 'GOOD', child: Text('صالحة للبيع')),
                  DropdownMenuItem(value: 'DEFECTIVE', child: Text('معيبة')),
                  DropdownMenuItem(
                    value: 'UNSALEABLE',
                    child: Text('غير قابلة للبيع'),
                  ),
                ],
                onChanged: (value) =>
                    setState(() => _condition = value ?? 'GOOD'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _reasonController,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'سبب المرتجع'),
              ),
              const SizedBox(height: 8),
              Text(
                _effectiveRefundMethod == 'CASH'
                    ? 'يُخصم المرتجع من الدين القائم أولاً، ويُصرف المتبقي نقداً.'
                    : _effectiveRefundMethod == 'OWNER_SETTLEMENT'
                    ? 'يُسجل المبلغ التزاماً على المتجر، ولا يُصرف إلا مرة واحدة من المالك.'
                    : 'يُخصم المرتجع من الدين أولاً، ويُسجل المتبقي رصيداً دائناً للعميل.',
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
          child: const Text('إلغاء'),
        ),
        FilledButton(onPressed: _submit, child: const Text('حفظ محلياً')),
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

FixedDecimal _unitFactor(
  List<Map<String, dynamic>> products,
  List<Map<String, dynamic>> units,
  String productId,
  String unitId,
) {
  final unit = units.firstWhere(
    (row) => row['product_id'] == productId && row['unit_id'] == unitId,
    orElse: () => <String, dynamic>{},
  );
  if (unit.isNotEmpty) {
    return FixedDecimal.parse(
      (unit['conversion_factor'] ?? '1').toString(),
      scale: 6,
      precision: 18,
    );
  }
  final product = products.firstWhere(
    (row) => row['id'] == productId,
    orElse: () => <String, dynamic>{},
  );
  if (product['primary_unit_id'] == unitId) {
    return FixedDecimal.parse('1', scale: 6, precision: 18);
  }
  throw const FormatException('Unit conversion is missing from local catalog');
}

FixedDecimal _decimal4(Object? value) =>
    FixedDecimal.parse(value.toString(), scale: 4, precision: 18);

Fixed4 _fixed4(Object? value) => Fixed4.parse(value.toString());
