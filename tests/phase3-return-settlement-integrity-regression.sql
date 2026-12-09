-- Exact 7 DZD return allocation, stock accounting and replay regression.
-- Uses isolated product/location fixtures; does not mutate the shared Phase 2 product.
DO $return_settlement_integrity_regression$
DECLARE
  v_store UUID := '10000000-0000-4000-8000-000000000001';
  v_auth UUID := '20000000-0000-4000-8000-000000000001';
  v_user UUID := '30000000-0000-4000-8000-000000000001';
  v_product UUID := gen_random_uuid();
  v_location TEXT := gen_random_uuid()::TEXT;
  v_device_result JSONB;
  v_device UUID;
  v_device_token TEXT;
  v_case RECORD;
  v_customer UUID;
  v_invoice UUID;
  v_invoice_item UUID;
  v_return UUID;
  v_sale_operation UUID;
  v_payment_operation UUID;
  v_return_operation UUID;
  v_sale_result JSONB;
  v_payment_result JSONB;
  v_return_result JSONB;
  v_replay_result JSONB;
  v_return_payload JSONB;
  v_stock NUMERIC(18,4);
  v_before_stock NUMERIC(18,4);
  v_expected_stock NUMERIC(18,4) := 10;
  v_debt NUMERIC(18,4);
  v_credit_balance NUMERIC(18,4);
  v_total NUMERIC(18,4);
  v_applied NUMERIC(18,4);
  v_credit NUMERIC(18,4);
  v_cash NUMERIC(18,4);
  v_settled NUMERIC(18,4);
  v_journal UUID;
  v_journal_count INTEGER;
  v_movement_count INTEGER;
  v_return_ledger_count INTEGER;
  v_return_ledger_amount NUMERIC(18,4);
  v_return_ledger_balance NUMERIC(18,4);
  v_debits NUMERIC(18,4);
  v_credits NUMERIC(18,4);
  v_expected_journal NUMERIC(18,4);
  v_account_4010 NUMERIC(18,4);
  v_account_1300 NUMERIC(18,4);
  v_account_2100 NUMERIC(18,4);
  v_account_1000 NUMERIC(18,4);
  v_account_2110 NUMERIC(18,4);
  v_account_1200 NUMERIC(18,4);
  v_account_5000 NUMERIC(18,4);
  v_out_count INTEGER;
  v_return_in_count INTEGER;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',v_auth::TEXT,TRUE);

  v_device_result:=public.register_sync_device(
    v_user,'Return allocation integrity regression','DESKTOP'
  );
  v_device:=(v_device_result->>'device_id')::UUID;
  v_device_token:=v_device_result->>'device_token';
  IF v_device IS NULL OR v_device_token IS NULL THEN
    RAISE EXCEPTION 'Could not register the regression device';
  END IF;

  INSERT INTO public.products(
    id,store_id,name,primary_unit_id,cost_price,default_sale_price,is_active
  )
  VALUES(
    v_product,v_store,'Return Allocation Integrity Test','pcs',4,7,TRUE
  );

  INSERT INTO public.locations(id,store_id,code,name,is_default,is_active)
  VALUES(
    v_location,v_store,
    'ret-int-'||substr(replace(v_product::TEXT,'-',''),1,12),
    'Return Allocation Integrity Location',FALSE,TRUE
  );

  INSERT INTO public.stock(product_id,location_id,quantity,reserved_quantity)
  VALUES(v_product,v_location,10,0);

  FOR v_case IN
    SELECT * FROM (VALUES
      ('CREDIT'::TEXT,'GOOD'::TEXT,TRUE),
      ('CASH'::TEXT,'GOOD'::TEXT,TRUE),
      ('CREDIT'::TEXT,'DEFECTIVE'::TEXT,TRUE),
      ('OWNER_SETTLEMENT'::TEXT,'DEFECTIVE'::TEXT,FALSE)
    ) AS cases(refund_method,return_condition,has_customer)
  LOOP
    v_customer:=NULL;
    v_invoice:=gen_random_uuid();
    v_return:=gen_random_uuid();
    v_sale_operation:=gen_random_uuid();
    v_payment_operation:=gen_random_uuid();
    v_return_operation:=gen_random_uuid();

    IF v_case.has_customer THEN
      v_customer:=gen_random_uuid();
      INSERT INTO public.customers(
        id,store_id,code,name,current_debt,credit_balance,is_active
      )
      VALUES(
        v_customer,v_store,
        'RETINT-'||substr(replace(v_customer::TEXT,'-',''),1,12),
        'Return Allocation Integrity Customer',0,0,TRUE
      );
    END IF;

    SELECT quantity INTO v_before_stock
      FROM public.stock WHERE product_id=v_product AND location_id=v_location;

    v_sale_result:=public.process_sale_invoice(
      v_store,v_sale_operation,
      jsonb_build_object(
        'id',v_invoice,
        'invoice_number','RETINT-'||substr(replace(v_invoice::TEXT,'-',''),1,16),
        'customer_id',v_customer,
        'location_id',v_location,
        'paid_amount',CASE WHEN v_case.has_customer THEN 0 ELSE 7 END,
        'payment_method','CASH',
        'items',jsonb_build_array(jsonb_build_object(
          'product_id',v_product,'quantity',1,'unit_id','pcs','unit_price',7
        ))
      )
    );
    IF (v_sale_result->>'success')::BOOLEAN IS DISTINCT FROM TRUE THEN
      RAISE EXCEPTION 'Sale setup failed for %/%: %',
        v_case.refund_method,v_case.return_condition,v_sale_result;
    END IF;

    -- Prove the invoice actually consumed the isolated location before any
    -- return assertion can pass.
    SELECT COUNT(*) INTO v_out_count
      FROM public.stock_movements
     WHERE reference_id=v_invoice AND reference_type='invoice'
       AND type='OUT' AND location_id=v_location
       AND quantity=1 AND total_value=4;
    IF v_out_count<>1 THEN
      RAISE EXCEPTION
        'Sale did not consume the dedicated location for invoice % (OUT rows=%)',
        v_invoice,v_out_count;
    END IF;

    SELECT id INTO v_invoice_item
      FROM public.invoice_items
     WHERE invoice_id=v_invoice AND product_id=v_product;
    IF v_invoice_item IS NULL THEN
      RAISE EXCEPTION 'Sale invoice item fixture missing for %',v_invoice;
    END IF;

    IF v_case.has_customer THEN
      v_payment_result:=public.process_customer_payment(
        v_store,v_payment_operation,
        jsonb_build_object(
          'id',gen_random_uuid(),
          'customer_id',v_customer,
          'amount',5,
          'payment_method','CASH'
        )
      );
      IF (v_payment_result->>'success')::BOOLEAN IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'Customer payment setup failed: %',v_payment_result;
      END IF;
      SELECT current_debt INTO v_debt
        FROM public.customers WHERE id=v_customer;
      IF v_debt IS DISTINCT FROM 2 THEN
        RAISE EXCEPTION 'Expected customer debt 2 before return, got %',v_debt;
      END IF;
    END IF;

    v_return_payload:=jsonb_build_object(
      'id',v_return,
      'invoice_id',v_invoice,
      'return_number','RETINT-'||substr(replace(v_return::TEXT,'-',''),1,16),
      'refund_method',v_case.refund_method,
      'return_condition',v_case.return_condition,
      'items',jsonb_build_array(jsonb_build_object(
        'invoice_item_id',v_invoice_item,
        'product_id',v_product,
        'quantity',1,
        'unit_id','pcs'
      ))
    );

    EXECUTE 'SET LOCAL ROLE authenticated';
    v_return_result:=public.process_sale_return(
      v_store,v_return_operation,v_return_payload,v_device,v_device_token
    );
    IF (v_return_result->>'success')::BOOLEAN IS DISTINCT FROM TRUE
       OR (v_return_result->>'replayed')::BOOLEAN IS DISTINCT FROM FALSE THEN
      RAISE EXCEPTION 'Return RPC failed for %/%: %',
        v_case.refund_method,v_case.return_condition,v_return_result;
    END IF;

    v_replay_result:=public.process_sale_return(
      v_store,v_return_operation,v_return_payload,v_device,v_device_token
    );
    EXECUTE 'RESET ROLE';

    IF (v_replay_result->>'replayed')::BOOLEAN IS DISTINCT FROM TRUE THEN
      RAISE EXCEPTION 'Return replay was not idempotent: %',v_replay_result;
    END IF;

    SELECT total_amount,applied_to_debt,customer_credit_created,
           cash_refunded,settled_amount
      INTO v_total,v_applied,v_credit,v_cash,v_settled
      FROM public.sales_returns WHERE id=v_return;
    IF v_total IS DISTINCT FROM 7 THEN
      RAISE EXCEPTION 'Return total expected 7, got %',v_total;
    END IF;

    IF v_case.refund_method='CREDIT' AND v_case.return_condition='GOOD' THEN
      IF v_applied IS DISTINCT FROM 2 OR v_credit IS DISTINCT FROM 5
         OR v_cash IS DISTINCT FROM 0 OR v_settled IS DISTINCT FROM 0 THEN
        RAISE EXCEPTION 'CREDIT/GOOD allocation mismatch: %, %, %, %',
          v_applied,v_credit,v_cash,v_settled;
      END IF;
    ELSIF v_case.refund_method='CASH' THEN
      IF v_applied IS DISTINCT FROM 2 OR v_credit IS DISTINCT FROM 0
         OR v_cash IS DISTINCT FROM 5 OR v_settled IS DISTINCT FROM 0 THEN
        RAISE EXCEPTION 'CASH/GOOD allocation mismatch: %, %, %, %',
          v_applied,v_credit,v_cash,v_settled;
      END IF;
    ELSIF v_case.refund_method='CREDIT' THEN
      IF v_applied IS DISTINCT FROM 2 OR v_credit IS DISTINCT FROM 5
         OR v_cash IS DISTINCT FROM 0 OR v_settled IS DISTINCT FROM 0 THEN
        RAISE EXCEPTION 'CREDIT/DEFECTIVE allocation mismatch: %, %, %, %',
          v_applied,v_credit,v_cash,v_settled;
      END IF;
    ELSE
      IF v_applied IS DISTINCT FROM 0 OR v_credit IS DISTINCT FROM 0
         OR v_cash IS DISTINCT FROM 0 OR v_settled IS DISTINCT FROM 0 THEN
        RAISE EXCEPTION 'Anonymous owner settlement must remain pending with zero allocations';
      END IF;
    END IF;

    SELECT quantity INTO v_stock
      FROM public.stock WHERE product_id=v_product AND location_id=v_location;
    SELECT COUNT(*) INTO v_return_in_count
      FROM public.stock_movements
     WHERE reference_id=v_return AND reference_type='return'
       AND type='RETURN_IN' AND location_id=v_location;

    IF v_case.return_condition = 'GOOD' THEN
      IF v_return_in_count <> 1 OR v_stock <> v_before_stock THEN
        RAISE EXCEPTION 'GOOD return must restore the sold unit (before %, after %, RETURN_IN rows %)',
          v_before_stock, v_stock, v_return_in_count;
      END IF;
    ELSE
      IF v_return_in_count <> 0 OR v_stock <> v_before_stock - 1 THEN
        RAISE EXCEPTION 'DEFECTIVE return must leave the unit deducted (before %, after %, RETURN_IN rows %)',
          v_before_stock, v_stock, v_return_in_count;
      END IF;
      v_expected_stock := v_expected_stock - 1;
    END IF;

    SELECT COUNT(*) INTO v_journal_count
      FROM public.journal_entries
     WHERE store_id=v_store AND source_type='RETURN' AND source_id=v_return;
    SELECT id INTO v_journal
      FROM public.journal_entries
     WHERE store_id=v_store AND source_type='RETURN' AND source_id=v_return;
    IF v_journal_count<>1 OR v_journal IS NULL THEN
      RAISE EXCEPTION 'Expected exactly one RETURN journal for %',v_return;
    END IF;

    SELECT COALESCE(SUM(amount) FILTER (WHERE entry_type='DEBIT'),0),
           COALESCE(SUM(amount) FILTER (WHERE entry_type='CREDIT'),0)
      INTO v_debits,v_credits
      FROM public.general_ledger WHERE journal_entry_id=v_journal;
    v_expected_journal:=CASE WHEN v_case.return_condition='GOOD' THEN 11 ELSE 7 END;
    IF v_debits IS DISTINCT FROM v_expected_journal
       OR v_credits IS DISTINCT FROM v_expected_journal
       OR NOT EXISTS(
         SELECT 1 FROM public.journal_entries
          WHERE id=v_journal AND total_debit=v_expected_journal
            AND total_credit=v_expected_journal
       ) THEN
      RAISE EXCEPTION 'RETURN journal/header mismatch: debit %, credit %, expected %',
        v_debits,v_credits,v_expected_journal;
    END IF;

    SELECT
      COALESCE(SUM(gl.amount) FILTER (WHERE coa.account_code='4010' AND gl.entry_type='DEBIT'),0),
      COALESCE(SUM(gl.amount) FILTER (WHERE coa.account_code='1300' AND gl.entry_type='CREDIT'),0),
      COALESCE(SUM(gl.amount) FILTER (WHERE coa.account_code='2100' AND gl.entry_type='CREDIT'),0),
      COALESCE(SUM(gl.amount) FILTER (WHERE coa.account_code='1000' AND gl.entry_type='CREDIT'),0),
      COALESCE(SUM(gl.amount) FILTER (WHERE coa.account_code='2110' AND gl.entry_type='CREDIT'),0),
      COALESCE(SUM(gl.amount) FILTER (WHERE coa.account_code='1200' AND gl.entry_type='DEBIT'),0),
      COALESCE(SUM(gl.amount) FILTER (WHERE coa.account_code='5000' AND gl.entry_type='CREDIT'),0)
      INTO v_account_4010,v_account_1300,v_account_2100,v_account_1000,
           v_account_2110,v_account_1200,v_account_5000
      FROM public.general_ledger gl
      JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
     WHERE gl.journal_entry_id=v_journal;

    IF v_account_4010 IS DISTINCT FROM 7 THEN
      RAISE EXCEPTION 'RETURN account 4010 debit expected 7, got %',v_account_4010;
    END IF;

    IF v_case.refund_method='CREDIT' THEN
      IF v_account_1300 IS DISTINCT FROM 2 OR v_account_2100 IS DISTINCT FROM 5
         OR v_account_1000 IS DISTINCT FROM 0 OR v_account_2110 IS DISTINCT FROM 0 THEN
        RAISE EXCEPTION 'CREDIT settlement GL legs mismatch';
      END IF;
    ELSIF v_case.refund_method='CASH' THEN
      IF v_account_1300 IS DISTINCT FROM 2 OR v_account_1000 IS DISTINCT FROM 5
         OR v_account_2100 IS DISTINCT FROM 0 OR v_account_2110 IS DISTINCT FROM 0 THEN
        RAISE EXCEPTION 'CASH settlement GL legs mismatch';
      END IF;
    ELSE
      IF v_account_2110 IS DISTINCT FROM 7 OR v_account_1300<>0
         OR v_account_2100<>0 OR v_account_1000<>0 THEN
        RAISE EXCEPTION 'OWNER_SETTLEMENT liability GL leg mismatch';
      END IF;
    END IF;

    IF v_case.return_condition='GOOD' THEN
      IF v_account_1200 IS DISTINCT FROM 4 OR v_account_5000 IS DISTINCT FROM 4 THEN
        RAISE EXCEPTION 'GOOD return must debit 1200 and credit 5000 by cost 4';
      END IF;
    ELSE
      IF v_account_1200<>0 OR v_account_5000<>0 THEN
        RAISE EXCEPTION 'DEFECTIVE return must not post inventory/COGS legs';
      END IF;
    END IF;

    IF v_case.has_customer THEN
      SELECT current_debt,credit_balance INTO v_debt,v_credit_balance
        FROM public.customers WHERE id=v_customer;
      IF v_debt IS DISTINCT FROM 0 THEN
        RAISE EXCEPTION 'Customer debt should be cleared, got %',v_debt;
      END IF;
      IF (v_case.refund_method='CREDIT' AND v_credit_balance IS DISTINCT FROM 5)
         OR (v_case.refund_method='CASH' AND v_credit_balance IS DISTINCT FROM 0) THEN
        RAISE EXCEPTION 'Customer credit balance mismatch: %',v_credit_balance;
      END IF;
      SELECT COUNT(*),COALESCE(SUM(amount),0),COALESCE(MAX(balance),0)
        INTO v_return_ledger_count,v_return_ledger_amount,v_return_ledger_balance
        FROM public.customer_ledgers
       WHERE customer_id=v_customer AND type='RETURN' AND reference_id=v_return;
      IF v_return_ledger_count<>1 OR v_return_ledger_amount IS DISTINCT FROM -7
         OR v_return_ledger_balance IS DISTINCT FROM
              (CASE WHEN v_case.refund_method='CREDIT' THEN -5 ELSE 0 END) THEN
        RAISE EXCEPTION 'Customer RETURN ledger mismatch: count %, amount %, balance %',
          v_return_ledger_count,v_return_ledger_amount,v_return_ledger_balance;
      END IF;
    ELSE
      IF EXISTS(SELECT 1 FROM public.customer_ledgers
                 WHERE type='RETURN' AND reference_id=v_return) THEN
        RAISE EXCEPTION 'Anonymous owner return must not create a customer ledger row';
      END IF;
    END IF;

    -- Exact retry must not add journals, movements or customer ledger rows.
    SELECT COUNT(*) INTO v_journal_count
      FROM public.journal_entries
     WHERE store_id=v_store AND source_type='RETURN' AND source_id=v_return;
    SELECT COUNT(*) INTO v_movement_count
      FROM public.stock_movements
     WHERE reference_id=v_return AND reference_type='return';
    SELECT COUNT(*) INTO v_return_ledger_count
      FROM public.customer_ledgers
     WHERE type='RETURN' AND reference_id=v_return;
    IF v_journal_count<>1
       OR v_movement_count<>(CASE WHEN v_case.return_condition='GOOD' THEN 1 ELSE 0 END)
       OR v_return_ledger_count<>(CASE WHEN v_case.has_customer THEN 1 ELSE 0 END) THEN
      RAISE EXCEPTION 'Replay created duplicate journal, stock movement or customer ledger rows';
    END IF;
  END LOOP;

  SELECT quantity INTO v_stock
    FROM public.stock WHERE product_id=v_product AND location_id=v_location;
  IF v_stock <> v_expected_stock THEN
    RAISE EXCEPTION 'Cumulative stock mismatch: expected %, got %',
      v_expected_stock, v_stock;
  END IF;

  RAISE NOTICE 'PASS: exact return allocations, relative and cumulative stock, stock routing, inventory legs, owner liability and replay';
END;
$return_settlement_integrity_regression$;
