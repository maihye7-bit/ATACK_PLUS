# Phase A — C4 audit report (Revision 4)

**Status:** Revision 4 is the audit and design baseline (2026-12-15). **C4.1 is implemented locally, pending acceptance** — see §0.
**Branch:** `work/phase-a-foundation` at `0bd7be1` (C4.1 is committed and pushed; acceptance is open).
**Date:** 2026-12-15 (audit); 2026-12-17 (status update); 2026-12-18 (checkpoint: commit and push).
**Companion plan:** `docs/PHASE_A_C4_UNIFIED_PLAN.md` (Revision 4).

## 0. Status update — 2026-12-17 (checkpoint 2026-12-18)

**C4.1 — Implemented locally, pending acceptance**

**C4.1 Acceptance: OPEN. C4.2: not started. Flutter: not started. Production: not authorized.**

- **Lock order hardening:** `_lock_store_sync_counter` and the reordered legacy write paths are implemented in three C4.1 migrations and tested locally on PostgreSQL 16 with pgcrypto 1.3. Covered paths: `apply_outbox_operation`, `resolve_sync_conflict`, `soft_delete_record`, `create_store_location`, `deactivate_store_location`. `resolve_sync_conflict` and `apply_outbox_operation` also revalidate the decision fields after the lock wait.
- **Concurrency tests:** the reported two-session scenarios in `tests/phase-a-c4-1-final-concurrency.sh` and `tests/phase-a-c4-1-lock-order-prevention.sh` passed locally. Other write paths were checked statically only and were not tested concurrently.
- **Preflight:** `preflight_invoice_stock_links(p_store_id)` is defined and tested on local fixtures. **It has not been run on a restored copy of real historical project data.**
- **Git (checkpoint 2026-12-18):** the C4.1 files are committed in `0bd7be1` (`Complete C4.1 local implementation and evidence`) and pushed to `work/phase-a-foundation`. The local branch and the remote branch both point to `0bd7be1`. `main` is unchanged at `66ea0d9`. No merge to `main`, no deploy, and no migration was applied to the project database.
- **Closure:** C4.1 is **not closed**. Acceptance is **open** and needs `preflight_invoice_stock_links(p_store_id)` on an approved restored backup of real project data, read-only. C4.2 and C4.3 have not started.
- **Not implemented locally:** invoice versions, correction documents, account `2120`, the payout path, `v_invoice_effective_lines`, the new C4 RPCs and all Flutter changes remain design proposals (§2).

The local test run commands are in `docs/PHASE_A_C4_UNIFIED_PLAN.md` §17.

## 1. What was verified in the actual repository

| Area | Verified fact | Evidence |
|---|---|---|
| Sale stock movement | `process_sale_invoice_pre_accounting` writes `reference_type='invoice'`, `reference_id=invoice_id`, product and quantity. It does **not** write `invoice_item_id`; the column does not exist. | `20261214130000_phase_a_c3_conflict_production.sql` |
| Warehouses | Schema supports multiple store-scoped locations and transfers. Sales default to the resolved `main` location. "One warehouse" is therefore a business rule, not a database constraint. | `20261202160800_store_scoped_warehouses.sql`, `20261202163700_stock_transfer_lifecycle.sql` |
| Permissions | `sales.write` and `sales.void` exist and are granted to the seller (`cashier`). `sales.return.settle` and `sync.manage` are granted to the owner only. | `20261202160000_initial_schema.sql`, `20261202160300_business_returns_repair.sql`, `20261202162600_owner_seller_role_consolidation.sql` |
| Chart of accounts | Accounts include `2100` customer credit and `2110` unsettled anonymous customer returns. There is **no generic refund payable account**. | `20261202161500_phase3_accounting_hardening.sql` |
| Journal posting | `_post_journal_entry` allows `SALE`, `PURCHASE`, `RETURN`, `RETURN_SETTLEMENT`, `PAYMENT`, `EXPENSE`, `REVENUE`, `ADJUSTMENT`, `TRANSFER`. It has no `INVOICE_VOID`, `INVOICE_AMENDMENT` or settlement reversal source, and does not reverse entries automatically. | `20261202161500_phase3_accounting_hardening.sql`, `20261202161100_extension_same_store_integrity.sql` |
| Invoice versions | `invoices` has no `billing_version` or `settlement_version`. | `20261202160000_initial_schema.sql` |
| Payments and returns | `payment_allocations` is unique on `(payment_id, invoice_id)`. Payments can be split over several invoices. Returns and payments keep their original rows. No reversal table exists. | `20261202160000_initial_schema.sql`, `20261214130000_phase_a_c3_conflict_production.sql`, `20261202160300_business_returns_repair.sql` |
| Conflict structure | C2 added `operation_id`, `resolution_operation_id`, `resolution_request_hash`, `cancellation_reason_code`; `QUEUED` and `CANCELLED` exist for conflicts. C3 records conflicts with `outbox_id = NULL`. | `20261214120100_phase_a_c2_conflict_structure.sql`, `20261214130000_phase_a_c3_conflict_production.sql` |
| Outbox states | Server `sync_outbox` allows `PENDING, IN_PROGRESS, SYNCED, FAILED, CONFLICT`. Local SQLite allows `PENDING, SYNCED, CONFLICT, FAILED`. Neither has `RESOLVED` or `CANCELLED`. | `20261202160000_initial_schema.sql`, `apps/atack_plus_app/lib/src/atack_database.dart` |
| Generic resolver | `resolve_sync_conflict` refuses financial/inventory tables and does not resolve `INVOICE`. | `20261202161700_phase3_sync_push_hardening.sql` |
| Lock helpers | Commercial RPCs use `_claim_business_operation`, which locks `store_sync_counters` first. | `20261202161300_business_operation_lock_order.sql` |
| Legacy write paths | `apply_outbox_operation`, `soft_delete_record`, `resolve_sync_conflict`, `create_store_location` and `deactivate_store_location` do **not** take `store_sync_counters` first; they can deadlock with a commercial RPC that holds the counter and waits for the same product/customer/location row. | `20261202161700_phase3_sync_push_hardening.sql`, `20261202160800_store_scoped_warehouses.sql` |
| C3 report header | It said "Not pushed" and "closure changes are in the working tree". That was outdated after `c8d6682`. | Corrected in `docs/PHASE_A_C3_REPORT.md` |

