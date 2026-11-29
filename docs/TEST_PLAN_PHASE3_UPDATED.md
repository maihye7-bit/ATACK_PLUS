# ATACK PLUS — Phase 3 Test Plan (Returns, Inventory, Accounting)
# Builds upon TEST_PLAN_PHASE2_UPDATED.md

## 1. Phase 3 Test Categories

| Category | Unit Tests | Integration Tests | E2E Tests |
|----------|------------|-------------------|-----------|
| Sales Returns | 4 | 2 | 3 |
| Purchase Returns | 3 | 2 | 2 |
| Stock Adjustments | 3 | 2 | 2 |
| Inventory Expiry/Batch | 2 | 1 | 1 |
| Accounting (Ledger, COA, Reports) | 4 | 2 | 2 |
| Audit Logging | 2 | 1 | 1 |
| Security (RLS, Permissions) | 3 | 1 | 1 |

## 2. Sales Returns Tests (RPC: process_sale_return)

### Test Case STR-01: Full return with good items

```
Precondition:
- Product "Detergent" stock = 100 units
- Invoice INV-001 for 5 units created by Device A
- Device A online

Steps:
1. Call process_sale_return with id, invoice_id="INV-001", return_condition="GOOD", and items=[{invoice_item_id, product_id, quantity: 5, unit_id}]
2. Verify sales_returns row and return_items.invoice_item_id source reference
3. Verify stock increased by 5 units
4. Verify stock_movements type="RETURN_IN" created
5. Verify customer_ledgers entry with type="RETURN"
6. Verify one CREATE audit_logs event contains the original invoice and source-line snapshot

Expected Result:
- Return created with the original invoice-line unit value; client-supplied price cannot override it
- return_items.invoice_item_id identifies the exact original invoice item
- One detailed CREATE audit_logs event contains the original invoice ID and source-line snapshot
- Stock = 105 (original 100 + 5 returned)
- Ledger shows credit for customer
- Business transaction, Change Log event and audit snapshot are committed atomically

Actual Result: [تُملأ أثناء التنفيذ]
Status: ✅ PASS / ❌ FAIL
```

### Test Case STR-02: Partial return

```
Precondition:
- Invoice INV-002 for 10 units, customer debt = 5000 DZD
- Device B online

Steps:
1. Return 3 units from INV-002
2. Verify stock increased by 3 units
3. Verify customer_ledgers debt reduced by 3*unit_price
4. Verify stock_movements.quantity = 3
5. Verify the return audit snapshot retains invoice_item_id and the original line value

Expected Result:
- Partial return processed correctly
- Customer debt reduced proportionally
- No double-counting of return amounts

Actual Result: [تُملأ أثناء التنفيذ]
Status: ✅ PASS / ❌ FAIL
```

### Test Case STR-03: Return of defective/unusable items

```
Precondition:
- Product "Soap" stock = 10 units
- Return items with return_condition="DEFECTIVE"

Steps:
1. Process return with return_condition="DEFECTIVE"
2. Verify stock NOT increased
3. Verify no saleable-stock movement is created for DEFECTIVE/UNSALEABLE goods
4. Verify the return item, customer credit/ledger and audit snapshot record the condition

Expected Result:
- Saleable stock is unchanged and no RETURN_IN movement is posted
- Return is recorded for customer credit and accounting
- Audit snapshot records DEFECTIVE/UNSALEABLE condition

Actual Result: [تُملأ أثناء التنفيذ]
Status: ✅ PASS / ❌ FAIL
```

### Test Case STR-04: Prevent return exceeding original quantity

```
Precondition:
- Invoice INV-003 source line quantity = 3
- All 3 units have already been returned
- Attempt to return 1 additional unit from that same invoice line

Steps:
1. Try to return 1 additional unit when no unreturned quantity remains
2. Verify the original invoice-line quantity cap rejects the operation, regardless of current stock balance

Expected Result:
- Exception: "Return quantity exceeds sold quantity for invoice item"
- No return record, stock movement, ledger entry, or audit event is committed

Actual Result: [تُملأ أثناء التنفيذ]
Status: ✅ PASS / ❌ FAIL
```

### Test Case STR-05: Idempotency of returns

```
Precondition:
- First return call succeeded

Steps:
1. Call same process_sale_return with identical operation_id and payload
2. Verify response includes replayed=true

Expected Result:
- Success, replayed=true
- No duplicate stock movement
- No duplicate ledger entry
- Return count unchanged
- Audit event count remains exactly one

Actual Result: [تُملأ أثناء التنفيذ]
Status: ✅ PASS / ❌ FAIL
```

### Test Case STR-06: Return replay with different payload

```
Precondition:
- operation_id "return-001" already processed with quantity=5

Steps:
1. Call same operation_id with quantity=10
2. Verify error raised

Expected Result:
- Error: "Payload mismatch for idempotency key"
- outbox.status = 'CONFLICT'

Actual Result: [تُملأ أثناء التنفيذ]
Status: ✅ PASS / ❌ FAIL
```

## 3. Purchase Returns Tests (RPC: process_purchase_return)

### Test Case PRR-01: Full purchase return with credit

```
Precondition:
- Purchase PUR-001 has a source purchase item and accepted receipt line for 50 units at 100 DZD/unit
- Supplier debt = 5000 DZD
- Device online

Steps:
1. Call process_purchase_return with items=[{purchase_item_id, purchase_receipt_item_id, product_id, quantity: 10, unit_id}]
2. Verify purchase_returns row created
3. Verify stock reduced by 10 units
4. Verify supplier_ledger entry with negative amount
5. Verify supplier.current_debt reduced by 1000 DZD

Expected Result:
- Return item is linked to the exact original purchase/receipt line
- Stock in the selected warehouse decreases by 10
- Supplier debt decreases by the return value; any excess becomes supplier credit
- One POST audit_logs event records the original purchase and receipt-line snapshot

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

### Test Case PRR-02: Reject automatic cash refund for purchase return

```
Precondition:
- Same as PRR-01

