# Flutter SQLite Engine Decision

**Status:** Engine selected; adapter integration and lifecycle verification in progress  
**Branch:** `repair/verified-fixes`  
**Scope:** Flutter Foundation only. This decision does not authorize schema conversion, legacy-data migration, business screens, authentication, or production database changes.

## Decision

Use **`sqflite_ffi`** as the Flutter application's SQLite adapter on Android and Windows, with **`sqflite_common_ffi`** as the direct-SQLite test adapter in Flutter tests.

Use `path_provider` to locate the platform's application-support directory and `path` for safe path composition.

## Why this fits ATACK PLUS

1. The project already has a SQL-first SQLite schema with substantial triggers, indexes, foreign keys, checks, and hand-authored migration logic. The sqflite API preserves direct SQL execution and avoids converting the existing schema into generated ORM declarations at this foundation stage.
2. `sqflite_ffi` uses the same sqflite API while bundling SQLite through the `sqlite3` build hooks on Android and Windows. This avoids relying on different system SQLite versions across those two targets.
3. The adapter provides asynchronous database operations and a shared sqflite isolate for Flutter isolates. Database ownership and isolate access will still be centralized by the application database service.
4. `sqflite_common_ffi` can exercise real SQLite behavior in CI/unit tests without requiring an Android emulator or Windows runner for every database test.

Drift was considered. It is capable and supports these platforms, but its generated/type-safe schema layer is not the smallest-risk first step for this repository's existing SQL-first schema. It can be reconsidered later if the repository chooses to adopt generated table/query definitions deliberately.

## Dependency baseline

- Runtime: `sqflite_ffi: ^0.1.1+2`
- Runtime: `path_provider: ^2.1.6`
- Runtime: `path: ^1.9.1`
- Development/test: `sqflite_common_ffi: ^2.4.7`

The Flutter CI workflow resolves and commits the generated lockfile. A successful dependency resolution and platform build are still required before treating this selection as validated.

## Required implementation constraints

- Use one application-owned database service; do not open independent connections from repositories or widgets.
- Resolve the database path under the OS application-support directory, never the process working directory. Keep one stable filename and do not place the database in a temporary/cache folder.
- Initialize Flutter bindings and the selected factory before opening the database. Ensure tests explicitly initialize the FFI factory.
- Enable `PRAGMA foreign_keys = ON` on every newly opened connection and verify it by querying the pragma.
- Set and verify the selected journal/synchronous policy on every connection as appropriate. WAL sidecar handling must be respected for backup/restore and close operations.
- Centralize schema versioning and migrations. A migration must run atomically, preserve the previous database on failure, and record its version only after all checks pass.
- Use parameterized SQL. Keep financial and inventory values as scaled SQLite INTEGER values; never perform money/quantity arithmetic through SQLite REAL or Dart `double`.
- Keep transactions short. The required write-serialization semantics (including whether the adapter starts write transactions with `BEGIN IMMEDIATE`) must be confirmed by an integration test against the selected adapter, not assumed from a generic transaction API.
- Define a single connection/transaction ownership rule. Do not reopen the same file from another isolate with default rollback-on-open behavior while a transaction may be active.
- No schema conversion from `NUMERIC` declarations to scaled `INTEGER` columns in this adapter-selection change.

## Acceptance gates before this foundation unit is closed

1. Dependency resolution and committed lockfile are reproducible.
2. Android debug build and Windows debug build pass with the native SQLite build hooks.
3. A real file database can be created in the application-support directory, closed, reopened, and queried with data intact.
4. The reported SQLite runtime version is recorded and consistent across Android and Windows test runs.
5. Foreign-key enforcement is verified on each connection; a deliberately invalid FK write fails.
6. Transaction commit and rollback are verified, including rollback after an injected exception.
7. Concurrent callers are serialized safely; no nested transaction deadlock or accidental second-connection rollback occurs.
8. A migration fixture proves schema-version progression and atomic failure behavior without touching user data.
9. Restart/reopen and WAL recovery tests pass.
10. Existing fixed-decimal and application tests continue to pass.

## Explicitly out of scope

- Converting the current SQLite schema's `NUMERIC` columns.
- Migrating any existing user database or production data.
- Implementing the outbox/sync protocol, repositories, sales, inventory, accounting, or UI.
- Changing Supabase/PostgreSQL or deploying anything remotely.

## External compatibility references

- sqflite_ffi package documentation: https://pub.dev/packages/sqflite_ffi
- sqflite_common_ffi package documentation: https://pub.dev/packages/sqflite_common_ffi
- sqlite3 bundled native platform support: https://pub.dev/packages/sqlite3
