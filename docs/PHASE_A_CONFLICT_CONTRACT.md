# Phase A — money and inventory conflict contract (draft for review)

**Status:** Draft. **Not implemented.** This document is the deliverable for review before any code is written.
**Branch:** `work/phase-a-foundation`.
**Date:** 2026-12-14.

**Approval needed before implementation.** Nothing in this document runs. No migration is added by this document. No conflict row is created by this document.

## 1. Scope and hard limits

This contract covers conflicts in five domains: `INVENTORY`, `INVOICE`, `CUSTOMER_DEBT`, `SUPPLIER_DEBT` and `PRICE`.

Hard limits, taken from the approved decision D-009:

1. No Last Write Wins for money or inventory. A newer timestamp never wins by itself.
2. No automatic resolution. No background job, trigger or retry may pick a side.
3. The generic resolver `resolve_sync_conflict` stays limited to `DUPLICATE` conflicts on metadata tables. It must not be extended to these five domains.
4. Every resolution is a domain operation that already enforces the accounting and stock rules.
5. A conflict that is not resolved keeps the operation blocked. It is never dropped and never replayed silently.

## 2. Definitions

| Term | Meaning |
|---|---|
| Target | One row, named by `store_id`, `table_name` and `record_uuid`. |
| Local snapshot | The record the device believed it was changing, sent with the operation. |
| Remote snapshot | The stored record read inside the same transaction that applies the operation. |
| Operation | One Outbox entry, named by `operation_id` (the idempotency key) and `outbox_id`. |
| Device | The registered terminal that sent the operation, named by `device_id`. |
| Fingerprint | SHA-256 over the store, table, record, operation id, local snapshot hash and remote snapshot hash. |

## 3. When a conflict exists

A conflict exists when the server cannot apply an accepted operation because the target changed in a way the operation cannot reproduce. Detection happens inside the apply transaction, before any money or stock row is written.

| Domain | Conflict exists when | Not a conflict |
|---|---|---|
| `INVENTORY` | The operation needs a quantity that the current reserved/available balance cannot cover, and the difference comes from another device's committed movement | Permission granted for negative stock, with reason and device evidence (this is a normal authorized operation) |
| `INVOICE` | The invoice was cancelled, voided or amended on the server after the device read it, so the client's lines cannot be applied | The invoice does not exist and the operation is a create with a complete snapshot |
| `CUSTOMER_DEBT` / `SUPPLIER_DEBT` | The server balance differs from the client's base balance by an amount that the operation cannot explain | The balance changed only by operations the device already pulled |
| `PRICE` | The line price the device used is below the server price authority (seller discount ceiling), or the product price changed and the client line cannot be re-priced | The owner itself set the new price |
| `DUPLICATE` | The same identity is created twice — handled by the existing metadata resolver, not by this contract | — |

Rule: a conflict is declared only from two snapshots plus one operation. It is never declared from a timestamp comparison.

## 4. New conflict versus repeated conflict

Every detection computes a fingerprint. Two cases:

1. **Repeated detection of the same conflict** — same fingerprint already stored for the same operation. The second attempt returns the existing conflict id. No new row, no new audit event, no second pending decision. This makes a client retry harmless.
2. **New conflict on a target that already has a pending conflict** — the fingerprint differs. The new conflict is stored with `resolution_status = 'QUEUED'` (see §9). The target keeps at most one `PENDING` conflict, which preserves the existing uniqueness guarantee. Queued conflicts become `PENDING` one at a time after the pending one is closed.

This answers both questions: repeats are recognised by fingerprint; genuinely new conflicts are kept, not merged into the old one and not lost.

## 5. Identity and linkage

Each conflict row must name all of these, and no field may be filled from client-supplied text when the authenticated context already provides it:

| Field | Source |
|---|---|
| `store_id` | Authenticated store context, must equal the operation store |
| `table_name`, `record_uuid` | Operation identity |
| `conflict_type` | One of the five domain values |
| `operation_id` | Outbox idempotency key |
| `outbox_id` | Outbox row |
| `device_id` | Registered device of the operation; same-store composite foreign key |
| `detected_by_user_id` | Authenticated user of the operation |
| `local_record_json`, `remote_record_json` | Snapshots, immutable after insert |
| `conflict_fingerprint` | Computed by the server, unique per operation |
| `created_at` | Server clock |

The current `sync_conflicts` table has no `operation_id`, no `device_id`, no `outbox_id` and no fingerprint. That is the main structural gap this contract asks to close.

## 6. Audit

1. Detection writes one `audit_logs` row: action `CONFLICT_DETECTED`, with the conflict id, domain, target, operation id, device id, and both snapshot hashes — not the whole snapshots, to keep the audit row small.
2. Every status change writes one `audit_logs` row: `CONFLICT_QUEUED`, `CONFLICT_OPENED`, `CONFLICT_RESOLVED`, `CONFLICT_DISMISSED`. Actor, reason (5–500 characters), before/after status.
3. Audit rows are written in the same transaction as the change.
4. Conflicts and their events are append-only for business roles. A resolution never deletes a conflict row; it sets status and appends an event.
5. No secret, token or password is written to a conflict or audit row.