## 2. Design decisions that remain proposals

On 2026-12-17, item 9 is implemented locally (pending acceptance, see §0), and `preflight_invoice_stock_links` is implemented locally (§3). The rest is not in the code yet and requires the owner's approval:

1. Add `invoice_item_id`, `correction_id` and `reversal_of_movement_id` to `stock_movements`, with the three partial unique indexes in plan §2.3.
2. Change the sale RPC to write `invoice_item_id`.
3. Add `billing_version` and `settlement_version`, default and backfill `1`, and define when each increments.
4. Create unified `invoice_correction_documents` with child tables for line revisions, settlement reversal lines and refund obligations.
5. Keep original `invoice_items` immutable and use append-only line revisions plus `v_invoice_effective_lines`.
6. Add account `2120 Customer Refund Payables` and the `process_invoice_refund_payout` path. Do not reuse `2110`.
7. Reject changing the product of an existing line; block amendments on invoices with returns; block void after an amendment.
8. Require the owner role in addition to the domain permission for every C4 path.
9. Harden the legacy write paths so every financial/inventory writer takes the store counter first.
10. Add `resolve_invoice_conflict`, `cancel_sync_conflict`, `sync_operation_outcomes`, and terminal Outbox states `RESOLVED`/`CANCELLED`.

## 3. Tables, functions and policies affected

**Tables altered:** `stock_movements`, `invoices`, `invoice_items` (only nullable `created_by_correction_id`), `journal_entries` (`reverses_journal_entry_id`), `sync_outbox` (status check), `chart_of_accounts` (account `2120`).

**New tables:** `invoice_correction_documents`, `invoice_line_revisions`, `invoice_settlement_reversal_lines`, `invoice_refund_obligations`, `sync_operation_outcomes`.

**New view:** `v_invoice_effective_lines`.

**Functions changed:** `process_sale_invoice_pre_accounting`, `process_customer_payment_pre_accounting` (settlement version only), `process_sale_return` (settlement version and effective lines), `_post_journal_entry`, `validate_journal_source_same_store`, `_claim_business_operation` (shared counter helper), `apply_outbox_operation`, `soft_delete_record`, `resolve_sync_conflict`, `create_store_location`, `deactivate_store_location`, `seed_default_chart_of_accounts`.

**New functions:** `_lock_store_sync_counter`, `_require_active_store_owner`, `_execute_invoice_void`, `_execute_invoice_amendment`, `_execute_invoice_settlement_reversal`, `_assert_invoice_financial_integrity`, `process_invoice_void`, `process_invoice_amendment`, `process_invoice_settlement_reversal`, `process_invoice_refund_payout`, `resolve_invoice_conflict`, `cancel_sync_conflict`, `get_sync_operation_outcome`, `preflight_invoice_stock_links`, `link_provable_legacy_invoice_movements`. Only `_lock_store_sync_counter` and `preflight_invoice_stock_links` are implemented locally (pending acceptance); the others are proposals.

**Policies / privileges:** no new seller permissions. Owner role plus domain permission is enforced inside C4 RPCs. Generic resolver stays unchanged and must still reject the five financial/inventory domains. New tables should follow the existing model: read through approved paths, no write grant to `authenticated`.

## 4. Dependencies between C4.1, C4.2 and C4.3

