# Branch consolidation report — Phase A, B1, B2 and B3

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

## 5. B2 record — Sync diagnostics

### 5.1 Source check before any change

The base is already newer than the source branch for this area.

| Point | `integration/pg16-unified-merge-20261212` (`8842437`) | Base at `6ab7119` | Result |
| --- | --- | --- | --- |
| Stage label functions | Absent | `_stageTitle` and `_stageStatus` in `owner_dashboard_page.dart` | Base is newer; no transfer needed |
| Stage list in the UI | Absent | Shows title, status, item count and detail per stage | Base is newer; no transfer needed |
| Result counters line | Present | Present, with `فاشلة` before `تعارضات` | Base is newer |
| `developer.log` traces | Present | Absent | Copied, with no token and no user or device ID |
| Result message | Three-way: conflicts, pending, failed | Always "اكتملت المزامنة." even when work failed | Copied and extended with a plain success case |

The owner page was not replaced. Only the missing parts were added.

### 5.2 Change

`lib/src/owner_dashboard_page.dart`:

1. The result message now depends on the real outcome, in this order:
   conflicts, pending, failed, clean success. A run with failed, pending or
   conflicted work no longer says the sync is complete.
2. `_stageStatus` maps `failed` and `pending` as well.
3. `developer.log` records sync start, sync end with counters, and every
   failure path with its exception. It never logs the device token. It logs
   the store ID only, not the user ID or the device ID.
4. An unexpected error now shows one neutral message, so internal error text
   does not reach the owner. Known errors keep their current message.

Stage detail strings come from `sync_engine.dart` and hold counters only
(`synced`, `failed`, `conflicts`, `pending`, table count). No token,
credential or record ID is shown. The push stage reports
`completed_with_attention` when any failed, conflicted or pending operation
exists, so the UI does not report success for a rejected operation.

No SQL or RPC change. The engine already reports honest stage states.

### 5.3 Tests added

`test/owner_dashboard_page_test.dart` gained seven widget tests:

| Case | Expected UI |
| --- | --- |
| Clean success | "اكتملت المزامنة دون عمليات معلقة أو تعارضات." |
| Stored conflicts | Conflict count message, no plain success text |
| Stuck pending operations | Pending message and pending counter |
| Server rejected with 403 | Session or device binding message |
| Server rejected with 500 | Saved-for-retry server message |
| Offline (`SocketException`) | Queue kept message |
| Timeout | Queue kept message |
| Unexpected error | Neutral message, internal text hidden |

Retry behaviour itself is covered by the existing `sync_engine_test.dart`
tests (SQLSTATE 40001, retryable Push rejection, retry budget). The page
test only checks that the owner sees the retry-safe message.

## 6. Commits moved or excluded

| Commit | Decision | Reason |
| --- | --- | --- |
| `8fd56c2` | New (group A) | Restore CI, format drift, add this report |
| Outbox test change | New (group B1) | Stricter Outbox contract test, no SQL change |
| Sync diagnostics change | New (group B2) | Honest result message, log traces, retry and failure messages. Missing parts from `8842437` copied without the token or internal IDs |
| `verify-flutter-snapshot-postgrest.py` from `bf7eab4` | Moved (group B3) | Unique tool, adapted only by wiring it into the D3.2 smoke script. No engine, SQL or workflow change |
| `42703` snapshot test from `bf7eab4` | Excluded | Needs `SyncStageFailure`, which the base does not have. Section 7.6 |
| 21 commits unique to `ef87772` | Excluded | Superseded by newer commits on the base. No SQL content. See section 3 |

## 7. B3 record — snapshot PostgREST verification tool

### 7.1 Source and why it is unique

The tool comes from commit `bf7eab4` on `fix/sync-reliability`
(`76775ae`). No other branch and not the base has a file like it.
`SNAPSHOT_ROLE` and `verify-flutter-snapshot` appear nowhere else.

### 7.2 What the tool does

It reads the table and column lists from `sync_engine.dart` itself, so the
check cannot drift from the client contract. It parses `_snapshotTables`
and, for the owner role, `_ownerSnapshotTables`. Then it calls PostgREST
once per table with `select=<columns>&limit=1`. It adds
`store_id=eq.<store>` when the table has a store ID. It sends the owner
token for the owner run and the seller token for the seller run. It fails
when a response is not a list or not a successful status.

Fit with the base:

| Point | Base | Tool assumption |
| --- | --- | --- |
| Snapshot lists | `_snapshotTables`, `_ownerSnapshotTables` in `sync_engine.dart` | Reads both by name |
| Entry shape | `_SnapshotTable('name', 'columns', hasStoreId: false)` | Reads name, columns, `hasStoreId` |
| Store filter | `store_id` filter only when `hasStoreId` is true | Same rule |
| Owner tables | Added only when `includeOwnerModuleData` is true | Added only for role `owner` |
| Role tokens | Owner and seller JWT in the smoke script | `OWNER_ACCESS_TOKEN` / `SELLER_ACCESS_TOKEN` |

