-- Phase A / C4.2 — Phase 1 migration 4: integration with existing paths.
-- Existing sale, return and purchase-return behavior stays intact:
--   * new sale movements are linked to their invoice item by the schema trigger;
--   * customer payments bump the invoice settlement_version per new allocation;
--   * sale returns read effective quantities/lines, verify expected invoice
--     billing state, and bump settlement_version;
--   * process_customer_return_settlement and process_purchase_return are untouched.
BEGIN;

-- ---------------------------------------------------------------------------
-- 1. process_customer_payment: after the pre-accounting RPC succeeds, increase
--    settlement_version once per new allocation. Replays and conflicts return
--    before the bump, and a failed call rolls the bump back with its transaction.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_customer_payment(
 p_store_id UUID,p_operation_id UUID,p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,extensions,public,pg_temp
AS $customer_payment_accounting_c42$
DECLARE
 v_result JSONB; v_id UUID:=(p_payload->>'id')::UUID; v_user UUID;
 v_amount NUMERIC(18,4); v_method TEXT; v_tender TEXT; v_lines JSONB;
BEGIN
 v_result:=public.process_customer_payment_pre_accounting(p_store_id,p_operation_id,p_payload);
 IF v_result ? 'conflict' THEN RETURN v_result; END IF;
 IF COALESCE((v_result->>'replayed')::BOOLEAN,FALSE) THEN RETURN v_result; END IF;
 SELECT cp.created_by,cp.amount,cp.payment_method INTO v_user,v_amount,v_method
   FROM public.customer_payments cp JOIN public.customers c ON c.id=cp.customer_id
  WHERE cp.id=v_id AND c.store_id=p_store_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Customer payment missing after successful RPC'; END IF;
 UPDATE public.invoices i
    SET settlement_version = i.settlement_version + sub.cnt
   FROM (
     SELECT pa.invoice_id, count(*)::INTEGER AS cnt
       FROM public.payment_allocations pa
      WHERE pa.payment_id = v_id
        AND NOT EXISTS (SELECT 1 FROM public.invoice_settlement_reversal_lines rl
                         WHERE rl.allocation_id = pa.id)
      GROUP BY pa.invoice_id
   ) sub
  WHERE i.id = sub.invoice_id AND i.store_id = p_store_id;
 v_tender:=CASE v_method WHEN 'CASH' THEN '1000' WHEN 'CARD' THEN '1110'
   WHEN 'BANK_TRANSFER' THEN '1100' ELSE '1120' END;
 v_lines:=jsonb_build_array(
   jsonb_build_object('account_code',v_tender,'entry_type','DEBIT','amount',v_amount,'description','Customer payment received'),
   jsonb_build_object('account_code','1300','entry_type','CREDIT','amount',v_amount,'description','Customer receivable settled')
 );
 PERFORM public._post_journal_entry(p_store_id,'PAYMENT',v_id,'Customer payment '||v_id::TEXT,v_user,v_lines);
 RETURN v_result;
END
$customer_payment_accounting_c42$;

-- ---------------------------------------------------------------------------
-- 2. process_sale_return_pre_accounting: same public wrapper contract, but
--    quantities and line totals come from the effective invoice lines, the
--    expected billing version is verified when supplied, and the invoice
--    settlement_version increases once per committed return.
--    A stale billing version records an INVOICE conflict and returns the
--    structured conflict result. No return, stock or ledger row is written.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_sale_return_pre_accounting(
    p_store_id UUID,p_operation_id UUID,p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,extensions,public,pg_temp
AS $sale_return_pre_c42$
DECLARE
    v_user UUID; v_replay BOOLEAN;
    v_return_id UUID := (p_payload->>'id')::UUID;
    v_invoice_id UUID := (p_payload->>'invoice_id')::UUID;
    v_return_number TEXT := NULLIF(btrim(p_payload->>'return_number'),'');
    v_refund_method TEXT := COALESCE(NULLIF(p_payload->>'refund_method',''),'CREDIT');
    v_location TEXT := COALESCE(NULLIF(p_payload->>'location_id',''),'main');
    v_customer UUID; v_customer_debt NUMERIC(18,4); v_customer_credit NUMERIC(18,4);
    v_total NUMERIC(18,4):=0; v_applied NUMERIC(18,4); v_new_credit NUMERIC(18,4);
    v_cash_refund NUMERIC(18,4):=0; v_source_location_count INTEGER;
    v_item JSONB; v_product UUID; v_item_id UUID; v_qty NUMERIC(18,4);
    v_original_qty NUMERIC(18,4); v_returned_qty NUMERIC(18,4);
    v_unit TEXT; v_original_unit TEXT; v_factor NUMERIC(18,6); v_primary TEXT;
    v_original_line_total NUMERIC(18,4); v_unit_price NUMERIC(18,4);
    v_cost NUMERIC(18,4); v_line_qty NUMERIC(18,4); v_line_total NUMERIC(18,4);
    v_old_qty NUMERIC(18,4); v_current_cost NUMERIC(18,4); v_new_cost NUMERIC(18,4);
    v_condition TEXT; v_batch TEXT; v_expiry TIMESTAMPTZ; v_stock UUID;
    v_inv RECORD;
    v_expected_bill INTEGER;
    v_expected_settle INTEGER;
    v_result JSONB;
BEGIN
    IF v_refund_method NOT IN ('CREDIT','CASH','OWNER_SETTLEMENT') THEN
      RAISE EXCEPTION 'Unsupported sales return settlement method';
    END IF;
    IF COALESCE(jsonb_typeof(p_payload->'items'),'')<>'array' OR jsonb_array_length(p_payload->'items')=0 THEN
      RAISE EXCEPTION 'Return items must be a non-empty JSON array';
    END IF;

    SELECT c.app_user_id,c.already_processed INTO v_user,v_replay
      FROM public._claim_business_operation(p_store_id,p_operation_id,'sale_return',v_return_id,p_payload,'sales.write') c;
    IF v_replay THEN
      -- A recorded conflict is never reported as a successful replay.
      v_result:=public._c3_conflict_result(p_store_id,p_operation_id);
      IF v_result IS NOT NULL THEN RETURN v_result; END IF;
      RETURN jsonb_build_object('success',TRUE,'replayed',TRUE,'return_id',v_return_id);
    END IF;
    IF v_refund_method='CASH'
       AND NOT (public.has_store_permission(p_store_id,'users.manage')
                OR public.has_store_permission(p_store_id,'sales.return.settle')) THEN
      RAISE EXCEPTION 'Cash return settlement permission required' USING ERRCODE='42501';
    END IF;

    IF NULLIF(btrim(COALESCE(p_payload->>'expected_billing_version','')),'') IS NOT NULL THEN
      v_expected_bill:=public._c4_2_parse_version(
        p_payload->>'expected_billing_version','expected_billing_version');
    END IF;
    IF NULLIF(btrim(COALESCE(p_payload->>'expected_settlement_version','')),'') IS NOT NULL THEN
      v_expected_settle:=public._c4_2_parse_version(
        p_payload->>'expected_settlement_version','expected_settlement_version');
    END IF;

    SELECT * INTO v_inv FROM public.invoices i
     WHERE i.id=v_invoice_id AND i.store_id=p_store_id AND i.type='SALE'
     FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Original sale invoice not found or not valid for return';
    END IF;
    IF v_inv.status='CANCELLED' THEN
      -- A device that read the invoice before the void sends the old billing
      -- version. Record INVOICE and apply nothing; do not guess a return.
      IF v_expected_bill IS NOT NULL AND v_expected_bill <> v_inv.billing_version THEN
        RETURN public._c4_2_record_invoice_version_conflict(
          p_store_id,p_operation_id,v_invoice_id,
          v_expected_bill,v_expected_settle,to_jsonb(v_inv),
          'INVOICE_VOIDED_AFTER_BASE_STATE');
      END IF;
      RAISE EXCEPTION 'Original sale invoice not found or not valid for return';
    END IF;
    IF v_expected_bill IS NOT NULL AND v_expected_bill <> v_inv.billing_version THEN
      -- The invoice lines changed after the device read them.
      RETURN public._c4_2_record_invoice_version_conflict(
        p_store_id,p_operation_id,v_invoice_id,
        v_expected_bill,v_expected_settle,to_jsonb(v_inv),
        'INVOICE_BILLING_VERSION_CHANGED');
    END IF;
    -- An amended invoice must carry the base version. Without it the server
    -- cannot tell a stale device from a current one, so it refuses.
    IF v_expected_bill IS NULL AND v_inv.billing_version > 1 THEN
      RAISE EXCEPTION 'INVOICE_BASE_VERSION_REQUIRED: expected_billing_version is required after an invoice amendment'
        USING ERRCODE='23514';
    END IF;
    -- A settlement_version change alone (payment, previous return, settlement
    -- reversal) does not change the invoice lines, so it does not block a
    -- correct return. It is reported in the conflict snapshot only.
    v_customer:=v_inv.customer_id;

    SELECT COUNT(DISTINCT sm.location_id),MIN(sm.location_id)
      INTO v_source_location_count,v_location
      FROM public.stock_movements sm
     WHERE sm.reference_id=v_invoice_id AND sm.reference_type='invoice' AND sm.type='OUT'
       AND sm.correction_id IS NULL;
    IF v_source_location_count>1 THEN
      RAISE EXCEPTION 'Original sale spans multiple stock locations; return location cannot be inferred';
    END IF;
    v_location:=public.resolve_store_location_id(
      p_store_id,COALESCE(v_location,NULLIF(p_payload->>'location_id',''),'main'));
    IF v_customer IS NULL AND v_refund_method IN ('CREDIT','CASH') THEN
      RAISE EXCEPTION 'Anonymous returns must use owner settlement';
    END IF;
    IF v_refund_method='OWNER_SETTLEMENT' AND v_customer IS NOT NULL THEN
      RAISE EXCEPTION 'Owner cash settlement is only available for returns without a customer account';
    END IF;

    INSERT INTO public.sales_returns(id,store_id,return_number,original_invoice_id,reason,
      refund_method,total_amount,created_by)
    VALUES(v_return_id,p_store_id,v_return_number,v_invoice_id,p_payload->>'reason',v_refund_method,0,v_user);

    FOR v_item IN SELECT e.value FROM jsonb_array_elements(p_payload->'items') e(value)
                  ORDER BY COALESCE(e.value->>'invoice_item_id',e.value->>'product_id')
    LOOP
      v_product:=(v_item->>'product_id')::UUID;
      v_qty:=(v_item->>'quantity')::NUMERIC;
      v_item_id:=NULLIF(v_item->>'invoice_item_id','')::UUID;
      v_unit:=NULLIF(v_item->>'unit_id','');
      v_condition:=COALESCE(NULLIF(v_item->>'return_condition',''),NULLIF(p_payload->>'return_condition',''),'GOOD');
      IF v_qty IS NULL OR v_qty<=0 THEN RAISE EXCEPTION 'Invalid return quantity'; END IF;
      IF v_condition NOT IN ('GOOD','DEFECTIVE','UNSALEABLE') THEN RAISE EXCEPTION 'Invalid return condition'; END IF;

      -- Effective line: original quantity plus/minus committed amendments.
      IF v_item_id IS NULL THEN
        SELECT v.invoice_item_id,v.quantity,v.quantity_unit_id,v.line_total,
               COALESCE(v.cost_per_unit,p.cost_price,0),v.batch_number,v.expiry_date
          INTO v_item_id,v_original_qty,v_original_unit,v_original_line_total,v_cost,v_batch,v_expiry
          FROM public.v_invoice_effective_lines v
          JOIN public.products p ON p.id=v.product_id
         WHERE v.invoice_id=v_invoice_id AND v.product_id=v_product
           AND (v_unit IS NULL OR v.quantity_unit_id=v_unit)
           AND v.quantity-COALESCE((SELECT SUM(ri.quantity) FROM public.return_items ri
                                     WHERE ri.invoice_item_id=v.invoice_item_id),0)>=v_qty
         ORDER BY v.invoice_item_id LIMIT 1;
      ELSE
        SELECT v.quantity,v.quantity_unit_id,v.line_total,
               COALESCE(v.cost_per_unit,p.cost_price,0),v.batch_number,v.expiry_date
          INTO v_original_qty,v_original_unit,v_original_line_total,v_cost,v_batch,v_expiry
          FROM public.v_invoice_effective_lines v
          JOIN public.products p ON p.id=v.product_id
         WHERE v.invoice_item_id=v_item_id AND v.invoice_id=v_invoice_id AND v.product_id=v_product;
      END IF;
      IF v_item_id IS NULL THEN RAISE EXCEPTION 'Return quantity exceeds unreturned original sale quantity' USING ERRCODE='23514'; END IF;
      PERFORM 1 FROM public.invoice_items ii WHERE ii.id=v_item_id FOR UPDATE;
      IF v_unit IS NOT NULL AND v_unit<>v_original_unit THEN RAISE EXCEPTION 'Return unit must match original invoice line unit'; END IF;

      SELECT COALESCE(SUM(ri.quantity),0) INTO v_returned_qty
        FROM public.return_items ri WHERE ri.invoice_item_id=v_item_id;
      IF v_returned_qty+v_qty>v_original_qty THEN
        RAISE EXCEPTION 'Return quantity exceeds sold quantity for invoice item %',v_item_id USING ERRCODE='23514';
      END IF;

      SELECT p.primary_unit_id,
             CASE WHEN v_original_unit=p.primary_unit_id THEN 1 ELSE pu.conversion_factor END,
             p.cost_price
        INTO v_primary,v_factor,v_current_cost
        FROM public.products p LEFT JOIN public.product_units pu
          ON pu.product_id=p.id AND pu.unit_id=v_original_unit
       WHERE p.id=v_product AND p.store_id=p_store_id AND p.is_active
       FOR UPDATE OF p;
      v_cost:=COALESCE(v_cost,v_current_cost,0);
      IF v_factor IS NULL OR v_factor<=0 THEN RAISE EXCEPTION 'Original invoice unit conversion is invalid'; END IF;

      v_line_qty:=v_qty*v_factor;
      v_line_total:=round((v_original_line_total/v_original_qty)*v_qty,4);
      v_unit_price:=round(v_line_total/v_qty,4);
      v_batch:=COALESCE(NULLIF(v_item->>'batch_number',''),v_batch);
      v_expiry:=COALESCE(NULLIF(v_item->>'expiry_date','')::TIMESTAMPTZ,v_expiry);

      INSERT INTO public.return_items(return_id,product_id,quantity,unit_price,line_total,
        batch_number,expiry_date,invoice_item_id,quantity_unit_id,cost_per_unit,return_condition)
      VALUES(v_return_id,v_product,v_qty,v_unit_price,v_line_total,v_batch,v_expiry,
        v_item_id,v_original_unit,v_cost,v_condition);

      IF v_condition='GOOD' THEN
        INSERT INTO public.stock(product_id,location_id,quantity,reserved_quantity)
        VALUES(v_product,v_location,0,0) ON CONFLICT(product_id,location_id) DO NOTHING;
        PERFORM 1 FROM public.stock WHERE product_id=v_product ORDER BY location_id FOR UPDATE;
        SELECT COALESCE(SUM(quantity),0) INTO v_old_qty FROM public.stock WHERE product_id=v_product;
        SELECT id INTO v_stock FROM public.stock
         WHERE product_id=v_product AND location_id=v_location;
        UPDATE public.stock SET quantity=quantity+v_line_qty WHERE id=v_stock;
        v_new_cost:=CASE WHEN v_old_qty<=0 THEN v_cost
          ELSE round(((v_old_qty*v_current_cost)+(v_line_qty*v_cost))/(v_old_qty+v_line_qty),4) END;
        UPDATE public.products SET cost_price=v_new_cost,updated_at=NOW() WHERE id=v_product;
        INSERT INTO public.stock_movements(product_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
          reference_id,reference_type,batch_number,expiry_date,reason,user_id)
        VALUES(v_product,v_location,'RETURN_IN',v_line_qty,v_primary,v_cost,v_line_qty*v_cost,
          v_return_id,'return',v_batch,v_expiry,'Good sale return '||v_return_number,v_user);
      END IF;
      v_total:=v_total+v_line_total;
    END LOOP;

    UPDATE public.sales_returns SET total_amount=v_total WHERE id=v_return_id;
    IF v_customer IS NOT NULL THEN
      SELECT current_debt,credit_balance INTO v_customer_debt,v_customer_credit
        FROM public.customers WHERE id=v_customer AND store_id=p_store_id FOR UPDATE;
      v_applied:=LEAST(v_customer_debt,v_total);
      IF v_refund_method='CREDIT' THEN
        v_new_credit:=v_total-v_applied;
        UPDATE public.customers SET current_debt=current_debt-v_applied,
          credit_balance=credit_balance+v_new_credit,updated_at=NOW()
         WHERE id=v_customer;
      ELSE
        v_new_credit:=0;
        v_cash_refund:=v_total-v_applied;
        UPDATE public.customers SET current_debt=current_debt-v_applied,updated_at=NOW()
         WHERE id=v_customer;
      END IF;
      INSERT INTO public.customer_ledgers(customer_id,type,amount,balance,reference_id,description,created_by)
      VALUES(v_customer,'RETURN',-v_total,
        (v_customer_debt-v_applied)-(v_customer_credit+v_new_credit),
        v_return_id,'Sale return '||v_return_number,v_user);
      UPDATE public.sales_returns
         SET applied_to_debt=v_applied,customer_credit_created=v_new_credit,
             cash_refunded=v_cash_refund,
             cash_refunded_by=CASE WHEN v_cash_refund>0 THEN v_user END,
             cash_refunded_at=CASE WHEN v_cash_refund>0 THEN NOW() END
       WHERE id=v_return_id;
    END IF;

    UPDATE public.invoices
       SET settlement_version = settlement_version + 1
     WHERE id = v_invoice_id AND store_id = p_store_id;

    RETURN jsonb_build_object('success',TRUE,'replayed',FALSE,'return_id',v_return_id,
      'total_amount',v_total,'applied_to_debt',COALESCE(v_applied,0),
      'customer_credit_created',COALESCE(v_new_credit,0),'cash_refunded',v_cash_refund,
      'owner_settlement_pending',v_refund_method='OWNER_SETTLEMENT');
END;
$sale_return_pre_c42$;

REVOKE ALL ON FUNCTION public.process_sale_return_pre_accounting(UUID,UUID,JSONB)
  FROM PUBLIC, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. The existing accounting wrapper keeps its contract, but passes a
--    structured conflict back to the caller before it looks for a return row.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_sale_return(
 p_store_id UUID,p_operation_id UUID,p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,extensions,public,pg_temp
AS $sale_return_accounting$
DECLARE
 v_result JSONB; v_id UUID:=(p_payload->>'id')::UUID; v_user UUID;
 v_total NUMERIC(18,4); v_applied NUMERIC(18,4); v_credit NUMERIC(18,4);
 v_cash NUMERIC(18,4); v_refund_method TEXT; v_settled_amount NUMERIC(18,4);
 v_inventory NUMERIC(18,4); v_lines JSONB:='[]'::JSONB; v_audit_items JSONB;
BEGIN
  -- A seller may return only invoices attributed to that seller. The owner,
  -- identified by users.manage, retains store-wide return authority.
  IF NOT public.has_store_permission(p_store_id,'users.manage') THEN
    IF NOT EXISTS (
      SELECT 1
        FROM public.invoices i
        JOIN public.users actor ON actor.auth_user_id=auth.uid()
          AND actor.store_id=p_store_id AND actor.is_active=TRUE
       WHERE i.id=(p_payload->>'invoice_id')::UUID
         AND i.store_id=p_store_id AND i.type='SALE'
         AND i.created_by=actor.id
    ) THEN
      RAISE EXCEPTION 'Seller cannot process a return for another seller''s invoice';
    END IF;
  END IF;

  PERFORM set_config('app.return_rpc_audit_owned','true',TRUE);
  v_result:=public.process_sale_return_pre_accounting(p_store_id,p_operation_id,p_payload);
  IF v_result ? 'conflict' THEN
    PERFORM set_config('app.return_rpc_audit_owned','false',TRUE);
    RETURN v_result;
  END IF;
  IF COALESCE((v_result->>'replayed')::BOOLEAN,FALSE) THEN
    PERFORM set_config('app.return_rpc_audit_owned','false',TRUE);
    RETURN v_result;
  END IF;

  SELECT created_by,total_amount,applied_to_debt,customer_credit_created,
         cash_refunded,refund_method,settled_amount
    INTO v_user,v_total,v_applied,v_credit,v_cash,v_refund_method,v_settled_amount
    FROM public.sales_returns
   WHERE id=v_id AND store_id=p_store_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sales return missing after successful RPC';
  END IF;

  v_applied:=COALESCE(v_applied,0);
  v_credit:=COALESCE(v_credit,0);
  v_cash:=COALESCE(v_cash,0);
  v_settled_amount:=COALESCE(v_settled_amount,0);

  IF v_refund_method IS DISTINCT FROM 'OWNER_SETTLEMENT' THEN
    IF v_applied + v_credit + v_cash IS DISTINCT FROM v_total THEN
      RAISE EXCEPTION
        'Incomplete sales return allocation: return %, total %, applied %, credit %, cash %',
        v_id,v_total,v_applied,v_credit,v_cash
        USING ERRCODE='23514';
    END IF;
    IF v_settled_amount <> 0 THEN
      RAISE EXCEPTION 'Non-owner sales return % has a settled_amount of %',
        v_id,v_settled_amount USING ERRCODE='23514';
    END IF;
  ELSE
    IF v_applied <> 0 OR v_credit <> 0 OR v_cash <> 0
       OR v_settled_amount < 0 OR v_settled_amount > v_total THEN
      RAISE EXCEPTION
        'Invalid owner-settlement state: return %, total %, applied %, credit %, cash %, settled %',
        v_id,v_total,v_applied,v_credit,v_cash,v_settled_amount
        USING ERRCODE='23514';
    END IF;
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'return_item_id',ri.id,'invoice_item_id',ri.invoice_item_id,'product_id',ri.product_id,
    'quantity',ri.quantity,'quantity_unit_id',ri.quantity_unit_id,'unit_price',ri.unit_price,
    'line_total',ri.line_total,'cost_per_unit',ri.cost_per_unit,
    'return_condition',ri.return_condition,'batch_number',ri.batch_number,'expiry_date',ri.expiry_date
  ) ORDER BY ri.id),'[]'::JSONB)
  INTO v_audit_items FROM public.return_items ri WHERE ri.return_id=v_id;

  INSERT INTO public.audit_logs(store_id,user_id,entity_type,entity_id,action,new_values_json)
  SELECT p_store_id,v_user,'sales_returns',v_id,'CREATE',
    jsonb_build_object('id',sr.id,'store_id',sr.store_id,'return_number',sr.return_number,
      'original_invoice_id',sr.original_invoice_id,'reason',sr.reason,'refund_method',sr.refund_method,
      'total_amount',sr.total_amount,'applied_to_debt',v_applied,
      'customer_credit_created',v_credit,'cash_refunded',v_cash,
      'settled_amount',sr.settled_amount,'items',v_audit_items)
  FROM public.sales_returns sr WHERE sr.id=v_id AND sr.store_id=p_store_id;
  PERFORM set_config('app.return_rpc_audit_owned','false',TRUE);

  IF v_total>0 THEN
    v_lines:=v_lines||jsonb_build_array(jsonb_build_object('account_code','4010','entry_type','DEBIT','amount',v_total,'description','Sales return'));
  END IF;
  IF v_applied>0 THEN
    v_lines:=v_lines||jsonb_build_array(jsonb_build_object('account_code','1300','entry_type','CREDIT','amount',v_applied,'description','Customer receivable reduced'));
  END IF;
  IF v_credit>0 THEN
    v_lines:=v_lines||jsonb_build_array(jsonb_build_object('account_code','2100','entry_type','CREDIT','amount',v_credit,'description','Customer credit balance created'));
  END IF;
  IF v_cash>0 THEN
    v_lines:=v_lines||jsonb_build_array(jsonb_build_object('account_code','1000','entry_type','CREDIT','amount',v_cash,'description','Cash refund paid'));
  END IF;
  IF v_refund_method='OWNER_SETTLEMENT' AND v_total>0 THEN
    v_lines:=v_lines||jsonb_build_array(jsonb_build_object('account_code','2110','entry_type','CREDIT','amount',v_total,'description','Anonymous customer return payable'));
  END IF;

  SELECT COALESCE(SUM(total_value),0) INTO v_inventory
    FROM public.stock_movements
   WHERE reference_id=v_id AND reference_type='return' AND type='RETURN_IN';
  IF v_inventory>0 THEN
    v_lines:=v_lines||jsonb_build_array(
      jsonb_build_object('account_code','1200','entry_type','DEBIT','amount',v_inventory,'description','Returned saleable inventory'),
      jsonb_build_object('account_code','5000','entry_type','CREDIT','amount',v_inventory,'description','Reverse cost of goods sold')
    );
  END IF;

  IF jsonb_array_length(v_lines)>=2 THEN
    PERFORM public._post_journal_entry(
      p_store_id,'RETURN',v_id,'Sales return '||v_id::TEXT,v_user,v_lines
    );
  END IF;
  RETURN v_result;
END;
$sale_return_accounting$;

REVOKE ALL ON FUNCTION public.process_sale_return(UUID,UUID,JSONB)
  FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
