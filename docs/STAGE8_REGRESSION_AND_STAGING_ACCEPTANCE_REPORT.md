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
2. **Flutter and device clients:** Flutter source exists on the reviewed work branch under `apps/atack_plus_app`, including owner/seller screens, SQLite/Outbox and a sync engine, with unit/widget tests and Android/Windows debug-build CI. This proves implementation exists, not emulator/physical-device acceptance, offline cold-start recovery or real two-device synchronization; those runtime gates remain OPEN.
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

**Full Stage 8 / staging acceptance gate: OPEN.** It can be closed only after the separately managed staging, restore, legacy-data and client acceptance items applicable to the approved release scope have real execution evidence. Flutter source is present on the reviewed work branch; client runtime acceptance remains a separate OPEN gate and must not be inferred from server-side CI.


## Addendum — managed Staging preflight and current CI (2026-12-10)

This addendum supersedes the older statement that no separately managed Staging project was available. The project `ATACK-PLUS-STAGING` (`nrplwdgokhwftysjwzdh`) is now available and was inspected read-only. No persistent database migration, Edge Function deployment, Auth/config/secret change, merge, or Production operation was performed.

### Current CI evidence on `ci/seller-profile-lookup-pg16`

Reviewed commit: `b82908b505e1388e8f3d4898000e9ae4cf7018b9`.

| Workflow | Run ID | Result |
|---|---:|---|
| SQL migration smoke test | 48633129165 | PASS |
| Supabase Auth integration smoke test | 48633129442 | PASS |
| Seller profile lookup RPC — PostgreSQL 16 | 48633129392 | PASS |

The SQL smoke log explicitly passed the exact return allocations, relative/cumulative stock, stock routing, inventory legs, owner liability and replay regression. These workflows used disposable/local environments and are not hosted Staging or real-device acceptance.

### Managed Staging findings (read-only)

- 48 migrations are applied; the branch contains 49 migration files.
- The only unapplied repository migration is `20261210140000_seller_profile_lookup_rpc`.
- `public.lookup_seller_profile_by_auth` is absent from the Staging catalog.
- `service_role` has no direct SELECT privilege on `public.users`; preserve this least-privilege boundary.
- The Staging Edge Function listing is empty; seller-provisioning function deployment is not evidenced.
- Security linter findings: 49 authenticated-executable SECURITY DEFINER functions, nine functions with mutable search_path, and five RLS-enabled tables without direct policies. These are review findings, not confirmed vulnerabilities until effective grants, function bodies and intended RPC-only access are checked.

### Revised Stage 8 status

**Disposable server-side CI: PASS. Full Stage 8 / hosted Staging acceptance: OPEN.** The immediate hosted blockers are migration parity, seller lookup RPC presence, seller-provisioning Edge Function availability, targeted security triage, and hosted RLS/PostgREST acceptance. Legacy-data preflight and relationship-matrix sign-off remain open. Real two-device/offline client acceptance remains OPEN; Flutter implementation exists, but real-device evidence is still missing.

The restore rehearsal remains skipped at the user's explicit direction and is not to be re-proposed. Flutter source exists on the reviewed work branch; emulator/physical-device and two-device acceptance remain OPEN. Production remains untouched and is not authorized by this report.


### Security-linter triage refinement (read-only, 2026-12-10)

A follow-up catalog/ACL review refined the earlier warning counts:

- The 49 authenticated-executable SECURITY DEFINER functions are all owned by `postgres` and all have a function-level search_path. None is executable by `anon`, and none has a PUBLIC EXECUTE grant. Ten functions without direct guard markers delegate to the internal `_claim_business_operation` guard through direct or pre-accounting/base calls; that helper checks authenticated identity, active store membership and operation-specific permission. This is static evidence, not a replacement for negative real-JWT tests across all sensitive RPCs.
- The nine mutable-search-path functions are SECURITY INVOKER and have owner-only EXECUTE ACLs; none is directly executable by anon, authenticated or service_role. Five are trigger functions and still merit explicit search_path hardening because triggers run without the caller needing EXECUTE on the trigger function. Four are internal helpers.
- The five RLS-enabled/no-policy tables have no direct SELECT/INSERT/UPDATE/DELETE privileges for anon or authenticated. service_role has SELECT/INSERT/UPDATE only on `seller_provisioning_requests`; it has no checked direct table privileges on the other four. This supports an intentionally closed direct-table surface; do not add blanket policies to silence the linter.

