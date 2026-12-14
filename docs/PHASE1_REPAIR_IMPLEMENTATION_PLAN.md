# ATACK PLUS — Phase 1 Repair Implementation Plan

**Status:** Single consolidated implementation tracker. This file replaces every earlier copy of this plan on every branch.
**Consolidated:** 2026-12-13
**Reference branch:** `integration/unified-pg16-phase-b-owner-auth`
**Baseline:** Approved `PHASE1_POST_IMPLEMENTATION_AUDIT_AND_FIX_PLAN.md`
**Environment verified so far:** Disposable PostgreSQL 16 / Supabase Auth and PostgREST CI, plus managed Supabase Staging `ATACK-PLUS-STAGING`.

## 0. Consolidated status — done and remaining (2026-12-13)

### 0.1 Why this section exists

Five different copies of this plan existed on the branches. Each copy stopped at a different date. Two copies (`fix/owner-email-login`, `feature/phase-b-owner-dashboard`) held sections 21 and 22 that the newer copies lost. This version merges all five copies into one file.

| Source copy | Lines | Content merged into this file |
|---|---:|---|
| `main` | 306 | Sections 1–16 (original plan, superseded) |
| `repair/verified-fixes`, `fix/phase-zero-stabilization` | 945 | Sections 17–20.8 (implementation register) |
| `fix/owner-email-login*`, `feature/phase-b-owner-dashboard`, `fix/sync-reliability` | 1073 | **Sections 21–22, restored at the end of this file** |
| `feature/phase-2b-sync-diagnostics` | 1423 | Sections 20.9–20.24 (Staging and CI evidence) |
| `integration/*`, `ci/seller-profile-lookup-pg16` | 1898 | Newest history, used as the base of this file |

`docs/PHASE1_POST_IMPLEMENTATION_AUDIT_AND_FIX_PLAN.md` (652 lines, blob `4292fa8c`) is identical on all 14 branches. It is the approved audit baseline; this plan implements it.

**Rule:** the history below §1 is preserved as a dated record. When a statement below conflicts with this section, this section is correct. Every future repair must append its files, reason, test evidence, CI run ID and remaining deployment boundary here before it is reported closed.

### 0.2 What is done

| Area | State | Evidence |
|---|---|---|
| Stage 1 — same-store referential integrity | Implemented; automated SQL regression passed; **G1 not closed** | Migrations `PHASE1_REPAIR_001..003`; run `45995177555` (SQL), `45995177653` (Auth) |
| Stage 2 — soft delete, tombstones, retention | Server side implemented and CI-verified; **G2 open for client and Staging acceptance** | 16 history FKs set to RESTRICT; fail-closed child Change Log; runs `46154120813`, `46154120793` |
| Stage 3 — warehouses, stock, negative inventory (Parts A–E) | Implemented and CI-verified; **G3 open for Flutter UI and Staging** | Runs `46180611904`, `46180611924` |
| Stage 4 — device lifecycle and cursor | Implemented and CI-verified; client acceptance open | Runs `46247420521`, `46247420534` |
| Stage 5 — pull, ACK, change-log contract | Implemented and CI-verified; Flutter page-apply/ACK proof open | Runs `46250616852`, `46250616874` |
| Stage 6 — safe conflict resolution | Metadata-only resolver CI-verified; **G6 partial** | Runs `46253490997`, `46253490993` |
| Stage 7 — RLS, grants, function hardening, audit | Implemented and CI-verified (R1–R7) | Commit `90c530a` |
| Stage 8 — full regression and Staging acceptance | **Open** | Not started as a formal stage |
| Nine-function `search_path` hardening | Implemented, CI-verified, then applied to Staging | Run group `48633129392`; Staging S1 PASS |
| Staging migration parity | 50 of 50 migrations applied | S1 addendum, 2026-12-10 |
| Staging Edge Function | `create-seller-account` deployed, `verify_jwt=true`, version 1 | S2 addendum, 2026-12-10 |
| Flutter owner features | Present: real email owner login, owner dashboard, six owner modules, sales administration, customer and supplier create/edit, customer and supplier account statements, local Outbox, sync diagnostics | Source and widget tests on the reference branch; `flutter analyze` = no issues on Flutter 3.50.3 |
| Repository hygiene | Stray log files removed; Flutter pinned to `3.50.3` in `apps/atack_plus_app/.fvmrc`; CI reads that file | Commit `d38a785` on the reference branch |
| Automated checks | 50 SQL migrations, 5 GitHub workflows, 70 test scripts, 20 Flutter test files | Repository tree, 2026-12-13 |

**Caveat:** a green CI run proves only the steps that run in it. It is not device, Staging or Production acceptance.

### 0.3 What must still be done, in order

1. **G0 — baseline package.** Record file hashes, database inventory, a verified backup and restore/readability proof. Stage 0 is still open.
2. **G1 — relationship-matrix sign-off.** Review the legacy-data preflight against the intended Staging data.
3. **Staging S3 — first owner (user action).** Create the dedicated Staging owner and store through the approved manual first-owner procedure. No JWT test can start before this. Do not use `service_role` in place of owner or seller JWTs.
4. **Staging S4 — real JWT flows.** Owner login, seller provisioning, seller login, role limits, device registration, sale/return queue, sync, replay, error recovery.
5. **Staging S5 — closeout.** Pass Gates A–E in `STAGING_TEST_REPORT.md` with reviewable evidence. Gate A (Production backup and restore proof) is still PENDING / BLOCKED.
6. **Stage 8 — full regression.** Run the accepted full regression set and record exact run IDs.
7. **Flutter acceptance register.** Debug APK on the emulator, offline cold start, process kill and restart, one-device replay, then two-device delivery/ACK/tombstone. Record PASS / FAIL / BLOCKED / NOT RUN.
8. **Printing and barcode hardware.** No invoice-printing or printer code exists in the repository. Barcode support is text search only; camera/scanner hardware is not verified.
9. **Release metadata.** Set a stable Android application ID and namespace, app name and icon, Windows product metadata, release signing and version policy.
10. **G6 conflict work.** No approved financial or inventory conflict-resolution contract exists. Flutter conflict UI and local-state handling remain deferred.
11. **Security-linter disposition.** Record a final written decision for the 49 `SECURITY DEFINER` functions, the 9 mutable-`search_path` functions (hardening applied for the approved nine) and the 5 RLS tables without direct policies. The read-only triage is in §20.14; a final closure record is missing.
12. **Branch consolidation decision.** These branches are not merged into the reference branch: `fix/owner-email-login`, `fix/owner-email-login-clean`, `fix/phase-b-regression-bundle`, `fix/sync-reliability`, `feature/phase-b-owner-dashboard`, `integration/pg16-phase-b-owner-login`, `integration/pg16-unified-merge-20261212`, `integration/phase-b-owner-login`. These four are already contained: `repair/verified-fixes`, `fix/phase-zero-stabilization`, `feature/phase-2b-sync-diagnostics`, `ci/seller-profile-lookup-pg16`. Deleting or merging a branch needs explicit approval.
    **Closed for decision by group C.** Each of the eight branches was compared with the reference branch at file level, and the result is recorded in `docs/BRANCH_CONSOLIDATION_REPORT.md` §10. Decision: keep every branch, do not merge, do not delete, do not archive. Their content is older than the reference branch, and no branch holds a SQL migration that the reference branch lacks. Two unique code items were found and not transferred: the customers snapshot columns `address`, `city`, `tax_number` (§10.5, C-U1) and the snapshot failure test that needs an engine error model (§10.5, C-U2). Branch deletion or archiving still needs its own approval.
13. **Merge, Pull Request and Production.** Not authorized. `main` and Production stay untouched.

### 0.4 What this document does not claim

- CI is not acceptance.
- Staging is not Production.
- Source presence is not a delivered user flow.
- The Flutter test suite was not run as part of this documentation change. A local `flutter test` is blocked here because `flutter_zxing` needs a native Linux toolchain that this environment does not have.

### 0.5 Phase A repair batch — 2026-12-14 (customer data loss, SQL branch coverage, records)

Ordered by the owner: G0 → A → B → D → C (contract only) → E.

**Starting commit:** `a41be5604593f98a7c2a32bbb9a599f033e5b3a8`. **Batch commit:** `53234246f79f42716bc73ae548694926e811c94e` on `work/phase-a-foundation`.

| Item | Files | Reason | Evidence | Boundary |
|---|---|---|---|---|
| G0 baseline | `docs/PHASE_A_G0_BASELINE.md`, `docs/baselines/phase-a-g0-20261214-file-manifest.sha256` | Record the rollback point and fingerprints before the first edit | 67-entry manifest, SHA-256 `ec9a5ded…`, HEAD/tree recorded | Database backup and restore proof **BLOCKED**: no `psql`, `pg_dump`, Docker or credentials in this environment. No database was touched. |
| A — customer snapshot | `apps/atack_plus_app/lib/src/sync_engine.dart` | The `customers` snapshot selected 9 columns and dropped `address`, `city`, `tax_number`, so the pulled row could not hold them | `sync_snapshot_contract_test.dart` now asserts the three columns in the request | Flutter CI only; no device test |
| A — partial update | `apps/atack_plus_app/lib/src/owner_business_module_page.dart` | The party editor sent every field on save, so an untouched field reached the Outbox as `null` and could erase stored data | `_partyChanges` now compares with the stored row and sends only changed fields; empty change set is refused with a message | Same |
| A — tests | `test/owner_business_module_page_test.dart`, `test/owner_operation_queue_test.dart`, `test/sync_snapshot_contract_test.dart` | Prove the phone-only edit keeps address, city and tax number | 3 new tests | Same |
| B — SQL branch coverage | `.github/workflows/sql-migrations-smoke.yml` | The SQL workflow did not run on this branch, so migration evidence came from another branch's head | `work/phase-a-foundation` added to `on.push.branches`; `workflow_dispatch` was already present | Runs only the disposable CI PostgreSQL. No Production step. |
| D — closure record | `docs/PHASE_A_SECURITY_CLOSURE_RECORD.md` | Written decision for the 49 `SECURITY DEFINER` functions, the mutable-`search_path` set and the RLS tables with no direct policy, plus G1 | Records the enforcing regression and the three catalog queries that close it | Live catalog export and G1 Staging sign-off remain **BLOCKED** |
| C1 — conflict contract | `docs/PHASE_A_CONFLICT_CONTRACT.md`, `docs/PHASE_A_C1_CLOSURE_REPORT.md` | Contract for `INVENTORY`, `INVOICE`, `CUSTOMER_DEBT`, `SUPPLIER_DEBT` and `PRICE` | Revision 3: decisions 1–6 **approved in writing by the owner on 2026-12-14**; §10.1 fixes one PostgreSQL transaction with internal function calls; §7.1 fixes 20–500 characters for cancellation and 5–500 for other audit reasons; §15 lists the two deferred items (invoice void RPC, per-table snapshot allowlist) | **C1 closed.** No SQL, no database change. C2 waits for the per-table snapshot allowlist. C3 and C4 need their own approval. |

| C2 — conflict structure | `docs/PHASE_A_C2_DESIGN.md`, `docs/PHASE_A_C2_REPORT.md`, `supabase/migrations/20261214120000_phase_a_c2_preflight.sql`, `supabase/migrations/20261214120100_phase_a_c2_conflict_structure.sql`, `tests/phase-a-c2-conflict-structure-regression.sql` | Structure only: `sync_conflicts` columns, `sync_conflict_events`, indexes, same-store keys, the per-table snapshot allowlist and the five `CONFLICT_*` audit actions | Approved in writing by the owner on 2026-12-14 (option A and the four decisions). Fail-closed preflight, replay-safe DDL, `SETTLE` kept, `PENDING` index kept, `QUEUED` queue order, no write grant to `authenticated` on events, no SQLite change | **Implemented and verified on a disposable PostgreSQL 16 database.** C3 (detection) and C4 (resolution) are not started. |

**C2 approval (2026-12-14):** the owner approved option A for `audit_logs.action`, the §3 allowlist table by table, exclusion of customer and supplier contact fields, and exclusion of `old_values_json`/`new_values_json`. Approval covers the C2 structure and snapshot allowlist only. C3, C4, the invoice void RPC, Staging, Production and a merge to `main` stay out of scope.

**C1 approval (2026-12-14):** the owner approved decisions 1–6 after reading §3, §4, §6, §7, §8, §9, §10 and §14 in the document itself, and stated that SQL smoke and Auth smoke runs are not a substitute for that review. Approval covers C1 only. The invoice void RPC and the exact snapshot field allowlist per table stay deferred and block C4 and C2 respectively.

**CI evidence on the C1 closure commit `d05994c012790ae2d68db1955fae7c46e4de1b04`:** Flutter CI run `49327054677` **success**, SQL migration smoke run `49327054933` **success**, Supabase Auth integration run `49327054665` **success**. The commit changes documentation only. Earlier head `172d9ed`: Flutter CI run `49317893847` **success**, SQL run `49317893818` **success**, Auth run `49317893864` **success**.

**CI evidence on `fbe3e4647d0689780afcb580f36745aa9aa1e0cf`:**

- Flutter CI run 102 (`49311278331`): `Analyze and test` **success** — `flutter analyze` step and the full `flutter test` step, including the 3 new customer tests.
- SQL migration smoke test run 1080 (`49311278464`): **success** — 61 steps, including the migration chain, the security catalog twice, the return-settlement integrity regression, the Pull/ACK and device regressions and the SQLite migration regressions. This is the first SQL evidence tied to this branch's own head.
- Supabase Auth integration run 943 (`49311278477`): **success** — local Supabase stack, real owner/seller JWTs, D3.2 synchronization regression and the seller sale replay idempotency smoke.

The same three workflows also passed on `53234246f79f42716bc73ae548694926e811c94e` (Flutter run 101 `49309307027`, SQL run `49309307249`).

**Fingerprint check after the batch:** `sha256sum -c docs/baselines/phase-a-g0-20261214-file-manifest.sha256` reports exactly 6 changed files, all of them intended (the workflow and the five Dart files). **0** migration files differ from the G0 baseline.

**Client boundary:** the customer fix is proven by unit and widget tests in CI, not on a device, an emulator or Staging. No offline restart, no real JWT flow and no Staging acceptance is claimed here.

---

## 1. Authorization boundary

This document converts the approved audit findings into an ordered implementation plan. It does **not** authorize editing project files, changing the database, running migrations, or modifying Supabase. Each implementation stage requires separate explicit approval.

The current Phase 1 schema, `docs/POSTGRES_SCHEMA_PHASE1_FIXED.sql`, previously executed successfully on the local `atack_plus_test` database. The local Supabase Auth shim is not real Supabase Auth/JWT validation, and local execution is not production acceptance.

## 2. Files potentially affected

Only files actually affected by an approved stage should be changed. Before editing, inspect current contents and record hashes.

- `POSTGRES_SCHEMA_PHASE1_FIXED.sql`
- `ATACK_PLUS_PHASE2_BUSINESS_RPCS.sql`
- `ATACK_PLUS_PHASE3_RETURNS_INVENTORY_ACCOUNTING.sql`
- `SECURITY_RLS_PHASE2_UPDATED.md`
- `SECURITY_RLS_PHASE3_UPDATE.md`
- `SYNC_DESIGN_PHASE2_UPDATED.md`
- `SYNC_DESIGN_PHASE3_UPDATE.md`
- `CONFLICT_RESOLUTION_PHASE2_UPDATED.md`
- `CONFLICT_RESOLUTION_PHASE3_UPDATE.md`
- `SQLITE_SCHEMA_PHASE1_FIXED.md`
- `SQLITE_MIGRATION_PHASE3.sql`
- `TEST_PLAN_PHASE2_UPDATED.md`
- `TEST_PLAN_PHASE3_UPDATED.md`
- `PHASE2_RPC_INTEGRATION_GUIDE.md`
- `PHASE3_RPC_INTEGRATION_GUIDE.md`

## 3. Implementation principles

1. Preserve the existing Phase 1 baseline; do not rebuild from scratch.
2. Work in bounded stages, each with backup, migration, tests and acceptance gate.
3. No Last Write Wins for money or inventory (D-009).
4. Financial and inventory conflicts must be resolved through domain operations, not generic JSON overwrite.
5. Enforce store ownership and permissions server-side.
6. Make offline retries idempotent; never silently duplicate stock, debt, payments or ledger entries.
7. Use exact numeric arithmetic for money and sensitive quantities.
8. Do not silently correct or discard conflicts.
9. Local tests do not replace real Supabase staging tests.
10. Do not execute non-idempotent migrations twice without checking their state.

## 4. Stage 0 — Freeze and capture baseline

**Priority:** Mandatory; no schema changes. **Files changed:** None.

Tasks:
- Confirm project root and `docs` directory.
- Record SHA-256, size and timestamp for all files in Section 2.
- Capture tables, columns, constraints, indexes, triggers, functions, RLS policies and grants from the local database.
- Create a full PostgreSQL backup of `atack_plus_test`.
- Verify backup existence, non-zero size, readability/listing and hash.
- Preserve the original SQL files unchanged.
- Create a dedicated repair branch or dated working copy.

**Gate G0:** Do not proceed unless backup and baseline hashes are verified and original files remain unchanged.

## 5. Stage 1 — Same-store referential integrity

**Findings:** F-08 and relevant parts of F-02.  
**Likely files:** Schema SQL, security notes, test plan; RPCs only if write paths are affected.

Tasks:
- Build a full relationship matrix: referencing table/column, referenced key, store ownership source, current FK/trigger/policy, required protection and NULL behavior.
- Include products, categories, brands, units, invoice/purchase headers and items, customers, suppliers, payments, allocations, ledgers, stock, locations, movements, returns, users, roles, devices, cursors, conflicts and tombstones.
- Prefer composite `(referenced_id, store_id)` foreign keys where feasible.
- For other references, design validation triggers that cover INSERT and relevant UPDATE, handle NULLs, and use appropriate locking to avoid race conditions.
- Review existing `validate_same_store_references()` coverage; avoid duplicate/conflicting triggers.
- Add supporting indexes where required.
- Avoid introducing destructive cascades.

Tests:
- Cross-store INSERT and UPDATE attempts must fail.
- Valid same-store and optional NULL references must work.
- Test concurrent parent/child changes where ownership updates are permitted.
- Existing valid data must pass before constraints are validated.

**Gate G1:** Complete relationship matrix, passing negative/positive tests, no silent data changes or loss.

### Implementation update — 2026-11-27 (Stage 1 implementation)

**Status:** Stage 1 same-store integrity implementation is complete on `repair/verified-fixes`; code and CI acceptance checks pass. Applying the migrations to a real staging dataset and reviewing any legacy-data preflight failures remain deployment acceptance tasks.

Implemented across three ordered migrations:
- `PHASE1_REPAIR_001_SAME_STORE_INTEGRITY.sql`: hardened stock-movement references, parent-row locking, and parent ownership guards.
- `PHASE1_REPAIR_002_EXTENSION_SAME_STORE.sql`: composite same-store constraints and reference validation for purchase receiving, closures, amendments, purchase/sales returns, inventory batches, stock alerts, customer/supplier ledgers, chart of accounts and journals.
- `PHASE1_REPAIR_003_SYNC_AUDIT_SAME_STORE.sql`: device/store validation, sync cursor/outbox/log checks, conflict target identity, tombstone target validation and audit-device checks.

Regression coverage includes cross-store rejection, valid same-store operations, legacy-data preflight, return and ledger source matching, journal/general-ledger source matching, outbox/conflict identity, and two-session parent-first/child-first concurrency.

**CI evidence on commit `837f81ead33df7b936e86d011b749d4f9b78fc6d`:**
- [SQL migration and full regression workflow — run 45995177555](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/45995177555) — PASS.
- [Supabase Auth integration workflow — run 45995177653](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/45995177653) — PASS.

The purchase-amendment RPC was adjusted to persist its amendment source before writing a supplier-ledger row that references it; the transaction still rolls back both together on failure.

**Deployment boundary:** CI used an isolated PostgreSQL/Auth compatibility environment. The migrations include preflight checks that validate existing rows when applied, but those checks have not been run against the user's staging or production data. No production database was changed, no merge to `main` was performed, and frontend/UI behavior was not part of this database-only stage.

## 6. Stage 2 — Soft deletion, tombstones and product retention

**Findings:** F-03, F-04, F-09, F-10.  
**Likely files:** Schema SQL, sync/conflict design, security notes, test plan; possibly SQLite schema/migration.

Tasks:
- Define deletion semantics per entity: deactivate, soft-delete, tombstone, prohibit deletion, or exceptional hard-delete.
- Replace incomplete `soft_delete_record` behavior with a table-allowlisted or table-specific operation.
- Derive actor/store from trusted authenticated context where possible; validate record ownership and eligibility.
- Atomically update deletion state and insert tombstone; ensure idempotency and audit.
- Decide whether tombstone identity is globally unique or store-scoped; document and test the invariant.
- Review `ON DELETE CASCADE` on historical business data.
- Prevent normal application roles from physically deleting history-bearing records.
- Define whether child tables sync independently and whether parent tombstones imply local child cleanup.

**Current lifecycle safety rule (2026-11-27; Stage 2 remains open):**
- A record with a tombstone is considered soft-deleted and remains inactive.
- Generic Outbox updates and generic conflict resolution must not reactivate a tombstoned record.
- There is no Restore RPC in the current contract. Restoration is not supported until a separate, explicitly approved workflow defines its permissions, audit event, tombstone/change-log semantics, and client synchronization behavior.
- This is a safety restriction, not a claim that all entity-specific deletion/retention and cascade requirements in Stage 2 are complete.
- Test parent/nested cascades and actual `trg_log_change` behavior.

**Stage 2 retention matrix (business policy):**
- Categories, brands, products, customers and suppliers: deactivate/soft-delete through the approved RPC; no normal physical deletion and no restore until a separate approved workflow.
- Invoices, purchases, payments, sales/purchase returns, customer/supplier ledgers, stock movements, journal entries and general-ledger rows: preserve as business history; use cancel/void/reversal or correcting business operations, never physical deletion through normal application roles.
- Detail/association rows (invoice items, purchase items, payment allocations, return items, receipt/closure items): retain with their business parent. Draft-only cleanup is permitted only through a separately authorized transactional workflow that proves no financial, stock, audit or sync side effects; FK RESTRICT is the database backstop.
- Audit, Change Log, Outbox, Tombstone, delivery and cursor records: operational evidence; no application hard-delete path. Any exceptional purge is a separate maintenance process with retention basis, dependency checks, backup/restore proof and audit.
- Store/user/device lifecycle records are a separate administrative lifecycle; their remaining CASCADE constraints are not authorization for routine deletion of business history.

Tests:
- Soft-delete products with no history and with stock/purchase/invoice/return/movement history.
- Physical delete attempts through app roles must fail.
- Repeated delete is idempotent.
- Tombstone and record state commit/rollback together.
- Parent/child deletion replays deterministically on a client.

**Gate G2:** No business history is erased; record state and tombstones remain consistent; cascade sync behavior is proven.

## 7. Stage 3 — Warehouses, stock and negative inventory

**Findings:** F-01, F-02, F-08. **Decisions:** D-016, D-020, D-021.  
**Likely files:** Schema, Phase 2/3 RPCs, SQLite schema/migration, security, sync design and tests.