## 7. Who may handle a conflict

| Action | Who |
|---|---|
| See a conflict | Owner only, and only for its own store. Sellers never see money or inventory conflicts. |
| Resolve a conflict | Owner, with the domain permission: `inventory.adjust` for stock, `customers.write` for customer debt, `suppliers.write` for supplier debt, `sales.write` for invoices, `products.write` for prices. In addition, `sync.manage`. |
| Dismiss a conflict | Not allowed in this contract. A conflict is resolved by the corrective domain operation, or it stays open. |

A seller may never resolve, hide or re-classify a money or inventory conflict. A conflict created by a seller's operation is resolved by the owner.

## 8. How a conflict is processed

Resolution is a dedicated operation per domain. It does not write table rows directly.

| Domain | Required resolution operation | Invariants that must still hold |
|---|---|---|
| `INVENTORY` | A counted adjustment or a transfer, using `process_stock_adjustment` or the transfer RPCs | Non-negative balance unless authorized; movement evidence; ledger sequence; no row overwrite |
| `INVOICE` | Cancel/void plus a new sale, or a return with settlement | Balanced journal; allocation limits; no edit of a posted invoice |
| `CUSTOMER_DEBT` | An allocation or adjustment through the customer ledger RPC | Debt and credit balance reconciliation; no direct balance write |
| `SUPPLIER_DEBT` | The same pattern on the supplier ledger | Same |
| `PRICE` | Owner price change through the price RPC | Price audit snapshot; seller ceiling unchanged by the operation |

Each resolution:

1. Locks the conflict row, then the target rows, in the approved lock order.
2. Verifies the authenticated owner, store and domain permission.
3. Requires a reason (5–500 characters).
4. Executes the domain RPC, which validates the accounting and stock rules.
5. Records the conflict status, the resolution request hash, the resulting operation id and the audit events in one transaction.
6. Returns a duplicate result for an exact retry, and rejects a changed retry.

## 9. Data model changes this contract asks for

Not implemented. Requires approval.

1. `sync_conflicts`: add `operation_id UUID`, `outbox_id UUID`, `device_id UUID`, `detected_by_user_id UUID`, `conflict_fingerprint TEXT NOT NULL`, `resolution_request_hash TEXT`, `resolution_operation_id UUID`.
2. `sync_conflicts.resolution_status`: add `QUEUED`. Keep the existing `PENDING` unique index per store/table/record.
3. New table `sync_conflict_events`: append-only, with conflict id, event type, actor, reason, status before/after, created_at. RLS owner-read only. No write grant to `authenticated`.
4. Unique index on `(store_id, conflict_fingerprint)` for idempotent detection.
5. Same-store composite foreign keys for `device_id`, `outbox_id` and `operation_id`.
6. Pull: conflicts are owner-only and read-only for the client. No client Push into `sync_conflicts`.

## 10. Not in this contract

- Automatic resolution of any domain.
- Last Write Wins.
- Extending `resolve_sync_conflict` to money or inventory.
- Conflict creation from a background job without a device operation.
- Any Flutter conflict screen.
- Any Staging or Production change.

## 11. Acceptance tests the implementation must pass

1. Two devices sell the last unit offline. After sync, exactly one sale applies and exactly one `INVENTORY` conflict exists with the correct operation, device and snapshots.
2. The losing device retries the same operation 10 times. One conflict row, one audit detection event.
3. A new conflicting operation on the same target while a conflict is pending produces a `QUEUED` row, not a second `PENDING` row.
4. A seller cannot see, resolve or dismiss the conflict.
5. The owner resolves the inventory conflict through an authorized adjustment with a reason. Journal stays balanced and the stock ledger reconciles.
6. An exact retry of the resolution returns `duplicate = true` and writes no second audit row.
7. A changed retry of the resolution is rejected.
8. `resolve_sync_conflict` still rejects `INVENTORY`, `INVOICE`, `CUSTOMER_DEBT`, `SUPPLIER_DEBT` and `PRICE`.
9. No resolution path deletes a conflict row or edits a posted invoice.
10. `sync_conflict_events` rejects UPDATE and DELETE from `authenticated`.

## 12. Decisions needed from the owner before implementation

1. Confirm the five domain types and their detection rule in §3.
2. Confirm that `QUEUED` replaces "one pending conflict only, new conflict is dropped".
3. Confirm the audit payload stores snapshot hashes, not full snapshots.
4. Confirm that dismissal is not allowed, so the only way to close a conflict is a corrective domain operation.
5. Confirm the resolution permissions per domain in §7.

**Stop point:** implementation of money and inventory conflict creation starts only after this contract is approved.
