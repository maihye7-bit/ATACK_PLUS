# Phase A — C2 report (conflict structure and snapshot allowlist)

**Date:** 2026-12-14. **Branch:** `work/phase-a-foundation`.
**Previous head:** `7944d4b` (C2 design). **C2 implementation head:** `f88ee84`.
**Result:** C2 is **implemented and verified on a disposable PostgreSQL database**. The 2026-12-14 review follow-up is in §10. C3 is not started.

## 1. Scope and boundary

The owner approved on 2026-12-14: option A for `audit_logs.action`, the §3 allowlist table by table, exclusion of customer and supplier contact fields, and exclusion of `old_values_json` and `new_values_json`.

C2 delivers the structure and the allowlist only:

- `sync_conflicts` identity, queue and provenance columns.
- New append-only `sync_conflict_events` table.
- Status values `QUEUED` and `CANCELLED`.
- Five `CONFLICT_*` audit actions, with the six current actions kept, including `SETTLE`.
- The per-table snapshot allowlist and a second forbidden-key guard.
- Indexes, same-store keys, RLS and grants.
- Fail-closed preflight and replay-safe DDL.

Out of scope, not done: conflict detection (C3), conflict resolution (C4), the invoice void RPC, SQLite schema, Flutter code, Staging, Production, `main`.

## 2. Files and why they changed

| File | Change | Why |
|---|---|---|
| `supabase/migrations/20261214120000_phase_a_c2_preflight.sql` | New | Read-only preflight function. Checks tables, every allowlisted column, column types, `resolution_status` values, the single-`PENDING` index, `audit_logs.action` values, existing fingerprints, reason lengths and the event table shape. |
| `supabase/migrations/20261214120100_phase_a_c2_conflict_structure.sql` | New | The C2 structure. It calls the preflight before its first DDL, then changes one transaction. |
| `tests/phase-a-c2-conflict-structure-regression.sql` | New | The 13 planned checks, the allowlist checks, and the six review follow-up checks. Runs in one transaction and rolls back. |
| `.github/workflows/sql-migrations-smoke.yml` | Change | Adds a two-pass replay step and the C2 regression step. |
| `docs/PHASE_A_C2_DESIGN.md` | Change | Records the owner approval. The design is no longer "design only". §5, §7.1 and §8 record the review follow-up. |
| `docs/PHASE1_REPAIR_IMPLEMENTATION_PLAN.md` | Change | §0.5 now records C2 as implemented. |
| `docs/PHASE_A_C2_REPORT.md` | New | This report. |

## 3. Database change

### 3.1 New columns on `sync_conflicts`

`operation_id UUID`, `outbox_id UUID`, `device_id UUID`, `detected_by_user_id UUID`, `conflict_fingerprint TEXT`, `resolution_request_hash TEXT` (already present, kept), `resolution_operation_id UUID`, `cancellation_reason_code TEXT`.

`conflict_fingerprint` is backfilled for existing rows, then set `NOT NULL`, with the check `^[0-9a-f]{64}$`. A trigger fills it on insert and rejects a change on update. The formula is the contract §5 formula: `store_id | table_name | record_uuid | operation_id | base hash | current hash`, hashed with SHA-256.

### 3.2 Constraints

| Constraint | Effect |
|---|---|
| `sync_conflicts_resolution_status_check` | `PENDING`, `QUEUED`, `ACCEPT_LOCAL`, `ACCEPT_REMOTE`, `MERGE`, `ACCEPT_DELETE`, `CANCELLED`. No existing value removed. |
| `sync_conflicts_reason_length_check` | Cancellation reason 20–500 characters. Other reasons 5–500. One constraint, two branches. |
| `sync_conflicts_cancelled_reason_check` | A `CANCELLED` row must hold a reason. |
| `audit_logs_action_check` | The six current actions plus `CONFLICT_DETECTED`, `CONFLICT_QUEUED`, `CONFLICT_OPENED`, `CONFLICT_RESOLVED`, `CONFLICT_CANCELLED`. `SETTLE` is present. |
| `uq_sync_conflicts_id_store` | Supports the same-store event key. |
| `uq_devices_id_store`, `uq_sync_outbox_id_store` | Support the same-store device and outbox keys. |
| `fk_sync_conflicts_device_same_store` | `(device_id, store_id)` must be a device of the same store. |
| `fk_sync_conflicts_outbox_same_store` | `(outbox_id, store_id)` must be an outbox row of the same store. |
| `fk_sync_conflicts_detector_same_store` | `(detected_by_user_id, store_id)` must be a user of the same store. |
| `sync_conflict_events_*` | Event type list, status lists, the same 20–500 / 5–500 reason rule, and same-store keys to the conflict, the actor and the device. |

