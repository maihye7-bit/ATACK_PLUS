# Phase A — C2 design (data structure and snapshot allowlist)

**Status:** **Approved in writing by the owner on 2026-12-14:** option A for `audit_logs.action`, the allowlist in §3 table by table, contact fields out, and the two JSON fields out. **Implemented** by `supabase/migrations/20261214120000_phase_a_c2_preflight.sql` and `supabase/migrations/20261214120100_phase_a_c2_conflict_structure.sql`. See `PHASE_A_C2_REPORT.md`.
**Branch:** `work/phase-a-foundation`. **Date:** 2026-12-14. **Input:** contract revision 3, approved 2026-12-14.
**Scope:** the `sync_conflicts` structure, the new `sync_conflict_events` table, indexes, and the exact per-table snapshot field allowlist.
**Out of scope:** detection logic (C3), resolution logic (C4), acceptance (C5).

## 1. What the owner asked for in C2

1. The data structure first, reviewed before C3.
2. A precise allowlist per table, not a general rule such as "names, prices, quantities".
3. No SQL until the structure and the allowlist are approved.

This document answers item 2 and prepares item 1. It contains no executable SQL.

## 2. Target tables per domain

A conflict names one target row. These are the only allowed targets:

| Domain | Target table | Why this row |
|---|---|---|
| `INVENTORY` | `stock` | Holds `quantity`, `reserved_quantity` and the generated `available_quantity` per product and location. |
| `INVENTORY` | `inventory_batches` | The per-batch balance, when the store uses batches. |
| `INVOICE` | `invoices`, `invoice_items` | The posted invoice and its lines. |
| `CUSTOMER_DEBT` | `customers` | Holds `current_debt`. |
| `CUSTOMER_DEBT` | `customer_ledgers`, `customer_payments`, `payment_allocations` | The ledger rows, the payment and its allocation that make an operation invalid. |
| `SUPPLIER_DEBT` | `suppliers` | Holds `current_debt`. |
| `SUPPLIER_DEBT` | `supplier_ledger`, `supplier_payments` | The ledger rows and the payment. |
| `PRICE` | `products`, `product_seller_discount_limits`, `sale_price_audit_snapshots` | The current price, the seller ceiling and the price evidence of the sale line. |

A target table that is not in this table is rejected at insert. `users`, `devices`, `device_credentials`, `stores` and `audit_logs` are never targets.

## 3. Snapshot allowlist per table

Rule: a column is allowed only when it is needed to decide the conflict, and it is a code, a name, a quantity, a price, an amount, a status, a date, an identity or a reference. Everything else is dropped before the row is stored.

A free-text column is dropped even when the target table owns it, unless the table below lists it. Text that is kept is truncated to 500 characters.

### 3.1 `products`

- **Allowed:** `id`, `store_id`, `barcode`, `name`, `category_id`, `brand_id`, `primary_unit_id`, `cost_price`, `default_sale_price`, `tax_rate`, `minimum_stock`, `max_stock`, `is_active`, `deleted_at`, `created_at`, `updated_at`.
- **Dropped:** `description` (free text, not needed to decide a price conflict), `weight`, `length`, `width`, `height` (shipping data, not needed), `expiry_enabled`, `batch_enabled` (flags, not needed).

### 3.2 `stock`

- **Allowed:** `id`, `product_id`, `location_id`, `quantity`, `reserved_quantity`, `available_quantity`, `last_updated`.
- **Dropped:** none.

### 3.3 `inventory_batches`

- **Allowed:** `id`, `store_id`, `product_id`, `batch_number`, `quantity`, `reserved_quantity`, `available_quantity`, `expiry_date`, `cost_per_unit`, `created_at`, `updated_at`.
- **Dropped:** none.

### 3.4 `invoices`

- **Allowed:** `id`, `store_id`, `invoice_number`, `type`, `customer_id`, `supplier_id`, `invoice_date`, `due_date`, `subtotal`, `discount_total`, `tax_total`, `total_amount`, `paid_amount`, `remaining_amount`, `payment_method`, `status`, `deleted_at`, `created_by`, `created_at`, `updated_at`.
- **Dropped:** `notes` (free text), `device_sync_id`, `is_synced`, `sync_status`, `synced_at` (transport state, not business state).

