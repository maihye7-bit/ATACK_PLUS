# ATACK PLUS — Phase 3 RPC Integration Guide

## Apply Order

1. Ensure `POSTGRES_SCHEMA_PHASE1_FIXED.sql` is applied (Phase 1 base schema)
2. Ensure `ATACK_PLUS_PHASE2_BUSINESS_RPCS.sql` is applied (Phase 2 atomic operations)
3. Apply `ATACK_PLUS_PHASE3_RETURNS_INVENTORY_ACCOUNTING.sql`
4. Apply `ATACK_PLUS_BUSINESS_RETURNS_REPAIR.sql`
5. Apply `ATACK_PLUS_PURCHASE_RECEIVING_EXTENSIONS.sql`
6. Apply `ATACK_PLUS_PURCHASE_AMENDMENTS.sql`
7. Apply `ATACK_PLUS_PURCHASE_RETURN_RECEIPT_LINK.sql`
8. Run Phase 3 and business regression tests in `TEST_PLAN_PHASE3_UPDATED.md` before connecting Flutter

Do not apply this migration to production before a full backup and staging validation.

## New Tables Added in Phase 3

| Table | Purpose |
|-------|---------|
| `purchase_returns` | Purchase returns header |
| `purchase_return_items` | Purchase return line items |
| `stock_adjustments` | Manual stock adjustments |
| `inventory_batches` | Batch/lot tracking with expiry |
| `stock_alerts` | Low stock and expiry alerts |
| `chart_of_accounts` | Double-entry accounting chart |
| `journal_entries` | Accounting journal entries |
| `general_ledger` | General ledger details |

## New RPC Functions

### 1. Sales Return

**RPC**: `process_sale_return`

**Arguments**:
- `p_store_id`: store UUID
- `p_operation_id`: stable UUID for idempotency
- `p_payload`: JSON object

**Payload Structure**:
```json
{
  "id": "uuid-of-return",
  "invoice_id": "original-invoice-uuid",
  "return_number": "RET-001",
  "refund_method": "CREDIT|CASH|OWNER_SETTLEMENT",
  "return_condition": "GOOD|DEFECTIVE|UNSALEABLE",
  "reason": "Customer requested return",
  "items": [
    {
      "product_id": "product-uuid",
      "quantity": 2,
      "unit_id": "pcs",
      "invoice_item_id": "original-invoice-item-uuid",
      "unit_price": 50.0000,
      "batch_number": "BATCH-001",
      "expiry_date": "2026-12-31T00:00:00Z"
    }
  ]
}
```

**Returns**:
```json
{
  "success": true,
  "replayed": false,
  "return_id": "uuid",
  "total_amount": 100.0000,
  "applied_to_debt": 0.0000,
  "customer_credit_created": 100.0000,
  "cash_refunded": 0.0000,
  "owner_settlement_pending": false
}
```

**Behavior**:
- Creates sales return record
- If `return_condition = "GOOD"`: increases stock, creates `RETURN_IN` movement
- If `return_condition IN ('DEFECTIVE', 'UNSALEABLE')`: records return without stock increase
- Binds the return to the original invoice line and caps returned quantity at the unreturned sold quantity.
- Uses the original line's net sale value and original cost snapshot; caller-supplied price is not trusted.
- GOOD items increase stock at original cost; DEFECTIVE/UNSALEABLE items are recorded without increasing saleable stock.
- `CREDIT` requires a customer account; it clears outstanding debt first and records any excess as customer credit.
- `CASH` requires `sales.return.settle` (or owner authority); it clears outstanding debt first and records only the remainder as cash paid.
- `OWNER_SETTLEMENT` is for invoices without a customer account; it records the full amount as a store liability, not a customer or fake account.
- The return stock location is derived from the original sale movements; the client-supplied location is not trusted.
- The return RPC atomically balances its refund/liability and inventory/COGS entries; the later owner payout separately clears the liability to cash.

### 2. Anonymous Return Cash Settlement

**RPC**: `process_customer_return_settlement`

Owners call this after paying an outstanding anonymous return in cash:

```json
{
  "return_id": "uuid-of-owner-settled-return"
}
```

The RPC requires `users.manage`, posts a balanced debit to account `2110` and credit to cash account `1000`, records the owner and timestamp, and rejects a second payout. Replaying the same operation ID is idempotent.

### 2. Purchase Return

**RPC**: `process_purchase_return`

**Arguments**:
- `p_store_id`: store UUID
- `p_operation_id`: stable UUID for idempotency
- `p_payload`: JSON object