**Updated interpretation:** the 49 and five-table findings are not confirmed direct-access vulnerabilities on the evidence checked. The nine mutable-search-path functions remain a bounded hardening item. Hosted security acceptance remains OPEN pending negative real-JWT authorization tests and any approved hardening/regression run. No Staging writes were performed.


### CI scope detail from completed job logs (2026-12-10)

The Auth workflow's real-JWT log confirms coverage of owner/seller role boundaries, two-store isolation, business RPC permission boundaries, Push/Outbox, owner purchasing/inventory/returns/accounting, D-054/D-055, seller-specific customer payments and ledger visibility, protected accounting-write denial, manual provisioning, seller-profile recovery via the lookup RPC without direct `users` access, D3.2 Pull/ACK/Tombstone/device flows, and seller sale replay/financial idempotency.

The SQL workflow completed the Phase 1–7 regression steps listed in its job, including safe/concurrent conflict resolution, device lifecycle, sync delivery/ACK/pagination, owner/seller security/pricing, and the exact return-settlement integrity regression. The complete security catalog regression and H6b seller-provisioning EXECUTE contract emitted PASS. The PG16 workflow separately passed the H6b catalog check, seller lookup behavioral/privilege regression, and local Auth/Edge Function recovery E2E.

These results close the corresponding disposable-CI test gates. They do not establish hosted Staging acceptance, exhaustive negative tests for every SECURITY DEFINER function, Flutter/device behavior, or real two-device offline acceptance.


### Seller-provisioning deployment prerequisites (source-only review, 2026-12-10)

