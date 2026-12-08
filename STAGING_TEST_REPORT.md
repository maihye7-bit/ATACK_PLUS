# ATACK PLUS — Staging Readiness & Two-Device Test Report

> **Purpose:** evidence-based record for the Staging readiness gates A–E.
> **Safety rule:** this report must contain no passwords, database URLs with credentials, service-role keys, publishable/anon keys, JWTs, or customer-identifying production data.

## Run metadata

- Date started (UTC): `YYYY-MM-DD`
- Repository: `maihye7-bit/ATACK_PLUS`
- Branch: `feature/phase-2b-sync-diagnostics`
- Tested commit SHA: `<full SHA>`
- Tester: `<name/role>`
- Report status: `NOT STARTED | IN PROGRESS | BLOCKED | PASSED | FAILED`
- Evidence directory / artifact links: `<links; no secrets>`

## Non-negotiable safeguards

- [ ] Confirm every command targets the intended environment before execution.
- [ ] Production is read-only during this process; no schema changes, test writes, or application tests against Production.
- [ ] Never use Production credentials or keys in Staging, local test clients, CI, or this report.
- [ ] Do not restore Production data into Staging. Restore into a separate, access-restricted temporary database only.
- [ ] Treat any restored Production data as sensitive: restrict access, disable outbound integrations/jobs, and sanitize or securely remove the temporary copy after verification.
- [ ] Do not run `supabase db push`, migrations, or destructive commands until the relevant gate has been reviewed and explicitly approved.
- [ ] Do not use `supabase db reset --remote`.
- [ ] Record exact command, target identity, timestamp, exit status, and redacted output for each operation.

---

## Gate A — Production backup and verified restore (mandatory)

**Important:** the November 2026 `atack_plus_test` dump is a local test-database backup. It does not satisfy this gate.

### A1. Identify the Production source

- Production project ref (verify, do not infer): `<ref>`
- Database host / connection type (host only; no credentials): `<direct | pooler | other>`
- Backup method and official documentation/version: `<details>`
- Backup scope: `<PostgreSQL database; separately list Storage objects or other services if applicable>`
- Backup started/completed (UTC): `<timestamps>`

### A2. Create and verify a fresh backup

- [ ] Backup generated from the verified Production source using the supported Supabase/PostgreSQL backup method.
- [ ] File path (secure location, not committed to Git): `<path>`
- [ ] File size: `<bytes>`
- [ ] SHA-256: `<hash>`
- [ ] Backup tool/version: `<pg_dump or Supabase backup method + version>`
- [ ] Exit status: `<0 / failure>`
- [ ] Backup listing/format validation completed (e.g. `pg_restore --list` when using custom-format pg_dump).
- [ ] Backup scope limitations documented (database vs Storage objects, Auth, functions, secrets, and other services).

Example only for a PostgreSQL custom-format dump, **after** confirming the correct direct connection and supported Supabase method. Supply credentials securely (for example, an interactive prompt or protected secret manager); never put them in this file or shell history:

```bash
umask 077
BACKUP_FILE="atack_plus_prod_$(date -u +%Y%m%dT%H%M%SZ).dump"
pg_dump --format=custom --no-owner --no-acl --file="$BACKUP_FILE" "$PROD_DATABASE_URL"
pg_restore --list "$BACKUP_FILE" >/dev/null
sha256sum "$BACKUP_FILE"
```

### A3. Restore into a separate temporary database

- Temporary restore target identity (not Production, not Staging): `<host/database label; no credentials>`
- Restore started/completed (UTC): `<timestamps>`
- Restore command/tool version: `<redacted command and version>`
- Exit status: `<0 / failure>`
- [ ] Restore completed with error-on-failure enabled.
- [ ] Restored database is isolated; outbound jobs, webhooks, email/SMS, and integrations are disabled.
- [ ] Access to the restored copy is restricted.
- [ ] No writes were made to Production.

Example only for a custom-format dump and a separately provisioned empty temporary database:

```bash
pg_restore --exit-on-error --no-owner --no-acl --dbname="$RESTORE_DATABASE_URL" "$BACKUP_FILE"
```

### A4. Validate the restored copy

Run checks against the **temporary restored database only**. Adapt table names to the actual schema; do not assume `public.users` exists.

