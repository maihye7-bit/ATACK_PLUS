# Branch consolidation report — Phase A and B1

This report records the approved transfer work. The base is
`integration/unified-pg16-phase-b-owner-auth` at commit `6ab7119`.
The work branch is `work/phase-a-foundation`. No branch was merged,
deleted or archived. `main` and Production are not touched.

## 1. Recorded branch heads (before Phase A)

Captured before any change. These are the rollback points.

| Branch | SHA |
| --- | --- |
| main | 66ea0d9 |
| integration/unified-pg16-phase-b-owner-auth | 6ab7119 |
| integration/pg16-unified-merge-20261212 | 8842437 |
| integration/pg16-phase-b-owner-login | 3ca5de8 |
| integration/phase-b-owner-login | e5c70f4 |
| repair/verified-fixes | 064c506 |
| fix/phase-zero-stabilization | d66a2ca |
| fix/sync-reliability | 76775ae |
| fix/phase-b-regression-bundle | 55a8d8e |
| fix/owner-email-login | 71c88f8 |
| fix/owner-email-login-clean | 2734ae4 |
| feature/phase-b-owner-dashboard | 69c9fb1 |
| feature/phase-2b-sync-diagnostics | b5d9dba |
| ci/seller-profile-lookup-pg16 | ec00b1f |

## 2. Group A record

| Item | Status | Files | Reason |
| --- | --- | --- | --- |
| A1 pin Flutter in one file | Already present | `apps/atack_plus_app/.fvmrc` (`3.50.3`) | Came from commit `d38a785` |
| A1 remove stray files | Already present | `apps/atack_plus_app/{cat,echo,else}` are gone | Came from commit `d38a785` |
| A1 one Flutter version in CI | Verified | All six workflows read `flutter-version-file: apps/atack_plus_app/.fvmrc`; no `flutter-version:` key or `3.50.x` string remains in `.github/workflows` | Single source of truth |
| A2 restore `flutter-ci.yml` | Added | `.github/workflows/flutter-ci.yml` | The file was missing on this branch. Coverage is back: analyze, full test run, Android APK build, Windows release build, artifact upload |
| A2 Windows setup fix | Added | `flutter-ci.yml` | The Windows job installs `unzip` before Flutter setup |
| A3 analyzer notes | No change needed | none | `flutter analyze --no-pub` = `No issues found!` on this branch |
| A3 formatting drift | Fixed | `lib/src/fixed4.dart`, `lib/src/fixed_decimal.dart`, `test/fixed4_test.dart`, `test/fixed_decimal_sqlite_codec_test.dart`, `test/fixed_decimal_test.dart` | `dart format --set-exit-if-changed lib test` failed on these five files. No logic change |

Group A commit: `8fd56c2`.

## 3. Why this base branch

The base is `integration/unified-pg16-phase-b-owner-auth` at `6ab7119`,
not `integration/pg16-unified-merge-20261212` at `ef87772`.

Facts that support the choice:

1. No database difference. `git diff --name-only HEAD...ef87772` lists no
   file under `supabase/`. So no migration, RPC or RLS fix exists only in
   `ef87772`.
2. The base is newer for the app. `ef87772` has no `.fvmrc`, still has the
   stray `cat`, `echo` and `else` files, and has no sync stage labels
   (`_stageTitle` / `_stageStatus`). The base has all of them.
3. The base is newer for owner login. Its commit `4652fb2` uses the real
   owner email in the seller recovery test. `ef87772` has `ef87772` "Use a
   neutral owner email fixture", which is the older test shape.
4. The 21 commits that only exist in `ef87772` have no identical patch in
   the base (`git cherry` shows `+`). Their subjects are "Integrate Phase B
   tests", owner email login, CI and the progress document. The base carries
   newer replacements for the same areas. The files that differ are Dart UI,
   Dart tests, workflows and docs. No fix is lost, because the base keeps a
   newer version of each area.
5. Evidence that the base is healthy: the whole Flutter test suite passes on
   the base (see section 6).

