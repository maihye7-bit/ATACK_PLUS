import 'package:atack_plus/src/fixed_decimal.dart';
import 'package:atack_plus/src/offline_store.dart';
import 'package:atack_plus/src/sync_operation_type.dart';
import 'package:uuid/uuid.dart';

class StockTransferLine {
  const StockTransferLine({
    required this.productId,
    required this.unitId,
    required this.quantity,
  });

  final String productId;
  final String unitId;
  final String quantity;
}

class StockTransferReceiptLine {
  const StockTransferReceiptLine({
    required this.transferItemId,
    required this.quantity,
  });

  final String transferItemId;
  final String quantity;
}

class OwnerOperationQueue {
  OwnerOperationQueue({
    required this.store,
    required this.storeId,
    required this.userId,
    this._uuid = const Uuid(),
  });

  final OfflineStore store;
  final String storeId;
  final String userId;
  final Uuid _uuid;

  String _requiredPartyText(String value, String field) {
    final normalized = value.trim();
    if (normalized.isEmpty) {
      throw ArgumentError.value(value, field, 'This field is required');
    }
    return normalized;
  }

  String? _optionalPartyText(String? value) {
    final normalized = value?.trim();
    return normalized == null || normalized.isEmpty ? null : normalized;
  }

  Future<String> createCustomer({
    required String code,
    required String name,
    String? phone,
    String? address,
    String? city,
    String? taxNumber,
  }) async {
    final normalizedCode = _requiredPartyText(code, 'code');
    final normalizedName = _requiredPartyText(name, 'name');
    final existing = await store.records(
      storeId: storeId,
      tableName: 'customers',
    );
    if (existing.any((row) => row['code'] == normalizedCode)) {
      throw ArgumentError.value(
        code,
        'code',
        'Customer code already exists locally',
      );
    }
    final id = _uuid.v4();
    final operationId = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();
    final payload = <String, Object?>{
      'id': id,
      'store_id': storeId,
      'code': normalizedCode,
      'name': normalizedName,
      'phone': _optionalPartyText(phone),
      'address': _optionalPartyText(address),
      'city': _optionalPartyText(city),
      'tax_number': _optionalPartyText(taxNumber),
    };
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.customerCreate,
      entityId: id,
      payload: payload,
      localRecords: <String, List<Map<String, Object?>>>{
        'customers': [
          <String, Object?>{
            ...payload,
            'credit_limit': '0.0000',
            'current_debt': '0.0000',
            'total_sales': '0.0000',
            'credit_balance': '0.0000',
            'is_active': true,
            'created_at': now,
            'updated_at': now,
          },
        ],
      },
    );
    return operationId;
  }

  Future<String> updateCustomer({
    required Map<String, Object?> existing,
    required Map<String, Object?> changes,
  }) async {
    final id = existing['id'];
    if (id is! String || id.isEmpty || existing['store_id'] != storeId) {
      throw ArgumentError('Customer must belong to the current store');
    }
    const editable = {'code', 'name', 'phone', 'address', 'city', 'tax_number'};
    if (changes.isEmpty || changes.keys.any((key) => !editable.contains(key))) {
      throw ArgumentError('Customer update contains unsupported fields');
    }
    final normalized = <String, Object?>{};
    for (final entry in changes.entries) {
      if (entry.key == 'code' || entry.key == 'name') {
        final value = entry.value;
        if (value is! String) throw ArgumentError.value(value, entry.key);
        normalized[entry.key] = _requiredPartyText(value, entry.key);
      } else {
        final value = entry.value;
        if (value != null && value is! String) {
          throw ArgumentError.value(value, entry.key);
        }
        normalized[entry.key] = _optionalPartyText(value as String?);
      }
    }
    if (normalized['code'] case final String code) {
      final rows = await store.records(
        storeId: storeId,
        tableName: 'customers',
      );
      if (rows.any((row) => row['id'] != id && row['code'] == code)) {
        throw ArgumentError.value(
          code,
          'code',
          'Customer code already exists locally',
        );
      }
    }
    final operationId = _uuid.v4();
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.customerUpdate,
      entityId: id,
      payload: <String, Object?>{'id': id, 'store_id': storeId, ...normalized},
      localRecords: <String, List<Map<String, Object?>>>{
        'customers': [
          <String, Object?>{
            ...existing,
            ...normalized,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
        ],
      },
    );
    return operationId;
  }

  Future<String> createSupplier({
    required String code,
    required String name,
    String? phone,
    String? address,
    String? city,
    String? taxNumber,
    String? contactPerson,
    String? paymentTerms,
  }) async {
    final normalizedCode = _requiredPartyText(code, 'code');
    final normalizedName = _requiredPartyText(name, 'name');
    final existing = await store.records(
      storeId: storeId,
      tableName: 'suppliers',
    );
    if (existing.any((row) => row['code'] == normalizedCode)) {
      throw ArgumentError.value(
        code,
        'code',
        'Supplier code already exists locally',
      );
    }
    final id = _uuid.v4();
    final operationId = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();
    final payload = <String, Object?>{
      'id': id,
      'store_id': storeId,
      'code': normalizedCode,
      'name': normalizedName,
      'phone': _optionalPartyText(phone),
      'address': _optionalPartyText(address),
      'city': _optionalPartyText(city),
      'tax_number': _optionalPartyText(taxNumber),
      'contact_person': _optionalPartyText(contactPerson),
      'payment_terms': _optionalPartyText(paymentTerms),
    };
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.supplierCreate,
      entityId: id,
      payload: payload,
      localRecords: <String, List<Map<String, Object?>>>{
        'suppliers': [
          <String, Object?>{
            ...payload,
            'current_debt': '0.0000',
            'credit_balance': '0.0000',
            'is_active': true,
            'created_at': now,
            'updated_at': now,
          },
        ],
      },
    );
    return operationId;
  }

  Future<String> updateSupplier({
    required Map<String, Object?> existing,
    required Map<String, Object?> changes,
  }) async {
    final id = existing['id'];
    if (id is! String || id.isEmpty || existing['store_id'] != storeId) {
      throw ArgumentError('Supplier must belong to the current store');
    }
    const editable = {
      'code',
      'name',
      'phone',
      'address',
      'city',
      'tax_number',
      'contact_person',
      'payment_terms',
    };
    if (changes.isEmpty || changes.keys.any((key) => !editable.contains(key))) {
      throw ArgumentError('Supplier update contains unsupported fields');
    }
    final normalized = <String, Object?>{};
    for (final entry in changes.entries) {
      if (entry.key == 'code' || entry.key == 'name') {
        final value = entry.value;
        if (value is! String) throw ArgumentError.value(value, entry.key);
        normalized[entry.key] = _requiredPartyText(value, entry.key);
      } else {
        final value = entry.value;
        if (value != null && value is! String) {
          throw ArgumentError.value(value, entry.key);
        }
        normalized[entry.key] = _optionalPartyText(value as String?);
      }
    }
    if (normalized['code'] case final String code) {
      final rows = await store.records(
        storeId: storeId,
        tableName: 'suppliers',
      );
      if (rows.any((row) => row['id'] != id && row['code'] == code)) {
        throw ArgumentError.value(
          code,
          'code',
          'Supplier code already exists locally',
        );
      }
    }
    final operationId = _uuid.v4();
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.supplierUpdate,
      entityId: id,
      payload: <String, Object?>{'id': id, 'store_id': storeId, ...normalized},
      localRecords: <String, List<Map<String, Object?>>>{
        'suppliers': [
          <String, Object?>{
            ...existing,
            ...normalized,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
        ],
      },
    );
    return operationId;
  }

  Future<String> createProduct({
    required String name,
    required String primaryUnitId,
    String? barcode,
    String? description,
    String? categoryId,
    String? brandId,
    String? defaultSalePrice,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty || primaryUnitId.trim().isEmpty) {
      throw ArgumentError('Product name and primary unit are required');
    }
    final parsedSalePrice = defaultSalePrice == null
        ? null
        : _nonNegative(defaultSalePrice, 'defaultSalePrice');
    if (parsedSalePrice != null && parsedSalePrice.scaledValue <= 0) {
      throw ArgumentError.value(
        defaultSalePrice,
        'defaultSalePrice',
        'Sale price must be greater than zero',
      );
    }
    final productId = _uuid.v4();
    final operationId = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();
    final payload = <String, Object?>{
      'id': productId,
      'store_id': storeId,
      'name': trimmedName,
      'primary_unit_id': primaryUnitId.trim(),
      'is_active': true,
      'barcode': barcode?.trim(),
      'description': description?.trim(),
      'category_id': categoryId,
      'brand_id': brandId,
    };
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.productCreate,
      entityId: productId,
      payload: payload,
      localRecords: <String, List<Map<String, Object?>>>{
        'products': [
          <String, Object?>{
            ...payload,
            'default_sale_price': '0.0000',
            'status': 'PENDING_SYNC',
            'created_at': now,
          },
        ],
      },
    );
    if (parsedSalePrice != null) {
      await updateProductBasePrice(
        existing: <String, Object?>{
          'id': productId,
          'store_id': storeId,
          'default_sale_price': '0.0000',
        },
        newPrice: parsedSalePrice.toString(),
      );
    }
    return operationId;
  }

  Future<String> updateProduct({
    required Map<String, Object?> existing,
    required Map<String, Object?> changes,
  }) async {
    final productId = existing['id'];
    final rowStoreId = existing['store_id'];
    if (productId is! String || productId.isEmpty || rowStoreId != storeId) {
      throw ArgumentError('Product must belong to the current store');
    }
    const editableFields = {
      'barcode',
      'name',
      'description',
      'category_id',
      'brand_id',
      'minimum_stock',
      'max_stock',
      'weight',
      'length',
      'width',
      'height',
      'expiry_enabled',
      'batch_enabled',
    };
    if (changes.isEmpty ||
        changes.keys.any((key) => !editableFields.contains(key))) {
      throw ArgumentError(
        'Product update contains no editable fields or protected fields',
      );
    }
    if (changes['name'] case final String name when name.trim().isEmpty) {
      throw ArgumentError.value(name, 'name');
    }
    final normalizedChanges = <String, Object?>{
      for (final entry in changes.entries)
        entry.key: entry.value is String
            ? (entry.value as String).trim().isEmpty
                  ? null
                  : (entry.value as String).trim()
            : entry.value,
    };
    if (normalizedChanges['name'] == null) {
      throw ArgumentError.value(changes['name'], 'name');
    }
    final operationId = _uuid.v4();
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.productUpdate,
      entityId: productId,
      payload: <String, Object?>{
        'id': productId,
        'store_id': storeId,
        ...normalizedChanges,
      },
      localRecords: <String, List<Map<String, Object?>>>{
        'products': [
          <String, Object?>{
            ...existing,
            ...normalizedChanges,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
            'local_sync_status': 'PENDING',
          },
        ],
      },
    );
    return operationId;
  }

  Future<String> updateProductBasePrice({
    required Map<String, Object?> existing,
    required String newPrice,
  }) async {
    final productId = existing['id'];
    final rowStoreId = existing['store_id'];
    if (productId is! String || productId.isEmpty || rowStoreId != storeId) {
      throw ArgumentError('Product must belong to the current store');
    }
    final currentPrice = _nonNegative(
      (existing['default_sale_price'] ?? '0').toString(),
      'expectedPrice',
    );
    final parsedPrice = _nonNegative(newPrice, 'newPrice');
    if (currentPrice == parsedPrice) {
      throw ArgumentError.value(newPrice, 'newPrice', 'Price is unchanged');
    }
    final operationId = _uuid.v4();
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.productPriceUpdate,
      entityId: productId,
      payload: <String, Object?>{
        'id': productId,
        'expected_default_sale_price': currentPrice.toString(),
        'default_sale_price': parsedPrice.toString(),
      },
      localRecords: <String, List<Map<String, Object?>>>{
        'products': [
          <String, Object?>{
            ...existing,
            'default_sale_price': parsedPrice.toString(),
            'local_sync_status': 'PENDING',
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
        ],
      },
    );
    return operationId;
  }

  Future<String> upsertProductUnit({
    required Map<String, Object?> product,
    required String unitId,
    required String conversionFactor,
    String? salePrice,
    String? purchasePrice,
    Map<String, Object?>? existing,
  }) async {
    final productId = product['id'];
    if (productId is! String ||
        productId.isEmpty ||
        product['store_id'] != storeId) {
      throw ArgumentError('Product must belong to the current store');
    }
    final unit = unitId.trim();
    if (!const {'pcs', 'g', 'kg', 'liter', 'box', 'carton'}.contains(unit) ||
        unit == product['primary_unit_id']) {
      throw ArgumentError.value(unitId, 'unitId');
    }
    final factor = FixedDecimal.parse(
      conversionFactor,
      scale: 6,
      precision: 18,
    );
    if (factor.scaledValue <= 0) {
      throw ArgumentError.value(
        conversionFactor,
        'conversionFactor',
        'Must be greater than zero',
      );
    }
    final parsedSalePrice = _optionalNonNegative(salePrice, 'salePrice');
    final parsedPurchasePrice = _optionalNonNegative(
      purchasePrice,
      'purchasePrice',
    );
    if (existing != null &&
        (existing['product_id'] != productId ||
            existing['unit_id'] != unit ||
            existing['id'] is! String)) {
      throw ArgumentError('Existing unit must belong to this product');
    }

    final unitIdValue = existing?['id'] as String? ?? _uuid.v4();
    final operationId = _uuid.v4();
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.productUnitUpsert,
      entityId: unitIdValue,
      payload: <String, Object?>{
        'id': unitIdValue,
        'product_id': productId,
        'unit_id': unit,
        'expected_exists': existing != null,
        'expected_conversion_factor': existing?['conversion_factor'],
        'expected_sale_price': existing?['sale_price'],
        'expected_purchase_price': existing?['purchase_price'],
        'conversion_factor': factor.toString(),
        'sale_price': parsedSalePrice?.toString(),
        'purchase_price': parsedPurchasePrice?.toString(),
      },
    );
    return operationId;
  }

  Future<String> recordExpense({
    required String category,
    required String amount,
    required String expenseAccountId,
    required String paymentAccountId,
    String? description,
    String? receiptNumber,
    DateTime? expenseDate,
  }) async {
    final parsedAmount = _positive(amount, 'amount');
    final trimmedCategory = category.trim();
    if (trimmedCategory.isEmpty) {
      throw ArgumentError.value(category, 'category');
    }
    if (expenseAccountId.trim().isEmpty || paymentAccountId.trim().isEmpty) {
      throw ArgumentError('Expense and payment accounts are required');
    }
    final expenseId = _uuid.v4();
    final operationId = _uuid.v4();
    final now = DateTime.now().toUtc();
    final transactionDate = (expenseDate ?? now).toIso8601String();
    final payload = <String, Object?>{
      'id': expenseId,
      'category': trimmedCategory,
      'description': description?.trim(),
      'amount': parsedAmount.toString(),
      'expense_date': transactionDate,
      'expense_account_id': expenseAccountId.trim(),
      'payment_account_id': paymentAccountId.trim(),
      'receipt_number': receiptNumber?.trim(),
    };
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.expenseCreate,
      entityId: expenseId,
      payload: payload,
      localRecords: <String, List<Map<String, Object?>>>{
        'expenses': [
          <String, Object?>{
            ...payload,
            'store_id': storeId,
            'created_by': userId,
            'created_at': now.toIso8601String(),
            'is_synced': false,
            'sync_status': 'PENDING',
          },
        ],
      },
    );
    return operationId;
  }

  Future<String> recordRevenue({
    required String category,
    required String amount,
    required String revenueAccountId,
    required String paymentAccountId,
    String? description,
    String? source,
    DateTime? revenueDate,
  }) async {
    final parsedAmount = _positive(amount, 'amount');
    final trimmedCategory = category.trim();
    if (trimmedCategory.isEmpty) {
      throw ArgumentError.value(category, 'category');
    }
    if (revenueAccountId.trim().isEmpty || paymentAccountId.trim().isEmpty) {
      throw ArgumentError('Revenue and payment accounts are required');
    }
    final revenueId = _uuid.v4();
    final operationId = _uuid.v4();
    final now = DateTime.now().toUtc();
    final transactionDate = (revenueDate ?? now).toIso8601String();
    final payload = <String, Object?>{
      'id': revenueId,
      'category': trimmedCategory,
      'description': description?.trim(),
      'amount': parsedAmount.toString(),
      'revenue_date': transactionDate,
      'revenue_account_id': revenueAccountId.trim(),
      'payment_account_id': paymentAccountId.trim(),
      'source': source?.trim(),
    };
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.revenueCreate,
      entityId: revenueId,
      payload: payload,
      localRecords: <String, List<Map<String, Object?>>>{
        'revenues': [
          <String, Object?>{
            ...payload,
            'store_id': storeId,
            'created_by': userId,
            'created_at': now.toIso8601String(),
            'is_synced': false,
            'sync_status': 'PENDING',
          },
        ],
      },
    );
    return operationId;
  }

  Future<String> createPurchase({
    required String purchaseNumber,
    required String supplierId,
    required String productId,
    required String unitId,
    required String quantity,
    required String unitPrice,
    required String locationId,
  }) async {
    if (purchaseNumber.trim().isEmpty) {
      throw ArgumentError.value(purchaseNumber, 'purchaseNumber');
    }
    final parsedQuantity = _positive(quantity, 'quantity');
    final parsedUnitPrice = _nonNegative(unitPrice, 'unitPrice');
    final purchaseId = _uuid.v4();
    final operationId = _uuid.v4();
    final itemId = _uuid.v4();
    final total = parsedQuantity.multiplyTo(
      parsedUnitPrice,
      outputScale: 4,
      outputPrecision: 18,
    );
    final now = DateTime.now().toUtc().toIso8601String();
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.purchaseCreate,
      entityId: purchaseId,
      payload: <String, Object?>{
        'id': purchaseId,
        'purchase_number': purchaseNumber.trim(),
        'supplier_id': supplierId,
        'purchase_date': now,
        'location_id': locationId,
        'paid_amount': '0.0000',
        'items': <Map<String, Object?>>[
          <String, Object?>{
            'id': itemId,
            'product_id': productId,
            'quantity': parsedQuantity.toString(),
            'received_quantity': '0.0000',
            'unit_id': unitId,
            'unit_price': parsedUnitPrice.toString(),
            'cost_per_unit': parsedUnitPrice.toString(),
          },
        ],
      },
      localRecords: <String, List<Map<String, Object?>>>{
        'purchases': [
          <String, Object?>{
            'id': purchaseId,
            'store_id': storeId,
            'purchase_number': purchaseNumber.trim(),
            'supplier_id': supplierId,
            'purchase_date': now,
            'total_amount': total.toString(),
            'paid_amount': '0.0000',
            'remaining_amount': total.toString(),
            'status': 'PENDING_SYNC',
            'created_by': userId,
          },
        ],
        'purchase_items': [
          <String, Object?>{
            'id': itemId,
            'purchase_id': purchaseId,
            'product_id': productId,
            'quantity': parsedQuantity.toString(),
            'quantity_unit_id': unitId,
            'unit_price': parsedUnitPrice.toString(),
            'cost_per_unit': parsedUnitPrice.toString(),
            'line_total': total.toString(),
            'received_quantity': '0.0000',
            'received': false,
          },
        ],
      },
    );
    return operationId;
  }

  Future<String> receivePurchase({
    required String purchaseId,
    required String purchaseItemId,
    required String quantity,
    required String locationId,
  }) async {
    final parsedQuantity = _positive(quantity, 'quantity');
    final operationId = _uuid.v4();
    final receiptId = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.purchaseReceipt,
      entityId: receiptId,
      payload: <String, Object?>{
        'id': receiptId,
        'purchase_id': purchaseId,
        'location_id': locationId,
        'items': <Map<String, Object?>>[
          <String, Object?>{
            'purchase_item_id': purchaseItemId,
            'accepted_quantity': parsedQuantity.toString(),
          },
        ],
      },
      localRecords: <String, List<Map<String, Object?>>>{
        'purchase_receipts': [
          <String, Object?>{
            'id': receiptId,
            'store_id': storeId,
            'purchase_id': purchaseId,
            'location_id': locationId,
            'receipt_number': 'PENDING-$receiptId',
            'status': 'PENDING_SYNC',
            'received_by': userId,
            'created_at': now,
          },
        ],
      },
    );
    return operationId;
  }

  Future<String> createStockTransfer({
    required String transferNumber,
    required String sourceLocationId,
    required String destinationLocationId,
    required String reason,
    required List<StockTransferLine> items,
  }) async {
    if (sourceLocationId == destinationLocationId) {
      throw ArgumentError.value(destinationLocationId, 'destinationLocationId');
    }
    if (reason.trim().isEmpty || items.isEmpty) {
      throw ArgumentError(
        'A reason and at least one transfer line are required',
      );
    }
    final seenProductIds = <String>{};
    final lines = items.map((item) {
      final quantity = _positive(item.quantity, 'quantity');
      if (item.productId.isEmpty ||
          item.unitId.isEmpty ||
          !seenProductIds.add(item.productId)) {
        throw ArgumentError.value(item.productId, 'productId');
      }
      return <String, Object?>{
        'product_id': item.productId,
        'unit_id': item.unitId,
        'quantity': quantity.toString(),
      };
    }).toList();
    final transferId = _uuid.v4();
    final operationId = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.stockTransferCreate,
      entityId: transferId,
      payload: <String, Object?>{
        'id': transferId,
        'transfer_number': transferNumber.trim(),
        'source_location_id': sourceLocationId,
        'destination_location_id': destinationLocationId,
        'reason': reason.trim(),
        'items': lines,
      },
      localRecords: <String, List<Map<String, Object?>>>{
        'stock_transfers': [
          <String, Object?>{
            'id': transferId,
            'store_id': storeId,
            'transfer_number': transferNumber.trim(),
            'source_location_id': sourceLocationId,
            'destination_location_id': destinationLocationId,
            'reason': reason.trim(),
            'status': 'PENDING_SYNC',
            'created_by': userId,
            'created_at': now,
          },
        ],
        'stock_transfer_items': [
          for (var index = 0; index < items.length; index++)
            <String, Object?>{
              'id': _uuid.v4(),
              'store_id': storeId,
              'transfer_id': transferId,
              'product_id': items[index].productId,
              'unit_id': items[index].unitId,
              'quantity': lines[index]['quantity'],
            },
        ],
      },
    );
    return operationId;
  }

  Future<String> sendStockTransfer(String transferId) => _enqueueTransferAction(
    operationType: SyncOperationType.stockTransferSend,
    transferId: transferId,
  );

  Future<String> cancelStockTransfer(String transferId) =>
      _enqueueTransferAction(
        operationType: SyncOperationType.stockTransferCancel,
        transferId: transferId,
      );

  Future<String> receiveStockTransfer({
    required String transferId,
    required List<StockTransferReceiptLine> items,
  }) async {
    if (items.isEmpty) {
      throw ArgumentError.value(items, 'items');
    }
    final seenItemIds = <String>{};
    final lines = items.map((item) {
      final quantity = _positive(item.quantity, 'quantity');
      if (item.transferItemId.isEmpty ||
          !seenItemIds.add(item.transferItemId)) {
        throw ArgumentError.value(item.transferItemId, 'transferItemId');
      }
      return <String, Object?>{
        'transfer_item_id': item.transferItemId,
        'quantity': quantity.toString(),
      };
    }).toList();
    final operationId = _uuid.v4();
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.stockTransferReceive,
      entityId: transferId,
      payload: <String, Object?>{'transfer_id': transferId, 'items': lines},
    );
    return operationId;
  }

  Future<String> _enqueueTransferAction({
    required SyncOperationType operationType,
    required String transferId,
  }) async {
    if (transferId.isEmpty) throw ArgumentError.value(transferId, 'transferId');
    final operationId = _uuid.v4();
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: operationType,
      entityId: transferId,
      payload: <String, Object?>{'transfer_id': transferId},
    );
    return operationId;
  }

  Future<String> createInventoryCount({
    required String locationId,
    required String countMode,
    required String reason,
    List<String> productIds = const [],
  }) async {
    if (locationId.isEmpty || reason.trim().isEmpty) {
      throw ArgumentError('A location and reason are required');
    }
    if (countMode != 'FULL' && countMode != 'PARTIAL') {
      throw ArgumentError.value(countMode, 'countMode');
    }
    if (countMode == 'PARTIAL' && productIds.isEmpty) {
      throw ArgumentError.value(productIds, 'productIds');
    }
    if (countMode == 'FULL' && productIds.isNotEmpty) {
      throw ArgumentError.value(productIds, 'productIds');
    }
    if (productIds.toSet().length != productIds.length) {
      throw ArgumentError.value(productIds, 'productIds');
    }
    final sessionId = _uuid.v4();
    final operationId = _uuid.v4();
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.inventoryCountCreate,
      entityId: sessionId,
      payload: <String, Object?>{
        'id': sessionId,
        'location_id': locationId,
        'count_mode': countMode,
        'reason': reason.trim(),
        if (countMode == 'PARTIAL') 'product_ids': productIds,
      },
      localRecords: <String, List<Map<String, Object?>>>{
        'stock_count_sessions': [
          <String, Object?>{
            'id': sessionId,
            'store_id': storeId,
            'location_id': locationId,
            'count_mode': countMode,
            'reason': reason.trim(),
            'status': 'PENDING_SYNC',
            'created_by': userId,
            'created_at': DateTime.now().toUtc().toIso8601String(),
          },
        ],
      },
    );
    return operationId;
  }

  Future<String> recordInventoryCount({
    required String sessionId,
    required String itemId,
    required String countedQuantity,
    String? reason,
  }) async {
    final quantity = _nonNegative(countedQuantity, 'countedQuantity');
    final operationId = _uuid.v4();
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.inventoryCountRecord,
      entityId: itemId,
      payload: <String, Object?>{
        'session_id': sessionId,
        'item_id': itemId,
        'counted_quantity': quantity.toString(),
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    return operationId;
  }

  Future<String> submitInventoryCount(String sessionId) =>
      _enqueueCountAction(SyncOperationType.inventoryCountSubmit, sessionId);

  Future<String> approveInventoryCount(String sessionId) =>
      _enqueueCountAction(SyncOperationType.inventoryCountApprove, sessionId);

  Future<String> cancelInventoryCount(String sessionId) =>
      _enqueueCountAction(SyncOperationType.inventoryCountCancel, sessionId);

  Future<String> _enqueueCountAction(
    SyncOperationType operationType,
    String sessionId,
  ) async {
    if (sessionId.isEmpty) throw ArgumentError.value(sessionId, 'sessionId');
    final operationId = _uuid.v4();
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: operationType,
      entityId: sessionId,
      payload: <String, Object?>{'session_id': sessionId},
    );
    return operationId;
  }

  Future<String> recordCustomerPayment({
    required String customerId,
    required String amount,
    required String paymentMethod,
    String? reference,
    String? notes,
  }) => _recordPayment(
    operationType: SyncOperationType.customerPayment,
    entityIdKey: 'customer_id',
    entityId: customerId,
    amount: amount,
    paymentMethod: paymentMethod,
    reference: reference,
    notes: notes,
  );

  Future<String> recordSupplierPayment({
    required String supplierId,
    required String amount,
    required String paymentMethod,
    String? reference,
    String? notes,
  }) => _recordPayment(
    operationType: SyncOperationType.supplierPayment,
    entityIdKey: 'supplier_id',
    entityId: supplierId,
    amount: amount,
    paymentMethod: paymentMethod,
    reference: reference,
    notes: notes,
  );

  Future<String> _recordPayment({
    required SyncOperationType operationType,
    required String entityIdKey,
    required String entityId,
    required String amount,
    required String paymentMethod,
    String? reference,
    String? notes,
  }) async {
    final parsedAmount = _positive(amount, 'amount');
    if (!const {'CASH', 'CARD', 'BANK_TRANSFER'}.contains(paymentMethod)) {
      throw ArgumentError.value(paymentMethod, 'paymentMethod');
    }
    final paymentId = _uuid.v4();
    final operationId = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();
    final table = operationType == SyncOperationType.customerPayment
        ? 'customer_payments'
        : 'supplier_payments';
    final isCustomerPayment =
        operationType == SyncOperationType.customerPayment;
    // The base balance is the local record the payment was built on. It is sent
    // only when the local record has a valid non-negative balance, so the server
    // can distinguish a committed change from a guessed base state.
    final expectedDebt = await _localDebt(
      isCustomerPayment ? 'customers' : 'suppliers',
      entityId,
    );
    final payload = <String, Object?>{
      'id': paymentId,
      entityIdKey: entityId,
      'amount': parsedAmount.toString(),
      'payment_method': paymentMethod,
      'reference_no': reference?.trim(),
      'notes': notes?.trim(),
    };
    if (expectedDebt != null) {
      payload[isCustomerPayment
              ? 'expected_customer_debt'
              : 'expected_supplier_debt'] =
          expectedDebt;
    }
    final record = <String, Object?>{
      'id': paymentId,
      entityIdKey: entityId,
      'amount': parsedAmount.toString(),
      'payment_method': paymentMethod,
      'reference_no': reference?.trim(),
      'notes': notes?.trim(),
      'created_by': userId,
      'created_at': now,
      'sync_status': 'PENDING_SYNC',
    };
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: operationType,
      entityId: paymentId,
      payload: payload,
      localRecords: <String, List<Map<String, Object?>>>{
        table: [record],
      },
    );
    return operationId;
  }

  Future<String> adjustStock({
    required String productId,
    required String adjustmentType,
    required String reason,
    required String quantity,
    required String unitId,
    required String locationId,
  }) async {
    if (!const {'INCREASE', 'DECREASE'}.contains(adjustmentType)) {
      throw ArgumentError.value(adjustmentType, 'adjustmentType');
    }
    if (reason.trim().isEmpty) {
      throw ArgumentError.value(reason, 'reason');
    }
    final parsedQuantity = _positive(quantity, 'quantity');
    final adjustmentId = _uuid.v4();
    final operationId = _uuid.v4();
    await store.enqueueOperation(
      operationId: operationId,
      storeId: storeId,
      userId: userId,
      operationType: SyncOperationType.stockAdjustment,
      entityId: adjustmentId,
      payload: <String, Object?>{
        'id': adjustmentId,
        'adjustment_type': adjustmentType,
        'product_id': productId,
        'reason': reason.trim(),
        'quantity': parsedQuantity.toString(),
        'unit_id': unitId,
        'location_id': locationId,
      },
    );
    return operationId;
  }

  Future<String?> _localDebt(String tableName, String entityId) async {
    try {
      final rows = await store.records(
        storeId: storeId,
        tableName: tableName,
      );
      for (final row in rows) {
        if (row['id'] == entityId) {
          final value = row['current_debt'];
          if (value == null) return null;
          return _nonNegative(
            value.toString(),
            'current_debt',
          ).toString();
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  FixedDecimal _positive(String value, String name) {
    final parsed = FixedDecimal.parse(value, scale: 4, precision: 18);
    if (parsed.scaledValue <= 0) {
      throw ArgumentError.value(value, name, 'Must be greater than zero');
    }
    return parsed;
  }

  FixedDecimal _nonNegative(String value, String name) {
    final parsed = FixedDecimal.parse(value, scale: 4, precision: 18);
    if (parsed.scaledValue < 0) {
      throw ArgumentError.value(value, name, 'Must not be negative');
    }
    return parsed;
  }

  FixedDecimal? _optionalNonNegative(String? value, String name) {
    if (value == null || value.trim().isEmpty) return null;
    return _nonNegative(value, name);
  }
}