**Payload Structure**:
```json
{
  "id": "uuid-of-return",
  "purchase_id": "original-purchase-uuid",
  "return_number": "PUR-RET-001",
  "refund_method": "CREDIT|CASH|BANK_TRANSFER|MOBILE",
  "reference_no": "REF-123",
  "reason": "Damaged goods",
  "items": [
    {
      "product_id": "product-uuid",
      "quantity": 10,
      "unit_id": "pcs",
      "purchase_item_id": "original-purchase-item-uuid",
      "unit_price": 75.0000,
      "batch_number": "BATCH-002",
      "expiry_date": "2026-11-15T00:00:00Z"
    }
  ]
}
```

**Returns**:
```json
{
  "success": true,
  "replayed": false,
  "return_id": "uuid",
  "total_amount": 750.0000
}
```

**Behavior**:
- Binds the return to the original accepted receipt line and caps quantity at accepted (including approved excess) quantities not already returned.
- A substitute return must pass `purchase_receipt_item_id` so the actual substitute product is removed.
- Uses the original receipt unit, cost and supplier price snapshots; caller-supplied price is not trusted.
- Decreases available stock with a `RETURN_OUT` movement.
- Reduces supplier debt first; any excess becomes supplier credit.
- Automatic cash/bank payouts are disabled; no supplier payment is created by a return.

### 3. Stock Adjustment

**RPC**: `process_stock_adjustment`

**Arguments**:
- `p_store_id`: store UUID
- `p_operation_id`: stable UUID for idempotency
- `p_payload`: JSON object

**Payload Structure**:
```json
{
  "id": "uuid-of-adjustment",
  "product_id": "product-uuid",
  "adjustment_number": "ADJ-2026-001",
  "adjustment_type": "INCREASE|DECREASE",
  "reason": "Physical count discrepancy",
  "quantity": 5,
  "unit_id": "pcs",
  "cost_per_unit": 100.0000,
  "refund_method": "CREDIT"
}
```

**Returns**:
```json
{
  "success": true,
  "replayed": false,
  "adjustment_id": "uuid"
}
```

**Behavior**:
- Creates stock adjustment record
- Updates stock quantity (increase or decrease)
- Creates `ADJUSTMENT` stock movement
- Creates journal entry with proper debit/credit
- **Requires** `reason` field (mandatory)

### 4. Inventory Reports

**Reports**: `check_inventory_expiry`, `check_low_stock`

**Arguments**:
- `p_store_id`: store UUID

**Returns**:
- `check_inventory_expiry`: List of products expiring within 30 days
- `check_low_stock`: List of products below minimum stock

## Accounting Views

### Trial Balance View

```sql
SELECT * FROM v_trial_balance;
```

Returns: account_code, account_name, account_type, total_debit, total_credit, balance

### Balance Sheet View

```sql
SELECT * FROM v_balance_sheet;
```

Returns: Assets, Liabilities, Equity accounts with balances

### Income Statement View

```sql
SELECT * FROM v_income_statement;
```

Returns: Revenue and Expense accounts

## Permissions Required

| Operation | Required Permission |
|-----------|---------------------|
| Sales Return | `sales.write` |
| Purchase Return | `purchases.return` |
| Stock Adjustment | `inventory.adjust` |
| Check Expiry | `reports.view` |
| Check Low Stock | `reports.view` |

## Inventory Batch/Lot Tracking

### Enable Batch Tracking

Products can have `batch_enabled = true` to enable batch/lot tracking.

### Use Inventory Batches Table

```sql
SELECT * FROM inventory_batches WHERE store_id = $store_id;
```

Fields:
- `product_id`, `batch_number`, `quantity`, `expiry_date`, `cost_per_unit`
- `available_quantity` - calculated as `quantity - reserved_quantity`

### Generate Stock Alerts

```dart
// Flutter/Dart pseudo-code
final expiringSoon = await supabase.rpc('check_inventory_expiry', {
  'p_store_id': currentStoreId
});

final lowStock = await supabase.rpc('check_low_stock', {
  'p_store_id': currentStoreId
});

// Show alerts to user
for (final item in lowStock) {
  showInSnackBar('Low stock: ${item.product_name}');
}
```

## Journal Entries Flow

### Chart of Accounts Structure

Default accounts should be seeded:

| Code | Name | Type |
|------|------|------|
| 1000 | Cash | CURRENT_ASSET |
| 1100 | Bank | CURRENT_ASSET |
| 1200 | Inventory | ASSET |
| 2000 | Trade Payables | CURRENT_LIABILITY |
| 4000 | Sales Revenue | REVENUE |
| 5000 | Cost of Goods Sold | COST_OF_GOODS_SOLD |

### Journal Entry Creation

For sales:
- Debit: Cash/Bank (if paid) or Accounts Receivable
- Credit: Sales Revenue
- Credit: Tax Payable (if applicable)

For returns:
- Debit: Sales Returns (or Sales Revenue reverse)
- Credit: Accounts Receivable or Cash

For inventory adjustments:
- INCREASE: Credit Inventory
- DECREASE: Debit Inventory Adjustment

## Idempotency Handling

All Phase 3 RPCs support idempotency:

1. Generate UUID v7 for `operation_id` (includes timestamp + randomness)
2. Store in local SQLite outbox
3. Call RPC with same `operation_id`
4. First call: `success=true, replayed=false`
5. Retry with same payload: `success=true, replayed=true`
6. Retry with different payload: Error `Payload mismatch for idempotency key`

## Sync Integration

Phase 3 tables integrate with existing sync system:

1. New tables have RLS enabled
2. Tables are included in `apply_outbox_operation` allowlist if needed
3. `change_log` triggers fire automatically via `trg_log_change()`
4. Sync cursors work via `store_sync_counters`

## D3.2 Authenticated Sync API (current contract)

The authenticated mobile/desktop client must use the device-credential and delivery-page RPCs below. The older cursor-only Pull/ACK RPC overloads and the credential-only Pull/ACK overloads are not executable by `authenticated`; they remain only for trusted service-role paths.

### Device lifecycle

- `register_sync_device(p_target_user_id, p_device_name, p_device_type)`: owner with `sync.manage` registers a device for an active user in the same store. The response contains `device_id` and a one-time `device_token`.
- `rotate_sync_device_credential(p_device_id)`: owner rotates the credential. The previous token becomes invalid and any unacknowledged delivery issued under its old credential version must be pulled again.
- `revoke_sync_device(p_device_id)`: owner revokes the device credential. A revoked device cannot Pull or ACK.

Store the raw device token only in the platform secure credential store (Android Keystore / Windows protected credential storage). Never write it to logs, analytics, ordinary preferences, crash reports or Outbox payloads.

### Business writes

Authenticated sale and sale-return RPCs require `p_device_id` and `p_device_token` in addition to the store, operation ID and payload. The credential is a separate RPC argument; do not add it to the business payload or persist it with the Outbox operation. The token must belong to the authenticated user and the supplied store. Tokenless legacy overloads are not executable by `authenticated`.

### Pull page

Call:

```text
get_unsynced_records_page(
  p_store_id,
  p_device_id,
  p_table_name,
  p_device_token
)
```

The client does not send a cursor. The server owns the per-device/per-table checkpoint and returns a page shaped like:

```json
{
  "delivery_id": "server-issued-page-uuid",
  "table_name": "invoices",
  "event_count": 1,
  "has_more": false,
  "page_hash": "sha256-hex",
  "events": [
    {
      "event_type": "UPDATE",
      "table_name": "invoices",
      "record_uuid": "invoice-uuid",
      "operation": "UPDATE",
      "tombstone_id": null,
      "record_json": {},
      "sync_cursor": 123,
      "changed_at": "timestamp"
    }
  ]
}
```

The fixed page limit is 500 visible events. `has_more` refers only to events the user is authorized to receive. An empty response has `event_count = 0`, `has_more = false`, `delivery_id = null`, and `events = []`; hidden event counts and cursor values are not exposed.

### ACK page

Call:

```text
acknowledge_sync_cursor(
  p_store_id,
  p_device_id,
  p_table_name,
  p_delivery_id,
  p_device_token
)
```

The client must:
1. Apply the entire page inside one local database transaction.
2. Persist the Delivery ID in that same local transaction.
3. Commit successfully.
4. Only then send ACK.
5. Request the next page only after ACK succeeds.

If local application fails, do not ACK. If the local commit succeeds but the ACK response is lost, retry the same Delivery ID; the server ACK is idempotent. The server proves that it issued the page to the device; it cannot independently prove that the client committed the local transaction.

### Canonical Tombstone event

A Tombstone INSERT is returned as a logical DELETE:
- `event_type = DELETE` and `operation = DELETE`.
- `table_name` and `record_uuid` identify the original entity.
- `tombstone_id` identifies the Tombstone row and is distinct from the original `record_uuid`.
- `store_id`, `deleted_at` and `deleted_by` are included in `record_json`.

