# Phase A / C4.2 Phase 1 review package

All tests ran on disposable local PostgreSQL 16 databases only. No commit, push,
deployment, or migration ran against Staging, Production, or any real database.

**Status:** C4.2 Phase 1 is implemented locally. The 2026-12-19 review corrections
are applied. Independent acceptance remains **OPEN**; Phase 2 has not started.

## Package contents

- `migrations/` — copies of the four Phase 1 migration files.
- `tests/` — copies of the SQL regressions, the replay script, and the
  two-session concurrency script.
- `test_outputs/` — actual logs from the final runs:
  - `c42_lifecycle.log`, `c42_integration.log`, `c42_concurrency.log`,
    `c42_replay.log`
  - `old_tests_baseline.log`, `old_tests_c42.log` (canonical CI order on both
    databases)
  - `old_phase3_accounting_baseline.log`,
    `old_phase3_accounting_c42.log` (canonical order; both pass)
- `tracked_changes.diff` — branch diff from the Phase 1 base (`589e7ff^`) to
  the package HEAD, limited to `supabase/migrations/` and `tests/`: the code
  and test surface under review.
- `full_phase1.patch` — the same base-to-HEAD diff for every path except the
  four generated artifact files, so the patch never contains itself.
- `git_diff_stat.txt` — `git diff --stat` for the full patch range.
- `git_status.txt` — the working-tree state recorded at the package refresh.

## Answers to the four audit questions

### 1. Account 2120 in Phase 1

- Migration 2 (`20261218100000`) adds `2120` only to the default chart of
  accounts (for existing stores and for new stores through the existing store
  seed trigger) using `ON CONFLICT (store_id, account_code) DO NOTHING`.
- It creates no `invoice_refund_obligations` rows and posts no ledger entries.
- A refund obligation is created only by `process_invoice_void`,
  `process_invoice_amendment`, or `process_invoice_settlement_reversal` when a
  paid amount is settled as `REFUND`. `CREDIT` uses `2100` and creates no
  obligation.
- Evidence: lifecycle `A1/A1b` and integration `A1` check a fresh store has
  exactly one active `2120`, zero obligations, zero `2120` ledger rows, and that
  replaying `seed_default_chart_of_accounts` changes nothing. Lifecycle `L2/L8`
  checks obligations exist only for `REFUND` paths.

### 2. Stock movement reversals

- Reversal rows require `correction_id` and `reversal_of_movement_id`, and must
  be `RETURN_IN` with the original type, item, product, store, cost, unit, and
  location. A reversal of a reversal is rejected.
- Remaining reversible quantity is checked as:
  `SUM(existing reversal quantities) + NEW.quantity <= original.quantity`.
  Over-reversal raises `STOCK_MOVEMENT_ALREADY_REVERSED`.
- The correction RPC locks the invoice row `FOR UPDATE`, serialising corrections
  for one invoice. The validation trigger now locks the original movement row
  `FOR UPDATE` before it sums existing reversals, so two concurrent inserts
  cannot both pass the check.
- Evidence:
  - lifecycle `L1`, `L10`, audit `B1` (4→5→4→3→2 sequential amendments with
    replay), `B2` (decimal quantities with a conversion unit: 1.5 kg × 12 =
    18 pcs, 3 + 9 + 6 reassembled; direct over-reversal rejected), and audit
    `B2` cross-invoice correction rejection.
  - concurrency `D`: two sessions insert a reversal of the same movement; one
    commits, the other waits and fails with `STOCK_MOVEMENT_ALREADY_REVERSED`.
    Total reversed quantity stays 1.
  - concurrency `A`, `B`, `E`: concurrent amendments, amendment vs return, and
    two returns of the last unit never exceed the remaining quantity.
- Review fix applied: when a later decrease follows an increase, the RPC skips
  fully reversed layers when choosing the next original movement.

### 3. Invoice billing and settlement versions

- `billing_version` and `settlement_version` start at `1` on new sales.
- Void: both +1. Amendment: both +1. Settlement reversal: `billing_version`
  unchanged, `settlement_version` +1.
- Return: `settlement_version` +1 once per committed return.
- Payment: `settlement_version` +1 per new allocation, for every invoice in the
  payment.
- Review fix applied: the earlier trigger/GUC design was removed because any
  authenticated user could set a custom GUC. The bump now runs inside
  `process_customer_payment` after `process_customer_payment_pre_accounting`
  succeeds. Replay and conflict return before the bump; an exception rolls the
  whole transaction back.
