# ATACK PLUS integration execution report — 2026-12-12

## Scope and branch

- Work branch: `integration/phase-b-owner-login`
- PG16 base: `ci/seller-profile-lookup-pg16` at `e4b1f04334ac579d571680041f74b4701123a4c0`
- Application/CI verification head: `85195fcfa4e3bc889b3f2287a3379f4af5a036d7`
- This report records integration work on the independent branch only.
- No merge to `main`, no Pull Request, no hosted database operation, no migration deployment, and no Production configuration or secret change was performed.

## Integrated changes

1. Added owner-wide sales administration and seller-level invoice visibility.
2. Added owner customer and supplier create/update workflows using the existing generic Outbox INSERT/UPDATE contract and existing server-side permission/column allowlists.
3. Updated SQLite local-record upsert so an owner edit can update an existing row atomically with its Outbox entry while preserving the Pull cursor.
4. Added tests for owner modules, sales administration, local upsert, customer/supplier operations, and generic Outbox routing.
5. Changed owner sign-in to the registered email address. Seller sign-in remains phone-based. Seller provisioning continues to use the existing owner-managed flow without OTP.
6. Preserved the PG16 SyncEngine retry contract: a server response with `retryable=true` remains pending for retry. The older Phase B SyncEngine implementation was not copied.
7. Added `address`, `city`, and `tax_number` to the initial customer snapshot projection so customer editing does not start from incomplete local data.
8. Added Flutter CI and explicit Windows `unzip` setup needed by the Flutter SDK installer on the hosted Windows runner.

## Verification evidence at the recorded head

| Gate | Workflow run | Result |
|---|---:|---|
| Flutter analyze | [49026294661](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/49026294661) | PASS |
| Flutter tests | [49026294661](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/49026294661) | PASS |
| Windows Release build and artifact upload | [49026294661](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/49026294661) | PASS |
| SQL migration and regression suite | [49026294663](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/49026294663) | PASS |
| Supabase Auth / PostgREST integration | [49026294662](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/49026294662) | PASS |
| Seller profile lookup on PostgreSQL 16, including local Auth/Edge recovery E2E | [49026294651](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/49026294651) | PASS |
| Android Release APK | [49026294661](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/49026294661) | IN PROGRESS when this report was recorded |

The SQL, Auth, seller-lookup, Flutter analyze/test, and Windows Release evidence above is from the integration branch. The Supabase workflows use disposable local CI environments; they do not target the hosted Production project.

## Remaining acceptance gates

- Android Release build was still running when this report was written; update this status only after the workflow completes.
- Staging end-to-end acceptance was not performed. The previously recorded Staging gate S3 remains blocked because no dedicated Staging owner/store/user fixture was available. Do not substitute a Production account.
- Physical Android and Windows runtime acceptance, offline cold-start/restart, and two-device offline replay remain open.
- Barcode camera/scanner and invoice-printer hardware acceptance remain open.
- Purchase receiving edge cases (rejected quantities/reasons, over-receive, substitutions, closing unreceived remainder) still require end-to-end acceptance.
- Domain-specific financial/inventory conflict ingestion and corrective resolution remain open. Do not use Last Write Wins for money or inventory.
- Local aggregate reports are not accepted as authoritative accounting statements.

## Safety conclusion

This integration is not a Production release. Keep the branch isolated. Do not deploy migrations/functions, alter hosted Production configuration, merge to `main`, or mark Staging/release acceptance complete based only on CI results.
