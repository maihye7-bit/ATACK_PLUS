# Stage 6 — Safe Conflict Resolution Report

**Date:** 2026-11-29  
**Branch:** `repair/verified-fixes`  
**Implementation commit:** `ec0c73908dffc72eda01f36784f8a357a8a49243`

## 1. Audit findings

The prior generic resolver was insufficient for a safe end-to-end decision contract:

- It did not require an operator-entered reason.
- A repeated resolution request did not return an idempotent success tied to the exact original decision.
- The generic path was UPDATE-only and had no defined safe absent-target INSERT or logical DELETE contract.
- Lifecycle and immutable fields needed stricter protection.
- The same-store conflict trigger required an existing target, which prevented a narrowly scoped metadata duplicate candidate from being represented.
- The reviewed SQL/RPC paths contain the `sync_conflicts` table and resolver but no production conflict producer/ingestion path. Existing Outbox failures are retained as `FAILED`, not converted into `sync_conflicts`.

## 2. Implemented decision contract

Migration: `docs/PHASE6_REPAIR_001_SAFE_CONFLICT_RESOLUTION.sql`.

| Decision path | Implemented behavior |
|---|---|
| ACCEPT_LOCAL / ACCEPT_REMOTE | Apply only allowlisted metadata fields after exact ID/store validation and same-store target locking |
| MERGE | Requires a non-null JSON object; only allowlisted fields are mutable |
| INSERT | Allowed only for a missing metadata identity classified as DUPLICATE, with both snapshots carrying exact ID/store identity and no prior Tombstone; database uniqueness/FK checks remain authoritative |
| UPDATE | Existing same-store target is locked; category hierarchy cycles and product primary-unit changes are rejected |
| ACCEPT_DELETE | Calls `soft_delete_record`; creates/retains Tombstone and audit evidence; never performs physical DELETE |

Generic conflict resolution is limited to `DUPLICATE` records in `categories`, `brands`, `products`, `customers` and `suppliers`. Financial/inventory/ledger/price/invoice/return/debt conflicts and unsupported tables are rejected and require domain-specific workflows.

The resolver requires:
- authenticated user identity matching `resolved_by`;
- `sync.manage` and the table-specific write permission;
- a 5–500 character reason;
- exact `id` and `store_id` in the selected/merged payload;
- conflict-row then target-row lock order;
- a SHA-256 request hash for exact idempotent replay;
- one pending conflict per store/table/record;
- audit evidence containing actor, reason, before/after and outcome.

The Stage 6 migration narrowly extends `validate_sync_conflict_store_payload`: a missing target is permitted only for a fully identity-bound metadata `DUPLICATE` candidate. Existing targets in another store and all other missing targets remain rejected.

## 3. Local SQLite schema

`docs/SQLITE_MIGRATION_PHASE6_CONFLICT_RESOLUTION.sql`:
- adds `ACCEPT_DELETE`;
- adds `resolution_request_hash`;
- makes `resolution_status` NOT NULL;
- adds one-pending-target uniqueness;
- preserves existing rows, foreign keys, pending index and resolved-at trigger;
- fails closed on legacy NULL statuses or duplicate pending targets.

The migration is tested against disposable SQLite databases only; it has not been applied to any user database.

## 4. Verification evidence

- SQL Migration Smoke Test: [run 46253490997](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46253490997) — **PASS**.
- Supabase Auth Integration: [run 46253490993](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46253490993) — **PASS**.
- Both workflows passed on implementation commit `ec0c73908dffc72eda01f36784f8a357a8a49243`.

Coverage includes:
- `tests/phase6-safe-conflict-resolution-regression.sql`;
- `tests/phase6-conflict-resolution-concurrency.sh`;
- `tests/sqlite-stage6-conflict-migration-regression.py`;
- real owner/seller JWTs through Supabase Auth/PostgREST, proving owner resolution and exact replay while denying seller resolution without `sync.manage`.

## 5. Remaining G6 boundary

**G6 is partial, not closed.**

1. No production conflict producer/ingestion path was found in the reviewed SQL/RPC paths. Direct client DML on `sync_conflicts` remains denied, and generic Outbox errors remain `FAILED`.
2. Dedicated manual conflict workflows for inventory, invoices, returns, price, customer/supplier debt and ledgers are not implemented. These are deliberately blocked from generic overwrites.
3. Flutter conflict review UI/local-state integration and managed staging acceptance are deferred.

Do not describe general end-to-end conflict resolution as enabled or complete. The verified capability is the restricted server-side metadata resolver only.

## 6. Deployment boundary

All checks used disposable CI PostgreSQL, local Supabase and SQLite databases. No persistent local/staging/production database was migrated, no merge to `main` occurred, and Flutter work remains deferred.
