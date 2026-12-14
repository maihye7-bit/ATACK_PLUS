# Phase A — money and inventory conflict contract (revision 3, approved)

**Status:** Revision 3. **Approved by the owner in writing on 2026-12-14.** C1 is closed. **Not implemented:** no SQL, no migration and no conflict row is created by this document.
**Branch:** `work/phase-a-foundation`. **Date:** 2026-12-14.
**Revision 2:** applies the owner's review of 2026-12-14: debt and price detection rules, explicit operation-cancellation path, snapshot field protection, atomicity requirement, real permission names, and a C1–C5 delivery plan.
**Revision 3:** records the owner's written approval of decisions 1–6, and adds the two clarifications the owner required: §10.1 (one transaction, no nested RPC as a second transaction) and §7.2 (reason-length difference).

> **Approval record.** The owner approved decisions 1–6 of §14 on 2026-12-14. The approval covers C1 only. It does not cover C2, C3 or C4. The invoice void RPC and the per-table snapshot allowlist stay deferred (§15).

## 1. Scope and hard limits

This contract covers five conflict domains: `INVENTORY`, `INVOICE`, `CUSTOMER_DEBT`, `SUPPLIER_DEBT` and `PRICE`.

Hard limits, from decision D-009 and the owner's review:

1. No Last Write Wins for money or inventory. A newer timestamp never wins by itself.
2. No automatic resolution. No job, trigger, retry or background sweep picks a side.
3. The generic resolver `resolve_sync_conflict` stays limited to `DUPLICATE` metadata conflicts. It must not be extended to these five domains.
4. Every resolution runs a domain operation that already enforces the accounting and stock rules.
5. A conflict is never deleted. It is closed by a resolution or by an explicit, audited cancellation.
6. No Flutter conflict screen in this phase.

## 2. Definitions

| Term | Meaning |
|---|---|
| Target | One row, named by `store_id`, `table_name` and `record_uuid`. |
| Operation | One Outbox entry, named by `operation_id` (the idempotency key) and `outbox_id`. |
| Base snapshot | The record the device believed it was changing. Sent with the operation. |
| Current snapshot | The stored record read inside the apply transaction. |
| Blocked operation | An Outbox operation that cannot be applied and is not approved for retry. |
| Fingerprint | SHA-256 over store, table, record, operation id, base snapshot hash and current snapshot hash. |

## 3. Detection rules per domain

A conflict exists only when the apply transaction can prove it from the base snapshot, the current snapshot and the operation. A timestamp comparison is never evidence.

### 3.1 `INVENTORY`

A conflict exists when the operation needs a quantity that the current unreserved balance cannot cover, and the shortfall comes from a committed movement of another operation.

Not a conflict:

- An authorized negative balance: `inventory.allow_negative`, a reason and a registered device credential. This is a normal operation.
- A transfer in transit: the destination balance is not yet available, so the operation is rejected by the domain rule, not stored as a conflict.

### 3.2 `INVOICE`

A conflict exists when the operation reads or changes a posted invoice that no longer matches the base snapshot: it was voided, or its lines were amended by a later approved operation.

Not a conflict:

- The invoice does not exist and the operation is a complete create.
- The operation replays an already-applied sale. The idempotency key returns the original result.

### 3.3 `CUSTOMER_DEBT` and `SUPPLIER_DEBT` — revised

A balance difference alone is **not** a conflict. Two correct payments from two devices both change the balance.

A debt conflict exists only when **all** of these are true:

1. The operation is a payment, an allocation or a ledger adjustment, and it declares a base balance or a set of unpaid documents it saw.
2. At apply time, the ledger state makes the operation invalid under an existing rule: allocated amount is larger than the remaining debt of the referenced documents, the document was already fully paid, the ledger sign or direction would break the balance, or the operation would settle debt that a later committed operation already settled.
3. The invalidity is caused by a committed operation that the device did not pull.

Not a conflict:

- A correct payment that lowers or raises the balance. It applies normally and its ledger rows are created.
- A payment rejected for permission or allocation rules that the client could have checked before sending. That is a validation failure, returned to the client as an error.
- A difference explained by rows the device already pulled.

The enforcing rules already exist: `validate_payment_allocations`, `validate_supplier_payment_allocations`, `process_customer_payment` and `process_supplier_payment`. The conflict producer must reuse those rules and must not re-implement them.

### 3.4 `PRICE` — revised

Two different situations are separated:

| Situation | Handling |
|---|---|
| The seller sends a line price above the allowed discount ceiling | **Permission rejection.** The domain rule rejects the operation, the client receives the error, and no conflict is stored. |
| The approved product price or ceiling changed on the server while the device was offline, so the client line cannot be re-priced under the current policy | **`PRICE` conflict.** Stored for owner review. No automatic re-price. |
| The owner changes a price | Normal operation. No conflict. |

Detection uses the stored price audit snapshot of the sale line (`sale_price_audit_snapshots`) and the current product price, not the invoice total.

### 3.5 `DUPLICATE`

Handled by the existing metadata resolver. Not part of this contract.

## 4. Repeated conflict versus new conflict

1. Each detection computes the fingerprint.
2. Same fingerprint already stored for the same operation: return the existing conflict id. No new row, no second audit event. A client retry is harmless.
3. Different fingerprint on a target that already has a `PENDING` conflict: store the new row as `QUEUED`.
4. At most one `PENDING` conflict per target stays, which keeps the existing unique index valid.
5. Ordering: a `QUEUED` conflict becomes `PENDING` only when the previous conflict of the target is closed, in order of `created_at`, then `id`. Nothing is dropped, and a target can never jump the queue.
6. A `QUEUED` conflict is visible to the owner and carries the same snapshots and audit event.

## 5. Identity and linkage

Every conflict row names, without trusting client text where authenticated context exists:

| Field | Source |
|---|---|
| `store_id` | Authenticated store context, equal to the operation store |
| `table_name`, `record_uuid` | Operation identity |
| `conflict_type` | One of the five domains |
| `operation_id` | Outbox idempotency key |
| `outbox_id` | Outbox row |
| `device_id` | Registered device of the operation, same-store composite foreign key |
| `detected_by_user_id` | Authenticated user of the operation |
| `base_record_json`, `current_record_json` | Filtered snapshots (§6), immutable after insert |
| `conflict_fingerprint` | Server-computed, unique per operation |
| `created_at` | Server clock |

The current `sync_conflicts` table holds none of `operation_id`, `outbox_id`, `device_id` or the fingerprint. That is the structural gap C2 closes.

## 6. Snapshot protection — new

The full snapshots stay in `sync_conflicts` under owner-only read. They are filtered before insert.

Allowed fields, per table, are the business columns already used by the conflict resolver: identity (`id`, `store_id`), codes, names, quantities, prices, amounts, statuses, dates and references.

Forbidden in both snapshot columns, and rejected by the insert path:

- Passwords, password hashes, session data.
- Any device token, credential hash or credential version.
- Auth tokens, JWT claims, API keys, secrets.
- Free-text notes that may hold personal secrets are truncated to the business limit and kept only when the target table owns that column.

`audit_logs` receives the fingerprint and the two snapshot hashes, not the snapshots. The snapshots stay in the conflict row, which has owner-only RLS.

## 7. Audit

1. Detection writes one `audit_logs` row: action `CONFLICT_DETECTED`, with conflict id, domain, target, operation id, device id and both snapshot hashes.
2. Every status change writes one row: `CONFLICT_QUEUED`, `CONFLICT_OPENED`, `CONFLICT_RESOLVED`, `CONFLICT_CANCELLED`. Actor, reason and status before/after.
3. Audit rows commit in the same transaction as the change.
4. Conflicts and their events are append-only for business roles. No row is deleted.
5. No secret is ever written to a conflict, an event or an audit row.

### 7.1 Reason lengths — explicit difference

The two length rules are different on purpose. They must not be merged in implementation:

| Path | Minimum | Maximum | Why |
|---|---|---|---|
| Cancellation of a conflict (§9) | **20** | 500 | A cancellation refuses a business intent. The owner must explain it in full. |
| Any other audit reason (resolution, queueing, opening) | **5** | 500 | Short reasons are enough for normal decisions. |

Both bounds are counted in characters on the trimmed text. A shorter reason is rejected before any row is written. The database check constraint must carry both bounds: 20 for the cancellation path, 5 for the other paths. The stricter bound applies whenever a row is a cancellation.

## 8. Authority — matched with the real permission codes

The permission codes exist in `permissions` and are granted by role. The owner role holds every permission. The seller role (`cashier`) holds: `products.read`, `inventory.read`, `sales.read`, `sales.write`, `sales.void`, `customers.read`, `customers.write`, `customers.payments`, `reports.inventory`.

Consequence that revision 1 missed: `sales.void` and `customers.payments` are **seller** permissions. A permission check alone cannot keep a seller out of a money conflict.

Therefore every conflict read and every conflict action requires **both**:

1. The caller is the store owner: an active `users` row of the store with `user_roles.role_id = 'owner'`.
2. The domain permission below.

| Domain | Domain permission | Resolution operation |
|---|---|---|
| `INVENTORY` | `inventory.adjust` (an inter-warehouse case may also need `inventory.transfer`) | `process_stock_adjustment`, or the transfer RPCs `create_stock_transfer` / `send_stock_transfer` / `receive_stock_transfer` / `cancel_stock_transfer` |
| `INVOICE` | `sales.void` | A void RPC — **it does not exist yet**. C4 must specify and add it, with balanced reversal, stock return and audit. Until it exists, an invoice conflict cannot be resolved and stays open. |
| `CUSTOMER_DEBT` | `customers.payments` | `process_customer_payment`, or a ledger adjustment through the customer ledger path |
| `SUPPLIER_DEBT` | `suppliers.payments` | `process_supplier_payment` |
| `PRICE` | `products.write` | `process_product_price_update` |

A seller never sees, resolves or cancels a money or inventory conflict, even when the seller holds the same permission code.

## 9. Explicit cancellation of a blocked operation — new

The owner asked for a clear outcome when an operation can no longer be corrected commercially. Ignoring and deleting are not allowed. The path is an explicit cancellation.

1. Status `CANCELLED` is added to `sync_conflicts.resolution_status`.
2. Cancelling requires: owner role, `sync.manage`, a reason of 20–500 characters, and a cancellation reason code from a fixed list: `DUPLICATE_OPERATION`, `STALE_DEVICE_STATE`, `SUPERSEDED_BY_LATER_OPERATION`, `INVALID_BUSINESS_INTENT`, `OTHER_WITH_EXPLANATION`.
3. Cancellation never applies the operation. The operation stays blocked in the Outbox with status `CANCELLED` and keeps its payload, its fingerprint and its error history.
4. Cancellation writes one `audit_logs` row with the reason code and reason text, and one `sync_conflict_events` row.
5. Cancellation of a conflict whose domain effect already exists is rejected: if a later operation already corrected the stock or the debt, the conflict is resolved through that operation, not cancelled.
6. A cancelled operation cannot be re-queued with the same idempotency key. The device must create a new operation.
7. `void` is not a delete. No conflict row, Outbox row, audit row or business history row is removed.

## 10. Domain resolution and atomicity

Each resolution runs in **one transaction** that contains all of the following, or none of them:

1. Lock the conflict row (`FOR UPDATE`), then the target rows, in the approved lock order.
2. Verify owner role, store, domain permission, reason and device credential.
3. Execute the domain RPC.
4. Update the conflict status, `resolved_by`, `resolved_at`, `resolution_request_hash` and `resolution_operation_id`.
5. Insert the `sync_conflict_events` row and the `audit_logs` rows.
6. Open the next `QUEUED` conflict of the target, if any.

If the domain RPC fails, the conflict stays unchanged and no event row is kept. If the status update fails, the domain RPC rolls back. There is no state where the stock or the debt changed but the conflict stayed open.

