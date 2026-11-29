# ATACK PLUS — Stage 8 Regression and Staging Acceptance Report

Date: 2026-11-29
Branch: `repair/verified-fixes`
Verified branch commit: `13617a81727b5c382fba849d61f457405802eda9`

## Executive result

**Server-side automated regression: PASS. Overall Stage 8 acceptance: PARTIAL / OPEN.**

The complete SQL migration smoke workflow and the real local Supabase Auth/PostgREST workflow completed successfully on the same branch commit. These results verify the automated suites that those workflows actually execute. They do not establish acceptance against a separately managed staging project, Flutter/Android/Windows clients, or production.

## Verified CI evidence

| Workflow | Run | Result | Scope |
|---|---:|---|---|
| SQL Migration Smoke Test | [46260295957](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46260295957) | PASS | Disposable PostgreSQL database; schema and repair migrations; business, returns, inventory, accounting, same-store integrity, concurrency, security/RBAC, sync, device lifecycle, stable delivery, conflict resolver, SQLite migration regressions and Stage 7 pricing/security tests. |
| Supabase Auth Integration | [46260295928](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46260295928) | PASS | Disposable local Supabase stack; real Auth users/JWTs and PostgREST business/security smoke tests; D3.2 real-JWT synchronization regression. |

Both runs were triggered by commit `13617a81727b5c382fba849d61f457405802eda9` and their jobs completed with conclusion `success`.

## What this closes

- The current server-side SQL migration/regression workflow completed end-to-end.
- The current local Supabase Auth/PostgREST integration workflow completed end-to-end.
- The workflow includes the Phase 1 same-store repair migrations and their SQL/concurrency regressions; this is additional CI evidence, not a new implementation of Stage 1.
- Stage 7 owner/seller security, pricing, audit and privilege regressions are included in the SQL workflow; real Auth/PostgREST integration is included in the Auth workflow.
- The automated SQLite Stage 2/3/6 migration regressions in the SQL workflow passed as part of the successful job.

## Acceptance items still open — not represented as PASS

1. **Managed Supabase staging:** no separately managed staging project was available or migrated for this run. Staging migration rehearsal, real staging RLS/PostgREST acceptance, and rollback/restore rehearsal remain open.
2. **Flutter and device clients:** this repository does not yet provide the Flutter client required to verify Android/Windows builds, local transaction atomicity, secure device-token storage, restart recovery, durable Pull-page apply-before-ACK, and real offline replay across multiple devices. Flutter work remains deferred by the approved project direction.
3. **Backup and restore:** the historical backup artifact was listed and readable by `pg_restore --list`, but a complete restore into a clean isolated database has not been evidenced as completed.
4. **Stage 6 conflict ingestion:** the metadata-only resolver is tested, but no production conflict producer/ingestion path or dedicated financial/inventory conflict workflows are evidenced. Generic financial/inventory resolution remains prohibited.
5. **Legacy data and deployment gates:** production/staging legacy-data preflight, final relationship-matrix sign-off and explicit deployment acceptance remain open.

## Safety and deployment boundary

- Both workflows used disposable CI databases/local Supabase containers.
- No persistent local, staging or production database was migrated.
- No merge to `main`, rebase, or deployment was performed.
- The report does not authorize a persistent migration or deployment.
- Do not mark unrun client/staging/restore cases as PASS based on CI.

## Stage 8 status

**Server-side automated regression gate: PASS.**

**Full Stage 8 / staging acceptance gate: OPEN.** It can be closed only after the separately managed staging, restore, legacy-data and client acceptance items applicable to the approved release scope have real execution evidence. The absence of Flutter is a declared deferred boundary, not a reason to fabricate client acceptance or block the already verified server-side CI result.
