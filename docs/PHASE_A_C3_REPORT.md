# Phase A — C3 report (conflict production)

**Status:** implemented, verified, committed and pushed on `work/phase-a-foundation` at `c8d6682`. **Not** deployed.
**Branch:** `work/phase-a-foundation` (the C3 branch was fast-forward merged at commit `801565e`; the C3 closure changes are committed in `c8d6682`).
**Baseline commits:** `f240d8c` (migration and tests), `23144df` (report), `801565e` (R1–R3 deferral and expected baselines), `c8d6682` (device-bound C3 money and price RPCs, closure evidence and report).
**Date:** 2026-12-15. **Input:** approved contract revision 3 (C1), C2 structure, and the owner's approved C3 closure plan (seven stages, three decisions).

## 1. What C3 adds

C3 produces conflicts for the five approved domains and stores them durably. Detection is bound to the commercial RPCs that own the affected rows. It is not bound to `apply_outbox_operation`.

Reason: `apply_outbox_operation` refuses every transaction-derived commercial table with `Table % is transaction-derived; use a dedicated atomic business RPC`. It has no path to `stock`, `invoices`, `customers`, `suppliers` or `products.default_sale_price`. A conflict produced there would be a conflict about nothing.

## 2. Option B as implemented

| Requirement | Implementation |
|---|---|
| `operation_id` is canonical | Every conflict row carries `operation_id`. The fingerprint uses it. |
| `operation_id` mandatory | `_record_sync_conflict` raises when it is NULL. The recorder refuses an operation that `processed_operations` does not hold for that store. |
| `outbox_id` nullable | Always `NULL` on the implemented paths. No synthetic Outbox row is created; the regression asserts `sync_outbox` count is unchanged. |
| No foreign key to `processed_operations` | Existence is checked inside the recorder with `23503` on failure. |
| C2 fingerprint uniqueness | Kept. `ON CONFLICT`/`unique_violation` returns the stored row instead of a second one. |
| Not `outbox_id` deduplication | Deduplication is `(store_id, conflict_fingerprint)` plus the per-operation lookup. |

## 3. Detection per domain (after C1 alignment)

A conflict exists only when the device declared a base state and a committed change made the operation invalid. No timestamp comparison is used. No Last Write Wins.

| Domain | Target | Trigger | Reason code |
|---|---|---|---|
| `INVENTORY` | `stock` | The summed base quantity of all lines of one product is not covered by the current unreserved balance, and the declared `expected_available_quantity` covered that summed quantity. | `INVENTORY_SHORTFALL_AFTER_COMMITTED_MOVEMENT` |
| `CUSTOMER_DEBT` | `customers` | Payment declares `expected_customer_debt` that covered the amount; the stored debt no longer covers it. | `CUSTOMER_DEBT_CHANGED_BY_COMMITTED_OPERATION` |
| `CUSTOMER_DEBT` | `invoices` | Allocation declares `expected_remaining_amount`; a committed operation settled that invoice fully or partly, so the allocation is invalid (C1 §3.3, acceptance test 7). | `INVOICE_SETTLED_BY_ANOTHER_OPERATION` |
| `INVOICE` | `invoices` | Allocation declares `expected_remaining_amount` and the invoice is now `CANCELLED` (voided after the device read its state, C1 §3.2). | `INVOICE_VOIDED_AFTER_BASE_STATE` |
| `SUPPLIER_DEBT` | `suppliers` | Payment declares `expected_supplier_debt` that covered the amount; the stored debt no longer covers it. | `SUPPLIER_DEBT_CHANGED_BY_COMMITTED_OPERATION` |
| `PRICE` | `products` | `expected_default_sale_price` differs from the stored `default_sale_price`. | `STALE_PRODUCT_PRICE` |

The former `INVOICE_ALREADY_SETTLED` classification is removed. A payment on a fully settled invoice is now a `CUSTOMER_DEBT` conflict on the invoice row, exactly like a partly settled invoice.

Not a conflict, verified by test:

- A shortfall with no declared base balance. The existing rejection is unchanged.
- An allocation to a cancelled invoice without `expected_remaining_amount`. It is a plain rejection; no conflict is guessed.
- Two correct independent customer payments. Both apply; no row is created.
- Automatic allocation without a declared invoice base. The server never guesses an `INVOICE` conflict.
- A seller line above the discount ceiling. It stays a permission rejection and never reaches the recorder.