- Version conflicts are now **recorded, not raised**:
  - `process_invoice_void`, `process_invoice_amendment`, and
    `process_invoice_settlement_reversal` compare the expected versions after
    locking the invoice. A mismatch calls `_record_sync_conflict(..., 'INVOICE')`
    and returns its structured result. Because the RPC returns normally, the
    conflict row, event, and audit row commit; the transaction is not rolled
    back.
  - Replaying the same operation returns `_c3_conflict_result`, not
    `replayed=true`. The conflict row is kept.
  - The C2 snapshot allowlist now includes `billing_version` and
    `settlement_version` for `invoices`; other tables keep the approved list.
- Evidence: integration `I2` (multi-allocation payment +1 each), `I2b` (payment
  replay does not bump again), `I2c` (failed multi-allocation payment leaves no
  version bump, payment, allocation, or journal), `I2d` (caller-set GUC has no
  effect), lifecycle `I2/L8/L9`, and lifecycle audit `D` (all three RPCs record
  a persisted `INVOICE` conflict; no correction, stock, ledger, or invoice
  write; replay returns the conflict).
- Concurrency `A` and `C`: the losing amendment/reversal gets an `INVOICE`
  conflict that is still present after commit; only one correction applies.

### 4. Migrations and permissions

- The four migrations were applied together on an empty database, then applied
  a second time with one store seeded. Replay leaves: 2 version columns,
  3 link columns, exactly one active `2120`, 20 chart accounts (no duplicate),
  0 obligations, and no legacy GUC trigger.
- `preflight_invoice_stock_links_v2` is now **owner-only**: it requires an
  authenticated active `owner` in the store and `sync.manage`. The seller test
  receives `42501`; the owner receives the classification rows.
- `authenticated` can execute only the 5-argument device-bound wrappers and
  `preflight_invoice_stock_links_v2`. The 3-argument RPCs, internal helpers, and
  `seed_default_chart_of_accounts` are revoked from `PUBLIC`, `anon`,
  `authenticated`, and `service_role`.
- New correction tables have RLS enabled, no write grants to client roles, and
  no SELECT policy (read-only grant exists but returns no rows without a policy).
- Every RPC resolves the caller as an active user in the store with the active
  `owner` role and required permission. A seller or a different store's owner is
  rejected.
- Evidence: lifecycle audit `C/C2/C3` (catalog privilege checks, direct
  authenticated calls denied with `42501`, seller preflight denied, direct
  insert denied, missing device credential rejected) and `B1` cross-store owner
  rejection.

## Return behavior with expected invoice versions

`process_sale_return_pre_accounting` now accepts optional
`expected_billing_version` and `expected_settlement_version`.

- If `expected_billing_version` is sent and differs from the stored value, the
  return records an `INVOICE` conflict (`INVOICE_BILLING_VERSION_CHANGED`) and
  writes no return, no stock, no ledger, and no customer change.
- If the invoice is `CANCELLED` and the device sent the pre-void billing
  version, the conflict reason is `INVOICE_VOIDED_AFTER_BASE_STATE`.
- If the invoice has `billing_version > 1` and the request omits
  `expected_billing_version`, the RPC refuses with
  `INVOICE_BASE_VERSION_REQUIRED`. It cannot tell a stale device from a current
  one, so it does not guess.
- A mismatch of `settlement_version` alone does **not** block a correct return,
  because payments, prior returns, and settlement reversals do not change the
  invoice lines.
- The accounting wrapper `process_sale_return` passes the structured conflict
  back before it looks for a return row, so a conflict is never reported as a
  missing return.
- Replay of a conflicted return returns the stored conflict, not success.

### Behavioral comparison with the previous return function

The previous implementation is `process_sale_return` in
`20261202160300_business_returns_repair.sql:97` (later renamed to
`process_sale_return_pre_accounting`).

Intended differences:
1. Effective quantities and line totals come from `v_invoice_effective_lines`
   instead of `invoice_items`; this is required after an amendment.
2. The source-location query ignores correction movements
   (`correction_id IS NULL`). Original sale movements are unchanged. This keeps
   amendment-created OUT movements from changing the inferred return location.
3. The expected billing version is checked and conflicts are recorded, and
   `settlement_version` is incremented once.

Everything else is kept: validation order, unit conversion, proportional line
refund, weighted-average cost update, customer debt/credit handling,
`OWNER_SETTLEMENT` behavior, stock movement fields, and the JSON result fields.
Any other behavioral difference is a defect.

## Correction round — 2026-12-19

1. **Preflight privilege:** owner role + `sync.manage` required; seller rejected
   with an explicit test.
2. **Conflict persistence:** version mismatches in void, amendment, settlement
   reversal, and stale return return a structured conflict instead of raising;
   replay returns the stored conflict. Tests verify the row exists after the RPC
   and that no business row was written.
3. **Return base version:** expected versions accepted and checked; amended
   invoice requires the billing version; settlement-only mismatch is allowed.
