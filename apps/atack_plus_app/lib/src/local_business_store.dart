import 'dart:convert';

import 'package:atack_plus/src/atack_database.dart';
import 'package:atack_plus/src/fixed4.dart';
import 'package:atack_plus/src/fixed_decimal.dart';
import 'package:atack_plus/src/local_business_schema.dart';
import 'package:atack_plus/src/outbox_writer.dart';
import 'package:atack_plus/src/sync_operation_type.dart';
import 'package:sqflite_ffi/sqflite_ffi.dart';

/// One sale line prepared by the seller screen.
///
/// [quantity] and [unitPrice] keep the exact text the seller confirmed so the
/// synchronized payload stays stable across retries.
class LocalSaleLine {
  const LocalSaleLine({
    required this.id,
    required this.productId,
    required this.unitId,
    required this.quantity,
    required this.unitPrice,
    this.discountAmount = '0',
  });

  final String id;
  final String productId;
  final String unitId;
  final Fixed4 quantity;
  final String unitPrice;
  final String discountAmount;
}

class LocalSaleReceipt {
  const LocalSaleReceipt({
    required this.invoiceId,
    required this.operationId,
    required this.total,
    required this.paid,
    required this.remaining,
  });

  final String invoiceId;
  final String operationId;
  final Fixed4 total;
  final Fixed4 paid;
  final Fixed4 remaining;
}

/// A local business rule rejected the operation. Nothing was written.
class LocalSaleException implements Exception {
  const LocalSaleException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'LocalSaleException($code): $message';
}

/// Normalized local business data plus the atomic offline sale write.
///
/// The local tables are a projection of the synchronized snapshot and the
/// source of truth for rows this device created offline. Every write that
/// changes stock, an invoice or the Outbox runs in one SQLite transaction.
class LocalBusinessStore {
  LocalBusinessStore(this._database);

  static const String insufficientStockCode = 'INSUFFICIENT_LOCAL_STOCK';
  static const String unknownProductCode = 'UNKNOWN_LOCAL_PRODUCT';
  static const String unknownUnitCode = 'UNKNOWN_LOCAL_UNIT';
  static const String missingStockCode = 'NO_LOCAL_STOCK';
  static const String creditRequiresCustomerCode = 'CREDIT_REQUIRES_CUSTOMER';

  final AtackDatabase _database;