An exact retry returns `duplicate = true` and writes nothing. A retry with a different request is rejected through the request hash.

### 10.1 One transaction only — clarification approved by the owner

"One transaction" means one PostgreSQL transaction, opened by the resolution RPC and closed by it:

1. The resolution RPC is a `SECURITY DEFINER` function that starts the transaction implicitly and does all six steps itself.
2. Domain work runs through **internal functions called inside the same transaction**, with the caller's identity passed as a parameter. The resolution RPC must not call another public RPC over HTTP, PostgREST or a second connection, because that would be a separate transaction.
3. If the current domain function cannot run inside the caller's transaction, C4 adds an internal variant for it. The existing public function keeps its behavior and delegates to the internal one, so no rule is copied.
4. A nested `SAVEPOINT` is allowed only to read a domain error and then fail closed. It must never commit the domain effect while the conflict stays open.
5. Advisory locks and row locks are taken inside the same transaction. No lock is held across a second transaction.

If a domain effect cannot run inside one transaction, that domain resolution is not delivered. It stays blocked and is reported, not approximated.

## 11. Data model changes requested by this contract (C2)

Not implemented. Requires approval.

1. `sync_conflicts`: add `operation_id UUID`, `outbox_id UUID`, `device_id UUID`, `detected_by_user_id UUID`, `conflict_fingerprint TEXT NOT NULL`, `resolution_request_hash TEXT`, `resolution_operation_id UUID`, `cancellation_reason_code TEXT`.
2. `resolution_status`: add `QUEUED` and `CANCELLED`. The current check constraint holds `PENDING`, `ACCEPT_LOCAL`, `ACCEPT_REMOTE`, `MERGE`, `ACCEPT_DELETE` (`20261202162800_phase6_safe_conflict_resolution.sql`). The new values extend that list; no existing value is removed. Keep the existing single-`PENDING`-per-target unique index.
3. New table `sync_conflict_events`: append-only; conflict id, event type, actor, reason code, reason text, status before/after, created at. Owner-read RLS only. No write grant to `authenticated`.
4. Unique index on `(store_id, conflict_fingerprint)`.
5. Same-store composite foreign keys for `device_id`, `outbox_id`, `operation_id` and `detected_by_user_id`.
6. A queue-ordering index for `QUEUED` conflicts by target, `created_at`, `id`.
7. Pull: conflicts are owner-only and read-only for the client. No client Push into `sync_conflicts`.

## 12. Delivery plan — C1 to C5

Each sub-stage ends with a report and a green CI run on one head. A later stage does not start if the earlier stage has an open defect.

| Sub-stage | Content | Exit criterion |
|---|---|---|
| **C1 — contract freeze** | Apply the owner's review to this document: detection rules, cancellation, snapshot filtering, permission and owner-role rule, atomicity | **Closed:** contract approved in writing on 2026-12-14. See `PHASE_A_C1_CLOSURE_REPORT.md`. |
| **C2 — data structure** | §11 migration on a disposable database, with a fail-closed preflight | Migration applies, replays safely, and the catalog regression stays green |
| **C3 — conflict production** | Bind detection to `apply_outbox_operation` for the five domains; fingerprint; `QUEUED` ordering; snapshot filtering; no duplicate rows | Tests 1, 2, 3, 9 pass in CI |
| **C4 — resolution** | Owner-only resolution RPC per domain; invoice void RPC if approved; cancellation path | Tests 4–8, 10–13 pass in CI |
| **C5 — acceptance** | Full acceptance set, plus the SQLite local conflict state and the Outbox `CANCELLED` state | Full list below passes; report with run ids |

`resolve_sync_conflict` is not touched in any sub-stage. The SQLite local conflict table is updated only in C5, and it must accept the new statuses.

## 13. Acceptance tests