- [ ] Required schemas and expected application tables exist.
- [ ] Key row counts recorded for agreed non-sensitive tables (stores, products, invoices, invoice items, stock movements, journal entries).
- [ ] Referential-integrity checks pass.
- [ ] Financial/inventory consistency checks pass, or discrepancies are documented.
- [ ] Application-critical functions, triggers, and RLS policies are present as expected.
- [ ] Restore validation evidence is saved without exposing personal or financial data.

| Check | Expected / acceptance rule | Actual result | Evidence |
|---|---|---|---|
| Required schemas/tables | Matches documented schema | | |
| Key table row counts | Plausible and reconciled | | |
| Foreign-key integrity | No unexpected violations | | |
| Inventory reconciliation | Agreed balances reconcile | | |
| Journal balance | Debits equal credits per journal | | |
| Critical functions/triggers/RLS | Present and valid | | |
| Restore application smoke test | Completes successfully | | |

**Gate A decision:** `PENDING | PASSED | FAILED`  
Reviewer / date: `<name, UTC date>`  
Evidence: `<links>`

> Gate A is PASSED only after a fresh Production backup has been validated and successfully restored into the isolated temporary database. A file existing or listing successfully is not enough.

---

## Gate B — Independent Staging project

- [ ] Staging project identity verified in Supabase Dashboard.
- Project name: `ATACK-PLUS-STAGING`
- Project ref: `<staging ref>`
- Project URL (URL only; no key): `https://<staging-ref>.supabase.co`
- [ ] Production and Staging project refs are different.
- [ ] Production and Staging URLs are different.
- [ ] Staging credentials/keys are independently generated and stored only in the approved secret store.
- [ ] No Production key is used by Staging clients, CI, or local commands.
- [ ] Staging starts with synthetic/test data; no raw Production restore is loaded into it.
- [ ] Auth, email/SMS, webhooks, scheduled jobs, and external integrations are configured safely for test use.

| Item | Production identity (redacted) | Staging identity (redacted) | Different? |
|---|---|---|---|
| Project ref | | | |
| Project URL | | | |
| Publishable/anon key fingerprint only (never key) | | | |
| Database target fingerprint/host | | | |

**Gate B decision:** `PENDING | PASSED | FAILED`  
Evidence: `<links>`

---

## Gate C — Migration and database verification on Staging

**Preflight — read-only**
- [ ] Confirm current Git branch and full commit SHA.
- [ ] Confirm `supabase/config.toml` does not silently point to Production.
- [ ] Confirm the linked project ref is exactly the Staging ref.
- [ ] Inspect remote migration history and compare it with migration files in the tested commit.
- [ ] Investigate any missing, extra, or divergent migration before applying anything.
- [ ] Confirm a Staging-specific recovery/backup plan.

**Apply**
- [ ] Explicit approval recorded before any remote migration.
- [ ] Supabase CLI version recorded.
- [ ] Link target re-verified immediately before applying.
- [ ] Migrations applied through Supabase CLI only.
- [ ] No SQL Editor copy/paste of migration files.
- Command and redacted output: `<evidence>`
- Start/end UTC: `<timestamps>`
- Exit status: `<status>`

**Verify — execute against Staging only**

Do not compare only counts. Compare the complete ordered migration version/name set from the repository with the remote migration history, and explain any intentional difference.

```sql
-- Migration history (confirm the history table/schema for this Supabase project)
SELECT *
FROM supabase_migrations.schema_migrations
ORDER BY version;
```

Verify actual function signatures against the migrations and expected RPC contract. Do not assume a function is correct merely because its name exists.

```sql
SELECT n.nspname AS schema_name,
       p.proname,
       pg_get_function_identity_arguments(p.oid) AS identity_arguments,
       pg_get_function_result(p.oid) AS result_type
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE p.proname IN (
  'apply_outbox_operation',
  'get_unsynced_records_page',
  'acknowledge_sync_cursor',
  'process_sale_invoice'
)
ORDER BY n.nspname, p.proname, identity_arguments;
```

Check RLS only for tables that actually exist; the table list below is provisional and must be reconciled with the current schema.

```sql
SELECT n.nspname AS schema_name,
       c.relname,
       c.relrowsecurity,
       c.relforcerowsecurity
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public'
  AND c.relkind IN ('r', 'p')
  AND c.relname IN (
    'invoices', 'customer_ledgers', 'stock',
    'sync_outbox', 'general_ledger'
  )
ORDER BY c.relname;
```

