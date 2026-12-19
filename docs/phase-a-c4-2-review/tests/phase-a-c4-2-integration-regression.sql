-- Phase A / C4.2 Phase 1 integration regression (disposable PostgreSQL only).
-- Proves the existing sale, payment, return and purchase-return paths still work
-- and integrate with versions and effective lines. Rolls back.
\set ON_ERROR_STOP on
BEGIN;

DO $c42_integration$
DECLARE
  v_store UUID := 'c4400000-0000-4000-8000-000000000001';
  v_owner UUID := 'c4400000-0000-4000-8000-000000000011';
  v_owner_auth UUID := 'c4400000-0000-4000-8000-000000000091';
  v_cust UUID := 'c4400000-0000-4000-8000-000000000071';
  v_p1 UUID := 'c4400000-0000-4000-8000-000000000021';
  v_p2 UUID := 'c4400000-0000-4000-8000-000000000022';
  v_loc TEXT;
  v_res JSONB;
  v_inv RECORD;
  v_num NUMERIC(18,4);
BEGIN
  INSERT INTO public.stores(id,name) VALUES (v_store,'C4.2 Integration Store');
  INSERT INTO public.users(id,auth_user_id,store_id,username,full_name,is_active) VALUES
    (v_owner,v_owner_auth,v_store,'c42i_owner','Owner',TRUE);
  INSERT INTO public.user_roles(user_id,role_id) VALUES (v_owner,'owner');
  PERFORM set_config('request.jwt.claim.sub',v_owner_auth::TEXT,TRUE);
  PERFORM set_config('request.jwt.claim.role','authenticated',TRUE);
  INSERT INTO public.products(id,store_id,name,primary_unit_id,cost_price,default_sale_price,is_active) VALUES
    (v_p1,v_store,'P1','pcs',5,10,TRUE),
    (v_p2,v_store,'P2','pcs',4,8,TRUE);
  SELECT id INTO v_loc FROM public.locations WHERE store_id=v_store AND code='main';
  INSERT INTO public.stock(product_id,location_id,quantity,reserved_quantity) VALUES
    (v_p1,v_loc,100,0),(v_p2,v_loc,100,0);
  INSERT INTO public.customers(id,store_id,code,name,is_active) VALUES
    (v_cust,v_store,'C1','Integration Customer',TRUE);

  -- I1: new sale sets versions and links the OUT movement.
  PERFORM public.process_sale_invoice(v_store,'c4400000-0000-4000-8000-000000010001',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000020001','invoice_number','INV-1',
      'customer_id',v_cust,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object('id','c4400000-0000-4000-8000-000000030001',
        'product_id',v_p1,'quantity',4,'unit_id','pcs','unit_price',10))));
  SELECT * INTO v_inv FROM public.invoices WHERE id='c4400000-0000-4000-8000-000000020001';
  IF v_inv.billing_version <> 1 OR v_inv.settlement_version <> 1 OR v_inv.total_amount <> 40 THEN
    RAISE EXCEPTION 'I1: sale versions/total wrong';
  END IF;
  IF (SELECT count(*) FROM public.stock_movements
       WHERE invoice_item_id='c4400000-0000-4000-8000-000000030001'
         AND correction_id IS NULL AND reversal_of_movement_id IS NULL AND type='OUT') <> 1 THEN
    RAISE EXCEPTION 'I1: sale stock movement not linked';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.journal_entries WHERE store_id=v_store AND source_type='SALE'
                  AND source_id='c4400000-0000-4000-8000-000000020001') THEN
    RAISE EXCEPTION 'I1: sale journal missing';
  END IF;

  -- I3: amendment then return reads the effective quantity and line total.
  PERFORM public.process_invoice_amendment(v_store,'c4400000-0000-4000-8000-000000010002',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000040001','invoice_id','c4400000-0000-4000-8000-000000020001',
      'expected_billing_version',1,'expected_settlement_version',1,'reason','INTEGRATION QTY CHANGE',
      'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_QTY',
        'invoice_item_id','c4400000-0000-4000-8000-000000030001','quantity',3))));
  v_res := public.process_sale_return(v_store,'c4400000-0000-4000-8000-000000010003',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000050001','invoice_id','c4400000-0000-4000-8000-000000020001',
      'return_number','RET-1','refund_method','CREDIT',
      'expected_billing_version',2,'expected_settlement_version',2,
      'items',jsonb_build_array(jsonb_build_object('invoice_item_id','c4400000-0000-4000-8000-000000030001',
        'product_id',v_p1,'quantity',2,'unit_id','pcs'))));
  IF (v_res->>'total_amount')::NUMERIC <> 20 THEN
    RAISE EXCEPTION 'I3: return must use effective line total (got %)', v_res->>'total_amount';
  END IF;
  IF (SELECT settlement_version FROM public.invoices WHERE id='c4400000-0000-4000-8000-000000020001') <> 3 THEN
    RAISE EXCEPTION 'I3: return must bump settlement_version (amendment 2 -> return 3)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.journal_entries je WHERE je.store_id=v_store AND je.source_type='RETURN'
                  AND je.source_id='c4400000-0000-4000-8000-000000050001') THEN
    RAISE EXCEPTION 'I3: return journal missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.general_ledger gl JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
                  JOIN public.journal_entries je ON je.id=gl.journal_entry_id
                 WHERE je.source_id='c4400000-0000-4000-8000-000000050001'
                   AND coa.account_code='4010' AND gl.entry_type='DEBIT' AND gl.amount=20) THEN
    RAISE EXCEPTION 'I3: return must debit 4010 20';
  END IF;
  -- Returning two more exceeds the effective quantity of three (2 already returned).
  BEGIN
    PERFORM public.process_sale_return(v_store,'c4400000-0000-4000-8000-000000010004',
      jsonb_build_object('id','c4400000-0000-4000-8000-000000050002','invoice_id','c4400000-0000-4000-8000-000000020001',
        'return_number','RET-2','refund_method','CREDIT',
        'expected_billing_version',2,'expected_settlement_version',3,
        'items',jsonb_build_array(jsonb_build_object('invoice_item_id','c4400000-0000-4000-8000-000000030001',
          'product_id',v_p1,'quantity',2,'unit_id','pcs'))));
    RAISE EXCEPTION 'I3b: return above effective quantity accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'Return quantity exceeds%' THEN RAISE; END IF;
  END;

  -- Return is refused on a cancelled invoice.
  PERFORM public.process_sale_invoice(v_store,'c4400000-0000-4000-8000-000000010005',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000020002','invoice_number','INV-2',
      'customer_id',v_cust,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object('id','c4400000-0000-4000-8000-000000030002',
        'product_id',v_p1,'quantity',1,'unit_id','pcs','unit_price',10))));
  PERFORM public.process_invoice_void(v_store,'c4400000-0000-4000-8000-000000010006',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000040002','invoice_id','c4400000-0000-4000-8000-000000020002',
      'expected_billing_version',1,'expected_settlement_version',1,'reason','INTEGRATION VOID'));
  BEGIN
    PERFORM public.process_sale_return(v_store,'c4400000-0000-4000-8000-000000010007',
      jsonb_build_object('id','c4400000-0000-4000-8000-000000050003','invoice_id','c4400000-0000-4000-8000-000000020002',
        'return_number','RET-3','refund_method','CREDIT',
        'items',jsonb_build_array(jsonb_build_object('invoice_item_id','c4400000-0000-4000-8000-000000030002',
          'product_id',v_p1,'quantity',1,'unit_id','pcs'))));
    RAISE EXCEPTION 'I3c: return on cancelled invoice accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'Original sale invoice not found%' THEN RAISE; END IF;
  END;

  -- I3d: a stale return after an amendment records INVOICE and writes nothing.
  PERFORM public.process_sale_invoice(v_store,'c4400000-0000-4000-8000-000000010017',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000020009','invoice_number','INV-9',
      'customer_id',v_cust,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object('id','c4400000-0000-4000-8000-000000030009',
        'product_id',v_p1,'quantity',2,'unit_id','pcs','unit_price',10))));
  PERFORM public.process_invoice_amendment(v_store,'c4400000-0000-4000-8000-000000010018',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000040003','invoice_id','c4400000-0000-4000-8000-000000020009',
      'expected_billing_version',1,'expected_settlement_version',1,'reason','INTEGRATION STALE RETURN',
      'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_QTY',
        'invoice_item_id','c4400000-0000-4000-8000-000000030009','quantity',1))));
  v_res := public.process_sale_return(v_store,'c4400000-0000-4000-8000-000000010019',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000050005','invoice_id','c4400000-0000-4000-8000-000000020009',
      'return_number','RET-5','refund_method','CREDIT',
      'expected_billing_version',1,'expected_settlement_version',1,
      'items',jsonb_build_array(jsonb_build_object('invoice_item_id','c4400000-0000-4000-8000-000000030009',
        'product_id',v_p1,'quantity',1,'unit_id','pcs'))));
  IF COALESCE((v_res->>'conflict')::BOOLEAN,FALSE) IS NOT TRUE
     OR (v_res->>'conflict_type') IS DISTINCT FROM 'INVOICE' THEN
    RAISE EXCEPTION 'I3d: stale return was not recorded as an INVOICE conflict: %', v_res;
  END IF;
  IF EXISTS (SELECT 1 FROM public.sales_returns WHERE id='c4400000-0000-4000-8000-000000050005')
     OR EXISTS (SELECT 1 FROM public.return_items WHERE return_id='c4400000-0000-4000-8000-000000050005')
     OR EXISTS (SELECT 1 FROM public.stock_movements WHERE reference_id='c4400000-0000-4000-8000-000000050005') THEN
    RAISE EXCEPTION 'I3d: stale return wrote a business row';
  END IF;
  SELECT * INTO v_inv FROM public.invoices WHERE id='c4400000-0000-4000-8000-000000020009';
  IF v_inv.billing_version <> 2 OR v_inv.settlement_version <> 2 THEN
    RAISE EXCEPTION 'I3d: stale return changed invoice versions';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sync_conflicts
                  WHERE operation_id='c4400000-0000-4000-8000-000000010019'
                    AND conflict_type='INVOICE' AND record_uuid='c4400000-0000-4000-8000-000000020009') THEN
    RAISE EXCEPTION 'I3d: stale return conflict was not stored';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sync_conflict_events e
                  JOIN public.sync_conflicts c ON c.id=e.conflict_id
                 WHERE c.operation_id='c4400000-0000-4000-8000-000000010019'
                   AND e.reason_code='INVOICE_BILLING_VERSION_CHANGED') THEN
    RAISE EXCEPTION 'I3d: stale return reason code wrong';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sync_conflicts
                  WHERE operation_id='c4400000-0000-4000-8000-000000010019'
                    AND local_record_json ? 'billing_version'
                    AND remote_record_json ? 'billing_version') THEN
    RAISE EXCEPTION 'I3d: conflict snapshots do not contain billing_version';
  END IF;
  -- The same operation replayed returns the stored conflict, not success.
  v_res := public.process_sale_return(v_store,'c4400000-0000-4000-8000-000000010019',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000050005','invoice_id','c4400000-0000-4000-8000-000000020009',
      'return_number','RET-5','refund_method','CREDIT',
      'expected_billing_version',1,'expected_settlement_version',1,
      'items',jsonb_build_array(jsonb_build_object('invoice_item_id','c4400000-0000-4000-8000-000000030009',
        'product_id',v_p1,'quantity',1,'unit_id','pcs'))));
  IF COALESCE((v_res->>'conflict')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_res->>'replayed')::BOOLEAN,FALSE) IS TRUE THEN
    RAISE EXCEPTION 'I3d: replayed stale return was not a conflict: %', v_res;
  END IF;
  IF (SELECT count(*) FROM public.sync_conflicts
       WHERE operation_id='c4400000-0000-4000-8000-000000010019') <> 1 THEN
    RAISE EXCEPTION 'I3d: replay stored a second conflict';
  END IF;
  -- A stale settlement_version alone does not block a correct return.
  v_res := public.process_sale_return(v_store,'c4400000-0000-4000-8000-000000010020',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000050006','invoice_id','c4400000-0000-4000-8000-000000020009',
      'return_number','RET-6','refund_method','CREDIT',
      'expected_billing_version',2,'expected_settlement_version',1,
      'items',jsonb_build_array(jsonb_build_object('invoice_item_id','c4400000-0000-4000-8000-000000030009',
        'product_id',v_p1,'quantity',1,'unit_id','pcs'))));
  IF COALESCE((v_res->>'conflict')::BOOLEAN,FALSE) IS TRUE THEN
    RAISE EXCEPTION 'I3e: stale settlement_version blocked a correct return: %', v_res;
  END IF;
  IF (SELECT total_amount FROM public.sales_returns WHERE id='c4400000-0000-4000-8000-000000050006') <> 10 THEN
    RAISE EXCEPTION 'I3e: return with stale settlement_version did not commit';
  END IF;

  -- I2: customer payment bumps settlement_version once per allocated invoice.
  PERFORM public.process_sale_invoice(v_store,'c4400000-0000-4000-8000-000000010008',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000020003','invoice_number','INV-3',
      'customer_id',v_cust,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object('id','c4400000-0000-4000-8000-000000030003',
        'product_id',v_p1,'quantity',1,'unit_id','pcs','unit_price',10))));
  PERFORM public.process_sale_invoice(v_store,'c4400000-0000-4000-8000-000000010009',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000020004','invoice_number','INV-4',
      'customer_id',v_cust,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object('id','c4400000-0000-4000-8000-000000030004',
        'product_id',v_p1,'quantity',1,'unit_id','pcs','unit_price',10))));
  v_res := public.process_customer_payment(v_store,'c4400000-0000-4000-8000-000000010010',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000060001','customer_id',v_cust,
      'amount',20,'payment_method','CASH',
      'allocations',jsonb_build_array(
        jsonb_build_object('invoice_id','c4400000-0000-4000-8000-000000020003','amount',10),
        jsonb_build_object('invoice_id','c4400000-0000-4000-8000-000000020004','amount',10))));
  IF (SELECT settlement_version FROM public.invoices WHERE id='c4400000-0000-4000-8000-000000020003') <> 2
     OR (SELECT settlement_version FROM public.invoices WHERE id='c4400000-0000-4000-8000-000000020004') <> 2 THEN
    RAISE EXCEPTION 'I2: payment did not bump settlement_version once per allocation';
  END IF;
  IF (SELECT paid_amount FROM public.invoices WHERE id='c4400000-0000-4000-8000-000000020003') <> 10 THEN
    RAISE EXCEPTION 'I2: payment allocation behavior changed';
  END IF;

  -- I4: existing return settlement and purchase return functions still exist.
  IF to_regprocedure('public.process_customer_return_settlement(uuid,uuid,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'I4: process_customer_return_settlement missing';
  END IF;
  IF to_regprocedure('public.process_purchase_return(uuid,uuid,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'I4: process_purchase_return missing';
  END IF;

  -- Anonymous owner-settlement return still credits 2110, not 2120.
  PERFORM public.process_sale_invoice(v_store,'c4400000-0000-4000-8000-000000010011',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000020005','invoice_number','INV-5',
      'payment_method','CASH','paid_amount','8',
      'items',jsonb_build_array(jsonb_build_object('id','c4400000-0000-4000-8000-000000030005',
        'product_id',v_p2,'quantity',1,'unit_id','pcs','unit_price',8))));
  v_res := public.process_sale_return(v_store,'c4400000-0000-4000-8000-000000010012',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000050004','invoice_id','c4400000-0000-4000-8000-000000020005',
      'return_number','RET-4','refund_method','OWNER_SETTLEMENT',
      'items',jsonb_build_array(jsonb_build_object('invoice_item_id','c4400000-0000-4000-8000-000000030005',
        'product_id',v_p2,'quantity',1,'unit_id','pcs'))));
  IF NOT EXISTS (SELECT 1 FROM public.general_ledger gl JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
                  JOIN public.journal_entries je ON je.id=gl.journal_entry_id
                 WHERE je.store_id=v_store AND je.source_type='RETURN'
                   AND je.source_id='c4400000-0000-4000-8000-000000050004'
                   AND coa.account_code='2110' AND gl.entry_type='CREDIT' AND gl.amount=8) THEN
    RAISE EXCEPTION 'I4: anonymous owner-settlement return no longer credits 2110';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.general_ledger gl JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
                  JOIN public.journal_entries je ON je.id=gl.journal_entry_id
                 WHERE je.source_id='c4400000-0000-4000-8000-000000050004'
                   AND coa.account_code='4010' AND gl.entry_type='DEBIT' AND gl.amount=8) THEN
    RAISE EXCEPTION 'I4: return no longer debits 4010';
  END IF;

  -- Postconditions: no cross-store journal sources, 2120 exists only once.
  IF (SELECT count(*) FROM public.chart_of_accounts WHERE store_id=v_store AND account_code='2120') <> 1 THEN
    RAISE EXCEPTION 'A1: 2120 account count is not one';
  END IF;
  SELECT COALESCE(SUM(allocated_amount),0) INTO v_num FROM public.payment_allocations
   WHERE invoice_id='c4400000-0000-4000-8000-000000020003';
  IF v_num <> 10 THEN RAISE EXCEPTION 'I2: allocation sum wrong'; END IF;

  -- A1: a fresh store gets 2120 as an empty account only. No obligation, no ledger.
  DECLARE
    v_store2 UUID := 'c4400000-0000-4000-8000-000000009001';
  BEGIN
    INSERT INTO public.stores(id,name) VALUES (v_store2,'C4.2 2120 Isolation Store');
    IF (SELECT count(*) FROM public.chart_of_accounts
         WHERE store_id=v_store2 AND account_code='2120' AND is_active) <> 1 THEN
      RAISE EXCEPTION 'A1: fresh store must have exactly one active 2120';
    END IF;
    IF EXISTS (SELECT 1 FROM public.invoice_refund_obligations WHERE store_id=v_store2) THEN
      RAISE EXCEPTION 'A1: 2120 creation must not create refund obligations';
    END IF;
    IF EXISTS (SELECT 1 FROM public.general_ledger gl JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
                WHERE gl.store_id=v_store2 AND coa.account_code='2120') THEN
      RAISE EXCEPTION 'A1: 2120 must have no ledger entries without a correction';
    END IF;
    -- Re-running the seed (as migration replay does) changes nothing.
    PERFORM public.seed_default_chart_of_accounts(v_store2);
    IF (SELECT count(*) FROM public.chart_of_accounts WHERE store_id=v_store2 AND account_code='2120') <> 1
       OR EXISTS (SELECT 1 FROM public.invoice_refund_obligations WHERE store_id=v_store2) THEN
      RAISE EXCEPTION 'A1: seed replay duplicated 2120 or created an obligation';
    END IF;
  END;

  -- I2b: payment replay does not bump settlement_version a second time.
  v_res := public.process_customer_payment(v_store,'c4400000-0000-4000-8000-000000010010',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000060001','customer_id',v_cust,
      'amount',20,'payment_method','CASH',
      'allocations',jsonb_build_array(
        jsonb_build_object('invoice_id','c4400000-0000-4000-8000-000000020003','amount',10),
        jsonb_build_object('invoice_id','c4400000-0000-4000-8000-000000020004','amount',10))));
  IF COALESCE((v_res->>'replayed')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'I2b: payment replay not reported';
  END IF;
  IF (SELECT settlement_version FROM public.invoices WHERE id='c4400000-0000-4000-8000-000000020003') <> 2
     OR (SELECT settlement_version FROM public.invoices WHERE id='c4400000-0000-4000-8000-000000020004') <> 2 THEN
    RAISE EXCEPTION 'I2b: replay bumped settlement_version again';
  END IF;

  -- I2c: a failed multi-allocation payment rolls back every version bump and row.
  PERFORM public.process_sale_invoice(v_store,'c4400000-0000-4000-8000-000000010013',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000020006','invoice_number','INV-6',
      'customer_id',v_cust,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object('id','c4400000-0000-4000-8000-000000030006',
        'product_id',v_p1,'quantity',1,'unit_id','pcs','unit_price',10))));
  PERFORM public.process_sale_invoice(v_store,'c4400000-0000-4000-8000-000000010014',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000020007','invoice_number','INV-7',
      'customer_id',v_cust,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object('id','c4400000-0000-4000-8000-000000030007',
        'product_id',v_p1,'quantity',1,'unit_id','pcs','unit_price',10))));
  BEGIN
    PERFORM public.process_customer_payment(v_store,'c4400000-0000-4000-8000-000000010015',
      jsonb_build_object('id','c4400000-0000-4000-8000-000000060002','customer_id',v_cust,
        'amount',30,'payment_method','CASH',
        'allocations',jsonb_build_array(
          jsonb_build_object('invoice_id','c4400000-0000-4000-8000-000000020006','amount',10),
          jsonb_build_object('invoice_id','c4400000-0000-4000-8000-000000020007','amount',20))));
    RAISE EXCEPTION 'I2c: over-allocated payment accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'Allocation exceeds invoice remaining amount%' THEN RAISE; END IF;
  END;
  IF (SELECT settlement_version FROM public.invoices WHERE id='c4400000-0000-4000-8000-000000020006') <> 1
     OR (SELECT settlement_version FROM public.invoices WHERE id='c4400000-0000-4000-8000-000000020007') <> 1 THEN
    RAISE EXCEPTION 'I2c: failed payment left a settlement_version bump';
  END IF;
  IF EXISTS (SELECT 1 FROM public.customer_payments WHERE id='c4400000-0000-4000-8000-000000060002')
     OR EXISTS (SELECT 1 FROM public.payment_allocations WHERE invoice_id IN
       ('c4400000-0000-4000-8000-000000020006','c4400000-0000-4000-8000-000000020007'))
     OR EXISTS (SELECT 1 FROM public.journal_entries WHERE source_type='PAYMENT'
                 AND source_id='c4400000-0000-4000-8000-000000060002') THEN
    RAISE EXCEPTION 'I2c: failed payment left partial rows';
  END IF;

  -- I2d: a caller-set GUC cannot inflate settlement_version on a new sale.
  PERFORM set_config('atack.c4_2_bump_settlement','on',TRUE);
  PERFORM public.process_sale_invoice(v_store,'c4400000-0000-4000-8000-000000010016',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000020008','invoice_number','INV-8',
      'customer_id',v_cust,'payment_method','CASH','paid_amount','10',
      'items',jsonb_build_array(jsonb_build_object('id','c4400000-0000-4000-8000-000000030008',
        'product_id',v_p1,'quantity',1,'unit_id','pcs','unit_price',10))));
  PERFORM set_config('atack.c4_2_bump_settlement','off',TRUE);
  IF (SELECT settlement_version FROM public.invoices WHERE id='c4400000-0000-4000-8000-000000020008') <> 1 THEN
    RAISE EXCEPTION 'I2d: session GUC changed settlement_version on a new sale';
  END IF;

  -- I2e: a second explicit allocation must fit the invoice credit that the
  -- first payment already reduced. Regression for the 40-then-30 ordering.
  PERFORM public.process_sale_invoice(v_store,'c4400000-0000-4000-8000-000000010021',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000020010','invoice_number','INV-10',
      'customer_id',v_cust,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object('id','c4400000-0000-4000-8000-000000030010',
        'product_id',v_p1,'quantity',10,'unit_id','pcs','unit_price',10))));
  PERFORM public.process_customer_payment(v_store,'c4400000-0000-4000-8000-000000010022',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000060007','customer_id',v_cust,
      'amount',40,'payment_method','CASH',
      'allocations',jsonb_build_array(
        jsonb_build_object('invoice_id','c4400000-0000-4000-8000-000000020010','amount',40))));
  PERFORM public.process_customer_payment(v_store,'c4400000-0000-4000-8000-000000010023',
    jsonb_build_object('id','c4400000-0000-4000-8000-000000060008','customer_id',v_cust,
      'amount',30,'payment_method','CASH',
      'allocations',jsonb_build_array(
        jsonb_build_object('invoice_id','c4400000-0000-4000-8000-000000020010','amount',30))));
  SELECT * INTO v_inv FROM public.invoices WHERE id='c4400000-0000-4000-8000-000000020010';
  IF v_inv.paid_amount <> 70 OR v_inv.remaining_amount <> 30 THEN
    RAISE EXCEPTION 'I2e: sequential allocations double-counted credit (paid %, remaining %)',
      v_inv.paid_amount,v_inv.remaining_amount;
  END IF;

  RAISE NOTICE 'C4.2 Phase 1 integration regression passed';
END
$c42_integration$;

ROLLBACK;