## 4. B1 record — Outbox contract

### 4.1 SQL contract (checked before any test change)

| Contract point | SQL | Dart | Result |
| --- | --- | --- | --- |
| `create_outbox_entry` argument names | `p_store_id, p_device_id, p_table_name, p_operation, p_record_uuid, p_idempotency_key, p_record_json, p_device_token` (`20261202163100_device_credential_binding.sql`) | Same eight keys in `sync_engine.dart` `_applyGenericPush` | Match |
| `apply_outbox_operation` argument names | `p_outbox_id, p_device_id, p_device_token` | Same three keys | Match |
| Sync Outbox ID type | `RETURNS UUID` | Client rejects a non-string or empty ID | Match |
| Device credential | Both functions call `assert_sync_device_credential` | Token sent on both calls | Match |
| Allowed generic tables | `v_allowed_tables` includes `products`, `customers`, `suppliers` | `genericPushTable` uses the same three names | Match |
| Transaction-derived tables | The function rejects invoices, stock, ledgers and payments for generic row sync | Those types use dedicated RPCs | Match |
| Permission per table | `customers` needs `customers.write`, `suppliers` needs `suppliers.write` | No client change needed | Match |
| Device token by RPC | `process_sale_invoice` and `process_sale_return` take a credential overload; stock, transfer and inventory RPCs read `device_id` and `device_token` from the payload | Enum marks sale and return as RPC parameters, and stock, transfer and inventory as payload | Match |

No SQL or RPC change is needed. The audit found no real defect in the
database contract.

### 4.2 Test change

The test `pushes each Outbox type to its explicit RPC contract` was weak.
It kept only the last `create_outbox_entry` call and the last
`apply_outbox_operation` call. It could not show that each operation type
reaches its own route.

The test now:

1. Records one Outbox call per table and operation pair.
2. Asserts one route per generic Push type.
3. Asserts the exact argument name set for `create_outbox_entry` and
   `apply_outbox_operation`, so a rename in SQL breaks the test.
4. Asserts store ID, device ID, device token, record UUID, idempotency key
   and record JSON for every generic Push type.
5. Asserts the Outbox ID from `create_outbox_entry` is the ID passed to
   `apply_outbox_operation`, with the same device credential.

No expectation was loosened. The test is stricter than before.

## 5. Commits moved or excluded

| Commit | Decision | Reason |
| --- | --- | --- |
| `8fd56c2` | New (group A) | Restore CI, format drift, add this report |
| Outbox test change | New (group B1) | Stricter Outbox contract test, no SQL change |
| 21 commits unique to `ef87772` | Excluded | Superseded by newer commits on the base. No SQL content. See section 3 |

## 6. Test evidence

| Run | Result |
| --- | --- |
| `flutter analyze --no-pub` in the repo | `No issues found!` |
| `dart format --set-exit-if-changed lib test` in the repo | 0 files changed |
| `flutter test` in the repo | Not run. Fails before tests: `No compiler configured on host 'linux_x64' with target 'linux_x64'` and `Building native assets failed` (caused by `flutter_zxing`) |
| `flutter test test/sync_engine_test.dart` in a copy without the two camera packages | 25 tests passed |
| `flutter test` (whole suite) in a copy without the two camera packages | 153 tests passed |
| `test/sync_engine_test.dart` with the stricter test, same copy | 25 tests passed |

The copy kept all code under test. Only `flutter_zxing` and
`camera_desktop` were removed from its `pubspec.yaml`, because their native
build needs a compiler that this machine does not have. The repository
`pubspec.yaml` is unchanged. The full suite must still run in CI.

## 7. Open points

1. `flutter-ci.yml` and `flutter-owner-locator.yml` both build Android and
   Windows on the same push. This doubles build minutes. Decide later
   whether the build jobs stay in one file only.
2. Local `flutter test` cannot run in this environment with the camera
   packages. Tests must run in CI.
3. The Outbox test still uses a non-UUID entity ID, because the fake gateway
   does not validate it. A database test covers the real check.
