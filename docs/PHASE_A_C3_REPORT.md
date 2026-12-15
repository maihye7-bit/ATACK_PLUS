# Phase A — C3 report (conflict production)

**Status:** implemented on a dedicated branch. **Not** merged, **not** deployed.
**Branch:** `work/phase-a-c3-conflict-production` (from `b7231fa` on `work/phase-a-foundation`).
**Baseline commit:** `b7231fa`. **Implementation commit:** `f240d8c`.
**Date:** 2026-12-14. **Input:** approved contract revision 3 (C1), C2 structure, and the C3 task specification with Option B.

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

## 3. Detection per domain

A conflict exists only when the device declared a base state and a committed change made the operation invalid. No timestamp comparison is used. No Last Write Wins.

| Domain | Target | Trigger | Reason code |
|---|---|---|---|
| `INVENTORY` | `stock` | Item declares `expected_available_quantity`; it covered the requested base quantity; the current unreserved balance no longer covers it. | `INVENTORY_SHORTFALL_AFTER_COMMITTED_MOVEMENT` |
| `INVOICE` | `invoices` | An allocation declares `expected_remaining_amount`, and the invoice is now fully settled (`status = 'PAID'` or `remaining_amount = 0`). The posted invoice no longer matches the base snapshot. | `INVOICE_ALREADY_SETTLED` |
| `CUSTOMER_DEBT` | `customers` | Payment declares `expected_customer_debt` that covered the amount; the stored debt no longer covers it. | `CUSTOMER_DEBT_CHANGED_BY_COMMITTED_OPERATION` |
| `CUSTOMER_DEBT` | `invoices` | Allocation declares `expected_remaining_amount`; part of that balance was settled first, so only the allocation is invalid. | `INVOICE_SETTLED_BY_ANOTHER_OPERATION` |
| `SUPPLIER_DEBT` | `suppliers` | Payment declares `expected_supplier_debt` that covered the amount; the stored debt no longer covers it. | `SUPPLIER_DEBT_CHANGED_BY_COMMITTED_OPERATION` |
| `PRICE` | `products` | `expected_default_sale_price` differs from the stored `default_sale_price`. | `STALE_PRODUCT_PRICE` |

Not a conflict, verified by test:

- A shortfall with no declared base balance. The existing rejection is unchanged.
- Two correct independent customer payments. Both apply; no row is created.
- A seller line above the discount ceiling. It stays a permission rejection and never reaches the recorder.

### 3.1 Base-state payload fields (new, optional)

| RPC | Field | Level |
|---|---|---|
| `process_sale_invoice` | `expected_available_quantity` | per item |
| `process_customer_payment` | `expected_customer_debt` | payload root |
| `process_customer_payment` | `expected_remaining_amount` | per allocation |
| `process_supplier_payment` | `expected_supplier_debt` | payload root |
| `process_product_price_update` | `expected_default_sale_price` | payload root (already required) |

A caller that omits the field keeps today's behavior exactly. Detection never guesses a base state.

## 4. Functions added

| Function | Kind | Notes |
|---|---|---|
| `_record_sync_conflict(store, operation, table, record, type, base, current, reason, outbox)` | internal, `SECURITY DEFINER`, fixed `search_path`, revoked from every role | The only production insert path. |
| `_c3_conflict_result(store, operation)` | internal, `STABLE`, revoked | Returns the stored decision for a retry. |
| `_c3_verified_device_id(store, user)` | internal, `STABLE`, revoked | Reads the server-set device session variable and re-verifies the credential hash of that user. Returns NULL when no verified device context exists. |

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

## 5. Functions changed and their transaction behavior

