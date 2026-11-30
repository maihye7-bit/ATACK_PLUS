# SQLite Fixed-Point Storage Audit

Status: audit artifact; no schema or database changes have been applied.
Branch: `repair/verified-fixes`

## Purpose

SQLite's `NUMERIC(p,s)` declaration does not guarantee decimal storage. SQLite may store values as INTEGER or REAL depending on affinity and the bound value. The Flutter foundation therefore needs an explicit integer-scaled storage contract for exact money and quantity arithmetic.

The existing Dart `Fixed4` type stores four-decimal values as signed integers scaled by 10,000. It is a useful primitive, not yet a complete database migration strategy.

## Inventory from the canonical Phase 1 SQLite schema

Source: `docs/SQLITE_SCHEMA_PHASE1_FIXED.md`.

| Table | Columns | Declared scale / type | Initial classification |
|---|---|---:|---|
| products | cost_price, default_sale_price, minimum_stock, max_stock | NUMERIC(18,4) | Fixed4 money/quantity; nullable max_stock preserved |
| products | tax_rate | NUMERIC(5,2) | Fixed2 percentage, range 0–100 |
| products | weight, length, width, height | NUMERIC(10,3) | Fixed3 physical measurements |
| product_units | conversion_factor | NUMERIC(18,6) | Fixed6 conversion ratio |
| product_units | sale_price, purchase_price | NUMERIC(18,4) | Fixed4 money |
| stock | quantity, reserved_quantity, available_quantity | NUMERIC(18,4) | Fixed4 quantity; generated available value must use same scale |
| stock_movements | quantity, cost_per_unit, total_value, shortage_quantity | NUMERIC(18,4) | Fixed4 quantity/money |
| stock_transfer_items | quantity, sent_quantity, received_quantity, cancelled_quantity, cost_per_unit, total_value | NUMERIC(18,4) | Fixed4 quantity/money |
| customers | credit_limit, current_debt, total_sales | NUMERIC(18,4) | Fixed4 money |
| customer_ledgers | amount, balance | NUMERIC(18,4) | Fixed4 money |
| customer_payments | amount | NUMERIC(18,4) | Fixed4 money |
| payment_allocations | allocated_amount | NUMERIC(18,4) | Fixed4 money |
| suppliers | current_debt | NUMERIC(18,4) | Fixed4 money |
| purchases | supplier_invoice_amount, subtotal, discount_total, tax_total, total_amount, paid_amount, remaining_amount | NUMERIC(18,4) | Fixed4 money |
| purchase_items | quantity, unit_price, cost_per_unit, tax_amount, line_total | NUMERIC(18,4) | Fixed4 quantity/money |
| purchase_items | tax_rate | NUMERIC(5,2) | Fixed2 percentage |
| supplier_ledger | amount, balance | NUMERIC(18,4) | Fixed4 money |
| supplier_payments | amount | NUMERIC(18,4) | Fixed4 money |
| invoices | subtotal, discount_total, tax_total, total_amount, paid_amount, remaining_amount | NUMERIC(18,4) | Fixed4 money |
| invoice_items | quantity, unit_price, cost_per_unit, discount_amount, tax_amount, line_total | NUMERIC(18,4) | Fixed4 quantity/money |
| invoice_items | discount_percent, tax_rate | NUMERIC(5,2) | Fixed2 percentage |
| sales_returns | total_amount | NUMERIC(18,4) | Fixed4 money |
| return_items | quantity, unit_price, line_total | NUMERIC(18,4) | Fixed4 quantity/money |
| expenses, revenues | amount | NUMERIC(18,4) | Fixed4 money |
| sync_log | duration_seconds | REAL | Not money/quantity; choose a documented integer time unit or retain REAL only if its semantics justify it |

The schema also has a multi-column declaration on `stock_transfer_items` line 448; `total_value` is Fixed4 money as well.

## Additional Phase 3 migration inventory

