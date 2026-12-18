# Phase A / C4.2 Phase 1 review package

All tests ran on disposable local PostgreSQL 16 databases only. No commit, push,
deployment, or migration ran against Staging, Production, or any real database.

## Package contents

- `migrations/` — copies of the four Phase 1 migration files.
- `tests/` — copies of the two SQL regression tests and the replay shell test.
- `test_outputs/` — actual logs from the final runs:
  - `c42_lifecycle.log`, `c42_integration.log`, `c42_replay.log`
  - `old_tests_baseline.log` (DB without the four C4.2 migrations)
  - `old_tests_c42.log` (same DB chain plus the four C4.2 migrations)
  - `old_phase3_accounting_baseline.log` and `old_phase3_accounting_c42.log`
- `full_phase1.patch` — full diff of tracked changes plus every new Phase 1 file
  (the four migrations, three tests, and the execution plan).
- `tracked_changes.diff`, `git_diff_stat.txt`, `git_status.txt`.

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
  for one invoice; the trigger repeats the quantity check on every insert.
- Evidence:
  - lifecycle `L1` (one reversal per original), `L10`, audit `B1` (4→5→4→3→2
    sequential amendments with replay), `B2` (decimal quantities with a
    conversion unit: 1.5 kg × 12 = 18 pcs, 3 + 9 + 6 reassembled; direct
    over-reversal rejected), and audit `B2` cross-invoice correction rejection.
  - lifecycle `L4/L6/L8` cover reversal of added lines and quantity layers.
- Review fix applied: when a later decrease follows an increase, the RPC now
  skips fully reversed layers when choosing the next original movement.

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
- Evidence: integration `I2` (multi-allocation payment +1 each), `I2b` (payment
  replay does not bump again), `I2c` (failed multi-allocation payment leaves no
  version bump, payment, allocation, or journal), `I2d` (caller-set GUC has no
  effect), and lifecycle `I2/L8/L9`.

### 4. Migrations and permissions

- The four migrations were applied together on an empty database, then applied
  a second time with one store seeded. Replay leaves: 2 version columns,
  3 link columns, exactly one active `2120`, 20 chart accounts (no duplicate),
  0 obligations, and no legacy GUC trigger.
- `authenticated` can execute only the 5-argument device-bound wrappers and
  `preflight_invoice_stock_links_v2`. The 3-argument RPCs, internal helpers, and
  `seed_default_chart_of_accounts` are revoked from `PUBLIC`, `anon`,
  `authenticated`, and `service_role`.
- New correction tables have RLS enabled, no write grants to client roles, and
  no SELECT policy (read-only grant exists but returns no rows without a policy).
- Every RPC resolves the caller as an active user in the store with the active
  `owner` role and required permission. A seller or a different store's owner is
  rejected.
- Evidence: lifecycle audit `C/C2` (catalog privilege checks, direct authenticated
  calls denied with `42501`, direct insert denied, missing device credential
  rejected) and `B1` cross-store owner rejection.

## Actual test results (final files)

| Test | Result |
| --- | --- |
| `tests/phase-a-c4-2-lifecycle-regression.sql` | PASS (`C4.2 Phase 1 lifecycle regression passed`) |
| `tests/phase-a-c4-2-integration-regression.sql` | PASS (`C4.2 Phase 1 integration regression passed`) |
| `tests/phase-a-c4-2-migration-replay.sh` | PASS (all four checks) |
| `phase-a-c2-conflict-structure-regression.sql` | PASS on baseline and C4.2 |
| `phase-a-c3-conflict-production-regression.sql` | PASS on baseline and C4.2 |
| `phase-a-c4-1-corrective-regression.sql` | PASS on baseline and C4.2 |
| `phase-a-c4-1-final-corrective-regression.sql` | PASS on baseline and C4.2 |
| `phase-a-c4-1-preflight-lock-ordering-regression.sql` | PASS on baseline and C4.2 |
| `phase3-return-settlement-integrity-regression.sql` | PASS on baseline and C4.2 |
| `phase3-return-settlement-regression.sql` | PASS on baseline and C4.2 |
| `phase3-purchase-return-source-regression.sql` | PASS on baseline and C4.2 |
| `sales-return-allocation-global-invariant.sql` | PASS on baseline and C4.2 |
| `phase3-accounting-regression.sql` | FAIL on baseline and C4.2 with the same error |

### Old-test comparison notes

- The old tests are not standalone: they assume a shared fixture store
  `10000000-0000-4000-8000-000000000001` and owner user
  `30000000-0000-4000-8000-000000000001`. Without that fixture they fail
  identically on the baseline database and the C4.2 database (for example
  `Default chart of accounts is incomplete` and `sync.manage permission
  required`), so the comparison above seeds the same fixture in both databases.
- With the shared fixture, every listed old test passes on both databases except
  `phase3-accounting-regression.sql`, which fails on both with
  `Payment exceeds outstanding supplier debt`. This is a pre-existing failure in
  the test fixture/order, not caused by the C4.2 migrations, but it is still an
  open old-test defect and is not documented as a known failure. It should be
  fixed separately from C4.2.

## Review fixes made after the first report

1. Amendment skips fully reversed stock layers and rejects a duplicate item in
   one amendment (`DUPLICATE_AMENDMENT_ITEM`).
2. Payment version bump moved from a forgeable session GUC/trigger into the
   payment wrapper after a successful pre-accounting call.
3. Settlement reversal rejects duplicate, missing, and other-invoice allocation
   IDs before writing.
4. Tests expanded for sequential reversals, decimal/conversion units,
   cross-invoice/cross-store isolation, payment rollback and replay, GUC
   tampering, fresh-store `2120` behavior, replay side effects, and direct
   privileges as `authenticated`.