### 7.3 Change

1. New file `tests/verify-flutter-snapshot-postgrest.py`.
2. `tests/supabase-d32-sync-auth-smoke.sh` calls it twice, directly after
   `sleep 3`: once for the owner role and once for the seller role. The
   script already holds `API_URL`, `ANON_KEY`, `STORE`, `OWNER_TOKEN` and
   `SELLER_TOKEN` at that point. The script refuses a non-local project at
   the top, so the new calls inherit that guard.

The calls run in CI: `supabase-auth-smoke.yml` line 97 runs this smoke
script. No workflow file changed. No new dependency: `python3` with the
standard library only. No SQL, RPC or engine change.

### 7.4 Verification on the base

A local stub PostgREST server was used. It was not committed. Each case
ran the tool with a real `sync_engine.dart` from the base, or from a copy
with one injected bad column.

| Case | Command result | Exit |
| --- | --- | --- |
| `python3 -m py_compile` | No output | 0 |
| `bash -n` on the smoke script | No output | 0 |
| Owner role, healthy server | `PASS: owner initial snapshot PostgREST contract (41 tables)` | 0 |
| Seller role, healthy server | `PASS: seller initial snapshot PostgREST contract (10 tables)` | 0 |
| Invalid access token (401) | `FAIL`, every table lists `HTTP 401: PGRST301 JWT invalid` | 1 |
| Unsuccessful HTTP status (500 on `stock`) | `FAIL - stock: HTTP 500` | 1 |
| 200 response that is not a list | `FAIL - expected a JSON array` | 1 |
| Source lists a column that does not exist (`42703`) | `FAIL - products: HTTP 400 ... nope_column does not exist` | 1 |
| Connection refused | `FAIL - URLError: Connection refused` | 1 |
| `STORE_ID` missing | `FAIL: snapshot contract setup: 'STORE_ID'` | 2 |
| Role not owner or seller | `FAIL: SNAPSHOT_ROLE must be owner or seller` | 2 |

No case reported success on a failure. Setup errors exit with 2, contract
failures with 1, success with 0.

### 7.5 Coverage limit

A `200` response with an empty list passes. So the tool proves that the
columns exist and that the role may run the query. It does not prove that
the role can see rows. Row visibility between owner and seller is covered
by the existing PostgREST boundary checks in the same smoke script. The
tool also does not replace the full smoke run: that needs a local
Supabase project and was not run here.

### 7.6 Excluded

The extra test in `test/sync_snapshot_contract_test.dart` on the same
branch expects `SyncStageFailure` with `stage` and `errorCode`. The base
has no `SyncStageFailure` or `SyncStageException` type. The engine throws
the PostgREST error itself. Copying the test needs a new engine error
model, which is outside B3. It is not copied.

### 7.7 CI evidence for B3 (commit `84b34c0`)

Why the workflow did not run before: `on.push.branches` listed four other
branches and the workflow had no manual trigger. So the run on `0dfbb49`
never started this workflow. The `0dfbb49` results below stay separate.

Change in `84b34c0`, limited to `.github/workflows/supabase-auth-smoke.yml`:

- `work/phase-a-foundation` added to `on.push.branches`.
- `workflow_dispatch` added.
- No test command, secret, Supabase setting, SQL, RPC or app code changed.