  Future<String?> defaultLocationId(String storeId) async {
    final database = await _database.open();
    final rows = await database.query(
      'local_locations',
      columns: <String>['id'],
      where: 'store_id = ? AND is_active = 1',
      whereArgs: <Object?>[storeId],
      orderBy: 'is_default DESC, code',
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single['id'] as String?;
  }

  /// Quantity available for sale, in the product's primary unit.
  Future<Fixed4> availableQuantity({
    required String storeId,
    required String productId,
    required String locationId,
  }) async {
    final database = await _database.open();
    final rows = await database.query(
      'local_stock',
      columns: <String>['quantity', 'reserved_quantity'],
      where: 'store_id = ? AND product_id = ? AND location_id = ?',
      whereArgs: <Object?>[storeId, productId, locationId],
      limit: 1,
    );
    if (rows.isEmpty) return Fixed4.zero;
    final quantity = Fixed4.fromScaledInt(rows.single['quantity']! as int);
    final reserved = Fixed4.fromScaledInt(
      rows.single['reserved_quantity']! as int,
    );
    return quantity - reserved;
  }

  /// Records an offline sale: validates the catalog and stock, decrements the
  /// local balance, writes the invoice, its lines, the stock movement and the
  /// Outbox operation. All of it commits together or not at all.
  Future<LocalSaleReceipt> recordSale({
    required String storeId,
    required String userId,
    required String operationId,
    required String invoiceId,
    required String invoiceNumber,
    required String locationId,
    required List<LocalSaleLine> lines,
    String? customerId,
    String paymentMethod = 'CASH',
    Fixed4? paidAmount,
    String? notes,
  }) async {
    if (lines.isEmpty) {
      throw const LocalSaleException('EMPTY_SALE', 'Sale has no lines');
    }
    final now = DateTime.now().toUtc().toIso8601String();
    return _database.transaction((transaction) async {
      final productIds = lines.map((line) => line.productId).toSet().toList();
      final placeholders = List.filled(productIds.length, '?').join(', ');
      final productRows = await transaction.query(
        'local_products',
        where: 'store_id = ? AND id IN ($placeholders)',
        whereArgs: <Object?>[storeId, ...productIds],
      );
      final products = <String, Map<String, Object?>>{
        for (final row in productRows) row['id']! as String: row,
      };
      final unitRows = await transaction.rawQuery('''
        SELECT product_id, unit_id, conversion_factor
          FROM local_product_units
         WHERE product_id IN ($placeholders)
        ''', productIds);
      final factors = <String, int>{
        for (final row in unitRows)
          '${row['product_id']}::${row['unit_id']}':
              row['conversion_factor']! as int,
      };

      final baseByProduct = <String, FixedDecimal>{};
      final expectedByProduct = <String, String>{};
      final preparedItems = <Map<String, Object?>>[];
      var subtotal = Fixed4.zero;
      var discountTotal = Fixed4.zero;
      var taxTotal = Fixed4.zero;

      for (final line in lines) {
        final product = products[line.productId];
        if (product == null || product['is_active'] != 1) {
          throw LocalSaleException(
            unknownProductCode,
            'Product ${line.productId} is not in the local catalog',
          );
        }
        if (product['deleted_at'] != null) {
          throw LocalSaleException(
            unknownProductCode,
            'Product ${line.productId} is deleted',
          );
        }
        final primaryUnitId = product['primary_unit_id']! as String;
        // Stored factors are scaled by 10^6; the primary unit is exactly one.
        final factor = line.unitId == primaryUnitId
            ? 1000000
            : factors['${line.productId}::${line.unitId}'];
        if (factor == null || factor <= 0) {
          throw LocalSaleException(
            unknownUnitCode,
            'Unit ${line.unitId} is not configured for ${line.productId}',
          );
        }
        if (line.quantity <= Fixed4.zero) {
          throw const LocalSaleException(
            'INVALID_QUANTITY',
            'Sale quantity must be greater than zero',
          );
        }
        final price = _dec(line.unitPrice);
        final discount = _dec(line.discountAmount);
        if (discount.compareTo(_dec('0')) < 0) {
          throw const LocalSaleException(
            'INVALID_DISCOUNT',
            'Line discount must not be negative',
          );
        }
        final gross = line.quantity.toFixedDecimal().multiplyTo(
          price,
          outputScale: 4,
          outputPrecision: 18,
        );
        final lineTotal = gross - discount;
        if (lineTotal.compareTo(_dec('0')) < 0) {
          throw const LocalSaleException(
            'INVALID_DISCOUNT',
            'Line discount exceeds the line amount',
          );
        }
        final conversion = FixedDecimal.fromScaledInt(
          factor,
          scale: 6,
          precision: 18,
        );
        final baseQuantity = line.quantity.toFixedDecimal().multiplyTo(
          conversion,
          outputScale: 4,
          outputPrecision: 18,
        );
        baseByProduct[line.productId] =
            (baseByProduct[line.productId] ?? _dec('0')) + baseQuantity;
        subtotal = subtotal + Fixed4.fromScaledInt(gross.sqliteValue);
        discountTotal =
            discountTotal + Fixed4.fromScaledInt(discount.sqliteValue);
        preparedItems.add(<String, Object?>{
          'line': line,
          'price': price,
          'discount': discount,
          'line_total': lineTotal,
          'factor': factor,
          'base_quantity': baseQuantity,
        });
      }

      final total = subtotal - discountTotal + taxTotal;
      final paid = paidAmount ?? total;
      if (paid < Fixed4.zero || paid > total) {
        throw const LocalSaleException(
          'INVALID_PAID_AMOUNT',
          'Paid amount must be between zero and the total',
        );
      }
      final remaining = total - paid;
      if (remaining > Fixed4.zero &&
          (customerId == null || customerId.isEmpty)) {
        throw const LocalSaleException(
          creditRequiresCustomerCode,
          'A credit sale needs a customer',
        );
      }

      // Read the local balance inside the exclusive transaction, so two sales
      // cannot consume the same remaining quantity.
      for (final entry in baseByProduct.entries) {
        final stockRows = await transaction.query(
          'local_stock',
          columns: <String>[
            'id',
            'quantity',
            'reserved_quantity',
            'last_updated',
          ],
          where: 'store_id = ? AND product_id = ? AND location_id = ?',
          whereArgs: <Object?>[storeId, entry.key, locationId],
          limit: 1,
        );
        if (stockRows.isEmpty) {
          throw LocalSaleException(
            missingStockCode,
            'No local stock row for product ${entry.key}',
          );
        }
        final stockId = stockRows.single['id']! as String;
        final quantity = stockRows.single['quantity']! as int;
        final reserved = stockRows.single['reserved_quantity']! as int;
        final available = Fixed4.fromScaledInt(quantity - reserved);
        final requiredBase = Fixed4.fromScaledInt(entry.value.sqliteValue);
        expectedByProduct[entry.key] = available.toString();
        if (available < requiredBase) {
          throw LocalSaleException(
            insufficientStockCode,
            'Local stock is insufficient for product ${entry.key}',
          );
        }
        final updated = await transaction.rawUpdate(
          '''
          UPDATE local_stock
             SET quantity = quantity - ?, last_updated = ?
           WHERE id = ?
          ''',
          <Object?>[requiredBase.sqliteValue, now, stockId],
        );
        if (updated != 1) {
          throw StateError('Local stock update did not affect one row');
        }
      }

      await transaction.insert('local_invoices', <String, Object?>{
        'id': invoiceId,
        'store_id': storeId,
        'invoice_number': invoiceNumber,
        'type': 'SALE',
        'customer_id': customerId,
        'invoice_date': now,
        'subtotal': subtotal.sqliteValue,
        'discount_total': discountTotal.sqliteValue,
        'tax_total': taxTotal.sqliteValue,
        'total_amount': total.sqliteValue,
        'paid_amount': paid.sqliteValue,
        'remaining_amount': remaining.sqliteValue,
        'payment_method': paymentMethod,
        'notes': notes,
        'created_by': userId,
        'status': remaining <= Fixed4.zero
            ? 'PAID'
            : paid > Fixed4.zero
            ? 'PARTIAL'
            : 'OPEN',
        'sync_status': 'PENDING',
        'created_at': now,
        'updated_at': now,
      });

      final payloadItems = <Map<String, Object?>>[];
      final lineTotalsById = <String, String>{
        for (final item in preparedItems)
          (item['line']! as LocalSaleLine).id:
              (item['line_total']! as FixedDecimal).toString(),
      };
      for (final item in preparedItems) {
        final line = item['line']! as LocalSaleLine;
        final price = item['price']! as FixedDecimal;
        final discount = item['discount']! as FixedDecimal;
        final lineTotal = item['line_total']! as FixedDecimal;
        await transaction.insert('local_invoice_items', <String, Object?>{
          'id': line.id,
          'invoice_id': invoiceId,
          'product_id': line.productId,
          'quantity': line.quantity.sqliteValue,
          'quantity_unit_id': line.unitId,
          'unit_price': price.sqliteValue,
          'discount_amount': discount.sqliteValue,
          'tax_amount': 0,
          'line_total': lineTotal.sqliteValue,
          'created_at': now,
        });
        await transaction.insert('local_stock_movements', <String, Object?>{
          'id': 'local-out-$operationId-${line.id}',
          'store_id': storeId,
          'product_id': line.productId,
          'location_id': locationId,
          'type': 'OUT',
          'quantity': (item['base_quantity']! as FixedDecimal).sqliteValue,
          'unit_id': products[line.productId]!['primary_unit_id']! as String,
          'cost_per_unit': 0,
          'total_value': 0,
          'reference_id': invoiceId,
          'reference_type': 'invoice',
          'reason': 'Offline sale $invoiceNumber',
          'user_id': userId,
          'operation_id': operationId,
          'sync_status': 'PENDING',
          'created_at': now,
        });
        payloadItems.add(<String, Object?>{
          'id': line.id,
          'product_id': line.productId,
          'quantity': line.quantity.toString(),
          'unit_id': line.unitId,
          'unit_price': line.unitPrice,
          'discount_amount': line.discountAmount,
          'expected_available_quantity': expectedByProduct[line.productId],
        });
      }

      final payload = <String, Object?>{
        'id': invoiceId,
        'invoice_number': invoiceNumber,
        'customer_id': customerId,
        'invoice_date': now,
        'location_id': locationId,
        'paid_amount': paid.toString(),
        'payment_method': paymentMethod,
        'items': payloadItems,
      };

      // Keep the JSON cache in step so the existing screens and the pending
      // sale display read the same local truth.
      await _upsertSyncRecord(
        transaction,
        <String, Object?>{
          'id': invoiceId,
          'store_id': storeId,
          'invoice_number': invoiceNumber,
          'type': 'SALE',
          'customer_id': customerId,
          'invoice_date': now,
          'total_amount': total.toString(),
          'paid_amount': paid.toString(),
          'remaining_amount': remaining.toString(),
          'status': remaining <= Fixed4.zero ? 'PAID' : 'OPEN',
          'created_by': userId,
        },
        storeId,
        'invoices',
        invoiceId,
        now,
      );
      for (final payloadItem in payloadItems) {
        await _upsertSyncRecord(
          transaction,
          <String, Object?>{
            'id': payloadItem['id'],
            'invoice_id': invoiceId,
            'product_id': payloadItem['product_id'],
            'quantity': payloadItem['quantity'],
            'quantity_unit_id': payloadItem['unit_id'],
            'unit_price': payloadItem['unit_price'],
            'discount_amount': payloadItem['discount_amount'],
            'line_total': lineTotalsById[payloadItem['id']]!,
          },
          storeId,
          'invoice_items',
          payloadItem['id']! as String,
          now,
        );
      }
      for (final entry in baseByProduct.entries) {
        final stockRows = await transaction.query(
          'local_stock',
          where: 'store_id = ? AND product_id = ? AND location_id = ?',
          whereArgs: <Object?>[storeId, entry.key, locationId],
          limit: 1,
        );
        if (stockRows.isEmpty) continue;
        final stockRow = stockRows.single;
        await _upsertSyncRecord(
          transaction,
          <String, Object?>{
            'id': stockRow['id'],
            'store_id': storeId,
            'product_id': entry.key,
            'location_id': locationId,
            'quantity': Fixed4.fromScaledInt(stockRow['quantity']! as int)
                .toString(),
            'reserved_quantity': Fixed4.fromScaledInt(
              stockRow['reserved_quantity']! as int,
            ).toString(),
          },
          storeId,
          'stock',
          stockRow['id']! as String,
          now,
        );
      }

      await insertOutboxOperation(
        transaction,
        operationId: operationId,
        storeId: storeId,
        userId: userId,
        operationType: SyncOperationType.saleInvoice,
        entityId: invoiceId,
        payload: payload,
        createdAt: DateTime.tryParse(now),
      );

      return LocalSaleReceipt(
        invoiceId: invoiceId,
        operationId: operationId,
        total: total,
        paid: paid,
        remaining: remaining,
      );
    });
  }

  /// Reflects a pushed Outbox result in the local business rows.
  ///
  /// A confirmed sale becomes `SYNCED`. A rejected sale keeps its invoice and
  /// movements, releases the local stock exactly once and stays visible as a
  /// repairable record. No row is deleted.
  static Future<void> reconcileOperation(
    DatabaseExecutor executor, {
    required String operationId,
    required String status,
    Map<String, Object?>? serverResult,
  }) async {
    final rows = await executor.query(
      'sync_outbox',
      columns: <String>['operation_type', 'entity_id', 'payload_json'],
      where: 'operation_id = ?',
      whereArgs: <Object?>[operationId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    if (rows.single['operation_type'] !=
        SyncOperationType.saleInvoice.storageValue) {
      return;
    }
    final payload = jsonDecode(rows.single['payload_json']! as String);
    if (payload is! Map<String, dynamic>) return;
    final invoiceId =
        (payload['id'] as String?) ?? rows.single['entity_id']! as String;
    final now = DateTime.now().toUtc().toIso8601String();

    final invoices = await executor.query(
      'local_invoices',
      columns: <String>['id', 'stock_released'],
      where: 'id = ?',
      whereArgs: <Object?>[invoiceId],
      limit: 1,
    );
    if (invoices.isEmpty) return;

    if (status == 'SYNCED') {
      final total = serverResult?['total'];
      final paid = serverResult?['paid'];
      final remaining = serverResult?['remaining'];
      await executor.update(
        'local_invoices',
        <String, Object?>{
          'sync_status': 'SYNCED',
          'synced_at': now,
          'updated_at': now,
          if (total != null) 'total_amount': _scaled(total),
          if (paid != null) 'paid_amount': _scaled(paid),
          if (remaining != null) 'remaining_amount': _scaled(remaining),
        },
        where: 'id = ?',
        whereArgs: <Object?>[invoiceId],
      );
      await executor.update(
        'local_stock_movements',
        <String, Object?>{'sync_status': 'SYNCED'},
        where: 'operation_id = ?',
        whereArgs: <Object?>[operationId],
      );
      return;
    }

    final syncStatus = status == 'CONFLICT' ? 'CONFLICT' : 'ERROR';
    await executor.update(
      'local_invoices',
      <String, Object?>{'sync_status': syncStatus, 'updated_at': now},
      where: 'id = ?',
      whereArgs: <Object?>[invoiceId],
    );
    await executor.update(
      'local_stock_movements',
      <String, Object?>{'sync_status': syncStatus},
      where: 'operation_id = ?',
      whereArgs: <Object?>[operationId],
    );

    if (invoices.single['stock_released'] == 1) return;
    final movements = await executor.query(
      'local_stock_movements',
      where: 'operation_id = ? AND type = ?',
      whereArgs: <Object?>[operationId, 'OUT'],
    );
    for (final movement in movements) {
      final releaseId = 'local-release-${movement['id']}';
      final existing = await executor.query(
        'local_stock_movements',
        columns: <String>['id'],
        where: 'id = ?',
        whereArgs: <Object?>[releaseId],
        limit: 1,
      );
      if (existing.isNotEmpty) continue;
      await executor.insert('local_stock_movements', <String, Object?>{
        'id': releaseId,
        'store_id': movement['store_id'],
        'product_id': movement['product_id'],
        'location_id': movement['location_id'],
        'type': 'RETURN_IN',
        'quantity': movement['quantity'],
        'unit_id': movement['unit_id'],
        'cost_per_unit': 0,
        'total_value': 0,
        'reference_id': invoiceId,
        'reference_type': 'invoice',
        'reason': 'Local repair after server rejection ($status)',
        'user_id': movement['user_id'],
        'operation_id': operationId,
        'sync_status': syncStatus,
        'created_at': now,
      });
      await executor.rawUpdate(
        '''
        UPDATE local_stock
           SET quantity = quantity + ?, last_updated = ?
         WHERE store_id = ? AND product_id = ? AND location_id = ?
        ''',
        <Object?>[
          movement['quantity'],
          now,
          movement['store_id'],
          movement['product_id'],
          movement['location_id'],
        ],
      );
    }
    await executor.update(
      'local_invoices',
      <String, Object?>{'stock_released': 1},
      where: 'id = ?',
      whereArgs: <Object?>[invoiceId],
    );
  }

  /// Rebuilds the normalized tables from the JSON cache.
  ///
  /// Used after an upgrade of an existing device database, where `sync_records`
  /// already holds a snapshot but the local tables are empty. Returns the
  /// number of projected rows.
  Future<int> rebuildProjection(String storeId) async {
    final database = await _database.open();
    final existing = await database.rawQuery(
      'SELECT COUNT(*) AS count FROM local_products WHERE store_id = ?',
      <Object?>[storeId],
    );
    if ((existing.single['count']! as int) > 0) return 0;
    var projected = 0;
    await _database.transaction((transaction) async {
      for (final tableName in LocalBusinessSchema.projectionOrder) {
        final rows = await transaction.query(
          'sync_records',
          columns: <String>['record_json'],
          where: 'store_id = ? AND table_name = ?',
          whereArgs: <Object?>[storeId, tableName],
          orderBy: 'record_uuid',
        );
        for (final row in rows) {
          final decoded = jsonDecode(row['record_json']! as String);
          if (decoded is! Map<String, dynamic>) continue;
          await projectRecord(
            transaction,
            storeId: storeId,
            tableName: tableName,
            record: decoded,
          );
          projected++;
        }
      }
    });
    return projected;
  }

  /// Projects one synchronized record into its normalized table.
  static Future<void> projectRecord(
    DatabaseExecutor executor, {
    required String storeId,
    required String tableName,
    required Map<String, dynamic> record,
  }) async {
    final id = record['id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('Snapshot record is missing its ID');
    }
    switch (tableName) {
      case 'products':
        await executor.rawInsert(
          '''
          INSERT INTO local_products(
            id, store_id, name, barcode, description, category_id, brand_id,
            primary_unit_id, default_sale_price, is_active, is_placeholder,
            deleted_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, datetime('now'))
          ON CONFLICT(id) DO UPDATE SET
            store_id = excluded.store_id,
            name = excluded.name,
            barcode = excluded.barcode,
            description = excluded.description,
            category_id = excluded.category_id,
            brand_id = excluded.brand_id,
            primary_unit_id = excluded.primary_unit_id,
            default_sale_price = excluded.default_sale_price,
            is_active = excluded.is_active,
            is_placeholder = 0,
            deleted_at = excluded.deleted_at,
            updated_at = excluded.updated_at
          ''',
          <Object?>[
            id,
            record['store_id'] ?? storeId,
            record['name']?.toString() ?? '',
            record['barcode'],
            record['description'],
            record['category_id'],
            record['brand_id'],
            record['primary_unit_id']?.toString() ?? 'pcs',
            _scaled(record['default_sale_price']),
            _bool(record['is_active']),
            record['deleted_at'],
          ],
        );
      case 'product_units':
        final productId = record['product_id']?.toString();
        if (productId == null || productId.isEmpty) return;
        await _ensureProduct(executor, storeId: storeId, productId: productId);
        await executor.rawInsert(
          '''
          INSERT INTO local_product_units(
            id, product_id, unit_id, conversion_factor, sale_price,
            purchase_price, is_primary, is_default
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET
            product_id = excluded.product_id,
            unit_id = excluded.unit_id,
            conversion_factor = excluded.conversion_factor,
            sale_price = excluded.sale_price,
            purchase_price = excluded.purchase_price,
            is_primary = excluded.is_primary,
            is_default = excluded.is_default
          ''',
          <Object?>[
            id,
            productId,
            record['unit_id']?.toString() ?? '',
            _scaled(record['conversion_factor'], scale: 6),
            record['sale_price'] == null ? null : _scaled(record['sale_price']),
            record['purchase_price'] == null
                ? null
                : _scaled(record['purchase_price']),
            _bool(record['is_primary']),
            _bool(record['is_default']),
          ],
        );
      case 'locations':
        await executor.rawInsert(
          '''
          INSERT INTO local_locations(
            id, store_id, code, name, is_default, is_active
          ) VALUES (?, ?, ?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET
            store_id = excluded.store_id,
            code = excluded.code,
            name = excluded.name,
            is_default = excluded.is_default,
            is_active = excluded.is_active
          ''',
          <Object?>[
            id,
            record['store_id'] ?? storeId,
            record['code']?.toString() ?? 'main',
            record['name']?.toString() ?? '',
            _bool(record['is_default']),
            _bool(record['is_active'], fallback: true),
          ],
        );
      case 'customers':
        await executor.rawInsert(
          '''
          INSERT INTO local_customers(
            id, store_id, code, name, email, phone, address, city, tax_number,
            credit_limit, current_debt, total_sales, is_active, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, datetime('now'))
          ON CONFLICT(id) DO UPDATE SET
            store_id = excluded.store_id,
            code = excluded.code,
            name = excluded.name,
            email = excluded.email,
            phone = excluded.phone,
            address = excluded.address,
            city = excluded.city,
            tax_number = excluded.tax_number,
            credit_limit = excluded.credit_limit,
            current_debt = excluded.current_debt,
            total_sales = excluded.total_sales,
            is_active = excluded.is_active,
            updated_at = excluded.updated_at
          ''',
          <Object?>[
            id,
            record['store_id'] ?? storeId,
            record['code']?.toString() ?? '',
            record['name']?.toString() ?? '',
            record['email'],
            record['phone'],
            record['address'],
            record['city'],
            record['tax_number'],
            _scaled(record['credit_limit']),
            _scaled(record['current_debt']),
            _scaled(record['total_sales']),
            _bool(record['is_active'], fallback: true),
          ],
        );
      case 'stock':
        final productId = record['product_id']?.toString();
        final locationId = record['location_id']?.toString();
        if (productId == null ||
            productId.isEmpty ||
            locationId == null ||
            locationId.isEmpty) {
          return;
        }
        await _ensureProduct(executor, storeId: storeId, productId: productId);
        await _ensureLocation(
          executor,
          storeId: storeId,
          locationId: locationId,
        );
        final quantity = _scaled(record['quantity']);
        final reserved = _scaled(record['reserved_quantity']);
        await executor.rawInsert(
          '''
          INSERT INTO local_stock(
            id, store_id, product_id, location_id, quantity,
            reserved_quantity, last_updated
          ) VALUES (?, ?, ?, ?, ?, ?, datetime('now'))
          ON CONFLICT(product_id, location_id) DO UPDATE SET
            store_id = excluded.store_id,
            quantity = excluded.quantity,
            reserved_quantity = excluded.reserved_quantity,
            last_updated = excluded.last_updated
          ''',
          <Object?>[id, storeId, productId, locationId, quantity, reserved],
        );
      case 'invoices':
        await executor.rawInsert(
          '''
          INSERT INTO local_invoices(
            id, store_id, invoice_number, type, customer_id, invoice_date,
            due_date, total_amount, paid_amount, remaining_amount, status,
            created_by, is_placeholder
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
          ON CONFLICT(id) DO UPDATE SET
            store_id = excluded.store_id,
            invoice_number = excluded.invoice_number,
            type = excluded.type,
            customer_id = excluded.customer_id,
            invoice_date = excluded.invoice_date,
            due_date = excluded.due_date,
            total_amount = excluded.total_amount,
            paid_amount = excluded.paid_amount,
            remaining_amount = excluded.remaining_amount,
            status = excluded.status,
            created_by = excluded.created_by,
            is_placeholder = 0,
            updated_at = datetime('now')
          ''',
          <Object?>[
            id,
            record['store_id'] ?? storeId,
            record['invoice_number']?.toString() ?? 'LOCAL-$id',
            record['type']?.toString() ?? 'SALE',
            record['customer_id'],
            record['invoice_date']?.toString() ??
                DateTime.now().toUtc().toIso8601String(),
            record['due_date'],
            _scaled(record['total_amount']),
            _scaled(record['paid_amount']),
            _scaled(record['remaining_amount']),
            record['status']?.toString() ?? 'OPEN',
            record['created_by']?.toString() ?? '',
          ],
        );
      case 'invoice_items':
        final invoiceId = record['invoice_id']?.toString();
        final productId = record['product_id']?.toString();
        final quantity = _scaled(record['quantity']);
        if (invoiceId == null ||
            invoiceId.isEmpty ||
            productId == null ||
            productId.isEmpty ||
            quantity <= 0) {
          return;
        }
        await _ensureInvoice(executor, storeId: storeId, invoiceId: invoiceId);
        await _ensureProduct(executor, storeId: storeId, productId: productId);
        await executor.rawInsert(
          '''
          INSERT INTO local_invoice_items(
            id, invoice_id, product_id, quantity, quantity_unit_id, unit_price,
            discount_amount, tax_amount, line_total, batch_number, expiry_date,
            is_placeholder
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
          ON CONFLICT(id) DO UPDATE SET
            invoice_id = excluded.invoice_id,
            product_id = excluded.product_id,
            quantity = excluded.quantity,
            quantity_unit_id = excluded.quantity_unit_id,
            unit_price = excluded.unit_price,
            discount_amount = excluded.discount_amount,
            tax_amount = excluded.tax_amount,
            line_total = excluded.line_total,
            batch_number = excluded.batch_number,
            expiry_date = excluded.expiry_date,
            is_placeholder = 0
          ''',
          <Object?>[
            id,
            invoiceId,
            productId,
            quantity,
            record['quantity_unit_id']?.toString() ?? 'pcs',
            _scaled(record['unit_price']),
            _scaled(record['discount_amount']),
            _scaled(record['tax_amount']),
            _scaled(record['line_total']),
            record['batch_number'],
            record['expiry_date'],
          ],
        );
      case 'sales_returns':
        await executor.rawInsert(
          '''
          INSERT INTO local_sales_returns(
            id, store_id, return_number, original_invoice_id, reason,
            total_amount, refund_method, created_by, is_placeholder
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0)
          ON CONFLICT(id) DO UPDATE SET
            store_id = excluded.store_id,
            return_number = excluded.return_number,
            original_invoice_id = excluded.original_invoice_id,
            reason = excluded.reason,
            total_amount = excluded.total_amount,
            refund_method = excluded.refund_method,
            created_by = excluded.created_by,
            is_placeholder = 0
          ''',
          <Object?>[
            id,
            record['store_id'] ?? storeId,
            record['return_number']?.toString() ?? 'LOCAL-$id',
            record['original_invoice_id']?.toString() ?? '',
            record['reason'],
            _scaled(record['total_amount']),
            record['refund_method'],
            record['created_by']?.toString() ?? '',
          ],
        );
      case 'return_items':
        final returnId = record['return_id']?.toString();
        final quantity = _scaled(record['quantity']);
        if (returnId == null || returnId.isEmpty || quantity <= 0) return;
        await _ensureReturn(executor, storeId: storeId, returnId: returnId);
        await executor.rawInsert(
          '''
          INSERT INTO local_return_items(
            id, return_id, product_id, quantity, unit_price, line_total,
            invoice_item_id, quantity_unit_id, return_condition
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET
            return_id = excluded.return_id,
            product_id = excluded.product_id,
            quantity = excluded.quantity,
            unit_price = excluded.unit_price,
            line_total = excluded.line_total,
            invoice_item_id = excluded.invoice_item_id,
            quantity_unit_id = excluded.quantity_unit_id,
            return_condition = excluded.return_condition
          ''',
          <Object?>[
            id,
            returnId,
            record['product_id']?.toString() ?? '',
            quantity,
            _scaled(record['unit_price']),
            _scaled(record['line_total']),
            record['invoice_item_id'],
            record['quantity_unit_id'],
            record['return_condition'],
          ],
        );
      case 'customer_ledgers':
        final customerId = record['customer_id']?.toString();
        if (customerId == null || customerId.isEmpty) return;
        await executor.rawInsert(
          '''
          INSERT INTO local_customer_ledgers(
            id, store_id, customer_id, type, amount, reference_id,
            description, created_by, created_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET
            store_id = excluded.store_id,
            customer_id = excluded.customer_id,
            type = excluded.type,
            amount = excluded.amount,
            reference_id = excluded.reference_id,
            description = excluded.description,
            created_by = excluded.created_by
          ''',
          <Object?>[
            id,
            storeId,
            customerId,
            record['type']?.toString() ?? 'SALE',
            _scaled(record['amount']),
            record['reference_id'],
            record['description'],
            record['created_by']?.toString() ?? '',
            record['created_at']?.toString() ??
                DateTime.now().toUtc().toIso8601String(),
          ],
        );
    }
  }

  /// Applies a synchronized tombstone to the normalized tables.
  ///
  /// Commercial history is never deleted: products, customers, locations and
  /// invoices are marked inactive or deleted, and invoice lines and stock
  /// movements stay. Only balance rows and lines lose their row.
  static Future<void> projectDeletion(
    DatabaseExecutor executor, {
    required String tableName,
    required String recordId,
  }) async {
    switch (tableName) {
      case 'products':
        await executor.update(
          'local_products',
          <String, Object?>{
            'is_active': 0,
            'deleted_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: <Object?>[recordId],
        );
      case 'customers':
        await executor.update(
          'local_customers',
          <String, Object?>{'is_active': 0},
          where: 'id = ?',
          whereArgs: <Object?>[recordId],
        );
      case 'locations':
        await executor.update(
          'local_locations',
          <String, Object?>{'is_active': 0},
          where: 'id = ?',
          whereArgs: <Object?>[recordId],
        );
      case 'invoices':
        await executor.update(
          'local_invoices',
          <String, Object?>{'status': 'DELETED'},
          where: 'id = ?',
          whereArgs: <Object?>[recordId],
        );
      case 'stock':
        await executor.delete(
          'local_stock',
          where: 'id = ?',
          whereArgs: <Object?>[recordId],
        );
      case 'product_units':
        await executor.delete(
          'local_product_units',
          where: 'id = ?',
          whereArgs: <Object?>[recordId],
        );
      case 'invoice_items':
        await executor.delete(
          'local_invoice_items',
          where: 'id = ?',
          whereArgs: <Object?>[recordId],
        );
      case 'sales_returns':
        await executor.delete(
          'local_sales_returns',
          where: 'id = ?',
          whereArgs: <Object?>[recordId],
        );
      case 'return_items':
        await executor.delete(
          'local_return_items',
          where: 'id = ?',
          whereArgs: <Object?>[recordId],
        );
      case 'customer_ledgers':
        await executor.delete(
          'local_customer_ledgers',
          where: 'id = ?',
          whereArgs: <Object?>[recordId],
        );
    }
  }

  static Future<void> _ensureProduct(
    DatabaseExecutor executor, {
    required String storeId,
    required String productId,
  }) async {
    final rows = await executor.query(
      'local_products',
      columns: <String>['id'],
      where: 'id = ?',
      whereArgs: <Object?>[productId],
      limit: 1,
    );
    if (rows.isNotEmpty) return;
    await executor.insert('local_products', <String, Object?>{
      'id': productId,
      'store_id': storeId,
      'name': '',
      'primary_unit_id': 'pcs',
      'default_sale_price': 0,
      'is_active': 0,
      'is_placeholder': 1,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Future<void> _ensureLocation(
    DatabaseExecutor executor, {
    required String storeId,
    required String locationId,
  }) async {
    final rows = await executor.query(
      'local_locations',
      columns: <String>['id'],
      where: 'id = ?',
      whereArgs: <Object?>[locationId],
      limit: 1,
    );
    if (rows.isNotEmpty) return;
    await executor.insert('local_locations', <String, Object?>{
      'id': locationId,
      'store_id': storeId,
      'code': 'location-$locationId',
      'name': '',
      'is_default': 0,
      'is_active': 1,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Future<void> _ensureInvoice(
    DatabaseExecutor executor, {
    required String storeId,
    required String invoiceId,
  }) async {
    final rows = await executor.query(
      'local_invoices',
      columns: <String>['id'],
      where: 'id = ?',
      whereArgs: <Object?>[invoiceId],
      limit: 1,
    );
    if (rows.isNotEmpty) return;
    await executor.insert('local_invoices', <String, Object?>{
      'id': invoiceId,
      'store_id': storeId,
      'invoice_number': 'LOCAL-PENDING-$invoiceId',
      'type': 'SALE',
      'invoice_date': DateTime.now().toUtc().toIso8601String(),
      'created_by': '',
      'is_placeholder': 1,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Future<void> _ensureReturn(
    DatabaseExecutor executor, {
    required String storeId,
    required String returnId,
  }) async {
    final rows = await executor.query(
      'local_sales_returns',
      columns: <String>['id'],
      where: 'id = ?',
      whereArgs: <Object?>[returnId],
      limit: 1,
    );
    if (rows.isNotEmpty) return;
    await executor.insert('local_sales_returns', <String, Object?>{
      'id': returnId,
      'store_id': storeId,
      'return_number': 'LOCAL-PENDING-$returnId',
      'original_invoice_id': '',
      'is_placeholder': 1,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Future<void> _upsertSyncRecord(
    DatabaseExecutor executor,
    Map<String, Object?> record,
    String storeId,
    String tableName,
    String recordId,
    String now,
  ) {
    return upsertSyncRecord(
      executor,
      storeId: storeId,
      tableName: tableName,
      recordId: recordId,
      record: record,
      updatedAt: now,
      overwriteSynced: true,
    );
  }
}

int _scaled(Object? value, {int scale = 4}) {
  if (value == null) return 0;
  if (value is int && scale == 4) return value * Fixed4.scale;
  if (value is int) {
    return FixedDecimal.fromScaledInt(
      value * 1000000,
      scale: 6,
      precision: 18,
    ).sqliteValue;
  }
  return FixedDecimal.parse(
    value.toString(),
    scale: scale,
    precision: 18,
  ).sqliteValue;
}

FixedDecimal _dec(Object? value) =>
    FixedDecimal.parse(value.toString(), scale: 4, precision: 18);

int _bool(Object? value, {bool fallback = false}) {
  if (value == null) return fallback ? 1 : 0;
  if (value is bool) return value ? 1 : 0;
  if (value is num) return value == 0 ? 0 : 1;
  final text = value.toString().toLowerCase();
  return text == 'true' || text == '1' ? 1 : 0;
}

extension _Fixed4Decimal on Fixed4 {
  FixedDecimal toFixedDecimal() =>
      FixedDecimal.fromScaledInt(sqliteValue, scale: 4, precision: 18);
}