Tasks:
- Approve a store-owned warehouse/location model with UUID, `store_id`, lifecycle and same-store references.
- Define migration mapping from current fixed IDs (`main`, `warehouse`, `storage`).
- Define stock identity per product/warehouse and interaction of on-hand, reserved and available quantities.
- Reconcile the current non-negative `stock.quantity` CHECK with D-016.
- Define the exact negative-stock invariant and reserved-quantity behavior.
- Allow negative stock only through trusted RPC checks for `inventory.allow_negative`, requiring reason and recording user/device/time/shortage/operation ID.
- Align sale RPCs and every inventory write path with that policy.
- Preserve stock movements as inventory history.
- Align transfers with D-020: sent/in transit/received; destination stock is unavailable until receipt.
- Align inventory counts and adjustments with D-021.
- Never resolve stock conflicts through generic row overwrite.

Tests:
- Sale with sufficient stock.
- Shortage without permission rejected.
- Shortage with permission accepted only with reason and audit.
- Concurrent sales against remaining stock.
- Two offline devices sell overlapping stock; conflict is visible after sync.
- Transfer sent but not received does not increase available destination stock.
- Receipt adds stock exactly once, including duplicate retry.
- Inventory count adjustment requires permission/reason.
- Cross-store stock/location references fail.

**Gate G3:** D-016 and D-020 are enforced in DB/RPC layers and stock movements reconcile to balances.

### 7.1 Part A — store-scoped warehouses (implemented; CI-verified)

- Added `docs/PHASE3_REPAIR_010_STORE_SCOPED_WAREHOUSES.sql`. Existing `main`, `warehouse`, and `storage` values are retained as per-store `code` values while each store receives independent UUID-backed location rows.
- Added `store_id` to PostgreSQL `stock` and `stock_movements`; added composite product/store and location/store constraints. `stock_adjustments` is likewise constrained to its product and warehouse within one store.
- Added a fail-closed inventory-row trigger that derives store ownership from the product and resolves either a legacy location code or an exact location UUID only inside that store.
- New stores receive three default warehouses. Owners can create and deactivate locations through SECURITY DEFINER RPCs; direct authenticated DML is revoked. A default warehouse cannot be deactivated, and a warehouse with non-zero or reserved stock cannot be deactivated.
- Added warehouse Change Log events and the `locations` Pull allowlist/permission mapping.
- Updated sale, purchase, receipt, return and adjustment RPCs to resolve locations within the caller's store.
- Added `docs/SQLITE_MIGRATION_PHASE3_WAREHOUSES.sql`, aligned the SQLite fresh schema, and added PostgreSQL/SQLite migration regression coverage. The SQLite test proves data remapping and store isolation, but app-level reconciliation of locally generated IDs with server-pulled IDs remains pending because Flutter source is not present.
- This introduces one additional store-lifecycle CASCADE FK, `locations.fk_locations_store`. Accordingly, Stage 2's migration now validates 26 initial CASCADE constraints and preserves 10 lifecycle exclusions (the previous nine plus this locations relationship); it still changes only the approved 16 business-history constraints.
- CI: SQL [46152160403](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46152160403) PASS; Supabase Auth [46152160425](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46152160425) PASS, both on `15a96ab5531a1fe56707b9233bf96e4683f7620c`.
- No persistent local/staging/production database was modified; no merge to `main`.

### 7.2 Part B — D-016 negative-stock authorization (implemented; CI-verified)

- PostgreSQL already permitted negative balances only when reserved quantity is zero; this part completes the business-operation authorization contract.
- `process_sale_invoice` now permits a shortage only when the caller has `inventory.allow_negative`, supplies a non-empty reason, and presents a valid device credential for a registered device assigned to the same authenticated user/store. Reserved inventory cannot be consumed.
- `process_stock_adjustment` applies the same permission, reason and credential checks when a decrease crosses zero.
- The credential token is excluded from the idempotency payload hash so token rotation does not change operation identity; store, operation and device identity remain bound. Replays do not create duplicate stock movements or audit events.
- `stock_movements` and `stock_adjustments` now record `operation_id`, `device_id`, `shortage_quantity` and `negative_stock_authorized`, with same-store device/operation FKs and evidence checks. Negative events also create audit-log evidence with reason and authorization context.
- Direct authenticated DML on `stock` and `stock_movements` is revoked; inventory balance changes must pass through trusted business RPCs.
- SQLite fresh schema and `docs/SQLITE_MIGRATION_PHASE3_NEGATIVE_STOCK.sql` remove the non-negative balance restriction while requiring a matching authorized movement (operation, device, reason and shortage) in the same local transaction before a negative balance can be written. The server still revalidates permission and device credentials during synchronization.
- Regression `tests/phase3-negative-stock-policy-regression.sql` covers owner authorization, seller denial, missing reason/device, revoked credentials, idempotent replay, and adjustment evidence. The SQLite regression covers the local transaction guard and Change Log evidence.
- CI: SQL [46154120813](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46154120813) PASS; Supabase Auth [46154120793](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46154120793) PASS on `42c037a3e014008bd1a388d4c4ffbab71bad486c`.
- Offline Flutter transaction ordering (movement first, then balance update), restart recovery, and UI permission handling remain unverified because no Flutter source is present. No persistent database was modified; no merge to `main`.

### 7.3 Part C0 — business-return source and aggregate guard (implemented; CI-verified)

- Re-audited the effective migration order, including `ATACK_PLUS_BUSINESS_RETURNS_REPAIR.sql`, `ATACK_PLUS_PURCHASE_RETURN_RECEIPT_LINK.sql`, and the accounting wrapper. The original Phase 3 return functions are superseded by these later repairs; the audit did not treat the older function bodies as the effective runtime contract.
- Confirmed sales returns are bound to an original invoice item, capped against the sold quantity, valued from the original invoice line, and settled as customer debt reduction/customer credit rather than an automatic cash payout.
- Found a purchase-return overrun path: a return made through the `purchase_item_id` compatibility path was counted against the purchase line, while a later receipt-specific return was counted only against its own receipt line. The combined returns could exceed the total accepted quantity on the original purchase line.
- Updated `ATACK_PLUS_PURCHASE_RETURN_RECEIPT_LINK.sql` to count all return quantities by the original purchase item across both receipt-specific and compatibility paths, while also enforcing the per-receipt-line accepted quantity. The RPC now also rejects mismatched supplied purchase-item and unit identities.
- Added `tests/phase3-purchase-return-source-regression.sql` and included it in SQL CI. It creates a purchase line split across two receipt rows, performs a compatibility-path return, proves a later receipt-specific over-return is rejected atomically, verifies no residual return or stock movement, and confirms automatic cash refunds remain disabled.
- **CI on commit `a7892b32447c3f36950b09359909b1ad4cb98d8a`:** SQL Migration Smoke Test [run 46157779408](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46157779408) PASS; Supabase Auth Integration [run 46157779426](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46157779426) PASS.
- No persistent database was modified and no merge to `main` was performed. SQLite return-line parity and Flutter client replay/restart acceptance remain open; this subsection closes only the server-side PostgreSQL return-source aggregate defect.

### 7.4 Part C1 — explicit audit events for business returns (implemented; CI-verified)

- The effective sales-return and purchase-return RPC wrappers now append a dedicated `audit_logs` CREATE event after the source-linked return and its debt/credit allocation are persisted.
- Sales-return snapshots include the original invoice ID, invoice-item IDs, quantities, original line values, return conditions, cost snapshots, customer-debt reduction and customer credit created.
- Purchase-return snapshots include the original purchase ID, purchase-item and receipt-item IDs, quantities, source-line values, supplier-debt reduction and supplier credit created.
- The audit insert is in the same transaction as the return and accounting journal. A transaction-local RPC flag suppresses only the generic trigger's intermediate return-header writes while the RPC is constructing the return; the wrapper then emits one complete CREATE snapshot. Ordinary later mutations remain covered by the generic audit trigger. Failed operations roll back the snapshot; an idempotent replay returns before the audit insert and cannot duplicate the event.
- Updated `tests/phase3-accounting-regression.sql` and `tests/phase3-purchase-return-source-regression.sql` to assert source-linked audit snapshots and purchase-return replay idempotency.
- **Final CI on commit `4ac674b0080eb90c74189f3ab530290375063ee0`:** SQL Migration Smoke Test [run 46158704522](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46158704522) PASS; Supabase Auth Integration [run 46158704526](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46158704526) PASS. The return regressions run after audit-event triggers are installed, proving the detailed CREATE snapshot is not duplicated.

### 7.5 Part A/B — SQLite migration regression root cause and verification

- The earlier `no such table: stage3_location_map` failure was caused by `SQLITE_MIGRATION_PHASE3_NEGATIVE_STOCK.sql` attempting to drop the temporary warehouse-mapping tables a second time. `SQLITE_MIGRATION_PHASE3_WAREHOUSES.sql` already owns and drops those temporary tables.
- Removed the duplicate `DROP TABLE stage3_location_map` / `DROP TABLE stage3_old_locations` statements from the negative-stock migration in commit `dc60babbb70b43190858afc89bc584fc962237c8`.
- Re-running the old pre-fix commit reproduced the failure; the current branch run then passed the SQLite warehouse/negative-stock migration regression.
- **CI on commit `0f92a0ea863e8da31743ecbed0f918a1d2d959b2`:** SQL Migration Smoke Test [run 46156354939](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46156354939) PASS; Supabase Auth Integration [run 46156354908](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46156354908) PASS.
- The later diagnostic-only trace in the SQLite regression test remains as failure context; it does not alter migration behavior.

### 7.5 Part C2 — inter-warehouse transfer lifecycle (implementation added; CI pending)

- Added `docs/PHASE3_REPAIR_012_STOCK_TRANSFER_LIFECYCLE.sql` with store-scoped transfer headers, item lines and immutable event records. Composite foreign keys bind source/destination warehouses, products, devices and operation records to the same store; business-history rows use RESTRICT rather than destructive cascades.
- Added owner-only `inventory.transfer` permission and SECURITY DEFINER RPCs: `create_stock_transfer`, `send_stock_transfer`, `receive_stock_transfer`, and `cancel_stock_transfer`. Every operation claims a store-scoped idempotency key and validates the registered device credential.
- Sending checks unreserved source availability under row locks, records `TRANSFER_OUT`, decreases source balance and moves value from Inventory (1200) to Goods in Transit (1210). Destination balance remains unchanged.
- Partial/full receipt is explicit, capped by the outstanding sent quantity, adds destination stock only on receipt, records `TRANSFER_IN`, and clears the corresponding in-transit value.
- Cancellation is allowed only for DRAFT or unresolved in-transit transfers. A post-send cancellation returns only the unreceived balance to the source with `TRANSFER_RETURN`; already received stock remains at destination.
- Transfer events and each aggregate/line mutation enter Change Log and audit. Owner-only Pull allowlists the transfer entities under `inventory.transfer`; sellers cannot read them. A warehouse with an unresolved transfer cannot be deactivated.
- Added `docs/SQLITE_MIGRATION_PHASE3_STOCK_TRANSFERS.sql`, expanding movement types while preserving existing D-016 evidence and adding transfer tables, monotonic quantity constraints, immutable events and Change Log triggers.
- Added PostgreSQL lifecycle regression `tests/phase3-stock-transfer-lifecycle-regression.sql` and extended `tests/sqlite-stage3-warehouse-migration-regression.py` for migration preservation, send/partial receive/cancel balance reconciliation, cross-store rejection, over-receipt rejection and event retention.
- CI workflow applies the transfer migration after audit-event coverage and runs the authenticated PostgreSQL lifecycle regression. SQLite migration coverage runs in the existing Stage 3 migration regression step.
- **CI evidence on commit `7cbe59596c1a6d7da54857eae8ae9bfe7af4a4ac`:** SQL Migration Smoke Test [run 46163835087](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46163835087) PASS; Supabase Auth Integration [run 46163835092](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46163835092) PASS. SQL CI passed the SQLite warehouse/negative-stock/transfer upgrade regression, PostgreSQL transfer lifecycle, owner-only Pull visibility, and concurrent send serialization; all later D3.2 and Stage 2 FK regression steps also passed.
- **Status:** Part C2 server/schema/migration and CI regression are verified. No persistent database was migrated and no merge to `main` was performed.
- **Known client boundary:** Flutter source is absent. SQLite tests validate schema and transaction invariants, not Flutter UI, restart recovery or server/client replay acceptance.

### 7.6 Part D — D-021 inventory count sessions and approval (implementation and CI verified)

- Preserved the approved D-021 rules: full or partial warehouse count; selected products for partial count; snapshot system quantity; record physical quantity; calculate shortage/surplus/match; require a reason for discrepancies; require `inventory.adjust` for approval; create an independent stock adjustment/movement for every discrepancy; retain before/after evidence, user, date and reason; approved/cancelled sessions are immutable and corrections require a new adjustment.
- Added `docs/PHASE3_REPAIR_013_INVENTORY_COUNT_AND_LEDGER.sql` with store-scoped `stock_count_sessions`, `stock_count_items` and append-only `stock_count_events`; owner-only RLS reads; trusted SECURITY DEFINER create/record/submit/approve/cancel RPCs; device credential binding; idempotency; Change Log and audit coverage.
- Count creation materializes zero-balance rows for the selected product scope and locks them before taking a monotonic stock-movement sequence snapshot. Approval locks the same stock rows, rejects any unrelated post-snapshot movement or changed balance/reservation, then posts each variance through the existing `process_stock_adjustment` RPC. It does not overwrite stock rows.
- Added `docs/SQLITE_MIGRATION_PHASE3_INVENTORY_COUNT_AND_LEDGER.sql` for existing local databases. It adds the same full/partial count states, reason enforcement, approved-session immutability, adjustment/movement linkage, local Change Log records and stale-snapshot rejection. Offline application writes must remain in one `BEGIN IMMEDIATE` transaction.
- Added owner-only Pull visibility for `stock_count_sessions`, `stock_count_items` and `stock_count_events` under `inventory.adjust` in `docs/PHASE3_REPAIR_005_SYNC_PULL_RBAC.sql`. These tables are not added to generic client Push; count writes use trusted RPC operations.
- Added `tests/phase3-inventory-count-and-ledger-regression.sql` for full/partial snapshots, discrepancy reason, approval, per-difference adjustment/movement/journal, immutability, stale snapshot rejection, owner Pull and seller denial.

### 7.7 Part E — stock ledger, cost and accounting reconciliation (implementation and CI verified)

- Added a monotonic `stock_movements.ledger_sequence` and per-product/per-warehouse opening baselines under write locks, avoiding timestamp ambiguity at the baseline boundary.
- Added store-level opening baselines for inventory GL (1200/1210), purchase goods-in-transit and stock-transfer goods-in-transit. This allows reconciliation to include inventory, unreceived purchases and partially received transfers rather than comparing only on-hand stock.
- Added owner-only read RPC `reconcile_stock_ledger(store_id)`. It compares current warehouse quantity with opening quantity plus signed movements, classifies adjustment direction through its same-store adjustment record, reports unclassified adjustments, and compares inventory/transit value deltas with the combined 1200/1210 General Ledger movement.
- Extended the existing SQLite Stage 3 migration regression to validate the offline count lifecycle, immutable approval, reason enforcement, stale snapshot rejection and the post-baseline quantity/value ledger view.
- **CI evidence (2026-11-28):** SQL Migration Smoke Test [run 46180149491](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46180149491) and Supabase Auth Integration [run 46180149641](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46180149641) both completed / success on commit `0ff29037080e4fa52c256f22c9a28545e982f43a`. The Auth workflow exercised create/record/submit/approve through real owner JWTs and registered device credentials, verified owner Pull visibility, seller Pull isolation and seller write denial. The SQL workflow passed migration, PostgreSQL regression and SQLite migration regression coverage.

- **Pull allowlist correction:** the first Auth run exposed that Migration 008 replaced the function created by Migration 007 with an older `v_allowed_tables` list. Migration 008 was updated to retain `stock_transfers`, `stock_transfer_items`, `stock_transfer_events`, `stock_count_sessions`, `stock_count_items`, `stock_count_events` and `locations`. The subsequent Auth and SQL runs above passed.
- **Client/staging boundary:** no Flutter source is present. Flutter count UI, secure device token storage, restart recovery, actual offline/online replay and staging/production acceptance remain open. No persistent database was migrated and no merge to `main` was performed.

## 8. Stage 4 — Device lifecycle and cursor integrity

**Findings:** F-06, F-07.  
**Likely files:** Schema, sync RPCs, sync design, security, SQLite sync documentation and tests.

Tasks:
- Define device states: registered, approved, active, revoked, and optional retired/replaced.
- Add explicit revocation/active state; `is_online` is not authorization.
- Define who can register, approve, revoke and reactivate devices.
- Check user/store membership, same-store device ownership, approval/revocation and required permissions in every sync entry point.
- Normalize `sync_cursors`: one canonical numeric cursor, non-negative CHECK, and a real same-store device reference.
- Define cursor behavior on revocation, replacement and reactivation.
- Prevent device removal from silently orphaning cursor rows.

Tests:
- Approved active device can sync.
- Unknown, other-store and revoked devices are rejected by pull/push/ack.
- Revocation is audited.
- Negative cursor and invalid device references fail.
- Replacement/reactivation follows documented policy.

**Gate G4:** All sync entry points enforce device lifecycle and cursor references are valid.

### Stage 4 implementation update — 2026-11-29 (CI pending)

- Device lifecycle is made explicit without adding a second mutable status source: owner-authorized `register_sync_device` under `sync.manage` is the registration/approval action; a non-null token hash with `revoked_at IS NULL` is ACTIVE; a null token hash with `revoked_at` set is REVOKED. Rotation is permitted only while active. Revocation is irreversible; replacement creates a new device ID and independent cursor stream. `devices.is_online` remains telemetry only.
- Added `docs/PHASE4_REPAIR_001_DEVICE_LIFECYCLE_CURSOR_INTEGRITY.sql`. It validates existing rows before changing constraints; adds composite same-store FKs for device credentials (device, assigned user and registrar), per-device cursor identity and delivery pages; and prevents device deletion from silently orphaning cursor/delivery evidence.
- `sync_cursors.last_pull_seq` is the sole authoritative non-negative BIGINT checkpoint. The existing `cursor_value` TEXT field is retained only as a compatibility mirror, automatically normalized on every insert/update and constrained to equal `last_pull_seq::TEXT`. Existing non-numeric or disagreeing cursor values fail preflight rather than being guessed or silently advanced.
- The existing TEXT `device_id` API is preserved for compatibility. A typed `device_uuid` column is derived by a trigger and participates in the composite `(device_uuid, store_id)` FK to `devices(id, store_id)`.
- Added `tests/phase4-device-lifecycle-cursor-regression.sql`: checks typed/same-store references, negative and malformed cursors, cross-store device assignment, device deletion restriction, audit evidence, offline-device Pull, revoked Pull/Push/ACK denial, no reactivation by rotation, and replacement-device independent progress.
- Updated the real Supabase Auth smoke test to verify revoked-device Pull, Push creation, pending Outbox application and ACK denial using real JWTs.
- SQL Migration Smoke Test and Supabase Auth workflows now apply the Stage 4 migration; the SQL workflow also runs the new regression. Their results have not yet been observed, so Stage 4 remains open.
- No staging/production database was modified and no merge to `main` was performed. No Flutter source is present, so client secure-storage, restart and offline replay acceptance remain open.

## 9. Stage 5 — Pull, acknowledgement and change-log contract

**Findings:** Synchronization risks in audit Sections 5.1–5.4 and F-10.  
**Likely files:** Schema, sync design, conflict design, integration guides, test plans and SQLite sync documentation.

Tasks:
- Document global per-store cursor allocation, per-table pull streams and per-device/per-table checkpoints.
- Define acknowledgement precisely. Recommended meaning: all events for the table up to that cursor have been durably applied locally.
- Specify page size, ordering, continuation, empty pages, retries and failed apply behavior.
- Client must not advance durable cursor past an unapplied event.
- Review `get_unsynced_records`: device state, membership, table allowlist, cursor bounds, ordering and paging.
- Review `acknowledge_sync_cursor`: device state, per-table semantics, monotonic advancement and validation against delivered/applied range.
- Decide whether a server-issued page token/delivery receipt is needed.
- Test atomic cursor allocation, rollback semantics, trigger coverage and tables without direct `store_id`.
- Ensure change-log entries commit atomically with business operations.

Tests:
- Concurrent cursor allocation across sessions.
- Rollback leaves no committed phantom event.
- More than 500 events page without loss/duplication.
- Failed local apply does not advance checkpoint.
- Duplicate delivery is harmless.
- Acknowledgement cannot move backward or jump beyond the documented boundary.
- Per-table cursor gaps are handled correctly.
- Every synchronized table has tested INSERT/UPDATE/DELETE behavior.

**Gate G5:** Server/client checkpoint contract is explicit and tested end-to-end.

### Stage 5 — server-side execution evidence (2026-11-29)

- The final server Pull function now stores each issued page payload in `sync_delivery_pages.events_json`. A pending retry returns the same delivery ID, hash, event count, continuation flag and event array; newly committed Change Log events are deferred until the current page is ACKed.
- Migration `docs/PHASE5_REPAIR_001_STABLE_DELIVERY_REPLAY.sql` includes a fail-closed preflight for legacy pending pages and a partial unique index preventing multiple pending deliveries for the same device/table/checkpoint/credential version.
- Regression `tests/phase3-sync-delivery-ack-regression.sql` exercises a new event arriving between Pull and retry, confirms exact replay stability, ACKs the original page, then confirms the later event is delivered on the next page.
- Regression `tests/phase5-change-log-atomicity-regression.sql` verifies transactional rollback and checks that all 42 entities in the final Pull allowlist have an enabled AFTER ROW Change Log trigger.
- SQL Migration Smoke Test [46250616852](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46250616852) and Supabase Auth Integration [46250616874](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46250616874) both passed on commit `fdc929a79206ee50c446afcbcc5e7f4f34c2a1a8`.
- **Boundary:** this closes the server-side implementation and automated CI portion of Stage 5, not full G5. Client local atomic apply/Delivery ID persistence, no-ACK-on-failure, secure token storage, restart/offline replay and staging acceptance remain deferred until Flutter/client source and staging are available. CI used disposable databases only; no persistent DB migration or merge to `main` occurred.

## 10. Stage 6 — Safe conflict resolution

**Finding:** F-05. **Priority:** Critical before enabling general conflict resolution.

### Verified server-side contract (2026-11-29)

Implemented in `docs/PHASE6_REPAIR_001_SAFE_CONFLICT_RESOLUTION.sql`:

- Generic resolution is restricted to `DUPLICATE` conflicts on metadata tables only: `categories`, `brands`, `products`, `customers`, and `suppliers`.
- Per-table field allowlists exclude price/cost/tax, financial balances, audit/creator fields, deletion state, derived values and other protected data. Protected fields included unchanged in a complete snapshot are ignored; attempts to mutate them are rejected.
- `id` and `store_id` must be present and exactly match the conflict identity.
- UPDATE locks the conflict row first and the target row second, verifies same-store ownership and updates only allowlisted fields. Category parent changes are checked for hierarchy cycles; product `primary_unit_id` is immutable after creation.
- INSERT is permitted only for an absent metadata identity with exact ID/store identity in both snapshots, `DUPLICATE` classification, a non-tombstoned identity and database constraints satisfied. The same-store trigger now permits only this narrowly defined missing-target candidate; existing targets in another store remain rejected.
- DELETE is logical only: `ACCEPT_DELETE` calls `soft_delete_record`, creates/retains a Tombstone and never issues physical DELETE.
- MERGE requires a non-null JSON object. ACCEPT_LOCAL and ACCEPT_REMOTE use the corresponding recorded snapshot. Unsupported tables and all non-DUPLICATE conflict types (including inventory, invoice, price and debt) are rejected by the generic resolver.
- A reason of 5–500 characters is mandatory. The authenticated user must match `resolved_by` and hold `sync.manage` plus the table write permission.
- A SHA-256 request fingerprint makes an exact retry return successful `duplicate=true`; a changed retry is rejected. A partial unique index allows only one pending conflict per store/table/record.
- The audit event records actor, reason, before/after snapshots, selected resolution and outcome in the same transaction.

