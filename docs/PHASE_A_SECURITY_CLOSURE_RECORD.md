# Phase A — D: security and relationship closure record

**Status:** Closure record prepared. Two items remain **BLOCKED** (live catalog export, G1 data sign-off).
**Branch:** `work/phase-a-foundation`. **Date:** 2026-12-14.
**Starting commit:** `a41be5604593f98a7c2a32bbb9a599f033e5b3a8`.

## 1. Why this record exists

The Phase 1 audit and the implementation plan (item 11) ask for a written decision on three security-linter findings:

1. 49 `SECURITY DEFINER` functions.
2. 9 functions with a mutable `search_path` (the hardening was applied for the approved nine).
3. 5 RLS tables without direct policies.

These numbers came from a read-only triage of one database, not from the repository. This record states the decision, the control that enforces it, and what still cannot be proven from this environment.

## 2. Method and limits

| Available here | Not available here |
|---|---|
| Read every migration, test and workflow in the repository | Run `psql` against any database |
| Read the CI workflows that enforce the invariants | Export the live catalog |
| Read the regression SQL that asserts the invariants | Reach Staging or Production |

So this record is a **design and control record**, not a catalog dump. A catalog dump needs a machine with database access.

## 3. Item 1 — 49 `SECURITY DEFINER` functions

**Decision: accepted as intended design, with a control.**

Reason: the application contract is RPC-only for business writes. Direct table writes are revoked from `authenticated` for financial, inventory, audit and synchronization state. A `SECURITY DEFINER` function is the entry point that checks the caller, the store, the permission and the device.

Control that enforces the decision — `tests/phase3-security-catalog-regression.sql` (182 lines, run by the SQL workflow) fails the build when:

1. Any `SECURITY DEFINER` function in `public` has no fixed safe `search_path`.
2. `PUBLIC` can execute a `SECURITY DEFINER` function.
3. `anon` can execute a `SECURITY DEFINER` function.
4. After the hardening migration, `PUBLIC` or `anon` can execute any function in `public` or `extensions`.
5. A protected table grants write privilege to `authenticated`.
6. A master table lacks the restrictive DELETE denial.

Supporting controls in the same workflow: `phase3-security-regression.sql`, `phase3-rbac-read-regression.sql`, `phase3-rbac-role-matrix-regression.sql`, `phase3-audit-security-regression.sql`, `phase3-user-account-security-regression.sql`, `phase3-user-role-device-regression.sql`, `phase3-sync-pull-rbac-regression.sql`, `phase3-device-credential-regression.sql`, `phase7-owner-seller-security-and-pricing-regression.sql`.

Remaining gap, stated plainly: a line-by-line business-logic review of all 49 bodies was **not** done in this batch, and the current live count was **not** re-derived. The catalog query in §7 produces the exact list.

## 4. Item 2 — 9 functions with a mutable `search_path`

**Decision: closed for the approved nine.**

- Migration `20261202162400_phase3_security_catalog_hardening.sql` sets `search_path = public, pg_temp` on every `SECURITY DEFINER` function in `public` and revokes `PUBLIC`/`anon` execution.
- Migration `20261210150000_internal_function_search_path_hardening.sql` covers the internal functions added later.
- `tests/phase3-internal-search-path-regression.sql` (260 lines) asserts the internal-function contexts. The same test is re-run after the Stage 7 hardening step in the SQL workflow.

**Limit:** this proves the migration text and the regression, not the live catalog. §7 closes that.

## 5. Item 3 — 5 RLS tables without direct policies

**Decision: accepted, because access is RPC-only.**

RLS is enabled on every public table — the catalog regression fails the build otherwise. A table with RLS enabled and no policy denies all direct client access. That is the intended state for internal synchronization and evidence tables: the client reaches them only through a `SECURITY DEFINER` RPC that checks the store, the role and the device.

Control: the catalog test requires RLS on every public table and requires that `authenticated` holds no direct write privilege on protected tables. `tests/phase3-sync-pull-rbac-regression.sql` (332 lines) proves the Pull RPC applies the owner/seller read contract, so "no direct policy" does not mean "no controlled read".

**Limit:** the five table names were not re-derived from the live database. §7 produces them.

## 6. G1 — relationship matrix sign-off

Requested step: adopt the relationship matrix G1 after review against the intended Staging data.

| Part | State |
|---|---|
| Matrix content (referencing table/column, referenced key, store ownership source, protection, NULL behaviour) | Present in `docs/PHASE1_REPAIR_001_SAME_STORE_INTEGRITY_REPORT.md`, `docs/PHASE1_REPAIR_002_EXTENSION_SAME_STORE.sql` and `docs/PHASE1_REPAIR_003_SYNC_AUDIT_SAME_STORE.sql` |
| Negative and positive automated tests | PASS in SQL CI (composite same-store rejection, valid same-store, cross-store device, tombstone identity, parent/child concurrency) |
| Review against real Staging/legacy data | **BLOCKED** — no Staging access from this environment |

**Decision recorded:** G1 is adopted as the design baseline. G1 is **not closed**, because closing it needs the legacy-data preflight to run against the intended Staging dataset. That run is not authorized in this batch.

## 7. What closes the remaining items

Run these read-only queries on the target database and attach the output to this record. They change nothing.

```sql
-- 1. Every SECURITY DEFINER function with its search_path and EXECUTE grants.
SELECT n.nspname, p.proname, pg_get_function_identity_arguments(p.oid) AS args,
       p.prosecdef, COALESCE(array_to_string(p.proconfig, '; '), '(none)') AS config
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
 WHERE n.nspname = 'public' AND p.prosecdef
 ORDER BY p.proname;

-- 2. Functions whose search_path is not fixed.
SELECT n.nspname, p.proname, pg_get_function_identity_arguments(p.oid) AS args
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
 WHERE n.nspname IN ('public','extensions')
   AND (p.proconfig IS NULL OR NOT EXISTS (
         SELECT 1 FROM unnest(p.proconfig) c WHERE c LIKE 'search_path=%'))
 ORDER BY 1,2;

-- 3. Tables with RLS enabled and no policy.
SELECT c.relname
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = 'public' AND c.relkind = 'r' AND c.relrowsecurity
   AND NOT EXISTS (SELECT 1 FROM pg_policy pol WHERE pol.polrelid = c.oid)
 ORDER BY c.relname;
```

## 8. Status summary

| Item | Status |
|---|---|
| `SECURITY DEFINER` decision recorded | **CLOSED** (design + enforced control) |
| Mutable `search_path` decision recorded | **CLOSED** for the approved set, live confirmation pending |
| RLS-without-policy decision recorded | **CLOSED** (design + enforced control) |
| Live catalog export attached | **BLOCKED** |
| G1 adopted | **CLOSED** |
| G1 closed against Staging data | **BLOCKED** |
| Automated security suites on the current head | **PASS** in SQL CI and Auth CI; run ids are recorded in the batch report |
