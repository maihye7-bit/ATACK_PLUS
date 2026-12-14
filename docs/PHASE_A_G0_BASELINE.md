# Phase A — G0 baseline record (2026-12-14)

**Purpose:** record the state of the repository before the first repair in this batch, and state exactly what could and could not be captured.
**Branch:** `work/phase-a-foundation`.
**Result:** code baseline captured. Database backup and restore proof **BLOCKED** in this environment.

## 1. Git rollback point

| Item | Value |
|---|---|
| Branch | `work/phase-a-foundation` |
| Starting commit (HEAD) | `a41be5604593f98a7c2a32bbb9a599f033e5b3a8` |
| Starting tree | `d8ff723c2a86578eec0b06407249a3dee14eb661` |
| Commit date | 2026-12-14 07:09:34 +0000 |
| Remote `work/phase-a-foundation` | `a41be5604593f98a7c2a32bbb9a599f033e5b3a8` (equal to local) |
| Remote `main` (not touched) | `66ea0d99769a92ee7c3e66455e5816156302ff98` |
| Working tree before changes | clean |

The rollback point for code is `a41be5604593f98a7c2a32bbb9a599f033e5b3a8`. No merge, no rebase, no force push.

## 2. File fingerprints

Manifest: `docs/baselines/phase-a-g0-20261214-file-manifest.sha256`.

| Item | Value |
|---|---|
| Entries in the manifest | 67 |
| Manifest SHA-256 | `ec9a5ded1d04003e1777ba7f046d96633df15f20e8463be706b49d1968877bf1` |

Covered files:

- All 50 files in `supabase/migrations/*.sql`.
- All 6 files in `.github/workflows/*.yml`.
- `tests/apply-migrations.sh`, `apps/atack_plus_app/pubspec.lock`, `apps/atack_plus_app/.fvmrc`.
- The five Flutter files that this batch can touch: `sync_engine.dart`, `owner_operation_queue.dart`, `owner_business_module_page.dart`, `offline_store.dart`, `atack_database.dart`.
- The three Flutter test files that this batch can extend.

The manifest was produced before any edit in this batch. Run `sha256sum -c docs/baselines/phase-a-g0-20261214-file-manifest.sha256` to see which files changed after the baseline.

## 3. Environment inventory

| Tool | State |
|---|---|
| `sha256sum` | available |
| `psql` | missing |
| `pg_dump` | missing |
| `docker` | missing |
| `supabase` CLI | missing |
| `flutter` | missing |
| `dart` | missing |
| `sqlite3` CLI | missing |
| Database credentials in the environment | none |

Flutter is pinned to `3.50.3` in `apps/atack_plus_app/.fvmrc`. The CI workflow reads that file.

## 4. Database backup — status BLOCKED

The approved step asks for a fresh backup of the test database, a readability check and a SHA-256 of the backup file.

This cannot be done in this environment:

1. There is no PostgreSQL client (`psql`, `pg_dump`) and no Docker.
2. There are no database credentials or connection strings.
3. The only database the repository tests use is created fresh inside each CI run. It is deleted when the run ends, so a backup of it has no value.
4. The managed Staging and Production databases are not reachable from here. No command in this batch touches them.

Mitigation used instead:

- The database is **not** modified by this batch. G0, A, B, C and D change source files, test files, workflow files and documents only. No migration is added, applied or re-run.
- Code state is restorable from `a41be56`.
- The complete migration chain is checked against the fingerprints in §2, so a later comparison can prove that no migration file changed.

Procedure to close G0 when database access exists (needs a separate approval and a machine with `pg_dump`):

1. `pg_dump --format=custom --file=atack_plus_test_20261214.dump "$DATABASE_URL"`.
2. Record `sha256sum atack_plus_test_20261214.dump` and the file size.
3. Prove readability: `pg_restore --list atack_plus_test_20261214.dump | wc -l` must be greater than zero.
4. Record the applied migration list: `select version from supabase_migrations.schema_migrations order by version;` and compare it with the 50 files in `supabase/migrations`.
5. Store the dump and its hash outside the repository; do not commit a database dump.

## 5. What G0 closes and what it leaves open

| Requirement | State | Reason |
|---|---|---|
| Git rollback point recorded | CLOSED | Commit `a41be56`, tree and remote equality recorded above |
| Reference files hashed | CLOSED | 67-entry manifest with its own SHA-256 |
| Migration list frozen | CLOSED | 50 migration files hashed; no migration edited in this batch |
| Test-database backup taken | **BLOCKED** | No database client and no credentials in this environment |
| Backup readability / restore proof | **BLOCKED** | Same reason |
| Database inventory captured | **BLOCKED** | Same reason |

The board must treat G0 as **partially closed**. The repository part is closed. The database part needs a run in an environment with database access, and that run needs its own approval.
