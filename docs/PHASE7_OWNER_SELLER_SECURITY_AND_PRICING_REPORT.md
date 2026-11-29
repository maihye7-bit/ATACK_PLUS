# Stage 7 — Owner/Seller Security, Pricing, Function Hardening and Audit Report

**Date:** 2026-11-29  
**Branch:** `repair/verified-fixes`  
**Verified commit:** `90c530a007e33d0422e87d1df1e94f54daba995e`  
**Status:** Server-side Stage 7 implementation and CI verification complete. Staging/client acceptance remains separate Stage 8 work.

## 1. Implemented security boundaries

### Owner and seller permissions
- The owner retains store-wide administrative and operational visibility.
- Sellers remain isolated to their own customer payments and customer-ledger rows; payment allocations are visible only when attached to invoices created by that seller.
- The owner retains visibility across all sellers' records.
- The active business role model remains `owner` and `cashier`; `cashier` is the technical database key for the seller, not a separate business job.
- `manage_store_user_role` cannot delegate the `owner` role. The owner-created user profile path also cannot create a second owner; first-store provisioning remains the initial owner-creation path.

### Product price authority
- Only the owner can set a per-product seller discount ceiling.
- Sellers can read the allowed ceiling for a product through `get_seller_product_discount_limit`; the owner-only policy table is not readable by sellers.
- The database validates the effective unit price after line discounts inside the invoice-item trigger. The check applies even when a seller uses the SECURITY DEFINER sale RPC.
- A seller cannot modify the product's base sale price or purchase cost.
- An exceptional discount requires an owner approval bound to the exact invoice, seller and product, with a reason and a 15-minute expiry. Seller self-approval is denied.

### Sale price audit evidence
- `sale_price_audit_snapshots` is a server-only, immutable, owner-readable audit table.
- For new sale lines it records the original list price at the time of sale, actual unit price, effective unit price after line discount, line discount amount, discount percentage, quantity/unit, invoice and invoice-item identity, and seller identity.
- The same snapshot event is written to the append-only central `audit_logs` table in the same transaction.
- Product-unit `sale_price` and `purchase_price` changes receive before/after audit events. Product-level `default_sale_price` and `cost_price` remain covered by the existing product audit trigger.
- Historical list prices are not reconstructed from today's product price. Legacy invoice lines without an original snapshot are not assigned a guessed value; seller repricing of such legacy lines fails closed.

## 2. Function, schema and table privilege hardening

- SECURITY DEFINER functions are checked for trusted ownership and fixed safe `search_path`.
- PUBLIC and `anon` execution is revoked across functions in `public` and `extensions`. Extension functions are explicitly available to `authenticated` and `service_role` only; internal trigger functions are not directly executable by clients.
- Default privileges revoke PUBLIC function execution for future functions created by the migration owner.
- Untrusted roles cannot CREATE in the `public` or `extensions` schemas.
- The complete security catalog reports all 65 public tables have RLS enabled.
- No public table/view is readable by `anon`; anon has no table writes.
- `authenticated` has no direct table DML grants; business writes remain RPC-controlled.
- No public sequence privileges are granted to anon or authenticated.
- The function inventory distinguishes authenticated application RPCs from service-role sync functions.

## 3. Regression and CI evidence

The following runs passed on verified commit `90c530a007e33d0422e87d1df1e94f54daba995e`:

- [SQL Migration Smoke Test — run 46259953196](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46259953196) — PASS.
- [Supabase Auth Integration — run 46259953217](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46259953217) — PASS, including real owner/seller JWT and PostgREST tests and the D3.2 synchronization integration regression.

Coverage includes seller discount ceiling enforcement, owner approval, seller self-approval denial, owner-role provisioning denial, owner-only price snapshot visibility, seller financial row isolation, append-only audit behavior, complete RLS/security catalog regression, and the existing SQL/Auth/SQLite/concurrency regression suite.

## 4. Boundaries and remaining work

- All CI migrations and tests ran against disposable PostgreSQL, Supabase and SQLite environments.
- No persistent local, staging or production database was migrated.
- No merge to `main` occurred.
- Flutter remains deferred as explicitly agreed. The owner price-policy screen and seller discount-entry UI have not been connected; the server-side RPC and database enforcement are ready for later client integration.
- Managed Supabase staging acceptance, client integration, full offline multi-device replay and backup/restore acceptance remain Stage 8 work.
- Stage 6 remains partial: the production conflict producer/ingestion path and dedicated inventory/financial conflict-resolution workflows are still not evidenced. Stage 7 does not close that separate gap.

**Conclusion:** Stage 7's server-side R1–R7 security, pricing, RLS, function-grant and audit implementation is CI-verified. Proceed to Stage 8 only after the user's approval; do not apply this migration to a persistent database without separate approval.
