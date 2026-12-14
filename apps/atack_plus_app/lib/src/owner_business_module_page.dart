import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/fixed_decimal.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:atack_plus/src/owner_operation_queue.dart';
import 'package:atack_plus/src/sync_operation_type.dart';
import 'package:material_ui/material_ui.dart';

enum OwnerBusinessModule {
  products,
  inventory,
  customers,
  purchases,
  finance,
  reports,
}

const _productUnitLabels = <String, String>{
  'pcs': 'قطعة',
  'g': 'جرام',
  'kg': 'كيلو',
  'liter': 'لتر',
  'box': 'صندوق',
  'carton': 'كرتونة',
};

String _productUnitLabel(String unitId) =>
    '${_productUnitLabels[unitId] ?? unitId} ($unitId)';

class OwnerBusinessModulePage extends StatefulWidget {
  const OwnerBusinessModulePage({
    required this.module,
    required this.storeId,
    required this.ownerUserId,
    required this.database,
    this.initialSnapshot,
    super.key,
  });

  final OwnerBusinessModule module;
  final String storeId;
  final String ownerUserId;
  final AtackDatabase database;
  final OwnerModuleSnapshot? initialSnapshot;

  @override
  State<OwnerBusinessModulePage> createState() =>
      _OwnerBusinessModulePageState();
}

class _OwnerBusinessModulePageState extends State<OwnerBusinessModulePage> {
  late Future<OwnerModuleSnapshot> _snapshot;
  String _accountSearchQuery = '';