### SQLite compatibility

`docs/SQLITE_MIGRATION_PHASE6_CONFLICT_RESOLUTION.sql` rebuilds the local `sync_conflicts` table to add `ACCEPT_DELETE`, `resolution_request_hash`, NOT NULL status and one-pending-target uniqueness. It preserves existing rows, indexes, foreign keys and the resolved-at trigger, and fails closed if legacy duplicate pending targets exist. The migration is regression-tested against disposable SQLite databases; it has not been applied to a user database.

### CI evidence

- SQL Migration Smoke Test [run 46253490997](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46253490997) — PASS.
- Supabase Auth Integration [run 46253490993](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46253490993) — PASS.
- Both runs passed on implementation commit `ec0c73908dffc72eda01f36784f8a357a8a49243`.
- SQL CI ran the adversarial resolution suite, concurrent same-request retry (one effective decision and one audit event), and SQLite migration regression. Auth CI used real owner/seller JWTs: owner resolution and exact replay succeeded; seller resolution without `sync.manage` was denied.

### Remaining G6 boundary — not closed

- No production conflict producer/ingestion path was found in the reviewed SQL/RPC code. Existing Outbox failures remain `FAILED`; they are not automatically classified and inserted into `sync_conflicts`. Direct client DML on `sync_conflicts` remains denied.
- Dedicated manual resolution workflows for inventory, invoices, returns, prices, debts and ledger conflicts are not implemented. They are intentionally blocked from the generic resolver, not silently overwritten.
- Flutter conflict review UI, local conflict-state integration and staging acceptance remain deferred.

**Gate G6:** The limited metadata resolver's server-side mutation boundaries and automated adversarial tests are verified. G6 remains **partial**; do not enable or describe general end-to-end conflict resolution as complete until conflict ingestion, domain-specific workflows and client/staging acceptance are implemented and verified.

## 11. Stage 7 — RLS, grants, function hardening and audit

**Likely files:** Schema, security documents, tests and integration guides.

Tasks:
- Create role-by-role table permission matrix.
- Review permissive/restrictive RLS policy composition.
- Review table, sequence, schema and function grants.
- Remove broad test-only grants from deployment scripts.
- Review every SECURITY DEFINER function: owner, fixed search_path, qualified names, safe dynamic SQL, minimal EXECUTE grants and auth/permission checks.
- Do not trust caller-supplied actor/store IDs where authenticated context can establish them.
- Complete audit coverage for users/devices, roles, products/prices, sales/purchases, returns, payments, ledgers, stock/transfers/counts, expenses/revenues, sync/conflicts and backup/restore.
- Never log passwords, tokens, secrets or credentials.
- Prevent ordinary application roles from modifying/deleting audit records.

Tests:
- Role matrix allow/deny tests.
- Cross-store read/write tests.
- Direct table write denial where RPC-only access is intended.
- Function EXECUTE grant review.
- SECURITY DEFINER search_path review.
- Audit completeness and tamper attempts.

**Gate G7:** Least-privilege model is documented and automated security tests pass.

## 12. Stage 8 — Regression and staging acceptance

Tasks:
- Build a fresh disposable local database.
- Apply approved schema and repair migrations in documented order.
- Run schema, integrity, RLS, grants and RPC tests.
- Regression-test purchases/partial receiving, sales, returns, payments/allocations, customer/supplier ledgers, stock/transfers, and expenses/cash boxes where in scope.
- Run at least two simulated devices, offline retries, duplicate delivery and concurrency tests.
- Validate backup and restore.
- Only after local acceptance, test against real Supabase staging with real Auth/JWT behavior.
- Record logs, results, migration hashes and unresolved limitations.

**Gate G8:** Phase 1 repair is accepted only when all Critical/High findings in scope are fixed or explicitly deferred with an approved limitation, tests pass, no unexplained data loss/cross-store access occurs, backup/rollback is proven, and staging tests pass for intended release capabilities.

## 13. Migration and rollback policy

Each stage must have:
1. A uniquely named, ordered migration.
2. Pre-migration backup.
3. Preconditions that fail safely on an unexpected schema version.
4. A transaction where supported.
5. Post-migration verification.
6. A rollback plan.

Prefer additive changes, validated backfills and delayed removal of obsolete structures. If rollback after data writes is unsafe, state that explicitly and require a forward-fix plan plus verified backup. Never use `DROP ... CASCADE` as a shortcut. Do not blindly rerun non-idempotent migrations.

## 14. Proposed migration names

Names are provisional and must be reconciled with the project's existing migration convention:

- `PHASE1_REPAIR_001_SAME_STORE_INTEGRITY.sql`
- `PHASE1_REPAIR_002_SOFT_DELETE_TOMBSTONES.sql`
- `PHASE1_REPAIR_003_WAREHOUSES_STOCK_POLICY.sql`
- `PHASE1_REPAIR_004_DEVICE_LIFECYCLE_CURSORS.sql`
- `PHASE1_REPAIR_005_SYNC_CHECKPOINT_CONTRACT.sql`
- `PHASE1_REPAIR_006_SAFE_CONFLICT_RESOLUTION.sql`
- `PHASE1_REPAIR_007_SECURITY_GRANTS_AUDIT.sql`
Do not create or execute these migrations until their stage is approved.

## 15. Decisions that must remain intact

The implementation must preserve approved decisions, especially:
- D-009: no Last Write Wins for money/inventory.
- D-012/D-013: controlled sale-price override and weighted-average cost.
- D-014/D-015: independent returns with correct stock and ledger effects.
- D-016: negative stock only with dedicated permission, warning and audit.
- D-017/D-018: controlled edits/cancellations of confirmed transactions.
- D-019: role permissions, individual exceptions and server-side checks.
- D-020/D-021: multiple warehouses, transfers and auditable counts.
- D-024/D-025: backup safeguards and user/device management.
- D-026: one store in UI with database store isolation.
- D-027: safe invoice numbering.
- D-030/D-031: multiple units and controlled decimal quantities.
- D-045: comprehensive audit log.
- D-052 to D-061: partial receiving, damaged/rejected/alternative goods, direct receiving and temporary supplier rules.

If a technical repair conflicts with a business decision, stop and document the conflict. Do not reinterpret it silently.

## 16. Immediate next action

The next action is **review, not SQL execution**. Review this plan against the current files. The recommended first implementation stage is **Stage 0 — Freeze and capture the baseline**: it makes no schema or business-data changes and establishes the recovery point for later work.


## 17. Verified implementation progress register — 2026-11-27

This register records the implementation and test evidence present on
`repair/verified-fixes` at branch head
`8da00f89269833213662f3bb10fcb115a7eaf494`. It does not authorize
deployment or change the acceptance gates above.

**Status meanings**
- **Implemented / CI verified:** the relevant code and named automated
  regression have been run successfully in the stated CI environment.
- **Partial:** some implementation or tests exist, but the stage gate is
  not fully demonstrated.
- **Open:** no sufficient evidence currently closes the stage.
- A successful workflow is evidence only for the steps it actually runs;
  it is not proof of staging, production, or client acceptance.

### 17.1 Stage-by-stage status

> Historical snapshot dated 2026-11-27. The current status is in §0.

| Stage | Current status | Verified work and evidence | Remaining acceptance work |
|---|---|---|---|
| Stage 0 — Freeze and capture baseline | **Open / not evidenced as complete** | A repair branch exists. | The plan's complete baseline hashes, database inventory, verified backup and restore/readability evidence are not recorded as a completed G0 package. |
| Stage 1 — Same-store referential integrity | **Implemented; automated SQL regression passed; G1 not fully closed** | Three migrations: `PHASE1_REPAIR_001_SAME_STORE_INTEGRITY.sql`, `PHASE1_REPAIR_002_EXTENSION_SAME_STORE.sql`, and `PHASE1_REPAIR_003_SYNC_AUDIT_SAME_STORE.sql`; regression scripts cover same-store references, extension references, sync/audit references and two-session parent/child concurrency. SQL migration workflow run `45995177555` completed successfully on commit `837f81e...`. | Complete relationship-matrix sign-off, review of legacy-data preflight against the intended staging dataset, and explicit staging acceptance remain open. The current Supabase Auth workflow does not apply these three repair migrations; therefore its successful run is not counted as Supabase Auth coverage for the Stage 1 repair migrations. |
| Stage 2 — Soft deletion, tombstones and product retention | **Server-side retention hardening CI-verified; G2 open for full client/staging acceptance** | Authenticated/store-scoped soft delete and tombstones; 16 PostgreSQL history FKs converted to RESTRICT; fail-closed child Change Log; 52-table security catalog scan; SQLite history retention and purchase-return Change Log coverage. Stage 3 adds store-owned `locations`, so Stage 2 validates 26 initial CASCADE FKs and preserves 10 lifecycle exclusions. Latest SQL run [46154120813](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46154120813) and Auth run [46154120793](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46154120793) passed on commit `42c037a3e014008bd1a388d4c4ffbab71bad486c`. | Complete SQLite soft-delete/tombstone upgrade and Flutter local-transaction/restart/stale-UPDATE reconciliation; perform staging acceptance and restore proof. No persistent database was modified. |
| Stage 3 — Warehouses, stock and negative inventory | **Server-side Parts A–E implementation and SQL/Auth/SQLite CI verified; G3 open for client/staging acceptance** | Parts A/B/C2 plus D-021 inventory counts and Part E stock-ledger/GL reconciliation are implemented. SQL Migration Smoke Test [46180611904](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46180611904) and Supabase Auth [46180611924](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46180611924) passed on commit `478c0b60d1e63a9f6a18f73f2a1e02abffed69a1`; SQL workflow includes SQLite existing-database migration regression. | Flutter count UI, local atomicity/restart, secure token handling and online/offline replay; staging acceptance and restore proof. No persistent database has been migrated. |
| Stage 4 — Device lifecycle and cursor integrity | **Server-side implementation and SQL/Auth CI verified; client/staging acceptance open** | Typed same-store device/cursor references, canonical non-negative BIGINT progress, credential revocation/rotation and delivery ownership are implemented. SQL run [46247420521](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46247420521) and Auth run [46247420534](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46247420534) passed on implementation commit `1aa2edb70fa647d25e21bb7ea2a339aeebaaed1c`; follow-up documentation workflows [46247653373](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46247653373) and [46247653374](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46247653374) also passed. | Flutter secure-device token storage, restart recovery and actual online/offline replay; staging preflight/acceptance. No persistent DB has been migrated. |
| Stage 5 — Pull, acknowledgement and change-log contract | **Server-side implementation and SQL/Auth CI verified; overall G5 partial pending Flutter/staging acceptance** | Per-store cursor allocation/rollback, hidden-event filtering, 500-event pages, delivery-bound ACK, Tombstone contract, per-device progress, Change Log source coverage and immutable pending-page replay are verified. SQL run [46250616852](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46250616852) and Auth run [46250616874](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46250616874) passed on commit `fdc929a79206ee50c446afcbcc5e7f4f34c2a1a8`. | Flutter must atomically apply the full page and persist Delivery ID before ACK; failed local apply must not ACK; validate idempotent replay, restart/offline recovery and staging acceptance when client source is available. |
| Stage 6 — Safe conflict resolution | **Server-side metadata resolver and SQL/Auth/SQLite CI verified; G6 partial** | Strict metadata-only `DUPLICATE` allowlists; safe absent-target INSERT, same-store UPDATE, Tombstone-only ACCEPT_DELETE, required reason, before/after audit, request-hash idempotency and one pending conflict per target. SQL [46253490997](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46253490997) and Auth [46253490993](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46253490993) passed on `ec0c73908dffc72eda01f36784f8a357a8a49243`. | No production conflict producer/ingestion path found; Outbox failures remain FAILED. Dedicated inventory/financial resolution workflows, Flutter conflict UI and staging acceptance remain open. Generic resolver must remain limited to metadata duplicates. |
| Stage 7 — RLS, grants, function hardening and audit | **Partial; selected suites passed** | Security catalog, audit, RBAC read, user/device, user-account and owner/seller migrations and regressions are present. The approved business model is one `owner` Super Admin and individual sellers; `cashier` remains the technical seller key displayed as **بائع**; legacy `admin`, `accountant`, and `stock_keeper` keys are disabled, not deleted or silently reassigned. SQL run `45971206966` and Supabase Auth/PostgREST run `45971206869` completed successfully on commit `f8a93b0...`. | These are selected automated security/RBAC checks, not a complete least-privilege review or full Stage 7 acceptance. Verify every table/sequence/function grant, every SECURITY DEFINER boundary, all audit coverage and real staging behavior. |
| Stage 8 — Regression and staging acceptance | **Partial; CI regression evidence exists, staging gate open** | Phase 2 business workflow run `45582736861` passed its listed business cases; SQL concurrency run `45903805852` passed its listed concurrency cases; Stage 1 SQL run `45995177555` passed; owner/seller SQL and Auth runs `45971206966` and `45971206869` passed. Seller invoice expectation correction runs `45693753617` (SQL) and `45693753776` (Supabase Auth) both completed successfully on commit `91341c0...`. | The Phase 3 test-plan template still contains NOT RUN cases. Managed Supabase staging, actual Android/Windows/Flutter clients, full offline multi-device replay, backup/restore acceptance and production readiness are not demonstrated by these CI runs. |

### 17.2 Important interpretation of the evidence

1. Stage 1 is not being restarted. Its three repair migrations and SQL
   regression evidence remain recorded as completed implementation work.
   The remaining items are acceptance and deployment checks, not a reason
   to repeat the same code changes.
2. The seller invoice test correction at commit
   `91341c050e1bdf88b1534ef9beb845261e2c1761` corrected the assertion to
   expect both invoices created by the seller and to exclude the owner's
   invoice. The SQL and Supabase Auth workflow runs listed above passed.
   This is a test-expectation correction, not a new business-role change.
3. The owner/seller consolidation is the approved business model. The
   technical key `cashier` must not be interpreted as a separate cashier
   job, and the inactive legacy role keys must not be reintroduced as
   business roles.
4. A local Supabase stack with real Auth/PostgREST integration is stronger
   than a PostgreSQL-only shim, but it is still not the user's managed
   Supabase staging or production environment.
5. The Phase 2/3 business and concurrency test results are valuable
   regression evidence. They do not automatically close the similarly
   numbered Stage 2/3 gates in this Phase 1 repair plan.

### 17.3 Current next step

Stage 7 server-side R1–R7 security, pricing, RLS, function-grant and audit
hardening is implemented and CI-verified on commit
`90c530a007e33d0422e87d1df1e94f54daba995e`. The next formal phase is Stage 8
— full regression and staging acceptance — subject to the user's approval.
G6 remains partial because no production conflict producer/ingestion path or
dedicated inventory/financial conflict-resolution workflows are evidenced;
Flutter conflict UI/local-state integration remains deferred. Do not re-open
completed Stages 1–7, do not enable generic inventory/financial conflict
overwrites, and do not apply migrations to persistent databases without
separate approval.

### 17.4 Owner offline operations (2026-12-04 implementation status)

The owner SQLite and Outbox implementation has explicit operation types and
RPC routing for purchases, partial receipts, returns, amendments, purchase
closure, customer/supplier payments, stock adjustments, transfer lifecycle,
inventory-count lifecycle, product creation/metadata, expenses, revenues and
base-price changes. An unsupported operation type fails closed rather than
being redirected to another RPC. Device credentials remain separate from
persisted Outbox payloads and are injected only where the server contract
requires them.

- Product creation and metadata-only changes use the generic Push contract.
  Base-price changes use the dedicated `process_product_price_update` RPC with
  the previously observed price as an optimistic concurrency check; custom
  unit prices are not changed by this operation.
- Expense accounts and cash/bank payment accounts are selectable. The
  per-store operating-expense account is a default, not a forced account.
  Server validation checks account type, store ownership, activity, permission,
  balanced debit/credit amounts and idempotent replay.
- Revenue creation uses its dedicated RPC and selected active revenue and
  payment accounts; it is not routed through expense or generic Push.
- The database migrations and SQL regressions for expense, revenue and product
  price were previously run successfully against a disposable PostgreSQL
  instance, including an idempotent replay of the expense migration. Those
  results are retained as prior evidence and were not repeated in this pass.
- The focused owner finance widget test
  (`finance module queues a manually selected revenue entry`) did not complete:
  the Linux/WSL run remained at that test for over ten minutes and was stopped.
  A bounded diagnostic run also failed to produce completion. Replacing the
  initial unbounded page settling with finite frame pumps did not establish a
  pass. The Windows test path remains blocked by the `flutter_zxing` native
  asset hook requiring Microsoft C++ build tools. The owner widget test is
  therefore **open**, not fixed or passed.
- Outbox status distinguishes `PENDING`, `CONFLICT`, `FAILED` and `SYNCED`.
  Serialization failures (`40001`) are recorded as `CONFLICT` and are not
  automatically retried; the UI labels a detected conflict as neither
  accepted nor resolved. Pull-page ACK is issued only after local page commit
  and is independent of Outbox RPC success. The server resolver remains
  metadata-only. No approved financial/inventory conflict-resolution contract
  exists, so those conflicts cannot safely be accepted, overwritten, or marked
  resolved by a generic client action. Dedicated domain correction flows and
  server contracts remain required.
- Existing focused Outbox, routing, sync-engine and SQL regression passes from
  the preceding work are retained as prior evidence and were not rerun without
  a technical need. No GitHub Actions run was triggered for this local working
  tree; the CI workflow includes the owner module test, but testing these
  changes on GitHub requires publishing the branch, which remains unauthorized.
- No hosted Supabase change, commit, push or PR was performed in this pass.


## Stage 7 — Owner/seller security, pricing, function hardening and audit (2026-11-29)

**Status: Server-side implementation and CI verified.**

Approved scope R1–R7 is implemented on `repair/verified-fixes`. The server-side
Stage 7 gate is verified; staging and client acceptance remain separate Stage 8 work.

- **RLS and seller visibility:** owner retains store-wide visibility. Seller financial reads are bounded to the seller's own customer payments and ledger rows and allocations attached to the seller's invoices. Owner-only policy/evidence tables are protected by RLS; sellers can retrieve only their product discount ceiling through a scoped RPC.
- **Price authority:** only the owner can set per-product seller discount ceilings. The server checks the effective unit price after line discounts in the invoice-item trigger, including calls through the SECURITY DEFINER sale RPC. A seller cannot modify the product's base sale price or purchase cost.
- **Exceptional discounts:** owner approval is bound to the exact invoice, seller and product and expires after 15 minutes. Seller self-approval and direct table writes are denied.
- **Price evidence:** immutable `sale_price_audit_snapshots` records original list price at sale time, actual and effective unit prices, line discount, discount percentage, invoice/item identity and seller. The owner can review it; seller reads are denied. Each snapshot is also written to the append-only central audit log in the same transaction.
- **Legacy boundary:** historical list prices are not reconstructed from today's product price. Existing invoice lines without a snapshot are not given an invented historical price; seller repricing of such legacy lines fails closed.
- **Product price audit:** changes to `product_units.sale_price` and `purchase_price` receive before/after audit events. Product-level `default_sale_price` and `cost_price` remain covered by the existing product audit trigger.
- **Owner-role protection:** `manage_store_user_role` blocks owner-role delegation; the owner-created user profile path cannot create a second owner. First-store provisioning remains the initial owner creation path.
- **Function and schema hardening:** SECURITY DEFINER functions have trusted ownership and fixed search paths. PUBLIC/anon execution is revoked across public/extension functions; extension functions remain available to authenticated/service_role only. Internal trigger functions are not directly executable. Untrusted roles cannot CREATE in public/extensions; default function ACLs deny PUBLIC execution.
- **Privilege inventory:** final CI catalog found all 65 public tables have RLS; anon has no public table reads or writes; authenticated has no direct table DML grants; public sequences have no anon/authenticated privileges; no PUBLIC/anon function execution remains.
- **CI evidence:** SQL Migration Smoke Test [46259953196](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46259953196) and Supabase Auth Integration [46259953217](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46259953217) passed on commit `90c530a007e33d0422e87d1df1e94f54daba995e`. The real Auth/PostgREST workflow also reran the D3.2 synchronization integration successfully.
- **Deployment boundary:** tests ran on disposable PostgreSQL/Supabase/SQLite environments only. No persistent local, staging or production database was migrated; no merge to `main` occurred. Flutter UI and owner/seller price-management screens remain deferred.

## 18. Approved execution sequence — Flutter-first manual acceptance (2026-11-29)

**Decision:** Begin the Flutter client before attempting to close the remaining end-to-end acceptance gates. The client is needed to exercise real owner/seller workflows and synchronization manually. This changes execution order only; it does not remove, waive, or mark any existing Stage 0–8 gate as passed.

### 18.1 Ordered execution path

1. **Preserve the current repair baseline and open gates.** Keep all existing Stage 0–8 findings, evidence, and unresolved items. Do not reopen completed implementation work merely because client acceptance is pending.
2. **Flutter readiness audit (before client implementation).** Inspect the current repository and the effective server contracts: authentication and owner provisioning, owner-created seller accounts, role/permission checks, product and pricing rules, business RPCs, SQLite schema/migrations, device registration, Pull/ACK delivery contract, Outbox/idempotency, tombstones, and the supported metadata-only conflict resolver. Identify mismatches and missing contracts before building against them. Do not invent unsupported endpoints or widen financial/inventory conflict resolution.
3. **Implement Flutter in testable vertical slices.** Establish the application structure and secure session/device handling, then implement owner and seller flows and the business/inventory workflows in dependency order. Keep Android and Windows as explicit target platforms. Use the approved business model: one store owner with store-wide authority; sellers see only their own permitted data; the owner creates seller accounts; seller pricing remains subject to owner-defined discount limits and exceptional approval.
4. **Run manual acceptance continuously during implementation.** Execute each completed workflow on the actual target clients, record exact platform/build, scenario, expected and observed result, evidence, and defect. Cover restart/recovery and failure/retry paths, not only happy paths. Do not postpone all manual testing until the end.
5. **Consolidate and fix defects.** Maintain one cross-stage defect/acceptance register. For related defects, perform the agreed comprehensive impact/dependency/security/data/synchronization audit, prepare one integrated repair plan, obtain one approval for that bounded plan, and implement/test incrementally with milestone reports. Do not create a separate planning cycle for each file or test.
6. **Close the remaining Stage 6 and Stage 8 gates using execution evidence.** In addition to client workflows, complete the conflict producer/ingestion path and dedicated financial/inventory conflict workflows under domain-specific rules; perform managed Supabase staging migration and rollback/restore rehearsal; complete legacy-data and relationship-matrix preflight; and prove backup restoration into a clean isolated database with the intended data set. Keep each item open until its own evidence is recorded.
7. **Run final end-to-end regression and issue the acceptance report.** Verify Android and Windows builds and workflows, local transaction atomicity, secure device-token persistence, restart recovery, Pull-page apply-before-ACK, idempotent replay, multi-device offline synchronization, conflict behavior, staging security/RLS, migration/rollback, and backup/restore. Publish a final Stage 8 report that distinguishes PASS, FAIL, BLOCKED, and NOT RUN and links evidence for every closed gate.

### 18.2 Acceptance and safety rules