### 3.5 `invoice_items`

- **Allowed:** `id`, `invoice_id`, `product_id`, `quantity`, `quantity_unit_id`, `unit_price`, `cost_per_unit`, `discount_percent`, `discount_amount`, `tax_rate`, `tax_amount`, `line_total`, `batch_number`, `expiry_date`, `created_at`.
- **Dropped:** `is_synced`, `sync_status`, `synced_at`.

### 3.6 `customers`

- **Allowed:** `id`, `store_id`, `code`, `name`, `credit_limit`, `current_debt`, `total_sales`, `is_active`, `created_at`, `updated_at`.
- **Dropped:** `email`, `phone`, `address`, `city`, `tax_number` (personal contact data, not needed), `sync_status`, `synced_at`.

### 3.7 `customer_payments`

- **Allowed:** `id`, `customer_id`, `amount`, `payment_method`, `reference_no`, `created_by`, `created_at`.
- **Dropped:** `notes` (free text), `device_sync_id`, `is_synced`, `sync_status`, `synced_at`, `updated_at`.

### 3.8 `customer_ledgers`

- **Allowed:** `id`, `customer_id`, `type`, `amount`, `balance`, `reference_id`, `created_by`, `created_at`.
- **Dropped:** `description` (free text), `device_sync_id`, `is_synced`, `sync_status`, `synced_at`.

### 3.9 `payment_allocations`

- **Allowed:** `id`, `payment_id`, `invoice_id`, `allocated_amount`, `created_at`.
- **Dropped:** none.

### 3.10 `suppliers`

- **Allowed:** `id`, `store_id`, `code`, `name`, `current_debt`, `is_active`, `created_at`, `updated_at`.
- **Dropped:** `email`, `phone`, `address`, `city`, `tax_number`, `contact_person`, `payment_terms` (personal or free text), `sync_status`, `synced_at`.

### 3.11 `supplier_payments`

- **Allowed:** `id`, `supplier_id`, `amount`, `payment_method`, `reference_no`, `created_by`, `created_at`.
- **Dropped:** `notes`, `device_sync_id`, `is_synced`, `sync_status`, `synced_at`, `updated_at`.

### 3.12 `supplier_ledger`

- **Allowed:** `id`, `supplier_id`, `type`, `amount`, `balance`, `reference_id`, `created_by`, `created_at`.
- **Dropped:** `description`, `device_sync_id`, `is_synced`, `sync_status`, `synced_at`.

### 3.13 `product_seller_discount_limits`

- **Allowed:** `id`, `store_id`, `product_id`, `max_discount_percent`, `updated_by`, `updated_at`.
- **Dropped:** none.

### 3.14 `sale_price_audit_snapshots`

- **Allowed:** `id`, `store_id`, `invoice_id`, `invoice_item_id`, `product_id`, `seller_user_id`, `event_type`, `quantity`, `unit_id`, `list_unit_price`, `actual_unit_price`, `line_discount_amount`, `effective_unit_price`, `discount_percent`, `recorded_at`.
- **Dropped:** `old_values_json`, `new_values_json`. They hold arbitrary JSON. Copying them would bypass the allowlist. If C4 needs one of their keys, that key is promoted to a typed column first, by a separate decision.

### 3.15 `stock_movements` — evidence only, not a target

`stock_movements` is not a conflict target. It is read inside the transaction to prove the shortfall. Its `reason` column is free text and is never copied into a snapshot.

## 4. Forbidden names and types, independent of table

The insert path rejects a snapshot in these cases, even if a future column list allowed it:

1. The column name contains `password`, `secret`, `token`, `hash`, `credential`, `api_key`, `jwt` or `session`.
2. The table is one of: `users`, `devices`, `device_credentials`, `stores`, `audit_logs`, `sync_conflicts`, `sync_conflict_events`.
3. The value is a JSON column or an array. Only scalar columns are copied.
4. The column is not in the allowlist for that table.

Point 1 is a second guard. It must not be used as the main rule: the main rule is the allowlist.

## 5. Snapshot shape and hashes