4. **Concurrency:** new two-session script covers concurrent amendments,
   amendment vs return, concurrent settlement reversals, concurrent stock
   reversals, and concurrent returns. Lock waits are recorded from
   `pg_stat_activity`.
5. **Stock trigger:** original movement is locked `FOR UPDATE` before the
   reversible-quantity check.
6. **Accounting test failure:** root cause is a missing supplier-debt fixture
   from `phase2-business-regression`, not a C4.2 regression. The canonical CI
   order passes on the baseline and C4.2 databases.
7. **Docs and CI:** status documents updated; C4.2 lifecycle, integration,
   concurrency, and replay steps added to `sql-migrations-smoke.yml`.
8. **Allocation credit regression:** the first CI run on the correction commit
   failed in `phase2-concurrency.sh` with
   `Total allocations exceed invoice remaining amount`. Reproduced locally:
   the allocation trigger compared the **sum of earlier allocations plus the
   new amount** with `remaining_amount`, which already subtracted those earlier
   allocations. A 40-then-30 order therefore failed (40 + 30 > 60) while
   30-then-40 passed. The trigger now compares only the new amount with the
   current remaining credit, adding back the old amount on UPDATE. Integration
   `I2e` forces the 40-then-30 order; `phase2-concurrency.sh` passed three
   fresh local runs after the fix.
9. **Search-path regression:** the replacement of
   `validate_payment_allocations` in migration 2 dropped the pinned
   `search_path` added by `20261210150000`. The function now declares
   `SET search_path=pg_catalog,extensions,public,pg_temp`; the focused
   `phase3-internal-search-path-regression.sql` passes on a fresh chain.

## Actual test results (final files)

Local environment: PostgreSQL 16.16, disposable databases, `pgcrypto`,
`anon`/`authenticated`/`service_role`, `auth.uid()`.

| Test | Result |
| --- | --- |
| `tests/phase-a-c4-2-lifecycle-regression.sql` | PASS (`C4.2 Phase 1 lifecycle regression passed`) |
| `tests/phase-a-c4-2-integration-regression.sql` | PASS (`C4.2 Phase 1 integration regression passed`; `I2e` covers 40-then-30 allocations) |
| `tests/phase-a-c4-2-two-session-concurrency.sh` | PASS (5 scenarios, lock waits observed) |
| `tests/phase-a-c4-2-migration-replay.sh` | PASS (replay + lifecycle + integration + concurrency) |
| Old tests in canonical CI order, baseline and C4.2 | PASS (all 11 listed runs on both databases) |

Old tests run in this order on each database:
`phase2-business-regression`, `phase-a-c2-conflict-structure-regression`,
`phase-a-c3-conflict-production-regression`,
`phase-a-c4-1-corrective-regression`,
`phase-a-c4-1-final-corrective-regression`,
`phase-a-c4-1-preflight-lock-ordering-regression`,
`phase3-return-settlement-integrity-regression`,
`phase3-return-settlement-regression`,
`phase3-purchase-return-source-regression`,
`sales-return-allocation-global-invariant`, `phase3-accounting-regression`.

## Old-test failure diagnosis

`phase3-accounting-regression.sql` makes a supplier payment of 1, so the
supplier needs a positive payable. `phase2-business-regression.sql` creates that
payable earlier in the canonical CI sequence. When the two tests ran alone on a
minimal fixture, the supplier debt was 0 and the payment failed with
`Payment exceeds outstanding supplier debt`.

Proof: on both the baseline database (without the four C4.2 migrations) and the
C4.2 database, the full canonical order above passes, including
`phase3-accounting-regression`. The earlier failure was a fixture-order problem,
not a C4.2 behavior change.

## CI

`sql-migrations-smoke.yml` runs on pushes to `work/phase-a-foundation`. The
correction commit adds these steps:
- C4.2 Phase 1 lifecycle regression
- C4.2 Phase 1 integration regression
- C4.2 Phase 1 two-session concurrency regression
- C4.2 Phase 1 migration replay regression

### CI result on `bc0b282` (run 50476291884)

All steps through the focused search-path regression passed, including every
C4.2 step:

- C4.2 Phase 1 lifecycle regression — PASS
- C4.2 Phase 1 integration regression — PASS (includes `I2e`)
- C4.2 Phase 1 two-session concurrency regression — PASS
- C4.2 Phase 1 migration replay regression — PASS
- internal function search_path regression — PASS

The job then failed at **Run real two-session Outbox deadlock regression**
(`tests/phase2-outbox-real-deadlock.sh`) after a 30-second barrier timeout.
This test is outside C4.2. Its trigger waits for two sessions to reach a shared
barrier before inserting a category, but `apply_outbox_operation` now takes the
per-store sync counter lock first (C4.1). Two operations in the same store
serialize there, so the second session cannot reach the barrier and the first
times out. Reproduced locally with the same result. The test's deadlock
expectation is incompatible with same-store counter serialization; it needs a
separate repair decision (two-store fixture or revised expectation).