Steps:
1. Call with refund_method="CASH"
2. Verify the RPC rejects the request before creating a return or payment
3. Verify no supplier_payments row, stock movement, or return audit event is committed

Expected Result:
- Exception: "Automatic cash/bank refunds are disabled"
- No cash payout is generated; the approved settlement is supplier debt reduction/supplier credit
- No partial return or accounting entry remains

Actual Result: [تُملأ أثناء التنفيذ]
Status: ✅ PASS / ❌ FAIL
```

### Test Case PRR-03: Return quantity exceeds available stock

```
Precondition:
- Only 5 units were accepted on the original purchase/receipt line
- Attempt to return 6 units

Steps:
1. Call process_purchase_return with quantity=6 and the exact original purchase/receipt line
2. Verify error

Expected Result:
- Exception: "Purchase return exceeds accepted received quantity" (source-line cap)
- A separate attempt exceeding available, unreserved stock in the selected warehouse is also rejected

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

### Test Case PRR-04: Prevent cross-path purchase over-return and verify audit idempotency

```
Precondition:
- One purchase item has 4 accepted units split across two receipt lines of 2 units each
- A first return of 3 units was submitted through purchase_item_id without a receipt ID

Steps:
1. Submit a second return of 2 units against one of the receipt lines
2. Verify the purchase-item aggregate rejects the combined 5-unit return
3. Verify the failed return, stock movement, supplier ledger and audit event all roll back
4. Replay the first operation with the same operation_id and payload

Expected Result:
- The total returned quantity across receipt-specific and compatibility paths cannot exceed 4 accepted units
- Rejected attempt leaves no business, inventory, ledger, journal or audit residue
- Replay returns replayed=true and does not duplicate the return or audit event

Actual Result: [تُملأ أثناء التنفيذ]
Status: PASS / FAIL
```

## 4. Stock Adjustment Tests (RPC: process_stock_adjustment)

### Test Case ADJ-01: Stock increase for lost/damaged items

```
Precondition:
- Product stock = 100 units
- Reason: "Found after inventory"

Steps:
1. Call process_stock_adjustment with adjustment_type="INCREASE", quantity=5
2. Verify stock_adjustments row created
3. Verify stock now = 105
4. Verify stock_movements type="ADJUSTMENT" created
5. Verify journal_entries created with CREDIT

Expected Result:
- Stock increased
- Proper journal entry (credit to inventory)
- Adjustment reason recorded

Actual Result: [تُملأ أثناء التنفيذ]
Status: ✅ PASS / ❌ FAIL
```

### Test Case ADJ-02: Stock decrease for damaged items

```
Precondition:
- Product stock = 100 units
- Device online

Steps:
1. Call process_stock_adjustment with adjustment_type="DECREASE", quantity=5
2. Verify stock_adjustments created
3. Verify stock = 95
4. Verify journal_entries created with DEBIT

Expected Result:
- Stock decreased
- Proper journal entry (debit to inventory expense)
- Reason required and recorded

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

### Test Case ADJ-03: Reject unauthorized negative stock adjustment

```
Precondition:
- Product available stock = 3 units
- Caller does not hold inventory.allow_negative
- Attempt to decrease by 5 units

Steps:
1. Call process_stock_adjustment with adjustment_type="DECREASE", quantity=5
2. Verify the operation is rejected and stock remains unchanged

Expected Result:
- Negative stock is rejected because inventory.allow_negative is absent
- No stock movement, adjustment row, or audit event is committed

Actual Result: [تُملأ أثناء التنفيذ]
Status: Pending CI evidence
```

Authorized negative adjustments are covered by **Stage 3 / Part B — D-016 negative-stock authorization** below; they require a non-empty reason, zero reserved quantity, and a valid registered-device credential.

### Test Case ADJ-04: Reason is required

```
Precondition:
- Device online

Steps:
1. Call process_stock_adjustment without reason
2. Verify error

Expected Result:
- Exception: "Reason for adjustment is required"

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

## 5. Inventory Expiry/Batch Tests

### Test Case INV-EXP-01: Check products expiring within 30 days

```
Precondition:
- Product with expiry_enabled=true
- Batch with expiry_date = NOW() + 15 days
- Device with reports.view permission

Steps:
1. Call check_inventory_expiry(store_id)
2. Verify returns products expiring soon

Expected Result:
- Returns list of products with expiry_date within 30 days
- Includes batch_number and quantity

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

### Test Case INV-LOW-01: Check low stock items

```
Precondition:
- Product with minimum_stock = 10
- Current available = 8
- Device with reports.view permission

Steps:
1. Call check_low_stock(store_id)
2. Verify returns low stock items

Expected Result:
- Returns products below minimum_stock threshold
- Shows current quantity vs minimum

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

## 6. Accounting Tests

### Test Case ACC-01: Double-entry balance validation

```
Precondition:
- After various business transactions
- Multiple journal entries created

Steps:
1. Query v_trial_balance
2. Verify total_debit = total_credit for each account
3. Verify sum of all balances = 0

Expected Result:
- Every journal entry has equal debit and credit
- Trial balance is balanced
- No orphaned entries

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

### Test Case ACC-02: Sale creates proper journal entries

```
Precondition:
- Sale of 1000 DZD cash, 50 DZD tax = 1050 DZD total
- COA has account 1200 (Inventory) and 4000 (Sales)

Steps:
1. Process sale via process_sale_invoice
2. Verify journal entry created
3. Verify ledger entries in general_ledger

Expected Result:
- Debit: Cash/Bank account
- Credit: Sales Revenue account
- Tax entry if applicable

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

### Test Case ACC-03: Return creates proper reversing entries

```
Precondition:
- After ACC-02, customer debt = 1050 DZD

Steps:
1. Process return via process_sale_return
2. Verify reversing ledger entries
3. Verify debt reduced

Expected Result:
- Credit: Sales Revenue (reverse)
- Debit: Customer account (reduce debt)

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

### Test Case ACC-04: Balance Sheet view accuracy

```
Precondition:
- Various transactions posted

Steps:
1. Query v_balance_sheet
2. Verify asset = liability + equity (accounting equation)