**Invoice void and amendment.** No invoice void or line-amendment RPC exists in C3 scope; both stay part of later work (contract §15, C4). The voided case is tested with a `CANCELLED` invoice fixture as the owner approved. Line-amendment detection has no producer in C3 and no fixture is invented for it; it is recorded as an open item for C4 below.

### 3.1 Base-state payload fields

| RPC | Field | Level |
|---|---|---|
| `process_sale_invoice` | `expected_available_quantity` | per item |
| `process_customer_payment` | `expected_customer_debt` | payload root |
| `process_customer_payment` | `expected_remaining_amount` | per allocation |
| `process_supplier_payment` | `expected_supplier_debt` | payload root |
| `process_product_price_update` | `expected_default_sale_price` | payload root (required) |

A caller that omits the field keeps today's behavior exactly. Detection never guesses a base state.

## 4. Device identity on every C3 RPC

The owner approved binding the three money and price RPCs to registered device credentials.

| Function | Change |
|---|---|
| `process_customer_payment(uuid,uuid,jsonb,uuid,text)` | New overload. Verifies the device with `assert_sync_device_credential`, publishes the verified device through `atack.business_device_id` and `atack.business_device_token`, calls the internal function, then restores the previous session values. |
| `process_supplier_payment(uuid,uuid,jsonb,uuid,text)` | Same wrapper shape. |
| `process_product_price_update(uuid,uuid,jsonb,uuid,text)` | Same wrapper shape. |
| Tokenless 3-argument overloads of the three functions | `EXECUTE` revoked from `PUBLIC`, `anon` and `authenticated`. Only the migration owner and the internal wrappers call them. |
| `authenticated` | `EXECUTE` granted only on the device-bound 5-argument overloads. |

`_c3_verified_device_id` reads the session values, re-checks the credential hash of the authenticated user and the store, and records the device on the conflict, the detection event and the audit row. `device_id` is no longer NULL for the debt and price paths.

Executed evidence (`tests/phase-a-c3-conflict-production-regression.sql`):

- Correct device: debt, supplier debt and price conflicts carry the verified `device_id`, actor and event device.
- Wrong token: rejected before any payment, conflict, event or operation claim.
- Device of another store: rejected before any write.
- Session restore: with a sentinel device context set, a successful price call and a rejected call both leave the sentinel values unchanged.
- Direct internal call: under `SET LOCAL ROLE authenticated`, direct calls to all three tokenless 3-argument functions fail with `insufficient_privilege` (`42501`). The same grants are asserted with `has_function_privilege`.

## 5. Inventory aggregation and numeric validation

- Repeated lines of one product are summed into one base quantity before the comparison.
- `expected_available_quantity` must be declared once and consistently for all lines of one product; mixed or different values raise `22023` before any lock.
- Stock rows are locked `FOR UPDATE` in ascending `product_id` order; the current balance is read from the locked row and the expected value is only the base of the comparison.
- Quantities, prices, discounts, payment amounts and every `expected_*` field are validated with `_c3_parse_nonneg_amount`: negative values, non-numeric text and more than four decimals raise `22023`; values at or above the 18,4 range limit raise `22003`. Validation runs before any lock or commercial write.
- Tests cover: aggregated shortfall conflict with two lines of one product; inconsistent base lines; base below the request (no conflict); negative expected quantity; five-decimal quantity; negative payment amount; five-decimal payment amount; negative `expected_customer_debt`; five-decimal `expected_remaining_amount`; negative `expected_supplier_debt`; negative expected sale price.

## 6. Functions added

| Function | Kind | Notes |
|---|---|---|
| `_record_sync_conflict(store, operation, table, record, type, base, current, reason, outbox)` | internal, `SECURITY DEFINER`, fixed `search_path`, revoked from every role | The only production insert path. |
| `_c3_conflict_result(store, operation)` | internal, `STABLE`, revoked | Returns the stored decision for a retry. |
| `_c3_verified_device_id(store, user)` | internal, `STABLE`, revoked | Reads the server-set device session variable and re-verifies the credential hash of that user. |
| `_c3_parse_nonneg_amount(value, field)` | internal, `IMMUTABLE`, revoked | Shared base-value and amount validation with explicit SQLSTATE codes. |

