# ATACK PLUS — Integrated Implementation Progress

**Last reviewed:** 2026-12-06  
**Reviewed source branch:** `repair/verified-fixes`  
**Reviewed HEAD:** `209481de76d8a77b24f296617daa53a288b6778c`  
**Active implementation branch:** `fix/phase-b-regression-bundle`  
**Purpose:** Single current status record for the three-stage integrated task: Backend/Offline Sync, Owner Dashboard/Seller UI, and final integration.

> Percentages below are engineering estimates based on source inspection and the CI evidence listed here. They are not automated completion metrics.

## Overall assessment

**Estimated integrated progress: 57% (provisional; automated Flutter verification now passes, while functional scope and physical/staging acceptance remain incomplete).**

| Stage | Estimate | Current status |
|---|---:|---|
| A — Backend, SQLite, Offline Sync and security | 85% | Substantially implemented; physical/staging acceptance and domain conflict handling remain |
| B — Owner Dashboard and seller experience | 60% | Partially implemented; B1/B2 and customer/supplier CRUD source changes added; automated Flutter suite passes on the current fix branch |
| C — Printing, barcode and final integration | 15% | Mostly open |

## Verified repository checkpoint

- Reviewed branch: `repair/verified-fixes`
- Reviewed HEAD: `209481de76d8a77b24f296617daa53a288b6778c`
- The feature branch for Phase B starts from this exact commit.
- `main` and `repair/verified-fixes` are not modified by Phase B work.
- No Pull Request is created by this status update.

## Stage A — Backend and Offline Sync

### Implemented and CI-verified

- Explicit Outbox operation types and RPC routing; unknown types fail closed rather than falling through to an unrelated RPC.
- Owner operations exist for product metadata, base price and units; purchase creation/receiving/returns/amendments/closures; customer and supplier payments; stock adjustment, transfer and inventory count; expenses and revenues.
- SQLite owner-module snapshots and local Outbox persistence.
- Server-side RLS/RBAC, device credential checks, delivery/ACK, tombstone and replay safeguards.
- SQL accounting, inventory, purchase/return, security and synchronization regressions.

### CI evidence on reviewed HEAD

| Workflow | Result |
|---|---|
| SQL migration and business/security/sync regression — [run 47637816695](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/47637816695) | PASS |
| Flutter owner/offline regressions, analyze/tests, Android and Windows debug builds — [run 47637817130](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/47637817130) | PASS |
| Local Supabase Auth/PostgREST integration and seller provisioning/sync — [run 47637817156](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/47637817156) | PASS |

### Remaining acceptance gates

- Physical Android and Windows runtime tests.
- Offline cold start/restart, recovery and multi-device replay on actual devices.
- Isolated Staging acceptance and verified full backup/restore.
- Domain-specific financial/inventory conflict ingestion and corrective resolution.
- End-to-end verification for all owner operations and Pull datasets.

## Stage B — Owner Dashboard and Seller UI

### Implemented

- Owner dashboard has the eight requested navigation destinations and responsive layout.
- Six owner data modules exist: products, inventory, customers, purchases, finance and reports.
- Seller/device management page is retained and integrated.
- Product create/edit/base-price/unit operations have local Outbox flows.
- Inventory adjustments, transfers and count workflows have local Outbox flows.
- Purchase, partial receipt, purchase return/amendment/closure and supplier payment operations are represented.
- Customer payment and owner expense/revenue operations are represented.
- Seller interface remains present with offline sale, return, local product/stock selection and seller invoice history.

### Confirmed gaps

1. Customer management lacks a complete detail/account-statement workflow and full management actions.
2. Supplier management lacks a complete detail/account-statement workflow and full management actions.
3. Owner sales administration needs full search/filter/detail and seller-level review.
4. Reports currently show local aggregate summaries only. They explicitly do not claim to be an authoritative trial balance, income statement, balance sheet or net-profit calculation.
5. Some owner workflows expose read-only records while other operations are available; the eight navigation destinations do not mean all business capabilities are complete.
6. Seller experience needs continued workflow/usability review without breaking the passing offline sale/return regressions.

### Stage B implementation update — B1 customer and supplier account views

**Implementation branch:** `feature/phase-b-owner-dashboard`  
**Base checkpoint:** `209481de76d8a77b24f296617daa53a288b6778c`  
**Customer/supplier source commit:** `3ec0fd352ac80659bdbee844693795fb3e03d531`