### 3.3 New table `sync_conflict_events`

`id`, `store_id`, `conflict_id`, `event_type`, `actor_user_id`, `device_id`, `reason_code`, `reason_text`, `status_before`, `status_after`, `created_at`. The table is append-only: triggers reject `UPDATE`, `DELETE` and `TRUNCATE` for every role.

### 3.4 Indexes

| Index | Effect |
|---|---|
| `uq_sync_conflicts_store_fingerprint` (unique) | One row per store, operation and snapshot pair. |
| `idx_sync_conflicts_queue` (filtered to `QUEUED`) | Fixed queue order: `created_at`, then `id`. Many `QUEUED` rows are allowed. |
| `uq_sync_conflicts_one_pending_target` (kept) | Still one `PENDING` decision per target. |
| `idx_sync_conflict_events_conflict` | Reads the trail of one conflict in order. |

### 3.5 Snapshot allowlist

`public.sync_conflict_snapshot_allowlist(table_name)` holds the exact §3 list for the 14 target tables. `public.sanitize_sync_conflict_snapshot(table_name, record)`:

1. Rejects a table that is not in the allowlist.
2. Copies only listed columns.
3. Drops JSON objects, JSON arrays and every unlisted column.
4. Truncates kept text to 500 characters.
5. Keeps the record `id` and `store_id`.

A second guard rejects `users`, `devices`, `device_credentials`, `stores`, `audit_logs`, `sync_conflicts` and `sync_conflict_events` as targets, and rejects any snapshot key that contains `password`, `secret`, `token`, `hash`, `credential`, `api_key`, `jwt` or `session`. The allowlist is the main rule. The name guard is the second rule.

## 4. RLS and GRANTS

| Object | RLS | Grants |
|---|---|---|
| `sync_conflict_events` | Enabled | `SELECT` to `authenticated` only. `INSERT`, `UPDATE`, `DELETE`: revoked. Restrictive deny policies for insert, update and delete. Read requires the same store and `sync.manage`, so a seller reads zero rows. |
| `sync_conflicts` | Enabled (existing) | Unchanged: read only through `sync.manage`. Snapshots cannot be read without that permission. |
| `device_credentials` | Enabled (existing) | Unchanged: no grant to `authenticated`. Snapshots never contain device credentials. |

A snapshot is a copy of listed business columns. It is never a second read path: the row that holds it is behind the `sync_conflicts` policy.

## 5. Test results

Local database: PostgreSQL 16.2, disposable, inside the workspace container. The pip-packaged server has no `pgcrypto` binary, so the local run used a small compatibility shim that maps `digest(...,'sha256')` to the built-in `sha256(bytea)`. The hash output is the same. CI uses the standard PostgreSQL 16 service, so CI is the authoritative run.

| # | Planned check | Result |
|---|---|---|
| 1 | Preflight stops on a missing allowlisted column and writes nothing | **PASS** (dropped `customers.current_debt` inside a subtransaction; the preflight raised, the subtransaction rolled back) |
| 2 | Preflight stops when a row has a `NULL` fingerprint | **PASS** |
| 3 | Migration applies once, then replays as a no-op | **PASS** locally (two extra passes, exit 0) and in CI (`Verify Phase A C2 migration replay is a no-op`) |
| 4 | New statuses pass; an unknown status is rejected | **PASS** |
| 5 | Cancellation 19 rejected / 20 accepted; other reason 4 rejected / 5 accepted | **PASS** |
| 6 | Second `PENDING` rejected; two `QUEUED` allowed | **PASS** |
| 7 | Queue order is `created_at`, then `id` | **PASS** |
| 8 | `authenticated` cannot update or delete events; the trail is append-only | **PASS** (the follow-up adds `DELETE` and `TRUNCATE`; see §10) |
| 9 | A seller reads zero conflict and event rows; the owner reads them | **PASS** (the seller role mapping is proven in the follow-up; see §10) |
| 10 | `resolve_sync_conflict` still rejects all five money and inventory domains | **PASS** |
| 11 | The security catalog regression stays green | **PASS** locally; the same script ran inside the successful SQL CI job |
| 12 | `SETTLE` still passes the rebuilt audit constraint | **PASS** (all eleven actions accepted, unknown action rejected, `SETTLE` row present) |
| 13 | The SQLite client schema is untouched | **PASS by inspection:** no file under `apps/` or any SQLite schema file changed in `f88ee84`; the existing SQLite regressions passed in the SQL CI job |

