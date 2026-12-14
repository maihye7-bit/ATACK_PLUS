# Phase A — C1 closure report (conflict contract freeze)

**Date:** 2026-12-14. **Branch:** `work/phase-a-foundation`. **Start commit:** `172d9ed`.
**Result:** C1 is **closed**. The contract is approved in writing.
**No SQL, no migration, no database change, no conflict handling in this stage.**

## 1. What C1 covers

C1 freezes the contract for money and inventory conflicts. It is a document stage only. Five domains are covered: `INVENTORY`, `INVOICE`, `CUSTOMER_DEBT`, `SUPPLIER_DEBT` and `PRICE`.

## 2. Files changed and why

| File | Change | Why |
|---|---|---|
| `docs/PHASE_A_CONFLICT_CONTRACT.md` | Revision 2 → revision 3 | Records the owner's written approval of decisions 1–6, and adds the two clarifications the owner required. |
| `docs/PHASE_A_C1_CLOSURE_REPORT.md` | New | This report. It is the C1 exit record. |

### 2.1 The two clarifications, as written in the contract

1. **§10.1 — one transaction only.** The resolution RPC opens and closes one PostgreSQL transaction. Domain work runs through internal functions called inside that same transaction, with the caller identity passed as a parameter. A nested HTTP, PostgREST or second-connection RPC is not allowed, because it would be a second transaction. A savepoint may only read a domain error and then fail closed. If a domain effect cannot run in the caller's transaction, C4 adds an internal variant of that function; the existing public function keeps its behavior and delegates to it. If one transaction is not possible, that domain resolution is not delivered and is reported.
2. **§7.1 — reason lengths.** Cancellation reasons are 20–500 characters. All other audit reasons are 5–500 characters. Both bounds are counted on trimmed text. The database check constraint carries both bounds, and the stricter bound applies to any cancellation row.

The owner approved the stronger bound for cancellation and the general bound for the other events. The difference is now stated in one table, so implementation cannot merge the two rules by mistake.

### 2.2 Approval record

| # | Decision | State |
|---|---|---|
| 1 | Detection: debt conflicts from allocation and ledger validity; price conflicts separated from permission rejections | Approved |
| 2 | `QUEUED` ordering with no dropped conflict | Approved |
| 3 | Snapshot hashes in `audit_logs`; filtered snapshots in the conflict row | Approved |
| 4 | Explicit, audited cancellation instead of ignoring or deleting | Approved |
| 5 | Owner role required on top of the domain permission | Approved |
| 6 | One transaction on every resolution path | Approved |

Rules the owner reconfirmed:

- Two correct payments do not become a conflict only because the balance differs.
- A seller permission rejection is not a stored conflict.
- A seller cannot handle a money or inventory conflict, even with the domain permission.
- A blocked operation is never deleted or silently ignored.
- Stock or ledger state must not change while the conflict stays open.
- No automatic resolution by JSON or Last Write Wins.

## 3. Checks run

| Check | Result |
|---|---|
| HEAD verified before editing | `172d9ed` on `work/phase-a-foundation`, clean tree |
| Contract sections 3, 4, 6, 7, 8, 9, 10, 14 read in full before editing | Done |
| `sync.manage` exists as a permission code | Confirmed in `supabase/migrations/20261202160000_initial_schema.sql` and used by `resolve_sync_conflict` |
| Current `resolution_status` values | Confirmed: `PENDING`, `ACCEPT_LOCAL`, `ACCEPT_REMOTE`, `MERGE`, `ACCEPT_DELETE` (`20261202162800_phase6_safe_conflict_resolution.sql`) |
| Contract is internally consistent after the edit | Read back after the edit |
| SQL, migration or database change | None, by design |

No SQL was run. No test was needed for a document change.

## 4. Not done, and why

| Item | Reason |
|---|---|
| C2 data structure | Correctly out of scope. It starts after this report and after the snapshot allowlist. |
| Per-table snapshot allowlist | Deferred by the owner. It is a C2 input, not a C1 claim. A draft is in `PHASE_A_C2_DESIGN.md` §3 and waits for confirmation. |
| Invoice void RPC | Deferred. It needs its own contract: balanced reversal, stock return, audit. Until it exists, an `INVOICE` conflict stays open. |
| SQL smoke and Auth smoke as evidence for the contract | The owner stated these are not a substitute for reading the contract. They are not used as C1 evidence. |
| Local `flutter analyze` / `flutter test` | No Flutter or Dart in this environment. Not relevant to a document change. |

## 5. Risks

1. **The allowlist is a real gate.** If C2 starts without a precise column list per table, the snapshot filter becomes a guess. Guessing can copy a device token or a personal note into a conflict row. This is why C2 waits for the list.
2. **The invoice domain has no void RPC.** The contract states this. An `INVOICE` conflict cannot close until C4 designs and adds that function. Until then the conflict stays open, which is correct but it is a backlog item.
3. **Internal function variants for C4.** If an existing domain function cannot run in the caller's transaction, C4 must add an internal variant. The owner must review that change, because it touches money functions.
4. **Two reason bounds in one constraint.** A single check constraint with two bounds is easy to simplify by mistake later. The §7.1 table and its test in C4 are the guard.

## 6. Stage state

| Stage | State |
|---|---|
| C1 — contract freeze | **Closed** |
| C2 — data structure | Not started. Waits for the per-table snapshot allowlist. |
| C3 — conflict production | Not approved |
| C4 — resolution | Not approved. Includes the invoice void decision. |
| C5 — acceptance | Not approved |

C2 starts with the data structure only: `sync_conflicts` columns, `sync_conflict_events`, indexes and the fail-closed preflight. No detection logic and no resolution logic in C2.

**C2 preparation:** `docs/PHASE_A_C2_DESIGN.md` holds the design, the per-table allowlist and four open items for the owner. One of them is a real gap: `audit_logs.action` cannot store any `CONFLICT_*` value today. No SQL is written until the owner answers them.