| Function | Change | Transaction behavior |
|---|---|---|
| `process_product_price_update` | Stale expected price records a `PRICE` conflict and returns; no `40001` raise. Replay returns the stored conflict. | One transaction. Conflict, event, audit and the operation claim commit together. The price is not changed. |
| `process_sale_invoice_pre_accounting` | Inventory pre-check loop before the invoice `INSERT`. Replay returns the stored conflict. | The rejected sale writes no invoice, no line and no stock movement. Stock rows are locked in product order, the same order the commercial loop uses. |
| `process_customer_payment_pre_accounting` | Debt and allocation detection before the payment `INSERT`. Replay returns the stored conflict. | No payment, no allocation and no ledger row on a conflict. |
| `process_supplier_payment_pre_accounting` | Debt detection before the payment `INSERT`. | No payment and no ledger row on a conflict. |
| `process_sale_invoice` (accounting wrapper) | Returns a conflict result unchanged instead of posting a journal entry. | Prevents a journal entry for a rejected sale. |
| `process_customer_payment`, `process_supplier_payment` (wrappers) | Same early return. | Same. |

Privileges: the tokenless `process_sale_invoice(uuid,uuid,jsonb)` stays internal, because the device-binding migration restricts authenticated clients to the device-bound overload. The regression enforces this.

## 6. Durability evidence (P0)

| Case | Evidence |
|---|---|
| **A — genuine conflict** | The regression asserts a conflict row, one event, one audit row and the operation claim exist, while the invoice, the stock movement and the balance do not change. Snapshots, device and actor are asserted field by field. |
| **B — event or audit write fails** | The regression installs a trigger that raises on `sync_conflict_events`. The RPC fails, and the conflict, the operation claim, the audit row and the commercial row are all absent. The recorder does not catch the error. |
| **C — same operation retried** | The regression retries the same sale five times. Each call returns the same `conflict_id` with `success = false`. One conflict row, one event, no invoice, no duplicate. |

All of this happens in one PostgreSQL transaction. No second connection and no second request are used.

## 7. Error classification (C3.4)

| Condition | Server | Client |
|---|---|---|
| Genuine conflict | Conflict row + `success:false, conflict:true, error_code:'COMMERCIAL_CONFLICT'` | Local `CONFLICT` |
| Retryable serialization / transient | Unchanged (`retryable:true`, or the propagated SQLSTATE) | Retried on the retry schedule. After the retry budget is exhausted the operation stays `PENDING` with the same operation ID, and the rest of the push batch is deferred so dependent operations wait for the next sync run. No local `CONFLICT` is created. |
| Permission or validation rejection | Unchanged exception | Terminal `FAILED` |
| `ATK01` idempotency-key conflict | Unchanged `conflict:true, error_code:'IDEMPOTENCY_CONFLICT'` | **`FAILED`**, not a commercial conflict |
| SQLSTATE `40001` | Unchanged cause-specific handling | Retried on the retry schedule. After the retry budget is exhausted the operation stays `PENDING` with the same operation ID, and the rest of the push batch is deferred. It is never recorded as a local `CONFLICT` or a terminal `FAILED`. |

## 8. Tests executed

Disposable PostgreSQL 16 with the CI Auth compatibility shim, fresh database, canonical migration chain, then the CI order.

- Full CI SQL order (43 steps, including the C2 replay, the C3 replay and the C3 regression): **all pass**.
- Concurrency scripts: `phase1-same-store-concurrency`, `phase2-concurrency`, `phase3-concurrency-returns-adjustments`, `phase2-soft-delete-concurrency`, `phase6-conflict-resolution-concurrency`, `phase3-stock-transfer-concurrency`, `phase3-sync-page-concurrency`, `phase2-outbox-real-deadlock`: **all pass**.
- New `tests/phase-a-c3-conflict-production-regression.sql`: **passes**. It covers the five domains, correct snapshots and identity, store isolation, fingerprint format, no synthetic Outbox row, durability cases A/B/C, the undeclared-shortfall rejection, the two-valid-payments case, the recorder privileges, the forged device context, the cross-store actor, the forbidden target table, and the snapshot allowlist.
- `tests/phase4-product-price-regression.sql` was updated: a stale price is now a recorded `PRICE` conflict, and its retry returns the same conflict.
- The C3 migration applies twice with no error (replay is a no-op).