Sources: `docs/SQLITE_MIGRATION_PHASE3.sql`,
`docs/SQLITE_MIGRATION_PHASE3_STOCK_TRANSFERS.sql`,
`docs/SQLITE_MIGRATION_PHASE3_NEGATIVE_STOCK.sql`,
`docs/SQLITE_MIGRATION_PHASE3_INVENTORY_COUNT_AND_LEDGER.sql`.

- Purchase returns: `total_amount`, return-item `quantity`, `unit_price`, and `line_total` are Fixed4.
- Stock adjustments: `quantity`, `cost_per_unit`, `total_value`, and `shortage_quantity` are Fixed4.
- Inventory batches and stock balances: quantities, reserved quantities, and unit costs are Fixed4.
- Stock alerts: current quantity and threshold are Fixed4.
- Accounting journal/general-ledger debit, credit, total debit, and total credit values are Fixed4.
- Stock-count opening/system/reserved/counted quantities, opening unit cost, and opening value are Fixed4.
- Phase 3 transfer migration repeats Fixed4 quantity and money columns.
- Phase 3 negative-stock migration adds Fixed4 shortage/quantity columns.

## Required arithmetic contract

1. All FixedN values are stored as SQLite INTEGER scaled by 10^N. SQL comparisons and addition/subtraction are valid only when both operands have the same scale.
2. Multiplying two scaled values produces scale N+M; divide by the corresponding scale with an explicit rounding rule before persisting the target scale.
3. Division and weighted-average cost calculations must use integer intermediates with overflow-safe handling in Dart (BigInt), not SQLite REAL arithmetic.
4. Conversion-factor application (Fixed6 × Fixed4 quantity) needs an explicit output scale and rounding policy.
5. Percentages (Fixed2) must not be silently treated as Fixed4. Tax/discount amount calculations need a single documented rounding rule.
6. Generated columns, CHECK constraints, triggers, views, and every migration must be updated consistently with the storage scale.
7. JSON Change Log / Outbox payloads must define whether numeric values are serialized as scaled integers or decimal strings. Do not mix representations.
8. Preserve NULL separately from zero. Keep sign and negative-stock semantics intact.
9. Never use Dart `double` for money, quantities, conversion factors, percentages, or financial calculations.

## Migration safety gates

Before writing or running a data migration:

- Identify every affected column in the canonical schema and every later migration, including combined-column declarations.
- Search all triggers, views, indexes, constraints, test fixtures, and SQL expressions that read or write those columns.
- Define versioned migration steps and a rollback/backup strategy.
- Read legacy values as their actual SQLite storage class (`typeof()`) and validate their decimal representability at the target scale.
- Convert only values that can be represented exactly under the declared scale. Abort atomically with a diagnostic for values that cannot be converted; never round legacy money/stock silently.
- Validate row counts, NULL counts, sign constraints, foreign keys, generated values, ledger totals, and before/after decimal equality.
- Test against copied fixtures representing old database versions and realistic business history. Do not run against production or hosted Supabase.
- Ensure old app versions cannot open a database after an incompatible schema change without an explicit version gate.

## Known high-risk SQL to rewrite and test

- `SQLITE_MIGRATION_PHASE3_INVENTORY_COUNT_AND_LEDGER.sql` calculates opening inventory value with `ROUND(MAX(s.quantity,0)*MAX(COALESCE(p.cost_price,0),0),4)`. With scaled integers, multiplying two Fixed4 integers yields scale 8; the formula must rescale exactly and apply the approved rounding rule.
- Generated `available_quantity = quantity - reserved_quantity` remains valid only when both stored values use the same scale.
- Any stock quantity × unit-cost calculation, tax/discount percentage calculation, unit conversion, weighted-average cost, return valuation, and journal balancing must be audited as a full arithmetic expression, not merely a column type replacement.
- Change Log triggers serialize old/new values. Their payload contract must be updated together with local repositories and sync serializers.

## Current implementation status

- `Fixed4` exists and its unit tests passed in CI.
- The canonical SQLite schema and Phase 3 migrations still use NUMERIC declarations.
- No SQLite schema conversion, local database adapter, or data migration has been implemented.
- No legacy database has been migrated by this work.
- This document is an audit checkpoint, not authorization to alter a live or hosted database.