Additional checks in the same test:

- Legacy row backfill: applied the whole migration chain without C2 to a second database, inserted one `PENDING` conflict, then applied C2. Result: fingerprint backfilled, 64 hex characters, unique index created, status kept. **PASS**.
- Snapshot allowlist: customer `email`, `phone`, `address`, `city` and `tax_number` dropped; `old_values_json` and `new_values_json` dropped; 600-character text cut to 500; `device_token` dropped; an unknown table rejected. **PASS**.

## 6. `SETTLE` and business returns

- `SETTLE` is in the rebuilt `audit_logs_action_check`.
- The C2 regression inserts one audit row for each of the eleven actions, including `SETTLE`, and reads the `SETTLE` row back.
- No returns function, journal function or `sales_returns` table was changed in C2.
- The SQL CI job ran the sales return settlement, the exact allocation integrity and the global allocation invariant regressions. All passed.

## 7. CI on head `f88ee84`

| Workflow | Run | Result |
|---|---|---|
| SQL migration smoke test | [49342262924](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/49342262924) | **PASS** |
| Supabase Auth integration smoke test | [49342262830](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/49342262830) | **PASS** |
| Flutter CI | [49342262933](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/49342262933) | **PASS** |

All three workflows passed on `f88ee84`. No FAIL, BLOCKED or NOT RUN item among the database checks. The Flutter workflow does not test C2; no Dart file changed. This report is committed after the code, in a documentation-only commit.

## 8. Not done, and why

| Item | Reason |
|---|---|
| Detection of conflicts (C3) | Out of scope. Needs its own approval. |
| Resolution of conflicts (C4) | Out of scope. Needs its own approval. |
| Invoice void RPC | Still deferred by the owner. |
| Staging or Production migration | Not approved. Only a disposable database was used. |
| Merge to `main` or branch deletion | Not approved. |
| Flutter and SQLite changes | Not part of C2. The SQLite schema did not change. |

## 9. Risks

1. **The SQLite conflict schema still has no fingerprint or queue columns.** The client can store a conflict before C3 exists, but the server-side C2 columns are not mirrored. This is intentional for C2 and must be decided in the C3 or client stage.
2. **Existing conflict rows get a legacy fingerprint.** The formula uses an empty `operation_id` for them. A future detection with a real `operation_id` gets a different fingerprint. This is safe, but the same snapshots can then produce a second row.
3. **The event table is writable only by table-owner functions.** C3 must write events through `SECURITY DEFINER` functions. A direct `service_role` write has no grant.
4. **The allowlist is enforced at the sanitizer, not on every insert.** Old callers can still insert an unfiltered snapshot, as the Stage 6 tests do. The guard stops credential-like keys and forbidden tables, but the full allowlist applies when C3 calls the sanitizer. Tightening the insert path would need a data migration of existing rows.
5. **`SETTLE` depends on one shared check constraint.** The preflight stops if an unknown action exists, so a rebuild cannot silently drop existing data.
6. **A conflict row cannot be corrected in place.** The snapshot pair and the identity fields are immutable after insert. A wrong detection must be cancelled and replaced with a new row. This is deliberate: a changed snapshot would make the fingerprint meaningless, and the queue would hold two different states under one identity.

## 10. Review follow-up (2026-12-14)

The owner reviewed the C2 report and did not start C3. The review found six gaps in verification. All six are closed below. The design and the four approved decisions did not change.

