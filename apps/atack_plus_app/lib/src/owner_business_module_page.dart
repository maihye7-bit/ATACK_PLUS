import 'package:atack_plus/l10n/app_localizations.dart';
import 'package:atack_plus/src/app_design_system.dart';
import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/display_format.dart';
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

String _productUnitLabel(BuildContext context, String unitId) {
  final label = switch (unitId) {
    'pcs' => AppLocalizations.of(context).businessPiece,
    'g' => AppLocalizations.of(context).businessGram,
    'kg' => AppLocalizations.of(context).businessKilogram,
    'liter' => AppLocalizations.of(context).businessLiter,
    'box' => AppLocalizations.of(context).businessBox,
    'carton' => AppLocalizations.of(context).businessCarton,
    _ => unitId,
  };
  return '$label ($unitId)';
}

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
          title: Text(AppLocalizations.of(context).businessPriceChange),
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
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessPrice),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    AppLocalizations.of(context).businessPriceDialogNote,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: Text(AppLocalizations.of(context).businessCancel),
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
                          AppLocalizations.of(context).businessPriceSaved,
                        );
                      } on FormatException catch (error) {
                        _showMessage(error.message);
                        setDialogState(() => saving = false);
                      } on ArgumentError catch (error) {
                        _showMessage(
                          error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount,
                        );
                        setDialogState(() => saving = false);
                      }
                    },
              child: Text(saving ? AppLocalizations.of(context).businessSaving : AppLocalizations.of(context).businessSave),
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
    OwnerBusinessModule.products => AppLocalizations.of(context).businessProducts,
    OwnerBusinessModule.inventory => AppLocalizations.of(context).businessInventory,
    OwnerBusinessModule.customers => AppLocalizations.of(context).businessCustomersDebts,
    OwnerBusinessModule.purchases => AppLocalizations.of(context).businessSuppliersPurchases,
    OwnerBusinessModule.finance => AppLocalizations.of(context).businessExpensesRevenue,
    OwnerBusinessModule.reports => AppLocalizations.of(context).businessAccountingReports,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: FutureBuilder<OwnerModuleSnapshot>(
        future: _snapshot,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(AppLocalizations.of(context).businessNoData),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => setState(() {
                      _snapshot = _loadSnapshot();
                    }),
                    child: Text(AppLocalizations.of(context).businessRetry),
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
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Text(AppLocalizations.of(context).businessLocalRecords),
              if (widget.module == OwnerBusinessModule.finance ||
                  widget.module == OwnerBusinessModule.inventory)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(AppLocalizations.of(context).businessSyncNotice),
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
    );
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
    final l10n = AppLocalizations.of(context);
    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.businessPendingOperations),
          ...visibleOperations.map(
            (operation) => Card(
              child: ListTile(
                leading: Icon(switch (operation.status) {
                  'CONFLICT' || 'FAILED' => Icons.warning_amber_outlined,
                  _ => Icons.cloud_upload_outlined,
                }),
                title: Text(_operationLabel(operation.operationType)),
                subtitle: Text(switch (operation.status) {
                  'CONFLICT' => l10n.businessOperationConflict,
                  'FAILED' => l10n.businessOperationFailed,
                  _ => l10n.businessOperationPending,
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
          label: Text(AppLocalizations.of(context).businessAddSupplier),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _createPurchase(records),
          icon: const Icon(Icons.add_shopping_cart),
          label: Text(AppLocalizations.of(context).businessRecordPurchase),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _receivePurchase(records),
          icon: const Icon(Icons.inventory_2_outlined),
          label: Text(AppLocalizations.of(context).businessPartialReceive),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _recordSupplierPayment(records),
          icon: const Icon(Icons.payments_outlined),
          label: Text(AppLocalizations.of(context).businessRecordSupplierPayment),
        ),
      ],
      OwnerBusinessModule.customers => [
        FilledButton.icon(
          onPressed: _createCustomer,
          icon: const Icon(Icons.person_add_alt_1_outlined),
          label: Text(AppLocalizations.of(context).businessAddCustomer),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _recordCustomerPayment(records),
          icon: const Icon(Icons.payments_outlined),
          label: Text(AppLocalizations.of(context).businessRecordPayment),
        ),
      ],
      OwnerBusinessModule.finance => [
        FilledButton.icon(
          onPressed: () => _recordExpense(records),
          icon: const Icon(Icons.money_off_csred_outlined),
          label: Text(AppLocalizations.of(context).businessRecordExpense),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _recordRevenue(records),
          icon: const Icon(Icons.add_circle_outline),
          label: Text(AppLocalizations.of(context).businessRecordRevenue),
        ),
      ],
      OwnerBusinessModule.inventory => [
        FilledButton.icon(
          onPressed: () => _adjustStock(records),
          icon: const Icon(Icons.tune),
          label: Text(AppLocalizations.of(context).businessStockAdjustmentOffline),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _createStockTransfer(records),
          icon: const Icon(Icons.swap_horiz),
          label: Text(AppLocalizations.of(context).businessCreateTransfer),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _createInventoryCount(records),
          icon: const Icon(Icons.fact_check_outlined),
          label: Text(AppLocalizations.of(context).businessStartInventory),
        ),
      ],
      OwnerBusinessModule.products => [
        FilledButton.icon(
          onPressed: _createProduct,
          icon: const Icon(Icons.add_box_outlined),
          label: Text(AppLocalizations.of(context).businessAddProduct),
        ),
        const SizedBox(height: 8),
        Text(AppLocalizations.of(context).businessProductPriceNote),
      ],
      OwnerBusinessModule.reports => [
        Text(AppLocalizations.of(context).businessNoWriteOperation),
      ],
    };
  }

  OwnerOperationQueue _operationQueue() => OwnerOperationQueue(
    store: OfflineStore(widget.database),
    storeId: widget.storeId,
    userId: widget.ownerUserId,
  );

  String _partyFieldLabel(String field) => switch (field) {
    'code' => AppLocalizations.of(context).businessCode,
    'name' => AppLocalizations.of(context).businessName,
    'phone' => AppLocalizations.of(context).businessPhone,
    'address' => AppLocalizations.of(context).businessAddress,
    'city' => AppLocalizations.of(context).businessCity,
    'tax_number' => AppLocalizations.of(context).businessTaxNumber,
    'contact_person' => AppLocalizations.of(context).businessPersonResponsible,
    'payment_terms' => AppLocalizations.of(context).businessPaymentTerms,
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
      throw FormatException(AppLocalizations.of(context).businessNoChanges);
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
              child: Text(AppLocalizations.of(context).businessCancel),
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
                          AppLocalizations.of(context).businessMetadataSaved,
                        );
                      } on ArgumentError catch (error) {
                        _showMessage(
                          error.message?.toString() ?? AppLocalizations.of(context).businessInvalidData,
                        );
                        setDialogState(() => saving = false);
                      } on FormatException catch (error) {
                        _showMessage(error.message);
                        setDialogState(() => saving = false);
                      }
                    },
              child: Text(saving ? AppLocalizations.of(context).businessSaving : AppLocalizations.of(context).businessSave),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createCustomer() => _showPartyEditor(
    title: AppLocalizations.of(context).businessNewCustomer,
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
    title: AppLocalizations.of(context).businessEditCustomer,
    existing: customer,
    fields: const ['code', 'name', 'phone', 'address', 'city', 'tax_number'],
    save: (values) => _operationQueue().updateCustomer(
      existing: customer.cast<String, Object?>(),
      changes: _requiredPartyChanges(values, customer),
    ),
  );

  Future<void> _createSupplier() => _showPartyEditor(
    title: AppLocalizations.of(context).businessNewSupplier,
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
    title: AppLocalizations.of(context).businessEditSupplier,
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
          title: Text(AppLocalizations.of(context).businessNewProduct),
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
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessName),
                  ),
                  TextFormField(
                    key: const Key('product-barcode-field'),
                    initialValue: barcode,
                    textDirection: TextDirection.ltr,
                    onChanged: (value) => barcode = value,
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessBarcode),
                  ),
                  TextFormField(
                    key: const Key('product-description-field'),
                    initialValue: description,
                    onChanged: (value) => description = value,
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessDescription),
                  ),
                  TextFormField(
                    key: const Key('product-sale-price-field'),
                    initialValue: salePrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (value) => salePrice = value,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).businessBasePrice,
                      helperText:
                          AppLocalizations.of(context).businessEnterPrice,
                    ),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: primaryUnitId,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).businessBaseUnit,
                    ),
                    items: [
                      DropdownMenuItem(value: 'pcs', child: Text(_productUnitLabel(context, 'pcs'))),
                      DropdownMenuItem(value: 'g', child: Text(_productUnitLabel(context, 'g'))),
                      DropdownMenuItem(value: 'kg', child: Text(_productUnitLabel(context, 'kg'))),
                      DropdownMenuItem(
                        value: 'liter',
                        child: Text(_productUnitLabel(context, 'liter')),
                      ),
                      DropdownMenuItem(
                        value: 'box',
                        child: Text(_productUnitLabel(context, 'box')),
                      ),
                      DropdownMenuItem(
                        value: 'carton',
                        child: Text(_productUnitLabel(context, 'carton')),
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
              child: Text(AppLocalizations.of(context).businessCancel),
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
                          AppLocalizations.of(context).businessProductSaved,
                        );
                      } on FormatException catch (error) {
                        _showMessage(error.message);
                        setDialogState(() => saving = false);
                      } on ArgumentError catch (error) {
                        _showMessage(
                          error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount,
                        );
                        if (dialogContext.mounted) {
                          setDialogState(() => saving = false);
                        }
                      } catch (error) {
                        _showMessage(AppLocalizations.of(context).businessSaveError(error.toString()));
                        if (dialogContext.mounted) {
                          setDialogState(() => saving = false);
                        }
                      }
                    },
              child: Text(saving ? AppLocalizations.of(context).businessSaving : AppLocalizations.of(context).businessSave),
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
    const availableUnitIds = <String>[
      'pcs',
      'g',
      'kg',
      'liter',
      'box',
      'carton',
    ];
    final availableUnits = availableUnitIds
        .where(
          (unitId) =>
              unitId != primaryUnitId &&
              !configuredUnits.any((unit) => unit['unit_id'] == unitId),
        )
        .toList();
    await showDialog<void>(
      context: context,
      builder: (managerContext) => AlertDialog(
        title: Text(AppLocalizations.of(context).businessUnits(_text(product, 'name'))),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (configuredUnits.isEmpty)
                  Text(AppLocalizations.of(context).businessNoUnits),
                ...configuredUnits.map(
                  (unit) => ListTile(
                    title: Text(
                      _productUnitLabel(context, unit['unit_id']?.toString() ?? ''),
                    ),
                    subtitle: Text(
                      AppLocalizations.of(context).businessUnitConversionDisplay(
                        _unitFactorAmount(unit['conversion_factor']),
                        _money(unit['sale_price'] ?? product['default_sale_price']),
                        unit['purchase_price'] == null
                            ? '—'
                            : _money(unit['purchase_price']),
                      ),
                    ),
                    trailing: IconButton(
                      tooltip: AppLocalizations.of(context).businessEditUnitTooltip,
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
                    label: Text(AppLocalizations.of(context).businessAddUnit),
                  ),
                Text(
                  AppLocalizations.of(context).businessUnitsAndPricesPending,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(managerContext),
            child: Text(AppLocalizations.of(context).businessClose),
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
            title: Text(existing == null ? AppLocalizations.of(context).businessAddUnit : 'تعديل الوحدة'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (existing == null)
                    DropdownButtonFormField<String>(
                      initialValue: selectedUnitId,
                      decoration: InputDecoration(labelText: AppLocalizations.of(context).businessUnit),
                      items: availableUnitIds
                          .map(
                            (unitId) => DropdownMenuItem(
                              value: unitId,
                              child: Text(_productUnitLabel(context, unitId)),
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
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).businessUnitFactor,
                    ),
                  ),
                  TextField(
                    controller: salePrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText:
                          AppLocalizations.of(context).businessSalePrice,
                    ),
                  ),
                  TextField(
                    controller: purchasePrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).businessOptionalPurchasePrice,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: Text(AppLocalizations.of(context).businessCancel),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final unitId = selectedUnitId;
                        if (unitId == null) {
                          _showMessage(AppLocalizations.of(context).businessSelectValidUnit);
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
                            AppLocalizations.of(context).businessUnitSaved,
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount,
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? AppLocalizations.of(context).businessSaving : AppLocalizations.of(context).businessSave),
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
            title: Text(AppLocalizations.of(context).businessEditProduct),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: InputDecoration(labelText: AppLocalizations.of(context).businessName),
                ),
                TextField(
                                     controller: barcode,
                   textDirection: TextDirection.ltr,
                   decoration: InputDecoration(labelText: AppLocalizations.of(context).businessBarcode),
                ),
                TextField(
                  controller: description,
                  decoration: InputDecoration(labelText: AppLocalizations.of(context).businessDescription),
                ),
                Text(
                  AppLocalizations.of(context).businessPriceOutOfRange,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: Text(AppLocalizations.of(context).businessCancel),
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
                            AppLocalizations.of(context).businessMetadataUpdated,
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount,
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? AppLocalizations.of(context).businessSaving : AppLocalizations.of(context).businessSave),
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
      _showMessage(AppLocalizations.of(context).businessSelectSupplierProductWarehouse);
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
            title: Text(AppLocalizations.of(context).businessNewPurchase),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: supplierId,
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessSupplier),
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
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessProduct),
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
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessWarehouse),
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
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessQuantity),
                  ),
                  TextField(
                    controller: unitPrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessUnitPrice),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: Text(AppLocalizations.of(context).businessCancel),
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
                          _showMessage(AppLocalizations.of(context).businessIncompleteSupplierProduct);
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
                          _showMessage(AppLocalizations.of(context).businessPurchaseSaved);
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount,
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? AppLocalizations.of(context).businessSaving : AppLocalizations.of(context).businessSave),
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
      _showMessage(AppLocalizations.of(context).businessSelectCustomer);
      return;
    }
    await _recordPaymentDialog(
      customers,
      AppLocalizations.of(context).businessCustomer,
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
      _showMessage(AppLocalizations.of(context).businessSelectSupplier);
      return;
    }
    await _recordPaymentDialog(
      suppliers,
      AppLocalizations.of(context).businessSupplier,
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
        AppLocalizations.of(context).businessSyncExpenseFirst,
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
            title: Text(AppLocalizations.of(context).businessNewExpense),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: expenseAccountId,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).businessExpenseAccount,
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
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessCategory),
                  ),
                  TextField(
                    controller: description,
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessDescription),
                  ),
                  TextField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessAmount),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: paymentAccountId,
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessPaymentAccount),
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
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).businessReceiptNumber,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: Text(AppLocalizations.of(context).businessCancel),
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
                            throw FormatException(
                              AppLocalizations.of(context).businessPaymentAccountInvalid,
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
                            AppLocalizations.of(context).businessExpenseSaved,
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount,
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? AppLocalizations.of(context).businessSaving : AppLocalizations.of(context).businessSave),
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
        AppLocalizations.of(context).businessSyncFirst,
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
            title: Text(AppLocalizations.of(context).businessNewRevenue),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: revenueAccountId,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).businessRevenueAccount,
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
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessCategory),
                  ),
                  TextField(
                    controller: description,
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessDescription),
                  ),
                  TextField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessAmount),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: paymentAccountId,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).businessCollectionAccount,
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
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).businessRevenueSourceOptional,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: Text(AppLocalizations.of(context).businessCancel),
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
                            throw FormatException(
                              AppLocalizations.of(context).businessCollectionAccountInvalid,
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
                            AppLocalizations.of(context).businessRevenueSaved,
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount,
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? AppLocalizations.of(context).businessSaving : AppLocalizations.of(context).businessSave),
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
            title: Text(AppLocalizations.of(context).businessPaymentTitle(entityLabel)),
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
                  decoration: InputDecoration(labelText: AppLocalizations.of(context).businessAmount),
                ),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: InputDecoration(labelText: AppLocalizations.of(context).businessPaymentMethod),
                  items: [
                    DropdownMenuItem(value: 'CASH', child: Text(AppLocalizations.of(context).businessCash)),
                                          DropdownMenuItem(value: 'CARD', child: Text(AppLocalizations.of(context).businessCard)),
                    DropdownMenuItem(
                      value: 'BANK_TRANSFER',
                      child: Text(AppLocalizations.of(context).businessBankTransfer),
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
                child: Text(AppLocalizations.of(context).businessCancel),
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
                          _showMessage(AppLocalizations.of(context).businessPaymentSaved);
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount,
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? AppLocalizations.of(context).businessSaving : AppLocalizations.of(context).businessSave),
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
      _showMessage(AppLocalizations.of(context).businessSelectUnreceivedPurchase);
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
              title: Text(AppLocalizations.of(context).businessPartialReceive),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: purchaseId,
                      decoration: InputDecoration(labelText: AppLocalizations.of(context).businessPurchase),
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
                      decoration: InputDecoration(
                        labelText: AppLocalizations.of(context).businessPurchaseItem,
                      ),
                      items: purchasableItems
                          .map(
                            (row) => DropdownMenuItem(
                              value: row['id']?.toString(),
                              child: Text(
                                '${_text(row, 'product_id')} · ' +
                                    AppLocalizations.of(context).businessRemainingAmount(
                                      _amount(
                                        _decimal(row['quantity']) -
                                            _decimal(row['received_quantity']) -
                                            _decimal(row['closed_quantity']),
                                      ),
                                    ),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setDialogState(() => purchaseItemId = value),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: locationId,
                      decoration: InputDecoration(
                        labelText: AppLocalizations.of(context).businessReceivingWarehouse,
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
                      decoration: InputDecoration(
                        labelText: AppLocalizations.of(context).businessReceivedQuantityNow,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(dialogContext),
                  child: Text(AppLocalizations.of(context).businessCancel),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          if (purchaseId == null ||
                              purchaseItemId == null ||
                              locationId == null) {
                            _showMessage(AppLocalizations.of(context).businessSelectTransfer);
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
                              AppLocalizations.of(context).businessReceiveNoStock,
                            );
                          } on FormatException catch (error) {
                            _showMessage(error.message);
                            setDialogState(() => saving = false);
                          } on ArgumentError catch (error) {
                            _showMessage(
                              error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount,
                            );
                            setDialogState(() => saving = false);
                          }
                        },
                  child: Text(saving ? AppLocalizations.of(context).businessSaving : AppLocalizations.of(context).businessSave),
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
      _showMessage(AppLocalizations.of(context).businessSelectProduct);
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
            title: Text(AppLocalizations.of(context).businessNewTransfer),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: productId,
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessProduct),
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
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).businessSourceWarehouse,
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
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).businessDestWarehouse,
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
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessQuantity),
                  ),
                  TextField(
                    controller: reason,
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessReason),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: Text(AppLocalizations.of(context).businessCancel),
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
                          _showMessage(AppLocalizations.of(context).businessIncompleteTransfer);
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
                            AppLocalizations.of(context).businessTransferSaved,
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount,
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? AppLocalizations.of(context).businessSaving : AppLocalizations.of(context).businessSave),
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
      _showMessage(AppLocalizations.of(context).businessNoReceivableItems);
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
            title: Text(AppLocalizations.of(context).businessReceiveTransfer),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: itemId,
                                      decoration: InputDecoration(labelText: AppLocalizations.of(context).businessTransferItem),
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
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context).businessReceivedQuantity,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: Text(AppLocalizations.of(context).businessCancel),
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
                            AppLocalizations.of(context).businessReceiveSaved,
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount,
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? AppLocalizations.of(context).businessSaving : AppLocalizations.of(context).businessSave),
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
      _showMessage(AppLocalizations.of(context).businessSelectWarehouse);
      return;
    }
    if (products.isEmpty) {
      _showMessage(AppLocalizations.of(context).businessSelectActiveProduct);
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
            title: Text(AppLocalizations.of(context).businessStartStockInventory),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: locationId,
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessWarehouse),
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
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessInventoryScope),
                    items: [
                      DropdownMenuItem(value: 'FULL', child: Text(AppLocalizations.of(context).businessFullInventory)),
                      DropdownMenuItem(
                        value: 'PARTIAL',
                        child: Text(AppLocalizations.of(context).businessPartialInventoryLabel),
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
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(AppLocalizations.of(context).businessPartialInventory),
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
                    decoration: InputDecoration(labelText: AppLocalizations.of(context).businessInventoryReason),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: Text(AppLocalizations.of(context).businessCancel),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (locationId == null) return;
                        if (countMode == 'PARTIAL' &&
                            selectedProductIds.isEmpty) {
                          _showMessage(
                            AppLocalizations.of(context).businessSelectAtLeastOne,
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
                            AppLocalizations.of(context).businessInventorySaved,
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount,
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? AppLocalizations.of(context).businessSaving : AppLocalizations.of(context).businessSave),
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
              AppLocalizations.of(context).businessCountTitle(
                product == null ? _text(item, 'product_id') : _text(product, 'name'),
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: quantity,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context).businessCountedQuantity,
                  ),
                ),
                TextField(
                  controller: reason,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context).businessReasonForDiff,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: Text(AppLocalizations.of(context).businessCancel),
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
                            AppLocalizations.of(context).businessCountSaved,
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount,
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? AppLocalizations.of(context).businessSaving : AppLocalizations.of(context).businessSave),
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
      _showMessage(AppLocalizations.of(context).businessSelectProductWarehouse);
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
            title: Text(AppLocalizations.of(context).businessStockAdjustment),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: productId,
                  decoration: InputDecoration(labelText: AppLocalizations.of(context).businessProduct),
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
                  decoration: InputDecoration(labelText: AppLocalizations.of(context).businessWarehouse),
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
                                      decoration: InputDecoration(labelText: AppLocalizations.of(context).businessAdjustmentType),
                  items: [
                    DropdownMenuItem(value: 'INCREASE', child: Text(AppLocalizations.of(context).businessIncrease)),
                    DropdownMenuItem(value: 'DECREASE', child: Text(AppLocalizations.of(context).businessDecrease)),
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
                  decoration: InputDecoration(labelText: AppLocalizations.of(context).businessQuantity),
                ),
                TextField(
                  controller: reason,
                  decoration: InputDecoration(labelText: AppLocalizations.of(context).businessReason),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: Text(AppLocalizations.of(context).businessCancel),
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
                          _showMessage(AppLocalizations.of(context).businessIncompleteProductWarehouse);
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
                            AppLocalizations.of(context).businessAdjustmentSaved,
                          );
                        } on FormatException catch (error) {
                          _showMessage(error.message);
                          setDialogState(() => saving = false);
                        } on ArgumentError catch (error) {
                          _showMessage(
                            error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount,
                          );
                          setDialogState(() => saving = false);
                        }
                      },
                child: Text(saving ? AppLocalizations.of(context).businessSaving : AppLocalizations.of(context).businessSave),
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
      _summary(AppLocalizations.of(context).businessActiveProducts, _activeCount(products).toString()),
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
        final l10n = AppLocalizations.of(context);
        return Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: Text(
                    _text(product, 'name'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      _productMeta(
                        l10n.businessBarcode,
                        _text(product, 'barcode'),
                      ),
                      _productMeta(
                        l10n.businessCategory,
                        category == null ? '—' : _text(category, 'name'),
                      ),
                      _productMeta(
                        l10n.businessPrice,
                        _money(product['default_sale_price']),
                      ),
                      _productMeta(l10n.businessStock, quantity),
                    ],
                  ),
                ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Wrap(
                    children: [
                      IconButton(
                        tooltip: l10n.businessPriceChange,
                        onPressed: () => _updateProductBasePrice(product),
                        icon: const Icon(Icons.sell_outlined),
                      ),
                      IconButton(
                        tooltip: l10n.businessModulesTitle,
                        onPressed: () =>
                            _manageProductUnits(product, configuredUnits),
                        icon: const Icon(Icons.straighten),
                      ),
                      IconButton(
                        tooltip: l10n.businessEditMetadata,
                        onPressed: () => _editProduct(product),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    ],
                  ),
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
    final locations = records['locations']!;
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
      _summary(AppLocalizations.of(context).businessItemsWithBalance, productsWithBalance.length.toString()),
      _summary(AppLocalizations.of(context).businessStockAlerts, unacknowledgedAlerts.toString()),
      _summary(AppLocalizations.of(context).businessStockMovements, movements.length.toString()),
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
              AppLocalizations.of(context).businessStockLocationSubtitle(
                _locationName(locations, row['location_id']),
                formatDisplayDecimal(available),
                formatDisplayDecimal(reserved),
              ),
            ),
          ),
        );
      }),
      if (alerts.isNotEmpty)
        Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text(AppLocalizations.of(context).businessAlertsRequireAttention),
        ),
      ...alerts.map(
        (alert) => Card(
          child: ListTile(
            leading: const Icon(Icons.warning_amber_outlined),
            title: Text(_text(alert, 'message')),
            subtitle: Text(
              AppLocalizations.of(context).businessAlertSubtitle(
                _alertTypeLabel(_text(alert, 'alert_type')),
                _amount(alert['current_quantity']),
                _amount(alert['threshold']),
              ),
            ),
          ),
        ),
      ),
      if (transfers.isNotEmpty) const SizedBox(height: 12),
      if (transfers.isNotEmpty) Text(AppLocalizations.of(context).businessTransfers),
      ...transfers.map(
        (transfer) =>
            _buildTransferCard(transfer, transferItems, products, locations),
      ),
      if (countSessions.isNotEmpty) const SizedBox(height: 12),
      if (countSessions.isNotEmpty) Text(AppLocalizations.of(context).businessInventorySessions),
      ...countSessions.map(
        (session) => _buildCountCard(session, countItems, products, locations),
      ),
    ];
  }

  Widget _buildTransferCard(
    Map<String, dynamic> transfer,
    List<Map<String, dynamic>> transferItems,
    List<Map<String, dynamic>> products,
    List<Map<String, dynamic>> locations,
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
            AppLocalizations.of(context).businessTransferSynced,
          ),
          child: Text(AppLocalizations.of(context).businessSend),
        ),
      );
    } else if (status == 'IN_TRANSIT' || status == 'PARTIALLY_RECEIVED') {
      actions.add(
        TextButton(
          onPressed: () => _receiveStockTransfer(transfer, items, products),
          child: Text(AppLocalizations.of(context).businessReceive),
        ),
      );
      actions.add(
        TextButton(
          onPressed: () => _queueTransferAction(
            _operationQueue().cancelStockTransfer(transferId!),
            AppLocalizations.of(context).businessTransferCancelled,
          ),
          child: Text(AppLocalizations.of(context).businessCancelTransfer),
        ),
      );
    }
    return Card(
      child: ListTile(
        title: Text(_text(transfer, 'transfer_number')),
        subtitle: Text(
          '${_locationName(locations, transfer['source_location_id'])} ← '
          '${_locationName(locations, transfer['destination_location_id'])} · ${_statusLabel(status)}',
        ),
        trailing: actions.isEmpty ? null : Wrap(spacing: 4, children: actions),
      ),
    );
  }

  Widget _buildCountCard(
    Map<String, dynamic> session,
    List<Map<String, dynamic>> countItems,
    List<Map<String, dynamic>> products,
    List<Map<String, dynamic>> locations,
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
              AppLocalizations.of(context).businessCountTitle(
                product == null ? _text(item, 'product_id') : _text(product, 'name'),
              ),
            ),
          );
        }),
      );
      actions.add(
        TextButton(
          onPressed: () => _queueCountAction(
            _operationQueue().submitInventoryCount(sessionId!),
            AppLocalizations.of(context).businessInventorySynced,
          ),
          child: Text(AppLocalizations.of(context).businessSendForReview),
        ),
      );
    } else if (status == 'SUBMITTED') {
      actions.add(
        TextButton(
          onPressed: () => _queueCountAction(
            _operationQueue().approveInventoryCount(sessionId!),
            AppLocalizations.of(context).businessInventoryApproved,
          ),
          child: Text(AppLocalizations.of(context).businessApprove),
        ),
      );
    }
    if (status == 'COUNTING' || status == 'SUBMITTED') {
      actions.add(
        TextButton(
          onPressed: () => _queueCountAction(
            _operationQueue().cancelInventoryCount(sessionId!),
            AppLocalizations.of(context).businessInventoryCancelled,
          ),
          child: Text(AppLocalizations.of(context).businessCancelInventory),
        ),
      );
    }
    return Card(
      child: Column(
        children: [
          ListTile(
            title: Text(_text(session, 'count_number')),
            subtitle: Text(
              '${_locationName(locations, session['location_id'])} · '
              '${_countModeLabel(_text(session, 'count_mode'))} · ${_statusLabel(status)}',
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
      _showMessage(error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount);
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
      _showMessage(error.message?.toString() ?? AppLocalizations.of(context).businessInvalidAmount);
    }
  }

  Widget _accountSearchField() => TextField(
    key: const Key('owner-account-search'),
    decoration: InputDecoration(
      prefixIcon: Icon(Icons.search),
      labelText: AppLocalizations.of(context).businessSearchByNamePhoneCode,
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
        title: Text(
          AppLocalizations.of(context).businessAccountStatement(
            accountType,
            accountName,
          ),
        ),
        content: SizedBox(
          width: 640,
          height: 420,
          child: orderedEntries.isEmpty
              ? Center(
                  child: Text(AppLocalizations.of(context).businessNoAccountMovements),
                )
              : ListView.separated(
                  itemCount: orderedEntries.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final entry = orderedEntries[index];
                    final balance = entry['balance'];
                    return ListTile(
                      title: Text(_entryTypeLabel(_text(entry, 'type'))),
                      subtitle: Text(
                        '${_text(entry, 'description')}\n'
                        '${formatLtrIdentifier(formatDisplayDateTime(entry['created_at']))} · ' +
                        AppLocalizations.of(context).businessReferenceLabel(
                          _text(entry, 'reference_id'),
                        ),
                      ),
                      isThreeLine: true,
                      trailing: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                                                     Text(_money(entry['amount'])),
                          Text(
                            balance == null
                                ? AppLocalizations.of(context).businessBalanceEmpty
                                : AppLocalizations.of(context).businessBalanceLabel(
                                                                         _money(balance),
                                  ),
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
            child: Text(AppLocalizations.of(context).businessClose),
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
      _summary(AppLocalizations.of(context).businessActiveCustomers, _activeCount(allCustomers).toString()),
      _summary(AppLocalizations.of(context).businessPaymentsRecorded, payments.length.toString()),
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
              AppLocalizations.of(context).businessCustomerSubtitle(
                formatLtrIdentifier(_text(customer, 'phone')),
                _money(customer['current_debt']),
                _money(customer['credit_balance']),
              ),
            ),
            trailing: Wrap(
              children: [
                IconButton(
                  key: Key('customer-statement-$customerId'),
                  tooltip: AppLocalizations.of(context).businessCustomerStatement,
                  onPressed: () => _showAccountStatement(
                    accountName: _text(customer, 'name'),
                    accountType: AppLocalizations.of(context).businessCustomer,
                    entries: statement,
                  ),
                  icon: const Icon(Icons.receipt_long_outlined),
                ),
                IconButton(
                  key: Key('customer-edit-$customerId'),
                  tooltip: AppLocalizations.of(context).businessEditCustomer,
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
      _summary(AppLocalizations.of(context).businessActiveSuppliers, _activeCount(allSuppliers).toString()),
      _summary(
        AppLocalizations.of(context).businessUnreceivedPurchases,
        purchases.where((row) => row['deleted_at'] == null).length.toString(),
      ),
      _summary(AppLocalizations.of(context).businessSupplierPayments, supplierPayments.length.toString()),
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
              AppLocalizations.of(context).businessPurchaseSummary(
                supplier == null ? '—' : _text(supplier, 'name'),
                                 _money(purchase['total_amount']),
                 _money(purchase['remaining_amount']),
                _statusLabel(_text(purchase, 'status')),
              ),
            ),
            children: [
              if (lines.isEmpty)
                ListTile(
                  title: Text(AppLocalizations.of(context).businessNoPurchaseDetails),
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
                    AppLocalizations.of(context).businessPurchaseLineSummary(
                      _amount(line['quantity']),
                      _sum(relatedLineReceipts.map((row) => row['accepted_quantity'])),
                      _sum(relatedLineReceipts.map((row) => row['rejected_quantity'])),
                      _sum(relatedLineClosures.map((row) => row['quantity'])),
                    ),
                  ),
                );
              }),
              if (purchaseReceipts.isNotEmpty)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: Text(
                    AppLocalizations.of(context).businessReceiptsTitle(
                      purchaseReceipts.length.toString(),
                    ),
                  ),
                  subtitle: Text(
                    AppLocalizations.of(context).businessReceiptSummary(
                      _sum(relatedReceiptItems.map((row) => row['accepted_quantity'])),
                      _sum(relatedReceiptItems.map((row) => row['rejected_quantity'])),
                    ),
                  ),
                ),
              if (purchaseClosures.isNotEmpty)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.lock_outline),
                  title: Text(
                    AppLocalizations.of(context).businessClosuresTitle(
                      purchaseClosures.length.toString(),
                    ),
                  ),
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
                  title: Text(
                    AppLocalizations.of(context).businessAmendmentsTitle(
                      purchaseAmendments.length.toString(),
                    ),
                  ),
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
                  title: Text(
                    AppLocalizations.of(context).businessPurchaseReturnsTitle(
                      purchaseReturns.length.toString(),
                    ),
                  ),
                  subtitle: Text(
                    AppLocalizations.of(context).businessReturnsTotal(
                      _sum(relatedReturnItems.map((row) => row['line_total'])),
                    ),
                  ),
                ),
            ],
          ),
        );
      }),
      if (suppliers.isNotEmpty)
        Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text(AppLocalizations.of(context).businessSuppliersBalances),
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
              AppLocalizations.of(context).businessSupplierSubtitle(
                formatLtrIdentifier(_text(supplier, 'phone')),
                                 _money(supplier['current_debt']),
              ),
            ),
            trailing: Wrap(
              children: [
                IconButton(
                  key: Key('supplier-statement-${supplierId ?? ''}'),
                  tooltip: AppLocalizations.of(context).businessSupplierStatement,
                  onPressed: () => _showAccountStatement(
                    accountName: _text(supplier, 'name'),
                    accountType: AppLocalizations.of(context).businessSupplier,
                    entries: statement,
                  ),
                  icon: const Icon(Icons.receipt_long_outlined),
                ),
                IconButton(
                  key: Key('supplier-edit-${supplierId ?? ''}'),
                  tooltip: AppLocalizations.of(context).businessEditSupplier,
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
      _summary(AppLocalizations.of(context).businessSummaryExpenses, _sum(expenses.map((row) => row['amount']))),
      _summary(AppLocalizations.of(context).businessSummaryOtherRevenue, _sum(revenues.map((row) => row['amount']))),
      _summary(
        AppLocalizations.of(context).businessAccounting,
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
              '${_money(expense['amount'])}',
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
              '${_money(revenue['amount'])}',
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
    final salesTotal = _sum(sales.map((row) => row['total_amount']));
    final returnsTotal = _sum(returns.map((row) => row['total_amount']));
    final purchasesTotal = _sum(purchases.map((row) => row['total_amount']));
    final expensesTotal = _sum(expenses.map((row) => row['amount']));
    final otherRevenueTotal = _sum(otherRevenues.map((row) => row['amount']));
    return [
      Card(
        child: Column(
          children: [
            _reportRow(
              AppLocalizations.of(context).businessSummarySales,
              sales.length.toString(),
              '${salesTotal} ${AppLocalizations.of(context).currencySymbol}',
            ),
            const Divider(height: 1),
            _reportRow(
              AppLocalizations.of(context).businessSummarySalesReturns,
              returns.length.toString(),
              '${returnsTotal} ${AppLocalizations.of(context).currencySymbol}',
            ),
            const Divider(height: 1),
            _reportRow(
              AppLocalizations.of(context).businessSummaryPurchases,
              purchases.length.toString(),
              '${purchasesTotal} ${AppLocalizations.of(context).currencySymbol}',
            ),
            const Divider(height: 1),
            _reportRow(
              AppLocalizations.of(context).businessExpenses,
              expenses.length.toString(),
              '${expensesTotal} ${AppLocalizations.of(context).currencySymbol}',
            ),
            const Divider(height: 1),
            _reportRow(
              AppLocalizations.of(context).businessOtherRevenue,
              otherRevenues.length.toString(),
              '${otherRevenueTotal} ${AppLocalizations.of(context).currencySymbol}',
            ),
          ],
        ),
      ),
      Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text(
          AppLocalizations.of(context).businessLocalSummaryNote,
        ),
      ),
    ];
  }

  Widget _summary(String title, String value) => Card(
    child: ListTile(
      title: Text(title, overflow: TextOverflow.ellipsis),
      trailing: Text(value, overflow: TextOverflow.ellipsis),
    ),
  );

  Widget _reportRow(String title, String count, String value) => ListTile(
    title: Text(title, overflow: TextOverflow.ellipsis),
    subtitle: Text(count),
    trailing: Text(value, overflow: TextOverflow.ellipsis),
  );

  Widget _emptyState() => Card(
    child: Padding(
      padding: EdgeInsets.all(16),
      child: Text(AppLocalizations.of(context).businessNoLocalRecords),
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

  String _amount(Object? value) =>
      formatDisplayDecimal(_decimal(value));

  String _money(Object? value) =>
      '${_amount(value)} ${AppLocalizations.of(context).currencySymbol}';

  String _unitFactorAmount(Object? value) {
    final text = switch (value) {
      null => '0',
      final num number => number.toString(),
      _ => value.toString(),
    };
    return formatDisplayDecimal(
      FixedDecimal.parse(text, scale: 6, precision: 18),
    );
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

  String _locationName(
    List<Map<String, dynamic>> locations,
    Object? locationId,
  ) {
    final location = _findById(locations, locationId);
    return location == null ? '—' : _text(location, 'name');
  }

  Widget _productMeta(String label, String value) {
    return Text(
      '$label: $value',
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: AppColors.textSecondary,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  String _statusLabel(String status) {
    final l10n = AppLocalizations.of(context);
    return switch (status) {
      'DRAFT' => l10n.businessStatusDraft,
      'IN_TRANSIT' => l10n.businessStatusInTransit,
      'PARTIALLY_RECEIVED' => l10n.businessStatusPartiallyReceived,
      'RECEIVED' => l10n.businessStatusReceived,
      'CLOSED' => l10n.businessStatusClosed,
      'COUNTING' => l10n.businessStatusCounting,
      'SUBMITTED' => l10n.businessStatusSubmitted,
      'APPROVED' => l10n.businessStatusApproved,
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

  String _countModeLabel(String mode) {
    final l10n = AppLocalizations.of(context);
    return switch (mode) {
      'FULL' => l10n.businessCountModeFull,
      'PARTIAL' => l10n.businessCountModePartial,
      _ => mode,
    };
  }

  String _alertTypeLabel(String type) {
    final l10n = AppLocalizations.of(context);
    return switch (type) {
      'LOW_STOCK' => l10n.businessAlertLowStock,
      _ => type,
    };
  }

  String _entryTypeLabel(String type) {
    final l10n = AppLocalizations.of(context);
    return switch (type) {
      'SALE' => l10n.businessEntryTypeSale,
      'INVOICE' => l10n.businessEntryTypeInvoice,
      'PAYMENT' => l10n.businessEntryTypePayment,
      'PURCHASE' => l10n.businessEntryTypePurchase,
      'RETURN' => l10n.businessEntryTypeReturn,
      _ => type,
    };
  }

  String _operationLabel(SyncOperationType type) {
    final l10n = AppLocalizations.of(context);
    return switch (type) {
      SyncOperationType.productCreate => l10n.businessOperationProductCreate,
      SyncOperationType.productUpdate => l10n.businessOperationProductUpdate,
      SyncOperationType.productPriceUpdate =>
        l10n.businessOperationProductPriceUpdate,
      SyncOperationType.productUnitUpsert =>
        l10n.businessOperationProductUnitUpsert,
      SyncOperationType.supplierCreate => l10n.businessOperationSupplierCreate,
      SyncOperationType.supplierUpdate => l10n.businessOperationSupplierUpdate,
      SyncOperationType.purchaseCreate => l10n.businessOperationPurchaseCreate,
      SyncOperationType.purchaseReceipt =>
        l10n.businessOperationPurchaseReceipt,
      SyncOperationType.purchaseReturn => l10n.businessOperationPurchaseReturn,
      SyncOperationType.purchaseAmendment =>
        l10n.businessOperationPurchaseAmendment,
      SyncOperationType.purchaseCloseRemaining =>
        l10n.businessOperationPurchaseCloseRemaining,
      SyncOperationType.supplierPayment =>
        l10n.businessOperationSupplierPayment,
      SyncOperationType.customerCreate => l10n.businessOperationCustomerCreate,
      SyncOperationType.customerUpdate => l10n.businessOperationCustomerUpdate,
      SyncOperationType.customerPayment =>
        l10n.businessOperationCustomerPayment,
      SyncOperationType.customerReturnSettlement =>
        l10n.businessOperationCustomerReturnSettlement,
      SyncOperationType.expenseCreate => l10n.businessOperationExpenseCreate,
      SyncOperationType.revenueCreate => l10n.businessOperationRevenueCreate,
      SyncOperationType.stockAdjustment =>
        l10n.businessOperationStockAdjustment,
      SyncOperationType.stockTransferCreate =>
        l10n.businessOperationStockTransferCreate,
      SyncOperationType.stockTransferSend =>
        l10n.businessOperationStockTransferSend,
      SyncOperationType.stockTransferReceive =>
        l10n.businessOperationStockTransferReceive,
      SyncOperationType.stockTransferCancel =>
        l10n.businessOperationStockTransferCancel,
      SyncOperationType.inventoryCountCreate =>
        l10n.businessOperationInventoryCountCreate,
      SyncOperationType.inventoryCountRecord =>
        l10n.businessOperationInventoryCountRecord,
      SyncOperationType.inventoryCountSubmit =>
        l10n.businessOperationInventoryCountSubmit,
      SyncOperationType.inventoryCountApprove =>
        l10n.businessOperationInventoryCountApprove,
      SyncOperationType.inventoryCountCancel =>
        l10n.businessOperationInventoryCountCancel,
      _ => l10n.businessOperationOther,
    };
  }
}
