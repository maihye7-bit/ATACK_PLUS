# Branch consolidation report — Phase A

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

## 3. Commits moved or excluded

| Commit | Decision | Reason |
| --- | --- | --- |
| none yet | — | Phase A changes are new edits on `work/phase-a-foundation`, not transfers |

Group B and C transfers will be added to this table with one line per
commit and the reason for the decision.

## 4. Open points

1. `flutter-ci.yml` and `flutter-owner-locator.yml` both build Android and
   Windows on the same push. This doubles build minutes. Decide later
   whether the build jobs stay in one file only.
2. Local `flutter test` cannot run in this environment. The native-assets
   step fails on `flutter_zxing`, so tests must run in CI.