**Executed in C3-R1:** `flutter analyze` reported no issues. `flutter test` passed all 162 tests. The updated `sync_engine_test.dart` now covers the deferred 40001 path: two operations are enqueued, the first fails with SQLSTATE `40001` through the full retry budget, the second is not attempted, both stay `PENDING`, and a later sync run reuses the same operation ID for both. The C3 regression, the C2 regression, `phase4-product-price-regression.sql` and `phase2-outbox-transient-error-classification-regression.sql` all passed on PostgreSQL 16 with the CI Auth compatibility shim. The concurrency scripts were not re-run in this round; they are unchanged by C3-R1 and were green in the earlier independent review.

## 9. Security evidence

- The recorder, the conflict lookup and the device resolver are `SECURITY DEFINER` with a fixed `search_path` and no EXECUTE grant to `public`, `anon`, `authenticated` or `service_role`.
- The actor is always `auth.uid()`. A caller cannot name another user.
- The device is always the verified session device. A device UUID in the payload is never read. A device from another store resolves to NULL, so `device_id` stays NULL as C2 allows.
- A store member of another store cannot record a conflict: the actor lookup fails with `42501`.
- The snapshot allowlist runs on every production insert. The regression stores a payload containing `device_token`, `api_key`, `description` and `password_hash` and asserts none reaches the stored row.
- `sync_conflicts` and `sync_conflict_events` are not writable by `authenticated` (C2 already enforced this; C3 adds no grant).
- The C2 security catalog and the internal `search_path` regressions still pass.

## 10. Unresolved risks and limits

1. **`INVOICE` detection is limited to the fully-settled case.** A voided invoice cannot be produced because the void RPC does not exist (contract §15). C3 detects the fully-settled case. The voided case becomes reachable only when C4 adds the void RPC.
2. **`device_id` is NULL for the debt and price paths.** Those RPCs have no device-bound overload, so no verified device context exists. C2 allows NULL; the reason is recorded here.
3. **Detection needs the declared base state.** The Flutter client now sends `expected_available_quantity` per sale item from the local stock balance, and `expected_customer_debt` / `expected_supplier_debt` from the local customer or supplier record when that record exists and holds a valid non-negative balance. Payments do not send `expected_remaining_amount`, because the client does not choose invoice allocations; the server auto-allocates oldest invoices. A device that never sends `expected_*` keeps the old behavior.
4. **`outbox_id` is unused on every production path.** `_record_sync_conflict` accepts it and validates store ownership, but all five C3 RPCs pass NULL. No synthetic Outbox row is created, and the C3 regression asserts the Outbox count is unchanged. The column remains available for a future path that needs it.
5. **No ledger-level base snapshot for debt beyond the customer or supplier balance and the per-invoice remaining amount.** A finer contract (per-document set) is a C4 or C5 decision.
6. **`QUEUED` ordering is produced, not consumed.** Opening the next `QUEUED` conflict belongs to C4.
7. **The concurrent-sale inventory conflict has no two-session script.** The SQL regression covers the state, but a two-device race is only covered by the shared lock order.

## 11. Deferred to C4 and C5

- Owner-only resolution RPC per domain, and the invoice void RPC.
- Cancellation path (`CANCELLED`, reason codes, 20–500 characters).
- Opening the next `QUEUED` conflict in `created_at`, `id` order.
- The Flutter/SQLite conflict state and the Outbox `CANCELLED` state.
- Any change to `resolve_sync_conflict`. It still refuses the five money and inventory domains.

## 12. Scope confirmation

- `main` untouched. No merge. No branch deletion.
- No Staging or Production deployment. No migration was run against Staging or Production.
- No C1 or C2 behavior was removed. The C2 regression, the C2 replay and the security catalog still pass.
