BEGIN;

-- Intermediate return writes first update total_amount and only then write the
-- customer allocation. Keep the database constraint monotonic (<=); the
-- accounting RPC below enforces exact completion before posting a journal.
ALTER TABLE public.sales_returns
  ADD CONSTRAINT sales_returns_settlement_allocation_check
  CHECK (
    applied_to_debt >= 0
    AND customer_credit_created >= 0
    AND cash_refunded >= 0
    AND applied_to_debt + customer_credit_created + cash_refunded <= total_amount
    AND (
      refund_method IS DISTINCT FROM 'OWNER_SETTLEMENT'
      OR (
        applied_to_debt = 0
        AND customer_credit_created = 0
        AND cash_refunded = 0
      )
    )
  ) NOT VALID;

DO $return_allocation_preflight$
DECLARE
  v_bad TEXT;
  v_exchange TEXT;
  v_null_method TEXT;
BEGIN
  SELECT string_agg(
    format(
      '%s method=%s total=%s applied=%s credit=%s cash=%s',
      id, COALESCE(refund_method, '<NULL>'), total_amount,
      applied_to_debt, customer_credit_created, cash_refunded
    ),
    E'\n'
  )
  INTO v_bad
  FROM public.sales_returns
  WHERE NOT (
    applied_to_debt >= 0
    AND customer_credit_created >= 0
    AND cash_refunded >= 0
    AND applied_to_debt + customer_credit_created + cash_refunded <= total_amount
    AND (
      refund_method IS DISTINCT FROM 'OWNER_SETTLEMENT'
      OR (
        applied_to_debt = 0
        AND customer_credit_created = 0
        AND cash_refunded = 0
      )
    )
  );

  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'Existing sales_returns violate the allocation CHECK:%', E'\n' || v_bad;
  END IF;

  SELECT string_agg(id::TEXT, ', ' ORDER BY id)
    INTO v_exchange
  FROM public.sales_returns
  WHERE refund_method = 'EXCHANGE';

  IF v_exchange IS NOT NULL THEN
    RAISE NOTICE 'Historical EXCHANGE returns require separate semantic review: %', v_exchange;
  END IF;

  SELECT string_agg(id::TEXT, ', ' ORDER BY id)
    INTO v_null_method
  FROM public.sales_returns
  WHERE refund_method IS NULL;

  IF v_null_method IS NOT NULL THEN
    RAISE NOTICE 'Historical sales_returns with NULL refund_method require review: %', v_null_method;
  END IF;
END;
$return_allocation_preflight$;

ALTER TABLE public.sales_returns
  VALIDATE CONSTRAINT sales_returns_settlement_allocation_check;

-- Keep the existing accounting contract, but verify the final persisted
-- allocation before any journal entry is posted.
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

COMMIT;