`_record_sync_conflict` does, in one call:

1. Resolve the actor from `auth.uid()` and the operation store. A payload identity is never read.
2. Refuse an operation that `processed_operations` does not hold for that store.
3. Refuse an `outbox_id` from another store.
4. Derive the device only from the verified session context.
5. Sanitize both snapshots with the C2 allowlist `sanitize_sync_conflict_snapshot`. Secrets, tokens, credentials and JSON/array values are dropped; an unlisted table is refused.
6. Return the stored row when the same operation already has a conflict on the same target.
7. Choose `PENDING` or `QUEUED` for the target and insert.
8. Insert one `sync_conflict_events` row (`CONFLICT_DETECTED`, actor, device, `status_after`).
9. Insert one `audit_logs` row (`CONFLICT_DETECTED`) with both snapshot hashes and the fingerprint.
10. Return the structured conflict result.

## 7. Functions changed and their transaction behavior

| Function | Change | Transaction behavior |
|---|---|---|
| `process_product_price_update` | Stale expected price records a `PRICE` conflict and returns; no `40001` raise. Replay returns the stored conflict. | One transaction. Conflict, event, audit and the operation claim commit together. The price is not changed. |
| `process_sale_invoice_pre_accounting` | Line validation, consistent base check, aggregated inventory detection before the invoice `INSERT`. Replay returns the stored conflict. | The rejected sale writes no invoice, no line and no stock movement. Stock rows are locked in product order. |
| `process_customer_payment_pre_accounting` | Debt and allocation detection before the payment `INSERT`; voided invoice → `INVOICE`; settled invoice → `CUSTOMER_DEBT`. Replay returns the stored conflict. | No payment, no allocation and no ledger row on a conflict. |
| `process_supplier_payment_pre_accounting` | Debt detection before the payment `INSERT`. | No payment and no ledger row on a conflict. |
| Accounting wrappers (`process_sale_invoice`, `process_customer_payment`, `process_supplier_payment`) | Return a conflict result unchanged instead of posting a journal entry. | Prevents a journal entry for a rejected operation. |
| Device-bound overloads of the three money and price RPCs | Verify the device, publish and restore the session device context. | Same transaction; conflict, event, audit and claim commit together. |

## 8. Durability evidence (P0)

| Case | Evidence |
|---|---|
| **A — genuine conflict** | The regression asserts a conflict row, one event, one audit row and the operation claim exist, while the invoice, the stock movement and the balance do not change. Snapshots, device and actor are asserted field by field. |
| **B — event or audit write fails** | The regression installs a trigger that raises on `sync_conflict_events`, then on `audit_logs`. The RPC fails, and the conflict, the operation claim, the audit row and the commercial row are all absent. The recorder does not catch the error. |
| **C — same operation retried** | The regression retries the same sale five times. Each call returns the same `conflict_id` with `success = false`. One conflict row, one event, no invoice, no duplicate. |

All of this happens in one PostgreSQL transaction. No second connection and no second request are used.

## 9. Error classification and Outbox behavior

| Condition | Server | Client |
|---|---|---|
| Genuine conflict | Conflict row + `success:false, conflict:true, error_code:'COMMERCIAL_CONFLICT'` | Local `CONFLICT` |
| Retryable serialization / transient (`SQLSTATE 40001` or `retryable:true`) | Unchanged (`retryable:true`, or the propagated SQLSTATE) | Retried on the retry schedule. After the retry budget is exhausted the operation stays `PENDING` with the same operation ID and payload, and the rest of the push batch is deferred. No local `CONFLICT` or `FAILED` is created. |
| Permission or validation rejection | Unchanged exception (`42501`, `22023`, `22003`, `23514`, ...) | Terminal `FAILED` |
| `ATK01` idempotency-key conflict | Unchanged `conflict:true, error_code:'IDEMPOTENCY_CONFLICT'` | **`FAILED`**, not a commercial conflict |
| Repeated `expected_available_quantity` lines with different values | `22023` before any lock | Terminal `FAILED` |

New Flutter Outbox tests in `test/sync_engine_test.dart`:

- `defers the push batch on a retryable response and recovers without loss or duplicate`: two sales, the first returns `retryable:true` four times, the second is never attempted, both stay `PENDING` with the same operation IDs, payloads and attempt counts; the recovery run sends the same two IDs in order, applies each operation once, and marks both `SYNCED`.
- The existing single-operation retryable test stays.

## 10. Tests executed (2026-12-15)

**SQL CI on a fresh disposable PostgreSQL 16 database with the CI Auth shim (full workflow order).**

- Canonical migration chain: all migrations applied. The C2 migrations replayed twice as a no-op; the C3 migration replayed twice as a no-op.
- All SQL regression steps of `.github/workflows/sql-migrations-smoke.yml` passed, including: warehouse scope, Phase 1 same-store set, Phase 2 business regression, authenticated business RPC, Phase 3 security, audit, accounting and RBAC sets, Phase 4 expense/revenue/product-price/product-unit regressions, Phase 5 change-log atomicity, Phase 6 safe conflict resolution, Phase 7 owner/seller pricing, C2 structure regression, C3 regression, final security catalog, internal `search_path` regression, Push/Outbox regressions and the sales-return allocation invariant.
- Concurrency scripts, all eight: `phase1-same-store-concurrency.sh`, `phase2-concurrency.sh`, `phase3-concurrency-returns-adjustments.sh`, `phase2-soft-delete-concurrency.sh`, `phase6-conflict-resolution-concurrency.sh`, `phase3-stock-transfer-concurrency.sh`, `phase3-sync-page-concurrency.sh`, `phase2-outbox-real-deadlock.sh` — **all pass**.
- New `tests/phase-a-c3-inventory-concurrency.sh` (two sessions, two registered devices, advisory barrier) — **passes**:
  - Sale: exactly one sale commits, the other returns `INVENTORY` conflict; conflict, detection event and audit row carry the losing operation ID and the losing device ID; stock 0; one invoice.
  - Customer payment: exactly one payment commits and auto-allocates once; the other returns `CUSTOMER_DEBT` conflict on the customer row with its own device; no `INVOICE` conflict.
- `tests/phase-a-c3-conflict-production-regression.sql`: **passes**. Covers the five domains with the C1 classification, verified device identity on debt/price, wrong token, foreign-store device, session context restore, cancelled-invoice fixture (`INVOICE`), pair of settled-invoice cases (`CUSTOMER_DEBT`), automatic allocation without base state, inconsistent and aggregated repeated lines, numeric validation codes, durability cases A/B/C, undeclared shortfall, two valid payments, recorder privileges, cross-store actor, forbidden target and snapshot allowlist, plus direct authenticated calls to the tokenless functions.
- `tests/phase4-product-price-regression.sql`: updated. It now registers a device and calls the device-bound price RPC as `authenticated`; it asserts the owner cannot execute the tokenless overload.
- `tests/phase3-accounting-regression.sql`: updated grant checks: `authenticated` lacks the tokenless customer/supplier payment overloads and holds the device-bound ones.
- `tests/supabase-auth-smoke.sh`: updated to send device parameters for customer payment, seller-owned payment, foreign allocation and supplier payment (not executed here; it needs the Supabase Auth stack).

**Flutter.**

- `flutter analyze`: no issues.
- `flutter test`: all 165 tests passed. New or updated coverage:
  - `test/sync_operation_type_test.dart`: device credentials are sent as `p_device_id`/`p_device_token` parameters for `productPriceUpdate`, `customerPayment` and `supplierPayment`, and the payload stays clean.
  - `test/sync_engine_test.dart`: the three RPCs receive the device parameters; the new two-operation retryable deferral and recovery test proves no loss, no duplicate application and unchanged operation identity and payload.
  - `test/seller_business_page_test.dart`: the saved sale item carries `expected_available_quantity = 10.0000` from local stock.
  - `test/owner_operation_queue_test.dart`: customer and supplier payments carry `expected_customer_debt` and `expected_supplier_debt` from the local records.

## 11. Security evidence

