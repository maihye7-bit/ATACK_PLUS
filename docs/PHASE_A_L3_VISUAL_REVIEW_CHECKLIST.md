# Phase A — L3 visual review: local run and screenshot checklist

**Branch:** `work/phase-a-foundation` (local only, no commit, push or new branch).
**Scope:** visual verification of the Arabic (RTL) and French (LTR) UI on phone, tablet and desktop.
**Status:** final local correction pass applied. L3 visual capture refreshed for the affected screens (seller home, owner sales management, owner seller management). H6 return screens recaptured on phone, tablet and desktop in Arabic and French. L3 remains open pending explicit approval; the seller home "device not approved" state is now reachable and captured.

## Current capture status (after the pending-page capture pass)

All screenshots come from the real Flutter Web release build of the temporary, untracked harness (`lib/_visual_harness.dart`) in Arabic and French at 390 x 844, 800 x 1280 and 1366 x 900, plus full-page phone views.

Files in `visual_review/`: 147 PNGs in total. Of these, 52 are for the four pages handled in this pass (owner sales management, owner seller management, seller home, seller business), including invoice details and sale/return dialogs.

Captured earlier (completed and unchanged):

- Login page (seller and owner modes).
- Owner dashboard (device not approved, device approved, sync result).
- Owner drawer menu and language picker dialog.
- Owner business modules opened through the real dashboard tiles: products, inventory, customers, purchases, finance, reports.

Captured in this pass with real Flutter widgets and demo data:

| Page | Screens | Sizes and languages |
| --- | --- | --- |
| Owner sales management | `*-sales.png`, phone invoice details dialogs 1 and 2, full phone view | phone, tablet, desktop; `ar` and `fr` |
| Owner seller management | `*-seller-management.png`, full phone view | phone, tablet, desktop; `ar` and `fr` |
| Seller home | `*-seller-home.png` (not approved), `*-seller-home-approved.png` (approved) | phone, tablet, desktop; `ar` and `fr` |
| Seller business | `*-seller-business-sale.png`, `*-seller-business-return.png`, phone sale and return dialogs, full phone views | phone, tablet, desktop; `ar` and `fr` |

### Isolation used for the four pages (harness only; production logic unchanged)

- Owner sales management: real page. Sellers come from a demo callback and records from a harness-only in-memory database adapter. No Supabase or file SQLite.
- Owner seller management: real page. Seller list and device lookup come from a demo `AccountAuthService` subclass. Pending return commitments come from a local mock PostgREST server (`/rest/v1/sales_returns`) that returns one demo row. Provisioning request storage is a demo in-memory subclass.
- Seller business: real page. Catalog, invoices, returns and outbox data come from the harness-only in-memory database adapter. Sale tab, return tab and both dialogs were captured.
- Seller home: real `_SellerHomePage` reached through `AtackPlusApp` with a demo seller account and approved device credential. Sync stops at the localized timeout message.

### Verified in this pass

- Owner sales management: list, summary by seller, trimmed totals and remaining amounts, localized statuses, dates formatted as `YYYY-MM-DD HH:mm` and kept LTR, localized refund methods (cash, customer credit, owner settlement), expanded seller filter and a French search label that fits.
- Owner seller management: trimmed pending return amount (`3500.5`), seller phones left-to-right in Arabic, localized active and inactive labels, form and seller list fit on phone, tablet and desktop.
- Seller business: sale and return tabs, one-line French tab label, dropdowns expanded with ellipsis, invoice-line dropdown now wraps to two lines (H7), trimmed quantities, prices and totals (`15000`, `0`, `9`), localized currency symbol in the paid field, localized fallback product name.
- Seller home: approved-device layout (greeting, sync button, sales and returns button) in both languages.
- Account statement timestamps in the owner business modules use the same formatted, LTR-safe date helper.

### Remaining pending and not verified

- None for the four previously pending states; the seller home "device not approved" state is now reachable and captured (see refreshed screenshots).

### Known issues found during review (fixed in this pass)

- Seller home loading state: `_SellerHomePage` now waits for `ConnectionState.done` before reading the nullable credential, so the "device not approved" message is reachable.
- SyncEngine authentication failure: `_SellerHomePage` and the owner dashboard now map `AccountAuthFailure(code: 'syncNotAuthenticated')` to the localized session-expired message and log the original detail internally; technical `FormatException`/`StateError` details are no longer shown to the user.
- Invoice details dialog: width and height now follow the screen size (phone uses a smaller, scrollable dialog), so all refund methods and actions stay accessible.
- Raw fallback identifiers: unknown sellers and products now use localized labels (`salesUnknownSeller`, `salesUnknownProduct`, `sellerUnknownReturn`) instead of raw UUIDs.

### Phase fixes applied after L3 review

- Phase 1 (C1): seller sale dialog clarifies that selecting a product does not add it automatically; empty-cart hint added; total label renamed to cart total. ARB keys `sellerCartEmptyHint` and `sellerCartTotalLabel`; `sellerTotalAmount` updated. gen-l10n and analyze pass; `seller_business_page_test.dart` 2/2 pass. Financial calculations unchanged.
- Phase 2 (H1–H4): product list on sale tab; unapproved seller home status + hint + retry; separate device-approved status line; visible link-device button. ARB keys `sellerDeviceApprovalHint`, `sellerDeviceApproved`. gen-l10n and analyze pass; `seller_business_page_test.dart` 2/2 pass.
- Phase 3 (H5, H8): French owner menu role description translated; reports rendered as single card with per-category rows. gen-l10n and analyze pass; `owner_business_module_page_test.dart` 17/17 pass.
- Phase 4 (O1–O5): spacing, currency via `_money`, product/customer money, bottom padding. analyze pass; `owner_business_module_page_test.dart` 17/17 pass.
- Phase 5 recapture: harness web build succeeded; sample screenshots verified.
- Phase H6 recapture: return tab and return dialog captured on phone, tablet and desktop in Arabic and French (12 images). Verified correct return section, titles/translations, buttons and layout; no return logic, database or sync change.
- Phase H7: invoice-line dropdown in the return dialog set to non-dense with a two-line label so the product name and remaining quantity are fully visible on phone. Return dialogs recaptured on phone, tablet and desktop in Arabic and French (6 images updated). `flutter analyze` 0 errors/0 warnings; `seller_business_page_test.dart` 2/2 pass. No return logic, database or sync change.