| # | Review point | Change | Evidence |
|---|---|---|---|
| 1 | A later update could change a snapshot and keep an old fingerprint | The fingerprint trigger now recomputes the fingerprint on every update and rejects a change to the snapshot pair or to `store_id`, `table_name`, `record_uuid` or `operation_id`. It also rejects an inserted fingerprint that does not match its snapshots. | New test 16: three attacks rejected. `tests/phase-a-c2-conflict-structure-regression.sql` **PASS** locally. |
| 2 | The complete security catalog ran only before C2 | New CI step `Re-run complete security catalog after Phase A C2`, after the C2 regression. The catalog checks every `SECURITY DEFINER` function for a safe `search_path` and for no `PUBLIC`/`anon` execute. | Step added. The same script **PASS** locally on the C2 schema: all 67 tables, all definer functions. |
| 3 | The seller fixture used the `cashier` role, and the review expected a `seller` role | The schema has exactly two role ids: `owner` and `cashier`. `cashier` **is** the seller role; its display name is البائع. The test now proves this mapping, and it checks that the seller role has no `sync.manage`. | New test 18: the role list, the missing `seller` id, the missing permission. Seller reads zero rows. Owner of another store reads zero rows. |
| 4 | The new same-store keys had no explicit cross-store test | The test adds a second store, a second user, a second device and a second outbox row. Each of the three `sync_conflicts` keys and the three `sync_conflict_events` keys is tested twice: one same-store row accepted, one cross-store value rejected. | New test 17: six keys, six rejections, same-store inserts accepted. **PASS** locally. |
| 5 | The preflight checked the types of the eight new columns, but not the types of every allowlisted column | The preflight now rejects an allowlisted column whose type is `json`, `jsonb`, `ARRAY`, `bytea` or an array type. The wording is also corrected: the preflight file creates one function, so it precedes the structural DDL, not every DDL statement. | New test 14: `products.name` changed to `jsonb`; the preflight raised `not a scalar column`. Header comment and design §7.1 corrected. |
| 6 | The event test exercised `UPDATE` only | The test now tries `DELETE` and `TRUNCATE` as well, and checks that the event row still exists. | New test 15: both rejected with `append-only`. **PASS** locally. |

### 10.1 The seller role, with evidence

`20261202160000_initial_schema.sql` line 103 defines the role primary key with `CHECK(id IN ('owner', 'cashier'))`, and line 2304 inserts `cashier` with the name `بائع` (seller). No migration inserts a `seller` role id. The RBAC contract in the project therefore calls the seller "cashier" at the database level. The C2 test asserts this fact, so a future role rename will fail the test instead of silently weakening it.

### 10.2 Snapshot immutability and the resolution path

Two resolution functions write `sync_conflicts`: `resolve_sync_conflict` and the Stage 6 safe resolver. Both change only `resolution_status`, `resolved_by`, `resolved_at`, `resolution_notes` and `resolution_request_hash`. Neither writes a snapshot. Tests 4, 5 and 10 still pass, so a normal resolution update is not blocked by the new rule.

### 10.3 Local verification of the follow-up

Database: disposable PostgreSQL 16.2, fresh database, full migration chain, then two extra C2 replays.

| Check | Result |
|---|---|
| Full migration chain, then C2 replay twice | **PASS** (exit 0 both passes) |
| C2 regression, including tests 14 to 18 | **PASS** |
| Complete security catalog on the C2 schema | **PASS** — 67 tables, every definer function |
| Internal function `search_path` regression | **PASS** |
| Phase 1 sync and audit same-store regression | **PASS** |
| Legacy backfill on a database without C2: one `PENDING` row, then C2 twice | **PASS** — fingerprint 64 hex characters, status `PENDING`, `operation_id` NULL, one row, no loss |

Not run locally: the Stage 6 and returns regressions, because they need the CI fixture chain. They run in the SQL CI job. The local server is the pip-packaged PostgreSQL; this run used the real `pgcrypto` extension from the package, so no hash shim was needed.

## 11. Stage state

| Stage | State |
|---|---|
| C1 — contract freeze | **Closed** |
| C2 — structure and allowlist | **Implemented. Review follow-up done. CI passes on the code head.** |
| C3 — conflict production | Not started |
| C4 — conflict resolution | Not started |

## 12. CI on head `4880b4d`

| Workflow | Run | Result |
|---|---|---|
| SQL migration smoke test | [49353446252](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/49353446252) | **PASS** |
| Supabase Auth integration smoke test | [49353446271](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/49353446271) | **PASS** |
| Flutter CI | [49353446262](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/49353446262) | **PASS** |

The SQL job ran every step green, including `Verify Phase A C2 migration replay is a no-op`, `Run Phase A C2 conflict structure regression` and the new `Re-run complete security catalog after Phase A C2`.

One transparency note: the previous documentation-only head `b60737f` had a failed Supabase Auth run. The job stopped at `Start local Supabase stack`, before any migration or test. The new head started the same stack and passed. C2 did not change that workflow.

No item is FAIL, BLOCKED or NOT RUN. The commit that adds this section is documentation only.

**Stop point reached.** C3 does not start until the owner reviews this report.
