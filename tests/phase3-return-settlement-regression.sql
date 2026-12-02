-- Sales return settlement, owner payout and original stock-location regression.
DO $return_settlement_regression$
DECLARE
  v_store UUID:='10000000-0000-4000-8000-000000000001';
  v_auth UUID:='20000000-0000-4000-8000-000000000001';
  v_user UUID:='30000000-0000-4000-8000-000000000001';
  v_product UUID:='50000000-0000-4000-8000-000000000001';
  v_cash_customer UUID:='90000000-0000-4000-8000-000000000011';
  v_location TEXT;
  v_device_result JSONB;
  v_device UUID;
  v_device_token TEXT;
  v_payload_items JSONB;
  v_result JSONB;
  v_cash_return UUID:='91000000-0000-4000-8000-000000000011';
  v_anonymous_return UUID:='91000000-0000-4000-8000-000000000012';
  v_location_return UUID:='91000000-0000-4000-8000-000000000013';
  v_journal UUID;
  v_error TEXT;
  v_failed BOOLEAN;
  v_refund_method TEXT;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',v_auth::TEXT,TRUE);
  v_device_result:=public.register_sync_device(
    v_user,'Return settlement regression','DESKTOP'
  );
  v_device:=(v_device_result->>'device_id')::UUID;
  v_device_token:=v_device_result->>'device_token';
  IF has_function_privilege('anon',
       'public.process_customer_return_settlement(uuid,uuid,jsonb)','EXECUTE')
     OR NOT has_function_privilege('authenticated',
       'public.process_customer_return_settlement(uuid,uuid,jsonb)','EXECUTE') THEN
    RAISE EXCEPTION 'Owner return settlement RPC grants are unsafe';
  END IF;
  IF NOT has_table_privilege('authenticated','public.sales_returns','SELECT')
     OR has_table_privilege('authenticated','public.sales_returns','UPDATE')
     OR has_table_privilege('authenticated','public.return_items','INSERT')
     OR has_table_privilege('authenticated','public.return_items','UPDATE') THEN
    RAISE EXCEPTION 'Sales return rows must be readable but writable only through RPCs';
  END IF;

  INSERT INTO public.customers(id,store_id,code,name,current_debt,credit_balance,is_active)
  VALUES(v_cash_customer,v_store,'RET-SETTLE-011','Cash Return Customer',0,0,TRUE);
  v_result:=public.process_sale_invoice(
    v_store,'60000000-0000-4000-8000-000000000091',
    jsonb_build_object('id','80000000-0000-4000-8000-000000000091',
      'invoice_number','RET-SETTLE-CASH','customer_id',v_cash_customer,
      'paid_amount',0,'items',jsonb_build_array(jsonb_build_object(
        'product_id',v_product,'quantity',1,'unit_id','pcs','unit_price',100)))
  );
  PERFORM public.process_customer_payment(
    v_store,'60000000-0000-4000-8000-000000000092',
    jsonb_build_object('id','81000000-0000-4000-8000-000000000091',
      'customer_id',v_cash_customer,'amount',70,'payment_method','CASH')
  );
  SELECT jsonb_agg(jsonb_build_object('invoice_item_id',ii.id,
    'product_id',ii.product_id,'quantity',1,'unit_id',ii.quantity_unit_id))
    INTO v_payload_items
    FROM public.invoice_items ii WHERE ii.invoice_id='80000000-0000-4000-8000-000000000091';
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_result:=public.process_sale_return(
    v_store,'60000000-0000-4000-8000-000000000093',
    jsonb_build_object('id',v_cash_return,'invoice_id','80000000-0000-4000-8000-000000000091',
      'return_number','RET-SETTLE-CASH','refund_method','CASH','return_condition','DEFECTIVE',
      'items',v_payload_items),
    v_device,v_device_token
  );
  EXECUTE 'RESET ROLE';
  IF (v_result->>'success')::BOOLEAN IS DISTINCT FROM TRUE
     OR (v_result->>'applied_to_debt')::NUMERIC<>30
     OR (v_result->>'cash_refunded')::NUMERIC<>70 THEN
    RAISE EXCEPTION 'Cash return did not clear debt before refunding the remainder: %',v_result;
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.customers
      WHERE id=v_cash_customer AND current_debt=0 AND credit_balance=0)
     OR NOT EXISTS(SELECT 1 FROM public.sales_returns
      WHERE id=v_cash_return AND refund_method='CASH' AND applied_to_debt=30
        AND customer_credit_created=0 AND cash_refunded=70
        AND cash_refunded_by=v_user AND cash_refunded_at IS NOT NULL) THEN
    RAISE EXCEPTION 'Cash return customer balances or settlement audit fields are incorrect';
  END IF;
  SELECT id INTO v_journal FROM public.journal_entries
   WHERE store_id=v_store AND source_type='RETURN' AND source_id=v_cash_return;
  IF v_journal IS NULL
     OR NOT EXISTS(SELECT 1 FROM public.general_ledger gl
        JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
        WHERE gl.journal_entry_id=v_journal AND gl.entry_type='CREDIT'
          AND coa.account_code='1300' AND gl.amount=30)
     OR NOT EXISTS(SELECT 1 FROM public.general_ledger gl
        JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
        WHERE gl.journal_entry_id=v_journal AND gl.entry_type='CREDIT'
          AND coa.account_code='1000' AND gl.amount=70)
     OR NOT EXISTS(SELECT 1 FROM public.journal_entries
        WHERE id=v_journal AND total_debit=100 AND total_credit=100) THEN
    RAISE EXCEPTION 'Cash return journal does not balance debt reduction and cash payout';
  END IF;

  v_result:=public.process_sale_invoice(
    v_store,'60000000-0000-4000-8000-000000000094',
    jsonb_build_object('id','80000000-0000-4000-8000-000000000092',
      'invoice_number','RET-SETTLE-ANON','paid_amount',25,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object(
        'product_id',v_product,'quantity',1,'unit_id','pcs','unit_price',25)))
  );
  SELECT jsonb_agg(jsonb_build_object('invoice_item_id',ii.id,
    'product_id',ii.product_id,'quantity',1,'unit_id',ii.quantity_unit_id))
    INTO v_payload_items
    FROM public.invoice_items ii WHERE ii.invoice_id='80000000-0000-4000-8000-000000000092';
  FOREACH v_refund_method IN ARRAY ARRAY['CASH','CREDIT'] LOOP
    v_failed:=FALSE;
    v_error:=NULL;
    BEGIN
      PERFORM public.process_sale_return(
        v_store,
        CASE v_refund_method
          WHEN 'CASH' THEN '60000000-0000-4000-8000-000000000100'::UUID
          ELSE '60000000-0000-4000-8000-000000000101'::UUID
        END,
        jsonb_build_object('id',v_anonymous_return,'invoice_id','80000000-0000-4000-8000-000000000092',
          'return_number','RET-SETTLE-ANON','refund_method',v_refund_method,
          'items',v_payload_items)
      );
    EXCEPTION WHEN OTHERS THEN
      v_failed:=TRUE;
      v_error:=SQLERRM;
    END;
    IF NOT v_failed OR position('Anonymous returns must use owner settlement' IN COALESCE(v_error,''))=0
       OR EXISTS(SELECT 1 FROM public.sales_returns WHERE id=v_anonymous_return) THEN
      RAISE EXCEPTION 'Anonymous % return was not rejected atomically: %',v_refund_method,v_error;
    END IF;
  END LOOP;
  v_result:=public.process_sale_return(
    v_store,'60000000-0000-4000-8000-000000000095',
    jsonb_build_object('id',v_anonymous_return,'invoice_id','80000000-0000-4000-8000-000000000092',
      'return_number','RET-SETTLE-ANON','refund_method','OWNER_SETTLEMENT',
      'return_condition','DEFECTIVE',
      'items',v_payload_items)
  );
  IF (v_result->>'owner_settlement_pending')::BOOLEAN IS DISTINCT FROM TRUE
     OR NOT EXISTS(SELECT 1 FROM public.sales_returns
        WHERE id=v_anonymous_return AND refund_method='OWNER_SETTLEMENT'
          AND cash_refunded=0 AND settled_amount=0
          AND settled_by IS NULL AND settled_at IS NULL) THEN
    RAISE EXCEPTION 'Anonymous return was not retained as an unsettled store liability';
  END IF;
  SELECT id INTO v_journal FROM public.journal_entries
   WHERE store_id=v_store AND source_type='RETURN' AND source_id=v_anonymous_return;
  IF v_journal IS NULL
     OR NOT EXISTS(SELECT 1 FROM public.general_ledger gl
        JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
        WHERE gl.journal_entry_id=v_journal AND gl.entry_type='CREDIT'
          AND coa.account_code='2110' AND gl.amount=25)
     OR NOT EXISTS(SELECT 1 FROM public.journal_entries
        WHERE id=v_journal AND total_debit=25 AND total_credit=25) THEN
    RAISE EXCEPTION 'Anonymous return liability journal is missing or unbalanced';
  END IF;

  EXECUTE 'SET LOCAL ROLE authenticated';
  v_result:=public.process_customer_return_settlement(
    v_store,'60000000-0000-4000-8000-000000000096',
    jsonb_build_object('return_id',v_anonymous_return)
  );
  EXECUTE 'RESET ROLE';
  IF (v_result->>'success')::BOOLEAN IS DISTINCT FROM TRUE
     OR (v_result->>'settled_amount')::NUMERIC<>25
     OR NOT EXISTS(SELECT 1 FROM public.sales_returns
        WHERE id=v_anonymous_return AND settled_amount=25
          AND settled_by=v_user AND settled_at IS NOT NULL
          AND settlement_operation_id='60000000-0000-4000-8000-000000000096')
     OR (SELECT COUNT(*) FROM public.audit_logs
          WHERE entity_type='sales_returns' AND entity_id=v_anonymous_return
            AND action='SETTLE')<>1 THEN
    RAISE EXCEPTION 'Owner settlement failed to record one audited cash payout';
  END IF;
  SELECT id INTO v_journal FROM public.journal_entries
   WHERE store_id=v_store AND source_type='RETURN_SETTLEMENT' AND source_id=v_anonymous_return;
  IF v_journal IS NULL
     OR NOT EXISTS(SELECT 1 FROM public.general_ledger gl
        JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
        WHERE gl.journal_entry_id=v_journal AND gl.entry_type='DEBIT'
          AND coa.account_code='2110' AND gl.amount=25)
     OR NOT EXISTS(SELECT 1 FROM public.general_ledger gl
        JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
        WHERE gl.journal_entry_id=v_journal AND gl.entry_type='CREDIT'
          AND coa.account_code='1000' AND gl.amount=25)
     OR NOT EXISTS(SELECT 1 FROM public.journal_entries
        WHERE id=v_journal AND total_debit=25 AND total_credit=25) THEN
    RAISE EXCEPTION 'Owner settlement journal does not clear the liability to cash';
  END IF;

  v_result:=public.process_customer_return_settlement(
    v_store,'60000000-0000-4000-8000-000000000096',
    jsonb_build_object('return_id',v_anonymous_return)
  );
  IF (v_result->>'replayed')::BOOLEAN IS DISTINCT FROM TRUE
     OR (SELECT COUNT(*) FROM public.journal_entries
          WHERE store_id=v_store AND source_type='RETURN_SETTLEMENT'
            AND source_id=v_anonymous_return)<>1 THEN
    RAISE EXCEPTION 'Exact owner-settlement retry was not idempotent';
  END IF;
  v_failed:=FALSE;
  BEGIN
    PERFORM public.process_customer_return_settlement(
      v_store,'60000000-0000-4000-8000-000000000097',
      jsonb_build_object('return_id',v_anonymous_return)
    );
  EXCEPTION WHEN OTHERS THEN
    v_failed:=TRUE;
    v_error:=SQLERRM;
  END;
  IF NOT v_failed OR position('already been settled' IN COALESCE(v_error,''))=0 THEN
    RAISE EXCEPTION 'A second owner cash payout was not rejected: %',v_error;
  END IF;

  v_location:=gen_random_uuid()::TEXT;
  INSERT INTO public.locations(id,store_id,code,name,is_default,is_active)
  VALUES(v_location,v_store,'RET-TEST-LOCATION','Return Test Location',FALSE,TRUE);
  INSERT INTO public.stock(product_id,location_id,quantity,reserved_quantity)
  VALUES(v_product,v_location,5,0);
  PERFORM public.process_sale_invoice(
    v_store,'60000000-0000-4000-8000-000000000098',
    jsonb_build_object('id','80000000-0000-4000-8000-000000000093',
      'invoice_number','RET-SETTLE-LOCATION','customer_id',v_cash_customer,
      'location_id',v_location,'paid_amount',20,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object(
        'product_id',v_product,'quantity',1,'unit_id','pcs','unit_price',20)))
  );
  PERFORM public.process_sale_return(
    v_store,'60000000-0000-4000-8000-000000000099',
    jsonb_build_object('id',v_location_return,'invoice_id','80000000-0000-4000-8000-000000000093',
      'return_number','RET-SETTLE-LOCATION','refund_method','CREDIT',
      'location_id','main','return_condition','GOOD',
      'items',(SELECT jsonb_agg(jsonb_build_object('invoice_item_id',ii.id,
        'product_id',ii.product_id,'quantity',1,'unit_id',ii.quantity_unit_id))
        FROM public.invoice_items ii WHERE ii.invoice_id='80000000-0000-4000-8000-000000000093'))
  );
  IF NOT EXISTS(SELECT 1 FROM public.stock_movements
      WHERE reference_id=v_location_return AND reference_type='return'
        AND type='RETURN_IN' AND location_id=v_location)
     OR EXISTS(SELECT 1 FROM public.stock_movements
      WHERE reference_id=v_location_return AND reference_type='return'
        AND type='RETURN_IN' AND location_id<>v_location) THEN
    RAISE EXCEPTION 'Return stock was not restored to the original sale location';
  END IF;

  RAISE NOTICE 'PASS: debt-first cash refunds, anonymous return liability, owner-only one-time settlement, balanced journals and original sale location';
END
$return_settlement_regression$;