1. A snapshot is a JSON object of the allowed columns only.
2. Keys are sorted. Values keep their stored type.
3. `base_record_hash` = SHA-256 of the canonical `base_record_json` text. `current_record_hash` = SHA-256 of the canonical `current_record_json` text.
4. `conflict_fingerprint` = SHA-256 over `store_id`, `table_name`, `record_uuid`, `operation_id`, `base_record_hash`, `current_record_hash`, joined with `|`. The contract §2 and §4 use this definition.
5. A snapshot is immutable after insert. No update path writes `local_record_json` or `remote_record_json`. The fingerprint trigger enforces this rule: on update it recomputes the fingerprint and rejects a change to the snapshot pair, `store_id`, `table_name`, `record_uuid` or `operation_id`. It also rejects an inserted fingerprint that does not match its snapshots. A new remote state must create a new conflict row.

The two existing columns keep their names (`local_record_json` = device base snapshot, `remote_record_json` = stored current snapshot). C2 does not rename them; a rename would break the client Pull. The contract's terms map to them.

## 6. Anomaly found while preparing the allowlist: `audit_logs.action`

`audit_logs.action` has a check constraint with exactly six values: `CREATE`, `UPDATE`, `DELETE`, `VOID`, `SYNC`, `SETTLE`. The initial schema held five; `20261202160300_business_returns_repair.sql` replaced the constraint with `audit_logs_action_check` and added `SETTLE`.

The contract writes five audit actions: `CONFLICT_DETECTED`, `CONFLICT_QUEUED`, `CONFLICT_OPENED`, `CONFLICT_RESOLVED`, `CONFLICT_CANCELLED`. **None of them can be stored today.** A detection would fail on the check constraint, or it would be silently mislabelled as `SYNC`.

Two options, for the owner:

| Option | Change | Effect |
|---|---|---|
| **A — extend the constraint** (recommended) | Drop and re-add `audit_logs_action_check` with the six current values plus the five `CONFLICT_*` values | The audit trail stays readable and filterable by action. Touches one shared check constraint, which is the same pattern the earlier migration used. Needs a full table check on an existing table. Re-adding must keep `SETTLE`. |
| B — keep `action = 'SYNC'` and put the event type in `new_values_json` | No schema change | The trail is harder to query, and "SYNC" covers both a replay and a cancellation. Not recommended for money and inventory. |

Option A is a C2 migration item. It is a data model change, so it needs approval before C2 starts, like the rest of §11.

Two more facts:

- `audit_logs.user_id` is `NOT NULL`. Detection therefore needs the authenticated user of the operation. That is the same user used for audit today, so no change is needed, but C3 must pass it.
- `audit_logs.device_id` is `TEXT`, while `sync_conflicts.device_id` will be `UUID`. Both can be written from the same source; no join is needed on that column.

## 7. C2 migration content — plan, not SQL

| # | Change | Note |
|---|---|---|
| 1 | `sync_conflicts`: add `operation_id`, `outbox_id`, `device_id`, `detected_by_user_id`, `conflict_fingerprint`, `resolution_request_hash`, `resolution_operation_id`, `cancellation_reason_code` | Contract §11. `conflict_fingerprint` starts nullable, is backfilled, then becomes `NOT NULL`. |
| 2 | `sync_conflicts.resolution_status`: add `QUEUED` and `CANCELLED` | Current list: `PENDING`, `ACCEPT_LOCAL`, `ACCEPT_REMOTE`, `MERGE`, `ACCEPT_DELETE`. No value is removed. |
| 3 | `audit_logs.action`: add the five `CONFLICT_*` values to `audit_logs_action_check`, keeping `CREATE`, `UPDATE`, `DELETE`, `VOID`, `SYNC` and `SETTLE` | Only after the owner approves §6 option A. Dropping `SETTLE` by mistake would break business returns. Test 12 covers this. |
| 4 | New table `sync_conflict_events` | Append-only. Conflict id, event type, actor, reason code, reason text, status before and after, created at. Owner-read RLS. No write grant to `authenticated`. |
| 5 | Unique index on `(store_id, conflict_fingerprint)` | Prevents a second row for the same operation and snapshots. |
| 6 | Queue index on `(store_id, table_name, record_uuid, created_at, id)` filtered to `QUEUED` | Gives the order in §4 of the contract. |
| 7 | Same-store composite foreign keys for `device_id`, `outbox_id` and `detected_by_user_id` | Same pattern as the existing device binding. |
| 8 | Reason-length check | 20–500 for a cancellation row, 5–500 otherwise. One constraint, two branches, per contract §7.1. |