The client must reconcile by `store_id + table_name + record_uuid`, keep `tombstone_id` separately, and never let a stale UPDATE reactivate a tombstoned entity. Pull streams remain per-table; Tombstone is the authoritative delete signal when cross-table delivery order differs.

## Flutter Integration Example

```dart
class PurchaseReturnRepository {
  Future<PurchaseReturnResult> processPurchaseReturn({
    required String storeId,
    required String operationId,
    required PurchaseReturnPayload payload,
  }) async {
    final response = await Supabase.instance.client.rpc(
      'process_purchase_return',
      params: {
        'p_store_id': storeId,
        'p_operation_id': operationId,
        'p_payload': payload.toJson(),
      },
    );

    if (response['success']) {
      if (response['replayed']) {
        // Already processed, no action needed
        return PurchaseReturnResult.replayed();
      }
      return PurchaseReturnResult.success(
        returnId: response['return_id'],
        totalAmount: response['total_amount'],
      );
    }
    throw Exception(response['error']);
  }
}

class StockAdjustmentRepository {
  Future<void> processStockAdjustment({
    required String storeId,
    required String operationId,
    required StockAdjustmentPayload payload,
  }) async {
    final response = await Supabase.instance.client.rpc(
      'process_stock_adjustment',
      params: {
        'p_store_id': storeId,
        'p_operation_id': operationId,
        'p_payload': payload.toJson(),
      },
    );

    if (!response['success']) {
      throw Exception(response['error']);
    }
  }
}
```

## Testing Checklist Before Production

- [ ] Apply migration to clean staging database
- [ ] All new RPC functions compile without errors
- [ ] Test idempotency for each RPC
- [ ] Test store isolation (user A cannot access store B data)
- [ ] Test permission enforcement (role without permission cannot execute)
- [ ] Test debit/credit balance in journal entries
- [ ] Test negative stock prevention
- [ ] Test defect return (no stock increase)
- [ ] Test return credits customer/supplier balances without automatic cash payouts
- [ ] Test audit logs created for all operations
- [ ] Run Phase 3 test matrix and all tests pass
- [ ] Performance test: 100 returns < 5 seconds
- [ ] Backup and rollback plan tested

## Common Errors and Solutions

| Error | Cause | Solution |
|-------|-------|----------|
| "Missing permission" | User lacks required role | Assign correct role/permission |
| "Insufficient stock" | Return quantity > available | Check original sold quantity |
| "Payload mismatch for idempotency key" | Same operation_id used with different data | Generate new operation_id |
| "Cannot decrease stock below zero" | Adjustment quantity > current stock | Use lower quantity or investigate |
| "Reason for adjustment is required" | Empty reason field | Provide valid reason string |

## Roll Forward / Roll Back

**Roll Forward** (apply migration):
```bash
# Apply using Supabase CLI or psql
psql -h host -U user -d database -f ATACK_PLUS_PHASE3_RETURNS_INVENTORY_ACCOUNTING.sql
```

**Roll Back**:
```sql
-- Drop new tables in reverse order
DROP TABLE IF EXISTS general_ledger CASCADE;
DROP TABLE IF EXISTS journal_entries CASCADE;
DROP TABLE IF EXISTS chart_of_accounts CASCADE;
DROP TABLE IF EXISTS purchase_returns CASCADE;
DROP TABLE IF EXISTS purchase_return_items CASCADE;
DROP TABLE IF EXISTS stock_adjustments CASCADE;
DROP TABLE IF EXISTS inventory_batches CASCADE;
DROP TABLE IF EXISTS stock_alerts CASCADE;

-- Drop RPC functions
DROP FUNCTION IF EXISTS public.process_sale_return(UUID, UUID, JSONB);
DROP FUNCTION IF EXISTS public.process_purchase_return(UUID, UUID, JSONB);
DROP FUNCTION IF EXISTS public.process_stock_adjustment(UUID, UUID, JSONB);
DROP FUNCTION IF EXISTS public.check_inventory_expiry(UUID);
DROP FUNCTION IF EXISTS public.check_low_stock(UUID);

-- Drop RLS policies for new tables
DROP POLICY IF EXISTS purchase_returns_store_isolation ON purchase_returns;
DROP POLICY IF EXISTS purchase_return_items_store_isolation ON purchase_return_items;
-- ... (others)
```

---

🤖 Generated with [Claude Code](https://claude.com/claude-code)