Additional checks:
- [ ] RLS policies and grants reviewed, not just the RLS-enabled flag.
- [ ] SECURITY DEFINER functions reviewed for safe `search_path`, ownership, and execute grants.
- [ ] Critical triggers and constraints verified.
- [ ] Cross-store isolation and seller/owner authorization tests pass.
- [ ] No unexpected schema drift.

**Gate C decision:** `PENDING | PASSED | FAILED`  
Evidence: `<links>`

---

## Gate D — Run the actual application on two devices

- [ ] Confirm the Flutter build uses only Staging URL and Staging publishable/anon key through `--dart-define` or the approved secure configuration.
- [ ] Confirm no secrets are printed in logs or committed.
- [ ] Device 1: model / OS / app build / role: `<seller device details>`
- [ ] Device 2: model / OS / app build / role: `<owner device details>`
- [ ] Both devices use the same Staging project and intended test store.
- [ ] Device identity and token lifecycle tested.
- [ ] Local SQLite persistence verified across app restart.
- [ ] Offline queue and recovery behavior verified.
- [ ] Record app version, tested commit, and build configuration fingerprint (not secrets).

**Gate D decision:** `PENDING | PASSED | FAILED`  
Evidence: `<links>`

---

## Gate E — Two-device end-to-end scenarios

Use synthetic Staging accounts and products only. Capture UTC timestamps, device label, role, operation ID, invoice ID, and redacted logs/evidence. Never include access tokens.

| # | Scenario | Device / role | Operation ID | Invoice ID | Acceptance criteria | Actual result / evidence | Status |
|---|---|---|---|---|---|---|---|
| 1 | Disconnect internet | Seller device | N/A | N/A | App remains usable; no data loss or crash | | |
| 2 | Create sale offline | Seller device | | | Local invoice and outbox operation persist; status is pending | | |
| 3 | Force-close and reopen app offline | Seller device | | | Invoice and pending operation remain intact; no duplicate local invoice | | |
| 4 | Restore internet | Seller device | | | Sync resumes safely; operation is delivered | | |
| 5 | Verify server acceptance | Staging DB/API | | | One accepted operation and one intended invoice; server acknowledgement is valid | | |
| 6 | Verify owner visibility and seller isolation | Owner + second seller account | | | Owner sees the sale; unrelated seller cannot read another seller's restricted data | | |
| 7a | Replay exact same operation ID and exact same payload | Seller device / controlled test client | | | Idempotent replay is acknowledged (e.g. replayed=true); no duplicate invoice, stock movement, payment, allocation, ledger row, or journal entry | | |
| 7b | Reuse same operation ID with a changed payload | Controlled test client | | | Rejected as an idempotency/payload conflict; original transaction remains unchanged | | |
| 8 | Reconcile inventory and accounting | Staging DB | | | Before/after quantities and balances reconcile; expected journal is balanced; no duplicate financial or inventory effects | | |

### Evidence required for scenario 8

Record before-and-after snapshots for:
- Product stock by store and warehouse/location.
- Stock movements associated with the invoice/operation.
- Invoice and invoice-item counts and totals.
- Customer balance/ledger entries.
- Payments and payment allocations.
- Journal entries and journal lines for the sale source.
- Debit total equals credit total for each relevant journal entry.
- Replaying the same operation causes **zero additional business effects**.

Use schema-verified SQL for the current migration set. Do not paste guessed table/column names into this report as authoritative queries. Attach the exact reviewed queries and redacted results as evidence.

**Gate E decision:** `PENDING | PASSED | FAILED`  
Evidence: `<links>`

---

## Defects, deviations, and follow-up

| ID | Gate/scenario | Observed behavior | Expected behavior | Severity | Evidence | Resolution commit | Retest result |
|---|---|---|---|---|---|---|---|
| | | | | | | | |

## Final decision

| Gate | Status | Reviewer | Evidence |
|---|---|---|---|
| A — Backup and verified restore | PENDING | | |
| B — Independent Staging | PENDING | | |
| C — Migrations and DB verification | PENDING | | |
| D — Two-device app setup | PENDING | | |
| E — End-to-end scenarios | PENDING | | |

- Overall Stage 2C status: `NOT CLOSED`
- Closure decision: `PENDING`
- Approved by / date (UTC): `<name/date>`
- Tested commit SHA: `<full SHA>`

**Closure rule:** Stage 2C is closed only when gates A–E are all PASSED with reviewable evidence. Green CI alone does not close hosted Staging validation and does not establish Production readiness.