### 7.1 Fail-closed preflight, before any structural DDL

The preflight function is created by `20261214120000_phase_a_c2_preflight.sql`. That file adds one function and changes no table. The structure migration calls the function before its first structural DDL. The structure transaction stops, and changes nothing, when any of these is true:

1. A target column named in §3 does not exist. The catalog is read, not assumed.
2. An allowlisted column is not a scalar column: `json`, `jsonb`, `ARRAY`, `bytea` or an array type.
3. `sync_conflicts` holds a row that would break the new `NOT NULL` fingerprint.
4. The current `resolution_status` check constraint differs from the expected list.
5. The single-`PENDING`-per-target unique index is missing.
6. A table named in §3 is missing from `information_schema`.

### 7.2 Replay safety

A second run must be a no-op: `IF NOT EXISTS` for columns, a guarded constraint swap, and index creation only when absent. The existing SQL smoke job replays the chain, so this is checked in CI.

## 8. Tests planned for C2 (design only)

1. Preflight stops on a missing allowed column and writes nothing.
2. Preflight stops when the fingerprint column would receive `NULL` for an existing row.
3. Migration applies once, then replays as a no-op.
4. The new status values pass the check constraint; an unknown value is still rejected.
5. A cancellation reason of 19 characters is rejected; 20 is accepted. A resolution reason of 4 characters is rejected; 5 is accepted.
6. `sync_conflicts` still rejects a second `PENDING` row for one target; two `QUEUED` rows are allowed.
7. The queue order is by `created_at`, then `id`.
8. `sync_conflict_events` rejects `UPDATE` and `DELETE` for `authenticated`.
9. A seller reads zero rows from `sync_conflicts` and `sync_conflict_events`.
10. `resolve_sync_conflict` still rejects the five money and inventory domains after the change.
11. The security catalog regression stays green.
12. `SETTLE` still passes the rebuilt `audit_logs_action_check`, so business returns keep working.
13. The SQLite client schema is untouched in C2.

Review follow-up (2026-12-14), added to the same test file:

14. The preflight rejects a non-scalar type on an allowlisted column.
15. `sync_conflict_events` rejects `DELETE` and `TRUNCATE`, and the row stays.
16. A snapshot update is rejected, a snapshot plus fingerprint update is rejected, and an inserted fingerprint that does not match its snapshots is rejected.
17. Every same-store key on `sync_conflicts` and `sync_conflict_events` accepts a same-store value and rejects another store's value.
18. The seller role mapping is proven: the only role ids are `owner` and `cashier` (`cashier` is the seller role, named البائع), the seller has no `sync.manage`, and the seller reads zero rows. The owner of another store also reads zero rows.

## 9. Owner decisions (2026-12-14) — all approved

| # | Item | Decision |
|---|---|---|
| 1 | `audit_logs.action` for conflict events | **Option A approved.** Add the five `CONFLICT_*` values and keep all six current values, including `SETTLE`. The rebuilt constraint is tested for all eleven values and for rejection of an unknown value. |
| 2 | Allowlist in §3, table by table | **Approved.** Only the listed columns are copied. An unlisted column is dropped. |
| 3 | `customers` and `suppliers` contact fields | **Approved:** `email`, `phone`, `address`, `city`, `tax_number` and `contact_person` stay out of snapshots. |
| 4 | `sale_price_audit_snapshots.old_values_json` and `new_values_json` | **Approved:** both stay out. |

Extra owner conditions, all applied: fail-closed preflight before DDL, no removal of a `resolution_status` value, the single-`PENDING` index stays, many `QUEUED` rows with a fixed order, no SQLite change, no write grant to `authenticated` on conflict events, and replay safety.

The invoice void RPC is not in C2. It stays deferred, as recorded in the contract §15.
