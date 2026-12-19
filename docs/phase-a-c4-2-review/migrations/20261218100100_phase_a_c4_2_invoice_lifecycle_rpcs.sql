-- Phase A / C4.2 — Phase 1 migration 3: invoice lifecycle RPCs.
-- Owner-only: process_invoice_void, process_invoice_amendment,
-- process_invoice_settlement_reversal. Tokenless overloads are internal; the
-- device-bound overloads are the authenticated client entry points.
BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Owner guard and small internal helpers.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._require_active_store_owner(p_store_id UUID)
RETURNS UUID
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $require_owner$
DECLARE
  v_user UUID;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
  END IF;
  IF p_store_id IS NULL THEN
    RAISE EXCEPTION 'store_id is required' USING ERRCODE = '22023';
  END IF;
  SELECT u.id INTO v_user
    FROM public.users u
   WHERE u.auth_user_id = auth.uid()
     AND u.store_id = p_store_id
     AND u.is_active = TRUE;
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'User is not an active member of this store' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1
      FROM public.user_roles ur
      JOIN public.roles r ON r.id = ur.role_id
     WHERE ur.user_id = v_user AND ur.role_id = 'owner' AND r.is_active
  ) THEN
    RAISE EXCEPTION 'Store owner role is required' USING ERRCODE = '42501';
  END IF;
  RETURN v_user;
END
$require_owner$;

REVOKE ALL ON FUNCTION public._require_active_store_owner(UUID) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public._c4_2_parse_version(p_value TEXT, p_field TEXT)
RETURNS INTEGER
LANGUAGE plpgsql
IMMUTABLE
SET search_path = pg_catalog, public, pg_temp
AS $parse_version$
DECLARE
  v_text TEXT := btrim(COALESCE(p_value, ''));
BEGIN
  IF v_text !~ '^[0-9]{1,9}$' THEN
    RAISE EXCEPTION '% must be a positive integer', p_field USING ERRCODE = '22023';
  END IF;
  RETURN v_text::INTEGER;
END
$parse_version$;

REVOKE ALL ON FUNCTION public._c4_2_parse_version(TEXT, TEXT) FROM PUBLIC, anon, authenticated, service_role;

-- The C2 snapshot allowlist is extended with the two invoice versions only.
-- Every other table and column keeps the approved C2 list.
CREATE OR REPLACE FUNCTION public.sync_conflict_snapshot_allowlist(p_table_name TEXT)
RETURNS TEXT[]
LANGUAGE plpgsql
IMMUTABLE
SET search_path = pg_catalog, public, pg_temp
AS $allowlist_c42$
BEGIN
  RETURN CASE p_table_name
    WHEN 'products' THEN ARRAY[
      'id','store_id','barcode','name','category_id','brand_id',
      'primary_unit_id','cost_price','default_sale_price','tax_rate',
      'minimum_stock','max_stock','is_active','deleted_at','created_at','updated_at'
    ]
    WHEN 'stock' THEN ARRAY[
      'id','product_id','location_id','quantity','reserved_quantity',
      'available_quantity','last_updated'
    ]
    WHEN 'inventory_batches' THEN ARRAY[
      'id','store_id','product_id','batch_number','quantity','reserved_quantity',
      'available_quantity','expiry_date','cost_per_unit','created_at','updated_at'
    ]
    WHEN 'invoices' THEN ARRAY[
      'id','store_id','invoice_number','type','customer_id','supplier_id',
      'invoice_date','due_date','subtotal','discount_total','tax_total',
      'total_amount','paid_amount','remaining_amount','payment_method','status',
      'billing_version','settlement_version',
      'deleted_at','created_by','created_at','updated_at'
    ]
    WHEN 'invoice_items' THEN ARRAY[
      'id','invoice_id','product_id','quantity','quantity_unit_id','unit_price',
      'cost_per_unit','discount_percent','discount_amount','tax_rate',
      'tax_amount','line_total','batch_number','expiry_date','created_at'
    ]
    WHEN 'customers' THEN ARRAY[
      'id','store_id','code','name','credit_limit','current_debt',
      'total_sales','is_active','created_at','updated_at'
    ]
    WHEN 'customer_payments' THEN ARRAY[
      'id','customer_id','amount','payment_method','reference_no',
      'created_by','created_at'
    ]
    WHEN 'customer_ledgers' THEN ARRAY[
      'id','customer_id','type','amount','balance','reference_id',
      'created_by','created_at'
    ]
    WHEN 'payment_allocations' THEN ARRAY[
      'id','payment_id','invoice_id','allocated_amount','created_at'
    ]
    WHEN 'suppliers' THEN ARRAY[
      'id','store_id','code','name','current_debt','is_active',
      'created_at','updated_at'
    ]
    WHEN 'supplier_payments' THEN ARRAY[
      'id','supplier_id','amount','payment_method','reference_no',
      'created_by','created_at'
    ]
    WHEN 'supplier_ledger' THEN ARRAY[
      'id','supplier_id','type','amount','balance','reference_id',
      'created_by','created_at'
    ]
    WHEN 'product_seller_discount_limits' THEN ARRAY[
      'id','store_id','product_id','max_discount_percent','updated_by','updated_at'
    ]
    WHEN 'sale_price_audit_snapshots' THEN ARRAY[
      'id','store_id','invoice_id','invoice_item_id','product_id','seller_user_id',
      'event_type','quantity','unit_id','list_unit_price','actual_unit_price',
      'line_discount_amount','effective_unit_price','discount_percent','recorded_at'
    ]
    ELSE NULL
  END;
END
$allowlist_c42$;

REVOKE ALL ON FUNCTION public.sync_conflict_snapshot_allowlist(TEXT)
  FROM PUBLIC, anon, authenticated, service_role;

