# Phase A — C2 report (conflict structure and snapshot allowlist)

**Date:** 2026-12-14. **Branch:** `work/phase-a-foundation`.
**Previous head:** `7944d4b` (C2 design). **C2 implementation head:** `f88ee84`.
**Result:** C2 is **implemented and verified on a disposable PostgreSQL database**. C3 is not started.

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
| `tests/phase-a-c2-conflict-structure-regression.sql` | New | The 13 planned checks, plus the allowlist checks. Runs in one transaction and rolls back. |
| `.github/workflows/sql-migrations-smoke.yml` | Change | Adds a two-pass replay step and the C2 regression step. |
| `docs/PHASE_A_C2_DESIGN.md` | Change | Records the owner approval. The design is no longer "design only". |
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
| 8 | `authenticated` cannot update or delete events; the trail is append-only | **PASS** |
| 9 | A seller reads zero conflict and event rows; the owner reads them | **PASS** |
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

## 10. Stage state

| Stage | State |
|---|---|
| C1 — contract freeze | **Closed** |
| C2 — structure and allowlist | **Implemented and verified on a disposable database. CI database checks passed.** |
| C3 — conflict production | Not started |
| C4 — conflict resolution | Not started |

**Stop point reached.** C3 does not start until the owner reviews this report.