Implemented in Flutter source:
- Customer list now has local search by name, phone, code or city.
- Each customer can open a read-only account statement using that customer's stored `customer_ledgers` entries.
- Supplier list now has the same local search.
- Each supplier can open a read-only account statement using that supplier's stored `supplier_ledger` entries.
- Statement rows show the ledger's original type, amount, recorded balance, description, reference and timestamp, ordered newest first.
- No balance is recalculated or fabricated in Flutter; the UI displays the stored ledger balance.
- No new financial Outbox operation or RPC contract was invented. Existing customer/supplier payment operations remain unchanged.

Tests added:
- Customer statement displays the recorded sale and payment ledger entries and stored balance.
- Supplier search filters the supplier list and the statement displays recorded purchase/payment entries and stored balance.

## Stage B implementation update — B2 owner sales administration

- The owner dashboard's sales destination previously opened `SellerBusinessPage`, which is the seller's create-sale/return workflow. This was not a valid owner sales administration screen.
- Added `OwnerSalesManagementPage` and routed the owner's sales destination to it.
- The page reads locally stored sale invoices, invoice items, products, customers and sales returns; it supports invoice/customer search, seller filtering, seller-level invoice counts and gross invoice totals, invoice details, and related return visibility.
- Seller display names are loaded through the existing owner-scoped `listSellers` service. If that request is unavailable, invoice records remain viewable and seller IDs are shown; no generic sync permission was broadened and no full user profiles are added to the Outbox/change-log pull.
- The owner snapshot now includes the stored `customer_ledgers.balance` field so account statements can display the server-recorded running balance rather than recomputing it locally.
- Added widget tests for owner sales list/detail/returns and invoice search.

## Stage B implementation update — customer and supplier maintenance

- Added offline customer and supplier creation and metadata editing through the existing generic Outbox contract.
- Added explicit operation types for customer/supplier INSERT and UPDATE. These use the existing server allowlist and server-side `customers.write` / `suppliers.write` permissions; no new RPC fallback or new database permission was invented.
- The local records are written alongside the Outbox operation so the owner can continue working offline. Code/name are required, optional contact fields are normalized, and duplicate codes are checked against the current local store before queueing. The server remains authoritative for final uniqueness and acceptance. The local record write now upserts existing records transactionally and preserves their last applied Pull cursor, preventing an older Pull event from replacing a queued local edit.
- Added customer/supplier create buttons and edit actions to the owner modules. Existing account statements and payment flows remain available.
- Added widget tests for offline customer and supplier creation and metadata editing, plus an OfflineStore regression for atomic upsert and stale-cursor preservation. These tests passed in the full Flutter test suite on commit `d1e85c51c2aa110df0aafa4c69ab763e09848b86`.

**Verification status (superseded by the CI checkpoint below):** The regression tests for B1/B2 and customer/supplier maintenance were executed as part of the full Flutter test suite on `fix/phase-b-regression-bundle`. See the exact run and commit in the CI checkpoint below.

## Active work sequence

- B1: Customer and supplier account views/statements — implemented; tests pass in CI on the current fix branch.
- B2: Owner sales administration and seller-level invoice visibility — implemented; tests pass in CI on the current fix branch.
- B3: Customer and supplier create/edit workflows — implemented; tests pass in CI on the current fix branch.
- B4: Complete remaining owner workflow gaps and improve responsive/empty/error/offline states.
- B5: Implement only authoritative accounting reports once their server-side contracts and source datasets are verified.
- B6: Regression tests for each owner and seller workflow.
- B4: Implement only authoritative accounting reports once their server-side contracts and source datasets are verified.
- B5: Regression tests for each owner and seller workflow.


## Stage B follow-up — offline product edit consistency

- A review of the product maintenance path found that product metadata edits and base-price changes were queued for synchronization but did not update the local product snapshot in the same transaction. This left the owner UI showing stale values after a successful local save.
- Updated `OwnerOperationQueue.updateProduct` to normalize editable text values and write the merged product projection alongside its Outbox operation.
- Updated `updateProductBasePrice` to write the pending base price into the local projection alongside the specialized price-change operation. The server-side expected-old-price check remains authoritative; this local projection is pending and is not proof of server acceptance.
- Extended the owner operation queue regression test to assert both local projections and their pending status.
- These changes are committed on `feature/phase-b-owner-dashboard`. The regression tests passed in CI on commit `d1e85c51c2aa110df0aafa4c69ab763e09848b86`; see the CI verification checkpoint below.

### Stage B follow-up — multi-product partial inventory counts

**Implementation commits:** `13cdbce165020020ac17e5beb9e7442d81919429`, `439aa0198aa4b5e15b6ff015ad080929a53506e5`, `8c8d5d003e9db09dbf87fd0941f9eb97b5f65b2e`