Expected Result:
- Balance sheet balances correctly
- No negative asset values outside normal range

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

## 7. Audit Logging Tests

### Test Case AUD-01: All critical operations logged

```
Precondition:
- Operations: sale, purchase, return, adjustment

Steps:
1. Perform each operation as user
2. Query audit_logs for user_id and store_id
3. Verify action, entity_type, entity_id recorded

Expected Result:
- Each operation creates audit_logs entry
- Contains user_id, store_id, action, entity info
- Cannot be modified/deleted by user

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

### Test Case AUD-02: Audit log protected by RLS

```
Precondition:
- Audit entry exists for store A

Steps:
1. Try to read audit_logs as user from store B
2. Try to modify audit_logs row

Expected Result:
- User cannot read other store's audit entries
- User cannot modify any audit entry

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

## 8. Security Tests

### Test Case SEC-01: Store isolation for returns

```
Precondition:
- Sale return exists in store A
- User from store B

Steps:
1. Try to read purchase_returns as user from store B
2. Try to create return for purchase from store A

Expected Result:
- User B cannot read return records from store A
- User B cannot create return for store A's purchase

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

### Test Case SEC-02: Permission enforcement for stock adjustment

```
Precondition:
- User with cashier role (no inventory.write permission)

Steps:
1. Call process_stock_adjustment
2. Verify error

Expected Result:
- Error 42501: "Missing permission: inventory.write"

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

### Test Case SEC-03: Cannot modify ledger directly

```
Precondition:
- General ledger entries exist

Steps:
1. Try to UPDATE general_ledger directly
2. Try to DELETE from journal_entries

Expected Result:
- RLS blocks direct write
- Only RPC functions can create/modify financial records

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

## 9. Concurrency Tests

### Test Case CONC-01: Concurrent stock adjustments

```
Precondition:
- Product stock = 100
- Device A and Device B attempt adjustment simultaneously

Steps:
1. Device A: increase 10 units
2. Device B: decrease 5 units (concurrently)
3. Verify one succeeds, one may conflict

Expected Result:
- No database race conditions
- Final stock = 105 (or 95 if different order)
- Both adjustments logged