-- Record one INVOICE version conflict and return the structured result. The
-- function returns normally so the conflict row commits; no exception is raised.
CREATE OR REPLACE FUNCTION public._c4_2_record_invoice_version_conflict(
  p_store_id UUID,
  p_operation_id UUID,
  p_invoice_id UUID,
  p_expected_billing INTEGER,
  p_expected_settlement INTEGER,
  p_current JSONB,
  p_reason_code TEXT
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $invoice_version_conflict$
BEGIN
  RETURN public._record_sync_conflict(
    p_store_id, p_operation_id, 'invoices', p_invoice_id, 'INVOICE',
    jsonb_build_object(
      'id', p_invoice_id,
      'store_id', p_store_id,
      'billing_version', p_expected_billing,
      'settlement_version', p_expected_settlement
    ),
    p_current,
    p_reason_code
  );
END
$invoice_version_conflict$;

REVOKE ALL ON FUNCTION public._c4_2_record_invoice_version_conflict(UUID, UUID, UUID, INTEGER, INTEGER, JSONB, TEXT)
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public._c4_2_request_hash(p_operation_name TEXT, p_payload JSONB)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog, public, pg_temp
AS $req_hash$
  SELECT encode(public.atack_digest(convert_to(p_operation_name || ':' || p_payload::text, 'UTF8'), 'sha256'), 'hex');
$req_hash$;

REVOKE ALL ON FUNCTION public._c4_2_request_hash(TEXT, JSONB) FROM PUBLIC, anon, authenticated, service_role;

-- Read one effective invoice line. Returns no row when the item is removed.
CREATE OR REPLACE FUNCTION public._c4_2_effective_line(p_invoice_id UUID, p_item_id UUID)
RETURNS TABLE (
  invoice_item_id UUID,
  product_id UUID,
  quantity NUMERIC(18,4),
  quantity_unit_id TEXT,
  unit_price NUMERIC(18,4),
  discount_amount NUMERIC(18,4),
  line_total NUMERIC(18,4),
  cost_per_unit NUMERIC(18,4)
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $eff_line$
  SELECT v.invoice_item_id, v.product_id, v.quantity, v.quantity_unit_id,
         v.unit_price, v.discount_amount, v.line_total, v.cost_per_unit
    FROM public.v_invoice_effective_lines v
   WHERE v.invoice_id = p_invoice_id AND v.invoice_item_id = p_item_id;
$eff_line$;

REVOKE ALL ON FUNCTION public._c4_2_effective_line(UUID, UUID) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public._c4_2_require_refund_account(p_store_id UUID)
RETURNS VOID
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $refund_account$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.chart_of_accounts
     WHERE store_id = p_store_id AND account_code = '2120' AND is_active
  ) THEN
    RAISE EXCEPTION 'REFUND_ACCOUNT_MISSING: active account 2120 is required' USING ERRCODE = '23514';
  END IF;
END
$refund_account$;

REVOKE ALL ON FUNCTION public._c4_2_require_refund_account(UUID) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public._c4_2_resolve_target(
  p_store_id UUID,
  p_customer_id UUID,
  p_target TEXT
) RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $resolve_target$
DECLARE
  v_target TEXT := NULLIF(btrim(COALESCE(p_target, '')), '');
BEGIN
  IF v_target IS NULL OR v_target NOT IN ('CREDIT', 'REFUND') THEN
    RAISE EXCEPTION 'SETTLEMENT_TARGET_REQUIRED: settlement_target CREDIT or REFUND is required' USING ERRCODE = '23514';
  END IF;
  IF p_customer_id IS NULL AND v_target <> 'REFUND' THEN
    RAISE EXCEPTION 'ANONYMOUS_INVOICE_REQUIRES_REFUND' USING ERRCODE = '23514';
  END IF;
  IF v_target = 'REFUND' THEN
    PERFORM public._c4_2_require_refund_account(p_store_id);
  END IF;
  RETURN v_target;
END
$resolve_target$;

REVOKE ALL ON FUNCTION public._c4_2_resolve_target(UUID, UUID, TEXT) FROM PUBLIC, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. VOID.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_invoice_void(
  p_store_id UUID, p_operation_id UUID, p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, extensions, public, pg_temp
AS $invoice_void$
DECLARE
  v_user UUID; v_replay BOOLEAN;
  v_correction_id UUID := NULLIF(p_payload->>'id', '')::UUID;
  v_invoice_id UUID := NULLIF(p_payload->>'invoice_id', '')::UUID;
  v_reason TEXT := btrim(COALESCE(p_payload->>'reason', ''));
  v_inv RECORD; v_cust RECORD;
  v_exp_bill INTEGER; v_exp_settle INTEGER;
  v_target TEXT; v_credit NUMERIC(18,4) := 0; v_refund NUMERIC(18,4) := 0;
  v_old_total NUMERIC(18,4); v_old_paid NUMERIC(18,4); v_old_rem NUMERIC(18,4);
  v_reversed NUMERIC(18,4) := 0;
  v_cogs NUMERIC(18,4) := 0;
  v_new_bill INTEGER; v_new_settle INTEGER;
  v_line RECORD; v_alloc RECORD; v_mov RECORD;
  v_lines JSONB := '[]'::JSONB;
  v_hash TEXT;
  v_ledger_amount NUMERIC(18,4);
  v_new_debt NUMERIC(18,4); v_new_credit NUMERIC(18,4);
  v_before JSONB; v_after JSONB; v_result JSONB;
BEGIN
  IF v_correction_id IS NULL OR v_invoice_id IS NULL THEN
    RAISE EXCEPTION 'id and invoice_id are required' USING ERRCODE = '22023';
  END IF;
  IF char_length(v_reason) < 5 OR char_length(v_reason) > 500 THEN
    RAISE EXCEPTION 'reason must be between 5 and 500 characters' USING ERRCODE = '22023';
  END IF;
  IF COALESCE(jsonb_typeof(p_payload), '') <> 'object' THEN
    RAISE EXCEPTION 'payload must be a JSON object' USING ERRCODE = '22023';
  END IF;

  v_user := public._require_active_store_owner(p_store_id);
  IF NOT public.has_store_permission(p_store_id, 'sales.void')
     OR NOT public.has_store_permission(p_store_id, 'sales.write') THEN
    RAISE EXCEPTION 'sales.void and sales.write are required' USING ERRCODE = '42501';
  END IF;

  v_hash := public._c4_2_request_hash('invoice_void', p_payload - 'device_token');
  SELECT c.app_user_id, c.already_processed INTO v_user, v_replay
    FROM public._claim_business_operation(
      p_store_id, p_operation_id, 'invoice_void', v_correction_id,
      p_payload - 'device_token', 'sales.void') c;
  IF v_replay THEN
    v_result := public._c3_conflict_result(p_store_id, p_operation_id);
    IF v_result IS NOT NULL THEN RETURN v_result; END IF;
    RETURN jsonb_build_object('success', TRUE, 'replayed', TRUE, 'correction_id', v_correction_id,
                              'invoice_id', v_invoice_id);
  END IF;

  v_exp_bill := public._c4_2_parse_version(p_payload->>'expected_billing_version', 'expected_billing_version');
  v_exp_settle := public._c4_2_parse_version(p_payload->>'expected_settlement_version', 'expected_settlement_version');

  SELECT * INTO v_inv FROM public.invoices
   WHERE id = v_invoice_id AND store_id = p_store_id AND type = 'SALE' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVOICE_NOT_FOUND' USING ERRCODE = '23503';
  END IF;
  IF v_inv.status = 'CANCELLED' THEN
    RAISE EXCEPTION 'INVOICE_ALREADY_CANCELLED' USING ERRCODE = '23514';
  END IF;
  IF v_inv.billing_version <> v_exp_bill OR v_inv.settlement_version <> v_exp_settle THEN
    -- P0: record and return. No exception, so the conflict row commits and no
    -- correction, stock, ledger or invoice row is written.
    RETURN public._c4_2_record_invoice_version_conflict(
      p_store_id, p_operation_id, v_invoice_id,
      v_exp_bill, v_exp_settle, to_jsonb(v_inv),
      CASE WHEN v_inv.billing_version <> v_exp_bill
           THEN 'INVOICE_BILLING_VERSION_CHANGED'
           ELSE 'INVOICE_SETTLEMENT_VERSION_CHANGED' END);
  END IF;
  IF EXISTS (SELECT 1 FROM public.sales_returns WHERE original_invoice_id = v_invoice_id) THEN
    RAISE EXCEPTION 'INVOICE_HAS_RETURN' USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM public.invoice_correction_documents
              WHERE invoice_id = v_invoice_id AND correction_type IN ('VOID','AMENDMENT','SETTLEMENT_REVERSAL')) THEN
    RAISE EXCEPTION 'INVOICE_HAS_CORRECTION' USING ERRCODE = '23514';
  END IF;

  v_old_total := v_inv.total_amount;
  v_old_paid := COALESCE(v_inv.paid_amount, 0);
  v_old_rem := COALESCE(v_inv.remaining_amount, 0);
  v_cogs := 0;

  -- Every effective line needs a provable original stock movement.
  FOR v_line IN
    SELECT v.invoice_item_id, v.quantity
      FROM public.v_invoice_effective_lines v
     WHERE v.invoice_id = v_invoice_id
  LOOP
    SELECT sm.id, sm.total_value INTO v_mov
      FROM public.stock_movements sm
     WHERE sm.invoice_item_id = v_line.invoice_item_id
       AND sm.correction_id IS NULL AND sm.reversal_of_movement_id IS NULL
       AND sm.type = 'OUT' AND sm.reference_type = 'invoice' AND sm.reference_id = v_invoice_id
     ORDER BY sm.created_at, sm.id LIMIT 1;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'INVOICE_STOCK_LINK_UNPROVABLE: invoice item % has no provable stock link',
        v_line.invoice_item_id USING ERRCODE = '23514';
    END IF;
    v_cogs := v_cogs + v_mov.total_value;
  END LOOP;

  IF v_old_paid > 0 THEN
    v_target := public._c4_2_resolve_target(p_store_id, v_inv.customer_id, p_payload->>'settlement_target');
    IF v_target = 'CREDIT' THEN v_credit := v_old_paid; ELSE v_refund := v_old_paid; END IF;
  END IF;

  v_new_bill := v_inv.billing_version + 1;
  v_new_settle := v_inv.settlement_version + 1;
  v_before := jsonb_build_object('id', v_inv.id, 'status', v_inv.status,
    'total_amount', v_old_total, 'paid_amount', v_old_paid, 'remaining_amount', v_old_rem,
    'billing_version', v_inv.billing_version, 'settlement_version', v_inv.settlement_version);
  v_after := jsonb_build_object('status', 'CANCELLED', 'total_amount', v_old_total,
    'paid_amount', 0, 'remaining_amount', 0, 'billing_version', v_new_bill,
    'settlement_version', v_new_settle, 'settlement_target', v_target,
    'credit_amount', v_credit, 'refund_amount', v_refund);

  INSERT INTO public.invoice_correction_documents(
    id, store_id, invoice_id, correction_type, operation_id, request_hash,
    expected_billing_version, expected_settlement_version,
    billing_version_before, billing_version_after,
    settlement_version_before, settlement_version_after,
    total_before, total_after, paid_before, paid_after, remaining_before, remaining_after,
    settlement_target, credit_amount, refund_amount, reason, before_json, after_json,
    created_by, device_id)
  VALUES (
    v_correction_id, p_store_id, v_invoice_id, 'VOID', p_operation_id, v_hash,
    v_exp_bill, v_exp_settle, v_inv.billing_version, v_new_bill,
    v_inv.settlement_version, v_new_settle,
    v_old_total, v_old_total, v_old_paid, 0, v_old_rem, 0,
    v_target, v_credit, v_refund, v_reason, v_before, v_after,
    v_user, public._c3_verified_device_id(p_store_id, v_user));

  -- Reverse every active payment allocation (full amounts).
  FOR v_alloc IN
    SELECT pa.id, pa.payment_id, pa.allocated_amount
      FROM public.payment_allocations pa
     WHERE pa.invoice_id = v_invoice_id
       AND NOT EXISTS (SELECT 1 FROM public.invoice_settlement_reversal_lines rl
                        WHERE rl.allocation_id = pa.id)
     ORDER BY pa.created_at, pa.id
     FOR UPDATE
  LOOP
    INSERT INTO public.invoice_settlement_reversal_lines(
      store_id, correction_id, invoice_id, allocation_id, payment_id, amount)
    VALUES (p_store_id, v_correction_id, v_invoice_id, v_alloc.id, v_alloc.payment_id, v_alloc.allocated_amount);
    v_reversed := v_reversed + v_alloc.allocated_amount;
  END LOOP;

  -- Reverse all original stock movements and restore stock at original cost.
  FOR v_mov IN
    SELECT sm.id, sm.product_id, sm.location_id, sm.quantity, sm.unit_id,
           sm.cost_per_unit, sm.total_value, sm.invoice_item_id, sm.batch_number
      FROM public.stock_movements sm
     WHERE sm.reference_type = 'invoice' AND sm.reference_id = v_invoice_id
       AND sm.type = 'OUT' AND sm.correction_id IS NULL
       AND sm.reversal_of_movement_id IS NULL AND sm.invoice_item_id IS NOT NULL
     ORDER BY sm.created_at, sm.id
  LOOP
    INSERT INTO public.stock_movements(
      store_id, product_id, location_id, type, quantity, unit_id, cost_per_unit, total_value,
      reference_id, reference_type, batch_number, reason, user_id,
      invoice_item_id, correction_id, reversal_of_movement_id)
    VALUES (
      p_store_id, v_mov.product_id, v_mov.location_id, 'RETURN_IN', v_mov.quantity,
      v_mov.unit_id, v_mov.cost_per_unit, v_mov.total_value,
      v_invoice_id, 'invoice', v_mov.batch_number,
      'Invoice void ' || v_invoice_id::TEXT, v_user,
      v_mov.invoice_item_id, v_correction_id, v_mov.id);
    INSERT INTO public.stock(product_id, location_id, quantity, reserved_quantity)
    VALUES (v_mov.product_id, v_mov.location_id, 0, 0)
    ON CONFLICT (product_id, location_id) DO NOTHING;
    UPDATE public.stock
       SET quantity = quantity + v_mov.quantity
     WHERE product_id = v_mov.product_id AND location_id = v_mov.location_id;
  END LOOP;

  IF v_inv.customer_id IS NOT NULL THEN
    SELECT current_debt, credit_balance INTO v_cust
      FROM public.customers WHERE id = v_inv.customer_id AND store_id = p_store_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'CUSTOMER_NOT_FOUND' USING ERRCODE = '23503';
    END IF;
    v_new_debt := v_cust.current_debt - v_old_rem;
    v_new_credit := v_cust.credit_balance + v_credit;
    IF v_new_debt < 0 THEN
      RAISE EXCEPTION 'CUSTOMER_DEBT_INVARIANT_VIOLATION' USING ERRCODE = '23514';
    END IF;
    UPDATE public.customers
       SET current_debt = v_new_debt, credit_balance = v_new_credit, updated_at = NOW()
     WHERE id = v_inv.customer_id;
    v_ledger_amount := -(v_old_rem + v_credit);
    INSERT INTO public.customer_ledgers(customer_id, type, amount, balance, reference_id, description, created_by)
    VALUES (v_inv.customer_id, 'ADJUSTMENT', v_ledger_amount, v_new_debt - v_new_credit,
            v_correction_id, 'Invoice void ' || v_invoice_id::TEXT, v_user);
  END IF;

  IF v_refund > 0 THEN
    INSERT INTO public.invoice_refund_obligations(store_id, invoice_id, correction_id, amount, status)
    VALUES (p_store_id, v_invoice_id, v_correction_id, v_refund, 'OPEN');
  END IF;

  UPDATE public.invoices
     SET status = 'CANCELLED', paid_amount = 0, remaining_amount = 0,
         billing_version = v_new_bill, settlement_version = v_new_settle, updated_at = NOW()
   WHERE id = v_invoice_id;

  IF v_old_total > 0 THEN
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'account_code', '4000', 'entry_type', 'DEBIT', 'amount', v_old_total,
      'description', 'Void reverses sales revenue'));
  END IF;
  IF v_old_rem > 0 THEN
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'account_code', '1300', 'entry_type', 'CREDIT', 'amount', v_old_rem,
      'description', 'Void clears receivable'));
  END IF;
  IF v_credit > 0 THEN
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'account_code', '2100', 'entry_type', 'CREDIT', 'amount', v_credit,
      'description', 'Void creates customer credit'));
  END IF;
  IF v_refund > 0 THEN
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'account_code', '2120', 'entry_type', 'CREDIT', 'amount', v_refund,
      'description', 'Void creates customer refund payable'));
  END IF;
  IF v_cogs > 0 THEN
    v_lines := v_lines || jsonb_build_array(
      jsonb_build_object('account_code', '1200', 'entry_type', 'DEBIT', 'amount', v_cogs,
        'description', 'Void restores inventory'),
      jsonb_build_object('account_code', '5000', 'entry_type', 'CREDIT', 'amount', v_cogs,
        'description', 'Void reverses cost of goods sold'));
  END IF;
  PERFORM public._post_journal_entry(p_store_id, 'INVOICE_VOID', v_correction_id,
    'Invoice void ' || v_invoice_id::TEXT, v_user, v_lines);

  INSERT INTO public.audit_logs(store_id, user_id, entity_type, entity_id, action, new_values_json)
  VALUES (p_store_id, v_user, 'invoices', v_invoice_id, 'VOID',
          jsonb_build_object('correction_id', v_correction_id, 'correction_type', 'VOID',
                             'reason', v_reason, 'settlement_target', v_target,
                             'reversed_allocations_total', v_reversed,
                             'credit_amount', v_credit, 'refund_amount', v_refund));

  RETURN jsonb_build_object('success', TRUE, 'replayed', FALSE, 'correction_id', v_correction_id,
    'invoice_id', v_invoice_id, 'status', 'CANCELLED',
    'billing_version', v_new_bill, 'settlement_version', v_new_settle,
    'settlement_target', v_target, 'credit_amount', v_credit, 'refund_amount', v_refund);