- The recorder, the conflict lookup, the device resolver and the amount parser are internal functions with a fixed `search_path` and no `EXECUTE` grant to `public`, `anon` or `authenticated`.
- The actor is always `auth.uid()`. A caller cannot name another user.
- The device is always the verified session device. A device UUID in the payload is never read. A device from another store or with a wrong token is rejected before any write.
- The previous session device values are restored after every wrapper call, including rejected calls.
- A store member of another store cannot record a conflict: the actor lookup fails with `42501`.
- The snapshot allowlist runs on every production insert. The regression stores a payload containing `device_token`, `api_key`, `description` and `password_hash` and asserts none reaches the stored row.
- `sync_conflicts` and `sync_conflict_events` are not writable by `authenticated` (C2 already enforced this; C3 adds no grant).
- The C2 security catalog and the internal `search_path` regressions still pass.

## 12. Unresolved risks and limits

1. **Line-amendment detection is not produced yet.** The C1 table classifies a line amendment after the device read as `INVOICE`; C3 has no invoice-amendment RPC and no base field that distinguishes an amendment from a resettled balance without guessing. The voided case is implemented and fixture-tested. Amendment detection moves to the later invoice work (C4) together with the void RPC.
2. **No production void RPC.** The `INVOICE` cancelled path is proven with a `CANCELLED` fixture, as approved. A production void RPC remains C4 scope.
3. **The client does not send `expected_remaining_amount`.** Payments do not choose invoice allocations; the server auto-allocates oldest invoices, so automatic allocation never creates an `INVOICE` conflict. A device that never sends `expected_*` keeps the old behavior.
4. **`outbox_id` is unused on every production path.** `_record_sync_conflict` accepts it and validates store ownership, but all five C3 RPCs pass NULL. No synthetic Outbox row is created.
5. **No ledger-level base snapshot for debt beyond the customer or supplier balance and per-invoice remaining amount.** A finer contract stays for C4 or C5.
6. **`QUEUED` ordering is produced, not consumed.** Opening the next `QUEUED` conflict belongs to C4.
7. **The concurrency script uses one deterministic barrier iteration per case.** It proves the two-session outcome and device identity for inventory and customer debt; other concurrency regressions cover serialization of sales, payments and returns.

## 13. Closure checklist

| # | Closure condition | Evidence |
|---|---|---|
| 1 | Device and permission tests pass | C3 regression device/wrapper checks; direct authenticated call to tokenless functions rejected with `42501`; `phase3-accounting-regression.sql` grant checks; `phase4-product-price-regression.sql` as `authenticated`; security catalog regression. |
| 2 | `INVOICE` classification matches C1 | C3 regression tests 6, 7 (`CUSTOMER_DEBT`), 7b (cancelled fixture → `INVOICE`), 9 (auto-allocation, no conflict), 7b second call (no base → no conflict); `INVOICE_ALREADY_SETTLED` removed. |
| 3 | Inventory aggregation and expected values | C3 regression sections 14 and 15: aggregated lines, inconsistent base `22023`, base below request, negative/five-decimal values on sale, payment, allocation, supplier and price base. |
| 4 | Outbox deferral, recovery, no loss or duplicate | `flutter test` (165 tests) with the new two-operation retryable deferral/recovery test; SQL CI Outbox regressions and `phase2-outbox-real-deadlock.sh`. |
| 5 | Eight concurrency scripts and new two-session C3 script pass | All eight scripts and `phase-a-c3-inventory-concurrency.sh` passed in the full local SQL CI run above. |
| 6 | Full SQL CI passes, not only C3 | All steps of `.github/workflows/sql-migrations-smoke.yml` passed on the fresh disposable database. |
| 7 | `flutter analyze` and `flutter test` pass | `flutter analyze`: no issues. `flutter test`: 165 passed. |
| 8 | Report maps each condition to actual test results | This section and section 10. |

## 14. Deferred to C4 and C5

- Owner-only resolution RPC per domain, the invoice void RPC and invoice line-amendment detection.
- Cancellation path (`CANCELLED`, reason codes, 20–500 characters).
- Opening the next `QUEUED` conflict in `created_at`, `id` order.
- The Flutter/SQLite conflict state and the Outbox `CANCELLED` state.
- Any change to `resolve_sync_conflict`. It still refuses the five money and inventory domains.

## 15. Scope confirmation

- `main` untouched. No push. No branch deletion. No Staging or Production deployment. No migration was run against Staging or Production.
- No C1 or C2 behavior was removed. The C2 regression, the C2 replay and the security catalog still pass.