- Flutter implementation is the next execution path; it is not a declaration that Flutter or Stage 8 is already accepted.
- Stage 8 remains **PARTIAL / OPEN** until every applicable acceptance item has reproducible evidence. Passing CI alone does not close manual, managed-staging, restore, or device-client tests.
- The current isolated restore proves that the 39-table schema can be restored. The examined core tables contained zero rows, and the extracted `stores` data section contained no row payload. Therefore this does **not** yet prove restoration of a populated business database. Confirm the backup source and intended data scope before treating backup/restore acceptance as complete.
- The absence of a populated backup is not a reason to stop Flutter implementation. Keep restore/data acceptance as an explicit parallel open item and obtain a suitable, authorized backup/data fixture for that test.
- Do not apply migrations to persistent local, managed staging, or production databases, and do not merge to `main`, rebase, or deploy without the separately required explicit approval.
- Preserve all approved business decisions, authorization boundaries, and the prohibition on generic financial/inventory conflict overwrites.

**Next action:** perform the Flutter readiness audit described in 18.1.2 against the current `repair/verified-fixes` branch, then report the findings and one integrated Flutter implementation plan before changing application code.


## 19. Flutter/WSL environment verification and Android build diagnosis — 2026-12-01

This section records the Flutter/WSL validation performed after the approved
Flutter-first execution sequence. It is an environment and readiness record;
it does not mark Flutter implementation, Android acceptance, or Stage 8 as
complete.

### 19.1 Repository and toolchain baseline

- Working branch: `repair/verified-fixes`, tracking
  `origin/repair/verified-fixes`.
- Application directory:
  `apps/atack_plus_app`.
- Flutter SDK used in WSL: Flutter 3.50.1 stable, Dart 3.14.0.
- Android SDK root: `/home/maihye/Android/Sdk`; Android SDK Platform 36
  and Build Tools 36.0.0 were already installed. Java is OpenJDK 17.
- The WSL Flutter environment initially reported missing Linux native build
  tools (clang++, CMake, Ninja and pkg-config). The first `flutter test`
  attempt stopped in the `flutter_zxing 4.0.0` native-asset hook because no
  Linux host compiler was configured. After the host build-tool prerequisite
  was addressed, the test command completed successfully.
- `flutter pub get --enforce-lockfile` completed successfully. Seven newer
  package versions were reported as incompatible with current dependency
  constraints; no dependency upgrade was approved.
- `flutter analyze` completed with **No issues found**.
- A Dart formatter dry-run,
  `dart format --output=none --set-exit-if-changed lib test`, reported
  formatting differences in eight files:
  `lib/main.dart`, `lib/src/fixed4.dart`,
  `lib/src/fixed_decimal.dart`, `test/atack_database_test.dart`,
  `test/fixed4_test.dart`,
  `test/fixed_decimal_sqlite_codec_test.dart`,
  `test/fixed_decimal_test.dart`, and `test/widget_test.dart`.
  This was a dry-run and did not format or modify those files. Formatting
  changes remain unapproved and should be reviewed separately.
- `flutter test` subsequently completed with **55 tests passed**.
  The output included the expected rejection message from the test that
  opens a version-2 SQLite fixture with a version-1 database implementation:
  `SQLite downgrade is not supported: 2 to 1`. The test passed. Its current
  name says “failed version upgrade preserves the original fixture
  atomically”, although the observed scenario is a downgrade rejection;
  correct the test name when a bounded test-maintenance change is approved.
- These are WSL/Linux-host test results. They do not prove execution on a
  physical Android device, Windows desktop, or a populated offline-sync
  workflow.

### 19.2 First Android debug APK attempt — blocked by WSL out-of-memory kill

Command:
`flutter build apk --debug`

Observed progress:
- Flutter prepared Android profile/release artifacts for arm, arm64 and x64.
- Android NDK 28.2 (r28c) was downloaded and unpacked.
- Android SDK Platform 35 revision 2 was installed and its license accepted.
- Gradle then failed with `Gradle build daemon disappeared unexpectedly`.
  The attempt ran for approximately 659.8 seconds and ended with exit code 1.
- The Gradle daemon log showed JVM arguments
  `-Xmx8G`, `-XX:MaxMetaspaceSize=4G`, and
  `-XX:ReservedCodeCacheSize=512m`.

The subsequent Linux kernel log establishes the cause:
`DartWorker invoked oom-killer`, followed by
`Out of memory: Killed process ... (java)`. This is direct evidence that
the Java/Gradle process was killed by the Linux OOM killer; it is not evidence
of a Dart source, Android manifest, or application compilation error.

Resource observations made after the failed build:
- `free -h`: total memory 1.7 GiB; available memory 741 MiB at the time
  of inspection.
- Swap: 1.0 GiB total, 661 MiB used.
- `/sys/fs/cgroup/memory.max` returned `max`; this does not negate the
  observed global OOM kill.
- Root filesystem: 946 GiB available; Windows C: volume: 75 GiB available.
  Disk capacity was not the limiting factor indicated by the evidence.
- `GRADLE_OPTS` was empty.
- No `~/.gradle/gradle.properties` override was found by the inspected
  command. The app's `android/gradle.properties` contains the 8 GiB heap
  and 4 GiB metaspace settings.
- No `.wslconfig` file was found at
  `/mnt/c/Users/Win10LTSC/.wslconfig` during the check. This check only
  establishes absence at that tested path.

### 19.3 Proposed resource-limited Gradle retry — not yet applied/verified

A proposed local-only adjustment was given to the user:
- Back up `apps/atack_plus_app/android/gradle.properties` as
  `gradle.properties.backup`.
- Reduce Gradle JVM settings from `-Xmx8G` and `MaxMetaspaceSize=4G`
  to `-Xmx768m` and `MaxMetaspaceSize=384m`, and reduce reserved
  code cache to 128 MiB.
- Set `org.gradle.workers.max=1`.
- Retry `flutter build apk --debug`.

**State at the time this record was written:** the user has not yet provided
output confirming that these proposed changes were applied, and no second
Android build result is available. Therefore do not describe the resource
settings as changed, the APK as built, or the Android build gate as passed.
Before retrying, inspect the current `gradle.properties` and backup state;
do not overwrite an existing backup without checking it. If the retry still
fails, inspect current memory/swap pressure and the new Gradle/kernel logs
before changing more settings.

### 19.4 Working-tree changes and preservation rules

After the first Android build attempt, `git status --short --branch`
reported:
- Modified:
  `apps/atack_plus_app/windows/flutter/generated_plugin_registrant.cc`
  and `apps/atack_plus_app/windows/flutter/generated_plugins.cmake`.
- Untracked:
  a file literally named `-files --others --exclude-standard`.

The two tracked Windows files contain generated plugin-registration changes
for `camera_desktop`, `file_selector_windows`,
`flutter_secure_storage_windows`, and FFI plugin `jni`. Their changes
were inspected but have not been approved for commit or revert. Retain them
until their intended Windows plugin configuration is audited; do not discard
them merely because the current build target is Android.

The untracked file was previously inspected as an ASCII text listing of Git
commit history, likely created by an earlier malformed shell command. The
user has not authorized its deletion. Do not delete, rename, stage, or commit
it without explicit approval.

No evidence in the supplied command output establishes that the working tree
is otherwise clean after the build. Recheck `git status` before any commit.

### 19.5 Current status and next action

| Check | Evidence/status |
|---|---|
| `flutter pub get --enforce-lockfile` | PASS |
| `flutter analyze` | PASS — no issues |
| Dart formatting check | Reports 8 files needing formatting; dry-run only |
| `flutter test` | PASS — 55 tests |
| Android debug APK | BLOCKED — Gradle Java process killed by OOM |
| Windows plugin-generated files | Modified; review pending |
| Untracked history-text file | Present; deletion not authorized |
| Android device install/runtime | NOT RUN |
| Windows desktop build/runtime | NOT RUN |
| Flutter business workflows and offline synchronization | NOT RUN |

Next action: confirm the current state of
`apps/atack_plus_app/android/gradle.properties` and the proposed backup,
then perform one resource-limited Android debug build attempt. Keep the
application source, package versions, Windows generated files, and unrelated
untracked file untouched during this environment diagnosis. A successful
APK build is only a build milestone; device installation, runtime behavior,
and end-to-end synchronization acceptance remain separate open checks.

## 20. Current verified project checkpoint — 2026-12-03

**Checkpoint commit:** `0c2dccbcd673cccce89fbe3f6a9acecb2027743a`  
**Branch:** `repair/verified-fixes`  
**Commit message:** `Add offline auth provisioning and device-bound sync`

This section is the latest consolidated progress record for the branch at the checkpoint commit above. It supplements the historical stage register and supersedes older statements in this document that Flutter source or account integration was not yet present. It does not mark the application production-ready or authorize a hosted deployment.

### 20.1 GitHub Actions evidence — all successful on the checkpoint commit

| Workflow | Run | Result | Verified scope |
|---|---:|---|---|
| SQL migration smoke test | [46955879564](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46955879564) — run #910 | **PASS** | Canonical migration chain on disposable PostgreSQL; same-store integrity, business RPCs, returns/accounting, user roles/devices, account security, RBAC, D3.2 Pull/device credentials/delivery/tombstones, device lifecycle, Change Log atomicity, conflict-resolution regressions, SQLite migration regressions and owner/seller security/pricing regressions. |
| Flutter owner locator contract tests | [46955879519](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46955879519) — run #79 | **PASS** | Flutter formatting check, Flutter analysis and Flutter tests. |
| Android debug build | [46955879519](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46955879519) — run #79 | **PASS** | Android debug APK build. |
| Windows debug build | [46955879519](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46955879519) — run #79 | **PASS** | Windows desktop debug build. |
| Supabase Auth integration smoke test | [46955879374](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46955879374) — run #761 | **PASS** | Disposable local Supabase stack; canonical migrations; manual first-owner boundary; seller provisioning Edge Function; real Auth/PostgREST smoke; phone identity; owner/seller provisioning; D3.2 real-Auth synchronization regression. |

All three workflow runs above completed with conclusion `success` for checkpoint commit `0c2dccbcd673cccce89fbe3f6a9acecb2027743a`. The Supabase workflow used a temporary CI stack, not the user's hosted project or a persistent local database.

### 20.2 Account creation and temporary-password delivery

The checkpoint includes the following implementation:

- `supabase/functions/create-seller-account/index.ts` implements owner-authenticated seller provisioning through the Edge Function and the reservation / Auth identity / application-profile completion RPC sequence.
- `supabase/functions/create-seller-account/provisioning.ts` validates the request, normalizes the phone number to E.164, rejects unexpected fields, enforces the request-size limit while reading the request stream (not only from `Content-Length`), and derives stable request identity and the temporary password from the idempotency key and server secret.
- `apps/atack_plus_app/lib/src/seller_provisioning_request_storage.dart` persists the pending request identity and input data in secure storage before sending the request. It does not store the temporary password.
- `apps/atack_plus_app/lib/src/owner_seller_management_page.dart` displays the returned temporary password before attempting to refresh the seller list. The pending request is retained until the owner acknowledges safe receipt of the password; a refresh failure therefore does not prevent the password result from being shown.
- `tests/owner-manual-provisioning-smoke.sh` verifies exact retry with the same key returns the same seller identity and temporary password; a different owner/store and another authenticated identity cannot retrieve the original result; and the provisioned seller can sign in and receives the expected account context.
- `tests/seller-provisioning-edge.test.mjs` contains five focused tests for valid input/phone normalization, unexpected fields, malformed input, request-size limits including streamed bytes, and stable idempotency/password derivation.

**Additional reported local checks:** the five Edge Function unit tests, `deno check`, `deno lint`, `deno fmt --check`, and `git diff --check` were reported successful. The five unit tests and Deno checks are recorded as the supplied local result; they are not inferred from the three workflow summaries above.

**Remaining account boundary:** the successful CI proves the tested owner/seller provisioning path in disposable CI. It does not by itself prove recovery under every app-kill / device-loss scenario, hosted Dashboard behavior, production secret management, or password-reset/recovery workflows. Keep password recovery as an explicit open item.

### 20.3 Device-bound business writes — sale and sales return

The previously identified gap was addressed in the checkpoint:

- Migration `supabase/migrations/20261202164000_business_rpc_device_binding.sql` adds device-credential-bound overloads for `process_sale_invoice` and `process_sale_return`.
- Both overloads call `assert_sync_device_credential` for the supplied store, device and token before invoking the underlying business operation.
- The tokenless overloads are revoked from `PUBLIC`, `anon` and `authenticated`; the authenticated role receives EXECUTE only on the device-bound overloads.
- `tests/phase3-device-credential-regression.sql` checks that invalid credentials are rejected for both sale and return, tokenless overloads are not executable, a seller cannot use another seller's device for either operation, and revoked credentials are rejected. It also exercises the assigned device's Pull/ACK/Push path.
- `tests/phase3-authenticated-business-rpc-regression.sql` verifies authenticated sale execution and idempotent replay. The return settlement regression exercises a valid device-bound return path and accounting outcomes.
- The SQL migration workflow #910 passed on the checkpoint commit with the business-RPC and device-credential regression steps completed successfully.

**Assessment:** the previously reported sale/return device-approval gap has an implementation and CI regression evidence on this checkpoint. This closes that specific server-side gap in the tested RPC contract; it is not proof that every business RPC or every physical client device path has been audited or accepted.

### 20.4 Flutter application state at this checkpoint

Flutter source is now present under `apps/atack_plus_app`; the earlier historical note that no Flutter source was present is superseded for this checkpoint.

Included areas visible in the checkpoint:
- Supabase account sign-in service for owner (store QR locator + password) and seller (normalized phone + password).
- Account-context loading and owner/seller role validation.
- Secure local storage for authentication/device credentials and pending seller-provisioning request metadata.
- SQLite/offline-store and sync-engine integration.
- Owner seller-management UI and seller business UI.
- Device registration and credential-bound sale/return RPC parameters.
- Flutter tests and Android/Windows debug build workflows.

**Not yet accepted:** a successful CI build is not a physical Android phone test or a Windows runtime acceptance test. Full offline cold-start session restoration remains open and unproven. `AccountAuthService.currentAccount()` first requires a restored Supabase `currentUser`; when a matching cached account context exists it returns that context locally, otherwise it calls `_loadAccount()` to resolve the account through the server. The code path therefore has a local-cache fast path, but the end-to-end offline cold-start behavior (including Supabase session restoration/token refresh, device credential availability and protected operations) has not been proven on an emulator or physical device. Do not claim reliable offline restart until it is explicitly tested. End-to-end multi-device offline replay and local atomic apply-before-ACK also remain separate acceptance items.

### 20.5 Current status and next work

The table below records the checkpoint state as of 2026-12-03. The hosted
migration status is superseded by the later update in §20.7.

| Area | Checkpoint status |
|---|---|
| SQL migration and server-side regression suite | **PASS in disposable GitHub CI** |
| Supabase Auth / PostgREST / Edge provisioning integration | **PASS in disposable local Supabase CI** |
| Flutter format, analyze and tests | **PASS in GitHub CI** |
| Android debug build | **PASS in GitHub CI** |
| Windows debug build | **PASS in GitHub CI** |
| Seller temporary-password retry and cross-owner denial | **Covered by integration smoke test; CI PASS** |
| Sale and sales-return device credential enforcement | **Implemented; SQL regression and CI PASS** |
| Edge request parsing / bounded streamed body / stable derivation | **Five focused tests and Deno checks reported PASS locally** |
| Physical Android device installation and runtime | **NOT YET VERIFIED** |
| Full offline restart/session restoration | **OPEN** |
| Full offline multi-device synchronization acceptance | **OPEN** |
| Password reset/recovery workflow | **OPEN** |
| Managed Supabase hosted project migration and acceptance | **NOT RUN** |
| Production deployment / real owner or seller accounts | **NOT AUTHORIZED / NOT RUN** |
| Full release and staging acceptance (G8) | **OPEN** |

### 20.6 Safety and next-step boundaries

- Do not run migrations against the hosted Supabase project based on CI success alone.
- Do not create real hosted Auth users, deploy Edge Functions, or expose service-role secrets without separate explicit approval.
- The SQL/Auth CI evidence comes from disposable CI PostgreSQL and local Supabase containers. It is not a migration of the user's existing PostgreSQL database or hosted project.
- Next recommended technical stage: verify cold-start offline account/session restoration and real-device behavior, while preserving the passing server-side and CI contracts above. Keep remaining recovery and client acceptance items visible; do not reopen already-passing SQL work without a specific regression.
- Before any later commit/merge, re-check the actual branch head and working-tree state. This progress update itself changes only this documentation file.
### 20.7 Hosted migrations and seller-function preparation — 2026-12-04

**Branch:** `repair/verified-fixes`
**Source commit at hosted migration time:** `3cc7c07eee1fd7eb8aaaaaa640d6daaf03fdf836`
**Hosted target:** `ATACK-PLUS`, project ref `nstfwjvvdpzppkpnatfj`, environment `production`
**CLI:** Supabase 3.4.0