END
$invoice_void$;

-- ---------------------------------------------------------------------------
-- 3. AMENDMENT.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_invoice_amendment(
  p_store_id UUID, p_operation_id UUID, p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, extensions, public, pg_temp
AS $invoice_amendment$
DECLARE
  v_user UUID; v_replay BOOLEAN;
  v_correction_id UUID := NULLIF(p_payload->>'id', '')::UUID;
  v_invoice_id UUID := NULLIF(p_payload->>'invoice_id', '')::UUID;
  v_reason TEXT := btrim(COALESCE(p_payload->>'reason', ''));
  v_inv RECORD; v_cust RECORD;
  v_exp_bill INTEGER; v_exp_settle INTEGER;
  v_target TEXT; v_credit NUMERIC(18,4) := 0; v_refund NUMERIC(18,4) := 0;
  v_old_total NUMERIC(18,4); v_old_subtotal NUMERIC(18,4); v_old_discount NUMERIC(18,4);
  v_old_paid NUMERIC(18,4); v_old_rem NUMERIC(18,4);
  v_new_subtotal NUMERIC(18,4); v_new_discount NUMERIC(18,4); v_new_total NUMERIC(18,4);
  v_new_paid NUMERIC(18,4); v_new_rem NUMERIC(18,4); v_new_status TEXT;
  v_new_bill INTEGER; v_new_settle INTEGER;
  v_line JSONB; v_plan JSONB := '[]'::JSONB; v_planline JSONB;
  v_item RECORD; v_eff RECORD; v_prod RECORD;
  v_action TEXT; v_item_id UUID; v_new_item_id UUID;
  v_qty NUMERIC(18,4); v_price NUMERIC(18,4); v_disc NUMERIC(18,4);
  v_old_qty NUMERIC(18,4); v_old_price NUMERIC(18,4); v_old_disc NUMERIC(18,4);
  v_old_lt NUMERIC(18,4); v_new_lt NUMERIC(18,4);
  v_unit TEXT; v_factor NUMERIC(18,6);
  v_changed BOOLEAN := FALSE;
  v_cost_reversed NUMERIC(18,4) := 0; v_cost_added NUMERIC(18,4) := 0;
  v_delta_qty NUMERIC(18,4); v_base_qty NUMERIC(18,4);
  v_orig RECORD; v_stock RECORD; v_loc TEXT; v_reversed_total NUMERIC(18,4) := 0;
  v_alloc RECORD; v_reallocate NUMERIC(18,4);
  v_new_debt NUMERIC(18,4); v_new_credit NUMERIC(18,4); v_ledger_amount NUMERIC(18,4);
  v_lines JSONB := '[]'::JSONB; v_hash TEXT;
  v_before JSONB; v_after JSONB;
  v_rev_total NUMERIC(18,4); v_ar_delta NUMERIC(18,4); v_rev_delta NUMERIC(18,4);
  v_j_items INTEGER := 0;
  v_stock_action TEXT;
  v_seen_items UUID[] := ARRAY[]::UUID[];
  v_result JSONB;
BEGIN
  IF v_correction_id IS NULL OR v_invoice_id IS NULL THEN
    RAISE EXCEPTION 'id and invoice_id are required' USING ERRCODE = '22023';
  END IF;
  IF char_length(v_reason) < 5 OR char_length(v_reason) > 500 THEN
    RAISE EXCEPTION 'reason must be between 5 and 500 characters' USING ERRCODE = '22023';
  END IF;
  IF COALESCE(jsonb_typeof(p_payload->'lines'), '') <> 'array'
     OR jsonb_array_length(p_payload->'lines') = 0 THEN
    RAISE EXCEPTION 'lines must be a non-empty JSON array' USING ERRCODE = '22023';
  END IF;

  v_user := public._require_active_store_owner(p_store_id);
  IF NOT public.has_store_permission(p_store_id, 'sales.write') THEN
    RAISE EXCEPTION 'sales.write is required' USING ERRCODE = '42501';
  END IF;

  v_hash := public._c4_2_request_hash('invoice_amendment', p_payload - 'device_token');
  SELECT c.app_user_id, c.already_processed INTO v_user, v_replay
    FROM public._claim_business_operation(
      p_store_id, p_operation_id, 'invoice_amendment', v_correction_id,
      p_payload - 'device_token', 'sales.write') c;
  IF v_replay THEN
    v_result := public._c3_conflict_result(p_store_id, p_operation_id);
    IF v_result IS NOT NULL THEN RETURN v_result; END IF;
    RETURN jsonb_build_object('success', TRUE, 'replayed', TRUE, 'correction_id', v_correction_id,
                              'invoice_id', v_invoice_id);
  END IF;

  v_exp_bill := public._c4_2_parse_version(p_payload->>'expected_billing_version', 'expected_billing_version');
  v_exp_settle := public._c4_2_parse_version(p_payload->>'expected_settlement_version', 'expected_settlement_version');

  SELECT * INTO v_inv FROM public.invoices
   WHERE id = v_invoice_id AND store_id = p_store_id AND type = 'SALE' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVOICE_NOT_FOUND' USING ERRCODE = '23503';
  END IF;
  IF v_inv.status = 'CANCELLED' THEN
    RAISE EXCEPTION 'INVOICE_ALREADY_CANCELLED' USING ERRCODE = '23514';
  END IF;
  IF v_inv.billing_version <> v_exp_bill OR v_inv.settlement_version <> v_exp_settle THEN
    -- P0: record and return. No exception, so the conflict row commits and no
    -- correction, stock, ledger or invoice row is written.
    RETURN public._c4_2_record_invoice_version_conflict(
      p_store_id, p_operation_id, v_invoice_id,
      v_exp_bill, v_exp_settle, to_jsonb(v_inv),
      CASE WHEN v_inv.billing_version <> v_exp_bill
           THEN 'INVOICE_BILLING_VERSION_CHANGED'
           ELSE 'INVOICE_SETTLEMENT_VERSION_CHANGED' END);
  END IF;
  IF EXISTS (SELECT 1 FROM public.sales_returns WHERE original_invoice_id = v_invoice_id) THEN
    RAISE EXCEPTION 'INVOICE_HAS_RETURN' USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM public.invoice_correction_documents
              WHERE invoice_id = v_invoice_id AND correction_type IN ('VOID','SETTLEMENT_REVERSAL')) THEN
    RAISE EXCEPTION 'INVOICE_HAS_CORRECTION' USING ERRCODE = '23514';
  END IF;

  -- Effective totals before this amendment.
  SELECT COALESCE(SUM(round(v.quantity * v.unit_price, 4)), 0),
         COALESCE(SUM(v.discount_amount), 0),
         COALESCE(SUM(v.line_total), 0)
    INTO v_old_subtotal, v_old_discount, v_old_total
    FROM public.v_invoice_effective_lines v
   WHERE v.invoice_id = v_invoice_id;
  v_old_paid := COALESCE(v_inv.paid_amount, 0);
  v_old_rem := COALESCE(v_inv.remaining_amount, 0);
  v_new_subtotal := v_old_subtotal;
  v_new_discount := v_old_discount;
  v_new_total := v_old_total;

  -- Validation and planning pass: no writes yet.
  FOR v_line IN SELECT e.value FROM jsonb_array_elements(p_payload->'lines') AS e(value) LOOP
    v_action := upper(btrim(COALESCE(v_line->>'action', '')));
    IF v_action NOT IN ('ADD','REMOVE','CHANGE_QTY','CHANGE_PRICE','CHANGE_DISCOUNT') THEN
      RAISE EXCEPTION 'Unsupported amendment action %', v_action USING ERRCODE = '22023';
    END IF;

    IF v_action = 'ADD' THEN
      IF NULLIF(v_line->>'product_id', '') IS NULL THEN
        RAISE EXCEPTION 'product_id is required for ADD' USING ERRCODE = '22023';
      END IF;
      SELECT p.id, p.store_id, p.primary_unit_id, p.cost_price, p.default_sale_price, p.is_active,
             CASE WHEN COALESCE(NULLIF(v_line->>'unit_id',''), p.primary_unit_id) = p.primary_unit_id
                  THEN 1 ELSE pu.conversion_factor END AS factor
        INTO v_prod
        FROM public.products p
        LEFT JOIN public.product_units pu
          ON pu.product_id = p.id
         AND pu.unit_id = COALESCE(NULLIF(v_line->>'unit_id',''), p.primary_unit_id)
       WHERE p.id = (v_line->>'product_id')::UUID
         AND p.store_id = p_store_id AND p.is_active AND p.deleted_at IS NULL;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Product is not active in this store' USING ERRCODE = '23503';
      END IF;
      v_unit := COALESCE(NULLIF(v_line->>'unit_id', ''), v_prod.primary_unit_id);
      v_factor := COALESCE(v_prod.factor, 0);
      IF v_factor <= 0 THEN
        RAISE EXCEPTION 'INVALID_UNIT_CONVERSION' USING ERRCODE = '22023';
      END IF;
      v_qty := public._c3_parse_nonneg_amount(v_line->>'quantity', 'quantity');
      IF v_qty <= 0 THEN RAISE EXCEPTION 'Amendment quantity must be greater than zero' USING ERRCODE = '22023'; END IF;
      IF NULLIF(btrim(COALESCE(v_line->>'unit_price','')), '') IS NULL THEN
        v_price := v_prod.default_sale_price;
      ELSE
        v_price := public._c3_parse_nonneg_amount(v_line->>'unit_price', 'unit_price');
      END IF;
      v_disc := 0;
      IF NULLIF(btrim(COALESCE(v_line->>'discount_amount','')), '') IS NOT NULL THEN
        v_disc := public._c3_parse_nonneg_amount(v_line->>'discount_amount', 'discount_amount');
      END IF;
      v_new_lt := round(v_qty * v_price - v_disc, 4);
      IF v_new_lt < 0 THEN RAISE EXCEPTION 'Line discount exceeds line amount' USING ERRCODE = '22023'; END IF;
      v_new_item_id := COALESCE(NULLIF(v_line->>'invoice_item_id', '')::UUID, gen_random_uuid());
      IF EXISTS (SELECT 1 FROM public.invoice_items WHERE id = v_new_item_id) THEN
        RAISE EXCEPTION 'Invoice item id % already exists', v_new_item_id USING ERRCODE = '23505';
      END IF;
      v_base_qty := v_qty * v_factor;
      v_new_subtotal := v_new_subtotal + round(v_qty * v_price, 4);
      v_new_discount := v_new_discount + v_disc;
      v_new_total := v_new_total + v_new_lt;
      v_changed := TRUE;
      v_plan := v_plan || jsonb_build_array(jsonb_build_object(
        'action', v_action, 'invoice_item_id', v_new_item_id, 'product_id', v_prod.id,
        'quantity', v_qty, 'unit_id', v_unit, 'unit_price', v_price, 'discount_amount', v_disc,
        'line_total', v_new_lt, 'cost_per_unit', v_prod.cost_price, 'legal_unit', v_prod.primary_unit_id,
        'base_qty', v_base_qty, 'cost_total', round(v_base_qty * v_prod.cost_price, 4),
        'stock_action', 'OUT'));
      CONTINUE;
    END IF;

    v_item_id := NULLIF(v_line->>'invoice_item_id', '')::UUID;
    IF v_item_id IS NULL THEN
      RAISE EXCEPTION 'invoice_item_id is required for %', v_action USING ERRCODE = '22023';
    END IF;
    IF v_item_id = ANY(v_seen_items) THEN
      RAISE EXCEPTION 'DUPLICATE_AMENDMENT_ITEM: invoice item % appears more than once', v_item_id USING ERRCODE = '22023';
    END IF;
    v_seen_items := array_append(v_seen_items, v_item_id);
    SELECT * INTO v_eff FROM public._c4_2_effective_line(v_invoice_id, v_item_id);
    IF NOT FOUND THEN
      RAISE EXCEPTION 'INVOICE_ITEM_NOT_EFFECTIVE: invoice item % is missing or removed', v_item_id USING ERRCODE = '23514';
    END IF;
    SELECT ii.id, ii.invoice_id, ii.product_id, ii.quantity_unit_id, ii.unit_price, ii.discount_amount
      INTO v_item FROM public.invoice_items ii
     WHERE ii.id = v_item_id AND ii.invoice_id = v_invoice_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Invoice item % does not belong to this invoice', v_item_id USING ERRCODE = '23503';
    END IF;
    IF NULLIF(v_line->>'product_id', '') IS NOT NULL
       AND (v_line->>'product_id')::UUID <> v_item.product_id THEN
      RAISE EXCEPTION 'INVOICE_LINE_PRODUCT_IMMUTABLE' USING ERRCODE = '23514';
    END IF;
    IF NULLIF(v_line->>'unit_id', '') IS NOT NULL
       AND (v_line->>'unit_id') <> v_item.quantity_unit_id THEN
      RAISE EXCEPTION 'INVOICE_LINE_UNIT_IMMUTABLE' USING ERRCODE = '23514';
    END IF;

    v_old_qty := v_eff.quantity;
    v_old_price := v_eff.unit_price;
    v_old_disc := v_eff.discount_amount;
    v_old_lt := v_eff.line_total;
    v_qty := v_old_qty; v_price := v_old_price; v_disc := v_old_disc;
    v_stock_action := 'NONE';
    v_delta_qty := 0;

    IF v_action = 'CHANGE_QTY' THEN
      v_qty := public._c3_parse_nonneg_amount(v_line->>'quantity', 'quantity');
      IF v_qty <= 0 THEN RAISE EXCEPTION 'Amendment quantity must be greater than zero' USING ERRCODE = '22023'; END IF;
      v_stock_action := 'NONE';
      IF v_qty < v_old_qty THEN v_stock_action := 'REVERSE'; END IF;
      IF v_qty > v_old_qty THEN v_stock_action := 'OUT'; END IF;
      v_delta_qty := v_qty - v_old_qty;
    ELSIF v_action = 'REMOVE' THEN
      v_qty := 0;
      v_stock_action := 'REVERSE';
      v_delta_qty := -v_old_qty;
    ELSIF v_action = 'CHANGE_PRICE' THEN
      v_price := public._c3_parse_nonneg_amount(v_line->>'unit_price', 'unit_price');
      v_stock_action := 'NONE';
    ELSIF v_action = 'CHANGE_DISCOUNT' THEN
      v_disc := public._c3_parse_nonneg_amount(v_line->>'discount_amount', 'discount_amount');
      v_stock_action := 'NONE';
    END IF;

    v_new_lt := CASE WHEN v_action = 'REMOVE' THEN 0
                     ELSE round(v_qty * v_price - v_disc, 4) END;
    IF v_new_lt < 0 THEN RAISE EXCEPTION 'Line discount exceeds line amount' USING ERRCODE = '22023'; END IF;

    IF v_action = 'REMOVE' THEN
      v_new_subtotal := v_new_subtotal - round(v_old_qty * v_old_price, 4);
      v_new_discount := v_new_discount - v_old_disc;
      v_new_total := v_new_total - v_old_lt;
    ELSIF v_action = 'CHANGE_QTY' THEN
      v_new_subtotal := v_new_subtotal + round((v_qty - v_old_qty) * v_old_price, 4);
      v_new_total := v_new_total + (v_new_lt - v_old_lt);
    ELSIF v_action = 'CHANGE_PRICE' THEN
      v_new_subtotal := v_new_subtotal + round(v_old_qty * (v_price - v_old_price), 4);
      v_new_total := v_new_total + (v_new_lt - v_old_lt);
    ELSIF v_action = 'CHANGE_DISCOUNT' THEN
      v_new_discount := v_new_discount + (v_disc - v_old_disc);
      v_new_total := v_new_total + (v_new_lt - v_old_lt);
    END IF;

    IF ROUND(v_qty * v_price,4) <> ROUND(v_old_qty * v_old_price,4)
       OR v_qty <> v_old_qty OR v_price <> v_old_price OR v_disc <> v_old_disc OR v_action = 'REMOVE' THEN
      v_changed := TRUE;
    END IF;

    IF v_stock_action IN ('REVERSE','OUT') THEN
      SELECT p.primary_unit_id,
             CASE WHEN v_item.quantity_unit_id = p.primary_unit_id THEN 1 ELSE pu.conversion_factor END AS factor
        INTO v_prod
        FROM public.products p
        LEFT JOIN public.product_units pu
          ON pu.product_id = p.id AND pu.unit_id = v_item.quantity_unit_id
       WHERE p.id = v_item.product_id AND p.store_id = p_store_id;
      IF NOT FOUND OR COALESCE(v_prod.factor, 0) <= 0 THEN
        RAISE EXCEPTION 'INVALID_UNIT_CONVERSION' USING ERRCODE = '22023';
      END IF;
      v_factor := v_prod.factor;
      v_base_qty := abs(v_delta_qty) * v_factor;
      IF v_stock_action = 'REVERSE' THEN
        SELECT sm.id, sm.product_id, sm.location_id, sm.unit_id, sm.cost_per_unit, sm.total_value, sm.quantity, sm.invoice_item_id
          INTO v_orig
          FROM public.stock_movements sm
         WHERE sm.invoice_item_id = v_item_id
           AND sm.store_id = p_store_id
           AND sm.reversal_of_movement_id IS NULL
           AND sm.type = 'OUT' AND sm.reference_type = 'invoice' AND sm.reference_id = v_invoice_id
           AND sm.quantity > COALESCE((
                 SELECT SUM(rv.quantity) FROM public.stock_movements rv
                  WHERE rv.reversal_of_movement_id = sm.id), 0)
         ORDER BY sm.created_at DESC, sm.id DESC LIMIT 1;
        IF NOT FOUND THEN
          RAISE EXCEPTION 'INVOICE_STOCK_LINK_UNPROVABLE: invoice item % has no un-reversed stock link', v_item_id USING ERRCODE = '23514';
        END IF;
        IF v_base_qty > v_orig.quantity - COALESCE((
             SELECT SUM(rv.quantity) FROM public.stock_movements rv
              WHERE rv.reversal_of_movement_id = v_orig.id), 0) THEN
          RAISE EXCEPTION 'STOCK_MOVEMENT_ALREADY_REVERSED' USING ERRCODE = '23505';
        END IF;
        v_cost_reversed := v_cost_reversed + round(v_base_qty * v_orig.cost_per_unit, 4);
        v_plan := v_plan || jsonb_build_array(jsonb_build_object(
          'action', v_action, 'invoice_item_id', v_item_id, 'product_id', v_item.product_id,
          'quantity', CASE WHEN v_action = 'REMOVE' THEN NULL ELSE v_qty END,
          'unit_price', v_price, 'discount_amount', v_disc, 'line_total', v_new_lt,
          'legal_unit', v_orig.unit_id, 'base_qty', v_base_qty,
          'stock_action', 'REVERSE', 'orig_movement_id', v_orig.id,
          'orig_location', v_orig.location_id, 'orig_unit', v_orig.unit_id,
          'orig_cost', v_orig.cost_per_unit, 'orig_total_value', round(v_base_qty * v_orig.cost_per_unit,4)));
      ELSE
        SELECT s.id, s.quantity, s.reserved_quantity INTO v_stock
          FROM public.stock s
         WHERE s.product_id = v_item.product_id
         ORDER BY s.location_id LIMIT 1 FOR UPDATE;
        IF NOT FOUND THEN
          RAISE EXCEPTION 'INSUFFICIENT_STOCK' USING ERRCODE = '23514';
        END IF;
        IF v_stock.quantity - v_stock.reserved_quantity < v_base_qty THEN
          RAISE EXCEPTION 'INSUFFICIENT_STOCK' USING ERRCODE = '23514';
        END IF;
        v_loc := (SELECT location_id FROM public.stock WHERE id = v_stock.id);
        v_cost_added := v_cost_added + round(v_base_qty * v_eff.cost_per_unit, 4);
        v_plan := v_plan || jsonb_build_array(jsonb_build_object(
          'action', v_action, 'invoice_item_id', v_item_id, 'product_id', v_item.product_id,
          'quantity', v_qty, 'unit_price', v_price, 'discount_amount', v_disc, 'line_total', v_new_lt,
          'legal_unit', v_prod.primary_unit_id, 'base_qty', v_base_qty,
          'stock_action', 'OUT', 'location', v_loc, 'cost_per_unit', v_eff.cost_per_unit,
          'cost_total', round(v_base_qty * v_eff.cost_per_unit, 4)));
      END IF;
    ELSE
      v_plan := v_plan || jsonb_build_array(jsonb_build_object(
        'action', v_action, 'invoice_item_id', v_item_id, 'product_id', v_item.product_id,
        'quantity', CASE WHEN v_action = 'REMOVE' THEN NULL ELSE v_qty END,
        'unit_price', v_price, 'discount_amount', v_disc, 'line_total', v_new_lt,
        'legal_unit', v_item.quantity_unit_id, 'base_qty', 0, 'stock_action', 'NONE'));
    END IF;
  END LOOP;

  IF NOT v_changed THEN
    RAISE EXCEPTION 'INVOICE_EMPTY_AMENDMENT' USING ERRCODE = '23514';
  END IF;
  IF v_new_total <= 0 THEN
    RAISE EXCEPTION 'INVOICE_EMPTY_INVOICE' USING ERRCODE = '23514';
  END IF;

  -- Settlement outcome after the amendment.
  IF v_old_paid > v_new_total THEN
    v_target := public._c4_2_resolve_target(p_store_id, v_inv.customer_id, p_payload->>'settlement_target');
    IF v_target = 'CREDIT' THEN v_credit := v_old_paid - v_new_total;
    ELSE v_refund := v_old_paid - v_new_total; END IF;
    v_new_paid := v_new_total;
    v_new_rem := 0;
  ELSE
    v_new_paid := v_old_paid;
    v_new_rem := v_new_total - v_old_paid;
  END IF;
  v_new_status := CASE
    WHEN v_new_rem = 0 AND v_new_total > 0 THEN 'PAID'
    WHEN v_new_paid = 0 THEN 'OPEN'
    WHEN v_new_rem > 0 THEN 'PARTIAL'
    ELSE 'OPEN' END;

  v_new_bill := v_inv.billing_version + 1;
  v_new_settle := v_inv.settlement_version + 1;
  v_before := jsonb_build_object('id', v_inv.id, 'status', v_inv.status,
    'subtotal', v_old_subtotal, 'discount_total', v_old_discount, 'total_amount', v_old_total,
    'paid_amount', v_old_paid, 'remaining_amount', v_old_rem,
    'billing_version', v_inv.billing_version, 'settlement_version', v_inv.settlement_version);
  v_after := jsonb_build_object('status', v_new_status, 'subtotal', v_new_subtotal,
    'discount_total', v_new_discount, 'total_amount', v_new_total, 'paid_amount', v_new_paid,
    'remaining_amount', v_new_rem, 'billing_version', v_new_bill,
    'settlement_version', v_new_settle, 'settlement_target', v_target,
    'credit_amount', v_credit, 'refund_amount', v_refund);

  INSERT INTO public.invoice_correction_documents(
    id, store_id, invoice_id, correction_type, operation_id, request_hash,
    expected_billing_version, expected_settlement_version,
    billing_version_before, billing_version_after,
    settlement_version_before, settlement_version_after,
    total_before, total_after, paid_before, paid_after, remaining_before, remaining_after,
    settlement_target, credit_amount, refund_amount, reason, before_json, after_json,
    created_by, device_id)
  VALUES (
    v_correction_id, p_store_id, v_invoice_id, 'AMENDMENT', p_operation_id, v_hash,
    v_exp_bill, v_exp_settle, v_inv.billing_version, v_new_bill,
    v_inv.settlement_version, v_new_settle,
    v_old_total, v_new_total, v_old_paid, v_new_paid, v_old_rem, v_new_rem,
    v_target, v_credit, v_refund, v_reason, v_before, v_after,
    v_user, public._c3_verified_device_id(p_store_id, v_user));

  -- Writes planned above.
  FOR v_planline IN SELECT e.value FROM jsonb_array_elements(v_plan) AS e(value) LOOP
    v_action := v_planline->>'action';
    v_item_id := (v_planline->>'invoice_item_id')::UUID;

    IF v_action = 'ADD' THEN
      INSERT INTO public.invoice_items(
        id, invoice_id, product_id, quantity, quantity_unit_id, unit_price, cost_per_unit,
        discount_amount, tax_rate, tax_amount, line_total, created_by_correction_id)
      VALUES (
        v_item_id, v_invoice_id, (v_planline->>'product_id')::UUID,
        (v_planline->>'quantity')::NUMERIC, v_planline->>'unit_id',
        (v_planline->>'unit_price')::NUMERIC, (v_planline->>'cost_per_unit')::NUMERIC,
        (v_planline->>'discount_amount')::NUMERIC, 0, 0,
        (v_planline->>'line_total')::NUMERIC, v_correction_id);
      INSERT INTO public.invoice_line_revisions(
        store_id, correction_id, invoice_id, invoice_item_id, action,
        new_quantity, new_unit_price, new_discount_amount, new_line_total)
      VALUES (p_store_id, v_correction_id, v_invoice_id, v_item_id, 'ADD',
        (v_planline->>'quantity')::NUMERIC, (v_planline->>'unit_price')::NUMERIC,
        (v_planline->>'discount_amount')::NUMERIC, (v_planline->>'line_total')::NUMERIC);
    ELSE
      SELECT * INTO v_eff FROM public._c4_2_effective_line(v_invoice_id, v_item_id);
      IF v_action = 'REMOVE' THEN
        INSERT INTO public.invoice_line_revisions(
          store_id, correction_id, invoice_id, invoice_item_id, action,
          old_quantity, old_unit_price, old_discount_amount, old_line_total, new_line_total)
        VALUES (p_store_id, v_correction_id, v_invoice_id, v_item_id, 'REMOVE',
          v_eff.quantity, v_eff.unit_price, v_eff.discount_amount, v_eff.line_total, 0);
      ELSIF v_action = 'CHANGE_QTY' THEN
        INSERT INTO public.invoice_line_revisions(
          store_id, correction_id, invoice_id, invoice_item_id, action,
          old_quantity, new_quantity, old_unit_price, new_unit_price,
          old_discount_amount, new_discount_amount, old_line_total, new_line_total)
        VALUES (p_store_id, v_correction_id, v_invoice_id, v_item_id, 'CHANGE_QTY',
          v_eff.quantity, (v_planline->>'quantity')::NUMERIC, v_eff.unit_price, v_eff.unit_price,
          v_eff.discount_amount, v_eff.discount_amount, v_eff.line_total, (v_planline->>'line_total')::NUMERIC);
      ELSIF v_action = 'CHANGE_PRICE' THEN
        INSERT INTO public.invoice_line_revisions(
          store_id, correction_id, invoice_id, invoice_item_id, action,
          old_quantity, new_quantity, old_unit_price, new_unit_price,
          old_discount_amount, new_discount_amount, old_line_total, new_line_total)
        VALUES (p_store_id, v_correction_id, v_invoice_id, v_item_id, 'CHANGE_PRICE',
          v_eff.quantity, v_eff.quantity, v_eff.unit_price, (v_planline->>'unit_price')::NUMERIC,
          v_eff.discount_amount, v_eff.discount_amount, v_eff.line_total, (v_planline->>'line_total')::NUMERIC);
      ELSIF v_action = 'CHANGE_DISCOUNT' THEN
        INSERT INTO public.invoice_line_revisions(
          store_id, correction_id, invoice_id, invoice_item_id, action,
          old_quantity, new_quantity, old_unit_price, new_unit_price,
          old_discount_amount, new_discount_amount, old_line_total, new_line_total)
        VALUES (p_store_id, v_correction_id, v_invoice_id, v_item_id, 'CHANGE_DISCOUNT',
          v_eff.quantity, v_eff.quantity, v_eff.unit_price, v_eff.unit_price,
          v_eff.discount_amount, (v_planline->>'discount_amount')::NUMERIC,
          v_eff.line_total, (v_planline->>'line_total')::NUMERIC);
      END IF;
    END IF;

    IF (v_planline->>'stock_action') = 'REVERSE' THEN
      INSERT INTO public.stock_movements(
        store_id, product_id, location_id, type, quantity, unit_id, cost_per_unit, total_value,
        reference_id, reference_type, reason, user_id,
        invoice_item_id, correction_id, reversal_of_movement_id)
      VALUES (
        p_store_id, (v_planline->>'product_id')::UUID, v_planline->>'orig_location',
        'RETURN_IN', (v_planline->>'base_qty')::NUMERIC, v_planline->>'orig_unit',
        (v_planline->>'orig_cost')::NUMERIC, (v_planline->>'orig_total_value')::NUMERIC,
        v_invoice_id, 'invoice', 'Invoice amendment ' || v_invoice_id::TEXT, v_user,
        v_item_id, v_correction_id, (v_planline->>'orig_movement_id')::UUID);
      UPDATE public.stock
         SET quantity = quantity + (v_planline->>'base_qty')::NUMERIC
       WHERE product_id = (v_planline->>'product_id')::UUID
         AND location_id = v_planline->>'orig_location';
    ELSIF (v_planline->>'stock_action') = 'OUT' THEN
      IF v_action = 'ADD' THEN
        -- locate an operational stock row for the new item
        SELECT s.id, s.location_id INTO v_stock
          FROM public.stock s
          JOIN public.locations l ON l.id = s.location_id AND l.store_id = p_store_id
         WHERE s.product_id = (v_planline->>'product_id')::UUID
           AND l.is_default AND l.is_active
         LIMIT 1;
        IF NOT FOUND THEN
          RAISE EXCEPTION 'INSUFFICIENT_STOCK' USING ERRCODE = '23514';
        END IF;
        v_loc := v_stock.location_id;
      ELSE
        v_loc := v_planline->>'location';
      END IF;
      INSERT INTO public.stock_movements(
        store_id, product_id, location_id, type, quantity, unit_id, cost_per_unit, total_value,
        reference_id, reference_type, reason, user_id,
        invoice_item_id, correction_id)
      VALUES (
        p_store_id, (v_planline->>'product_id')::UUID, v_loc,
        'OUT', (v_planline->>'base_qty')::NUMERIC, v_planline->>'legal_unit',
        (v_planline->>'cost_per_unit')::NUMERIC, (v_planline->>'cost_total')::NUMERIC,
        v_invoice_id, 'invoice', 'Invoice amendment ' || v_invoice_id::TEXT, v_user,
        v_item_id, v_correction_id);
      UPDATE public.stock
         SET quantity = quantity - (v_planline->>'base_qty')::NUMERIC
       WHERE product_id = (v_planline->>'product_id')::UUID AND location_id = v_loc;
    END IF;
  END LOOP;

  -- Replace allocations only when the paid amount exceeds the new total.
  IF v_old_paid > v_new_total THEN
    FOR v_alloc IN
      SELECT pa.id, pa.payment_id, pa.allocated_amount
        FROM public.payment_allocations pa
       WHERE pa.invoice_id = v_invoice_id
         AND NOT EXISTS (SELECT 1 FROM public.invoice_settlement_reversal_lines rl
                          WHERE rl.allocation_id = pa.id)
       ORDER BY pa.created_at, pa.id
       FOR UPDATE
    LOOP
      INSERT INTO public.invoice_settlement_reversal_lines(
        store_id, correction_id, invoice_id, allocation_id, payment_id, amount)
      VALUES (p_store_id, v_correction_id, v_invoice_id, v_alloc.id, v_alloc.payment_id, v_alloc.allocated_amount);
      v_reversed_total := v_reversed_total + v_alloc.allocated_amount;
    END LOOP;

    -- Temporarily expose the amended balance so the allocation guard can accept
    -- replacement allocations. The final invoice values are written below.
    UPDATE public.invoices
       SET paid_amount = 0, remaining_amount = v_new_total, total_amount = v_new_total
     WHERE id = v_invoice_id;

    v_reallocate := v_new_paid;
    FOR v_alloc IN
      SELECT rl.payment_id, rl.amount, rl.id AS reversal_id
        FROM public.invoice_settlement_reversal_lines rl
       WHERE rl.correction_id = v_correction_id
       ORDER BY rl.created_at, rl.id
    LOOP
      EXIT WHEN v_reallocate <= 0;
      IF v_alloc.amount > 0 THEN
        INSERT INTO public.payment_allocations(payment_id, invoice_id, allocated_amount)
        VALUES (v_alloc.payment_id, v_invoice_id, LEAST(v_alloc.amount, v_reallocate));
        v_reallocate := v_reallocate - LEAST(v_alloc.amount, v_reallocate);
      END IF;
    END LOOP;
    IF v_reallocate <> 0 THEN
      RAISE EXCEPTION 'ALLOCATION_REPLACEMENT_FAILED' USING ERRCODE = '23514';
    END IF;
  END IF;

  IF v_inv.customer_id IS NOT NULL THEN
    SELECT current_debt, credit_balance INTO v_cust
      FROM public.customers WHERE id = v_inv.customer_id AND store_id = p_store_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'CUSTOMER_NOT_FOUND' USING ERRCODE = '23503';
    END IF;
    v_new_debt := v_cust.current_debt + (v_new_rem - v_old_rem);
    v_new_credit := v_cust.credit_balance + v_credit;
    IF v_new_debt < 0 THEN
      RAISE EXCEPTION 'CUSTOMER_DEBT_INVARIANT_VIOLATION' USING ERRCODE = '23514';
    END IF;
    UPDATE public.customers
       SET current_debt = v_new_debt, credit_balance = v_new_credit, updated_at = NOW()
     WHERE id = v_inv.customer_id;
    v_ledger_amount := (v_new_rem - v_old_rem) - v_credit;
    INSERT INTO public.customer_ledgers(customer_id, type, amount, balance, reference_id, description, created_by)
    VALUES (v_inv.customer_id, 'ADJUSTMENT', v_ledger_amount, v_new_debt - v_new_credit,
            v_correction_id, 'Invoice amendment ' || v_invoice_id::TEXT, v_user);
  END IF;

  IF v_refund > 0 THEN
    INSERT INTO public.invoice_refund_obligations(store_id, invoice_id, correction_id, amount, status)
    VALUES (p_store_id, v_invoice_id, v_correction_id, v_refund, 'OPEN');
  END IF;

  UPDATE public.invoices
     SET subtotal = v_new_subtotal, discount_total = v_new_discount, tax_total = 0,
         total_amount = v_new_total, paid_amount = v_new_paid, remaining_amount = v_new_rem,
         status = v_new_status, billing_version = v_new_bill,
         settlement_version = v_new_settle, updated_at = NOW()
   WHERE id = v_invoice_id;

  v_rev_delta := v_old_total - v_new_total;
  v_ar_delta := v_new_rem - v_old_rem;
  IF v_rev_delta > 0 THEN
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'account_code', '4000', 'entry_type', 'DEBIT', 'amount', v_rev_delta,
      'description', 'Amendment reduces sales revenue'));
  ELSIF v_rev_delta < 0 THEN
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'account_code', '4000', 'entry_type', 'CREDIT', 'amount', -v_rev_delta,
      'description', 'Amendment increases sales revenue'));
  END IF;
  IF v_ar_delta > 0 THEN
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'account_code', '1300', 'entry_type', 'DEBIT', 'amount', v_ar_delta,
      'description', 'Amendment increases receivable'));
  ELSIF v_ar_delta < 0 THEN
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'account_code', '1300', 'entry_type', 'CREDIT', 'amount', -v_ar_delta,
      'description', 'Amendment reduces receivable'));
  END IF;
  IF v_credit > 0 THEN
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'account_code', '2100', 'entry_type', 'CREDIT', 'amount', v_credit,
      'description', 'Amendment creates customer credit'));
  END IF;
  IF v_refund > 0 THEN
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'account_code', '2120', 'entry_type', 'CREDIT', 'amount', v_refund,
      'description', 'Amendment creates customer refund payable'));
  END IF;
  IF v_cost_reversed - v_cost_added > 0 THEN
    v_lines := v_lines || jsonb_build_array(
      jsonb_build_object('account_code', '1200', 'entry_type', 'DEBIT', 'amount', v_cost_reversed - v_cost_added,
        'description', 'Amendment restores inventory'),
      jsonb_build_object('account_code', '5000', 'entry_type', 'CREDIT', 'amount', v_cost_reversed - v_cost_added,
        'description', 'Amendment reverses cost of goods sold'));
  ELSIF v_cost_reversed - v_cost_added < 0 THEN
    v_lines := v_lines || jsonb_build_array(
      jsonb_build_object('account_code', '5000', 'entry_type', 'DEBIT', 'amount', v_cost_added - v_cost_reversed,
        'description', 'Amendment issues additional cost of goods sold'),
      jsonb_build_object('account_code', '1200', 'entry_type', 'CREDIT', 'amount', v_cost_added - v_cost_reversed,
        'description', 'Amendment issues additional inventory'));
  END IF;
  IF jsonb_array_length(v_lines) >= 2 THEN
    PERFORM public._post_journal_entry(p_store_id, 'INVOICE_AMENDMENT', v_correction_id,
      'Invoice amendment ' || v_invoice_id::TEXT, v_user, v_lines);
  END IF;

  INSERT INTO public.audit_logs(store_id, user_id, entity_type, entity_id, action, new_values_json)
  VALUES (p_store_id, v_user, 'invoices', v_invoice_id, 'UPDATE',
          jsonb_build_object('correction_id', v_correction_id, 'correction_type', 'AMENDMENT',
                             'reason', v_reason, 'total_after', v_new_total,
                             'settlement_target', v_target, 'credit_amount', v_credit,
                             'refund_amount', v_refund, 'reversed_allocations_total', v_reversed_total));

  RETURN jsonb_build_object('success', TRUE, 'replayed', FALSE, 'correction_id', v_correction_id,
    'invoice_id', v_invoice_id, 'status', v_new_status, 'subtotal', v_new_subtotal,
    'discount_total', v_new_discount, 'total_amount', v_new_total, 'paid_amount', v_new_paid,
    'remaining_amount', v_new_rem, 'billing_version', v_new_bill,
    'settlement_version', v_new_settle, 'settlement_target', v_target,
    'credit_amount', v_credit, 'refund_amount', v_refund);
