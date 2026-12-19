import 'package:sqflite_ffi/sqflite_ffi.dart';

/// Normalized local business tables for the device SQLite database.
///
/// The synchronization cache in `sync_records` stays the transport layer. The
/// `local_*` tables are the queryable business projection, plus the rows this
/// device creates offline (invoices, stock movements).
///
/// Money and quantities are exact: every 18,4 value is stored as the integer
/// scaled by 10^4, and every 18,6 conversion factor scaled by 10^6. Dart code
/// reads and writes them through `Fixed4`/`FixedDecimal`; no `double` is used.
class LocalBusinessSchema {
  const LocalBusinessSchema._();

  /// Dependent-first order used when the projection is rebuilt from
  /// `sync_records`.
  static const List<String> projectionOrder = <String>[
    'products',
    'product_units',
    'locations',
    'customers',
    'stock',
    'invoices',
    'invoice_items',
    'sales_returns',
    'return_items',
    'customer_ledgers',
  ];

  static const List<String> statements = <String>[
    '''
    CREATE TABLE IF NOT EXISTS local_products (
      id TEXT PRIMARY KEY NOT NULL,
      store_id TEXT NOT NULL,
      name TEXT NOT NULL,
      barcode TEXT,
      description TEXT,
      category_id TEXT,
      brand_id TEXT,
      primary_unit_id TEXT NOT NULL,
      default_sale_price INTEGER NOT NULL DEFAULT 0
        CHECK (default_sale_price >= 0),
      is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
      is_placeholder INTEGER NOT NULL DEFAULT 0 CHECK (is_placeholder IN (0, 1)),
      deleted_at TEXT,
      created_at TEXT NOT NULL DEFAULT (datetime('now')),
      updated_at TEXT NOT NULL DEFAULT (datetime('now'))
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS idx_local_products_barcode
      ON local_products(store_id, barcode)
    ''',
    '''
    CREATE INDEX IF NOT EXISTS idx_local_products_name
      ON local_products(store_id, name)
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_product_units (
      id TEXT PRIMARY KEY NOT NULL,
      product_id TEXT NOT NULL
        REFERENCES local_products(id) ON DELETE CASCADE,
      unit_id TEXT NOT NULL,
      conversion_factor INTEGER NOT NULL CHECK (conversion_factor > 0),
      sale_price INTEGER CHECK (sale_price IS NULL OR sale_price >= 0),
      purchase_price INTEGER CHECK (purchase_price IS NULL OR purchase_price >= 0),
      is_primary INTEGER NOT NULL DEFAULT 0 CHECK (is_primary IN (0, 1)),
      is_default INTEGER NOT NULL DEFAULT 0 CHECK (is_default IN (0, 1)),
      created_at TEXT NOT NULL DEFAULT (datetime('now')),
      UNIQUE (product_id, unit_id)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS idx_local_product_units_product
      ON local_product_units(product_id)
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_locations (
      id TEXT PRIMARY KEY NOT NULL,
      store_id TEXT NOT NULL,
      code TEXT NOT NULL,
      name TEXT NOT NULL DEFAULT '',
      is_default INTEGER NOT NULL DEFAULT 0 CHECK (is_default IN (0, 1)),
      is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
      UNIQUE (store_id, code)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_customers (
      id TEXT PRIMARY KEY NOT NULL,
      store_id TEXT NOT NULL,
      code TEXT NOT NULL DEFAULT '',
      name TEXT NOT NULL DEFAULT '',
      email TEXT,
      phone TEXT,
      address TEXT,
      city TEXT,
      tax_number TEXT,
      credit_limit INTEGER NOT NULL DEFAULT 0 CHECK (credit_limit >= 0),
      current_debt INTEGER NOT NULL DEFAULT 0 CHECK (current_debt >= 0),
      total_sales INTEGER NOT NULL DEFAULT 0 CHECK (total_sales >= 0),
      is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
      updated_at TEXT NOT NULL DEFAULT (datetime('now'))
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS idx_local_customers_store
      ON local_customers(store_id, name)
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_stock (
      id TEXT PRIMARY KEY NOT NULL,
      store_id TEXT NOT NULL,
      product_id TEXT NOT NULL
        REFERENCES local_products(id) ON DELETE CASCADE,
      location_id TEXT NOT NULL
        REFERENCES local_locations(id) ON DELETE CASCADE,
      quantity INTEGER NOT NULL DEFAULT 0,
      reserved_quantity INTEGER NOT NULL DEFAULT 0
        CHECK (reserved_quantity >= 0),
      last_updated TEXT NOT NULL DEFAULT (datetime('now')),
      UNIQUE (product_id, location_id)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS idx_local_stock_store
      ON local_stock(store_id, product_id)
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_invoices (
      id TEXT PRIMARY KEY NOT NULL,
      store_id TEXT NOT NULL,
      invoice_number TEXT NOT NULL,
      type TEXT NOT NULL CHECK (type IN ('SALE', 'PURCHASE')),
      customer_id TEXT,
      invoice_date TEXT NOT NULL,
      due_date TEXT,
      subtotal INTEGER NOT NULL DEFAULT 0,
      discount_total INTEGER NOT NULL DEFAULT 0,
      tax_total INTEGER NOT NULL DEFAULT 0,
      total_amount INTEGER NOT NULL DEFAULT 0,
      paid_amount INTEGER NOT NULL DEFAULT 0,
      remaining_amount INTEGER NOT NULL DEFAULT 0,
      payment_method TEXT
        CHECK (payment_method IS NULL OR payment_method IN
          ('CASH', 'CARD', 'BANK_TRANSFER', 'MOBILE')),
      notes TEXT,
      created_by TEXT NOT NULL DEFAULT '',
      status TEXT NOT NULL DEFAULT 'OPEN'
        CHECK (status IN
          ('DRAFT', 'OPEN', 'PAID', 'PARTIAL', 'CANCELLED', 'DELETED')),
      sync_status TEXT NOT NULL DEFAULT 'PENDING'
        CHECK (sync_status IN ('SYNCED', 'PENDING', 'ERROR', 'CONFLICT')),
      synced_at TEXT,
      stock_released INTEGER NOT NULL DEFAULT 0
        CHECK (stock_released IN (0, 1)),
      is_placeholder INTEGER NOT NULL DEFAULT 0 CHECK (is_placeholder IN (0, 1)),
      created_at TEXT NOT NULL DEFAULT (datetime('now')),
      updated_at TEXT NOT NULL DEFAULT (datetime('now')),
      UNIQUE (store_id, invoice_number)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS idx_local_invoices_customer
      ON local_invoices(store_id, customer_id)
    ''',
    '''
    CREATE INDEX IF NOT EXISTS idx_local_invoices_sync
      ON local_invoices(store_id, sync_status)
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_invoice_items (
      id TEXT PRIMARY KEY NOT NULL,
      invoice_id TEXT NOT NULL
        REFERENCES local_invoices(id) ON DELETE CASCADE,
      product_id TEXT NOT NULL
        REFERENCES local_products(id) ON DELETE CASCADE,
      quantity INTEGER NOT NULL CHECK (quantity > 0),
      quantity_unit_id TEXT NOT NULL,
      unit_price INTEGER NOT NULL CHECK (unit_price >= 0),
      cost_per_unit INTEGER NOT NULL DEFAULT 0,
      discount_amount INTEGER NOT NULL DEFAULT 0
        CHECK (discount_amount >= 0),
      tax_amount INTEGER NOT NULL DEFAULT 0,
      line_total INTEGER NOT NULL,
      batch_number TEXT,
      expiry_date TEXT,
      is_placeholder INTEGER NOT NULL DEFAULT 0 CHECK (is_placeholder IN (0, 1)),
      created_at TEXT NOT NULL DEFAULT (datetime('now'))
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS idx_local_invoice_items_invoice
      ON local_invoice_items(invoice_id)
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_stock_movements (
      id TEXT PRIMARY KEY NOT NULL,
      store_id TEXT NOT NULL,
      product_id TEXT NOT NULL
        REFERENCES local_products(id) ON DELETE CASCADE,
      location_id TEXT NOT NULL
        REFERENCES local_locations(id) ON DELETE CASCADE,
      type TEXT NOT NULL CHECK (type IN
        ('IN', 'OUT', 'ADJUSTMENT', 'RETURN_IN', 'RETURN_OUT',
         'TRANSFER_OUT', 'TRANSFER_IN', 'TRANSFER_RETURN')),
      quantity INTEGER NOT NULL CHECK (quantity > 0),
      unit_id TEXT NOT NULL,
      cost_per_unit INTEGER NOT NULL DEFAULT 0,
      total_value INTEGER NOT NULL DEFAULT 0,
      reference_id TEXT,
      reference_type TEXT CHECK (reference_type IS NULL OR reference_type IN
        ('invoice', 'purchase', 'adjustment', 'return', 'transfer')),
      reason TEXT,
      user_id TEXT NOT NULL DEFAULT '',
      operation_id TEXT,
      sync_status TEXT NOT NULL DEFAULT 'PENDING'
        CHECK (sync_status IN ('SYNCED', 'PENDING', 'ERROR', 'CONFLICT')),
      created_at TEXT NOT NULL DEFAULT (datetime('now'))
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS idx_local_stock_movements_reference
      ON local_stock_movements(reference_type, reference_id)
    ''',
    '''
    CREATE INDEX IF NOT EXISTS idx_local_stock_movements_operation
      ON local_stock_movements(operation_id)
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_sales_returns (
      id TEXT PRIMARY KEY NOT NULL,
      store_id TEXT NOT NULL,
      return_number TEXT NOT NULL DEFAULT '',
      original_invoice_id TEXT NOT NULL,
      reason TEXT,
      total_amount INTEGER NOT NULL DEFAULT 0,
      refund_method TEXT,
      created_by TEXT NOT NULL DEFAULT '',
      is_placeholder INTEGER NOT NULL DEFAULT 0 CHECK (is_placeholder IN (0, 1)),
      created_at TEXT NOT NULL DEFAULT (datetime('now'))
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_return_items (
      id TEXT PRIMARY KEY NOT NULL,
      return_id TEXT NOT NULL
        REFERENCES local_sales_returns(id) ON DELETE CASCADE,
      product_id TEXT NOT NULL,
      quantity INTEGER NOT NULL CHECK (quantity > 0),
      unit_price INTEGER NOT NULL DEFAULT 0,
      line_total INTEGER NOT NULL DEFAULT 0,
      invoice_item_id TEXT,
      quantity_unit_id TEXT,
      return_condition TEXT,
      created_at TEXT NOT NULL DEFAULT (datetime('now'))
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_customer_ledgers (
      id TEXT PRIMARY KEY NOT NULL,
      store_id TEXT NOT NULL,
      customer_id TEXT NOT NULL,
      type TEXT NOT NULL,
      amount INTEGER NOT NULL,
      reference_id TEXT,
      description TEXT,
      created_by TEXT NOT NULL DEFAULT '',
      created_at TEXT NOT NULL DEFAULT (datetime('now'))
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS idx_local_customer_ledgers_customer
      ON local_customer_ledgers(store_id, customer_id)
    ''',
  ];

  /// Creates every normalized table. Safe to run on an existing database.
  static Future<void> create(DatabaseExecutor database) async {
    for (final statement in statements) {
      await database.execute(statement);
    }
  }
}