- The owner inventory page previously created a PARTIAL count session with only the first active product, despite the queue and server contract supporting a list of product IDs.
- The dialog now lets the owner select any non-empty set of active products for a partial count; FULL count continues to send an empty product list.
- Added a widget regression that selects two products and asserts both IDs are present in the queued operation payload.
- The test fixture follows the actual local `locations` table shape (`id`, `name`, `is_default`).
- This is a source-level change only. Flutter tests/analyze/build have not been run in this environment; no PASS is claimed.

### Stage B follow-up — purchase lifecycle visibility

**Implementation commits:** `acbdc0568f416918e626e35e752252948a48d0f8`, `2c63b3684f09855488efaab0640174c512f06691`

- Expanded the owner purchase snapshot to include purchase receipt items, closure items and purchase return items, in addition to the parent records already synchronized.
- Purchase cards now expand into line-level history showing ordered, accepted, rejected and closed quantities, plus receipt, closure, amendment and return summaries.
- Return value is read from the stored return-item line totals; no local ledger, debt, stock or profit recalculation is performed.
- Added a widget regression fixture covering a partially received line with rejected quantity, closed remainder and a linked purchase return.
- This is a read-only presentation improvement. It does not create or approve return/amendment/closure operations.
- The operation enum names alone are not evidence of callable server paths: the current client queue has no enqueue methods for these three actions, and the SQL source checked here did not provide verified matching RPC implementations. Those write actions remain unavailable rather than being exposed unsafely.
- Flutter tests/analyze/build have not been run in this environment; no PASS is claimed.


## CI verification checkpoint — 2026-12-06

**Branch:** `fix/phase-b-regression-bundle`  
**Commit:** `d1e85c51c2aa110df0aafa4c69ab763e09848b86`  
**Workflow run:** [47684631826](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/47684631826)

Verified results on this exact commit:
- Flutter dependency installation with the lockfile: PASS.
- Dart/Flutter analysis: PASS.
- Full Flutter test suite: PASS — log reports `+142: All tests passed!`.
- Android release APK build and artifact upload: PASS.
- Windows release build and artifact upload: PASS.
- Android CI uses Java 21 for the Gradle/Lint toolchain; application source/target compatibility remains Java 17.

Artifacts were uploaded successfully:
- `atack-plus-android-apk`
- `atack-plus-windows-release`

This checkpoint closes the previously pending automated Flutter regression verification for the current branch revision. It does not establish physical-device acceptance, Supabase production acceptance, complete Phase B business workflows, or production readiness.

## Phase B remaining functional gaps confirmed during source review

- Purchase entry currently exposes a single product line; the owner UI does not yet expose the full approved purchase lifecycle (amendment, return, close remainder, over-receive approval, substitute-product approval, rejection reasons, direct receipt, and temporary-supplier conversion).
- The partial-receipt screen currently records an accepted quantity only; the complete rejected-quantity/reason workflow remains unavailable in the UI.
- Customer and supplier statements are read-only views of stored ledger entries. Payment and metadata operations exist, but complete account-management workflows still need review.
- Finance screens display expenses/revenues and journal-entry counts; they are not authoritative financial statements.
- Reports remain explicitly local aggregates and must not be presented as net profit, a trial balance, income statement, or balance sheet.
- Physical Android/Windows workflows, offline restart/recovery, multi-device replay, and staging backup/restore acceptance remain release gates.

## Manual Android runtime acceptance — 2026-12-11

**Test branch:** `fix/owner-email-login-clean`  
**Application path:** `apps/atack_plus_app`  
**Target:** Android Emulator (`sdk gphone64 x86 64`, ADB serial `emulator-5554`)

The user confirmed the following manual results on the running application:

- Flutter completed the Android debug APK build successfully.
- ADB listed `emulator-5554` with state `device`.
- The application launched successfully in the emulator.
- The owner sign-in flow reached the owner page.
- The owner flow successfully created a seller account.

**Acceptance result:** PASS for the limited manual flow above (application launch → owner page → seller creation).

**Evidence boundary / items not yet established by this test:**

- The exact runtime environment (hosted Staging versus another configured backend) was not independently confirmed in the test output; do not record this as verified Staging acceptance until the app's configured endpoint is confirmed.
- Seller sign-in on a separate session/device was not reported as tested.
- Seller permissions and store isolation were not independently revalidated by this manual run.
- Offline cold start/restart, Outbox delivery, Pull/ACK, multi-device synchronization, and Windows runtime remain separate acceptance gates.
- This result does not close the remaining Stage A/Stage B/Stage C gaps and does not establish production readiness.

This entry records the user's observed runtime result; it does not claim additional automated tests, database changes, or deployment actions.