END
$invoice_amendment$;

-- ---------------------------------------------------------------------------
-- 4. SETTLEMENT REVERSAL.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_invoice_settlement_reversal(
  p_store_id UUID, p_operation_id UUID, p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, extensions, public, pg_temp
AS $invoice_settlement_reversal$
DECLARE
  v_user UUID; v_replay BOOLEAN;
  v_correction_id UUID := NULLIF(p_payload->>'id', '')::UUID;
  v_invoice_id UUID := NULLIF(p_payload->>'invoice_id', '')::UUID;
  v_reason TEXT := btrim(COALESCE(p_payload->>'reason', ''));
  v_inv RECORD; v_cust RECORD;
  v_exp_bill INTEGER; v_exp_settle INTEGER;
  v_target TEXT; v_credit NUMERIC(18,4) := 0; v_refund NUMERIC(18,4) := 0;
  v_old_total NUMERIC(18,4); v_old_paid NUMERIC(18,4); v_old_rem NUMERIC(18,4);
  v_new_paid NUMERIC(18,4); v_new_rem NUMERIC(18,4); v_new_status TEXT;
  v_new_bill INTEGER; v_new_settle INTEGER;
  v_alloc RECORD; v_total_reversed NUMERIC(18,4) := 0;
  v_new_debt NUMERIC(18,4); v_new_credit NUMERIC(18,4);
  v_lines JSONB := '[]'::JSONB; v_hash TEXT;
  v_before JSONB; v_after JSONB; v_result JSONB;
BEGIN
  IF v_correction_id IS NULL OR v_invoice_id IS NULL THEN
    RAISE EXCEPTION 'id and invoice_id are required' USING ERRCODE = '22023';
  END IF;
  IF char_length(v_reason) < 5 OR char_length(v_reason) > 500 THEN
    RAISE EXCEPTION 'reason must be between 5 and 500 characters' USING ERRCODE = '22023';
  END IF;
  IF COALESCE(jsonb_typeof(p_payload->'allocation_ids'), '') <> 'array'
     OR jsonb_array_length(p_payload->'allocation_ids') = 0 THEN
    RAISE EXCEPTION 'allocation_ids must be a non-empty JSON array' USING ERRCODE = '22023';
  END IF;

  v_user := public._require_active_store_owner(p_store_id);
  IF NOT public.has_store_permission(p_store_id, 'sales.return.settle')
     OR NOT public.has_store_permission(p_store_id, 'sales.write') THEN
    RAISE EXCEPTION 'sales.return.settle and sales.write are required' USING ERRCODE = '42501';
  END IF;

  v_hash := public._c4_2_request_hash('invoice_settlement_reversal', p_payload - 'device_token');
  SELECT c.app_user_id, c.already_processed INTO v_user, v_replay
    FROM public._claim_business_operation(
      p_store_id, p_operation_id, 'invoice_settlement_reversal', v_correction_id,
      p_payload - 'device_token', 'sales.return.settle') c;
  IF v_replay THEN
    v_result := public._c3_conflict_result(p_store_id, p_operation_id);
    IF v_result IS NOT NULL THEN RETURN v_result; END IF;
    RETURN jsonb_build_object('success', TRUE, 'replayed', TRUE, 'correction_id', v_correction_id,
                              'invoice_id', v_invoice_id);
  END IF;

  v_exp_bill := public._c4_2_parse_version(p_payload->>'expected_billing_version', 'expected_billing_version');
  v_exp_settle := public._c4_2_parse_version(p_payload->>'expected_settlement_version', 'expected_settlement_version');

  SELECT * INTO v_inv FROM public.invoices
   WHERE id = v_invoice_id AND store_id = p_store_id AND type = 'SALE' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVOICE_NOT_FOUND' USING ERRCODE = '23503';
  END IF;
  IF v_inv.status = 'CANCELLED' THEN
    RAISE EXCEPTION 'INVOICE_ALREADY_CANCELLED' USING ERRCODE = '23514';
  END IF;
  IF v_inv.billing_version <> v_exp_bill OR v_inv.settlement_version <> v_exp_settle THEN
    -- P0: record and return. No exception, so the conflict row commits and no
    -- correction, stock, ledger or invoice row is written.
    RETURN public._c4_2_record_invoice_version_conflict(
      p_store_id, p_operation_id, v_invoice_id,
      v_exp_bill, v_exp_settle, to_jsonb(v_inv),
      CASE WHEN v_inv.billing_version <> v_exp_bill
           THEN 'INVOICE_BILLING_VERSION_CHANGED'
           ELSE 'INVOICE_SETTLEMENT_VERSION_CHANGED' END);
  END IF;
  IF EXISTS (SELECT 1 FROM public.sales_returns WHERE original_invoice_id = v_invoice_id) THEN
    RAISE EXCEPTION 'INVOICE_HAS_RETURN' USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM public.invoice_correction_documents
              WHERE invoice_id = v_invoice_id AND correction_type IN ('VOID','AMENDMENT')) THEN
    RAISE EXCEPTION 'INVOICE_HAS_AMENDMENT' USING ERRCODE = '23514';
  END IF;

  v_old_total := v_inv.total_amount;
  v_old_paid := COALESCE(v_inv.paid_amount, 0);
  v_old_rem := COALESCE(v_inv.remaining_amount, 0);

  -- Validate and sum selected allocations.
  FOR v_alloc IN
    SELECT pa.id, pa.payment_id, pa.allocated_amount, pa.invoice_id
      FROM public.payment_allocations pa
     WHERE pa.id IN (
       SELECT (e.value #>> '{}')::UUID FROM jsonb_array_elements(p_payload->'allocation_ids') AS e(value)
     )
     ORDER BY pa.id
     FOR UPDATE
  LOOP
    IF v_alloc.invoice_id <> v_invoice_id THEN
      RAISE EXCEPTION 'ALLOCATION_NOT_ON_INVOICE' USING ERRCODE = '23514';
    END IF;
    IF EXISTS (SELECT 1 FROM public.invoice_settlement_reversal_lines rl WHERE rl.allocation_id = v_alloc.id) THEN
      RAISE EXCEPTION 'ALLOCATION_ALREADY_REVERSED' USING ERRCODE = '23514';
    END IF;
    v_total_reversed := v_total_reversed + v_alloc.allocated_amount;
  END LOOP;
  -- Every requested allocation must exist, be unique and be on this invoice.
  IF (SELECT count(DISTINCT (e.value #>> '{}')::UUID)
        FROM jsonb_array_elements(p_payload->'allocation_ids') AS e(value))
     <> jsonb_array_length(p_payload->'allocation_ids') THEN
    RAISE EXCEPTION 'ALLOCATION_DUPLICATE' USING ERRCODE = '22023';
  END IF;
  IF (SELECT count(*) FROM public.payment_allocations pa
       WHERE pa.id IN (SELECT (e.value #>> '{}')::UUID
                         FROM jsonb_array_elements(p_payload->'allocation_ids') AS e(value)))
     <> jsonb_array_length(p_payload->'allocation_ids') THEN
    RAISE EXCEPTION 'ALLOCATION_NOT_FOUND' USING ERRCODE = '23503';
  END IF;
  IF v_total_reversed <= 0 THEN
    RAISE EXCEPTION 'ALLOCATION_NOT_FOUND' USING ERRCODE = '23503';
  END IF;

  IF v_total_reversed > v_old_paid THEN
    RAISE EXCEPTION 'REVERSAL_EXCEEDS_PAID_AMOUNT' USING ERRCODE = '23514';
  END IF;
  v_target := public._c4_2_resolve_target(p_store_id, v_inv.customer_id, p_payload->>'settlement_target');
  IF v_target = 'CREDIT' THEN v_credit := v_total_reversed; ELSE v_refund := v_total_reversed; END IF;

  v_new_paid := v_old_paid - v_total_reversed;
  v_new_rem := v_old_total - v_new_paid;
  v_new_status := CASE
    WHEN v_new_rem = 0 THEN 'PAID'
    WHEN v_new_paid = 0 THEN 'OPEN'
    ELSE 'PARTIAL' END;
  v_new_bill := v_inv.billing_version;
  v_new_settle := v_inv.settlement_version + 1;

  v_before := jsonb_build_object('id', v_inv.id, 'status', v_inv.status,
    'total_amount', v_old_total, 'paid_amount', v_old_paid, 'remaining_amount', v_old_rem,
    'billing_version', v_inv.billing_version, 'settlement_version', v_inv.settlement_version);
  v_after := jsonb_build_object('status', v_new_status, 'total_amount', v_old_total,
    'paid_amount', v_new_paid, 'remaining_amount', v_new_rem, 'billing_version', v_new_bill,
    'settlement_version', v_new_settle, 'settlement_target', v_target,
    'credit_amount', v_credit, 'refund_amount', v_refund);

  INSERT INTO public.invoice_correction_documents(
    id, store_id, invoice_id, correction_type, operation_id, request_hash,
    expected_billing_version, expected_settlement_version,
    billing_version_before, billing_version_after,
    settlement_version_before, settlement_version_after,
    total_before, total_after, paid_before, paid_after, remaining_before, remaining_after,
    reversed_allocations_total, settlement_target, credit_amount, refund_amount,
    reason, before_json, after_json, created_by, device_id)
  VALUES (
    v_correction_id, p_store_id, v_invoice_id, 'SETTLEMENT_REVERSAL', p_operation_id, v_hash,
    v_exp_bill, v_exp_settle, v_inv.billing_version, v_new_bill,
    v_inv.settlement_version, v_new_settle,
    v_old_total, v_old_total, v_old_paid, v_new_paid, v_old_rem, v_new_rem,
    v_total_reversed, v_target, v_credit, v_refund,
    v_reason, v_before, v_after, v_user, public._c3_verified_device_id(p_store_id, v_user));

  FOR v_alloc IN
    SELECT pa.id, pa.payment_id, pa.allocated_amount
      FROM public.payment_allocations pa
     WHERE pa.id IN (
       SELECT (e.value #>> '{}')::UUID FROM jsonb_array_elements(p_payload->'allocation_ids') AS e(value)
     )
     ORDER BY pa.id
  LOOP
    INSERT INTO public.invoice_settlement_reversal_lines(
      store_id, correction_id, invoice_id, allocation_id, payment_id, amount)
    VALUES (p_store_id, v_correction_id, v_invoice_id, v_alloc.id, v_alloc.payment_id, v_alloc.allocated_amount);
  END LOOP;

  IF v_inv.customer_id IS NOT NULL THEN
    SELECT current_debt, credit_balance INTO v_cust
      FROM public.customers WHERE id = v_inv.customer_id AND store_id = p_store_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'CUSTOMER_NOT_FOUND' USING ERRCODE = '23503';
    END IF;
    v_new_debt := v_cust.current_debt + v_total_reversed;
    v_new_credit := v_cust.credit_balance + v_credit;
    UPDATE public.customers
       SET current_debt = v_new_debt, credit_balance = v_new_credit, updated_at = NOW()
     WHERE id = v_inv.customer_id;
    INSERT INTO public.customer_ledgers(customer_id, type, amount, balance, reference_id, description, created_by)
    VALUES (v_inv.customer_id, 'ADJUSTMENT', v_total_reversed, v_new_debt - v_new_credit,
            v_correction_id, 'Invoice settlement reversal ' || v_invoice_id::TEXT, v_user);
  END IF;

  IF v_refund > 0 THEN
    INSERT INTO public.invoice_refund_obligations(store_id, invoice_id, correction_id, amount, status)
    VALUES (p_store_id, v_invoice_id, v_correction_id, v_refund, 'OPEN');
  END IF;

  UPDATE public.invoices
     SET paid_amount = v_new_paid, remaining_amount = v_new_rem, status = v_new_status,
         settlement_version = v_new_settle, updated_at = NOW()
   WHERE id = v_invoice_id;

  v_lines := jsonb_build_array(
    jsonb_build_object('account_code', '1300', 'entry_type', 'DEBIT', 'amount', v_total_reversed,
      'description', 'Settlement reversal restores receivable'));
  IF v_credit > 0 THEN
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'account_code', '2100', 'entry_type', 'CREDIT', 'amount', v_credit,
      'description', 'Settlement reversal creates customer credit'));
  ELSE
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'account_code', '2120', 'entry_type', 'CREDIT', 'amount', v_refund,
      'description', 'Settlement reversal creates customer refund payable'));
  END IF;
  PERFORM public._post_journal_entry(p_store_id, 'SETTLEMENT_REVERSAL', v_correction_id,
    'Settlement reversal ' || v_invoice_id::TEXT, v_user, v_lines);

  INSERT INTO public.audit_logs(store_id, user_id, entity_type, entity_id, action, new_values_json)
  VALUES (p_store_id, v_user, 'invoices', v_invoice_id, 'UPDATE',
          jsonb_build_object('correction_id', v_correction_id, 'correction_type', 'SETTLEMENT_REVERSAL',
                             'reason', v_reason, 'reversed_allocations_total', v_total_reversed,
                             'settlement_target', v_target, 'credit_amount', v_credit,
                             'refund_amount', v_refund));

  RETURN jsonb_build_object('success', TRUE, 'replayed', FALSE, 'correction_id', v_correction_id,
    'invoice_id', v_invoice_id, 'status', v_new_status, 'paid_amount', v_new_paid,
    'remaining_amount', v_new_rem, 'billing_version', v_new_bill,
    'settlement_version', v_new_settle, 'reversed_allocations_total', v_total_reversed,
    'settlement_target', v_target, 'credit_amount', v_credit, 'refund_amount', v_refund);
END
$invoice_settlement_reversal$;

-- ---------------------------------------------------------------------------
-- 5. Device-bound wrappers and privileges.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_invoice_void(
  p_store_id UUID, p_operation_id UUID, p_payload JSONB, p_device_id UUID, p_device_token TEXT
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, extensions, public, pg_temp
AS $invoice_void_device$
DECLARE
  v_result JSONB; v_prev_id TEXT; v_prev_token TEXT;
BEGIN
  PERFORM public.assert_sync_device_credential(p_store_id, p_device_id::TEXT, p_device_token);
  v_prev_id := current_setting('atack.business_device_id', TRUE);
  v_prev_token := current_setting('atack.business_device_token', TRUE);
  PERFORM set_config('atack.business_device_id', p_device_id::TEXT, TRUE);
  PERFORM set_config('atack.business_device_token', p_device_token, TRUE);
  v_result := public.process_invoice_void(p_store_id, p_operation_id, p_payload);
  PERFORM set_config('atack.business_device_id', COALESCE(v_prev_id, ''), TRUE);
  PERFORM set_config('atack.business_device_token', COALESCE(v_prev_token, ''), TRUE);
  RETURN v_result;
END
$invoice_void_device$;

CREATE OR REPLACE FUNCTION public.process_invoice_amendment(
  p_store_id UUID, p_operation_id UUID, p_payload JSONB, p_device_id UUID, p_device_token TEXT
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, extensions, public, pg_temp
AS $invoice_amendment_device$
DECLARE
  v_result JSONB; v_prev_id TEXT; v_prev_token TEXT;
BEGIN
  PERFORM public.assert_sync_device_credential(p_store_id, p_device_id::TEXT, p_device_token);
  v_prev_id := current_setting('atack.business_device_id', TRUE);
  v_prev_token := current_setting('atack.business_device_token', TRUE);
  PERFORM set_config('atack.business_device_id', p_device_id::TEXT, TRUE);
  PERFORM set_config('atack.business_device_token', p_device_token, TRUE);
  v_result := public.process_invoice_amendment(p_store_id, p_operation_id, p_payload);
  PERFORM set_config('atack.business_device_id', COALESCE(v_prev_id, ''), TRUE);
  PERFORM set_config('atack.business_device_token', COALESCE(v_prev_token, ''), TRUE);
  RETURN v_result;
END
$invoice_amendment_device$;

CREATE OR REPLACE FUNCTION public.process_invoice_settlement_reversal(
  p_store_id UUID, p_operation_id UUID, p_payload JSONB, p_device_id UUID, p_device_token TEXT
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, extensions, public, pg_temp
AS $invoice_settlement_reversal_device$
DECLARE
  v_result JSONB; v_prev_id TEXT; v_prev_token TEXT;
BEGIN
  PERFORM public.assert_sync_device_credential(p_store_id, p_device_id::TEXT, p_device_token);
  v_prev_id := current_setting('atack.business_device_id', TRUE);
  v_prev_token := current_setting('atack.business_device_token', TRUE);
  PERFORM set_config('atack.business_device_id', p_device_id::TEXT, TRUE);
  PERFORM set_config('atack.business_device_token', p_device_token, TRUE);
  v_result := public.process_invoice_settlement_reversal(p_store_id, p_operation_id, p_payload);
  PERFORM set_config('atack.business_device_id', COALESCE(v_prev_id, ''), TRUE);
  PERFORM set_config('atack.business_device_token', COALESCE(v_prev_token, ''), TRUE);
  RETURN v_result;
END
$invoice_settlement_reversal_device$;

REVOKE ALL ON FUNCTION public.process_invoice_void(UUID,UUID,JSONB) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.process_invoice_amendment(UUID,UUID,JSONB) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.process_invoice_settlement_reversal(UUID,UUID,JSONB) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.process_invoice_void(UUID,UUID,JSONB,UUID,TEXT) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.process_invoice_amendment(UUID,UUID,JSONB,UUID,TEXT) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.process_invoice_settlement_reversal(UUID,UUID,JSONB,UUID,TEXT) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.process_invoice_void(UUID,UUID,JSONB,UUID,TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.process_invoice_amendment(UUID,UUID,JSONB,UUID,TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.process_invoice_settlement_reversal(UUID,UUID,JSONB,UUID,TEXT) TO authenticated;

COMMIT;
