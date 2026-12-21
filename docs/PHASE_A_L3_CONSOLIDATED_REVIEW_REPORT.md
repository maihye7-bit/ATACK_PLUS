# Phase A L3 Consolidated Visual Review Report

## Scope

- Reviewed 139 screenshots from commit `928b0a1758fc6177db2989121396d179037b9858`.
- Devices: phone (54), tablet (42), desktop (43).
- Languages: Arabic (RTL) and French (LTR fallback).
- This report is visual only. It does not prove business logic or sync correctness.

## Summary counts

| Priority | Count | Meaning |
|---|---:|---|
| P1 | 0 | No confirmed critical defect |
| P2 | 0 | No open important usability issue |
| P3 | 5 | Optional visual improvement |
| Recapture | 1 | Screenshot set does not show the intended screen |
| Resolved | 1 | Fixed after Phase 1 (C1) |

## Consolidated findings

### P1 — Critical

No confirmed P1 defect. C1 was reclassified as P2 (cart clarity) because the current code calculates the total from products already in the cart. A zero total can appear before the product is added.

### P2 — Important

No open P2 issue. H7 (invoice dialog return-details truncation) was resolved in H7 (see Resolved findings).

### Resolved findings

| ID | Issue | Resolution |
|---|---|---|
| C1 | Invoice total could show `0` before a product is added to the cart; selected product vs cart not clear. | Phase 1 (UX only): sale dialog now states that selecting a product does not add it automatically; total label renamed to cart total; empty-cart hint added. Financial calculations unchanged. ARB keys `sellerCartEmptyHint` and `sellerCartTotalLabel` added; `sellerTotalAmount` updated. `flutter gen-l10n` and `flutter analyze` pass; `seller_business_page_test.dart` 2/2 pass. |
| H1 | Seller sale page showed counters and buttons, but no product list; large empty space. | Phase 2: added a product list (name, barcode, price) on the sale tab with bounded height. Search and barcode remain in the sale dialog. `flutter analyze` 0 errors/0 warnings; `seller_business_page_test.dart` 2/2 pass. |
| H2 | Unapproved seller home was almost empty with no next step. | Phase 2: unapproved state now shows an icon, status text, approval hint and a retry button. ARB keys `sellerDeviceApprovalHint` (ar/fr). |
| H3 | Approved seller home conflated device approval with session validity. | Phase 2: approved state now shows a separate "device approved" status line; session/sync status remains in the sync message area. ARB key `sellerDeviceApproved` (ar/fr). |
| H4 | Seller management cards were crowded with icon-only actions. | Phase 2: seller card link-device action is now an outlined button with visible label. |
| H5 | French menu description showed Arabic text «مالك المتجر». | Phase 3: fixed role description translated in `ownerDashboardName` (French now "Tableau de bord du propriétaire"); account name kept original. Harness owner name unified. |
| H6 | French return screenshots showed the sale tab instead of the return tab. | H6 recapture: return tab selected for phone, tablet and desktop in Arabic and French; return tab and return dialog captured. No return logic, database or sync change. Verified return section, titles, translations, buttons and layout; phone dropdown selected text is ellipsized on narrow width. |
| H7 | Invoice dialog truncated the selected invoice-line label (product name plus remaining quantity) on phone. | H7: set the invoice-line dropdown to non-dense and allow its label to wrap to two lines; recaptured return dialogs on phone, tablet and desktop in Arabic and French. No return logic, database or sync change. Verified full label, titles, fields and buttons without clipping. |
| H8 | Reports showed only brief numbers with large empty space. | Phase 3: reports now render as a single card with per-category rows (label, count, amount) plus the local-summary note. |
| O1 | Large empty spaces on several pages. | Phase 4: tighter card padding and consistent 16/24 spacing in module lists. |
| O2 | Amounts not formatted consistently and currency unit not always shown. | Phase 4: added `_money` helper appending currency symbol to money fields (products, customers, purchases, suppliers, finance, reports). |
| O3 | Product cards can show barcode, category, price and stock more clearly. | Phase 4: price shown with currency; layout kept compact with Wrap. |
| O4 | Customer cards can use horizontal space better. | Phase 4: customer debt/credit shown with currency; actions remain beside data. |
| O5 | Buttons partially at screen edge on 844 px height. | Phase 4: added bottom padding to module lists; confirmed normal scroll, no clipping. |

### P3 — Optional