- **C4.1 → C4.2:** C4.2 needs invoice versions, correction documents, unified line model and hardened write-path locking. C4.2 must not start before C4.1 closes.
- **C4.1/C4.2 → C4.3:** Flutter operation types and expected-version fields depend on the final SQL payload names and resolution outcomes.
- **Within C4.1:** preflight, historical-link classification, single-warehouse check and legacy lock hardening are prerequisites for lifecycle corrections.
- **C4.3 acceptance:** depends on C4.1 and C4.2 contracts and on the full SQL CI set.

## 5. Remaining risks and open questions

1. **Single warehouse is not enforced by schema.** Transfers and extra locations still exist. C4 will not add multi-warehouse logic, but a legacy or concurrent transfer can violate the single-location assumption. The owner must decide whether to disable transfers/extra locations in production or rely on a fail-closed preflight.
2. **Account `2120` and payout path do not exist.** They are new design requirements in C4.1.
3. **Append-only invoice lines add complexity.** Returns and Flutter pull must read `v_invoice_effective_lines` and new revision tables. Editing `invoice_items` directly would be simpler but violates the "do not modify a confirmed invoice record" rule.
4. **C3 conflicts have no server `sync_outbox` link.** A device needs an explicit outcome read path (`sync_operation_outcomes` + RPC) to learn `RESOLVED`/`CANCELLED`.
5. **Legacy updates can still deadlock on paths that do not take the counter first.** The lock order is fixed and tested locally for the paths listed in §0; the other paths are not yet covered.
6. **Seller holds `sales.void` and `sales.write`.** Owner-role checks are mandatory; permission checks alone are not enough.
7. **No real Supabase Auth/Staging run** was made in this environment. The Staging auth smoke test is still pending.
8. **Only the C4.1 lock hardening and Preflight were executed locally.** No other proposed C4 behavior is claimed as working.

## 6. Acceptance and closure summary

The full 24+ test matrix is in `docs/PHASE_A_C4_UNIFIED_PLAN.md` §12. It covers cancellation, amendment, returns blocking, overpayment credit/refund, split payment reversal, journal balance, customer balances, stock integrity, double reversal prevention, ambiguous legacy movements, audit/stock/journal failure rollback, retries and payload reuse, five two-session concurrency scenarios, fresh DB plus migration replay, and owner/seller permission tests.

Closure conditions:
- **C4.1:** preflight is read-only and passes; no legacy auto-link; all lifecycle, accounting, stock, payout and rollback tests pass on PostgreSQL 16; legacy writer lock order is hardened; no seller can execute C4.
- **C4.2:** owner-only resolution/cancellation is atomic; repeat request is idempotent; changed request is rejected; queued conflicts open in order; no lost conflict; no deadlock in two-session tests.
- **C4.3:** `flutter analyze` and full `flutter test` pass; terminal Outbox states never resend; migration replay is idempotent; all CI and concurrency scripts pass on one head.

## 7. What still blocks production after C4

1. Explicit owner approval of Revision 4 before any implementation.
2. Decision on the single-warehouse operational rule and legacy blocked links.
3. Approval of account `2120`, payout path and `CREDIT` versus `REFUND` policy.
4. Real Staging Supabase Auth/role smoke test, including seller denial.
5. Full PostgreSQL 16 CI and Flutter checks on one committed head.
6. Migration replay and preflight evidence from a copy of real data.
7. Final C4 report and independent review before deployment.
8. No Flutter UI is part of C4; any owner screen needs separate approval.


---

## 8. قرار المرحلة — 2026-12-18

أُغلقت C4.1 إدارياً ضمن نطاق ما نُفّذ واختُبر محلياً، مع تسجيل دورة حياة الفاتورة الكاملة وحساب 2120 ومسار الاسترداد كتبعيات مؤجلة لا كوظائف مكتملة. فحص بيانات STAGING للقراءة فقط أظهر عدم وجود فواتير أو حركات مخزون تاريخية، ولذلك أُغلق فحص الربط التاريخي على أنه N/A حالياً. لم تُطبّق migrations على STAGING.

الانتقال إلى C4.2 يبدأ بتدقيق وإعادة مواءمة التبعيات؛ لا يبدأ التنفيذ البرمجي قبل خطة موحدة تغطي المتطلبات المؤجلة واعتمادها. لا دمج أو نشر أو Flutter UI، ولا تغيير في قواعد البيانات ضمن هذا القرار.

---

## 9. تصحيح توثيقي — 2026-12-18

يُصحح هذا القسم عبارة §8 التي صنّفت دورة حياة الفاتورة وحساب `2120` ومسار الاسترداد كتبعيات مؤجلة غير مكتملة. لم يذكر المالك أنها غير مكتملة، ولم يكن لدينا تدقيق شامل حديث يثبت ذلك. حالتها الفعلية **غير محسومة في هذا السجل**؛ ويجب التحقق منها من الشيفرة والترحيلات والاختبارات قبل أي حكم. قرار إغلاق C4.1 والانتقال إلى C4.2 لا يتغير. على تدقيق C4.2 أن يحدد الموجود فعلاً ويمنع تكرار تنفيذه.
