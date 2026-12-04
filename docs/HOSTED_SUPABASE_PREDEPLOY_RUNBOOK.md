# Hosted Supabase Pre-deployment and Recovery Runbook

**Status:** 42 production migrations applied; seller function not deployed
**Last updated:** 2026-12-04
**Target reference:** `nstfwjvvdpzppkpnatfj`

## Important identity distinction

The Supabase CLI `project_id` in `supabase/config.toml` identifies this local
project; it does not itself link the repository to a hosted project. The CLI
link was completed with version 3.4.0, and the ignored
`supabase/.temp/project-ref` was verified to match this target. CLI identified
the target as `ATACK-PLUS` in `production`.

## Required gates

- Confirm in the Supabase Dashboard that the target reference and environment
  are correct. Do not infer this from DNS or `project_id`.
- Keep all credentials in the Supabase CLI's secure credential store or a
  protected local credential file. Never put database passwords, access tokens,
  service-role keys, or seller-password secrets in Git, command transcripts, or
  this document.
- Do not use `supabase db pull` as a read-only preflight: it can update the
  hosted migration history and write local files.
- The migration push recorded above is complete. Do not run any remaining
  hosted operation below (backup/restore, secret configuration, or function
  deployment) without separate approval.

## Recorded completed work

- `supabase migration list --linked` reported 42 local migrations and no remote
  migration versions before the push.
- After explicit approval, `supabase db push --linked --yes` applied exactly 42
  migrations. A subsequent `supabase migration list --linked` confirmed all
  42 local versions match the remote history, from
  `20261202160000` through `20261202164000`.
- No Edge Function was deployed, no project secret or Auth setting was changed,
  and no owner or seller account was created.

The CI-only adapter `tests/apply-migrations.sh` contains test fixtures and must
not be used against the hosted project. The successful disposable CI runs remain
prior evidence, not hosted acceptance.

## Remaining preparation and gates

### 1. Backup status

No verified production backup or isolated restore exists. Supabase CLI 3.4.0
help identifies the default `db dump` as a schema dump; its `--data-only` option
is a separate data-only mode. The observed dry-run excluded `auth` and
`storage` schemas and printed no archive, so it was not a complete backup.
Storage object files are separate from database data.

The dry-run also reported that it was initializing a login role. No conclusion
was established about whether that temporary role was subsequently removed;
do not treat that run as evidence of a side-effect-free backup or as a backup
artifact. The protected PostgreSQL backup and isolated-restore procedure below
is still only a template.

### 2. Backup and isolated restore

Before future external changes, inspect **Database > Backups** in the Dashboard
and confirm the plan's
available backup retention and restore points; daily backups and PITR
availability depend on the plan and project configuration.

For an additional logical PostgreSQL archive, use a PostgreSQL client compatible
with the server's major version. Obtain connection fields from the Dashboard,
and provide the password only through a protected `PGPASSFILE`/credential
store—not in a command argument or shell history. Store the archive outside the
repository on encrypted, access-controlled storage:

```powershell
$backupRoot = Join-Path $env:USERPROFILE 'ATACK_PLUS-secure-backups'
New-Item -ItemType Directory -Force -Path $backupRoot | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backupFile = Join-Path $backupRoot "nstfwjvvdpzppkpnatfj-$stamp.dump"

# Set PGHOST, PGPORT, PGDATABASE, PGUSER, PGPASSFILE and PGSSLMODE=require
# from the Dashboard/secure credential store; do not print their values.
pg_dump --format=custom --no-owner --no-acl --file $backupFile
if ($LASTEXITCODE -ne 0) { throw 'pg_dump failed; backup is not verified.' }

$restoreList = & pg_restore --list $backupFile
if ($LASTEXITCODE -ne 0) { throw 'Archive listing failed; backup is not verified.' }
$restoreList | Set-Content "$backupFile.list"
Get-FileHash $backupFile -Algorithm SHA256
```

An archive listing and hash prove only that the file is readable and unchanged;
they do **not** prove a successful restore. A database dump can contain Auth
user data and other sensitive records. Keep it private. Database backups do not
include Storage object files, Edge Function deployments/secrets, or all project
settings.

Rehearse restore only in an isolated target:

Do not restore over the source project. Before any restore, obtain separate
approval to create/use an isolated target and to copy the data. A full project
clone can copy Auth accounts and data; Supabase documents that some extensions
may start external jobs immediately after a clone. Do not clone until those
side effects and data-handling requirements have been reviewed.

For a **fresh, isolated, compatible PostgreSQL target** only, configure
`PGHOST`, `PGPORT`, `PGDATABASE`, `PGUSER`, `PGPASSFILE` and `PGSSLMODE=require`
for that target, then:

```powershell
pg_restore --exit-on-error --no-owner --no-acl --dbname postgres $backupFile
if ($LASTEXITCODE -ne 0) { throw 'Isolated restore failed; do not accept the backup.' }
```

Validate the restored schema, required extensions, RLS/grants, Auth behavior,
and application invariants. A successful `pg_restore` alone is not acceptance.
The platform's “Restore to a New Project” option is another possible rehearsal,
but it creates a hosted project, copies Auth data, has plan requirements, and
requires separate approval. No backup or restore has been performed for this
project.

### 3. Prepare `create-seller-account` for a separately approved deployment

The function source and `verify_jwt = true` local configuration already exist.
The previous Supabase Auth integration CI run tested owner-managed seller
provisioning in disposable local Supabase; it did not deploy to this project.
Before any future deployment, configure the custom
`SELLER_TEMP_PASSWORD_SECRET` (at least 32 characters of cryptographically
random material) through a protected secret mechanism. Never place it in Git or
the Flutter app. Supabase's server-side `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and
`SUPABASE_SERVICE_ROLE_KEY` must remain server-side.

Only after separate approval, deploy the named function—not all functions:

```powershell
# <protected-env-file> must contain only SELLER_TEMP_PASSWORD_SECRET.
supabase secrets set --project-ref nstfwjvvdpzppkpnatfj --env-file <protected-env-file>
supabase functions deploy create-seller-account --project-ref nstfwjvvdpzppkpnatfj
```

Do **not** deploy `owner-bootstrap` or set either of its enabling flags. It is a
retired CI prototype, not the owner-creation path. Creating the first owner via
Dashboard and running `docs/OWNER_ACCOUNT_MANUAL_PROVISIONING.sql` are separate
operations requiring separate explicit approval.

## Current capability and evidence

The Supabase CLI 3.4.0 is available through npm's local cache and the project
link and migration history were verified as described above. `psql`, `pg_dump`,
`pg_restore`, and Docker were not available on this workstation. No complete
backup or isolated restore was executed; no function deployment, production
secret configuration, or real account creation was performed.

References:

- [Supabase CLI config](https://supabase.com/docs/guides/local-development/cli/config)
- [Supabase database backups](https://supabase.com/docs/guides/platform/backups)
- [Restore to a new project](https://supabase.com/docs/guides/platform/clone-project)