  Future<void> _updateProductBasePrice(Map<String, dynamic> product) async {
    var price = _amount(product['default_sale_price']);
    var saving = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('تعديل السعر الأساسي'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    key: const Key('product-base-price-field'),
                    initialValue: price,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (value) => price = value,
                    decoration: const InputDecoration(labelText: 'السعر'),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'التغيير يُرسل كعملية مستقلة مع فحص السعر السابق؛ '
                    'أسعار الوحدات المخصصة لا تتغير. يعتمد السعر بعد قبول الخادم.',
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() => saving = true);
                      try {
                        await _operationQueue().updateProductBasePrice(
                          existing: product.cast<String, Object?>(),
                          newPrice: price,
                        );
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext);
                        }
                        _reload();
                        _showMessage(
                          'حُفظ تغيير السعر محلياً؛ يطبّق بعد تحقق الخادم.',
                        );
                      } on FormatException catch (error) {
                        _showMessage(error.message);
                        setDialogState(() => saving = false);
                      } on ArgumentError catch (error) {
                        _showMessage(
                          error.message?.toString() ?? 'قيمة غير صالحة.',
                        );
                        setDialogState(() => saving = false);
                      }
                    },
              child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ محلي'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    final initialSnapshot = widget.initialSnapshot;
    _snapshot = initialSnapshot == null
        ? _loadSnapshot()
        : Future.value(initialSnapshot);
  }

  List<String> get _tableNames => switch (widget.module) {
    OwnerBusinessModule.products => const [
      'products',
      'product_units',
      'categories',
      'brands',
      'stock',
    ],
    OwnerBusinessModule.inventory => const [
      'products',
      'locations',
      'stock',
      'stock_movements',
      'stock_adjustments',
      'stock_alerts',
      'inventory_batches',
      'stock_transfers',
      'stock_transfer_items',
      'stock_count_sessions',
      'stock_count_items',
    ],
    OwnerBusinessModule.customers => const [
      'customers',
      'invoices',
      'customer_ledgers',
      'customer_payments',
      'payment_allocations',
      'sales_returns',
    ],
    OwnerBusinessModule.purchases => const [
      'products',
      'locations',
      'suppliers',
      'purchases',
      'purchase_items',
      'purchase_returns',
      'purchase_return_items',
      'supplier_ledger',
      'supplier_payments',
      'purchase_receipts',
      'purchase_receipt_items',
      'purchase_closures',
      'purchase_closure_items',
      'purchase_amendments',
    ],
    OwnerBusinessModule.finance => const [
      'expenses',
      'revenues',
      'journal_entries',
      'general_ledger',
      'chart_of_accounts',
    ],
    OwnerBusinessModule.reports => const [
      'invoices',
      'sales_returns',
      'purchases',
      'expenses',
      'revenues',
      'journal_entries',
    ],
  };

  Future<OwnerModuleSnapshot> _loadSnapshot() async {
    final snapshot = await OfflineStore(widget.database)
        .ownerModuleSnapshot(storeId: widget.storeId, tableNames: _tableNames);
    return snapshot;
  }

  String get _title => switch (widget.module) {
    OwnerBusinessModule.products => 'المنتجات',
    OwnerBusinessModule.inventory => 'المخزون والمستودعات',
    OwnerBusinessModule.customers => 'العملاء والديون',
    OwnerBusinessModule.purchases => 'المشتريات والموردون',
    OwnerBusinessModule.finance => 'المصروفات والإيرادات',
    OwnerBusinessModule.reports => 'التقارير المحاسبية',
  };

  @override
  Widget build(BuildContext context) {
    final page = Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(_title)),
        body: FutureBuilder<OwnerModuleSnapshot>(
          future: _snapshot,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('تعذر قراءة البيانات المحلية.'),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: () => setState(() {
                        _snapshot = _loadSnapshot();
                      }),
                      child: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final loaded = snapshot.data!;
            final records = loaded.records;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'هذه البيانات من نسخة SQLite المحلية وآخر مزامنة ناجحة.',
                ),
                if (widget.module == OwnerBusinessModule.finance ||
                    widget.module == OwnerBusinessModule.inventory)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'اكتشاف التعارض يعني أن RPC رفض العملية أو أبلغ عن تعارض؛ '
                      'لا يعني قبولها أو حلها. قبول عملية Outbox لا يساوي ACK '
                      'لأحداث Pull. لا يوجد قبول تلقائي لتعارضات المال أو المخزون؛ '
                      'تعالج بعملية تصحيح نطاقية جديدة.',
                    ),
                  ),
                const SizedBox(height: 12),
                ..._buildContent(records),
                const SizedBox(height: 16),
                ..._buildActions(records),
                const SizedBox(height: 16),
                ..._buildOutbox(loaded.operations),
              ],
            );
          },
        ),
      ),
    );
    return page;
  }

  List<Widget> _buildOutbox(List<PendingOperation> operations) {
    final supportedTypes = switch (widget.module) {
      OwnerBusinessModule.products => {
        SyncOperationType.productCreate,
        SyncOperationType.productUpdate,
        SyncOperationType.productPriceUpdate,
        SyncOperationType.productUnitUpsert,
      },
      OwnerBusinessModule.purchases => {
        SyncOperationType.supplierCreate,
        SyncOperationType.supplierUpdate,
        SyncOperationType.purchaseCreate,
        SyncOperationType.purchaseReceipt,
        SyncOperationType.purchaseReturn,
        SyncOperationType.purchaseAmendment,
        SyncOperationType.purchaseCloseRemaining,
        SyncOperationType.supplierPayment,
      },
      OwnerBusinessModule.customers => {
        SyncOperationType.customerCreate,
        SyncOperationType.customerUpdate,
        SyncOperationType.customerPayment,
        SyncOperationType.customerReturnSettlement,
      },
      OwnerBusinessModule.finance => {
        SyncOperationType.expenseCreate,
        SyncOperationType.revenueCreate,
      },
      OwnerBusinessModule.inventory => {
        SyncOperationType.stockAdjustment,
        SyncOperationType.stockTransferCreate,
        SyncOperationType.stockTransferSend,
        SyncOperationType.stockTransferReceive,
        SyncOperationType.stockTransferCancel,
        SyncOperationType.inventoryCountCreate,
        SyncOperationType.inventoryCountRecord,
        SyncOperationType.inventoryCountSubmit,
        SyncOperationType.inventoryCountApprove,
        SyncOperationType.inventoryCountCancel,
      },
      OwnerBusinessModule.reports => <SyncOperationType>{},
    };
    if (supportedTypes.isEmpty) return const [];
    final visibleOperations = operations
        .where((operation) => supportedTypes.contains(operation.operationType))
        .toList();
    if (visibleOperations.isEmpty) return const [];
    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('عمليات بانتظار المزامنة أو تحتاج إلى مراجعة'),
          ...visibleOperations.map(
            (operation) => Card(
              child: ListTile(
                leading: Icon(switch (operation.status) {
                  'CONFLICT' || 'FAILED' => Icons.warning_amber_outlined,
                  _ => Icons.cloud_upload_outlined,
                }),
                title: Text(operation.operationType.storageValue),
                subtitle: Text(switch (operation.status) {
                  'CONFLICT' =>
                    'تعارض مُكتشف (${operation.lastErrorCode ?? 'غير محدد'})؛ '
                        'لم يُقبل ولم يُحل',
                  'FAILED' =>
                    'رفض نهائي (${operation.lastErrorCode ?? 'غير محدد'})؛ '
                        'صحح البيانات وأنشئ عملية جديدة',
                  _ =>
                    'محفوظ محلياً؛ بانتظار قرار الخادم · '
                        'محاولات ${operation.attemptCount}',
                }),
              ),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildContent(Map<String, List<Map<String, dynamic>>> records) {
    return switch (widget.module) {
      OwnerBusinessModule.products => _buildProducts(records),
      OwnerBusinessModule.inventory => _buildInventory(records),
      OwnerBusinessModule.customers => _buildCustomers(records),
      OwnerBusinessModule.purchases => _buildPurchases(records),
      OwnerBusinessModule.finance => _buildFinance(records),
      OwnerBusinessModule.reports => _buildReports(records),
    };
  }

  List<Widget> _buildActions(Map<String, List<Map<String, dynamic>>> records) {
    return switch (widget.module) {
      OwnerBusinessModule.purchases => [
        FilledButton.icon(
          onPressed: _createSupplier,
          icon: const Icon(Icons.person_add_alt_1_outlined),
          label: const Text('إضافة مورد دون اتصال'),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _createPurchase(records),
          icon: const Icon(Icons.add_shopping_cart),
          label: const Text('تسجيل شراء دون اتصال'),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _receivePurchase(records),
          icon: const Icon(Icons.inventory_2_outlined),
          label: const Text('استلام شراء جزئي'),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _recordSupplierPayment(records),
          icon: const Icon(Icons.payments_outlined),
          label: const Text('تسجيل دفعة لمورد'),
        ),
      ],
      OwnerBusinessModule.customers => [
        FilledButton.icon(
          onPressed: _createCustomer,
          icon: const Icon(Icons.person_add_alt_1_outlined),
          label: const Text('إضافة عميل دون اتصال'),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _recordCustomerPayment(records),
          icon: const Icon(Icons.payments_outlined),
          label: const Text('تسجيل دفعة عميل دون اتصال'),
        ),
      ],
      OwnerBusinessModule.finance => [
        FilledButton.icon(
          onPressed: () => _recordExpense(records),
          icon: const Icon(Icons.money_off_csred_outlined),
          label: const Text('تسجيل مصروف دون اتصال'),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _recordRevenue(records),
          icon: const Icon(Icons.add_circle_outline),
          label: const Text('تسجيل إيراد آخر دون اتصال'),
        ),
      ],
      OwnerBusinessModule.inventory => [
        FilledButton.icon(
          onPressed: () => _adjustStock(records),
          icon: const Icon(Icons.tune),
          label: const Text('تسوية مخزون دون اتصال'),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _createStockTransfer(records),
          icon: const Icon(Icons.swap_horiz),
          label: const Text('إنشاء تحويل مخزون'),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _createInventoryCount(records),
          icon: const Icon(Icons.fact_check_outlined),
          label: const Text('بدء جرد'),
        ),
      ],
      OwnerBusinessModule.products => [
        FilledButton.icon(
          onPressed: _createProduct,
          icon: const Icon(Icons.add_box_outlined),
          label: const Text('إضافة منتج دون اتصال'),
        ),
        const SizedBox(height: 8),
        const Text(
          'يُحفظ سعر البيع الأساسي كعملية مستقلة بعد إنشاء المنتج؛ '
          'ولا تتغير أسعار وحدات البيع المخصصة.',
        ),
      ],
      OwnerBusinessModule.reports => const [
        Text('لا تتوفر لهذه الوحدة حالياً عملية كتابة معتمدة في عقد الخادم.'),
      ],
    };
  }

  OwnerOperationQueue _operationQueue() => OwnerOperationQueue(
    store: OfflineStore(widget.database),
    storeId: widget.storeId,
    userId: widget.ownerUserId,
  );

  String _partyFieldLabel(String field) => switch (field) {
    'code' => 'الرمز',
    'name' => 'الاسم',
    'phone' => 'الهاتف',
    'address' => 'العنوان',
    'city' => 'المدينة',
    'tax_number' => 'الرقم الجبائي',
    'contact_person' => 'الشخص المسؤول',
    'payment_terms' => 'شروط الدفع',
    _ => field,
  };

  // Send only the fields the owner actually changed. An untouched field is
  // omitted, so a partial update can never send null over stored data.
  Map<String, Object?> _partyChanges(
    Map<String, String> values,
    Map<String, dynamic>? existing,
  ) {
    final changes = <String, Object?>{};
    for (final entry in values.entries) {
      final trimmed = entry.value.trim();
      final current = existing?[entry.key]?.toString().trim() ?? '';
      if (trimmed == current) continue;
      changes[entry.key] = entry.key == 'code' || entry.key == 'name'
          ? trimmed
          : (trimmed.isEmpty ? null : trimmed);
    }
    return changes;
  }

  Map<String, Object?> _requiredPartyChanges(
    Map<String, String> values,
    Map<String, dynamic>? existing,
  ) {
    final changes = _partyChanges(values, existing);
    if (changes.isEmpty) {
      throw const FormatException('لا توجد تغييرات لحفظها.');
    }
    return changes;
  }

  Future<void> _showPartyEditor({
    required String title,
    required List<String> fields,
    Map<String, dynamic>? existing,
    required Future<String> Function(Map<String, String>) save,
  }) async {
    // Form fields own their editing state for the lifetime of the dialog route.
    // This avoids disposing controllers while the reverse transition is still
    // rebuilding the outgoing dialog.
    final values = <String, String>{
      for (final field in fields) field: existing?[field]?.toString() ?? '',
    };
    var saving = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final field in fields)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: TextFormField(
                        initialValue: values[field],
                        keyboardType: field == 'phone'
                            ? TextInputType.phone
                            : TextInputType.text,
                        onChanged: (value) => values[field] = value,
                        decoration: InputDecoration(
                          labelText: _partyFieldLabel(field),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() => saving = true);
                      try {
                        await save(values);
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext);
                        }
                        _reload();
                        _showMessage(
                          'حُفظت البيانات محلياً؛ تعتمد بعد قبول الخادم.',
                        );
                      } on ArgumentError catch (error) {
                        _showMessage(
                          error.message?.toString() ?? 'بيانات غير صالحة.',
                        );
                        setDialogState(() => saving = false);
                      } on FormatException catch (error) {
                        _showMessage(error.message);
                        setDialogState(() => saving = false);
                      }
                    },
              child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ محلي'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createCustomer() => _showPartyEditor(
    title: 'عميل جديد',
    fields: const ['code', 'name', 'phone', 'address', 'city', 'tax_number'],
    save: (values) => _operationQueue().createCustomer(
      code: values['code']!,
      name: values['name']!,
      phone: values['phone'],
      address: values['address'],
      city: values['city'],
      taxNumber: values['tax_number'],
    ),
  );

  Future<void> _editCustomer(Map<String, dynamic> customer) => _showPartyEditor(
    title: 'تعديل بيانات العميل',
    existing: customer,
    fields: const ['code', 'name', 'phone', 'address', 'city', 'tax_number'],
    save: (values) => _operationQueue().updateCustomer(
      existing: customer.cast<String, Object?>(),
      changes: _requiredPartyChanges(values, customer),
    ),
  );

  Future<void> _createSupplier() => _showPartyEditor(
    title: 'مورد جديد',
    fields: const [
      'code',
      'name',
      'phone',
      'address',
      'city',
      'tax_number',
      'contact_person',
      'payment_terms',
    ],
    save: (values) => _operationQueue().createSupplier(
      code: values['code']!,
      name: values['name']!,
      phone: values['phone'],
      address: values['address'],
      city: values['city'],
      taxNumber: values['tax_number'],
      contactPerson: values['contact_person'],
      paymentTerms: values['payment_terms'],
    ),
  );

  Future<void> _editSupplier(Map<String, dynamic> supplier) => _showPartyEditor(
    title: 'تعديل بيانات المورد',
    existing: supplier,
    fields: const [
      'code',
      'name',
      'phone',
      'address',
      'city',
      'tax_number',
      'contact_person',
      'payment_terms',
    ],
    save: (values) => _operationQueue().updateSupplier(
      existing: supplier.cast<String, Object?>(),
      changes: _requiredPartyChanges(values, supplier),
    ),
  );

  Future<void> _createProduct() async {
    var name = '';
    var barcode = '';
    var description = '';
    var salePrice = '';
    var primaryUnitId = 'pcs';
    var saving = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('منتج جديد'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    key: const Key('product-name-field'),
                    initialValue: name,
                    onChanged: (value) => name = value,
                    decoration: const InputDecoration(labelText: 'الاسم'),
                  ),
                  TextFormField(
                    key: const Key('product-barcode-field'),
                    initialValue: barcode,
                    onChanged: (value) => barcode = value,
                    decoration: const InputDecoration(labelText: 'الباركود'),
                  ),
                  TextFormField(
                    key: const Key('product-description-field'),
                    initialValue: description,
                    onChanged: (value) => description = value,
                    decoration: const InputDecoration(labelText: 'الوصف'),
                  ),
                  TextFormField(
                    key: const Key('product-sale-price-field'),
                    initialValue: salePrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (value) => salePrice = value,
                    decoration: const InputDecoration(
                      labelText: 'سعر البيع الأساسي',
                      helperText:
                          'أدخل السعر الذي سيُستخدم افتراضياً عند البيع',
                    ),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: primaryUnitId,
                    decoration: const InputDecoration(
                      labelText: 'الوحدة الأساسية',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'pcs', child: Text('قطعة (pcs)')),
                      DropdownMenuItem(value: 'g', child: Text('جرام (g)')),
                      DropdownMenuItem(value: 'kg', child: Text('كيلو (kg)')),
                      DropdownMenuItem(
                        value: 'liter',
                        child: Text('لتر (liter)'),
                      ),
                      DropdownMenuItem(
                        value: 'box',
                        child: Text('صندوق (box)'),
                      ),
                      DropdownMenuItem(
                        value: 'carton',
                        child: Text('كرتونة (carton)'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => primaryUnitId = value);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() => saving = true);
                      try {
                        await _operationQueue().createProduct(
                          name: name,
                          primaryUnitId: primaryUnitId,
                          barcode: barcode,
                          description: description,
                          defaultSalePrice: salePrice,
                        );
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext);
                        }
                        _reload();
                        _showMessage(
                          'حُفظ المنتج وسعره محلياً؛ بانتظار قبول المزامنة.',
                        );
                      } on FormatException catch (error) {
                        _showMessage(error.message);
                        setDialogState(() => saving = false);
                      } on ArgumentError catch (error) {
                        _showMessage(
                          error.message?.toString() ?? 'قيمة غير صالحة.',
                        );
                        if (dialogContext.mounted) {
                          setDialogState(() => saving = false);
                        }
                      } catch (error) {
                        _showMessage('تعذر حفظ المنتج محلياً: $error');
                        if (dialogContext.mounted) {
                          setDialogState(() => saving = false);
                        }
                      }
                    },
              child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ محلي'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _manageProductUnits(
    Map<String, dynamic> product,
    List<Map<String, dynamic>> configuredUnits,
  ) async {
    final productId = product['id'];
    if (productId is! String) return;
    final primaryUnitId = product['primary_unit_id']?.toString();
    final availableUnits = _productUnitLabels.keys
        .where(
          (unitId) =>
              unitId != primaryUnitId &&
              !configuredUnits.any((unit) => unit['unit_id'] == unitId),
        )
        .toList();
    await showDialog<void>(
      context: context,
      builder: (managerContext) => AlertDialog(
        title: Text('وحدات ${_text(product, 'name')}'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (configuredUnits.isEmpty)
                  const Text('لا توجد وحدات إضافية لهذا المنتج.'),
                ...configuredUnits.map(
                  (unit) => ListTile(
                    title: Text(
                      _productUnitLabel(unit['unit_id']?.toString() ?? ''),
                    ),
                    subtitle: Text(
                      'التحويل: ${_unitFactorAmount(unit['conversion_factor'])} · '
                      'سعر البيع: ${_amount(unit['sale_price'] ?? product['default_sale_price'])} · '
                      'سعر الشراء: ${unit['purchase_price'] == null ? '—' : _amount(unit['purchase_price'])}',
                    ),
                    trailing: IconButton(
                      tooltip: 'تعديل الوحدة',
                      onPressed: () =>
                          _editProductUnit(product, unit, managerContext),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  ),
                ),
                if (availableUnits.isNotEmpty)
                  FilledButton.icon(
                    onPressed: () => _editProductUnit(
                      product,
                      null,
                      managerContext,
                      availableUnitIds: availableUnits,
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة وحدة'),
                  ),
                const Text(
                  'تغييرات الوحدات والأسعار تبقى معلّقة محلياً حتى يقبلها '
                  'الخادم؛ لا تطبق تلقائياً على عمليات البيع أو المخزون.',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(managerContext),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  Future<void> _editProductUnit(
    Map<String, dynamic> product,
    Map<String, dynamic>? existing,
    BuildContext managerContext, {
    List<String> availableUnitIds = const [],
  }) async {
    final factor = TextEditingController(
      text: existing?['conversion_factor']?.toString() ?? '1',
    );
    final salePrice = TextEditingController(
      text: existing?['sale_price']?.toString() ?? '',
    );
    final purchasePrice = TextEditingController(
      text: existing?['purchase_price']?.toString() ?? '',
    );
    var selectedUnitId =
        existing?['unit_id']?.toString() ??
        (availableUnitIds.isEmpty ? null : availableUnitIds.first);
    var saving = false;
    try {
      await showDialog<void>(
        context: managerContext,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إضافة وحدة' : 'تعديل الوحدة'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (existing == null)
                    DropdownButtonFormField<String>(
                      initialValue: selectedUnitId,
                      decoration: const InputDecoration(labelText: 'الوحدة'),
                      items: availableUnitIds
                          .map(
                            (unitId) => DropdownMenuItem(
                              value: unitId,
                              child: Text(_productUnitLabel(unitId)),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => selectedUnitId = value);
                        }
                      },
                    ),
                  TextField(
                    controller: factor,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'كم وحدة أساسية في هذه الوحدة؟',
                    ),
                  ),
                  TextField(
                    controller: salePrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText:
                          'سعر البيع (اتركه فارغاً للحساب من السعر الأساسي)',
                    ),
                  ),
                  TextField(
                    controller: purchasePrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'سعر الشراء الاختياري',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final unitId = selectedUnitId;
                        if (unitId == null) {
                          _showMessage('اختر وحدة صالحة.');
                          return;
                        }
                        setDialogState(() => saving = true);
                        try {
                          await _operationQueue().upsertProductUnit(
                            product: product.cast<String, Object?>(),
                            existing: existing?.cast<String, Object?>(),
                            unitId: unitId,
                            conversionFactor: factor.text,
                            salePrice: salePrice.text,
                            purchasePrice: purchasePrice.text,
                          );
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          if (managerContext.mounted) {
                            Navigator.pop(managerContext);
                          }
                          _reload();
                          _showMessage(
                            'حُفظ تغيير الوحدة محلياً وبانتظار تأكيد الخادم.',
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? 'قيمة غير صالحة.',
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ محلي'),
              ),
            ],
          ),
        ),
      );
    } finally {
      factor.dispose();
      salePrice.dispose();
      purchasePrice.dispose();
    }
  }

  Future<void> _editProduct(Map<String, dynamic> product) async {
    final name = TextEditingController(text: product['name']?.toString());
    final barcode = TextEditingController(text: product['barcode']?.toString());
    final description = TextEditingController(
      text: product['description']?.toString(),
    );
    var saving = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('تعديل بيانات المنتج'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'الاسم'),
                ),
                TextField(
                  controller: barcode,
                  decoration: const InputDecoration(labelText: 'الباركود'),
                ),
                TextField(
                  controller: description,
                  decoration: const InputDecoration(labelText: 'الوصف'),
                ),
                const Text(
                  'السعر والوحدة الأساسية خارج التعديل المتاح حالياً.',
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        setDialogState(() => saving = true);
                        try {
                          await _operationQueue().updateProduct(
                            existing: product.cast<String, Object?>(),
                            changes: <String, Object?>{
                              'name': name.text.trim(),
                              'barcode': barcode.text.trim().isEmpty
                                  ? null
                                  : barcode.text.trim(),
                              'description': description.text.trim().isEmpty
                                  ? null
                                  : description.text.trim(),
                            },
                          );
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          _reload();
                          _showMessage(
                            'أُدرج تعديل البيانات الوصفية بانتظار المزامنة.',
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? 'قيمة غير صالحة.',
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ محلي'),
              ),
            ],
          ),
        ),
      );
    } finally {
      name.dispose();
      barcode.dispose();
      description.dispose();
    }
  }

  Future<void> _createPurchase(
    Map<String, List<Map<String, dynamic>>> records,
  ) async {
    final suppliers = records['suppliers']!
        .where((row) => row['is_active'] != false)
        .toList();
    final products = records['products']!
        .where((row) => row['is_active'] != false && row['deleted_at'] == null)
        .toList();
    final locations = records['locations']!
        .where((row) => row['is_active'] != false)
        .toList();
    if (suppliers.isEmpty || products.isEmpty || locations.isEmpty) {
      _showMessage('زامن مورداً ومنتجاً ومستودعاً نشطاً أولاً.');
      return;
    }

    final quantity = TextEditingController();
    final unitPrice = TextEditingController();
    String? supplierId = suppliers.first['id']?.toString();
    String? productId = products.first['id']?.toString();
    String? locationId = locations.first['id']?.toString();
    var saving = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('شراء جديد'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: supplierId,
                    decoration: const InputDecoration(labelText: 'المورد'),
                    items: suppliers
                        .map(
                          (row) => DropdownMenuItem(
                            value: row['id']?.toString(),
                            child: Text(_text(row, 'name')),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        setDialogState(() => supplierId = value),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: productId,
                    decoration: const InputDecoration(labelText: 'المنتج'),
                    items: products
                        .map(
                          (row) => DropdownMenuItem(
                            value: row['id']?.toString(),
                            child: Text(_text(row, 'name')),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        setDialogState(() => productId = value),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: locationId,
                    decoration: const InputDecoration(labelText: 'المستودع'),
                    items: locations
                        .map(
                          (row) => DropdownMenuItem(
                            value: row['id']?.toString(),
                            child: Text(_text(row, 'name')),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        setDialogState(() => locationId = value),
                  ),
                  TextField(
                    controller: quantity,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'الكمية'),
                  ),
                  TextField(
                    controller: unitPrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'سعر الوحدة'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final product = _findById(products, productId);
                        final unitId = product?['primary_unit_id']?.toString();
                        if (supplierId == null ||
                            productId == null ||
                            unitId == null ||
                            locationId == null) {
                          _showMessage('بيانات المورد أو المنتج غير مكتملة.');
                          return;
                        }
                        setDialogState(() => saving = true);
                        try {
                          await _operationQueue().createPurchase(
                            purchaseNumber:
                                'PO-${DateTime.now().toUtc().millisecondsSinceEpoch}',
                            supplierId: supplierId!,
                            productId: productId!,
                            unitId: unitId,
                            quantity: quantity.text,
                            unitPrice: unitPrice.text,
                            locationId: locationId!,
                          );
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          _reload();
                          _showMessage('حُفظ الشراء محلياً بانتظار المزامنة.');
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? 'قيمة غير صالحة.',
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ محلي'),
              ),
            ],
          ),
        ),
      );
    } finally {
      quantity.dispose();
      unitPrice.dispose();
    }
  }

  Future<void> _recordCustomerPayment(
    Map<String, List<Map<String, dynamic>>> records,
  ) async {
    final customers = records['customers']!
        .where((row) => row['is_active'] != false)
        .toList();
    if (customers.isEmpty) {
      _showMessage('زامن عميلاً نشطاً أولاً.');
      return;
    }
    await _recordPaymentDialog(
      customers,
      'عميل',
      (id, amount, method) => _operationQueue().recordCustomerPayment(
        customerId: id,
        amount: amount,
        paymentMethod: method,
      ),
    );
  }

  Future<void> _recordSupplierPayment(
    Map<String, List<Map<String, dynamic>>> records,
  ) async {
    final suppliers = records['suppliers']!
        .where((row) => row['is_active'] != false)
        .toList();
    if (suppliers.isEmpty) {
      _showMessage('زامن مورداً نشطاً أولاً.');
      return;
    }
    await _recordPaymentDialog(
      suppliers,
      'مورد',
      (id, amount, method) => _operationQueue().recordSupplierPayment(
        supplierId: id,
        amount: amount,
        paymentMethod: method,
      ),
    );
  }

  Future<void> _recordExpense(
    Map<String, List<Map<String, dynamic>>> records,
  ) async {
    final accounts = records['chart_of_accounts']!;
    final expenseAccount = accounts
        .where(
          (row) =>
              row['account_type'] == 'EXPENSE' && row['is_active'] != false,
        )
        .toList();
    final paymentAccounts = accounts
        .where((row) => _cashOrBankMethod(accounts, row) != null)
        .toList();
    if (expenseAccount.isEmpty || paymentAccounts.isEmpty) {
      _showMessage(
        'زامن دليل الحسابات؛ يلزم حساب مصروف نشط وحساب صندوق أو بنك نشط.',
      );
      return;
    }

    final category = TextEditingController();
    final description = TextEditingController();
    final amount = TextEditingController();
    final receipt = TextEditingController();
    var expenseAccountId = _text(expenseAccount.first, 'id');
    var paymentAccountId = _text(paymentAccounts.first, 'id');
    var saving = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('مصروف جديد'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: expenseAccountId,
                    decoration: const InputDecoration(
                      labelText: 'حساب المصروف',
                    ),
                    items: expenseAccount
                        .map(
                          (account) => DropdownMenuItem(
                            value: _text(account, 'id'),
                            child: Text(
                              '${_text(account, 'account_code')} · '
                              '${_text(account, 'account_name')}',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => expenseAccountId = value);
                      }
                    },
                  ),
                  TextField(
                    controller: category,
                    decoration: const InputDecoration(labelText: 'التصنيف'),
                  ),
                  TextField(
                    controller: description,
                    decoration: const InputDecoration(labelText: 'الوصف'),
                  ),
                  TextField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'المبلغ'),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: paymentAccountId,
                    decoration: const InputDecoration(labelText: 'حساب الدفع'),
                    items: paymentAccounts
                        .map(
                          (account) => DropdownMenuItem(
                            value: _text(account, 'id'),
                            child: Text(
                              '${_text(account, 'account_code')} · '
                              '${_text(account, 'account_name')}',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => paymentAccountId = value);
                      }
                    },
                  ),
                  TextField(
                    controller: receipt,
                    decoration: const InputDecoration(
                      labelText: 'رقم الإيصال (اختياري)',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        setDialogState(() => saving = true);
                        try {
                          final selectedPaymentAccount = paymentAccounts
                              .firstWhere(
                                (account) =>
                                    _text(account, 'id') == paymentAccountId,
                              );
                          if (_cashOrBankMethod(
                                accounts,
                                selectedPaymentAccount,
                              ) ==
                              null) {
                            throw const FormatException(
                              'حساب الدفع لم يعد حساب صندوق أو بنك صالحاً.',
                            );
                          }
                          await _operationQueue().recordExpense(
                            category: category.text,
                            amount: amount.text,
                            expenseAccountId: expenseAccountId,
                            paymentAccountId: paymentAccountId,
                            description: description.text,
                            receiptNumber: receipt.text,
                          );
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          _reload();
                          _showMessage(
                            'حُفظ المصروف محلياً؛ سيُرحّل بعد تحقق الخادم وتوازن القيد.',
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? 'قيمة غير صالحة.',
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ محلي'),
              ),
            ],
          ),
        ),
      );
    } finally {
      category.dispose();
      description.dispose();
      amount.dispose();
      receipt.dispose();
    }
  }

  Future<void> _recordRevenue(
    Map<String, List<Map<String, dynamic>>> records,
  ) async {
    final accounts = records['chart_of_accounts']!;
    final revenueAccounts = accounts
        .where(
          (row) =>
              const {'REVENUE', 'INCOME'}.contains(row['account_type']) &&
              row['is_active'] != false,
        )
        .toList();
    final paymentAccounts = accounts
        .where((row) => _cashOrBankMethod(accounts, row) != null)
        .toList();
    if (revenueAccounts.isEmpty || paymentAccounts.isEmpty) {
      _showMessage(
        'زامن دليل الحسابات؛ يلزم حساب إيراد نشط وحساب صندوق أو بنك نشط.',
      );
      return;
    }

    final category = TextEditingController();
    final description = TextEditingController();
    final amount = TextEditingController();
    final source = TextEditingController();
    var revenueAccountId = _text(revenueAccounts.first, 'id');
    var paymentAccountId = _text(paymentAccounts.first, 'id');
    var saving = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('إيراد آخر جديد'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: revenueAccountId,
                    decoration: const InputDecoration(
                      labelText: 'حساب الإيراد',
                    ),
                    items: revenueAccounts
                        .map(
                          (account) => DropdownMenuItem(
                            value: _text(account, 'id'),
                            child: Text(
                              '${_text(account, 'account_code')} · '
                              '${_text(account, 'account_name')}',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => revenueAccountId = value);
                      }
                    },
                  ),
                  TextField(
                    controller: category,
                    decoration: const InputDecoration(labelText: 'التصنيف'),
                  ),
                  TextField(
                    controller: description,
                    decoration: const InputDecoration(labelText: 'الوصف'),
                  ),
                  TextField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'المبلغ'),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: paymentAccountId,
                    decoration: const InputDecoration(
                      labelText: 'حساب التحصيل',
                    ),
                    items: paymentAccounts
                        .map(
                          (account) => DropdownMenuItem(
                            value: _text(account, 'id'),
                            child: Text(
                              '${_text(account, 'account_code')} · '
                              '${_text(account, 'account_name')}',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => paymentAccountId = value);
                      }
                    },
                  ),
                  TextField(
                    controller: source,
                    decoration: const InputDecoration(
                      labelText: 'مصدر الإيراد (اختياري)',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        setDialogState(() => saving = true);
                        try {
                          final selectedPaymentAccount = paymentAccounts
                              .firstWhere(
                                (account) =>
                                    _text(account, 'id') == paymentAccountId,
                              );
                          if (_cashOrBankMethod(
                                accounts,
                                selectedPaymentAccount,
                              ) ==
                              null) {
                            throw const FormatException(
                              'حساب التحصيل لم يعد حساب صندوق أو بنك صالحاً.',
                            );
                          }
                          await _operationQueue().recordRevenue(
                            category: category.text,
                            amount: amount.text,
                            revenueAccountId: revenueAccountId,
                            paymentAccountId: paymentAccountId,
                            description: description.text,
                            source: source.text,
                          );
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          _reload();
                          _showMessage(
                            'حُفظ الإيراد محلياً؛ يرحّله الخادم إلى الحسابين المختارين بقيد متوازن.',
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? 'قيمة غير صالحة.',
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ محلي'),
              ),
            ],
          ),
        ),
      );
    } finally {
      category.dispose();
      description.dispose();
      amount.dispose();
      source.dispose();
    }
  }

  Future<void> _recordPaymentDialog(
    List<Map<String, dynamic>> entities,
    String entityLabel,
    Future<String> Function(String id, String amount, String method) submit,
  ) async {
    final amount = TextEditingController();
    String? entityId = entities.first['id']?.toString();
    var method = 'CASH';
    var saving = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text('دفعة $entityLabel'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: entityId,
                  decoration: InputDecoration(labelText: entityLabel),
                  items: entities
                      .map(
                        (row) => DropdownMenuItem(
                          value: row['id']?.toString(),
                          child: Text(_text(row, 'name')),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setDialogState(() => entityId = value),
                ),
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'المبلغ'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: const InputDecoration(labelText: 'طريقة الدفع'),
                  items: const [
                    DropdownMenuItem(value: 'CASH', child: Text('نقداً')),
                    DropdownMenuItem(value: 'CARD', child: Text('بطاقة')),
                    DropdownMenuItem(
                      value: 'BANK_TRANSFER',
                      child: Text('تحويل بنكي'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => method = value);
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (entityId == null) return;
                        setDialogState(() => saving = true);
                        try {
                          await submit(entityId!, amount.text, method);
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          _reload();
                          _showMessage('حُفظت الدفعة محلياً بانتظار المزامنة.');
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? 'قيمة غير صالحة.',
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ محلي'),
              ),
            ],
          ),
        ),
      );
    } finally {
      amount.dispose();
    }
  }

  Future<void> _receivePurchase(
    Map<String, List<Map<String, dynamic>>> records,
  ) async {
    final purchases = records['purchases']!
        .where((row) => row['status'] != 'PENDING_SYNC')
        .toList();
    final items = records['purchase_items']!;
    final locations = records['locations']!
        .where((row) => row['is_active'] != false)
        .toList();
    if (purchases.isEmpty || items.isEmpty || locations.isEmpty) {
      _showMessage('زامن شراءً غير مستلم ومستودعاً نشطاً أولاً.');
      return;
    }

    final quantity = TextEditingController();
    String? purchaseId = purchases.first['id']?.toString();
    String? locationId = locations.first['id']?.toString();
    String? purchaseItemId;
    var saving = false;
    List<Map<String, dynamic>> availableItems() => items.where((row) {
      if (row['purchase_id']?.toString() != purchaseId) return false;
      final ordered = _decimal(row['quantity']).scaledValue;
      final received = _decimal(row['received_quantity']).scaledValue;
      final closed = _decimal(row['closed_quantity']).scaledValue;
      return ordered > received + closed;
    }).toList();
    purchaseItemId = availableItems().firstOrNull?['id']?.toString();
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) {
            final purchasableItems = availableItems();
            return AlertDialog(
              title: const Text('استلام شراء جزئي'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: purchaseId,
                      decoration: const InputDecoration(labelText: 'الشراء'),
                      items: purchases
                          .map(
                            (row) => DropdownMenuItem(
                              value: row['id']?.toString(),
                              child: Text(_text(row, 'purchase_number')),
                            ),
                          )
                          .toList(),
                      onChanged: (value) => setDialogState(() {
                        purchaseId = value;
                        purchaseItemId = availableItems().firstOrNull?['id']
                            ?.toString();
                      }),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue:
                          purchasableItems.any(
                            (row) => row['id']?.toString() == purchaseItemId,
                          )
                          ? purchaseItemId
                          : null,
                      decoration: const InputDecoration(
                        labelText: 'صنف الشراء',
                      ),
                      items: purchasableItems
                          .map(
                            (row) => DropdownMenuItem(
                              value: row['id']?.toString(),
                              child: Text(
                                '${_text(row, 'product_id')} · '
                                'متبقٍ ${_amount(_decimal(row['quantity']) - _decimal(row['received_quantity']) - _decimal(row['closed_quantity']))}',
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setDialogState(() => purchaseItemId = value),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: locationId,
                      decoration: const InputDecoration(
                        labelText: 'مستودع الاستلام',
                      ),
                      items: locations
                          .map(
                            (row) => DropdownMenuItem(
                              value: row['id']?.toString(),
                              child: Text(_text(row, 'name')),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setDialogState(() => locationId = value),
                    ),
                    TextField(
                      controller: quantity,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'الكمية المستلمة الآن',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(dialogContext),
                  child: const Text('إلغاء'),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          if (purchaseId == null ||
                              purchaseItemId == null ||
                              locationId == null) {
                            _showMessage('اختر الشراء والصنف والمستودع.');
                            return;
                          }
                          setDialogState(() => saving = true);
                          try {
                            await _operationQueue().receivePurchase(
                              purchaseId: purchaseId!,
                              purchaseItemId: purchaseItemId!,
                              quantity: quantity.text,
                              locationId: locationId!,
                            );
                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext);
                            }
                            _reload();
                            _showMessage(
                              'حُفظ الاستلام محلياً؛ لن يتغير المخزون قبل قبول الخادم.',
                            );
                          } on FormatException catch (error) {
                            _showMessage(error.message);
                            setDialogState(() => saving = false);
                          } on ArgumentError catch (error) {
                            _showMessage(
                              error.message?.toString() ?? 'قيمة غير صالحة.',
                            );
                            setDialogState(() => saving = false);
                          }
                        },
                  child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ محلي'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      quantity.dispose();
    }
  }

  Future<void> _createStockTransfer(
    Map<String, List<Map<String, dynamic>>> records,
  ) async {
    final products = records['products']!
        .where((row) => row['is_active'] != false && row['deleted_at'] == null)
        .toList();
    final locations = records['locations']!
        .where((row) => row['is_active'] != false)
        .toList();
    if (products.isEmpty || locations.length < 2) {
      _showMessage('زامن منتجاً نشطاً ومستودعين نشطين أولاً.');
      return;
    }
    final quantity = TextEditingController();
    final reason = TextEditingController();
    String? productId = products.first['id']?.toString();
    String? sourceId = locations.first['id']?.toString();
    String? destinationId = locations
        .firstWhere((row) => row['id']?.toString() != sourceId)['id']
        ?.toString();
    var saving = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('تحويل مخزون جديد'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: productId,
                    decoration: const InputDecoration(labelText: 'المنتج'),
                    items: products
                        .map(
                          (row) => DropdownMenuItem(
                            value: row['id']?.toString(),
                            child: Text(_text(row, 'name')),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        setDialogState(() => productId = value),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: sourceId,
                    decoration: const InputDecoration(
                      labelText: 'المستودع المصدر',
                    ),
                    items: locations
                        .map(
                          (row) => DropdownMenuItem(
                            value: row['id']?.toString(),
                            child: Text(_text(row, 'name')),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setDialogState(() {
                      sourceId = value;
                      if (destinationId == sourceId) {
                        destinationId = locations
                            .firstWhere(
                              (row) => row['id']?.toString() != sourceId,
                            )['id']
                            ?.toString();
                      }
                    }),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: destinationId,
                    decoration: const InputDecoration(
                      labelText: 'المستودع الوجهة',
                    ),
                    items: locations
                        .where((row) => row['id']?.toString() != sourceId)
                        .map(
                          (row) => DropdownMenuItem(
                            value: row['id']?.toString(),
                            child: Text(_text(row, 'name')),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        setDialogState(() => destinationId = value),
                  ),
                  TextField(
                    controller: quantity,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'الكمية'),
                  ),
                  TextField(
                    controller: reason,
                    decoration: const InputDecoration(labelText: 'السبب'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final product = _findById(products, productId);
                        final unitId = product?['primary_unit_id']?.toString();
                        if (productId == null ||
                            unitId == null ||
                            sourceId == null ||
                            destinationId == null) {
                          _showMessage('بيانات التحويل غير مكتملة.');
                          return;
                        }
                        setDialogState(() => saving = true);
                        try {
                          await _operationQueue().createStockTransfer(
                            transferNumber:
                                'TR-${DateTime.now().toUtc().millisecondsSinceEpoch}',
                            sourceLocationId: sourceId!,
                            destinationLocationId: destinationId!,
                            reason: reason.text,
                            items: [
                              StockTransferLine(
                                productId: productId!,
                                unitId: unitId,
                                quantity: quantity.text,
                              ),
                            ],
                          );
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          _reload();
                          _showMessage(
                            'حُفظ التحويل محلياً؛ لن يتغير المخزون قبل إرسال وقبول التحويل.',
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? 'قيمة غير صالحة.',
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ محلي'),
              ),
            ],
          ),
        ),
      );
    } finally {
      quantity.dispose();
      reason.dispose();
    }
  }

  Future<void> _receiveStockTransfer(
    Map<String, dynamic> transfer,
    List<Map<String, dynamic>> items,
    List<Map<String, dynamic>> products,
  ) async {
    if (items.isEmpty) {
      _showMessage('لا توجد أصناف يمكن استلامها لهذا التحويل.');
      return;
    }
    final quantity = TextEditingController();
    String? itemId = items.first['id']?.toString();
    var saving = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('استلام التحويل جزئياً'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: itemId,
                  decoration: const InputDecoration(labelText: 'صنف التحويل'),
                  items: items.map((row) {
                    final product = _findById(products, row['product_id']);
                    return DropdownMenuItem(
                      value: row['id']?.toString(),
                      child: Text(
                        product == null
                            ? _text(row, 'product_id')
                            : _text(product, 'name'),
                      ),
                    );
                  }).toList(),
                  onChanged: (value) => setDialogState(() => itemId = value),
                ),
                TextField(
                  controller: quantity,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'الكمية المستلمة',
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (itemId == null) return;
                        setDialogState(() => saving = true);
                        try {
                          await _operationQueue().receiveStockTransfer(
                            transferId: transfer['id'].toString(),
                            items: [
                              StockTransferReceiptLine(
                                transferItemId: itemId!,
                                quantity: quantity.text,
                              ),
                            ],
                          );
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          _reload();
                          _showMessage(
                            'حُفظ الاستلام محلياً بانتظار المزامنة.',
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? 'قيمة غير صالحة.',
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ محلي'),
              ),
            ],
          ),
        ),
      );
    } finally {
      quantity.dispose();
    }
  }

  Future<void> _createInventoryCount(
    Map<String, List<Map<String, dynamic>>> records,
  ) async {
    final locations = records['locations']!
        .where((row) => row['is_active'] != false)
        .toList();
    final products = records['products']!
        .where((row) => row['is_active'] != false && row['deleted_at'] == null)
        .where((row) => row['id'] is String && (row['id'] as String).isNotEmpty)
        .toList();
    if (locations.isEmpty) {
      _showMessage('زامن مستودعاً نشطاً أولاً.');
      return;
    }
    if (products.isEmpty) {
      _showMessage('زامن منتجاً نشطاً واحداً على الأقل لبدء الجرد.');
      return;
    }
    final reason = TextEditingController();
    String? locationId = locations.first['id']?.toString();
    var countMode = 'FULL';
    final selectedProductIds = <String>{};
    var saving = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('بدء جرد مخزون'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: locationId,
                    decoration: const InputDecoration(labelText: 'المستودع'),
                    items: locations
                        .map(
                          (row) => DropdownMenuItem(
                            value: row['id']?.toString(),
                            child: Text(_text(row, 'name')),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        setDialogState(() => locationId = value),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: countMode,
                    decoration: const InputDecoration(labelText: 'نطاق الجرد'),
                    items: const [
                      DropdownMenuItem(value: 'FULL', child: Text('جرد كامل')),
                      DropdownMenuItem(
                        value: 'PARTIAL',
                        child: Text('جرد جزئي'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => countMode = value);
                      }
                    },
                  ),
                  if (countMode == 'PARTIAL') ...[
                    const SizedBox(height: 8),
                    const Align(
                      alignment: Alignment.centerRight,
                      child: Text('اختر المنتجات المشمولة في الجرد الجزئي'),
                    ),
                    ...products.map((product) {
                      final productId = product['id'] as String;
                      return CheckboxListTile(
                        key: Key('inventory-count-product-$productId'),
                        contentPadding: EdgeInsets.zero,
                        value: selectedProductIds.contains(productId),
                        title: Text(_text(product, 'name')),
                        controlAffinity: ListTileControlAffinity.leading,
                        onChanged: saving
                            ? null
                            : (selected) => setDialogState(() {
                                if (selected == true) {
                                  selectedProductIds.add(productId);
                                } else {
                                  selectedProductIds.remove(productId);
                                }
                              }),
                      );
                    }),
                  ],
                  TextField(
                    controller: reason,
                    decoration: const InputDecoration(labelText: 'سبب الجرد'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (locationId == null) return;
                        if (countMode == 'PARTIAL' &&
                            selectedProductIds.isEmpty) {
                          _showMessage(
                            'اختر منتجاً واحداً على الأقل للجرد الجزئي.',
                          );
                          return;
                        }
                        setDialogState(() => saving = true);
                        try {
                          await _operationQueue().createInventoryCount(
                            locationId: locationId!,
                            countMode: countMode,
                            reason: reason.text,
                            productIds: countMode == 'PARTIAL'
                                ? selectedProductIds.toList()
                                : const [],
                          );
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          _reload();
                          _showMessage(
                            'حُفظت جلسة الجرد محلياً بانتظار المزامنة.',
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? 'قيمة غير صالحة.',
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ محلي'),
              ),
            ],
          ),
        ),
      );
    } finally {
      reason.dispose();
    }
  }

  Future<void> _recordInventoryCount(
    Map<String, dynamic> item,
    Map<String, dynamic>? product,
  ) async {
    final quantity = TextEditingController();
    final reason = TextEditingController();
    var saving = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(
              'عدّ ${product == null ? _text(item, 'product_id') : _text(product, 'name')}',
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: quantity,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'الكمية المعدودة',
                  ),
                ),
                TextField(
                  controller: reason,
                  decoration: const InputDecoration(
                    labelText: 'السبب عند وجود فرق',
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        setDialogState(() => saving = true);
                        try {
                          await _operationQueue().recordInventoryCount(
                            sessionId: item['session_id'].toString(),
                            itemId: item['id'].toString(),
                            countedQuantity: quantity.text,
                            reason: reason.text,
                          );
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          _reload();
                          _showMessage(
                            'حُفظت نتيجة العد محلياً بانتظار المزامنة.',
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? 'قيمة غير صالحة.',
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ محلي'),
              ),
            ],
          ),
        ),
      );
    } finally {
      quantity.dispose();
      reason.dispose();
    }
  }

  Future<void> _adjustStock(
    Map<String, List<Map<String, dynamic>>> records,
  ) async {
    final products = records['products']!
        .where((row) => row['is_active'] != false && row['deleted_at'] == null)
        .toList();
    final locations = records['locations']!
        .where((row) => row['is_active'] != false)
        .toList();
    if (products.isEmpty || locations.isEmpty) {
      _showMessage('زامن منتجاً ومستودعاً نشطاً أولاً.');
      return;
    }
    final quantity = TextEditingController();
    final reason = TextEditingController();
    String? productId = products.first['id']?.toString();
    String? locationId = locations.first['id']?.toString();
    var type = 'INCREASE';
    var saving = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('تسوية مخزون'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: productId,
                  decoration: const InputDecoration(labelText: 'المنتج'),
                  items: products
                      .map(
                        (row) => DropdownMenuItem(
                          value: row['id']?.toString(),
                          child: Text(_text(row, 'name')),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setDialogState(() => productId = value),
                ),
                DropdownButtonFormField<String>(
                  initialValue: locationId,
                  decoration: const InputDecoration(labelText: 'المستودع'),
                  items: locations
                      .map(
                        (row) => DropdownMenuItem(
                          value: row['id']?.toString(),
                          child: Text(_text(row, 'name')),
                        ),
                      )
                      .toList(),
                  onChanged: (value) =>
                      setDialogState(() => locationId = value),
                ),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'نوع التسوية'),
                  items: const [
                    DropdownMenuItem(value: 'INCREASE', child: Text('زيادة')),
                    DropdownMenuItem(value: 'DECREASE', child: Text('نقصان')),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => type = value);
                  },
                ),
                TextField(
                  controller: quantity,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'الكمية'),
                ),
                TextField(
                  controller: reason,
                  decoration: const InputDecoration(labelText: 'السبب'),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final product = _findById(products, productId);
                        final unitId = product?['primary_unit_id']?.toString();
                        if (productId == null ||
                            unitId == null ||
                            locationId == null) {
                          _showMessage('بيانات المنتج أو المستودع غير مكتملة.');
                          return;
                        }
                        setDialogState(() => saving = true);
                        try {
                          await _operationQueue().adjustStock(
                            productId: productId!,
                            adjustmentType: type,
                            reason: reason.text,
                            quantity: quantity.text,
                            unitId: unitId,
                            locationId: locationId!,
                          );
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          _reload();
                          _showMessage(
                            'حُفظت التسوية محلياً بانتظار المزامنة.',
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? 'قيمة غير صالحة.',
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? 'جارٍ الحفظ...' : 'حفظ محلي'),
              ),
            ],
          ),
        ),
      );
    } finally {
      quantity.dispose();
      reason.dispose();
    }
  }

  void _reload() {
    if (mounted) {
      setState(() {
        _snapshot = _loadSnapshot();
      });
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  List<Widget> _buildProducts(Map<String, List<Map<String, dynamic>>> records) {
    final products = records['products']!;
    final productUnits = records['product_units']!;
    final categories = records['categories']!;
    final stock = records['stock']!;
    return [
      _summary('المنتجات النشطة', _activeCount(products).toString()),
      if (products.isEmpty) _emptyState(),
      ...products.map((product) {
        final productId = product['id'];
        final category = _findById(categories, product['category_id']);
        final quantity = _sum(
          stock
              .where((row) => row['product_id'] == productId)
              .map((row) => row['quantity']),
        );
        final configuredUnits = productUnits
            .where((unit) => unit['product_id'] == productId)
            .toList();
        return Card(
          child: ListTile(
            title: Text(_text(product, 'name')),
            subtitle: Text(
              'الباركود: ${_text(product, 'barcode')} · '
              'الفئة: ${category == null ? '—' : _text(category, 'name')}\n'
              'السعر: ${_amount(product['default_sale_price'])} · '
              'المخزون: $quantity',
            ),
            isThreeLine: true,
            trailing: Wrap(
              children: [
                IconButton(
                  tooltip: 'تعديل السعر الأساسي',
                  onPressed: () => _updateProductBasePrice(product),
                  icon: const Icon(Icons.sell_outlined),
                ),
                IconButton(
                  tooltip: 'إدارة وحدات البيع والشراء',
                  onPressed: () =>
                      _manageProductUnits(product, configuredUnits),
                  icon: const Icon(Icons.straighten),
                ),
                IconButton(
                  tooltip: 'تعديل البيانات الوصفية',
                  onPressed: () => _editProduct(product),
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
          ),
        );
      }),
    ];
  }

  List<Widget> _buildInventory(
    Map<String, List<Map<String, dynamic>>> records,
  ) {
    final products = records['products']!;
    final transfers = records['stock_transfers']!;
    final transferItems = records['stock_transfer_items']!;
    final countSessions = records['stock_count_sessions']!;
    final countItems = records['stock_count_items']!;
    final stock = records['stock']!;
    final alerts = records['stock_alerts']!;
    final movements = records['stock_movements']!;
    final activeProductIds = products
        .where(
          (product) =>
              product['is_active'] != false && product['deleted_at'] == null,
        )
        .map((product) => product['id'])
        .whereType<String>()
        .toSet();
    final productsWithBalance = stock
        .where(
          (row) =>
              activeProductIds.contains(row['product_id']) &&
              _decimal(row['quantity']).scaledValue != 0,
        )
        .map((row) => row['product_id'])
        .whereType<String>()
        .toSet();
    final unacknowledgedAlerts = alerts
        .where((alert) => alert['is_acknowledged'] != true)
        .length;
    return [
      _summary('أصناف لها رصيد', productsWithBalance.length.toString()),
      _summary('تنبيهات المخزون', unacknowledgedAlerts.toString()),
      _summary('حركات المخزون', movements.length.toString()),
      if (stock.isEmpty) _emptyState(),
      ...stock.map((row) {
        final product = _findById(products, row['product_id']);
        final reserved = _decimal(row['reserved_quantity']);
        final available = _decimal(row['quantity']) - reserved;
        return Card(
          child: ListTile(
            title: Text(
              product == null
                  ? _text(row, 'product_id')
                  : _text(product, 'name'),
            ),
            subtitle: Text(
              'الموقع: ${_text(row, 'location_id')} · '
              'المتاح: $available · '
              'المحجوز: $reserved',
            ),
          ),
        );
      }),
      if (alerts.isNotEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text('تنبيهات تتطلب المتابعة'),
        ),
      ...alerts.map(
        (alert) => Card(
          child: ListTile(
            leading: const Icon(Icons.warning_amber_outlined),
            title: Text(_text(alert, 'message')),
            subtitle: Text(
              '${_text(alert, 'alert_type')} · '
              'الكمية ${_amount(alert['current_quantity'])} · '
              'الحد ${_amount(alert['threshold'])}',
            ),
          ),
        ),
      ),
      if (transfers.isNotEmpty) const SizedBox(height: 12),
      if (transfers.isNotEmpty) const Text('تحويلات المخزون'),
      ...transfers.map(
        (transfer) => _buildTransferCard(transfer, transferItems, products),
      ),
      if (countSessions.isNotEmpty) const SizedBox(height: 12),
      if (countSessions.isNotEmpty) const Text('جلسات الجرد'),
      ...countSessions.map(
        (session) => _buildCountCard(session, countItems, products),
      ),
    ];
  }

  Widget _buildTransferCard(
    Map<String, dynamic> transfer,
    List<Map<String, dynamic>> transferItems,
    List<Map<String, dynamic>> products,
  ) {
    final transferId = transfer['id']?.toString();
    final status = transfer['status']?.toString() ?? 'UNKNOWN';
    final items = transferItems
        .where((row) => row['transfer_id']?.toString() == transferId)
        .toList();
    final actions = <Widget>[];
    if (status == 'DRAFT') {
      actions.add(
        TextButton(
          onPressed: () => _queueTransferAction(
            _operationQueue().sendStockTransfer(transferId!),
            'أُدرج إرسال التحويل في قائمة المزامنة.',
          ),
          child: const Text('إرسال'),
        ),
      );
    } else if (status == 'IN_TRANSIT' || status == 'PARTIALLY_RECEIVED') {
      actions.add(
        TextButton(
          onPressed: () => _receiveStockTransfer(transfer, items, products),
          child: const Text('استلام'),
        ),
      );
      actions.add(
        TextButton(
          onPressed: () => _queueTransferAction(
            _operationQueue().cancelStockTransfer(transferId!),
            'أُدرج إلغاء التحويل في قائمة المزامنة.',
          ),
          child: const Text('إلغاء المتبقي'),
        ),
      );
    }
    return Card(
      child: ListTile(
        title: Text(_text(transfer, 'transfer_number')),
        subtitle: Text(
          '${_text(transfer, 'source_location_id')} ← '
          '${_text(transfer, 'destination_location_id')} · $status',
        ),
        trailing: actions.isEmpty ? null : Wrap(spacing: 4, children: actions),
      ),
    );
  }

  Widget _buildCountCard(
    Map<String, dynamic> session,
    List<Map<String, dynamic>> countItems,
    List<Map<String, dynamic>> products,
  ) {
    final sessionId = session['id']?.toString();
    final status = session['status']?.toString() ?? 'UNKNOWN';
    final items = countItems
        .where((row) => row['session_id']?.toString() == sessionId)
        .toList();
    final actions = <Widget>[];
    if (status == 'COUNTING') {
      actions.addAll(
        items.map((item) {
          final product = _findById(products, item['product_id']);
          return TextButton(
            onPressed: () => _recordInventoryCount(item, product),
            child: Text(
              'عدّ ${product == null ? _text(item, 'product_id') : _text(product, 'name')}',
            ),
          );
        }),
      );
      actions.add(
        TextButton(
          onPressed: () => _queueCountAction(
            _operationQueue().submitInventoryCount(sessionId!),
            'أُدرج إرسال الجرد للمراجعة.',
          ),
          child: const Text('إرسال للمراجعة'),
        ),
      );
    } else if (status == 'SUBMITTED') {
      actions.add(
        TextButton(
          onPressed: () => _queueCountAction(
            _operationQueue().approveInventoryCount(sessionId!),
            'أُدرج اعتماد الجرد؛ سيطبّق الخادم فروقات المخزون بعد التحقق.',
          ),
          child: const Text('اعتماد'),
        ),
      );
    }
    if (status == 'COUNTING' || status == 'SUBMITTED') {
      actions.add(
        TextButton(
          onPressed: () => _queueCountAction(
            _operationQueue().cancelInventoryCount(sessionId!),
            'أُدرج إلغاء جلسة الجرد.',
          ),
          child: const Text('إلغاء الجرد'),
        ),
      );
    }
    return Card(
      child: Column(
        children: [
          ListTile(
            title: Text(_text(session, 'count_number')),
            subtitle: Text(
              '${_text(session, 'location_id')} · '
              '${_text(session, 'count_mode')} · $status',
            ),
          ),
          if (actions.isNotEmpty) Wrap(spacing: 4, children: actions),
        ],
      ),
    );
  }

  Future<void> _queueTransferAction(
    Future<String> enqueue,
    String successMessage,
  ) async {
    try {
      await enqueue;
      _reload();
      _showMessage(successMessage);
    } on FormatException catch (error) {
      _showMessage(error.message);
    } on ArgumentError catch (error) {
      _showMessage(error.message?.toString() ?? 'قيمة غير صالحة.');
    }
  }

  Future<void> _queueCountAction(
    Future<String> enqueue,
    String successMessage,
  ) async {
    try {
      await enqueue;
      _reload();
      _showMessage(successMessage);
    } on FormatException catch (error) {
      _showMessage(error.message);
    } on ArgumentError catch (error) {
      _showMessage(error.message?.toString() ?? 'قيمة غير صالحة.');
    }
  }

  Widget _accountSearchField() => TextField(
    key: const Key('owner-account-search'),
    decoration: const InputDecoration(
      prefixIcon: Icon(Icons.search),
      labelText: 'بحث بالاسم أو الهاتف أو الرمز',
      border: OutlineInputBorder(),
    ),
    onChanged: (value) =>
        setState(() => _accountSearchQuery = value.trim().toLowerCase()),
  );

  bool _matchesAccountSearch(Map<String, dynamic> row) {
    if (_accountSearchQuery.isEmpty) return true;
    return ['name', 'phone', 'code', 'city']
        .map((key) => row[key]?.toString().toLowerCase() ?? '')
        .any((value) => value.contains(_accountSearchQuery));
  }

  Future<void> _showAccountStatement({
    required String accountName,
    required String accountType,
    required List<Map<String, dynamic>> entries,
  }) async {
    final orderedEntries = [...entries]
      ..sort((left, right) {
        final leftDate = DateTime.tryParse(
          left['created_at']?.toString() ?? '',
        );
        final rightDate = DateTime.tryParse(
          right['created_at']?.toString() ?? '',
        );
        return (rightDate ?? DateTime.fromMillisecondsSinceEpoch(0)).compareTo(
          leftDate ?? DateTime.fromMillisecondsSinceEpoch(0),
        );
      });
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('كشف حساب $accountType — $accountName'),
        content: SizedBox(
          width: 640,
          height: 420,
          child: orderedEntries.isEmpty
              ? const Center(
                  child: Text('لا توجد حركات حساب محلية لهذا الطرف.'),
                )
              : ListView.separated(
                  itemCount: orderedEntries.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final entry = orderedEntries[index];
                    final balance = entry['balance'];
                    return ListTile(
                      title: Text(_text(entry, 'type')),
                      subtitle: Text(
                        '${_text(entry, 'description')}\n'
                        '${_text(entry, 'created_at')} · '
                        'مرجع: ${_text(entry, 'reference_id')}',
                      ),
                      isThreeLine: true,
                      trailing: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(_amount(entry['amount'])),
                          Text(
                            balance == null
                                ? 'الرصيد: —'
                                : 'الرصيد: ${_amount(balance)}',
                          ),
                        ],
                      ),
                    );
                  },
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

  List<Widget> _buildCustomers(
    Map<String, List<Map<String, dynamic>>> records,
  ) {
    final allCustomers = records['customers']!;
    final customers = allCustomers.where(_matchesAccountSearch).toList();
    final payments = records['customer_payments']!;
    final ledgers = records['customer_ledgers']!;
    return [
      _summary('العملاء النشطون', _activeCount(allCustomers).toString()),
      _summary('دفعات مسجلة', payments.length.toString()),
      _accountSearchField(),
      if (customers.isEmpty) _emptyState(),
      ...customers.map((customer) {
        final customerId = customer['id']?.toString();
        final statement = ledgers
            .where((row) => row['customer_id']?.toString() == customerId)
            .toList();
        return Card(
          child: ListTile(
            title: Text(_text(customer, 'name')),
            subtitle: Text(
              'الهاتف: ${_text(customer, 'phone')} · '
              'الدين: ${_amount(customer['current_debt'])} · '
              'الرصيد الدائن: ${_amount(customer['credit_balance'])}',
            ),
            trailing: Wrap(
              children: [
                IconButton(
                  key: Key('customer-statement-$customerId'),
                  tooltip: 'كشف حساب العميل',
                  onPressed: () => _showAccountStatement(
                    accountName: _text(customer, 'name'),
                    accountType: 'العميل',
                    entries: statement,
                  ),
                  icon: const Icon(Icons.receipt_long_outlined),
                ),
                IconButton(
                  key: Key('customer-edit-$customerId'),
                  tooltip: 'تعديل بيانات العميل',
                  onPressed: () => _editCustomer(customer),
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
          ),
        );
      }),
    ];
  }

  List<Widget> _buildPurchases(
    Map<String, List<Map<String, dynamic>>> records,
  ) {
    final allSuppliers = records['suppliers']!;
    final suppliers = allSuppliers.where(_matchesAccountSearch).toList();
    final purchases = records['purchases']!;
    final supplierPayments = records['supplier_payments']!;
    final supplierLedger = records['supplier_ledger']!;
    final purchaseItems = records['purchase_items']!;
    final receipts = records['purchase_receipts']!;
    final receiptItems = records['purchase_receipt_items']!;
    final closures = records['purchase_closures']!;
    final closureItems = records['purchase_closure_items']!;
    final amendments = records['purchase_amendments']!;
    final returns = records['purchase_returns']!;
    final returnItems = records['purchase_return_items']!;
    final products = records['products']!;
    String productName(Object? id) {
      final product = _findById(products, id);
      return product == null ? (id?.toString() ?? '—') : _text(product, 'name');
    }

    return [
      _summary('الموردون النشطون', _activeCount(allSuppliers).toString()),
      _summary(
        'المشتريات غير المحذوفة',
        purchases.where((row) => row['deleted_at'] == null).length.toString(),
      ),
      _summary('دفعات الموردين', supplierPayments.length.toString()),
      _accountSearchField(),
      if (suppliers.isEmpty && purchases.isEmpty) _emptyState(),
      ...purchases.map((purchase) {
        final purchaseId = purchase['id']?.toString();
        final lines = purchaseItems
            .where((row) => row['purchase_id']?.toString() == purchaseId)
            .toList();
        final purchaseReceipts = receipts
            .where((row) => row['purchase_id']?.toString() == purchaseId)
            .toList();
        final receiptIds = purchaseReceipts
            .map((row) => row['id']?.toString())
            .toSet();
        final relatedReceiptItems = receiptItems
            .where((row) => receiptIds.contains(row['receipt_id']?.toString()))
            .toList();
        final purchaseClosures = closures
            .where((row) => row['purchase_id']?.toString() == purchaseId)
            .toList();
        final closureIds = purchaseClosures
            .map((row) => row['id']?.toString())
            .toSet();
        final relatedClosureItems = closureItems
            .where((row) => closureIds.contains(row['closure_id']?.toString()))
            .toList();
        final purchaseAmendments = amendments
            .where((row) => row['purchase_id']?.toString() == purchaseId)
            .toList();
        final purchaseReturns = returns
            .where(
              (row) => row['original_purchase_id']?.toString() == purchaseId,
            )
            .toList();
        final returnIds = purchaseReturns
            .map((row) => row['id']?.toString())
            .toSet();
        final relatedReturnItems = returnItems
            .where((row) => returnIds.contains(row['return_id']?.toString()))
            .toList();
        final supplier = _findById(allSuppliers, purchase['supplier_id']);
        return Card(
          child: ExpansionTile(
            key: Key('owner-purchase-details-${purchaseId ?? ''}'),
            title: Text(_text(purchase, 'purchase_number')),
            subtitle: Text(
              'المورد: ${supplier == null ? '—' : _text(supplier, 'name')} · الإجمالي: ${_amount(purchase['total_amount'])} · المتبقي: ${_amount(purchase['remaining_amount'])} · الحالة: ${_text(purchase, 'status')}',
            ),
            children: [
              if (lines.isEmpty)
                const ListTile(
                  title: Text('لا توجد تفاصيل أصناف محلية لهذا الشراء.'),
                ),
              ...lines.map((line) {
                final lineId = line['id']?.toString();
                final relatedLineReceipts = relatedReceiptItems
                    .where(
                      (row) => row['purchase_item_id']?.toString() == lineId,
                    )
                    .toList();
                final relatedLineClosures = relatedClosureItems
                    .where(
                      (row) => row['purchase_item_id']?.toString() == lineId,
                    )
                    .toList();
                return ListTile(
                  dense: true,
                  title: Text(productName(line['product_id'])),
                  subtitle: Text(
                    'المطلوب: ${_amount(line['quantity'])} · المقبول: ${_sum(relatedLineReceipts.map((row) => row['accepted_quantity']))} · المرفوض: ${_sum(relatedLineReceipts.map((row) => row['rejected_quantity']))} · المغلق: ${_sum(relatedLineClosures.map((row) => row['quantity']))}',
                  ),
                );
              }),
              if (purchaseReceipts.isNotEmpty)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: Text('سجلات الاستلام: ${purchaseReceipts.length}'),
                  subtitle: Text(
                    'الكمية المقبولة: ${_sum(relatedReceiptItems.map((row) => row['accepted_quantity']))} · المرفوضة: ${_sum(relatedReceiptItems.map((row) => row['rejected_quantity']))}',
                  ),
                ),
              if (purchaseClosures.isNotEmpty)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.lock_outline),
                  title: Text('إغلاقات المتبقي: ${purchaseClosures.length}'),
                  subtitle: Text(
                    purchaseClosures
                        .map((row) => _text(row, 'reason'))
                        .where((value) => value != '—')
                        .join(' · '),
                  ),
                ),
              if (purchaseAmendments.isNotEmpty)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.edit_note),
                  title: Text('تعديلات موثقة: ${purchaseAmendments.length}'),
                  subtitle: Text(
                    purchaseAmendments
                        .map((row) => _text(row, 'reason'))
                        .where((value) => value != '—')
                        .join(' · '),
                  ),
                ),
              if (purchaseReturns.isNotEmpty)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.assignment_return_outlined),
                  title: Text('مرتجعات المشتريات: ${purchaseReturns.length}'),
                  subtitle: Text(
                    'إجمالي قيمة المرتجعات المسجلة: ${_sum(relatedReturnItems.map((row) => row['line_total']))}',
                  ),
                ),
            ],
          ),
        );
      }),
      if (suppliers.isNotEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text('أرصدة الموردين'),
        ),
      ...suppliers.map((supplier) {
        final supplierId = supplier['id']?.toString();
        final statement = supplierLedger
            .where((row) => row['supplier_id']?.toString() == supplierId)
            .toList();
        return Card(
          child: ListTile(
            title: Text(_text(supplier, 'name')),
            subtitle: Text(
              'الهاتف: ${_text(supplier, 'phone')} · الدين: ${_amount(supplier['current_debt'])}',
            ),
            trailing: Wrap(
              children: [
                IconButton(
                  key: Key('supplier-statement-${supplierId ?? ''}'),
                  tooltip: 'كشف حساب المورد',
                  onPressed: () => _showAccountStatement(
                    accountName: _text(supplier, 'name'),
                    accountType: 'المورد',
                    entries: statement,
                  ),
                  icon: const Icon(Icons.receipt_long_outlined),
                ),
                IconButton(
                  key: Key('supplier-edit-${supplierId ?? ''}'),
                  tooltip: 'تعديل بيانات المورد',
                  onPressed: () => _editSupplier(supplier),
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
          ),
        );
      }),
    ];
  }

  List<Widget> _buildFinance(Map<String, List<Map<String, dynamic>>> records) {
    final expenses = records['expenses']!;
    final revenues = records['revenues']!;
    return [
      _summary('المصروفات', _sum(expenses.map((row) => row['amount']))),
      _summary('الإيرادات الأخرى', _sum(revenues.map((row) => row['amount']))),
      _summary(
        'قيود دفتر الأستاذ',
        records['journal_entries']!.length.toString(),
      ),
      if (expenses.isEmpty && revenues.isEmpty) _emptyState(),
      ...expenses.map(
        (expense) => Card(
          child: ListTile(
            leading: const Icon(Icons.remove_circle_outline),
            title: Text(_text(expense, 'category')),
            subtitle: Text(
              '${_text(expense, 'description')} · '
              '${_text(expense, 'expense_date')} · '
              '${_amount(expense['amount'])}',
            ),
          ),
        ),
      ),
      ...revenues.map(
        (revenue) => Card(
          child: ListTile(
            leading: const Icon(Icons.add_circle_outline),
            title: Text(_text(revenue, 'category')),
            subtitle: Text(
              '${_text(revenue, 'description')} · '
              '${_text(revenue, 'revenue_date')} · '
              '${_amount(revenue['amount'])}',
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildReports(Map<String, List<Map<String, dynamic>>> records) {
    final sales = records['invoices']!.where(
      (row) => row['type'] == 'SALE' && row['status'] != 'CANCELLED',
    );
    final returns = records['sales_returns']!;
    final purchases = records['purchases']!;
    final expenses = records['expenses']!;
    final otherRevenues = records['revenues']!;
    return [
      _summary('مبيعات', _sum(sales.map((row) => row['total_amount']))),
      _summary('مرتجعات بيع', _sum(returns.map((row) => row['total_amount']))),
      _summary('مشتريات', _sum(purchases.map((row) => row['total_amount']))),
      _summary('مصروفات', _sum(expenses.map((row) => row['amount']))),
      _summary('إيرادات أخرى', _sum(otherRevenues.map((row) => row['amount']))),
      const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text(
          'هذا ملخص محلي للسجلات المتزامنة، وليس بديلاً عن التقارير '
          'المحاسبية المعتمدة أو حساب صافي الربح.',
        ),
      ),
    ];
  }

  Widget _summary(String title, String value) => Card(
    child: ListTile(title: Text(title), trailing: Text(value)),
  );

  Widget _emptyState() => const Card(
    child: Padding(
      padding: EdgeInsets.all(16),
      child: Text('لا توجد سجلات محلية. نفّذ مزامنة بعد اعتماد الجهاز.'),
    ),
  );

  int _activeCount(List<Map<String, dynamic>> rows) =>
      rows.where((row) => row['is_active'] != false).length;

  String? _cashOrBankMethod(
    List<Map<String, dynamic>> accounts,
    Map<String, dynamic> account,
  ) {
    if (account['account_type'] != 'CURRENT_ASSET' ||
        account['is_active'] == false) {
      return null;
    }
    final accountsById = {
      for (final row in accounts)
        if (row['id'] is String) row['id'] as String: row,
    };
    final visited = <String>{};
    Map<String, dynamic>? current = account;
    while (current != null) {
      final id = current['id'];
      if (id is! String || !visited.add(id) || current['is_active'] == false) {
        return null;
      }
      if (current['account_type'] == 'CURRENT_ASSET') {
        if (current['account_code'] == '1000') return 'CASH';
        if (current['account_code'] == '1100') return 'BANK_TRANSFER';
      }
      final parentId = current['parent_id'];
      current = parentId is String ? accountsById[parentId] : null;
    }
    return null;
  }

  Map<String, dynamic>? _findById(List<Map<String, dynamic>> rows, Object? id) {
    for (final row in rows) {
      if (row['id'] == id) return row;
    }
    return null;
  }

  String _text(Map<String, dynamic> row, String key) {
    final value = row[key];
    return value == null || value.toString().isEmpty ? '—' : value.toString();
  }

  String _amount(Object? value) => _decimal(value).toString();

  String _unitFactorAmount(Object? value) {
    final text = switch (value) {
      null => '0',
      final num number => number.toString(),
      _ => value.toString(),
    };
    return FixedDecimal.parse(text, scale: 6, precision: 18).toString();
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
}