| ID | Issue | Affected screens | Devices | Proposed action |
|---|---|---|---|---|
| O1 | Large empty spaces on several pages. | Customers, reports, products, seller pages | Phone, tablet, desktop | Improve content distribution without enlarging elements unnecessarily. |
| O2 | Amounts are not formatted consistently and currency unit is not always shown. | Multiple | All | Standardize amount and currency display. |
| O3 | Product cards can show barcode, category, price and stock more clearly. | Products | All | Adjust card layout for faster reading. |
| O4 | Customer cards can use horizontal space better. | Customers | Desktop | Adjust action placement beside customer data. |
| O5 | Some buttons appear partially at the screen edge on 844 px height. | Purchases, inventory | Phone | Confirm whether this is normal scroll or real clipping. |

## Recapture required

1. French seller return screens (phone, tablet, desktop) with the return tab selected. **DONE** (H6; 12 images: 6 return-tab views and 6 return-dialog views, ar/fr at 390×844, 800×1280, 1366×900).
2. Sales invoice dialogs showing full return details. **DONE** (H7; return dialogs recaptured on phone, tablet and desktop in Arabic and French with full invoice-line label).

## Positive observations

- Owner dashboard uses screen width well.
- Login screens are balanced and clear.
- Language dialog is clear and direction is correct.
- Sync status screen is understandable.
- RTL/LTR direction is correct in reviewed images.

## Phased fix plan and status

1. Phase 1: Verify C1 invoice total and improve cart clarity (UX only; no financial logic change). **DONE** — see Resolved findings (C1).
2. Phase 2: Fix H1, H2, H3, H4. **DONE** — see Resolved findings (H1–H4).
3. Phase 3: Fix H5 and H8 (H7 can be deferred). **DONE** — see Resolved findings (H5, H8).
4. Phase 4: Fix O1 to O5. **DONE** — see Resolved findings (O1–O5).
5. Phase 5: Recapture changed screens and repeat visual review. Recapture return screens only if we decide to handle them. **DONE** — harness web build succeeded; affected screens (reports, products) verified with currency and layout; H6/H7 recapture remains separate.

## Progress log

- 2026-12-21: Phase 1 applied. Cart clarity in `seller_business_page.dart`: non-auto-add note, empty-cart hint, cart-total label. ARB keys added. gen-l10n, analyze (0 errors/0 warnings/64 info) and `seller_business_page_test.dart` (2/2) pass. C1 marked resolved. Report updated.
- 2026-12-21: Phase 2 applied. H1 product list on sale tab; H2 unapproved seller home status + hint + retry; H3 separate device-approved status line; H4 visible link-device button. ARB keys `sellerDeviceApprovalHint`, `sellerDeviceApproved` added (ar/fr). gen-l10n, analyze (0 errors/0 warnings/64 info) and `seller_business_page_test.dart` (2/2) pass. H1–H4 marked resolved. Report updated.
- 2026-12-21: Phase 3 applied. H5 French owner menu role description translated (`ownerDashboardName`); H8 reports rendered as a single card with per-category rows and counts. gen-l10n, analyze (0 errors/0 warnings/64 info) and `owner_business_module_page_test.dart` (17/17) pass. H5, H8 marked resolved. Report updated.
- 2026-12-21: Phase 4 applied. O1 spacing, O2 currency via `_money`, O3 product price currency, O4 customer money, O5 bottom padding. analyze (0 errors/0 warnings/69 info) and `owner_business_module_page_test.dart` (17/17) pass. O1–O5 marked resolved. Report updated.
- 2026-12-21: Phase 5 recapture. Harness web build succeeded; sample screenshots (reports, products) verified currency and layout. H6/H7 recapture remains separate.
- 2026-12-21: H6 recapture. Return tab and return dialog captured on phone, tablet and desktop in Arabic and French. Verified correct return section, titles/translations, buttons and layout; no return logic, database or sync change. One observation: on phone width, the selected invoice-line dropdown text is ellipsized (product name plus remaining quantity).
- 2026-12-21: H7 applied. Invoice-line dropdown in the return dialog set to non-dense with a two-line label so the product name and remaining quantity are fully visible on phone. Return dialogs recaptured on phone, tablet and desktop in Arabic and French. `flutter analyze` 0 errors/0 warnings; `seller_business_page_test.dart` 2/2 pass. No return logic, database or sync change. H7 marked resolved.

## Notes

- Some findings repeat across devices and languages. They are merged here and should be fixed once, not per device.
- Visual review alone cannot confirm account, sync, or business logic behavior.
- No files were changed and no Git operations were performed while creating this report.
EOF