The reviewed Edge Function source requires `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, and custom secret `SELLER_TEMP_PASSWORD_SECRET` (minimum 32 characters). It validates the bearer JWT and caller via Auth; `verify_jwt = true` is configured and must remain enabled. The lookup-RPC migration must be applied before deploying the Edge Function that calls it. Staging secret presence/value was not inspected. No secret was set and no function was deployed.


### Approved search_path hardening work item (2026-12-10)

The user explicitly approved a branch-only repair of the nine SECURITY INVOKER, owner-only functions listed in plan section 20.17. The intended change is only a fixed function-level `search_path = pg_catalog, extensions, public, pg_temp`; ownership, invoker status, ACLs, function bodies and trigger definitions must remain unchanged. A focused regression must verify exact catalog state, trigger attachments, non-executable app-role ACLs, public-schema CREATE restrictions and temporary-object shadow resistance, while the existing business/sync suites preserve behavior and error contracts. This is a disposable-CI-only change; it does not authorize Staging/Production writes or deployments.


### Search-path hardening implementation — CI pending (2026-12-10)

The branch-only change now contains migration `20261210150000_internal_function_search_path_hardening.sql`, focused test `tests/phase3-internal-search-path-regression.sql`, and workflow steps in both the full SQL smoke and PG16 seller-lookup workflows. The migration only sets the fixed path `pg_catalog, extensions, public, pg_temp` on the nine approved SECURITY INVOKER functions; it does not change function bodies, owners, ACLs, or trigger bindings. The regression checks catalog/ACL/trigger contracts, public-schema CREATE denial, temp-shadow resistance, and idempotency first/replay/payload-mismatch behavior. CI is pending; this gate remains OPEN until logs prove the new test and all existing suites pass.


### Search-path repair CI result (2026-12-10)

**PASS:** full SQL migration smoke run `48640004857`; the new test explicitly emitted `PASS: nine internal search_path contracts, owner-only ACLs, trigger bindings, public CREATE denial, temp-shadow resistance and idempotency replay`. The full SQL job completed successfully. The PG16 database/migration job passed in runs `48640004860` and `48640105873`. Supabase Auth integration run `48640004877` passed and explicitly verified real Edge Function existing-profile recovery through `lookup_seller_profile_by_auth`, exactly one linked seller profile, and no direct `users` access.

**Separate OPEN harness failure:** the overall PG16 workflow runs failed in their separate local Edge Function E2E job because Supabase CLI 3.4.0 skipped the `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` entries from the temporary env file (`Env name cannot start with SUPABASE_, skipping`), followed by HTTP 502. The independent full Auth integration workflow passed the same real Edge Function recovery path. Classify this as a local PG16 workflow harness issue, not a migration/search_path regression. It is outside the approved nine-function repair and remains open separately.

**Repair status:** nine-function migration/test is PASS in SQL and PG16 database jobs; full SQL CI and Auth integration are PASS. Overall PG16 E2E workflow remains open due the isolated harness failure. No hosted Staging/Production change or deployment occurred.

### Additional search_path permission-denial assertion (2026-12-10)

The focused regression was extended to attempt real direct calls to all nine internal functions under the authenticated role. The test requires PostgreSQL SQLSTATE 42501 and the expected permission denied for function <name> message for each function; it also fails if any invocation succeeds. This complements the catalog ACL assertions and does not change function bodies or privileges.

The test update is on ci/seller-profile-lookup-pg16, commit 775f1221d88a6b590d8ca12068803a7ffd906756. CI runs triggered: SQL 48641634870, PG16 48641634901, Auth 48641635028. All were in progress when this addendum was written; the new runtime assertion remains PENDING CI until results are confirmed. No Staging/Production operation or deployment occurred.

### PG16 runtime permission-denial regression result (2026-12-10)

PG16 database/migration job 149492470762 in workflow run 48641634901 completed successfully. It passed migration application, complete security catalog regression, the expanded internal-function search_path test including all nine real authenticated EXECUTE-denial assertions, and seller lookup RPC behavior/privileges.

The separate PG16 local Auth/Edge Function E2E job, full SQL migration smoke run 48641634870 and Auth integration run 48641635028 were still in progress at the time of this update. The focused PG16 database gate is PASS; the broader CI bundle remains pending. No hosted Staging/Production change or deployment occurred.

### Final CI verification — internal search_path hardening (2026-12-10)

All three relevant workflows completed successfully:

- SQL Migration Smoke 48641634870 — SUCCESS, including the full SQL regression suite and internal-function search_path regression.
- PostgreSQL 16 / Seller Profile Lookup 48641634901 — SUCCESS for both the database job and the separate disposable local Supabase Auth/Edge Function E2E job.
- Supabase Auth Integration 48641635028 — SUCCESS, including real local Auth/PostgREST, seller provisioning and recovery, D3.2 synchronization and financial idempotency checks.

The runtime test that attempts direct calls to all nine internal functions as authenticated passed with the expected PostgreSQL permission-denied response. Catalog ACL, fixed search_path, trigger binding, temporary-shadow resistance and idempotency checks passed as well.

**Gate status:** this isolated-branch CI package is CLOSED. Staging acceptance remains OPEN: the missing hosted migration, hosted Edge Function deployment and real Staging JWT authorization/isolation tests are not covered by these local/disposable CI runs. No hosted changes or deployments were made.


### Managed Staging preflight refresh and unified acceptance plan (read-only, 2026-12-10)

**Target verified:** `ATACK-PLUS-STAGING` / `nrplwdgokhwftysjwzdh`, `ACTIVE_HEALTHY`, PostgreSQL 17.12. Source branch head: `ci/seller-profile-lookup-pg16` / `7e173d324895418cc43a2e8fb90925f8b031d46b`.

**Migration parity refreshed:** 50 migration files exist on the branch; Staging has 48 applied. The only pending files are `20261210140000_seller_profile_lookup_rpc.sql` and `20261210150000_internal_function_search_path_hardening.sql`. A read-only catalog query confirms the seller lookup RPC is absent and `service_role` has no direct SELECT/INSERT/UPDATE privilege on `public.users`.

**Staging data baseline:** 0 stores, 0 application users, 0 user-role rows and 0 seller-provisioning request rows. Staging lists no deployed Edge Functions. The reviewed source contains `create-seller-account` and a retired `owner-bootstrap`; only the former is in scope, with JWT verification enabled. Required custom secret `SELLER_TEMP_PASSWORD_SECRET` (minimum 32 characters) was not inspected; its presence must be checked without revealing its value before deployment.

**Role-key clarification:** `cashier` remains a technical identifier for the seller role under the owner/seller consolidation migration; it is not an additional business role.

**Advisor triage:** the nine mutable-search-path warnings remain on Staging because their hardening migration is pending. The 49 SECURITY DEFINER, 11 RLS initplan, 3 duplicate-index and 34 multiple-permissive-policy warnings are not blanket-fix instructions; preserve existing least privilege and triage with targeted evidence. No broad policy or index change is included in Staging acceptance.

**Unified acceptance sequence (all still pending authorization):**
1. S0 immutable preflight: confirm project ref, branch/migration hashes, exactly two pending migrations, production guard, backup availability, and custom secret presence without reading its value.
2. S1 apply seller lookup migration, verify exact RPC owner/security/search_path/return shape/EXECUTE ACL and no direct `service_role` access to `public.users`; then apply search_path hardening migration and verify all nine functions, ACLs, triggers and authenticated EXECUTE denials.
3. S2 deploy only `create-seller-account`, keep `verify_jwt=true`, verify runtime configuration, and do not deploy retired `owner-bootstrap`.
4. S3 run real hosted JWT provisioning tests: manual first-owner boundary, owner-only seller creation, malformed/duplicate inputs, idempotency and recovery with exactly one Auth identity and one app profile.
5. S4 run owner/seller negative authorization tests, two-store isolation, seller-vs-owner business boundaries, financial/stock invariants and targeted sync tests with isolated staging fixtures.
6. S5 record sanitized evidence, confirm no unexpected test side effects, and update both living documents.

**Status at this historical preflight checkpoint:** disposable CI was PASS; hosted Staging acceptance was OPEN. This was read-only preparation at that time. Restore rehearsal remains skipped at the user's direction. Flutter source is now present on the reviewed work branch, while device acceptance remains OPEN. The later S1/S2 execution results are recorded below.


### Managed Staging S1 execution result (2026-12-10)

**S0 evidence:** User confirmed a current Staging backup is available and confirmed that `SELLER_TEMP_PASSWORD_SECRET` was created in the `ATACK-PLUS-STAGING` Edge Function Secrets page. The secret value was not requested, read, or exposed. Project rechecked as `ATACK-PLUS-STAGING` / `nrplwdgokhwftysjwzdh`, `ACTIVE_HEALTHY`, PostgreSQL 17.12. Branch `ci/seller-profile-lookup-pg16` was rechecked at commit `3610e6a48758b7578b0f6313e3ccd9103f673833`. The only two pending migrations before S1 were the approved seller lookup and internal search_path hardening migrations. No Production operation was performed.

**S1 — PASS (Staging only):**
1. Applied `20261210140000_seller_profile_lookup_rpc.sql` (Supabase migration ledger name `seller_profile_lookup_rpc`; recorded version `20261210210920`). Catalog verification confirmed function owner `postgres`, SECURITY DEFINER, exact return shape `TABLE(id uuid, store_id uuid, auth_user_id uuid, phone_normalized text)`, fixed `pg_catalog, extensions, public, pg_temp` search_path, EXECUTE granted to `service_role` only, and no EXECUTE for PUBLIC/anon/authenticated. Direct `service_role` SELECT/INSERT/UPDATE/DELETE on `public.users` remained false.
2. Applied `20261210150000_internal_function_search_path_hardening.sql` (ledger name `internal_function_search_path_hardening`; recorded version `20261210210932`). Catalog verification confirmed all nine approved functions remain postgres-owned SECURITY INVOKER functions with fixed `pg_catalog, extensions, public, pg_temp` search_path; anon/authenticated/service_role EXECUTE remain denied and postgres EXECUTE remains available.
3. Executed the focused regression SQL against Staging without SQL error. It covers the nine-function catalog/ACL contract, authenticated EXECUTE-denial attempts, trigger bindings (including the expected 14 updated_at bindings), public-schema CREATE denial, temporary-object shadow resistance, and idempotency first/exact replay/payload-mismatch behavior. The SQL execution returned no rows (the test is assertion/exception based).
4. Re-read the migration ledger: both migrations are recorded as applied.

**Boundary at the S1 checkpoint:** S1 was closed PASS. S2 was subsequently deployed and metadata-verified as recorded in the next addendum. S3/S4 hosted real-JWT acceptance and S5 closeout remain OPEN.


### Managed Staging S2 deployment result (2026-12-10)

**S2 — DEPLOYED / METADATA VERIFIED:** Deployed only the reviewed `create-seller-account` function from branch `ci/seller-profile-lookup-pg16`, including its reviewed relative dependency `provisioning.ts`. The reviewed `supabase/config.toml` explicitly sets `[functions.create-seller-account]` `verify_jwt = true`; the deployed function metadata independently confirms `status=ACTIVE`, `version=1`, and `verify_jwt=true`. Post-deploy listing shows exactly one deployed function: `create-seller-account`. The retired `owner-bootstrap` was not deployed. Required custom secret presence was user-confirmed; no secret value was read or exposed. The source checks the required platform environment variables and rejects a missing/short custom secret before provisioning.

**S3 remains OPEN / blocked at the manual first-owner boundary:** Staging previously had zero application users/stores/roles. The supported first-owner creation is manual; this deployment does not create an owner and no Auth identities, stores, seller records or test fixtures were created. Real-JWT tests cannot start until a dedicated Staging owner identity/store is provisioned through the approved manual first-owner procedure and an authorized owner session is available. Do not use service_role as a substitute for owner/seller JWTs. S4 and S5 remain OPEN. Production remains untouched; no merge/PR was made.


### Flutter client state and next-stage acceptance audit (2026-12-10)

- Reviewed work branch: `ci/seller-profile-lookup-pg16`, head at audit start `0ad7519608169d5d57f5b889f59ce4051451c21c`.
- The GitHub default branch is `main` and does not currently contain `apps/atack_plus_app`. The Flutter client is present on the reviewed work branch (and other feature/repair branches), not in the default production branch. The branches are divergent; no merge, rebase or copy to `main` was performed.
- The reviewed client includes owner/seller login and routing, owner dashboard and business modules, seller sales/returns, SQLite schema version 4, local Outbox/offline store, secure credential storage and a SyncEngine with snapshot, Push, Pull and apply-before-ACK behavior. Corresponding unit/widget tests are present.
- CI workflow definition includes Flutter format/analyze/tests plus Android and Windows debug builds. The recorded successful Flutter workflow is on checkpoint `0c2dccbcd673cccce89fbe3f6a9acecb2027743a`; a fresh Flutter workflow result for the audited head was not established here.
- The user reports that Flutter and the app were previously installed/run on an Android emulator. This audit did not start the emulator, install an APK or independently verify runtime behavior.
- Offline cold-start remains unaccepted: a matching cached account context can be used when Supabase has restored a current user, but the end-to-end behavior from process start without network has not been demonstrated. Local mocked-gateway tests do not prove hosted JWT flows or two-device replay.
- Pre-release items found in source: Android application ID/namespace is still `com.example.atack_plus`; Android label and Windows product metadata still use `atack_plus`; Android release signing remains a TODO. The app README/package description remain generic starter text. Empty placeholder files `cat`, `echo`, `else` and a tracked root file named `-files --others --exclude-standard` are cleanup candidates; none were changed.
- **Next-stage order:** verify local branch/working tree and build configuration without changing them; run Flutter analyze/tests; build and install a Staging-configured debug APK on the existing emulator; verify login/navigation/restart; then, after the dedicated Staging owner/store boundary is satisfied, run real owner/seller JWT, provisioning, device binding, offline restart, Outbox replay and two-device acceptance. Release identity/signing is a later pre-release task.
- **Disposition:** Flutter implementation PRESENT on reviewed work branches; emulator runtime USER-REPORTED / NOT INDEPENDENTLY VERIFIED; Windows runtime NOT RUN; offline cold-start and real two-device sync OPEN; Staging S1 PASS and S2 DEPLOYED per the preceding addenda; S3 BLOCKED until a dedicated Staging first owner/store and authorized owner session exist; Production untouched.

This addendum replaces the report's older present-tense claim that the repository has no Flutter client. Client runtime acceptance remains OPEN; the implementation must not be confused with production readiness.