1. Two devices sell the last unit offline. After sync, one sale applies and one `INVENTORY` conflict exists with the right operation, device and snapshots.
2. A losing device retries 10 times. One conflict row and one detection audit event.
3. A different conflicting operation on the same target while a conflict is pending creates a `QUEUED` row, not a second `PENDING` row.
4. `QUEUED` conflicts open in `created_at` order after the pending one closes; none is lost.
5. A seller cannot read, resolve, open or cancel the conflict, even with `sales.void` or `customers.payments`.
6. Two correct customer payments from two devices both apply, and no `CUSTOMER_DEBT` conflict is created.
7. A payment that allocates more than the remaining debt of documents already settled by another device creates a `CUSTOMER_DEBT` conflict.
8. A seller price above the ceiling is a permission rejection, not a `PRICE` conflict.
9. A product price change while the device was offline creates a `PRICE` conflict and no automatic re-price.
10. Owner resolution of an inventory conflict through an authorized adjustment keeps the journal balanced and the stock ledger reconciled.
11. An exact retry of a resolution returns `duplicate = true` and writes no second event.
12. A changed retry of a resolution is rejected.
13. Atomicity: with the domain RPC forced to fail at its last step, the conflict status, the events and the business rows all roll back.
14. Cancellation writes `CANCELLED`, keeps the Outbox payload and writes one event and one audit row; the same idempotency key cannot be re-queued.
15. A snapshot containing a device token or a password field is rejected by the insert path.
16. `resolve_sync_conflict` still rejects `INVENTORY`, `INVOICE`, `CUSTOMER_DEBT`, `SUPPLIER_DEBT` and `PRICE`.
17. No path deletes a conflict row or edits a posted invoice.
18. Reason bounds: a cancellation with a 19-character reason is rejected and writes nothing; a resolution with a 5-character reason is accepted; a 501-character reason is rejected on both paths.
19. Atomicity across a nested call: a resolution that would need a second transaction is not delivered, stays blocked, and is reported.

## 14. Decisions — approved by the owner on 2026-12-14

| # | Decision | Reference | State |
|---|---|---|---|
| 1 | **Detection:** debt conflicts come from allocation and ledger validity. Price conflicts are separated from permission rejections. | §3 | **Approved** |
| 2 | **`QUEUED`:** ordered opening, no dropped conflict. | §4 | **Approved** |
| 3 | **Audit and snapshots:** snapshot hashes in `audit_logs`, filtered snapshots in the conflict row. | §6, §7 | **Approved** |
| 4 | **Cancellation:** §9 is the only alternative to resolution. No ignore, no delete. | §9 | **Approved** |
| 5 | **Authority:** the owner role is required on top of the domain permission, because `sales.void` and `customers.payments` belong to sellers too. | §8 | **Approved** |
| 6 | **Atomicity:** one transaction on every resolution path. | §10, §10.1 | **Approved** |

The owner added two clarifications, now written into the text above:

- §10.1: one PostgreSQL transaction. Domain work runs through internal functions in the same transaction. A nested RPC request as an independent transaction is not allowed.
- §7.1: cancellation reasons are 20–500 characters; other audit reasons are 5–500 characters. The difference is documented and must be kept in the database constraint.

## 15. Deferred items — not part of C1

Two items stay open. Neither blocks C1. Both block the stages named below.

| Item | Why it is deferred | Blocks |
|---|---|---|
| The invoice void RPC: balanced accounting reversal, stock return, audit | It is new business logic. It needs its own contract and test set. Until it exists, an `INVOICE` conflict stays open and cannot be resolved or cancelled. | C4 |
| The exact snapshot field allowlist per table | A generic rule such as "names, prices, quantities" is not precise enough for implementation. Each target table needs its own list. Drafted in `PHASE_A_C2_DESIGN.md` §3 and waiting for the owner's confirmation. | C2 |

Approval covers C1 only. The owner reviews the C2 data structure before C3 starts. C3 (conflict production) and C4 (resolution) each need their own review. Money and inventory resolution stays under separate review.

**Stop point:** C2 starts only after the C1 closure report is committed and the per-table allowlist is prepared. No SQL is written before that.