Actual Result: [تُملأ أثناء التنفيط]
Status: ✅ PASS / ❌ FAIL
```

## 10. Integration Test Execution Order

1. Apply ATACK_PLUS_PHASE3_RETURNS_INVENTORY_ACCOUNTING.sql to clean database
2. Verify new tables exist
3. Verify new functions compile without errors
4. Verify new RLS policies are enforced
5. Run individual test cases above
6. Run concurrent test cases with multiple sessions
7. Verify audit log entries created for all operations

## 11. Environment Requirements

| Test Area | Required Environment |
|-----------|---------------------|
| SQLite Schema | SQLite 3.38+ with WAL mode |
| PostgreSQL Schema | PostgreSQL 15+ or Supabase |
| RPC Tests | Auth user with proper role |
| Concurrency Tests | Multiple database sessions |
| Integration Tests | Supabase staging project |

## 12. Test Execution Log Template

| ID | Environment | Test Steps | Expected | Actual | Status | Error Log |
|---|---|---|---|---|---|---|
| STR-01 | PostgreSQL | process_sale_return full | Stock +5, ledger | - | NOT RUN | - |
| PRR-01 | PostgreSQL | process_purchase_return | Debt reduced | - | NOT RUN | - |
| ADJ-01 | PostgreSQL | Stock increase | Stock +5, journal | - | NOT RUN | - |
| ACC-01 | PostgreSQL | Trial balance | Balanced | - | NOT RUN | - |
| SEC-01 | Supabase | Store isolation | Denied | - | NOT RUN | - |
| CONC-01 | PostgreSQL | Concurrent adj | No race | - | NOT RUN | - |

## 13. Production Deployment Checklist

Before deploying Phase 3 to production:

- [ ] Full PostgreSQL backup completed
- [ ] Staging environment tests: ALL PASS
- [ ] Test plan executed and logged
- [ ] RLS policies tested with real users
- [ ] Conflict resolution tested
- [ ] Audit logging verified
- [ ] Double-entry accounting verified
- [ ] Inventory adjustments verified
- [ ] Performance benchmarks recorded
- [ ] Rollback plan documented and tested

## 14. Verified Concurrent Returns and Stock Adjustments (2026-11-26)

Executed in the isolated PostgreSQL 16 CI database by
`tests/phase3-concurrency-returns-adjustments.sh`.

| Scenario | Verified result |
|---|---|
| Two simultaneous returns against separate invoices belonging to the same customer | PASS — both returns persisted; customer debt and credit remained correct; stock, return movements, customer ledgers and balanced journal entries reconciled |
| Two simultaneous stock adjustments against the same product (+10 and -5) | PASS — final quantity was 105; both adjustment records and stock movements persisted; both accounting journals balanced and reconciled to their ledger lines |

The return regression also validates that accounting allocation is read from the persisted result of the underlying return RPC, rather than from a stale pre-call customer-balance snapshot.

The first CI attempt exposed a fixture collision in generated adjustment numbers (the RPC derives its default number from the first eight UUID characters). The test was corrected to supply distinct explicit adjustment numbers. The final SQL workflow run passed, including both concurrency scenarios; the Supabase Auth integration workflow for the same test revision also passed.

Scope note: these results verify the two concurrency scenarios above in CI. They do not constitute staging or production acceptance, nor do they mark every Phase 3 test-plan item as executed.


## 15. Owner/Seller Role Consolidation — supersedes the earlier incorrect matrix

The previous RBAC regression tested `admin`, `accountant` and `stock_keeper` as if they were approved business roles. That test passed technically but validated the wrong business model and is **not accepted as project security evidence**.

The approved model is now:
- `owner`: the sole Super Admin identity with full store authority.
- `cashier`: retained only as the current technical database key for sellers; its displayed role name is corrected to **بائع**.
- `admin`, `accountant` and `stock_keeper`: legacy keys retained only to protect foreign-key/history compatibility. The consolidation migration disables them and removes their permission grants.

The migration includes a preflight that blocks if an active user still has a legacy role assignment. Such accounts must be explicitly reviewed and remapped; no automatic promotion or silent reassignment is allowed. Permission resolution also ignores inactive roles, and controlled role provisioning rejects them.

The replacement regression `tests/phase3-rbac-role-matrix-regression.sql` verifies:
- Only `owner` and the seller's technical `cashier` key remain active.
- The owner retains Super Admin permissions.
- The seller can sell, collect customer payments and read required product/stock information, while lacking user management, purchases, supplier payments, stock mutation, financial reporting, audit and sync administration.
- Inactive legacy role keys have no grants and cannot be assigned through the role-management RPC.
- The offline SQLite schema and guarded migration are checked by `tests/sqlite-owner-seller-role-regression.py`, including rejection of active legacy assignments and preservation of inactive historical assignments.

The earlier CI result for the five-role matrix (runs `45905700046` and `45905699770`) is superseded: it proves only that the old, incorrect test script executed successfully, not that the business role model was correct.

| CI workflow | Run | Result |
|---|---:|---|
| SQL migration smoke test (PostgreSQL role consolidation, owner/seller matrix and SQLite regression) | 45971206966 | PASS |
| Supabase Auth integration (applies the owner/seller consolidation migration, then exercises real Auth and PostgREST) | 45971206869 | PASS |

Both runs completed successfully on commit `f8a93b05662fe20f85e6d3af4ea275312f286983`. The migration was applied only to isolated CI databases; no production or user database was changed.

Scope note: the database/RPC/RLS role correction is verified in CI, but this repository branch contains no frontend or application UI source files, so seller/owner screen visibility and client-side role checks could not be inspected here. This is not staging or production acceptance and does not complete the overall Phase 3 security gate.


## Stage 3 / Part A — Store-scoped warehouses

| Test | File | Required result |
|---|---|---|
| Legacy PostgreSQL migration fixture | `tests/phase3-warehouse-legacy-fixture.sql` | Two stores with the old global location codes and inventory balances exist before migration |
| Store-scoped warehouse migration | `docs/PHASE3_REPAIR_010_STORE_SCOPED_WAREHOUSES.sql` | Each existing store receives three independent UUID locations; old stock, movement and adjustment rows are mapped using the owning product/store; unmappable rows fail the transaction |
| Warehouse isolation and lifecycle | `tests/phase3-warehouse-store-scope-regression.sql` | Same code is unique per store; cross-store location UUIDs are rejected; new stores receive defaults; owner-only create/deactivate RPCs work; default/non-empty warehouses cannot be deactivated; authenticated direct DML is denied |
| Existing SQLite database upgrade | `docs/SQLITE_MIGRATION_PHASE3_WAREHOUSES.sql` | Existing local balances and movements are mapped to store-specific locations; triggers reject cross-store and inactive-warehouse writes; location events enter the local Change Log |
| SQLite upgrade regression | `tests/sqlite-stage3-warehouse-migration-regression.py` | Data preservation, default location creation, Change Log events and foreign-key integrity pass |

**CI evidence:** SQL migration run [46152160403](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46152160403) PASS and Supabase Auth run [46152160425](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46152160425) PASS on commit `15a96ab5531a1fe56707b9233bf96e4683f7620c`.

**Acceptance boundary:** these tests verify PostgreSQL and SQLite schema/RPC behavior in disposable CI. They do not prove Flutter's local transaction/restart behavior or reconciliation of locally generated warehouse IDs with server-pulled location IDs; the repository has no Flutter client source.

---

## Stage 3 / Part B — D-016 negative-stock authorization

| Test | File / migration | Required result |
|---|---|---|
| PostgreSQL evidence schema | `docs/PHASE3_REPAIR_011_NEGATIVE_STOCK_AUDIT.sql` | Movement and adjustment rows carry operation, registered device, shortage and authorization state; device/operation ownership is constrained to the same store |
| Negative sale authorization | `docs/ATACK_PLUS_PHASE2_BUSINESS_RPCS.sql` | Sale can cross zero only with `inventory.allow_negative`, a non-empty reason, zero reserved quantity, and a valid credential for a device assigned to the authenticated user/store |
| Negative adjustment authorization | `docs/ATACK_PLUS_STOCK_ADJUSTMENT_REPAIR.sql` | Stock decrease crossing zero follows the same permission/reason/device contract |
| Direct-write bypass prevention | `docs/PHASE3_REPAIR_011_NEGATIVE_STOCK_AUDIT.sql`, `docs/ATACK_PLUS_PHASE3_SECURITY_HARDENING.sql` | Authenticated users cannot directly INSERT/UPDATE/DELETE stock balances or movements; trusted RPCs continue to work |
| D-016 end-to-end regression | `tests/phase3-negative-stock-policy-regression.sql` | Owner authorized sale/adjustment succeeds; seller without permission, missing reason/device, and revoked credential are rejected; operation replay creates no duplicate movement/audit |
| Existing SQLite database upgrade | `docs/SQLITE_MIGRATION_PHASE3_NEGATIVE_STOCK.sql` | Stock table is rebuilt without the legacy non-negative CHECK; reserved quantity remains constrained; a negative balance requires a matching authorized movement in the same transaction |
| SQLite local evidence regression | `tests/sqlite-stage3-warehouse-migration-regression.py` | Missing evidence is rejected; authorized movement followed by matching balance update succeeds; movement and adjustment evidence enters Change Log |

**CI evidence:** SQL migration run [46154120813](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46154120813) PASS and Supabase Auth run [46154120793](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46154120793) PASS on commit `42c037a3e014008bd1a388d4c4ffbab71bad486c`.

**Acceptance boundary:** SQLite proves the database transaction guard, not Flutter UI permission checks or restart recovery. The client must write the authorized movement first and update the balance with the same operation ID in one transaction; the server independently revalidates permission and device credentials on sync.

---

## Stage 3 / Phase 2 — Inter-warehouse stock transfer lifecycle

| Test | File / migration | Required result |
|---|---|---|
| Transfer schema and movement vocabulary | `docs/PHASE3_REPAIR_012_STOCK_TRANSFER_LIFECYCLE.sql` | Store-scoped transfer header, lines and immutable events; same-store product/warehouse/device/operation references; transfer-specific movement types and reference |
| Owner authorization and device binding | `docs/PHASE3_REPAIR_012_STOCK_TRANSFER_LIFECYCLE.sql` | Only an authenticated owner with `inventory.transfer` and a valid device credential can create/send/receive/cancel |
| Send and in-transit balance | `tests/phase3-stock-transfer-lifecycle-regression.sql` | Source available stock decreases; reserved stock cannot be transferred; destination stock remains unchanged until receipt |
| Partial/full receipt and idempotency | `tests/phase3-stock-transfer-lifecycle-regression.sql` | Partial receipt updates destination only; aggregate received quantity cannot exceed sent quantity; repeated operation does not duplicate movement, event or journal |
| Concurrent send serialization | `tests/phase3-stock-transfer-concurrency.sh` | Two concurrent transfers competing for the same unreserved source balance serialize; exactly one succeeds, one remains draft, and stock is not oversold |
| Cancellation and valuation | `tests/phase3-stock-transfer-lifecycle-regression.sql` | Draft cancellation has no stock effect; in-transit cancellation returns only unreceived quantity to source; sent, received and returned values post balanced Inventory/Goods-in-Transit journals |
| Warehouse lifecycle and audit/sync | `tests/phase3-stock-transfer-lifecycle-regression.sql` | A warehouse with unresolved transfer cannot be deactivated; every state transition has an immutable event, Change Log entry and audit record |
| Owner-only Pull | `docs/PHASE3_REPAIR_005_SYNC_PULL_RBAC.sql` | Transfer entities are allowlisted for incremental Pull but gated by `inventory.transfer`; seller accounts cannot read them |
| Existing SQLite upgrade | `docs/SQLITE_MIGRATION_PHASE3_STOCK_TRANSFERS.sql` | Expands movement vocabulary while preserving existing movement/evidence rows; creates store-scoped transfer tables, monotonic quantity constraints, immutable events and Change Log triggers |
| SQLite regression | `tests/sqlite-stage3-warehouse-migration-regression.py` | Migration preserves D-016 evidence; local send/partial-receive/cancel balances reconcile; cross-store references, over-receipt, pending-warehouse deactivation and event deletion are rejected |

**Acceptance boundary:** PostgreSQL CI exercises authenticated RPCs, authorization, device credentials, idempotency, concurrency-safe locking, inventory movements, accounting journals, audit and Change Log. SQLite CI validates the migration and local data invariants; it does not prove the missing Flutter client workflow, UI controls, restart recovery or online/offline reconciliation. Those remain open until Flutter source and device acceptance are available.

**CI evidence:** SQL Migration Smoke Test [run 46163835087](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46163835087) PASS and Supabase Auth Integration [run 46163835092](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46163835092) PASS on commit `7cbe59596c1a6d7da54857eae8ae9bfe7af4a4ac`. The SQL workflow applied the transfer migration, passed the lifecycle and concurrent-send tests, passed owner-only Pull visibility checks, and passed the SQLite existing-database migration regression.


## Stage 3 / Part D — D-021 auditable inventory count sessions

| Test | File / migration | Required result |
|---|---|---|
| Full warehouse count | `docs/PHASE3_REPAIR_013_INVENTORY_COUNT_AND_LEDGER.sql` | Snapshot every active product in one active store-owned warehouse, including zero-balance products |
| Partial product count | `tests/phase3-inventory-count-and-ledger-regression.sql` | Snapshot only the selected active products; reject duplicate, inactive or cross-store product references |
| Snapshot evidence | `stock_count_sessions`, `stock_count_items` | Preserve snapshot quantity, reserved quantity, warehouse, unit, snapshot cursor, creator, device and timestamp |
| Count entry | `record_inventory_count` RPC | Counted quantity is non-negative; discrepancy requires a reason; count entries are editable only while COUNTING |
| Submission | `submit_inventory_count_session` RPC | Every item must be counted; every shortage/surplus must have a reason |
| Approval | `approve_inventory_count_session` RPC | Requires `inventory.adjust`; rechecks snapshot against current stock and post-snapshot movement cursor; creates one independent stock adjustment per discrepancy |
| Accounting and audit | `tests/phase3-inventory-count-and-ledger-regression.sql` | Every applied adjustment creates a stock movement and balanced journal; session/item/event evidence enters Change Log and audit |
| Immutability | `guard_inventory_count_mutation()` | Approved/cancelled sessions and count events cannot be edited or physically deleted; correction requires a new adjustment/count |
| Stale snapshot | `tests/phase3-inventory-count-and-ledger-regression.sql` | Any unrelated movement after snapshot rejects approval with a serialization conflict; no stock overwrite |
| Owner/Seller isolation | D3.2 Pull allowlist and count regression | Owner with `inventory.adjust` can Pull count sessions/items/events; seller cannot read or create count sessions |
| Real Supabase Auth count lifecycle | `tests/supabase-d32-sync-auth-smoke.sh` | PASS — real owner JWT/device creates, records, submits and approves a count; owner Pull sees the session; seller Pull is empty and seller create is denied (Auth run [46180149641](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46180149641)) |
| Existing SQLite database | `docs/SQLITE_MIGRATION_PHASE3_INVENTORY_COUNT_AND_LEDGER.sql` | Preserve existing stock and movement rows; enforce local count state transitions, reason, immutable approval and Change Log writes |

## Stage 3 / Part E — stock ledger, valuation and accounting reconciliation

| Test | File / migration | Required result |
|---|---|---|
| Ledger baseline | `docs/PHASE3_REPAIR_013_INVENTORY_COUNT_AND_LEDGER.sql` | Capture current per-product/per-warehouse stock quantities and values plus store-level inventory/transit GL baseline under write locks |
| Movement sequence | `stock_movements.ledger_sequence` | Every existing and future movement has a unique monotonic ledger sequence; count snapshot boundaries are not timestamp-dependent |
| Quantity reconciliation | `reconcile_stock_ledger(UUID)` | Current warehouse quantity equals baseline plus signed post-baseline movements for IN/OUT, returns, adjustments and transfers |
| Valuation reconciliation | `reconcile_stock_ledger(UUID)` | Inventory value, purchase goods-in-transit and transfer goods-in-transit deltas reconcile to GL accounts 1200/1210 |
| Adjustment classification | `tests/phase3-inventory-count-and-ledger-regression.sql` | An adjustment movement without a matching same-store adjustment source is reported as unclassified and prevents a balanced result |
| Concurrency and idempotency | Existing stock adjustment and transfer concurrency suites plus count approval row locks | Competing stock writes serialize; duplicate operation replay cannot duplicate count approval, movements or journals |
| Offline SQLite ledger | `v_stock_ledger_reconciliation` and `tests/sqlite-stage3-warehouse-migration-regression.py` | Existing-database migration preserves the opening baseline; local count adjustment, stock movement and balance commit atomically and reconcile |

**Acceptance boundary:** PostgreSQL RPC/RLS/ledger behavior and SQLite schema/transaction guards are covered by CI. Flutter count screens, secure-device token storage, restart recovery and real online/offline conflict resolution remain unverified because the repository contains no Flutter application source. Staging acceptance and production database migration are not part of CI.

**CI status:** implementation and regression coverage have been added on `repair/verified-fixes`; the SQL migration smoke workflow runs the PostgreSQL and SQLite regressions, and the Supabase Auth workflow applies migrations 012/013 to a real local Supabase stack after the device/Pull dependencies. Mark the tests PASS only after those workflow results are observed. The Auth workflow now invokes `create_inventory_count_session`, `record_inventory_count`, `submit_inventory_count_session` and `approve_inventory_count_session` through PostgREST with real owner JWT/device credentials; it also checks owner Pull visibility, seller Pull isolation and seller write denial. This coverage is pending workflow execution and must not be marked PASS until the updated Auth workflow succeeds.

## D3.2 — Delete Event Contract, Tombstone and Reliable Pull/ACK

This section adds the integrated acceptance suite for the D3.2 server synchronization contract. It complements, and does not replace, the existing Stage 3 regression coverage.

### D3.2 test inventory

| Part | Test file / workflow | Required result |
|---|---|---|
| R1 — Pull RBAC | `tests/phase3-sync-pull-rbac-regression.sql` | Seller sees own sales chain and permitted shared data; owner sees all store data; hidden financial/purchase events are not exposed |
| R2 — Device credentials | `tests/phase3-device-credential-regression.sql` | Correct user/device/token binding; wrong token, cross-user device, rotated or revoked credential rejected |
| R3 — Delivery ACK | `tests/phase3-sync-delivery-ack-regression.sql` | Only a server-issued page can be ACKed; page replay stable; cross-device ACK rejected; duplicate ACK idempotent |
| R3/R6 — Large pages | `tests/phase3-sync-delivery-ack-regression.sql` | 1,201 visible events are delivered in 500/500/201 pages without gaps or duplicates |
| R4 — Tombstone identity | `tests/phase3-tombstone-event-contract-regression.sql` | Canonical DELETE envelope contains original entity identity and separate tombstone ID; tombstone is logged before target UPDATE |
| R5 — Device progress | `tests/phase3-tombstone-device-progress-regression.sql` | Two devices advance independently; legacy global Tombstone fields do not imply all-device delivery |
| R6 — Page boundaries | `tests/phase3-sync-pagination-boundary-regression.sql` | 499, 500 and 501 event boundaries are correct |
| R6 — Concurrent writes | `tests/phase3-sync-page-concurrency.sh` | Event committed after page snapshot appears on the next page after ACK, with no gap |
| R7 — Real Auth/PostgREST | `tests/supabase-d32-sync-auth-smoke.sh` | Real Supabase JWTs exercise seller/owner Pull, device registration/rotation/revocation, delivery ACK and canonical Tombstone event |

### Client acceptance requirements

When the Flutter client is added, it must:
1. Store the device token only in the platform secure store (Android Keystore / Windows protected credential storage); never log or serialize it into ordinary application logs.
2. Request pages without supplying a client-chosen Cursor.
3. Apply all visible events in one local database transaction.
4. Persist the Delivery ID in the same local transaction as the event changes.
5. ACK only after local commit succeeds.
6. If the local transaction fails, do not ACK; retry the same server page.
7. If local commit succeeds but the ACK response is lost, retry the same Delivery ID; server ACK is idempotent.
8. Apply Tombstone by `store_id + table_name + record_uuid`, preserve `tombstone_id` separately, and never let an older UPDATE reactivate a deleted record.
9. Continue to the next page only after ACK of the current page.
10. Test restart, offline retry, duplicate delivery, two devices, stale UPDATE after Tombstone, and local rollback.

### D3.2 acceptance status

- SQL Migration Smoke Test: R1–R6 passed on isolated PostgreSQL 16 CI, run [46133874587](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46133874587).
- Real Supabase Auth/PostgREST D3.2 test: [run 46133874590](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46133874590) — completed / success using real owner/seller JWTs. The test verified seller invoice isolation, owner visibility, hidden purchase filtering, delivery-bound ACK, cross-device rejection, Tombstone envelope, credential rotation and revocation.
- Flutter local transaction and restart tests: not executable because the repository does not yet contain the Flutter application source.
- Staging/production migration acceptance: not performed.
- No persistent user database has been modified and no merge to `main` has been performed.


### Stage 3 / Parts D–E — real Auth and SQL CI confirmation (2026-11-28)

- SQL Migration Smoke Test [run 46180149491](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46180149491) — completed / success on commit `0ff29037080e4fa52c256f22c9a28545e982f43a`.
- Supabase Auth Integration [run 46180149641](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46180149641) — completed / success on the same commit. The real-JWT count lifecycle, owner Pull visibility, seller Pull isolation and seller write denial all passed.
- The Auth Pull failure preceding this run was traced to Migration 008 recreating the page function with an outdated table allowlist after Migration 007. Migration 008 now preserves the inventory count, transfer and location table entries; the final runtime function is validated by the Auth smoke test.
- This closes the CI evidence gap for the server-side count RPC authorization and Pull path. It does not close Stage 3/G3: Flutter client behavior, local atomic apply/ACK, secure token storage, restart recovery, real online/offline replay and staging acceptance remain open.
- CI used disposable/local test databases only. No persistent database migration and no merge to `main` occurred.

---

## Stage 4 — Device lifecycle and cursor integrity

| Test | Migration / test | Required result |
|---|---|---|
| Existing-state preflight | `docs/PHASE4_REPAIR_001_DEVICE_LIFECYCLE_CURSOR_INTEGRITY.sql` | Invalid, cross-store or orphaned device references fail before constraints are installed; ambiguous legacy cursor values fail for manual review |
| Device credential ownership | `device_credentials` | Device, assigned user and registering actor must reference the same store through composite FKs |
| Cursor identity | `sync_cursors.device_uuid` | Legacy TEXT device key is normalized to UUID and backed by a composite same-store FK to `devices(id,store_id)` |
| Canonical checkpoint | `sync_cursors.last_pull_seq` | Non-negative BIGINT is authoritative; `cursor_value` is a trigger-maintained compatibility mirror and cannot diverge |
| Delivery ownership | `sync_delivery_pages` | Delivery evidence is bound to the issuing device and same store; device deletion cannot orphan it |
| Registration and approval | `register_sync_device` | Only an authenticated user with `sync.manage` can register/approve a device for an active user in the same store; raw token is returned once and only its hash is stored |
| Revocation | `revoke_sync_device` | Revocation is audited and idempotent; revoked credentials cannot Pull, create Push/Outbox entries, apply pending Outbox work or ACK an issued page |
| Rotation and replacement | `rotate_sync_device_credential` | Rotation invalidates the old token; revoked credentials cannot be reactivated; replacement receives a new device identity and independent cursor |
| Telemetry separation | `devices.is_online` | An offline telemetry flag does not authorize or block sync; credential state is authoritative |
| End-to-end lifecycle regression | `tests/phase4-device-lifecycle-cursor-regression.sql` | Invalid UUID, negative cursor, cross-store references, orphan deletion, revocation, replacement and audit assertions pass |
| Real Auth/PostgREST regression | `tests/supabase-d32-sync-auth-smoke.sh` | Real owner/seller JWTs prove revoked-device Pull, Push creation, pending Outbox apply and ACK are denied |

**CI status:** migration and SQL regression are wired into SQL Migration Smoke Test; migration and real-JWT lifecycle assertions are wired into Supabase Auth Integration. Mark PASS only after observing the workflow results on the current branch commit.

**Acceptance boundary:** CI uses disposable/local test databases. No persistent local, staging or production database has been migrated. The repository still has no Flutter source, so secure device-token storage, client restart recovery and actual online/offline replay remain unverified.

### Stage 4 — CI execution evidence (2026-11-29)

**Result: PASS for server-side migration, SQL regression, and real Auth/PostgREST lifecycle checks.** Both workflows completed successfully on commit `1aa2edb70fa647d25e21bb7ea2a339aeebaaed1c`:

- SQL Migration Smoke Test: [run 46247420521](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46247420521) — PASS.
- Supabase Auth Integration: [run 46247420534](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46247420534) — PASS. This includes the real owner/seller JWT lifecycle assertions for revoked-device Pull, Push creation, pending Outbox application and ACK denial.

The Auth smoke test's revoked-device Push fixture uses `customers`, one of the five tables explicitly enabled by the generic Push contract; it does not broaden the production allowlist. Earlier failed Auth attempts were test-fixture mistakes (unsupported Push tables), corrected before these successful runs.

**Acceptance boundary:** this is disposable/local CI evidence only. No persistent local, staging or production database was migrated. Flutter secure token storage, restart recovery, actual online/offline replay and device acceptance remain unverified because the repository has no Flutter source. Stage 4 server-side CI gate is satisfied; broader client/staging acceptance is not closed.


---

## Stage 5 — additional server-side atomicity regression (2026-11-29)

Added `tests/phase5-change-log-atomicity-regression.sql` and wired it into SQL Migration Smoke Test. The test deliberately writes a Change Log event inside a savepoint, rolls the write back, then verifies both that the event is absent and that the per-store transactional cursor counter returned to its prior committed value. This proves rollback does not leave a phantom event or consume a committed cursor.

**Status: PASS for the server-side rollback/cursor atomicity regression.** SQL Migration Smoke Test [run 46250616852](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46250616852) passed on commit `fdc929a79206ee50c446afcbcc5e7f4f34c2a1a8`. This remains server-side evidence only. The client-side rule — apply the complete page and persist its Delivery ID in one local transaction before ACK — remains deferred until Flutter source is available. No persistent database migration and no merge to `main` were performed.


## Stage 5 — immutable pending-page replay and Change Log source coverage (2026-11-29)

**Finding and correction:** the prior Pull implementation recalculated the event page on every retry. A new event arriving while a page was still pending could therefore change the payload, page hash and delivery ID before ACK. This violated the intended stable-delivery retry contract.

**Implementation:** `docs/PHASE5_REPAIR_001_STABLE_DELIVERY_REPLAY.sql` adds a server-side JSONB snapshot of each issued page. Pull now returns the same stored payload, delivery ID and hash while that page remains unacknowledged, regardless of later Change Log writes. A partial unique index enforces at most one pending page for a device/table/cursor/credential-version. The migration deliberately fails closed if legacy pending delivery rows exist; they must be drained or explicitly resolved before applying the migration.

**Regression coverage:**
- `tests/phase3-sync-delivery-ack-regression.sql` appends a later Change Log event between Pull and retry, proves the pending page identity/hash/content remain stable, ACKs it, then proves the later event is delivered on the next page.
- `tests/phase5-change-log-atomicity-regression.sql` proves a rolled-back Change Log write leaves neither an event nor a committed cursor increment.
- The same Stage 5 regression verifies every table in the final Pull allowlist has an enabled AFTER ROW Change Log trigger, and that each trigger-backed entity remains in the final Pull allowlist.

**CI evidence:** SQL Migration Smoke Test [run 46250616852](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46250616852) and Supabase Auth Integration [run 46250616874](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46250616874) both completed successfully on commit `fdc929a79206ee50c446afcbcc5e7f4f34c2a1a8`. SQL CI includes the immutable replay, 499/500/501 boundaries, multi-page delivery, concurrency, Change Log rollback and complete Pull-trigger coverage. Auth CI applies the migration and exercises the real JWT/PostgREST synchronization path.

**Acceptance boundary:** Stage 5 server-side migration, SQL regression and real Auth/PostgREST CI checks are verified. Flutter local transaction atomicity, durable Delivery ID persistence, failed-apply/no-ACK behavior, secure token storage, restart recovery, true offline replay and staging acceptance remain deferred. No persistent local/staging/production database was migrated and no merge to `main` was performed.


## Stage 6 — Safe conflict resolution (2026-11-29)

**Server-side contract implemented:** `docs/PHASE6_REPAIR_001_SAFE_CONFLICT_RESOLUTION.sql`.

- Generic resolution is limited to `DUPLICATE` metadata conflicts on categories, brands, products, customers and suppliers.
- ACCEPT_LOCAL / ACCEPT_REMOTE / MERGE require exact `id` and `store_id`; MERGE requires a non-null JSON object. Per-table allowlists prevent price/cost/tax, audit, creator, deletion, derived and immutable-field changes.
- An absent-target INSERT candidate is accepted only for a fully identified metadata DUPLICATE; same-store trigger validation remains in force. Existing cross-store targets are rejected.
- UPDATE locks conflict then target, validates store ownership, checks category hierarchy cycles and protects product primary-unit identity.
- ACCEPT_DELETE uses `soft_delete_record` and Tombstones; no generic physical DELETE.
- Every decision requires an authenticated `sync.manage` actor and a 5–500 character reason. Before/after, actor, reason and outcome are audited. A request hash makes identical retries idempotent; different retries are rejected. Only one pending conflict per store/table/record is allowed.
- `docs/SQLITE_MIGRATION_PHASE6_CONFLICT_RESOLUTION.sql` updates the local schema for ACCEPT_DELETE and request-hash persistence. It preserves legacy rows and fails closed on duplicate pending targets.

**Regression coverage:**
- `tests/phase6-safe-conflict-resolution-regression.sql`: INSERT, UPDATE, MERGE, logical DELETE, same-store trigger, seller denial, protected financial/lifecycle/immutable fields, missing merge payload, category cycle, required reason, audit evidence and exact idempotent retry.
- `tests/phase6-conflict-resolution-concurrency.sh`: two concurrent identical requests serialize; one applies and the second returns duplicate success; exactly one decision audit is emitted.
- `tests/sqlite-stage6-conflict-migration-regression.py`: legacy row preservation, ACCEPT_DELETE/hash constraints, pending-target uniqueness and fail-closed legacy preflight.
- Real Supabase Auth/PostgREST smoke test uses owner and seller JWTs; owner resolution/replay succeeds and seller resolution without sync.manage is denied.

**CI evidence:** SQL Migration Smoke Test [46253490997](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46253490997) and Supabase Auth Integration [46253490993](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46253490993) both passed on commit `ec0c73908dffc72eda01f36784f8a357a8a49243`.

**Important remaining boundary:** no production conflict producer/ingestion path was found in the reviewed SQL/RPC code; Outbox failures remain FAILED rather than being classified into `sync_conflicts`. Dedicated inventory/financial/returns/price/debt/ledger conflict-resolution workflows are not implemented and remain blocked from generic resolution. Flutter conflict UI/local-state integration and staging acceptance are deferred. Therefore the limited server-side metadata resolver is verified, but G6/general end-to-end conflict resolution is not closed.

**Deployment boundary:** all CI used disposable PostgreSQL/Supabase/SQLite databases. No persistent local, staging or production database was migrated; no merge to `main` occurred.


## Stage 7 — Owner/seller security, pricing, function hardening and audit (CI verified)

- Migration: `docs/PHASE7_REPAIR_001_OWNER_SELLER_SECURITY_AND_PRICING.sql`.
- SQL regression: `tests/phase7-owner-seller-security-and-pricing-regression.sql`.
- Real Auth/PostgREST regression: `tests/supabase-auth-smoke.sh`, run with owner and seller JWTs.
- Verifies owner-only per-product discount ceilings, seller-scoped ceiling lookup, server enforcement through the SECURITY DEFINER sale RPC, exact-ceiling sales, invoice-specific owner approval, seller self-approval denial and second-owner provisioning denial.
- Verifies owner-only immutable sale-price snapshots preserve original list price, actual/effective price, line discount, discount percentage and seller; the same event is written to the append-only audit log. Seller cannot read the audit snapshot. Legacy lines without historical snapshots are not assigned guessed list prices and cannot be repriced by sellers.
- Verifies seller-only financial visibility for own customer payments/ledgers and own invoice allocations; owner retains store-wide visibility.
- Verifies product-unit sale/purchase price audit events and existing product master price/cost audit coverage.
- Final security catalog: all 65 public tables have RLS; anon has no public table reads/writes; authenticated has no direct table DML grants; no anon/public function execution remains in public/extensions; extension functions are available only to authenticated/service_role; internal trigger functions are not directly executable; public sequence privileges are absent.
- CI evidence on commit `90c530a007e33d0422e87d1df1e94f54daba995e`: [SQL Migration Smoke Test 46259953196](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46259953196) PASS and [Supabase Auth Integration 46259953217](https://github.com/maihye7-bit/ATACK_PLUS/actions/runs/46259953217) PASS, including the D3.2 real Auth/PostgREST synchronization regression.
- All checks used disposable CI databases. No persistent local/staging/production migration and no merge to `main`. Flutter screens and staging acceptance remain deferred to the later client/Stage 8 work.