Result of run
[49143499125](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/49143499125)
(run #935) on `84b34c0`: job `supabase-auth` is **success**. It took 88
seconds. All 16 steps are success:

| Step | Result | What it proves here |
| --- | --- | --- |
| Guard against implicit Production targeting | success | No Production target |
| Start local Supabase stack | success | Local stack only |
| Apply canonical Supabase migrations | success | Migrations apply |
| Assert manual first-owner provisioning boundary | success | Owner boundary |
| Start seller provisioning Edge Function | success | Function ready |
| Run real Auth and PostgREST integration smoke test | success | Real JWT reads; store isolation across two stores; cross-store RPC denial |
| Run phone identity regression | success | Phone uniqueness |
| Run manual owner and seller provisioning regression | success | Second-store owner is denied the first result |
| Run seller provisioning existing-profile recovery E2E | success | Recovery path |
| Run D3.2 real Auth and PostgREST synchronization regression | success | Runs `supabase-d32-sync-auth-smoke.sh` and the B3 tool |
| Run seller sale replay and financial idempotency smoke | success | Idempotency |
| Remove temporary seller Edge Function secrets | success | Cleanup |

What this shows about the B3 tool: the D3.2 step calls
`python3 tests/verify-flutter-snapshot-postgrest.py` twice, once per role.
The script sets `set -euo pipefail`, so a tool failure stops the step with
a red result. The step is green, so both role runs returned 0. The table
counts (owner 41, seller 10) are printed in the step log. The log download
is cut before that line, so the counts are not quoted from CI here; they
come from the local stub run in section 7.4.

What this shows about store isolation: the real Auth smoke script builds
two stores and checks that each owner and seller sees only its own store
users, and that cross-store RPC calls are denied. That step is green.

Limit: the button for `workflow_dispatch` appears in the Actions list only
after this file exists on the default branch (`main`). The trigger is
declared on the working branch only. Pushes to the branch do trigger it.

### 7.8 Android APK build: causes, fix and result

Three different things stopped the APK job:

| Run | What stopped the APK job |
| --- | --- |
| `0dfbb49` | Job `151154044605` ran 45m16s, then `timeout-minutes: 45` stopped it. Annotation: `The job has exceeded the maximum execution time of 45m0s` |
| `84b34c0` | `cancel-in-progress: true` cancelled it 6 minutes after start, because a newer push arrived |
| `ea9d27e` | Same concurrency rule cancelled it after 15 minutes |
| `addd354` | Job `151183488091` ran 44m48s in `Build release APK`, then the same 45-minute limit stopped it. No newer push existed |
| `0f10a08` | Build error after 8m41s: `OutOfMemoryError: Metaspace` in `:app_links:lintVitalAnalyzeRelease` |

The run log ZIP now gives the log of the failed step. On `0f10a08` the
step shows:

```
Execution failed for task ':app_links:lintVitalAnalyzeRelease'
     Message: Metaspace
BUILD FAILED in 8m 41s
Gradle build failed to produce an .apk file.
```

So the real cause is memory, not time and not the concurrency rule. On
`0f10a08` the build used 8m41s of the 90 allowed minutes and then failed.
The step logs of `0dfbb49` and `addd354` are still not downloaded, so the
45-minute runs stay recorded as timeouts, not as proven timeouts.

Cause: `apps/atack_plus_app/android/gradle.properties` gave Gradle
`-Xmx768m -XX:MaxMetaspaceSize=384m`. That is too small for the Android
Lint task in a release build.

Changes, in two commits:

- `.github/workflows/flutter-ci.yml` (`0f10a08`), `build-android` job
  only: `timeout-minutes` raised from 45 to 90, and a Gradle cache step
  added for `~/.gradle/caches` and `~/.gradle/wrapper`. `cancel-in-progress`,
  test commands, the Windows job, the `quality` job and secrets are
  unchanged.
- `apps/atack_plus_app/android/gradle.properties` (`c4a1576`):
  `-Xmx2g -XX:MaxMetaspaceSize=1g`. Lint stays enabled and
  `org.gradle.workers.max=1` stays.

Result of run
[49169532266](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/49169532266)
(run #98) on `c4a1576`: **success**.

| Item | Result |
| --- | --- |
| `Analyze and test` | success, 22:01:44 |
| `Build release APK` | success, 22:02:12 to 22:11:53. `assembleRelease` took 579.2s, the job took about 10m24s |
| `:app_links:lintVitalAnalyzeRelease` | passed. Gradle does not list each task in the log, but this task failed the build before and the build now completes with Lint on |
| APK file | `app-release.apk`, log says 67.0MB. Downloaded and checked: 66,973,125 bytes, type `Android package (APK)` |
| SHA-256 of the APK | `a0f95732fb99070be7b24d428f342c79d2ed106bb5badfe43898311321be83bc` |
| `Upload Android APK` | success. Artifact `atack-plus-android-apk`, 32,328,416 bytes, expires 2026-12-27 |
| `Build Windows application` | success, 22:07:26. Artifact `atack-plus-windows-release`, 15,114,513 bytes |
| Supabase Auth smoke (run #939) | success on the same commit |

Gradle cache: the cache step found no cache at the start of `c4a1576`,
and the post step saved one at the end. So the effect of the cache on
build time is not measured yet. The next run is the first one that can
read that cache.

## 8. Test evidence

| Run | Result |
| --- | --- |
| `flutter analyze --no-pub` in the repo | `No issues found!` |
| `dart format --set-exit-if-changed lib test` in the repo | 0 files changed |
| `flutter test` in the repo | Not run. Fails before tests: `No compiler configured on host 'linux_x64' with target 'linux_x64'` and `Building native assets failed` (caused by `flutter_zxing`) |
| `flutter test test/sync_engine_test.dart` in a copy without the two camera packages | 25 tests passed |
| `flutter test` (whole suite) in a copy without the two camera packages | 153 tests passed |
| `test/sync_engine_test.dart` with the stricter test, same copy | 25 tests passed |
| `test/owner_dashboard_page_test.dart` and `test/sync_engine_test.dart`, same copy, after B2 | 36 tests passed |
| `flutter test` (whole suite) in the same copy, after B2 | 160 tests passed |
| `flutter analyze --no-pub` in the repo, after B2 | `No issues found!` |
| `dart format --set-exit-if-changed` on both B2 files | 0 files changed |
| `python3 -m py_compile tests/verify-flutter-snapshot-postgrest.py` | Exit 0 |
| `bash -n tests/supabase-d32-sync-auth-smoke.sh` | Exit 0 |
| Tool run against a local stub PostgREST server, 11 cases | Owner 41 tables and seller 10 tables pass. 401, 500, non-list, missing column, refused connection and bad setup all fail. Section 7.4 |
| `tests/supabase-d32-sync-auth-smoke.sh` against real local Supabase | Not run on this machine. This environment has no local Supabase project. It ran in CI, section 7.7 |
| Supabase Auth smoke workflow on `84b34c0` | PASS. Job success, 16 of 16 steps success, 88 seconds. Section 7.7 |
| Flutter CI on `0dfbb49` (run #93) | Analyze and test: success. Windows build: success. Android APK: job `151154044605` ran 16:57:38 to 17:42:54 (45m16s), then hit the job limit. Annotation: `The job has exceeded the maximum execution time of 45m0s`. Upload APK: skipped. Run conclusion: `cancelled` |
| Flutter CI on `84b34c0` (run 49143499117) | Analyze and test: success at 17:57:56. Windows build: success at 18:02:51. Android APK: cancelled at 18:04:15, six minutes after start. The annotation says: `Canceling since a higher priority waiting request for flutter-ci-refs/heads/work/phase-a-foundation exists`. So the cause is the newer push, not a build error. Upload APK: skipped |
| Flutter CI on `ea9d27e` (run 49144400061) | Analyze and test: success at 18:06:23. Windows build: success. Android APK: ran 15 minutes, then cancelled by the next push, same concurrency rule. No APK result exists |
| Flutter CI on `addd354` (run 49146242731) | Analyze and test: success at 18:24:06. Windows build: success at 18:28:58. Android APK: job `151183488091` started 18:24:09. Step `Build release APK` ran 18:24:34 to 19:09:22 (44m48s). The job then hit `timeout-minutes: 45` at 19:09:24. Annotation: `The job has exceeded the maximum execution time of 45m0s`. No newer push existed, so the concurrency rule did not cause this. Upload APK: skipped. Run conclusion: `cancelled` |
| Flutter CI on `0f10a08` (run 49167001254) | Analyze and test: success at 21:37:48. Windows build: success at 21:43:05. Android APK: `Build release APK` ran 21:38:22 to 21:47:07, then failed with `OutOfMemoryError: Metaspace` in `:app_links:lintVitalAnalyzeRelease`. `BUILD FAILED in 8m 41s`. Upload APK: skipped. Run conclusion: `failure` |
| Flutter CI on `c4a1576` (run 49169532266) | Analyze and test: success at 22:01:44. Windows build: success at 22:07:26, artifact uploaded. Android APK: success at 22:12:11, `assembleRelease` 579.2s, APK 66,973,125 bytes, artifact `atack-plus-android-apk` 32,328,416 bytes uploaded. Run conclusion: `success`. Section 7.8 |
| Supabase Auth smoke on `c4a1576` (run 49169532275, #939) | PASS |

The copy kept all code under test. Only `flutter_zxing` and
`camera_desktop` were removed from its `pubspec.yaml`, because their native
build needs a compiler that this machine does not have. The repository
`pubspec.yaml` is unchanged. The full suite must still run in CI.

## 9. Open points

1. `flutter-ci.yml` and `flutter-owner-locator.yml` both build Android and
   Windows on the same push. This doubles build minutes. Decide later
   whether the build jobs stay in one file only.
2. Local `flutter test` cannot run in this environment with the camera
   packages. Tests must run in CI.
3. The Outbox test still uses a non-UUID entity ID, because the fake gateway
   does not validate it. A database test covers the real check.
4. The snapshot check passes on an empty list, so it does not prove row
   visibility. Section 7.5.
5. The base does not wrap stage failures. A test for the exact failing
   snapshot table needs a new engine error model. This is a separate
   decision, not part of B3.
6. The Android APK job is green on `c4a1576`. The build failed on
   `0f10a08` with `OutOfMemoryError: Metaspace`, and the fix was more
   Gradle heap and metaspace in `gradle.properties`. The APK, its size
   and its SHA-256 are checked. Section 7.8. One point stays open: the
   effect of the Gradle cache on build time is not measured. The cache
   was empty on `c4a1576` and was saved at its end, so the next run is
   the first to read it. This does not block the next group.
7. The `workflow_dispatch` button needs the workflow file on `main`.
   Pushes to the working branch work now.