### Review fixes from the earlier consolidated pass (unchanged)

- Owner drawer header shows the interpolated owner name in Arabic and French.
- French owner dashboard title fits on phone.
- Customer and supplier phone numbers stay left-to-right in Arabic.
- Product cards use a stacked layout with readable metadata and separate actions.
- Inventory cards show the location name instead of the raw location UUID.
- Business screens use plain business wording instead of SQLite, RPC, Outbox, ACK, operation codes and raw status codes.
- Money and quantities drop unnecessary trailing zeros with the shared display formatter. Stored precision and calculations are unchanged.

## 0. Preconditions

- Keep all changes local. Do not commit, push or create a branch.
- Use the existing Flutter SDK: `apps/atack_plus_app/.tools/flutter/bin/flutter` (or the global `flutter` if installed on Windows).
- GCC workaround is Linux-only; on Windows it is not needed.
- Supabase credentials come from the environment (or `--dart-define`). Do not store them in the repository.
  - `SUPABASE_URL` = your Supabase project URL.
  - `SUPABASE_PUBLISHABLE_KEY` = your publishable key.
- A Supabase account with at least one owner and one seller is needed to reach the main screens.

## 1. Environment setup (Windows PowerShell)

```powershell
cd apps\atack_plus_app
$env:SUPABASE_URL = "https://<your-project>.supabase.co"
$env:SUPABASE_PUBLISHABLE_KEY = "<your-publishable-key>"
flutter pub get
```

Optional: verify the toolchain.

```powershell
flutter doctor
flutter devices
```

Expected devices: `windows (desktop)` and, if installed, an Android emulator or device.

## 2. Run commands

Desktop (Windows):

```powershell
flutter run -d windows --dart-define="SUPABASE_URL=$env:SUPABASE_URL" --dart-define="SUPABASE_PUBLISHABLE_KEY=$env:SUPABASE_PUBLISHABLE_KEY"
```

Android phone or tablet (emulator or device):

```powershell
flutter run -d <device-id> --dart-define="SUPABASE_URL=$env:SUPABASE_URL" --dart-define="SUPABASE_PUBLISHABLE_KEY=$env:SUPABASE_PUBLISHABLE_KEY"
```

Notes:

- The app starts in French when the device language is not Arabic (French is the fallback).
- Language is changed in-app: open the drawer menu, tap "Language", pick French or Arabic, confirm.
- The language choice is saved in shared preferences and persists across restarts.
- If the config is missing, the app shows the configuration error page instead of the login page.

## 3. Screenshot capture

Use the Windows Snipping Tool or `flutter screenshot` (when a device is attached). Save PNG files into `visual_review/` at the repository root.

File naming convention (use exactly these names so review is consistent):

- Phone (390 x 844): `phone-390x844-<lang>-<screen>.png`
- Tablet (800 x 1280): `tablet-800x1280-<lang>-<screen>.png`
- Desktop (1366 x 900): `desktop-1366x900-<lang>-<screen>.png`
- Full-page (scrollable): add `-full` and the captured height, e.g. `phone-full-390x1800-<lang>-<screen>.png`
- Menu or dialog: add `-menu` or `-dialog`, e.g. `phone-menu-390x844-<lang>.png`, `phone-language-dialog-390x844-<lang>.png`

Language tag: `ar` for Arabic, `fr` for French.

For phone and tablet sizes on desktop, resize the window to the exact size, or run on an Android emulator with that screen size.

## 4. Screens to capture (each size, each language)

Capture the following for Arabic and French, on phone, tablet and desktop:

1. Login page (account login).
2. Owner dashboard (main).
3. Owner drawer menu (open).
4. Language picker dialog.
5. Owner sync panel states: no device approved, device approved, sync in progress, sync result.
6. Owner sales management page.
7. Owner business module page (products, inventory, customers, purchases, finance, reports) — at least one per module or the module you exercise.
8. Owner seller management page.
9. Seller home page.
10. Seller business page (sales and returns).

For each screen capture both a viewport screenshot and, where the page scrolls, a full-page screenshot.

## 5. What to check during review

Check each screenshot for:

- Text overflow or clipping (titles, tile labels, table cells, badges).
- Overlap between RTL and LTR content (icons, chevrons, badges, trailing widgets).
- Correct direction: Arabic RTL, French LTR; technical IDs (email, phone, barcode, seller phone) stay LTR.
- Table alignment and column widths on phone and tablet.
- Form field labels, hints and error text not cut.
- Menu and dialog fit on small screens; no button overflow.
- Spacing and icon sizes consistent across screens.
- Empty states and long text (store name, seller name) do not break layout.

## 6. After capture

- Put all PNG files in `visual_review/`.
- List the files and note any confirmed UI/layout issue per file.
- Report back which screens were checked and which issues were found.
- Only then fix confirmed issues and update the L3 report.

## 7. Closure rule

L3 is closed only when real application screenshots for phone (390 x 844), tablet (800 x 1280) and desktop (1366 x 900), in both Arabic and French, have been captured, reviewed, and any confirmed issues fixed. Code-level checks alone do not close L3.