- The authenticated CLI link and local project reference were verified.
- The pre-push migration list showed 42 local migrations and no remote
  migration versions. After the user's explicit approval, `supabase db push
  --linked --yes` applied the 42 canonical migrations. A post-push list
  confirmed **42/42** versions match, from `20261202160000` through
  `20261202164000`. No migration failure was reported.
- No functions were deployed; no production secrets or Auth settings were
  changed; no owner or seller accounts were created.
- `create-seller-account` was already present with `verify_jwt = true`. The
  previously successful disposable Auth/Edge CI run
  [47138087820](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/47138087820)
  remains accepted evidence; it was not rerun. This update required no function
  source change.
- Production backup and isolated restore are still **not verified**. The
  earlier CLI dump dry-run produced no backup and excluded Auth from its
  default schema output; a full data/Auth backup remains an open gate.

**Remaining before seller-function deployment:** verify a complete backup and
isolated restore; configure the server-only `SELLER_TEMP_PASSWORD_SECRET` using
a secure mechanism after separate approval; obtain separate approval to deploy
only `create-seller-account`; then perform an approved production smoke test.
Never deploy `owner-bootstrap` or expose its test-only enable flags.

The earlier §20.5 row stating hosted migration was “NOT RUN” describes the
2026-12-03 checkpoint only; this section is the current migration status.

### 20.8 Owner dashboard and local sync work — 2026-12-04

**Working branch:** `copilot/full-integration-2026-12-04`
**Latest commit:** `6f07695f8d372c496246a0daa838f49b29f492fb`
**Commit status:** no commit created for the changes below.

- The six owner sections continue to read their synchronized data from local
  SQLite. Product metadata, purchases and partial receipts, customer/supplier
  payments, inventory adjustments/transfers/counts, expenses, revenue entries,
  and base-product-price changes are represented by explicit Outbox operations.
  Selected expense, payment, and revenue accounts are included in the operation
  payload; the client does not create financial journals locally.
- The local migration set now contains 44 files. The expense migration seeds an
  idempotent per-store default operating-expense account (`6000`), validates
  active same-store expense and cash/bank accounts (including subaccounts), and
  posts balanced, replay-safe entries. Revenue uses the owner-selected active
  `REVENUE`/`INCOME` and cash/bank accounts without seeding a default income
  account. The separate product-price RPC uses the expected prior price to
  reject stale writes rather than applying Last Write Wins.
- The canonical migrations and required phase 2/3 SQL fixture regressions were
  run against a disposable PostgreSQL 16.15 cluster in WSL. The expense
  migration was replayed twice. Expense, revenue, and product-price SQL
  regressions passed, including account ownership/activity, journal balance,
  idempotency, and stale-price rejection. This was local only; nothing was
  applied to hosted Supabase.
- Flutter 3.50.1/Dart 3.14.0 static analysis passed using the WSL Linux SDK.
  Focused Linux tests passed: 18 sync-engine tests and 14 owner-queue/RPC
  routing tests. The `flutter_zxing` hook built successfully there without
  deleting or bypassing tests. On Windows, its native hook still cannot find
  Visual C++ Build Tools. The owner business page widget suite was attempted
  under WSL and on a temporary ext4 copy but did not complete (it stalled in
  the first widget test); therefore the new expense/revenue form widget tests
  are not counted as passing.
- GitHub Actions was not run for these local changes: the user prohibited
  pushing the branch, and a manual run on the remote ref would test a different
  commit. No CI success is claimed.
- The UI explicitly distinguishes conflict detection, operation acceptance,
  and Pull delivery ACK; financial/stock operations are not automatically
  merged. A complete server conflict-ingestion and domain-specific correction/
  resolution workflow is still missing, and Outbox RPC success is not Pull ACK.
- No hosted Supabase migration, SQL, function deployment, commit, push, or PR
  was performed. Existing modified and untracked work was preserved.

**Remaining acceptance work:** diagnose and make the owner business page widget
tests complete on the supported Linux CI runner; run GitHub Actions against
this exact revision once publishing is authorized; implement and test domain-
specific financial/inventory conflict ingestion and corrective resolution;
and complete end-to-end coverage for every owner operation. These gates remain
open. The owner sections and full Offline-first Outbox coverage are not
complete, and production readiness is not claimed.



### 20.9 Phase 2B/2C synchronization diagnostics, sale replay and Staging preparation — 2026-12-08

**Target branch:** `feature/phase-2b-sync-diagnostics`  
**Current branch HEAD at documentation update:** `6988f87973785b7fb5a8d8dec697ae3c867f6650`  
**Previous tested implementation commit:** `c1c30cc969ab5044cf2789e889afe3ad1ae72937`  
**Current documentation update:** this section only; no database, migration, application source, or Production configuration was changed by this documentation commit.

#### 20.9.1 Branch and CI evidence

The branch was checked directly on GitHub rather than relying on a stale local remote-tracking ref.

| Workflow | Run | Tested commit | Result | Scope |
|---|---:|---|---|---|
| Supabase Auth integration smoke test | [#838 / 48086825134](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/48086825134) | `c1c30cc969ab5044cf2789e889afe3ad1ae72937` | **PASS** | Local disposable Supabase stack; real Auth/PostgREST integration and the configured smoke-test sequence, including D3.2 and seller sale replay. |
| Phase-zero integration regression tests | [#39 / 48086825197](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/48086825197) | `c1c30cc969ab5044cf2789e889afe3ad1ae72937` | **PASS** | Phase-zero integration regression suite. |
| Supabase Auth integration smoke test | [#839 / 48089040204](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/48089040204) | `6988f87973785b7fb5a8d8dec697ae3c867f6650` | **PASS** | Follow-up run triggered by the documentation-only commit adding `STAGING_TEST_REPORT.md`; it is not a replacement for the implementation test evidence on `c1c30cc`. |

The two implementation workflows #838 and #39 completed successfully on the exact same commit. The branch then advanced to `6988f8` by adding the Staging test report. Do not describe #839 as a new application or database implementation test.

#### 20.9.2 Real Auth / PostgREST and D3.2 test boundary

The branch's `.github/workflows/supabase-auth-smoke.yml` now runs on pushes to both:
- `repair/verified-fixes`
- `feature/phase-2b-sync-diagnostics`

The workflow starts a disposable local Supabase stack in GitHub Actions, applies the canonical migrations using `supabase db reset --local`, and runs the configured integration scripts. The D3.2 and sale-replay scripts contain local-target guards; they refuse non-local Supabase API/database hosts.

The D3.2 real-Auth regression is configured in this workflow and covers the synchronization contract exercised by its script, including authenticated owner/seller identities, device registration and credentials, Pull/ACK/Push behavior, delivery/replay safety, tombstone behavior and token/device authorization cases. This is CI evidence against the disposable stack, not a test against the user's hosted Production or a hosted Staging project.

#### 20.9.3 Seller sale replay and financial idempotency — implemented and CI-verified

Added `tests/supabase-sale-replay-smoke.sh` and wired it into `.github/workflows/supabase-auth-smoke.yml` immediately after the D3.2 real-Auth regression.

The test:
- Creates real Supabase Auth owner and seller identities in the disposable CI stack and signs in to obtain real JWTs.
- Seeds an isolated synthetic store, customer, product and opening stock; registers the seller device through the authenticated owner path.
- Calls the device-bound `process_sale_invoice` RPC as the seller using the registered device credential.
- Verifies the first sale's invoice amounts, stock decrement, customer debt, existence and balance of the sale journal, revenue account 4000 credit, COGS account 5000 debit, payment, payment allocation and customer-ledger effects. It checks `total_sales` only if that column exists.
- Replays the exact same operation ID and payload and requires `replayed=true`; a before/after snapshot checks that the invoice, stock movements, customer ledger, stock, debt, payments, allocations, journal entries and general-ledger rows do not multiply or change. The optional customer `total_sales` value is included when present.
- Reuses the operation ID with a changed quantity and requires rejection with SQLSTATE `23505`, then confirms that the rejected request changed no business effects.
- Registers an owner device and verifies that the owner Pull response includes the seller-created invoice.

**Accepted CI conclusion:** the sale-replay scenario is closed for the server-side RPC contract exercised by this disposable local Supabase test. This does not prove the Flutter client retry/restart experience on physical devices, hosted Staging behavior, or every possible accounting and inventory edge case.

#### 20.9.4 Staging test documentation

Added repository-root `STAGING_TEST_REPORT.md` in commit `6988f87973785b7fb5a8d8dec697ae3c867f6650`. It defines the evidence and safety requirements for gates A–E:
- A: fresh Production backup and successful restore into a separate isolated temporary database.
- B: independent Staging project and credentials.
- C: migration preflight, CLI application only after approval, and schema/RLS/function verification.
- D: actual application on two devices using Staging configuration.
- E: offline sale, restart, sync, owner visibility/seller isolation, exact replay, mismatched-payload rejection and inventory/accounting reconciliation.

The report explicitly forbids putting secrets or production-identifying data in Git, restoring raw Production data into Staging, or running remote migrations without a reviewed target and explicit approval.

#### 20.9.5 Backup and Staging status — currently blocked before Gate A

The previously identified local dump `/home/maihye/atack_plus_backups/atack_plus_test_20261124_142251.dump` is a backup of the local test database `atack_plus_test`; it is **not** a Production backup and does not satisfy Gate A.

The user confirmed that the hosted Supabase Production project is on the Free plan and does not provide the automatic backup feature expected from paid plans. A manual backup plus a successful isolated restore is therefore required before Gate A can pass.

A WSL environment check on 2026-12-08 returned:
- `supabase --version`: command not found.
- `docker --version`: command not found.
- `docker info`: command not found.

No CLI installation, Docker installation, Production connection, Production dump, restore, Staging project creation, remote migration, or Production write was performed during that check. Docker Desktop availability on Windows has not yet been confirmed. The next action is to inspect whether Docker Desktop is already installed on Windows; then choose a supported WSL2 integration setup and install Supabase CLI without modifying the repository's application dependencies.

**Gate A remains BLOCKED / NOT PASSED.** A backup file has not yet been created from Production and no restore proof exists. Do not use the November local test dump as a substitute. Before connecting to Production, confirm the project identity and supported backup scope/method. Database dumps alone must not be represented as a complete backup of Auth, Storage objects, Edge Function secrets, or other Supabase services; document each excluded service and its separate recovery/export method.

#### 20.9.6 Current acceptance matrix

| Area | Status at 2026-12-08 |
|---|---|
| D3.2 real Auth/PostgREST CI on `feature/phase-2b-sync-diagnostics` | **PASS in disposable local Supabase CI** |
| Sale RPC exact replay / no duplicate financial or inventory effects | **PASS in disposable local Supabase CI** |
| Reuse operation ID with changed payload | **PASS — rejected with SQLSTATE 23505 in CI** |
| Sale journal existence, balance, revenue/COGS, payment/allocation and debt assertions | **PASS in the sale-replay smoke test** |
| Owner Pull visibility of seller-created invoice | **PASS in the sale-replay smoke test** |
| Staging test report | **ADDED** — `STAGING_TEST_REPORT.md` |
| Production backup from current hosted Production | **NOT DONE** |
| Isolated restore of a fresh Production backup | **NOT DONE** |
| Docker availability in WSL / Docker Desktop integration | **NOT CONFIRMED** |
| Supabase CLI in WSL | **NOT INSTALLED** |
| Independent hosted Staging project | **NOT CREATED / NOT VERIFIED** |
| Staging migration application and schema verification | **NOT RUN** |
| Physical two-device Staging application test | **NOT RUN** |
| Full two-device offline-to-online acceptance | **OPEN** |
| Production release readiness | **NOT ESTABLISHED** |

**Next controlled action:** confirm Docker Desktop availability on Windows. Do not install Docker Engine inside WSL by guesswork, connect to Production, or create Staging until the backup/restore path and environment boundaries are established.

**Closure rule:** the successful #838/#39 CI runs close only the tested CI scenarios. Phase 2C hosted Staging acceptance remains open until gates A–E in `STAGING_TEST_REPORT.md` have passed with reviewable evidence. This section records progress; it does not authorize a Production change or deployment.


### 20.10 Supabase Staging STG-01 — backup, environment verification and 47-migration review (2026-12-08)

**Status:** Read-only preparation and migration review completed to the documented extent. Migration application and Staging acceptance have **NOT STARTED**. This section supersedes the earlier 20.9.5 backup/Staging status where it conflicts with the newer evidence below. It does not authorize a database write.

#### 20.10.1 Exact source revision and migration inventory

- Repository: `maihye7-bit/ATACK_PLUS`
- Branch: `feature/phase-2b-sync-diagnostics`
- Reviewed HEAD: `49f4d8f2d6ef6e04ef29eef080e5750431769b23`
- The branch contains exactly **47** files under `supabase/migrations`, ordered from `20261202160000_initial_schema.sql` through `20261208100000_outbox_transient_error_classification.sql`.
- The user ran a local SHA-256 inventory for all 47 files. This establishes hashes for the local checked-out files; a per-file SHA-256 comparison against independently downloaded GitHub raw contents was **not** completed. Do not describe local and remote content hashes as cross-verified.
- The documented Production history reports 42 migrations through `20261202164000`. This is repository/runbook evidence, not a fresh direct query of Production's remote migration history in this STG-01 review. The five later files must not be presumed applied to Production.
- The five later files are:
  1. `20261202164100_owner_expense_journal_rpc.sql`
  2. `20261202164200_owner_product_price_rpc.sql`
  3. `20261202164300_seller_unit_price_enforcement.sql`
  4. `20261202164400_owner_product_unit_rpc.sql`
  5. `20261208100000_outbox_transient_error_classification.sql`

#### 20.10.2 Production backup — new evidence and exact limits

A manual custom-format PostgreSQL dump was created from the hosted Production database on 2026-12-08:

- File: `/home/asus/ATACK_PLUS-secure-backups/ATACK_PLUS_PRODUCTION_20261208.dump`
- Size: approximately 1.4 MB
- SHA-256: `e2927750b6ee95e9e9c517f7665da988a143b9329d64c270516a8500a90481d1`
- File permissions were restricted (directory mode 700; file mode 600).
- `pg_restore --list` completed successfully (exit code 0), proving that the archive can be listed/read.
- A successful restore was **not** performed, and a successful `pg_dump` exit code was not preserved as separate evidence. Therefore this is a created and list-readable database archive, not a restore-verified recovery point.
- The user explicitly chose to skip the isolated restore rehearsal. Do not reintroduce that rehearsal as a prerequisite for the current Staging preparation or ask the user to reconsider it.
- This database dump does not include Storage object files, Edge Function deployments/secrets, or every Supabase project setting. Those are separate recovery scopes and must not be represented as included in the dump.

Production connectivity used the Supabase Session Pooler because the direct connection was unreachable from WSL due to IPv6/network routing. The Production project reference is `nstfwjvvdpzppkpnatfj`; the hosted PostgreSQL version is **17.12**. Connection passwords, tokens and keys are intentionally not recorded here.

#### 20.10.3 Independent hosted Staging project — verified read-only state

- Project: `ATACK-PLUS-STAGING`
- Project reference: `nrplwdgokhwftysjwzdh`
- URL: `https://nrplwdgokhwftysjwzdh.supabase.co`
- Dashboard status: **Healthy**
- Plan/compute: Free / Nano
- No GitHub repository is connected; no Supabase branch is configured.
- Dashboard showed no application migrations and no backups at the time of inspection.
- Read-only SQL confirmed `current_database() = postgres`, `current_schema() = public`, and PostgreSQL **17.12** (`server_version_num = 170012)), matching Production's server version.
- `to_regclass('supabase_migrations.schema_migrations')` returned NULL: the standard application migration-history table was absent at inspection time.
- No application tables were listed in schema `public`; the visible table counts were auth=27, realtime=3, storage=10, vault=1. These are Supabase service schemas, not ATACK PLUS application migrations.
- Extensions observed: `pg_stat_statements 1.11`, `pgcrypto 1.3`, `plpgsql 1.0`, `supabase_vault 0.3.2`, and `uuid-ossp 1.1`.
- Role review showed the expected managed Supabase administrative/service roles; `anon`, `authenticated`, and `authenticator` did not have BYPASSRLS or superuser attributes. `service_role` had BYPASSRLS; `supabase_admin` was administrative/superuser. Do not alter Supabase-managed roles manually.
- RLS was observed on core Auth and Storage tables. Some Supabase-managed OAuth/MFA and Vault service tables do not show RLS; these are service-owned objects and are not targets for manual policy changes. The absence of FORCE ROW LEVEL SECURITY alone was not treated as a defect.
- Internal migration counts in `auth.schema_migrations`, `realtime.schema_migrations`, and `storage.migrations` belong to Supabase services and are not the ATACK PLUS application migration history.

No application migration, SQL write, schema change, function deployment, secret change, Auth setting change, or account creation was performed on Staging.

#### 20.10.4 CLI target safety and prohibited deployment shortcuts

- `supabase/config.toml` on the reviewed branch contains Production project ID `nstfwjvvdpzppkpnatfj`. This local setting is not proof of the active remote target, but it makes implicit CLI targeting unsafe.
- Any future CLI operation must explicitly specify Staging reference `nrplwdgokhwftysjwzdh` and independently verify the target before execution.
- Do not use `supabase db pull` as a read-only inspection: the project runbook warns it can change hosted migration history and write local files.
- Do not use `tests/apply-migrations.sh` against hosted Staging. It is a CI harness that inserts test fixtures and runs test-only setup/regressions.
- No `supabase db push`, hosted migration, Production operation, GitHub merge, Edge Function deployment, or secret configuration is authorized by this review.
- PostgreSQL client utilities `psql`, `pg_dump`, and `pg_restore` 18.7 were available in the documented WSL environment. The server is PostgreSQL 17.12. This client/server major-version difference and the CI PostgreSQL 16 image remain compatibility items to assess; Staging and Production themselves match at 17.12.

#### 20.10.5 Migration dependency and risk review

The 47-file sequence was inventoried and the high-impact migration groups and selected full migration bodies were inspected. This was a structured risk/dependency review, not a claim that every line of all 47 files has received a complete independent semantic proof.

| Migration area | Review result / dependency / required acceptance |
|---|---|
| Initial schema and business RPCs (`160000–160900`) | Establishes the application schema and business foundations. Later same-store, warehouse, accounting, RLS and sync migrations depend on these objects. |
| Store-scoped warehouses (`160800`) | Sensitive transactional remapping: takes strong locks, maps legacy location identifiers per store, updates stock, stock movements and stock adjustments, then executes `DELETE FROM public.locations` and recreates per-store locations. Its preflight/post-map checks must remain fail-closed; verify all row mappings and composite references on the clean Staging target. |
| Same-store integrity and audit/sync hardening (`161000–161900`) | Adds cross-store reference protections, accounting hardening, audit controls, device/sync checks and RPC restrictions. Validate actual grants and all legitimate RPC write paths after restrictive policies are installed. |
| Accounting hardening (`161500`) | Central journal posting rejects unbalanced entries. Return journal construction includes receivable, customer-credit, cash/settlement and inventory effects; it must be tested against each settlement combination. |
| Role consolidation (`162600`) | Preflight aborts if active assignments remain for legacy roles such as admin/accountant/stock_keeper. The intended user roles remain Owner + Sellers; `cashier` is retained as an internal technical seller role key, not a separate business role. |
| Safe conflict resolution (`162800`) | Generic resolver is deliberately restricted to metadata conflicts. Financial and inventory conflicts must not use generic last-write-wins or JSON overwrite. Domain-specific correction/ingestion paths remain a separate acceptance concern. |
| Device, delivery and tombstone chain (`163100–163600`) | Binds device credentials, Pull pages, per-device ACK and tombstone delivery state. Legacy tombstone aggregate fields are explicitly non-authoritative; one device ACK does not prove all devices received a deletion. Verify replay, ordering, cursor bounds and two-device behavior. |
| Transfer/count lifecycle (`163700–163800`) | Requires business tests for transfer send/receipt, inventory counts, ledger reconciliation and idempotent retries. |
| FK history restriction (`163900`) | Preflights 16 targeted foreign keys and expected cascade definitions before changing history-related delete behavior. Any mismatch must stop the migration. |
| Business RPC device binding (`164000`) | Must be exercised with authenticated owner/seller identities and valid/revoked device credentials. |
| Expense/revenue RPCs (`164100`) | Seeds operating expense account 6000 and adds journal-backed operations. Test cash/bank account validation, permissions, replay and balanced journals. |
| Owner base-price RPC (`164200`) | Owner-only, optimistic concurrency and four-decimal validation; verify seller cannot invoke it. |
| Seller unit-price enforcement (`164300`) | Enforces owner-approved list price and discount ceiling/approval. Test inserts and updates, legacy price snapshots, owner exceptions and approved seller discounts. |
| Owner product-unit RPC (`164400`) | Owner-only conversion and price updates with expected-value concurrency checks; test unit conversion, precision, and concurrent updates. |
| Outbox transient classification (`20261208100000`) | Keeps transient failures pending without consuming permanent retry budget; marks idempotency identity reuse as conflict and other terminal errors as failed. Test SQLSTATE classification and ensure client behavior respects `retryable`/error code. |

**Security catalog caution:** migration `20261202162400_phase3_security_catalog_hardening.sql` iterates over every SECURITY DEFINER function in schema `public`, sets `search_path = public, pg_temp`, and revokes PUBLIC/anon execution. Before applying, inspect effective CREATE privileges on `public`, function ownership and the explicit grants required by authenticated/service-role call paths. The migration comment says explicit authenticated/service grants are preserved, but this must be verified in the resulting catalog and integration tests.

**Seller provisioning dependency:** the database provisioning RPCs in `162300` distinguish authenticated owner reservation from service-role completion/attachment. The runbook says the `create-seller-account` Edge Function is not deployed. Hosted seller provisioning is therefore not accepted merely because the SQL functions exist; deployment/secrets are a separate approval boundary.

#### 20.10.6 Open critical regression — sale return journal imbalance

A previously observed real-Auth smoke failure remains an explicit blocker until reproduced and resolved by a passing regression:

- RPC: `process_sale_return`
- HTTP result: 400
- SQLSTATE: `23514`
- Error: `Journal is not balanced: debit 7.0000, credit 2.0000`

The accounting migration's return journal builder posts sales-return debit and settlement credits (receivable, customer credit, cash or anonymous-owner settlement) plus inventory/COGS reversal lines. The observed debit/credit difference has not yet been conclusively traced to a specific code defect or test fixture. Do not claim the root cause is known or that this regression is fixed. Acceptance must cover return-to-cash, receivable reduction, customer credit, anonymous-owner settlement where applicable, and inventory/COGS reversal with exact debit-credit equality.

#### 20.10.7 Current STG-01 acceptance matrix

| Item | Evidence/status |
|---|---|
| Repository branch and reviewed commit | **CONFIRMED** — `feature/phase-2b-sync-diagnostics` / `49f4d8f2d6ef6e04ef29eef080e5750431769b23` |
| Local inventory of 47 migration files and SHA-256 values | **CONFIRMED LOCALLY**; per-file comparison to remote raw GitHub content not completed |
| Production reported migration baseline | **42 documented** through `20261202164000`; not freshly queried from remote history in this review |
| Production database archive | **CREATED / LISTABLE**; 1.4 MB custom dump, hash recorded; restore not tested by user's choice |
| Separate Staging project | **CONFIRMED** — Healthy, ref `nrplwdgokhwftysjwzdh` |
| Staging PostgreSQL version | **CONFIRMED 17.12**, matching Production |
| Staging application schema/migration history | **EMPTY AT READ-ONLY INSPECTION** — no public application tables and no `supabase_migrations.schema_migrations` table |
| Full semantic review of every line in all 47 migrations | **NOT CLAIMED** — high-risk files/groups inspected; further targeted verification remains |
| Dependency/preflight review | **IN PROGRESS / OPEN** — especially warehouse remapping, role preflight, security catalog and FK catalog |
| Staging migration application | **NOT STARTED** |
| Hosted Staging RLS/RPC/business regression | **NOT STARTED** |
| `process_sale_return` balance regression | **OPEN / BLOCKING** |
| Full two-device hosted sync acceptance | **NOT STARTED** |
| Flutter Android/Windows client runtime acceptance | **OPEN / NOT RUN on emulator or physical targets in this checkpoint** |
| Production deployment readiness | **NOT ESTABLISHED** |

#### 20.10.8 Approved next boundary

The current work is limited to completing the STG-01 migration dependency/preflight review and preparing one final execution-and-acceptance plan. No user command is required at this review stage.

Before any migration write, the plan must specify:
1. Explicit Staging target reference and independent target confirmation.
2. A safe CLI/tooling route that cannot implicitly target Production.
3. Exact ordered migration batches, stop-on-first-error behavior, and pre/post checks for each batch.
4. Verification of migration history, schema objects, grants, RLS, SECURITY DEFINER ownership/search paths, triggers, FKs and indexes.
5. Regression coverage for owner/seller access, warehouse mapping, sales/purchases/partial receiving/returns, journal balance, stock/transfer/count, device-bound Pull/ACK/Push, tombstones, idempotency, conflicts and transient Outbox errors.
6. A final report distinguishing PASS, FAIL, BLOCKED and NOT RUN. No unrun test may be marked PASS.

**Non-negotiable boundary:** Production remains untouched; no data is copied from Production into Staging; no `db push` or other hosted write is performed until the final plan is presented and separately authorized. The user's decision to skip restore rehearsal remains in force. No Flutter implementation is started before backend/Staging acceptance is complete.


### 20.11 STG-01 safety hardening, return-settlement integrity and CI re-verification (2026-12-09)

**Status:** Repository/CI safeguards are updated and the three required CI workflows passed on the reviewed branch head. Hosted Staging remains read-only and no migration or Edge Function has been deployed. The local target-guard check is still **NOT VERIFIED** because the first attempt was run from the wrong working directory.

#### 20.11.1 Current reviewed repository state

- Repository: `maihye7-bit/ATACK_PLUS`
- Branch: `feature/phase-2b-sync-diagnostics`
- Reviewed head: `82cdd45442d331aea8302bb80b0a9e294f164b61`
- The repair tracker is maintained on this branch; this update records verified progress and does not authorize Staging deployment.
- The migration inventory is now **48 files**, not 47:
  - 46 migrations from `20261202160000_initial_schema.sql` through `20261202164400_owner_product_unit_rpc.sql`.
  - `20261208100000_outbox_transient_error_classification.sql`.
  - `20261209090000_return_settlement_integrity.sql`.
- The earlier 20.10 inventory and its 47-file count are historical snapshots and are superseded by this current count. No claim is made that all 48 migration files have undergone a complete independent line-by-line semantic proof.

#### 20.11.2 Removal of implicit Production targeting

The previous 20.10.4 statement that the checked-in `supabase/config.toml` contains the Production project ID is **superseded**.

Verified current repository state:

- `project_id = "nstfwjvvdpzppkpnatfj"` has been removed from `supabase/config.toml`; the file has no `project_id` entry.
- The retired `owner-bootstrap` prototype remains marked as retired; the supported first-owner provisioning path is manual bootstrap. `create-seller-account` remains configured with JWT verification.
- `tests/stg01-target-guard.sh` is present. It rejects the known Production reference in config, rejects an unexpected hosted-looking project ID, accepts a linked-project file only when it names the approved Staging reference, and checks that `supabase/.temp/` remains ignored by Git.
- The `.gitignore` rule for `/supabase/.temp/` already existed; it was verified and did not need a new change.
- The guard's `static` mode checks for implicit targeting without requiring a hosted link. Its explicit-target mode requires the exact Staging reference `nrplwdgokhwftysjwzdh`.

The guard was added to `.github/workflows/supabase-auth-smoke.yml` immediately after checkout and before Supabase CLI installation or any Supabase command. This makes the CI job fail early if repository configuration points implicitly at Production.

#### 20.11.3 CI evidence on reviewed head

The following GitHub Actions runs were independently reported for commit `82cdd45442d331aea8302bb80b0a9e294f164b61`; all completed successfully:

| Workflow | Run | Conclusion | Duration |
|---|---:|---|---:|
| Supabase Auth integration smoke test | #847 / `48332605088` | **SUCCESS** | 1m 42s |
| SQL migration smoke test | #1009 / `48332604867` | **SUCCESS** | 1m 17s |
| Phase-zero integration regression tests | #48 / `48332604865` | **SUCCESS** | 2m 21s |

The Supabase Auth workflow exercised the local disposable Supabase path, including local startup/reset, migration application, Edge Function execution and the configured Auth/D3.2 smoke tests. The new static target guard ran before the Supabase CLI steps. These runs establish CI behavior only; they do not establish hosted Staging deployment or Production readiness.

Additional return-regression test hardening recorded in commit `76c1b783b55b7e39e17b4b640c17444d1ad0626f` makes stock assertions relative to the pre-return balance (rather than relying on a fixed starting balance), checks cumulative stock effects, and ensures the global sales-return allocation invariant is attempted even when an earlier workflow step fails. The invariant test safely reports SKIP if the migration chain has not yet created `sales_returns`; SKIP is not a passing database acceptance result.

#### 20.11.4 Return-settlement integrity migration

The branch now contains `20261209090000_return_settlement_integrity.sql` as migration 48.

The migration:
- Adds a non-negative and upper-bound CHECK for the combined return allocations (`applied_to_debt + customer_credit_created + cash_refunded <= total_amount`), with the `OWNER_SETTLEMENT` zero-allocation rule.
- Uses `NOT VALID`, a fail-closed preflight that identifies historical rows with invalid/incomplete allocation, then validation rather than silently rewriting historical financial data.
- Requires exact allocation completion in the accounting path before journal posting; an incomplete allocation must abort the transaction.
- Includes a global invariant check across sales returns, with the documented `OWNER_SETTLEMENT` exception.

This improves allocation integrity and makes incomplete settlement fail closed. It does **not** by itself prove that the previously observed real-Auth failure in `process_sale_return` is fixed. That historical failure remains an explicit open regression until a test reproducing the exact settlement scenario passes and the journal debit/credit totals are proven equal. Do not mark that issue closed based only on the successful CI workflow summary.

#### 20.11.5 Corrected local target-guard verification status

A local check was attempted after the repository/CI changes, but the command began with `cd ~/ATACK_PLUS` and failed because `/home/maihye/ATACK_PLUS` does not exist. The subsequent `NOT FOUND` and “script not found” outputs were produced from the home directory, not from the repository, and therefore are **not valid evidence** about the local Supabase link file or guard script.

The known local repository path is:

`/mnt/c/Users/Win10LTSC/Documents/yucef/ATACK_PLUS`

The pending local verification must be run from that repository root after checking out/pulling `feature/phase-2b-sync-diagnostics`:

```bash
cd "/mnt/c/Users/Win10LTSC/Documents/yucef/ATACK_PLUS" || exit 1
git checkout feature/phase-2b-sync-diagnostics -q &&
git pull -q || exit 1

echo "=== LOCAL LINK FILE ==="
if [ -f supabase/.temp/project-ref ]; then
  cat supabase/.temp/project-ref
else
  echo "NOT FOUND"
fi

echo "=== TARGET GUARD ==="
bash tests/stg01-target-guard.sh static
```

Expected safe result: no local link file (or an explicitly approved Staging link) and `PASS (static)`. If the link file contains the Production reference or any unexpected hosted reference, stop and inspect it before running any Supabase CLI command. Until this command succeeds from the repository root, local target-guard verification remains **OPEN**.

#### 20.11.6 Updated Staging and release acceptance matrix

| Item | Current status |
|---|---|
| Removal of Production `project_id` from checked-in config | **VERIFIED IN GITHUB** |
| Static target-guard script present | **VERIFIED IN GITHUB** |
| Guard ordered before Supabase CLI in Auth workflow | **VERIFIED IN GITHUB** |
| `.gitignore` excludes `/supabase/.temp/` | **VERIFIED IN GITHUB** |
| Supabase Auth CI on reviewed head | **PASS** |
| SQL migration CI on reviewed head | **PASS** |
| Phase-zero CI on reviewed head | **PASS** |
| Local `supabase/.temp/project-ref` check | **NOT VERIFIED — previous command ran outside repository** |
| Local target-guard execution | **NOT VERIFIED — script was not found outside repository** |
| Migration inventory | **48 files** |
| Staging application schema/history preflight (H1/H2/H2b) | **PENDING — read-only only** |
| Warehouse remapping and FK preflight sequence (H4/H5/H3) | **PENDING — before any corresponding migration batch** |
| SECURITY DEFINER/grant catalog checks (H6a/H6b/H6c) | **PENDING — after the full migration chain** |
| Post-apply migration signatures/RLS checks (P1) | **PENDING — after all 48 migrations, if separately authorized and applied** |
| Staging migrations applied | **NOT STARTED** |
| Staging Edge Function deployment / secrets / Auth changes | **NOT STARTED** |
| Exact historical `process_sale_return` journal-imbalance regression | **OPEN / BLOCKING until reproduced and passed** |
| Two-device hosted offline-to-online acceptance | **NOT RUN** |
| Flutter Android/Windows implementation and runtime acceptance | **SOURCE PRESENT on the reviewed work branch; runtime acceptance OPEN / NOT RUN** |
| Production changes | **NONE; Production remains out of scope** |
| Production release readiness | **NOT ESTABLISHED** |

#### 20.11.7 Next controlled sequence

1. Complete the local target-guard command above from the actual repository root. Do not interpret a command run from `~` as a repository check.
2. Once the local guard is verified, perform only the agreed read-only Staging preflight: confirm migration history is empty and run H1, H2 and H2b. A missing application schema may cause schema-dependent checks to SKIP; SKIP is not clearance to apply migrations.
3. Complete the dependency-specific checks in the required order: H4 before the batch containing `160800`; H5 immediately after `160800`; H3 before `163900` and again after it; H6a/H6b/H6c after the full chain; P1 after all 48 migrations.
4. Prepare one integrated Staging execution plan covering migration batches A–G, stop-on-first-error behavior, pre/post checks, `create-seller-account` deployment and test, secrets/config dependencies, Auth smoke tests, and all business/sync acceptance cases. The retired `owner-bootstrap` prototype is excluded from routine deployment.
5. Present that integrated plan for explicit approval before any hosted write, migration application, Edge Function deployment, secret change or Auth configuration change.

**Safety boundary remains unchanged:** no Production writes; no copying Production data into Staging; no hosted migration or function deployment without the user's explicit approval of the integrated Staging plan; no Flutter work before backend/Staging acceptance. The user's decision to skip restore rehearsal remains in force.

### 20.12 Seller-profile recovery investigation and RPC/CI preparation (2026-12-10)

**Status:** Read-only Staging investigation and repository review completed for the seller-profile recovery defect. The narrow RPC and regression-test design has been reviewed and decisions are recorded below. **No migration, Edge Function, test, workflow, or application code was changed or deployed in this work period; no CI workflow was run for this proposed fix.** This section supersedes stale Staging statements in 20.11 where the current read-only catalog evidence differs.

#### 20.12.1 Current branch and Staging evidence

- Repository: `maihye7-bit/ATACK_PLUS`.
- Branch: `feature/phase-2b-sync-diagnostics`.
- Branch head inspected before this documentation update: `0813c7de0fdfe7e0b64551e37bc6520bab2ecd3f`.
- Staging project: `ATACK-PLUS-STAGING`, ref `nrplwdgokhwftysjwzdh`.
- Production ref `nstfwjvvdpzppkpnatfj` was not queried or modified in this investigation.
- Read-only query of `supabase_migrations.schema_migrations` returned **48 rows**, with recorded version values from `20261210122804` through `20261210123408`. These are the values returned by the hosted migration-history table; do not assume they are identical to the repository's 48 SQL filename versions without a separate mapping check.
- Read-only catalog query found **66 public tables** on Staging. This supersedes the earlier 20.10/20.11 snapshot that described the Staging application schema/history as empty. The prior statement is historical, not the current Staging state.
- Read-only privilege checks reconfirmed:
  - `service_role` has no effective `SELECT` on `public.users`.
  - It has `SELECT`, `INSERT`, and `UPDATE` on `public.seller_provisioning_requests`, but not `DELETE`.
  - It can execute `attach_seller_auth_identity(uuid,uuid)`, `complete_seller_provisioning(uuid,uuid)`, and `seller_provisioning_state(uuid)`.
  - It cannot execute `reserve_seller_provisioning(...)` or `create_store_user_profile(...)`; those are not service-role operations.
  - Earlier read-only catalog inspection recorded `service_role.rolbypassrls = true`; this does not grant missing table privileges and does not justify granting it direct access to `users`.
- These were catalog/metadata reads only. No hosted DDL, DML, migration, Auth-user creation, Edge Function deployment, secret change, or configuration change was performed.

#### 20.12.2 Seller provisioning fallback defect

The current repository version of `supabase/functions/create-seller-account/index.ts` was inspected. Its recovery path currently calls `create_store_user_profile` using the authenticated owner client. If that RPC does not return a profile ID, the fallback directly queries:

```typescript
serviceClient
  .from("users")
  .select("id, store_id, auth_user_id, phone_normalized")
  .eq("auth_user_id", authUserId)
  .eq("store_id", reservation.store_id)
  .maybeSingle();
```

This fallback is incompatible with the verified Staging grants: `service_role` has no `SELECT` on `public.users`. The fallback therefore cannot be relied upon to recover an already-created seller profile under the current least-privilege model. No direct `SELECT` grant on `users` is recommended.

The existing reservation table `public.seller_provisioning_requests` was inspected. It contains `store_id`, `phone_normalized`, `auth_user_id`, `app_user_id`, `status`, and the other provisioning identity/idempotency fields. The Edge Function's `Reservation` type includes `phone_normalized`; the reservation RPC returns it.

#### 20.12.3 Actual provisioning function signatures

The six relevant function names were queried against Staging's `pg_proc` catalog. The five existing functions each had exactly one overload:

| Function | Verified identity arguments | Effective intended caller |
|---|---|---|
| `reserve_seller_provisioning` | `(uuid, text, text, text, text, text, text)` | `authenticated` owner |
| `create_store_user_profile` | `(uuid, text, text, text, text, text)` | `authenticated` owner |
| `attach_seller_auth_identity` | `(uuid, uuid)` | `service_role` |
| `complete_seller_provisioning` | `(uuid, uuid)` | `service_role` |
| `seller_provisioning_state` | `(uuid)` | `service_role` |
| `lookup_seller_profile_by_auth` | Not present | Proposed new RPC; not deployed |

The repository migration `20261202162300_seller_provisioning.sql` confirms the first, third, fourth and fifth definitions and grants. `create_store_user_profile` is defined in `20261202162100_phase3_user_account_security.sql` with six arguments. Migration `20261202164000_business_rpc_device_binding.sql` was inspected and does not add overloads to these seller-provisioning functions; its device-bound overloads concern sale invoice/return RPCs. The H6b regression must use the verified signatures above and add the new lookup signature only when its migration is introduced.

#### 20.12.4 Proposed least-privilege recovery RPC (design only)

The selected design is a separate migration and a narrow `SECURITY DEFINER` function, provisionally named `public.lookup_seller_profile_by_auth`:

- Inputs: `p_store_id UUID`, `p_auth_user_id UUID`, in that order.
- Return only `id UUID`, `store_id UUID`, `auth_user_id UUID`, and `phone_normalized TEXT`; do not return a whole `users` row or use `SETOF users`.
- Set the function owner explicitly to `postgres`; verify `proowner`.
- Use a fixed hardened search path and `STABLE`.
- Revoke execution from `PUBLIC`, `anon`, and `authenticated`; grant execution only to `service_role`.
- Do not grant `service_role` direct table or sequence privileges on `users`.
- Do not add an `is_active` filter, because the existing fallback query did not have one.
- Keep this migration independent from the separate Migration 49 privilege-hardening proposal.

The proposed Edge Function change is to replace the direct table query with `serviceClient.rpc("lookup_seller_profile_by_auth", ...)`, then use the first returned row or `null`. The existing phone comparison against `reservation.phone_normalized` is retained: the column exists in the reservation table and is returned by the reservation RPC; retaining the comparison preserves the current recovery validation and matches the profile validation performed by `complete_seller_provisioning`.

**Security design decision:** do not add an `auth.role()` check inside this new RPC. The exclusive `EXECUTE` ACL is the access boundary. Such a check would couple the function to the PostgREST JWT claim GUC and could reject a legitimate service-role invocation over a non-PostgREST connection. This decision applies only to the new lookup RPC; it does not authorize changing the existing `auth.role()` checks in the current provisioning RPCs.

#### 20.12.5 Phone-normalization trigger and regression-test correction

Migration `20261202162200_phone_identity_global_uniqueness.sql` was inspected. Its `trg_users_phone_normalized` trigger invokes `public.normalize_phone_e164(NEW.phone)` and assigns the result to `NEW.phone_normalized`. The normalizer removes common visual separators, canonicalizes supported international/national input, and rejects invalid values. Therefore a regression must not hard-code an assumed stored representation such as `'+213555000001'`.

The corrected test design is to:
1. Insert a valid `phone` value and allow the trigger to derive `phone_normalized`.
2. While still running as the privileged test role, capture the actual stored `phone_normalized` value for the fixture.
3. Switch to `service_role` for the behavioral RPC call and compare the RPC result with the captured value.
4. Restore the role and roll back the fixture transaction.

If role switching within the test block proves unsuitable in the CI PostgreSQL context, store the captured value in a session-local temporary table and read it during the service-role portion. The test must not grant service-role direct access to `users` merely to read its expected value.

#### 20.12.6 CI and test integration review

- `tests/apply-migrations.sh` discovers canonical migration files through a sorted shell glob and applies each with `psql -v ON_ERROR_STOP=1`; it also has existing explicit migration-order hooks for the warehouse fixture and FK preflight.
- `.github/workflows/sql-migrations-smoke.yml` already runs the complete security catalog regression. The seller-profile lookup regression should be added as a separate test step after migrations and the relevant security catalog checks, with `ON_ERROR_STOP=1`.
- The regression is an RPC/privilege/fixture test. It must not be described as an end-to-end Supabase Auth Admin API or Edge Function integration test.
- Required assertions include owner/SECURITY DEFINER, fixed search path, exact return columns, service-role-only execution, no `PUBLIC`/anon/authenticated execution, no service-role `SELECT` on `users`, no new direct table/sequence grants, returned profile identity and trigger-derived phone, and store isolation without inserting a second profile for the same `auth_user_id` (which is globally unique).
- The CI workflow and test files were inspected but **not modified**. No CI run for this proposed RPC has been performed.

#### 20.12.7 Separate Migration 49 review boundary

Migration 49 remains a draft proposal, not an applied migration and not a new repository migration in this work period. Its reviewed scope concerns the privilege surface for `TRUNCATE`, `REFERENCES`, `TRIGGER`, and version-dependent `MAINTAIN` privileges for `anon`/`authenticated`, with preservation of the required authenticated read paths and catalog assertions. The nine application functions identified as lacking a low-risk `search_path` were deliberately excluded from that draft's scope rather than being silently altered.

The seller-profile lookup RPC is a separate, narrow fix and must not be conflated with Migration 49. Any change to service-role grants, function ownership, or existing provisioning functions beyond the lookup RPC requires a separate explicit review.

#### 20.12.8 Updated status and remaining work

| Item | Status at this update |
|---|---|
| Staging migration-history catalog | **READ-ONLY CHECK: 48 rows**; map recorded versions to repository filenames separately |
| Staging public tables | **READ-ONLY CHECK: 66 tables** |
| Service-role direct SELECT on `users` | **ABSENT — confirmed** |
| Existing seller-provisioning signatures | **CONFIRMED — five functions, one overload each** |
| `create_store_user_profile` definition and six-argument signature | **CONFIRMED IN REPOSITORY** |
| Direct-`users` fallback incompatibility | **CONFIRMED** |
| Narrow lookup RPC design | **REVIEWED; NOT IMPLEMENTED** |
| Phone trigger behavior | **CONFIRMED IN MIGRATION SOURCE** |
| H6b signature inventory | **CONFIRMED for existing functions** |
| Migration 49 | **DRAFT / NOT APPLIED** |
| Lookup RPC migration and regression SQL | **NOT CREATED/COMMITTED** |
| Edge Function update | **NOT CHANGED** |
| Workflow update | **NOT CHANGED** |
| CI for this proposed fix | **NOT RUN** |
| Staging DDL/DML/Auth/Edge Function changes in this work period | **NONE** |
| Production changes | **NONE** |
| Historical `process_sale_return` journal imbalance (debit 7.0000 / credit 2.0000) | **OPEN / BLOCKING until exact regression passes** |
| Hosted two-device sync acceptance | **NOT RUN** |
| Flutter Android/Windows implementation | **SOURCE PRESENT on the reviewed work branch; runtime acceptance OPEN / NOT RUN** |

#### 20.12.9 Next controlled sequence

1. Finalize the standalone lookup RPC migration and its transactional regression test using the verified signatures and trigger-derived phone assertion.
2. Review the complete Edge Function diff, replacing only the incompatible direct-`users` fallback and preserving the established phone-match behavior.
3. Add the separate regression step to the existing disposable PostgreSQL CI workflow; do not alter the general migration runner unless a concrete ordering dependency is demonstrated.
4. Validate the SQL and test on disposable CI PostgreSQL, and inspect the actual CI result. Do not mark the package PASS before a successful run.
5. Present the verified package and its test evidence for review before any hosted Staging application, Edge Function deployment, secret/config change, or Auth change.

**Safety boundary:** This documentation update does not authorize Migration 49, the lookup RPC migration, or the Edge Function to be applied/deployed. No Production access or writes; no implicit hosted target; no restore rehearsal; and no Flutter work before backend/Staging acceptance. The next step remains code/test preparation and disposable-CI verification only.


### 20.13 Current branch CI and managed-Staging read-only preflight (2026-12-10)

**Scope:** documentation of verified evidence only. This update performs no database, Auth, Edge Function, secret, configuration, deployment, merge, or Production changes.

#### 20.13.1 Repository head and disposable-CI evidence

Reviewed branch: `ci/seller-profile-lookup-pg16`  
Reviewed commit: `b82908b505e1388e8f3d4898000e9ae4cf7018b9`

All three workflows associated with this commit completed with conclusion `success`:

| Workflow | Run ID | Result | What it establishes |
|---|---:|---|---|
| SQL migration smoke test | 48633129165 | PASS | Disposable PostgreSQL migration/regression suite, including the return-settlement integrity regression. |
| Supabase Auth integration smoke test | 48633129442 | PASS | Disposable local Supabase Auth/PostgREST integration, including seller provisioning/recovery and D3.2 sync regression. |
| Seller profile lookup RPC — PostgreSQL 16 | 48633129392 | PASS | RPC migration/regression on PostgreSQL 16 and local Auth/Edge Function recovery E2E job. |

The SQL workflow log reported: `PASS: exact return allocations, relative and cumulative stock, stock routing, inventory legs, owner liability and replay`. These are CI results only; they do not prove hosted Staging behavior or real Android/Windows/two-device client acceptance.

#### 20.13.2 Managed Staging migration and seller-recovery state (read-only)

Target inspected: `ATACK-PLUS-STAGING` (`nrplwdgokhwftysjwzdh`). No Production target was queried or modified.

- Staging migration history contains **48 applied migrations**. The reviewed repository branch contains **49 migration files**.
- The only repository migration not present in Staging's applied migration list is `20261210140000_seller_profile_lookup_rpc`. The other 48 migration names correspond to the applied history; hosted version timestamps are recorded separately and must not be mistaken for repository filename prefixes.
- A catalog query returned no row for `public.lookup_seller_profile_by_auth`; the lookup RPC is therefore **not deployed to Staging**.
- `has_table_privilege('service_role','public.users','SELECT')` returned false. This is the intended least-privilege boundary; do not solve the missing RPC by granting direct table access.
- The Staging Edge Function listing returned an empty function list. The required seller-provisioning Edge Function is not evidenced as deployed in this project.

**Consequence:** the seller-profile recovery package is CI-verified on the disposable/local environments, but the corresponding hosted Staging migration and Edge Function acceptance remain open. No migration or function was applied/deployed in this preflight.

#### 20.13.3 Supabase security-linter findings — triage required, not automatic defects

The current Staging security issue report completed and returned these warning/info groups:

| Linter check | Count | Interpretation at this stage |
|---|---:|---|
| Authenticated role can execute SECURITY DEFINER functions | 49 | Requires per-function review of purpose, body, caller checks, effective ACLs and exposed API intent. The count alone does not prove an authorization vulnerability. |
| Function search_path mutable | 9 | Requires definition/ownership/dependency review and a safe hardening plan. Do not mass-edit functions based only on the linter label. |
| RLS enabled with no direct policies | 5 | Tables: `device_credentials`, `sale_discount_approvals`, `seller_provisioning_requests`, `stock_ledger_store_baselines`, `sync_delivery_pages`. Verify table grants and intended RPC-only access before classifying. |

The linter reported the security check as complete. The findings have not yet been individually validated against function bodies, grants, table privileges, and intended access paths. They remain **OPEN / NEEDS TRIAGE**, not confirmed exploitable defects and not cleared findings.

#### 20.13.4 Revised acceptance matrix

| Gate | Current evidence | Status |
|---|---|---|
| Disposable SQL migration/regression CI | Run 48633129165 success | **PASS** |
| Disposable real Auth/PostgREST integration | Run 48633129442 success | **PASS** |
| PostgreSQL 16 seller lookup RPC and local recovery E2E | Run 48633129392 success | **PASS** |
| Managed Staging migration parity | 48 applied / 49 repository; seller lookup migration absent | **OPEN** |
| Hosted seller lookup RPC | Catalog lookup returned no function | **OPEN** |
| Hosted seller-provisioning Edge Function | Staging function list empty | **OPEN** |
| Staging security review | 49 / 9 / 5 linter findings need individual triage | **OPEN** |
| Hosted RLS/PostgREST business acceptance | Not executed in this read-only preflight | **OPEN** |
| Legacy-data preflight and relationship-matrix sign-off | No new execution evidence in this update | **OPEN** |
| Real two-device/offline client acceptance | Not executed; Flutter source exists, but multi-device runtime acceptance is not evidenced | **OPEN / NOT RUN** |
| Restore rehearsal | Explicitly skipped by the user; do not schedule or re-propose | **SKIPPED BY DECISION** |
| Flutter Android/Windows implementation | Source exists on the reviewed work branch; client runtime acceptance remains outside the completed backend CI evidence | **OPEN** |
| Production deployment | No authorization and no action taken | **PROHIBITED** |

#### 20.13.5 Next controlled sequence

1. Complete a targeted, read-only review of the 49 SECURITY DEFINER warnings, nine mutable-search-path functions, and five policy-free RLS tables. Review effective grants and function bodies; do not make blanket changes.
2. Prepare one integrated Staging execution plan covering the missing lookup migration, the seller-provisioning Edge Function, security findings that are confirmed actionable, and the exact post-deployment acceptance queries/tests.
3. Present that plan for explicit approval before any Staging migration, Edge Function deployment, Auth/config/secret change, or persistent write.
4. Keep Production untouched. Do not start Flutter until the approved backend/Staging acceptance gates are closed.

**Documentation rule:** every subsequent code repair must append its exact files/migration, rationale, regression coverage, CI run IDs/results, and remaining deployment boundary to this living tracker before the repair stage is reported closed.


### 20.14 Read-only security-linter triage and privilege-path review (2026-12-10)

**Environment:** managed Staging `nrplwdgokhwftysjwzdh`; catalog and privilege queries only. No writes or policy/function changes.

#### 20.14.1 The 49 authenticated-executable SECURITY DEFINER functions

Catalog checks established all of the following for the 49 functions counted by the Staging linter:

- All 49 are owned by `postgres`.
- All 49 have a function-level `search_path` setting.
- All 49 are executable by `authenticated`.
- **Zero** of the 49 are executable by `anon`.
- **Zero** of the 49 have an explicit/default PUBLIC EXECUTE path according to the effective ACL check.

This is materially narrower than the linter title suggests: these are authenticated RPC entry points, not anonymous/publicly executable functions. The count alone is not proof of a vulnerability. It remains necessary to validate the authorization path and intended exposure of each entry point.

A body-marker scan found direct `auth.uid()` references in 23 functions, `has_store_permission` in 17, `current_user_store_id` in 17, and device-token references in 18 (categories overlap). Ten functions had none of those four literal markers. Inspection of those ten showed delegation to the internal `_claim_business_operation` guard, either directly or through a pre-accounting/base function. The guard:

- rejects calls when `auth.uid()` is NULL;
- resolves an active application user by both `auth_user_id = auth.uid()` and the supplied `store_id`;
- rejects users not belonging to that store;
- checks the operation-specific permission using `has_store_permission`;
- is owned by `postgres` and has EXECUTE only for `postgres`, not `authenticated`.

Examples verified in the inspected definitions include customer/supplier payments, expenses/revenue, purchase creation/amendment/receipt/return/closure, and anonymous-return settlement. Purchase creation delegates through `process_purchase_pre_accounting` to `process_purchase_base`, which calls the guard with `purchases.write`.

**Assessment:** no direct ACL exposure to `anon`/PUBLIC was found in this group, and the ten no-marker cases have an internal authorization call chain. This is a static triage result, not a substitute for negative real-JWT tests for each permission-sensitive operation, store boundary and owner/seller role.

#### 20.14.2 The nine mutable-search-path functions

All nine reported functions are `SECURITY INVOKER`, owned by `postgres`, and have ACL `{postgres=X/postgres}`; effective EXECUTE checks for `anon`, `authenticated`, and `service_role` were false. Five are attached as triggers:

- `trg_stock_last_updated_fn` on `stock`;
- `update_updated_at_column` on 14 tables;
- `validate_payment_allocations` on `payment_allocations`;
- `validate_purchase_return_same_store` on `purchase_returns`;
- `validate_supplier_payment_allocations` on `supplier_payments`.

The other four (`check_and_mark_processed`, `check_idempotency_and_process`, `log_change`, `process_outbox_entry`) are owner-executable internal helpers and are not directly callable by application roles. Trigger execution does not require the caller to hold EXECUTE on the trigger function, so the absence of direct RPC EXECUTE does not remove the need to review trigger function name resolution.

**Assessment:** these are not directly exposed RPCs and none is SECURITY DEFINER. However, the trigger functions that reference unqualified relations and the internal helpers with ambient name resolution should receive a bounded hardening change: explicit safe `search_path` (with `pg_catalog` first and only required schemas) and/or fully qualified object names, with trigger and business-operation regression tests. Do not mass-edit without reviewing dependencies and extension usage. This is a hardening item, not a confirmed exploit from the current evidence.

#### 20.14.3 The five RLS-enabled tables without direct policies

All five have RLS enabled and no direct policies. The full privilege check returned no direct SELECT/INSERT/UPDATE/DELETE privileges for either `anon` or `authenticated` on any of the five. `service_role` has SELECT, INSERT and UPDATE on `seller_provisioning_requests` only; it has none of those four privileges on the other four tables. No service-role DELETE grant was found on these tables.

| Table | Current classification |
|---|---|
| `device_credentials` | Internal/RPC-only candidate; no direct app-role or service-role table privileges in the checked set. |
| `sale_discount_approvals` | Internal/RPC-only candidate; no direct app-role or service-role table privileges in the checked set. |
| `seller_provisioning_requests` | Edge/service-role workflow table; service_role SELECT/INSERT/UPDATE only, no direct authenticated/anon access. |
| `stock_ledger_store_baselines` | Internal/RPC-only candidate; no direct app-role or service-role table privileges in the checked set. |
| `sync_delivery_pages` | Internal/RPC-only candidate; no direct app-role or service-role table privileges in the checked set. |

**Assessment:** the no-policy linter finding is consistent with an intentionally closed direct-table surface. Confirm each table's expected RPC/Edge Function access path and retain the absence of direct client grants. Do not add broad RLS policies merely to silence the linter.

#### 20.14.4 Security disposition and remaining work

| Finding group | Disposition |
|---|---|
| 49 authenticated-executable SECURITY DEFINER functions | **TRIAGED; no PUBLIC/anon EXECUTE exposure found.** Complete negative real-JWT permission/store-isolation regression coverage before clearing the security gate. |
| 9 mutable-search-path functions | **HARDENING REQUIRED; no direct app-role EXECUTE.** Prepare a narrow migration and trigger/helper regression plan. |
| 5 RLS-enabled tables without policies | **DIRECT TABLE ACCESS CLOSED for checked roles.** Verify intended RPC/Edge call paths; do not add blanket policies. |
| Hosted security acceptance | **OPEN** until the targeted tests and any approved hardening are executed against Staging. |

The findings do not authorize a Staging write. The next proposal should combine the narrow nine-function search-path hardening and its tests with the remaining seller-lookup migration/Edge Function acceptance plan only if their dependencies and review scope are explicit. Obtain one approval for the complete Staging change package before execution.


### 20.15 CI execution-scope verification from completed job logs (2026-12-10)

The three successful run summaries were checked against their actual job steps and selected job-log assertions. This records what the passing workflows really executed, rather than relying on workflow names alone.

#### 20.15.1 Real Supabase Auth/PostgREST workflow — run 48633129442

The workflow started a disposable local Supabase stack and the real `create-seller-account` Edge Function. Its logs explicitly record these real-JWT checks:

- owner/seller role boundaries and isolation across two stores;
- owner-only user-profile creation and seller denial;
- business RPC permission boundaries and a successful seller sale;
- Push/Outbox enqueue and apply;
- owner-controlled purchasing, inventory, returns and accounting;
- D-054/D-055 purchase amendment and remaining-quantity closure;
- seller-specific customer payment, ledger and allocation visibility;
- denial of owner direct writes to protected accounting tables;
- owner/seller PostgREST read boundaries and seller discount approval controls;
- manual owner/seller provisioning, idempotent replay, global phone uniqueness, seller authorization denial and device registration;
- existing seller-profile recovery through `lookup_seller_profile_by_auth`, proving one linked profile and no direct `users` table access;
- D3.2 Pull filtering, device credentials, delivery ACK, Tombstones and inventory-count lifecycle/authorization;
- seller sale replay, payload mismatch rejection, balanced journal, payment/allocation/debt, stock and owner visibility.

The job emitted PASS assertions for the combined owner/seller model and the separate provisioning, seller recovery, Pull/ACK and seller-sale replay scenarios.

#### 20.15.2 SQL migration workflow — run 48633129165

The job completed the canonical migration chain and the listed regression steps, including Phase 1 same-store and concurrency checks; Phase 2 business RPC, receiving/returns and FK/cascade checks; Phase 3 security, audit, accounting, role/device, inventory, negative-stock, transfer and return-settlement checks; Stage 6 safe and concurrent conflict resolution; D3.2 Push/Outbox, Pull RBAC, device credentials, tombstone delivery, ACK, pagination and concurrency; and Stage 7 owner/seller security and pricing.

The exact return-settlement integrity test emitted:

`PASS: exact return allocations, relative and cumulative stock, stock routing, inventory legs, owner liability and replay`.

The complete security catalog regression emitted PASS for all 66 public tables having RLS, no anon table writes, protected tables being read-only to authenticated, and SECURITY DEFINER functions having safe search_path with no PUBLIC/anon EXECUTE. The H6b seller-provisioning EXECUTE contract also passed.

#### 20.15.3 PostgreSQL 16 seller lookup workflow — run 48633129392

The PG16 job applied the canonical migration chain, ran the complete security catalog regression including H6b, and passed the seller lookup RPC behavioral/privilege regression. Its second disposable local Supabase job ran the real Auth and Edge Function recovery E2E scenario.

#### 20.15.4 What this evidence does and does not close

**Closed by current CI:** the automated regression steps listed above, including representative real-JWT owner/seller, store-isolation, business-permission, device, sync and seller-provisioning scenarios; the seller lookup RPC's local/PG16 behavioral and ACL contract; and the historical return-settlement integrity regression.

**Not closed by these runs:** hosted Staging migration/application/deployment, a complete per-function negative authorization matrix for every SECURITY DEFINER RPC, real production-device SQLite/Flutter behavior, real two-device offline operation, Staging legacy-data preflight, or Production acceptance. The local Auth tests do not turn the hosted Staging project into an accepted release environment.

The existing CI evidence should be reused; do not rerun or reopen passing areas without a changed code path, changed test, or new failure evidence.


### 20.16 Seller-provisioning Staging deployment prerequisites (source review only, 2026-12-10)

Reviewed source files on `ci/seller-profile-lookup-pg16`:

| File | Reviewed blob SHA | Purpose |
|---|---|---|
| `supabase/functions/create-seller-account/index.ts` | `bd93791d2c1360596442b990d7cb4066b5a28828` | Seller-provisioning Edge Function with narrow lookup-RPC fallback. |
| `supabase/migrations/20261210140000_seller_profile_lookup_rpc.sql` | `6411134f88b7ee1f12baa0324a29e2413942be99` | Service-role-only lookup RPC and no direct `users` table grant. |
| `tests/phase3-seller-profile-lookup-rpc-regression.sql` | `90fcc1c5dceedf06e85de708df782727c0f0b19d` | PostgreSQL RPC behavior/ACL regression. |
| `tests/seller-provisioning-e2e.sh` | `f478902b9d8861b6f73e810aecbf84149ae1e2bc` | Real Auth/PostgREST/Edge Function existing-profile recovery E2E. |
| `supabase/config.toml` | `5452703fd7772e026845ac680a498102223bd468` | `create-seller-account` has `verify_jwt = true`. |

The Edge Function requires runtime values `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, and the custom secret `SELLER_TEMP_PASSWORD_SECRET`. The custom secret must be at least 32 characters; otherwise the function returns `503 seller_provisioning_unavailable`. The three Supabase runtime values are read from the Edge runtime environment. The custom secret's current Staging presence/value was not inspected and must never be printed; verify presence securely as part of the approved deployment procedure.

The function requires a valid bearer JWT, validates the API key against the anon key, and confirms the caller through Auth `getUser`. Keep `verify_jwt = true`; do not weaken JWT verification. The migration must be applied before deploying the Edge Function version that calls `lookup_seller_profile_by_auth`.

**No deployment was performed.** The Staging Edge Function list was empty, and the migration remains unapplied there. These source prerequisites are ready for an integrated, explicitly approved Staging execution plan; they are not authorization to set secrets, apply the migration, or deploy the function.


### 20.17 Approved implementation boundary — nine internal search_path functions (2026-12-10)

**User approval:** explicitly granted to implement only on `ci/seller-profile-lookup-pg16`, with no merge, no Staging/Production changes, no Edge deployment, no secrets/Auth/config changes, and no Flutter work. The approved scope is the nine mutable-search-path SECURITY INVOKER functions previously triaged in 20.14.2.

#### Exact target signatures

1. `public.check_and_mark_processed(uuid,uuid,text,text,uuid,text)`
2. `public.check_idempotency_and_process(uuid,uuid,text,text,uuid,jsonb)`
3. `public.log_change(uuid,text,uuid,text,jsonb,jsonb)`
4. `public.process_outbox_entry(uuid,text,text)`
5. `public.trg_stock_last_updated_fn()`
6. `public.update_updated_at_column()`
7. `public.validate_payment_allocations()`
8. `public.validate_purchase_return_same_store()`
9. `public.validate_supplier_payment_allocations()`

All nine are SECURITY INVOKER, owned by postgres, with owner-only EXECUTE ACLs; none is directly executable by anon, authenticated, or service_role. Five are attached to existing triggers (one stock, 14 updated_at, one payment-allocation, one purchase-return, one supplier-payment trigger).

#### Approved hardening pattern

Set each function's fixed function-level path to `pg_catalog, extensions, public, pg_temp`, consistent with the existing security-catalog allowlist and the user's instruction. Do not change SECURITY INVOKER/DEFINER status, ownership, ACLs, function bodies, signatures, or trigger definitions. This is a search-path-only hardening migration.

#### Required regression coverage

- Assert all nine exact signatures exist, remain SECURITY INVOKER, remain postgres-owned, have exactly the approved fixed path, and remain non-executable by PUBLIC/anon/authenticated/service_role.
- Assert the expected trigger attachments remain present.
- Assert anon/authenticated cannot CREATE in public (defense-in-depth precondition); use a temporary relation with the same name as a relation referenced by an unqualified internal function and prove the function resolves the intended public relation rather than the temporary shadow. Keep the temporary schema last in the pinned path.
- Exercise the existing idempotency/Outbox, Change Log, payment allocation, purchase-return same-store, supplier-payment and stock/update trigger regression suites unchanged. Preserve existing error messages and permission-denial behavior.
- Add the targeted test to the full SQL smoke workflow after migration application and to the PG16 lookup workflow after its security catalog regression.

#### Execution sequencing

1. Create one additive migration and one focused regression SQL file; update both CI workflows.
2. Inspect the exact diff and verify only these files plus the two living docs changed.
3. Run full SQL migration smoke and PG16 workflow on this branch; inspect logs for the new test and all downstream regressions.
4. Update this tracker and Stage 8 report with exact file/blob/commit references and workflow IDs/results. If any test fails, leave the scope open and repair only within this approved boundary.

No hosted database operation is included in this approval.


### 20.18 Search-path hardening implementation staged for CI verification (2026-12-10)

The approved branch-only implementation has been committed to `ci/seller-profile-lookup-pg16`:

| File | Purpose | Current review state |
|---|---|---|
| `supabase/migrations/20261210150000_internal_function_search_path_hardening.sql` | Pins the nine approved SECURITY INVOKER functions to `pg_catalog, extensions, public, pg_temp`. No bodies, ACLs, owners or triggers are changed. | Created; CI pending |
| `tests/phase3-internal-search-path-regression.sql` | Verifies exact catalog contract, owner-only ACLs, unchanged trigger bindings, app-role CREATE denial on public, temp-shadow resistance, and first/exact-replay/payload-mismatch idempotency behavior. | Created; CI pending |
| `.github/workflows/sql-migrations-smoke.yml` | Runs the new regression after the final Stage 7 security catalog check. | Updated; CI pending |
| `.github/workflows/seller-profile-lookup-pg16.yml` | Runs the new regression after the PG16 security catalog check. | Updated; CI pending |

The focused test creates a same-named temporary `processed_operations` table and verifies the internal helper still writes to `public.processed_operations`, proving that the pinned `pg_temp`-last order resists temporary relation shadowing. It also checks the exact five trigger-function binding groups (stock, 14 updated_at triggers, payment allocation, purchase return, supplier payment).

Commit chain (all on the approved isolated branch): migration `f06ee616522318426bb152e250894c92f7bf4349`; test creation `b45209124aa071d20ee0f3278eb7711f10f41409`; test correction `8eab3d4aa96e9ace26cf1979293dd61edf199bea`; SQL workflow `e357de0b67cb33823a662e092b3c0deb8ba0f1c8`; PG16 workflow `999d696f10c9bb3270ffc82db42cafbfdc9ecd9a`.

Current branch head: `999d696f10c9bb3270ffc82db42cafbfdc9ecd9a`. CI runs triggered on this head: SQL migration smoke `48640004857`; seller lookup PG16 `48640004860`; Supabase Auth integration `48640004877`. Results are pending at this update. Do not mark the repair closed until the new focused test and all existing suites pass.


### 20.19 Search-path hardening CI results and isolated E2E harness failure (2026-12-10)

#### 20.19.1 Passing evidence

| Workflow / job | Run ID | Result | Evidence |
|---|---:|---|---|
| Full SQL migration smoke | 48640004857 | **PASS** | Job `postgres-migrations` completed successfully. Its log includes the new focused test notice: `PASS: nine internal search_path contracts, owner-only ACLs, trigger bindings, public CREATE denial, temp-shadow resistance and idempotency replay`. The job continued through the existing authenticated Push/Outbox and final invariant checks and exited successfully. |
| Seller lookup PG16 — database/migration job | 48640004860 | **PASS** | Canonical migrations applied; complete security catalog regression and new focused search_path regression passed. |
| Seller lookup PG16 — database/migration job (documentation-head rerun) | 48640105873 | **PASS** | Same migration/catalog/focused regression job passed again on the updated branch head. |
| Supabase Auth integration smoke | 48640004877 | **PASS** | Real Auth/PostgREST owner/seller checks passed. The log explicitly confirms real Edge Function existing-profile recovery through `lookup_seller_profile_by_auth`, exactly one linked seller profile and no direct `users` table access; D3.2 Pull/ACK and seller-sale replay checks also passed. |

The targeted test passed twice on PostgreSQL 16 and once in the full SQL workflow. Existing SQL and Auth regression paths also passed without changing their expected business/authorization outcomes.

#### 20.19.2 Separate PG16 local Edge Function E2E harness failure

The overall seller-lookup PG16 workflow runs `48640004860` and `48640105873` are **FAIL** only because their separate `Real local Supabase Auth and Edge Function recovery E2E` job failed after database setup. The failure log shows:

- Supabase CLI 3.4.0 printed `Env name cannot start with SUPABASE_, skipping` for `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` from the local Edge Function env file.
- The Edge Function fallback then returned HTTP 502 with `An invalid response was received from the upstream server` before the existing-profile recovery assertion could complete in that job.
- The same branch's separate full Supabase Auth integration workflow (run `48640004877`) successfully ran the real Edge Function recovery scenario, proving the lookup RPC/fallback path itself works in the other local Supabase harness.

**Classification:** isolated local PG16 workflow harness/runtime configuration issue, not a failing SQL migration or focused search_path regression. Do not change Edge Function source, secrets, Auth config, or hosted projects as part of this nine-function repair. The E2E harness issue remains separately OPEN for a later narrowly scoped workflow repair if approved.

#### 20.19.3 Repair disposition

- The nine-function search_path hardening migration and focused test are **PASS in disposable SQL CI and PG16 database CI**.
- The full SQL migration smoke workflow is **PASS**.
- Real Auth/PostgREST integration, including seller profile recovery, is **PASS**.
- The PG16 workflow as a whole remains **OPEN/FAIL** solely due to its separate local Edge Function env-file harness failure described above.
- No Staging/Production operation, deployment, merge, Edge Function source edit, secret change, Auth/config change, or Flutter work occurred.

Do not mark the complete Staging acceptance gate closed based on these local CI results. Retain the separate PG16 E2E harness issue and all hosted Staging acceptance items as open.

### 20.20 Explicit EXECUTE-denial runtime regression added (2026-12-10)

A review against the user's non-regression requirement found that the focused search_path test checked effective ACLs through catalog predicates, but did not yet exercise PostgreSQL's actual EXECUTE-denial path. The focused test was therefore extended on the same isolated branch.

- After the catalog, trigger-binding, temp-shadow and idempotency checks, the test switches to authenticated and attempts direct invocation of each of the nine internal functions.
- Each invocation must fail with SQLSTATE 42501 and the stable PostgreSQL message permission denied for function <function_name>. A successful invocation or a different denial message fails the regression.
- The existing catalog checks continue to assert no EXECUTE for anon, authenticated, service_role or PUBLIC; the new runtime check specifically exercises authenticated. No grants or function definitions are changed.
- The test remains inside its enclosing transaction and rolls back its fixtures.
- Test-file update commit: 775f1221d88a6b590d8ca12068803a7ffd906756.
- Full SQL smoke, PG16 database workflow and Auth integration were triggered on this commit. At the time of this update, their runs were still in progress: SQL 48641634870, PG16 48641634901, Auth 48641635028.

**Status:** runtime denial assertion added; CI result pending. Do not close this test extension until the focused regression and all three workflows complete successfully. The separate PG16 local Edge Function E2E harness issue described in 20.19 remains outside this repair and must not be conflated with the database regression.

### 20.21 Runtime EXECUTE-denial test — first CI evidence (2026-12-10)

On commit 775f1221d88a6b590d8ca12068803a7ffd906756, the PG16 workflow database/migration job completed successfully. This job applied the full migration chain, passed the complete security catalog regression, passed the expanded internal-function search_path regression (including all nine real authenticated EXECUTE-denial assertions), and passed the seller lookup RPC regression.

At the time of this update, the separate PG16 local Auth/Edge Function E2E job, full SQL migration smoke workflow and Auth integration workflow were still running. The nine-function repair is therefore **PG16 database-job PASS; full CI bundle pending**. Do not infer Staging acceptance or hosted deployment readiness from this result.

### 20.22 Final CI result — nine-function search_path hardening regression (2026-12-10)

All three workflows triggered for the expanded regression completed successfully:

- SQL Migration Smoke run 48641634870: SUCCESS. The full canonical migration chain and the complete SQL regression suite passed, including the complete security catalog checks, the internal-function search_path regression, the real two-session Outbox deadlock regression, authenticated Push/Outbox regression, and global sales-return allocation invariant.
- Seller Profile Lookup / PostgreSQL 16 run 48641634901: both jobs SUCCESS. The database job passed the full migration chain, security catalog regression, expanded nine-function search_path regression and seller lookup RPC behavior/privilege regression. The separate disposable local Supabase Auth/Edge Function E2E job also passed, including the seller provisioning function and recovery scenario.
- Supabase Auth integration run 48641635028: SUCCESS. The production-target guard, local Auth/PostgREST integration, phone identity regression, owner/seller provisioning, existing-profile recovery E2E, D3.2 Auth/PostgREST sync regression and seller-sale financial idempotency smoke all passed.

The added direct-call denial assertions passed: authenticated cannot execute any of the nine internal functions and PostgreSQL returns the expected permission-denied message. Existing search_path, ACL, trigger-binding, temporary-shadow resistance and idempotency assertions also passed.

**Disposition:** the nine-function search_path hardening test package is CI-closed on the isolated branch. This does not constitute hosted Staging acceptance, deployment approval, Production validation, or real Flutter/two-device acceptance. No hosted database, Edge Function, secrets, Auth settings, primary branch, merge or PR were changed as part of this test monitoring.


### 20.23 Managed Staging acceptance preflight and unified execution plan (read-only, 2026-12-10)

#### Verified target and migration parity

- Target: `ATACK-PLUS-STAGING`, project ref `nrplwdgokhwftysjwzdh`, region `eu-west-1`, status `ACTIVE_HEALTHY`, PostgreSQL 17.12.
- Reviewed source branch: `ci/seller-profile-lookup-pg16`, head `7e173d324895418cc43a2e8fb90925f8b031d46b`.
- Repository contains 50 SQL migration files. Staging has 48 applied migrations. The only two unapplied migrations, in order, are:
  1. `20261210140000_seller_profile_lookup_rpc.sql`
  2. `20261210150000_internal_function_search_path_hardening.sql`
- Read-only catalog check confirms `public.lookup_seller_profile_by_auth(uuid,uuid)` is absent. It also confirms `service_role` has no direct SELECT/INSERT/UPDATE privilege on `public.users`; preserve this least-privilege boundary. The first migration creates the narrow SECURITY DEFINER lookup RPC and explicitly revokes all direct `service_role` table privileges. The second hardens the nine approved internal functions.
- Staging has 0 stores, 0 application users, 0 user-role rows and 0 seller-provisioning request rows. This provides an empty staging data baseline, but any acceptance fixtures still require an explicitly approved hosted write window.
- Staging currently lists zero deployed Edge Functions. The repository contains `create-seller-account` and a retired `owner-bootstrap` prototype. Only `create-seller-account` is in the deployment scope; keep `verify_jwt = true`. The first owner remains a manual provisioning boundary; do not deploy the retired bootstrap prototype.
- The seller function source requires the platform-provided `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY` and custom `SELLER_TEMP_PASSWORD_SECRET` (minimum 32 characters). Secret values were not inspected and no secret was changed. Verify required custom-secret presence through the authorized dashboard/deployment preflight without exposing its value.
- The seller provisioning source passes role key `cashier` to the profile RPC. The owner/seller consolidation migration explicitly documents `cashier` as the retained technical identifier for the seller role; it is not a third cashier business role.

#### Current Staging advisor triage

- 49 authenticated-executable SECURITY DEFINER findings remain in the linter. Prior static review found the intended permission-guard pattern and no anon/PUBLIC EXECUTE; do not blanket-revoke or convert these functions. Hosted real-JWT positive and negative tests remain required.
- Nine mutable-search-path findings correspond to the internal functions addressed by the pending second migration. They remain present on Staging until that migration is applied and verified.
- Performance findings: 11 auth/RLS initplan notices, 3 duplicate-index notices and 34 multiple-permissive-policy notices. Track these as performance cleanup candidates; do not perform broad policy/index changes during this acceptance window without separate evidence and approval.
- No direct-policy changes should be made merely to silence linter notices. Preserve intentionally closed RPC-only tables and the existing role/store policy model.

#### Unified Staging acceptance execution sequence — NOT YET AUTHORIZED

**Gate S0 — immutable preflight**
- Reconfirm exact project ref/name/status and PostgreSQL version immediately before any write.
- Reconfirm branch head and migration file hashes; require exactly the two migrations above to be pending.
- Verify the Production ref guard and ensure all CLI/MCP commands explicitly target `nrplwdgokhwftysjwzdh`.
- Confirm a current Staging backup/snapshot is available according to the project's existing backup facilities. The user has skipped restore rehearsal; do not schedule or perform a restore rehearsal.
- Confirm the custom secret exists without reading or printing its value. Never expose the service-role key or temporary-password secret.

**Gate S1 — ordered database migrations**
- Apply migration `20261210140000_seller_profile_lookup_rpc.sql` first.
- Verify the lookup RPC is postgres-owned, SECURITY DEFINER, fixed-search-path, exact four-column return shape, EXECUTE only for `service_role`, and not executable by PUBLIC/anon/authenticated.
- Verify `service_role` has no direct table privileges on `public.users`.
- Apply migration `20261210150000_internal_function_search_path_hardening.sql` second.
- Verify all nine functions have exactly `pg_catalog, extensions, public, pg_temp`, remain SECURITY INVOKER/postgres-owned with unchanged ACLs and trigger bindings, and reject direct authenticated EXECUTE with SQLSTATE 42501.
- Stop immediately on any migration or verification mismatch; do not improvise SQL or continue to function deployment.

**Gate S2 — seller Edge Function deployment**
- Deploy only `create-seller-account` from the reviewed branch source and its relative dependency file.
- Keep JWT verification enabled. Confirm required runtime variables are present without disclosing secret values.
- Confirm the function is listed as deployed and inspect its non-secret deployment metadata.
- Do not deploy `owner-bootstrap`; manual first-owner provisioning remains the approved boundary.

**Gate S3 — real hosted Auth/JWT acceptance**
- Use dedicated staging-only test identities and an isolated test store; no production identities or data.
- Verify unauthenticated, malformed-token and non-owner callers are rejected; owner can provision a seller; seller cannot provision another seller or grant owner privileges.
- Verify valid request shape, invalid phone/name, unsupported method/content type, duplicate phone, idempotency-key replay and mismatched replay behavior.
- Verify recovery after partial provisioning produces exactly one Auth identity and one linked application seller profile, with no duplicate records.
- Verify the Edge Function's lookup fallback succeeds through `lookup_seller_profile_by_auth` and never needs direct `service_role` access to `public.users`.
- Verify the returned temporary credential is delivered only to the authorized owner response and is not written to logs. Do not print credentials in test logs.

**Gate S4 — hosted authorization, isolation and business smoke**
- Run owner and seller requests with real Staging JWTs, not service-role tokens, for authorization assertions.
- Verify same-store isolation and cross-store denial using two isolated test stores.
- Verify seller can perform only approved seller operations (own sales and permitted customer payments) and cannot access owner-only purchases, supplier operations, inventory controls, accounting writes, role management or another seller's financial records.
- Verify owner-only operations remain available to owner and forbidden to seller, including purchasing, receiving, stock adjustments, returns, expenses and protected accounting paths.
- Verify no Last Write Wins behavior is introduced for money or inventory; verify idempotent replay and exact financial/stock invariants for the tested flows.
- Verify sync device binding, Pull/ACK/tombstone delivery and outbox replay only if staging fixtures and device tokens can be isolated without touching non-test data.

**Gate S5 — closeout**
- Capture migration ledger, RPC catalog/ACL results, Edge Function deployment metadata, sanitized request/response outcomes, test identities (non-secret identifiers only), and advisor deltas.
- Confirm no unexpected Auth users, stores, provisioning requests, journals or stock movements remain outside the tagged test fixture.
- Update this plan and the Stage 8 report with exact evidence and results. Mark each gate PASS only when its corresponding hosted test actually ran.

#### Authorization boundary and current disposition

This addendum records read-only preparation only. No Staging migrations, Edge Function deployments, secret/Auth/config changes, test-data writes, merges, PRs or Production operations were performed. S0–S5 remain OPEN/PENDING. A separate explicit approval is required before S1–S4 hosted writes/deployment. Restore rehearsal remains skipped by user direction; Flutter and real-device acceptance remain deferred.


### Managed Staging S1 execution result (2026-12-10)

**S0 evidence:** User confirmed a current Staging backup is available and confirmed that `SELLER_TEMP_PASSWORD_SECRET` was created in the `ATACK-PLUS-STAGING` Edge Function Secrets page. The secret value was not requested, read, or exposed. Project rechecked as `ATACK-PLUS-STAGING` / `nrplwdgokhwftysjwzdh`, `ACTIVE_HEALTHY`, PostgreSQL 17.12. Branch `ci/seller-profile-lookup-pg16` was rechecked at commit `3610e6a48758b7578b0f6313e3ccd9103f673833`. The only two pending migrations before S1 were the approved seller lookup and internal search_path hardening migrations. No Production operation was performed.

**S1 — PASS (Staging only):**
1. Applied `20261210140000_seller_profile_lookup_rpc.sql` (Supabase migration ledger name `seller_profile_lookup_rpc`; recorded version `20261210210920`). Catalog verification confirmed function owner `postgres`, SECURITY DEFINER, exact return shape `TABLE(id uuid, store_id uuid, auth_user_id uuid, phone_normalized text)`, fixed `pg_catalog, extensions, public, pg_temp` search_path, EXECUTE granted to `service_role` only, and no EXECUTE for PUBLIC/anon/authenticated. Direct `service_role` SELECT/INSERT/UPDATE/DELETE on `public.users` remained false.
2. Applied `20261210150000_internal_function_search_path_hardening.sql` (ledger name `internal_function_search_path_hardening`; recorded version `20261210210932`). Catalog verification confirmed all nine approved functions remain postgres-owned SECURITY INVOKER functions with fixed `pg_catalog, extensions, public, pg_temp` search_path; anon/authenticated/service_role EXECUTE remain denied and postgres EXECUTE remains available.
3. Executed the focused regression SQL against Staging without SQL error. It covers the nine-function catalog/ACL contract, authenticated EXECUTE-denial attempts, trigger bindings (including the expected 14 updated_at bindings), public-schema CREATE denial, temporary-object shadow resistance, and idempotency first/exact replay/payload-mismatch behavior. The SQL execution returned no rows (the test is assertion/exception based).
4. Re-read the migration ledger: both migrations are recorded as applied.

**Boundary:** S1 is closed PASS. This does not close S2–S5 or overall hosted Staging acceptance. No Edge Function was deployed, no hosted Auth identities/test stores/business fixtures were created, no Production database/configuration was touched, and no merge/PR was made. S2 remains next: deploy only reviewed `create-seller-account` with `verify_jwt=true`, after separately verifying required runtime variable presence without exposing values. Retired `owner-bootstrap` remains excluded. S3/S4 hosted real-JWT acceptance and S5 closeout remain OPEN.


### Managed Staging S2 deployment result (2026-12-10)

**S2 — DEPLOYED / METADATA VERIFIED:** Deployed only the reviewed `create-seller-account` function from branch `ci/seller-profile-lookup-pg16`, including its reviewed relative dependency `provisioning.ts`. The reviewed `supabase/config.toml` explicitly sets `[functions.create-seller-account]` `verify_jwt = true`; the deployed function metadata independently confirms `status=ACTIVE`, `version=1`, and `verify_jwt=true`. Post-deploy listing shows exactly one deployed function: `create-seller-account`. The retired `owner-bootstrap` was not deployed. Required custom secret presence was user-confirmed; no secret value was read or exposed. The source checks the required platform environment variables and rejects a missing/short custom secret before provisioning.

**S3 remains OPEN / blocked at the manual first-owner boundary:** Staging previously had zero application users/stores/roles. The supported first-owner creation is manual; this deployment does not create an owner and no Auth identities, stores, seller records or test fixtures were created. Real-JWT tests cannot start until a dedicated Staging owner identity/store is provisioned through the approved manual first-owner procedure and an authorized owner session is available. Do not use service_role as a substitute for owner/seller JWTs. S4 and S5 remain OPEN. Production remains untouched; no merge/PR was made.


### 20.24 Flutter client and next-stage readiness audit (2026-12-10)

#### Repository and branch reality

- Reviewed branch: `ci/seller-profile-lookup-pg16`; head at audit start: `0ad7519608169d5d57f5b889f59ce4051451c21c`.
- GitHub repository default branch is `main` (head `85f2068808218bdeaa5dd2fc9fe2e4518da5b798`). Its current tree does **not** contain `apps/atack_plus_app`.
- The reviewed work branch contains the Flutter project and its Android, Windows, Dart source and test trees. `feature/phase-b-owner-dashboard` and `repair/verified-fixes` also contain Flutter source. Do not infer that the local branch the user called “production” is the remote `main`; the exact local checkout/working-tree state still requires a local status/branch check.
- The comparison between `main` and the reviewed work branch is divergent (not a safe fast-forward). Do not merge, rebase, force-push, or copy the app into `main` as part of this audit. Production/default branch remains untouched.

#### What is actually implemented in the reviewed Flutter source

- App entry point and role routing: `apps/atack_plus_app/lib/main.dart`.
- Owner and seller sign-in, account context, owner store QR locator, seller phone identity and account provisioning integration: `account_login_page.dart`, `account_auth_service.dart`, `owner_store_locator.dart`, `owner_seller_management_page.dart`.
- Owner dashboard and business modules: `owner_dashboard_page.dart`, `owner_business_module_page.dart` (including product, inventory, customer, purchase/supplier, finance and reporting surfaces).
- Seller sales and returns surface: `seller_business_page.dart`.
- Local persistence: `atack_database.dart` (SQLite schema version 4), `offline_store.dart`, fixed-precision decimal helpers, Outbox and conflict persistence.
- Sync implementation: `sync_engine.dart` includes initial snapshot, Outbox Push through server RPCs, Pull page application, and ACK after local page application. The local tests explicitly assert rollback/no-ACK for malformed pages and that records are visible before ACK.
- Secure-storage components exist for auth session/account context, device credentials and pending seller provisioning request metadata.
- The project contains Flutter unit/widget tests and CI steps for formatting, analysis, Flutter tests, Android debug APK build and Windows debug build.

#### Verified boundaries — implementation is not acceptance

- The reviewed source and tests establish meaningful client implementation and local contract coverage; they do not establish an accepted Android emulator/physical-device release or Windows runtime.
- The Flutter workflow file includes Android/Windows debug builds and test/analyze steps. The previously recorded successful Flutter workflow belongs to checkpoint `0c2dccbcd673cccce89fbe3f6a9acecb2027743a`; this audit did not establish a fresh Flutter workflow result for head `0ad7519608169d5d57f5b889f59ce4051451c21c`.
- No emulator was started and no APK was installed or exercised during this repository audit. The user's report that Flutter and the app were previously installed/run on an emulator is retained as user-reported evidence, not independently re-verified here.
- Local SQLite and mocked-gateway tests are not a substitute for a real Supabase JWT session, two physical devices, network interruption, process termination/restart, server replay, or end-to-end financial/stock reconciliation.
- `currentAccount()` returns a matching locally cached account context when Supabase has a current user; otherwise it resolves the account through the server. Offline cold-start remains unproven until Supabase session restoration and token behavior are tested with the device offline from process start.
- The app requires build-time `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`; no app secret or service-role key belongs in the Flutter binary.
- Android still has the template application ID/namespace `com.example.atack_plus`, generic label `atack_plus`, and a release-signing TODO. Windows version resources still use `atack_plus` as the product name. These are pre-release identity/signing tasks, not blockers for a debug emulator smoke test.
- The app README and package description still contain the generic Flutter starter text. The app module also contains empty placeholder files `cat`, `echo`, `else` and a tracked root file named `-files --others --exclude-standard`; they are repository hygiene candidates. They were not deleted or modified in this audit.

#### Next stage — controlled Flutter runtime acceptance

1. Establish the exact local checkout before any command that changes files: `git status --short`, `git branch --show-current`, `git rev-parse HEAD`, and verify that it is the intended work branch with the app files. Do not switch branches or overwrite local work.
2. Reconcile the user's previously run emulator build with the reviewed branch: record emulator model/API, installed package/application ID, build SHA/commit and configuration target. Confirm the running app is not accidentally pointed at Production.
3. Run read-only checks first: `flutter --version`, `flutter doctor -v`, `flutter pub get --enforce-lockfile`, `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, and `flutter test`. Record exact results; do not mass-format files or upgrade dependencies as part of diagnosis.
4. Build a debug APK for the intended Staging configuration, install it on the existing emulator and verify startup, configuration validation, login screen, owner/seller route presentation, app restart and basic navigation. Use only dedicated Staging values; never embed service-role credentials or temporary-password secrets.
5. After the manual first-owner boundary is satisfied on Staging, execute real owner/seller JWT flows: owner login, seller provisioning, seller login, role restrictions, device registration, owner/seller pages, local sale/return queueing, sync, replay and error recovery. Do not use service_role as a substitute for user JWTs.
6. Test offline cold start from a fully stopped app with network disabled, local reads, queued sale persistence, process kill/restart, network restoration, duplicate/retry behavior and server reconciliation. Then repeat on two separate devices to verify delivery/ACK/tombstone and conflict invariants.
7. Before release, set a stable Android application ID/namespace, app display name/icon, Windows product metadata, release signing and version/build policy. Review the starter README and repository hygiene artifacts separately; do not delete the tracked artifacts without a scoped change review.
8. Keep all findings in one Flutter acceptance register with PASS / FAIL / BLOCKED / NOT RUN evidence. Flutter implementation is present; client acceptance, multi-device sync acceptance and production release readiness remain OPEN.

#### Current stage disposition

- Flutter implementation: **PRESENT on reviewed work branches**.
- Flutter local test/build automation: **PRESENT**; latest successful checkpoint evidence is not a fresh run on the current head.
- Android emulator runtime: **user-reported previously run; not independently verified in this audit**.
- Windows runtime: **NOT RUN / NOT ACCEPTED by this audit**.
- Offline cold-start, real JWT flows, real two-device sync: **OPEN / NOT ACCEPTED**.
- Staging S1 and S2: **recorded PASS / DEPLOYED in the preceding managed-Staging addenda**.
- Staging S3: **BLOCKED** until the dedicated first owner/store and authorized owner JWT exist.
- Production: **untouched; no merge or deployment authorized**.

This addendum supersedes older present-tense statements in this document that Flutter source is absent, that Flutter implementation has not started, or that client work must begin from an empty project. Historical records remain as historical checkpoints; they must not be read as the current repository state.


> **Restored sections.** Sections 21 and 22 exist only in the `fix/*` copies of this plan. They are kept here so no evidence is lost. Their "tests not yet run" statements describe the 2026-12-06 state only. The code they describe was later merged into the reference branch and is now covered by the test files in `apps/atack_plus_app/test/`; see §0.2 for the current state.

## 21. Integrated application review and Phase B handoff — 2026-12-06

**Reviewed branch:** `repair/verified-fixes`  
**Reviewed HEAD:** `209481de76d8a77b24f296617daa53a288b6778c`  
**Review method:** GitHub source inspection, recursive repository tree, workflow runs and job-step results. No project files or databases were changed during the review.

This section supersedes the older frontend checkpoint in §20.8 where it conflicts with the reviewed HEAD. It does not retroactively change historical results.

### 21.1 Verified CI at reviewed HEAD

The following workflow runs were completed successfully on the reviewed HEAD:

- SQL migrations and business/security/sync regression suite: [run 47637816695](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/47637816695) — PASS.
- Flutter owner/offline regression, Flutter analyze/tests, Android debug build and Windows debug build: [run 47637817130](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/47637817130) — PASS.
- Local Supabase Auth/PostgREST integration and seller provisioning/sync regression: [run 47637817156](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/47637817156) — PASS.

These are CI results. They do not establish physical-device acceptance, production-hosted acceptance, printer testing, or full multi-device offline acceptance.

### 21.2 Stage A — backend, SQLite and offline synchronization

**Assessment: substantially implemented; not fully accepted.**

Source and CI evidence at the reviewed HEAD confirm:
- Explicit sync operation types and RPC routing, including fail-closed handling for unsupported operation types.
- Owner business Outbox operations for product metadata/base price/units, purchases and receipts, customer/supplier payments, inventory adjustments/transfers/counts, expenses and revenues.
- Local SQLite owner-module snapshots and persisted Outbox state.
- Server-side RLS/RBAC, device credential binding, delivery/ACK, tombstone, replay, stock and accounting regression coverage.

Open acceptance gates:
- Physical Android/Windows offline restart and recovery.
- Real multi-device concurrency and offline replay on separate devices.
- Production/staging backup-and-restore proof and isolated Staging acceptance.
- Domain-specific financial/inventory conflict ingestion and corrective-resolution workflow; no generic overwrite or Last Write Wins is permitted.
- Full end-to-end verification of every owner operation and its corresponding Pull data.

### 21.3 Stage B — owner dashboard and seller experience

**Assessment: partially implemented; active development stage.**

Verified source:
- `OwnerDashboardPage` exposes the eight requested owner destinations and adapts its section layout to phone/tablet/desktop widths.
- Six owner business modules exist: products, inventory, customers, purchases, finance and reports.
- Owner seller/device management remains a separate integrated destination.
- Product metadata/base-price/unit operations, inventory adjustment/transfer/count operations, purchase/receipt/payment operations, customer payments, and expense/revenue operations have local Outbox paths.
- The seller UI remains present with offline sale, return, local catalog/stock use and seller invoice history.

Confirmed functional gaps:
- The customer module currently lists customers and balances and offers customer payment; it does not yet provide a complete customer-management and statement experience.
- The purchase module lists suppliers/purchases and offers purchase, receipt and payment operations; it does not yet provide complete supplier management and account-statement workflows.
- The reports module currently displays local aggregate summaries and explicitly warns that these are not authoritative accounting statements or net profit. Trial balance, income statement and balance sheet are not yet delivered as server-authoritative reports.
- Owner sales monitoring is routed through the sales destination and needs complete administrative search/filter/detail and seller-level views.
- The owner modules are not yet a complete set of polished, end-to-end business workflows; visible data and write operations vary by module.
- Seller page preservation is evidenced by source/tests, but broader usability and device acceptance remain open.

### 21.4 Stage C — printing, barcode and final integration

**Assessment: largely open.**

- Barcode text search is present in the seller product-selection flow. This is not evidence of verified camera/scanner hardware integration.
- The repository source tree does not currently contain a completed invoice-printing implementation or printer integration.
- Android and Windows debug builds pass in CI, but physical runtime, barcode scanner/camera, and printer tests have not been demonstrated.

### 21.5 Current overall assessment

The previous review estimated the integrated task at approximately 52%: Stage A 85%, Stage B 50%, Stage C 15%. These are engineering estimates, not automated metrics, and should be revised only when new source changes and test evidence justify it.

| Stage | Review estimate | Status |
|---|---:|---|
| A — Backend, SQLite, Offline Sync and security | 85% | Implemented substantially; physical/staging acceptance and conflict-resolution gates remain |
| B — Owner dashboard and seller application | 50% | Partially implemented; active development |
| C — Printing, barcode and final acceptance | 15% | Mostly open |

### 21.6 Work boundary and handoff

Phase B work is authorized on a dedicated feature branch based on the reviewed `209481d` checkpoint. Preserve `main` and `repair/verified-fixes`; do not merge or create a Pull Request without separate approval. Do not apply hosted migrations, deploy functions, or change production configuration.

The next implementation work should complete real owner workflows in dependency order, preserve the seller sale/return/offline behavior, and add focused tests for each delivered user flow. A section is not complete merely because its navigation tile exists or its data can be displayed.


## 22. Phase B implementation update — customer and supplier statements (2026-12-06)

**Implementation branch:** `feature/phase-b-owner-dashboard`  
**Base:** reviewed `repair/verified-fixes` HEAD `209481de76d8a77b24f296617daa53a288b6778c`  
**Implementation HEAD at this update:** `13b5474c71a5e608746c6ab896f887731cfea4eb`

The first Phase B slice adds owner-facing account visibility without inventing a new accounting or write contract:

- Customer module: local search by name, phone, code or city; per-customer read-only statement from the matching `customer_ledgers` rows.
- Supplier module: local search by name, phone, code or city; per-supplier read-only statement from matching `supplier_ledger` rows.
- Statement rows show stored ledger type, amount, balance, description, reference and timestamp, newest first.
- The UI does not recalculate balances from partial local records. It displays the ledger balance recorded by the business operation.
- Existing payment Outbox operations and server RPCs are unchanged.

Focused widget tests were added for customer statement rendering, supplier search and supplier statement rendering. **Those tests have not yet been run on this revision**; no CI run is currently associated with this feature-branch HEAD. Therefore this implementation is recorded as code-complete for this slice but not test-accepted. Do not mark B1 closed until the focused tests and full Flutter CI pass on the exact commit.

No changes were made to `main`, `repair/verified-fixes`, hosted Supabase, production migrations, or production secrets. No Pull Request was created.


### 22.1 Phase B — owner sales administration (2026-12-06)

A further gap was confirmed in the owner route: the dashboard's `onOpenSales` callback opened `SellerBusinessPage`, which is the seller's sale/return workflow, not an owner-wide sales administration view.

Implemented on `feature/phase-b-owner-dashboard`:
- Added `OwnerSalesManagementPage` and routed the owner sales destination to it.
- The page reads local invoice, invoice-item, product, customer, return and return-item records.
- Added invoice/customer search, seller filtering, seller-level invoice counts and gross invoice totals, invoice detail display, and related return visibility.
- Seller display names are requested through the existing owner-scoped `AccountAuthService.listSellers` and cached locally for offline review. If neither online data nor a cache is available, the invoice list remains accessible and displays seller IDs. No user-profile table was added to generic synchronization and no sync/RLS permission was widened.
- Added widget tests for the owner sales list, invoice details/returns and search.
- Added the server-recorded `customer_ledgers.balance` to the initial SQLite snapshot selection for the customer account statement.

**Verification:** tests have been authored but not run. The GitHub connector did not create Actions runs for the feature branch commits; this environment has no Flutter/Dart SDK and could not clone GitHub because DNS/network access is unavailable. These Phase B slices remain unaccepted until focused tests, Flutter analyze, full tests, and Android/Windows builds run against the exact revision.

**Current safety boundary:** no hosted database changes, no production permission changes, no merge to `main`, and no Pull Request.


### 22.2 Phase B — customer and supplier maintenance workflows (2026-12-06)

- Added owner-facing customer and supplier creation and metadata editing forms.
- Added `CUSTOMER_CREATE`, `CUSTOMER_UPDATE`, `SUPPLIER_CREATE`, and `SUPPLIER_UPDATE` operation types. Each uses the existing generic Push INSERT/UPDATE contract for `customers` and `suppliers`; the server's existing column allowlists and `customers.write` / `suppliers.write` permission checks remain authoritative.
- The queue stores the local record and Outbox operation together. Required code/name fields are validated; optional contact fields are normalized; local duplicate-code checks provide early feedback while the server remains authoritative for final uniqueness. Local record updates now upsert transactionally while preserving the last applied Pull cursor, so an older event cannot overwrite the local edit.
- Customer and supplier list cards now expose edit actions alongside the read-only account statement. Existing payment and purchase flows remain intact.
- Added widget tests for offline customer and supplier creation and metadata editing, plus an OfflineStore regression for atomic upsert and stale-cursor preservation.

**Verification:** tests have not yet been run. These operations remain unaccepted until the focused tests and full Flutter analyze/test/build CI pass on the exact feature revision. No new SQL migration or production permission change was made for this slice.