### CI result on `b36d430` (run 50477291145)

This run does **not** reach the Outbox step. It failed earlier, at
**Run Phase A C3 two-session concurrency regression**
(`tests/phase-a-c3-inventory-concurrency.sh`):

- every C4.2 step — PASS
- `phase3-accounting-regression` — PASS
- C3 two-session concurrency — **FAIL** in the payment scenario
  (`A payment session exited unexpectedly (C=3 D=0)`)
- internal function search_path, Outbox, and Push/Outbox steps — **SKIPPED**

The server log shows the failing session raised
`C3 concurrency barrier timeout. Other sessions: none`, while the other session
committed its payment successfully (`remaining_debt: 40`). The payment path was
correct; the barrier was not. It counted holders of a single transaction-level
shared lock. A session that saw both holders could pass, commit and release its
lock before the other session's 50 ms poll, so the slower session waited to the
30-second limit with no peer left.

Fix: the barrier is now two-way. Each session holds its own **session-level**
shared advisory lock (not released by `COMMIT`), waits for the peer key, polls
every 20 ms, and holds its own marker for 0.25 s after the peer confirmed it.
The C3 test passed 3 of 3 fresh-database runs locally after the change. The C4.1
store counter lock and every payment or conflict rule are unchanged.

### CI result on `c57a746` (run 50508065946)

The C3 barrier fix works in CI:

- Phase A C3 two-session concurrency regression — **PASS** (both scenarios;
  `PASS: C3 two-session sale serialization`, `PASS: C3 two-session payment serialization`)
- internal function search_path regression — **PASS** (the step now runs and is
  no longer skipped)
- every C4.2 step and `phase3-accounting-regression` — PASS
- Run real two-session Outbox deadlock regression — **FAIL**
  (`Barrier timeout (30s). Other sessions: pid=578 state=active`)
- Run authenticated Push and Outbox regression — **SKIPPED**

So the C3 blocker is gone. The only remaining red step is the pre-existing
Outbox deadlock test. Its diagnostic shows the second session connected and
active, but blocked on the C4.1 per-store sync counter lock inside
`apply_outbox_operation`, while the first session waits at the trigger barrier.
Two same-store Outbox operations can no longer enter that function at the same
time, so the test cannot create the deadlock it expects. This is a test design
issue that needs an owner decision; the C4.2 code is not involved.

### Outbox test fix: two stores

The owner decided to use two stores. The test now runs session A on the first
store and session B on a second store that the test creates. Each session has
its own owner and device. The C4.1 per-store counter lock no longer serialises
the two sessions, so both reach the test trigger and the real deadlock happens
on the store-independent `_batch2a_deadlock_locks` rows. The C4.1 lock, the
payment path and the conflict rules are unchanged.

The test passed 3 of 3 iterations on a fresh local database. Each iteration
reported `PASS: real two-session deadlock + recovery`, with one `40P01` victim
and one successful Push.

The first CI run on this change (`ab29f6f`) failed in one second with
`Device authentication failed`. The generic second-store fixture IDs already
exist in the CI database from earlier tests, so the new owner was not created.
The test now uses dedicated fixture IDs and a per-run username and device name.
It repeats safely on the same database; three local iterations pass.

### Evidence refresh — 2026-12-19 (acceptance review)

The diff artifacts were generated at `b36d430` and were not refreshed after the
C3 barrier and Outbox two-store fixes. `full_phase1.patch` had been overwritten
by a docs-only diff (12 lines, one hunk in the execution plan), and
`tracked_changes.diff` contained its own earlier content. Both are regenerated
from `589e7ff^` at the package HEAD. The generated artifact files are excluded
from `full_phase1.patch`, so no artifact contains itself.

The four migration copies and the four C4.2 test copies under
`docs/phase-a-c4-2-review/` are byte-identical to the tracked originals. The
corrected C3 and Outbox tests are not duplicated into the package; they appear
in `full_phase1.patch` only, because they belong to the shared test suite, not
to C4.2.

### CI result on `a7c14f1` (run 50513457725)

The SQL migration smoke test is **fully green**: all 71 steps passed. The Outbox
steps now run and pass:

- Run real two-session Outbox deadlock regression — **PASS** (5 s)
- Run authenticated Push and Outbox regression — **PASS** (no longer skipped)
- internal function search_path regression — **PASS**
- Phase A C3 two-session concurrency regression — **PASS**
- every C4.2 step — **PASS**

**Acceptance remains OPEN** until the owner gives the independent acceptance.
