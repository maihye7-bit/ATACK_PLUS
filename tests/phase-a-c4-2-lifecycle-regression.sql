-- Phase A / C4.2 Phase 1 lifecycle regression (disposable PostgreSQL only).
-- Covers: preflight classification, stock links, invoice versions, void,
-- amendment, settlement reversal, permissions, replay and rollback.
-- Runs in one transaction and rolls back.
\set ON_ERROR_STOP on
BEGIN;

DO $c42_lifecycle$
DECLARE
  v_store UUID := 'c4300000-0000-4000-8000-000000000001';
  v_owner UUID := 'c4300000-0000-4000-8000-000000000011';
  v_owner_auth UUID := 'c4300000-0000-4000-8000-000000000091';
  v_seller UUID := 'c4300000-0000-4000-8000-000000000012';
  v_seller_auth UUID := 'c4300000-0000-4000-8000-000000000092';
  v_c1 UUID := 'c4300000-0000-4000-8000-000000000071';
  v_c2 UUID := 'c4300000-0000-4000-8000-000000000072';
  v_p1 UUID := 'c4300000-0000-4000-8000-000000000021';
  v_p2 UUID := 'c4300000-0000-4000-8000-000000000022';
  v_loc TEXT;
  v_stock NUMERIC(18,4);
  v_res JSONB; v_res2 JSONB;
  v_inv RECORD; v_cust RECORD; v_item RECORD; v_rev RECORD;
  v_n INTEGER; v_txt TEXT; v_num NUMERIC(18,4);
  v_sqlstate TEXT; v_msg TEXT;
  i INTEGER;
  v_inv_ids UUID[] := ARRAY[]::UUID[];
  v_item_ids UUID[] := ARRAY[]::UUID[];
  v_ops UUID[] := ARRAY[]::UUID[];
  v_corrs UUID[] := ARRAY[]::UUID[];
  v_added_item UUID;
  v_alloc_id UUID;
BEGIN
  INSERT INTO public.stores(id,name) VALUES (v_store,'C4.2 Lifecycle Store');
  INSERT INTO public.users(id,auth_user_id,store_id,username,full_name,is_active) VALUES
    (v_owner,v_owner_auth,v_store,'c42_owner','Owner',TRUE),
    (v_seller,v_seller_auth,v_store,'c42_seller','Seller',TRUE);
  INSERT INTO public.user_roles(user_id,role_id) VALUES (v_owner,'owner'),(v_seller,'cashier');
  PERFORM set_config('request.jwt.claim.sub',v_owner_auth::TEXT,TRUE);
  PERFORM set_config('request.jwt.claim.role','authenticated',TRUE);
  INSERT INTO public.products(id,store_id,name,primary_unit_id,cost_price,default_sale_price,is_active) VALUES
    (v_p1,v_store,'P1','pcs',5,10,TRUE),
    (v_p2,v_store,'P2','pcs',4,8,TRUE);
  SELECT id INTO v_loc FROM public.locations WHERE store_id=v_store AND code='main';
  INSERT INTO public.stock(product_id,location_id,quantity,reserved_quantity) VALUES
    (v_p1,v_loc,100,0),(v_p2,v_loc,100,0);
  INSERT INTO public.customers(id,store_id,code,name,is_active) VALUES
    (v_c1,v_store,'C1','Customer One',TRUE),
    (v_c2,v_store,'C2','Customer Two',TRUE);

  -- =======================================================================
  -- Sale, stock link, versions; then void unpaid (L1, I1)
  -- =======================================================================
  v_res := public.process_sale_invoice(v_store, 'c4300000-0000-4000-8000-000000010001',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000020001','invoice_number','INV-1',
      'customer_id',v_c1,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object('id','c4300000-0000-4000-8000-000000030001',
        'product_id',v_p1,'quantity',2,'unit_id','pcs','unit_price',10))));
  SELECT * INTO v_inv FROM public.invoices WHERE id='c4300000-0000-4000-8000-000000020001';
  IF v_inv.total_amount <> 20 OR v_inv.billing_version <> 1 OR v_inv.settlement_version <> 1 THEN
    RAISE EXCEPTION 'I1: new sale invoice values wrong';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.stock_movements
                  WHERE invoice_item_id='c4300000-0000-4000-8000-000000030001'
                    AND correction_id IS NULL AND reversal_of_movement_id IS NULL
                    AND type='OUT' AND quantity=2) THEN
    RAISE EXCEPTION 'I1: new sale movement is not linked to its invoice item';
  END IF;

  v_res := public.process_invoice_void(v_store, 'c4300000-0000-4000-8000-000000010002',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000040001',
      'invoice_id','c4300000-0000-4000-8000-000000020001',
      'expected_billing_version',1,'expected_settlement_version',1,'reason','L1 VOID TEST'));
  IF (v_res->>'status') <> 'CANCELLED' OR (v_res->>'billing_version')::INT <> 2
     OR (v_res->>'settlement_version')::INT <> 2 THEN
    RAISE EXCEPTION 'L1: void result wrong: %', v_res;
  END IF;
  SELECT * INTO v_inv FROM public.invoices WHERE id='c4300000-0000-4000-8000-000000020001';
  IF v_inv.status <> 'CANCELLED' OR v_inv.paid_amount <> 0 OR v_inv.remaining_amount <> 0 THEN
    RAISE EXCEPTION 'L1: invoice rows wrong after void';
  END IF;
  SELECT quantity INTO v_stock FROM public.stock WHERE product_id=v_p1 AND location_id=v_loc;
  IF v_stock <> 100 THEN
    RAISE EXCEPTION 'L1: stock did not return to original (got %)', v_stock;
  END IF;
  IF (SELECT count(*) FROM public.stock_movements
       WHERE invoice_item_id='c4300000-0000-4000-8000-000000030001' AND type='RETURN_IN'
         AND reversal_of_movement_id IS NOT NULL AND correction_id='c4300000-0000-4000-8000-000000040001') <> 1 THEN
    RAISE EXCEPTION 'L1: reversal movement missing';
  END IF;
  IF (SELECT count(*) FROM public.stock_movements
       WHERE invoice_item_id='c4300000-0000-4000-8000-000000030001' AND type='RETURN_IN') <> 1 THEN
    RAISE EXCEPTION 'L10: more than one reversal movement exists';
  END IF;
  SELECT row_to_json(je)::jsonb INTO v_res FROM (
    SELECT je.source_type,je.total_debit,je.total_credit,je.reverses_journal_entry_id,
           (SELECT je2.id FROM public.journal_entries je2 WHERE je2.store_id=v_store AND je2.source_type='SALE'
              AND je2.source_id='c4300000-0000-4000-8000-000000020001') AS sale_id
      FROM public.journal_entries je WHERE je.store_id=v_store AND je.source_type='INVOICE_VOID'
       AND je.source_id='c4300000-0000-4000-8000-000000040001') je;
  IF v_res->>'total_debit' <> v_res->>'total_credit' OR v_res->>'reverses_journal_entry_id' IS DISTINCT FROM v_res->>'sale_id' THEN
    RAISE EXCEPTION 'L1: void journal wrong: %', v_res;
  END IF;
  -- 4000 debit 20, 1200 debit 10, 1300 credit 20, 5000 credit 10
  IF (SELECT COALESCE(SUM(amount),0) FROM public.general_ledger gl
        JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
        JOIN public.journal_entries je ON je.id=gl.journal_entry_id
       WHERE je.source_type='INVOICE_VOID' AND je.source_id='c4300000-0000-4000-8000-000000040001'
         AND coa.account_code='4000' AND gl.entry_type='DEBIT') <> 20 THEN
    RAISE EXCEPTION 'A3: void must debit 4000, not 4010';
  END IF;
  IF EXISTS (SELECT 1 FROM public.general_ledger gl
        JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
        JOIN public.journal_entries je ON je.id=gl.journal_entry_id
       WHERE je.source_type='INVOICE_VOID' AND je.source_id='c4300000-0000-4000-8000-000000040001'
         AND coa.account_code='4010') THEN
    RAISE EXCEPTION 'L17: void must not post to 4010';
  END IF;

  -- Replay same operation and payload returns replayed without a second effect.
  v_res2 := public.process_invoice_void(v_store, 'c4300000-0000-4000-8000-000000010002',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000040001',
      'invoice_id','c4300000-0000-4000-8000-000000020001',
      'expected_billing_version',1,'expected_settlement_version',1,'reason','L1 VOID TEST'));
  IF COALESCE((v_res2->>'replayed')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'L12: replay not detected: %', v_res2;
  END IF;
  IF (SELECT count(*) FROM public.journal_entries WHERE source_type='INVOICE_VOID'
       AND source_id='c4300000-0000-4000-8000-000000040001') <> 1 THEN
    RAISE EXCEPTION 'L12: replay created another journal';
  END IF;
  -- Same operation id, different payload -> idempotency violation.
  BEGIN
    PERFORM public.process_invoice_void(v_store, 'c4300000-0000-4000-8000-000000010002',
      jsonb_build_object('id','c4300000-0000-4000-8000-000000040001',
        'invoice_id','c4300000-0000-4000-8000-000000020001',
        'expected_billing_version',1,'expected_settlement_version',1,'reason','A DIFFERENT REASON'));
    RAISE EXCEPTION 'L13: expected idempotency violation';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;

  -- Void again with a new operation -> INVOICE_ALREADY_CANCELLED.
  BEGIN
    PERFORM public.process_invoice_void(v_store, 'c4300000-0000-4000-8000-000000010003',
      jsonb_build_object('id','c4300000-0000-4000-8000-000000040002',
        'invoice_id','c4300000-0000-4000-8000-000000020001',
        'expected_billing_version',2,'expected_settlement_version',2,'reason','SECOND VOID TRY'));
    RAISE EXCEPTION 'L3: expected INVOICE_ALREADY_CANCELLED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'INVOICE_ALREADY_CANCELLED%' THEN RAISE; END IF;
  END;

  -- =======================================================================
  -- Paid invoice, void with CREDIT, then another with REFUND (L2)
  -- =======================================================================
  PERFORM public.process_sale_invoice(v_store,'c4300000-0000-4000-8000-000000010004',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000020002','invoice_number','INV-2',
      'customer_id',v_c1,'payment_method','CASH','paid_amount','20',
      'items',jsonb_build_array(jsonb_build_object('id','c4300000-0000-4000-8000-000000030002',
        'product_id',v_p1,'quantity',2,'unit_id','pcs','unit_price',10))));
  SELECT * INTO v_inv FROM public.invoices WHERE id='c4300000-0000-4000-8000-000000020002';
  IF v_inv.status <> 'PAID' OR v_inv.settlement_version <> 1 THEN
    RAISE EXCEPTION 'I1b: paid sale wrong: %', row_to_json(v_inv);
  END IF;
  SELECT credit_balance INTO v_num FROM public.customers WHERE id=v_c1;
  v_res := public.process_invoice_void(v_store,'c4300000-0000-4000-8000-000000010005',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000040003',
      'invoice_id','c4300000-0000-4000-8000-000000020002',
      'expected_billing_version',1,'expected_settlement_version',1,
      'reason','L2 CREDIT VOID','settlement_target','CREDIT'));
  IF (v_res->>'credit_amount')::NUMERIC <> 20 THEN RAISE EXCEPTION 'L2: credit amount wrong'; END IF;
  SELECT * INTO v_cust FROM public.customers WHERE id=v_c1;
  IF v_cust.credit_balance <> v_num + 20 THEN RAISE EXCEPTION 'L2: credit_balance not increased'; END IF;
  IF (SELECT count(*) FROM public.invoice_refund_obligations WHERE invoice_id='c4300000-0000-4000-8000-000000020002') <> 0 THEN
    RAISE EXCEPTION 'L2: CREDIT void must not create a refund obligation';
  END IF;
  IF (SELECT count(*) FROM public.invoice_settlement_reversal_lines WHERE invoice_id='c4300000-0000-4000-8000-000000020002') <> 1 THEN
    RAISE EXCEPTION 'L2: allocation reversal line missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.journal_entries WHERE store_id=v_store AND source_type='INVOICE_VOID'
                  AND source_id='c4300000-0000-4000-8000-000000040003') THEN
    RAISE EXCEPTION 'L2: void journal missing';
  END IF;

  PERFORM public.process_sale_invoice(v_store,'c4300000-0000-4000-8000-000000010006',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000020003','invoice_number','INV-3',
      'customer_id',v_c1,'payment_method','CASH','paid_amount','12',
      'items',jsonb_build_array(jsonb_build_object('id','c4300000-0000-4000-8000-000000030003',
        'product_id',v_p1,'quantity',2,'unit_id','pcs','unit_price',10))));
  SELECT current_debt INTO v_num FROM public.customers WHERE id=v_c1;
  v_res := public.process_invoice_void(v_store,'c4300000-0000-4000-8000-000000010007',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000040004',
      'invoice_id','c4300000-0000-4000-8000-000000020003',
      'expected_billing_version',1,'expected_settlement_version',1,
      'reason','L2 REFUND VOID','settlement_target','REFUND'));
  IF (v_res->>'refund_amount')::NUMERIC <> 12 THEN RAISE EXCEPTION 'L2: refund amount wrong'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.invoice_refund_obligations
                  WHERE correction_id='c4300000-0000-4000-8000-000000040004'
                    AND amount=12 AND status='OPEN') THEN
    RAISE EXCEPTION 'L2: refund obligation not created';
  END IF;
  SELECT * INTO v_cust FROM public.customers WHERE id=v_c1;
  IF v_cust.current_debt <> v_num - 8 THEN RAISE EXCEPTION 'L2: refund void did not clear remaining debt'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.chart_of_accounts WHERE store_id=v_store AND account_code='2120' AND is_active) THEN
    RAISE EXCEPTION 'A1: 2120 account missing';
  END IF;
  IF (SELECT count(*) FROM public.chart_of_accounts WHERE store_id=v_store AND account_code='2120') <> 1 THEN
    RAISE EXCEPTION 'A1: duplicate 2120 account';
  END IF;

  -- Void paid invoice without target -> SETTLEMENT_TARGET_REQUIRED, no writes.
  PERFORM public.process_sale_invoice(v_store,'c4300000-0000-4000-8000-000000010008',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000020004','invoice_number','INV-4',
      'customer_id',v_c1,'payment_method','CASH','paid_amount','10',
      'items',jsonb_build_array(jsonb_build_object('id','c4300000-0000-4000-8000-000000030004',
        'product_id',v_p1,'quantity',1,'unit_id','pcs','unit_price',10))));
  BEGIN
    PERFORM public.process_invoice_void(v_store,'c4300000-0000-4000-8000-000000010009',
      jsonb_build_object('id','c4300000-0000-4000-8000-000000040005',
        'invoice_id','c4300000-0000-4000-8000-000000020004',
        'expected_billing_version',1,'expected_settlement_version',1,'reason','MISSING TARGET'));
    RAISE EXCEPTION 'L2b: expected SETTLEMENT_TARGET_REQUIRED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'SETTLEMENT_TARGET_REQUIRED%' THEN RAISE; END IF;
  END;
  IF (SELECT status FROM public.invoices WHERE id='c4300000-0000-4000-8000-000000020004') <> 'PAID' THEN
    RAISE EXCEPTION 'L2b: failed void changed invoice';
  END IF;

  -- =======================================================================
  -- Return blocks void; return uses effective lines; return journal stays 4010 (L3, I3, L17)
  -- =======================================================================
  v_res := public.process_sale_return(v_store,'c4300000-0000-4000-8000-000000010010',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000050001','invoice_id','c4300000-0000-4000-8000-000000020004',
      'return_number','RET-1','refund_method','CREDIT',
      'items',jsonb_build_array(jsonb_build_object('invoice_item_id','c4300000-0000-4000-8000-000000030004',
        'product_id',v_p1,'quantity',1,'unit_id','pcs'))));
  IF NOT EXISTS (SELECT 1 FROM public.sales_returns WHERE id='c4300000-0000-4000-8000-000000050001' AND total_amount=10) THEN
    RAISE EXCEPTION 'I3: return failed or wrong amount: %', v_res;
  END IF;
  IF (SELECT settlement_version FROM public.invoices WHERE id='c4300000-0000-4000-8000-000000020004') <> 2 THEN
    RAISE EXCEPTION 'I3: return did not bump settlement_version';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.journal_entries WHERE store_id=v_store AND source_type='RETURN'
                  AND source_id='c4300000-0000-4000-8000-000000050001') THEN
    RAISE EXCEPTION 'I3: return journal missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.general_ledger gl JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
                  JOIN public.journal_entries je ON je.id=gl.journal_entry_id
                 WHERE je.source_type='RETURN' AND je.source_id='c4300000-0000-4000-8000-000000050001'
                   AND coa.account_code='4010' AND gl.entry_type='DEBIT') THEN
    RAISE EXCEPTION 'L17: return must debit 4010';
  END IF;
  BEGIN
    PERFORM public.process_invoice_void(v_store,'c4300000-0000-4000-8000-000000010011',
      jsonb_build_object('id','c4300000-0000-4000-8000-000000040006',
        'invoice_id','c4300000-0000-4000-8000-000000020004',
        'expected_billing_version',1,'expected_settlement_version',2,
        'reason','VOID WITH RETURN','settlement_target','CREDIT'));
    RAISE EXCEPTION 'L3: expected INVOICE_HAS_RETURN';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'INVOICE_HAS_RETURN%' THEN RAISE; END IF;
  END;

  -- =======================================================================
  -- Amendment: qty decrease, price change, add, remove added, errors (L4-L7, L10)
  -- =======================================================================
  PERFORM public.process_sale_invoice(v_store,'c4300000-0000-4000-8000-000000010012',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000020005','invoice_number','INV-5',
      'customer_id',v_c2,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object('id','c4300000-0000-4000-8000-000000030005',
        'product_id',v_p1,'quantity',4,'unit_id','pcs','unit_price',10))));
  -- amq: 4 -> 3
  v_res := public.process_invoice_amendment(v_store,'c4300000-0000-4000-8000-000000010013',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000040007','invoice_id','c4300000-0000-4000-8000-000000020005',
      'expected_billing_version',1,'expected_settlement_version',1,'reason','L4 QTY DECREASE',
      'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_QTY',
        'invoice_item_id','c4300000-0000-4000-8000-000000030005','quantity',3))));
  IF (v_res->>'total_amount')::NUMERIC <> 30 OR (v_res->>'billing_version')::INT <> 2
     OR (v_res->>'settlement_version')::INT <> 2 THEN
    RAISE EXCEPTION 'L4: amendment qty result wrong: %', v_res;
  END IF;
  IF (SELECT quantity FROM public.v_invoice_effective_lines
       WHERE invoice_item_id='c4300000-0000-4000-8000-000000030005') <> 3 THEN
    RAISE EXCEPTION 'L4: effective quantity not updated';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.stock_movements
                  WHERE invoice_item_id='c4300000-0000-4000-8000-000000030005'
                    AND correction_id='c4300000-0000-4000-8000-000000040007'
                    AND type='RETURN_IN' AND quantity=1 AND reversal_of_movement_id IS NOT NULL) THEN
    RAISE EXCEPTION 'L4: amendment stock reversal wrong';
  END IF;
  -- amp: price 10 -> 9
  v_res := public.process_invoice_amendment(v_store,'c4300000-0000-4000-8000-000000010014',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000040008','invoice_id','c4300000-0000-4000-8000-000000020005',
      'expected_billing_version',2,'expected_settlement_version',2,'reason','L5 PRICE CHANGE',
      'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_PRICE',
        'invoice_item_id','c4300000-0000-4000-8000-000000030005','unit_price',9))));
  IF (v_res->>'total_amount')::NUMERIC <> 27 THEN RAISE EXCEPTION 'L5: price amendment total wrong'; END IF;
  IF (SELECT count(*) FROM public.stock_movements WHERE correction_id='c4300000-0000-4000-8000-000000040008') <> 0 THEN
    RAISE EXCEPTION 'L5: price amendment created stock movement';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.journal_entries je WHERE je.store_id=v_store AND je.source_type='INVOICE_AMENDMENT'
                  AND je.source_id='c4300000-0000-4000-8000-000000040008') THEN
    RAISE EXCEPTION 'L5: amendment journal missing';
  END IF;
  IF EXISTS (SELECT 1 FROM public.general_ledger gl JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
              JOIN public.journal_entries je ON je.id=gl.journal_entry_id
             WHERE je.source_id='c4300000-0000-4000-8000-000000040008' AND coa.account_code='4010') THEN
    RAISE EXCEPTION 'L5: amendment must not use 4010';
  END IF;
  -- amd: discount 0 -> 2
  v_res := public.process_invoice_amendment(v_store,'c4300000-0000-4000-8000-000000010015',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000040009','invoice_id','c4300000-0000-4000-8000-000000020005',
      'expected_billing_version',3,'expected_settlement_version',3,'reason','L5 DISCOUNT CHANGE',
      'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_DISCOUNT',
        'invoice_item_id','c4300000-0000-4000-8000-000000030005','discount_amount',2))));
  IF (v_res->>'total_amount')::NUMERIC <> 25 OR (v_res->>'discount_total')::NUMERIC <> 2 THEN
    RAISE EXCEPTION 'L5: discount amendment wrong: %', v_res;
  END IF;
  -- ama: add P2 qty 1 price 8
  v_res := public.process_invoice_amendment(v_store,'c4300000-0000-4000-8000-000000010016',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000040010','invoice_id','c4300000-0000-4000-8000-000000020005',
      'expected_billing_version',4,'expected_settlement_version',4,'reason','L6 ADD LINE',
      'lines',jsonb_build_array(jsonb_build_object('action','ADD','product_id',v_p2,
        'quantity',1,'unit_id','pcs','unit_price',8))));
  IF (v_res->>'total_amount')::NUMERIC <> 33 THEN RAISE EXCEPTION 'L6: add amendment total wrong: %', v_res; END IF;
  IF (SELECT count(*) FROM public.invoice_items WHERE invoice_id='c4300000-0000-4000-8000-000000020005') <> 2 THEN
    RAISE EXCEPTION 'L6: added line not stored as a new row';
  END IF;
  IF (SELECT count(*) FROM public.invoice_items WHERE id='c4300000-0000-4000-8000-000000030005'
       AND created_by_correction_id IS NULL AND quantity=4) <> 1 THEN
    RAISE EXCEPTION 'L6: original invoice item row was modified';
  END IF;
  SELECT id INTO v_added_item FROM public.invoice_items
   WHERE invoice_id='c4300000-0000-4000-8000-000000020005' AND product_id=v_p2;
  IF NOT EXISTS (SELECT 1 FROM public.stock_movements WHERE invoice_item_id=v_added_item
                  AND correction_id='c4300000-0000-4000-8000-000000040010' AND type='OUT' AND quantity=1) THEN
    RAISE EXCEPTION 'L6: added line has no OUT movement';
  END IF;
  -- amr: remove added line
  v_res := public.process_invoice_amendment(v_store,'c4300000-0000-4000-8000-000000010017',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000040011','invoice_id','c4300000-0000-4000-8000-000000020005',
      'expected_billing_version',5,'expected_settlement_version',5,'reason','L6 REMOVE LINE',
      'lines',jsonb_build_array(jsonb_build_object('action','REMOVE','invoice_item_id',v_added_item))));
  IF (v_res->>'total_amount')::NUMERIC <> 25 THEN RAISE EXCEPTION 'L6: remove total wrong: %', v_res; END IF;
  IF EXISTS (SELECT 1 FROM public.v_invoice_effective_lines WHERE invoice_item_id=v_added_item) THEN
    RAISE EXCEPTION 'L6: removed line still effective';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.stock_movements WHERE invoice_item_id=v_added_item
                  AND correction_id='c4300000-0000-4000-8000-000000040011' AND type='RETURN_IN' AND quantity=1) THEN
    RAISE EXCEPTION 'L6: removed line not returned to stock';
  END IF;

  -- errors: empty amendment, product immutable, remove all items, double reversal
  BEGIN
    PERFORM public.process_invoice_amendment(v_store,'c4300000-0000-4000-8000-000000010018',
      jsonb_build_object('id','c4300000-0000-4000-8000-000000040012','invoice_id','c4300000-0000-4000-8000-000000020005',
        'expected_billing_version',6,'expected_settlement_version',6,'reason','EMPTY AMENDMENT',
        'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_PRICE',
          'invoice_item_id','c4300000-0000-4000-8000-000000030005','unit_price',9))));
    RAISE EXCEPTION 'L7: expected INVOICE_EMPTY_AMENDMENT';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'INVOICE_EMPTY_AMENDMENT%' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.process_invoice_amendment(v_store,'c4300000-0000-4000-8000-000000010019',
      jsonb_build_object('id','c4300000-0000-4000-8000-000000040013','invoice_id','c4300000-0000-4000-8000-000000020005',
        'expected_billing_version',6,'expected_settlement_version',6,'reason','PRODUCT IMMUTABLE',
        'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_PRICE',
          'invoice_item_id','c4300000-0000-4000-8000-000000030005','product_id',v_p2,'unit_price',9))));
    RAISE EXCEPTION 'L6b: expected INVOICE_LINE_PRODUCT_IMMUTABLE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'INVOICE_LINE_PRODUCT_IMMUTABLE%' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.process_invoice_amendment(v_store,'c4300000-0000-4000-8000-000000010020',
      jsonb_build_object('id','c4300000-0000-4000-8000-000000040014','invoice_id','c4300000-0000-4000-8000-000000020005',
        'expected_billing_version',6,'expected_settlement_version',6,'reason','REMOVE EVERYTHING',
        'lines',jsonb_build_array(jsonb_build_object('action','REMOVE',
          'invoice_item_id','c4300000-0000-4000-8000-000000030005'))));
    RAISE EXCEPTION 'L7b: expected INVOICE_EMPTY_INVOICE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'INVOICE_EMPTY_INVOICE%' THEN RAISE; END IF;
  END;

  -- =======================================================================
  -- Amendment on a fully paid invoice with excess (CREDIT and REFUND) (L8)
  -- =======================================================================
  PERFORM public.process_sale_invoice(v_store,'c4300000-0000-4000-8000-000000010021',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000020006','invoice_number','INV-6',
      'customer_id',v_c2,'payment_method','CASH','paid_amount','20',
      'items',jsonb_build_array(jsonb_build_object('id','c4300000-0000-4000-8000-000000030006',
        'product_id',v_p1,'quantity',2,'unit_id','pcs','unit_price',10))));
  SELECT credit_balance INTO v_num FROM public.customers WHERE id=v_c2;
  v_res := public.process_invoice_amendment(v_store,'c4300000-0000-4000-8000-000000010022',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000040015','invoice_id','c4300000-0000-4000-8000-000000020006',
      'expected_billing_version',1,'expected_settlement_version',1,'reason','L8 EXCESS CREDIT',
      'settlement_target','CREDIT',
      'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_QTY',
        'invoice_item_id','c4300000-0000-4000-8000-000000030006','quantity',1))));
  IF (v_res->>'total_amount')::NUMERIC <> 10 OR (v_res->>'paid_amount')::NUMERIC <> 10
     OR (v_res->>'remaining_amount')::NUMERIC <> 0 OR (v_res->>'status') <> 'PAID'
     OR (v_res->>'credit_amount')::NUMERIC <> 10 THEN
    RAISE EXCEPTION 'L8: excess credit amendment wrong: %', v_res;
  END IF;
  SELECT credit_balance INTO v_cust.credit_balance FROM public.customers WHERE id=v_c2;
  IF v_cust.credit_balance <> v_num + 10 THEN RAISE EXCEPTION 'L8: credit balance wrong'; END IF;
  IF (SELECT count(*) FROM public.payment_allocations pa
       WHERE pa.invoice_id='c4300000-0000-4000-8000-000000020006'
         AND NOT EXISTS (SELECT 1 FROM public.invoice_settlement_reversal_lines rl WHERE rl.allocation_id=pa.id)) <> 1 THEN
    RAISE EXCEPTION 'L8: replacement allocation missing';
  END IF;
  SELECT COALESCE(SUM(pa.allocated_amount),0) INTO v_num FROM public.payment_allocations pa
   WHERE pa.invoice_id='c4300000-0000-4000-8000-000000020006'
     AND NOT EXISTS (SELECT 1 FROM public.invoice_settlement_reversal_lines rl WHERE rl.allocation_id=pa.id);
  IF v_num <> 10 THEN RAISE EXCEPTION 'L8: net paid allocations wrong (got %)', v_num; END IF;
  IF (SELECT count(*) FROM public.invoice_settlement_reversal_lines WHERE invoice_id='c4300000-0000-4000-8000-000000020006') <> 1 THEN
    RAISE EXCEPTION 'L8: original allocation not reversed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.journal_entries je WHERE je.store_id=v_store AND je.source_type='INVOICE_AMENDMENT'
                  AND je.source_id='c4300000-0000-4000-8000-000000040015') THEN
    RAISE EXCEPTION 'L8: amendment journal missing';
  END IF;

  -- =======================================================================
  -- Settlement reversal on a payment allocated to two invoices (L9)
  -- =======================================================================
  PERFORM public.process_sale_invoice(v_store,'c4300000-0000-4000-8000-000000010023',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000020007','invoice_number','INV-7',
      'customer_id',v_c1,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object('id','c4300000-0000-4000-8000-000000030007',
        'product_id',v_p1,'quantity',1,'unit_id','pcs','unit_price',10))));
  PERFORM public.process_sale_invoice(v_store,'c4300000-0000-4000-8000-000000010024',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000020008','invoice_number','INV-8',
      'customer_id',v_c1,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object('id','c4300000-0000-4000-8000-000000030008',
        'product_id',v_p1,'quantity',1,'unit_id','pcs','unit_price',10))));
  v_res := public.process_customer_payment(v_store,'c4300000-0000-4000-8000-000000010025',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000060001','customer_id',v_c1,
      'amount',20,'payment_method','CASH',
      'allocations',jsonb_build_array(
        jsonb_build_object('invoice_id','c4300000-0000-4000-8000-000000020007','amount',10),
        jsonb_build_object('invoice_id','c4300000-0000-4000-8000-000000020008','amount',10))));
  IF (SELECT settlement_version FROM public.invoices WHERE id='c4300000-0000-4000-8000-000000020007') <> 2
     OR (SELECT settlement_version FROM public.invoices WHERE id='c4300000-0000-4000-8000-000000020008') <> 2 THEN
    RAISE EXCEPTION 'I2: payment did not bump settlement_version on allocated invoices';
  END IF;
  SELECT id INTO v_alloc_id FROM public.payment_allocations
   WHERE invoice_id='c4300000-0000-4000-8000-000000020007';
  SELECT credit_balance INTO v_num FROM public.customers WHERE id=v_c1;
  v_res := public.process_invoice_settlement_reversal(v_store,'c4300000-0000-4000-8000-000000010026',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000040016','invoice_id','c4300000-0000-4000-8000-000000020007',
      'expected_billing_version',1,'expected_settlement_version',2,'reason','L9 SETTLEMENT REVERSAL',
      'settlement_target','CREDIT','allocation_ids',jsonb_build_array(v_alloc_id)));
  IF (v_res->>'paid_amount')::NUMERIC <> 0 OR (v_res->>'remaining_amount')::NUMERIC <> 10
     OR (v_res->>'status') <> 'OPEN' OR (v_res->>'settlement_version')::INT <> 3
     OR (v_res->>'billing_version')::INT <> 1 THEN
    RAISE EXCEPTION 'L9: settlement reversal result wrong: %', v_res;
  END IF;
  SELECT * INTO v_inv FROM public.invoices WHERE id='c4300000-0000-4000-8000-000000020008';
  IF v_inv.paid_amount <> 10 OR v_inv.remaining_amount <> 0 OR v_inv.settlement_version <> 2 THEN
    RAISE EXCEPTION 'L9: other invoice changed';
  END IF;
  SELECT * INTO v_cust FROM public.customers WHERE id=v_c1;
  IF v_cust.credit_balance <> v_num + 10 THEN RAISE EXCEPTION 'L9: credit not increased'; END IF;
  IF (SELECT count(*) FROM public.invoice_settlement_reversal_lines WHERE allocation_id=v_alloc_id) <> 1 THEN
    RAISE EXCEPTION 'L9: reversal line missing';
  END IF;
  BEGIN
    PERFORM public.process_invoice_settlement_reversal(v_store,'c4300000-0000-4000-8000-000000010027',
      jsonb_build_object('id','c4300000-0000-4000-8000-000000040017','invoice_id','c4300000-0000-4000-8000-000000020008',
        'expected_billing_version',1,'expected_settlement_version',2,'reason','L9 DOUBLE REVERSAL',
        'settlement_target','CREDIT','allocation_ids',jsonb_build_array(v_alloc_id)));
    RAISE EXCEPTION 'L9b: expected ALLOCATION_NOT_ON_INVOICE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'ALLOCATION_NOT_ON_INVOICE%' THEN RAISE; END IF;
  END;

  -- =======================================================================
  -- Seller is rejected; 4010 stays for returns only (L15, L17)
  -- =======================================================================
  PERFORM public.process_sale_invoice(v_store,'c4300000-0000-4000-8000-000000010028',
    jsonb_build_object('id','c4300000-0000-4000-8000-000000020009','invoice_number','INV-9',
      'customer_id',v_c2,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object('id','c4300000-0000-4000-8000-000000030009',
        'product_id',v_p1,'quantity',1,'unit_id','pcs','unit_price',10))));
  PERFORM set_config('request.jwt.claim.sub',v_seller_auth::TEXT,TRUE);
  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_invoice_void(v_store,'c4300000-0000-4000-8000-000000010029',
      jsonb_build_object('id','c4300000-0000-4000-8000-000000040018','invoice_id','c4300000-0000-4000-8000-000000020009',
        'expected_billing_version',1,'expected_settlement_version',1,'reason','SELLER VOID'));
    RAISE EXCEPTION 'L15: seller void was accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    IF v_msg NOT LIKE '%owner role is required%' AND SQLSTATE <> '42501' THEN RAISE; END IF;
  END;
  IF (SELECT status FROM public.invoices WHERE id='c4300000-0000-4000-8000-000000020009') <> 'OPEN' THEN
    RAISE EXCEPTION 'L15: seller rejection changed invoice';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',v_owner_auth::TEXT,TRUE);

  -- =======================================================================
  -- Historical preflight classification and no auto-backfill (L11, L16)
  -- =======================================================================
  -- Legacy invoices inserted with the autolink trigger disabled.
  ALTER TABLE public.stock_movements DISABLE TRIGGER trg_stock_movements_c4_2_autolink;
  INSERT INTO public.invoices(id,store_id,invoice_number,type,customer_id,invoice_date,subtotal,discount_total,
    tax_total,total_amount,paid_amount,remaining_amount,status,created_by)
  VALUES
    ('c4300000-0000-4000-8000-000000020101',v_store,'LEG-1','SALE',v_c2,NOW(),20,0,0,20,0,20,'OPEN',v_owner),
    ('c4300000-0000-4000-8000-000000020102',v_store,'LEG-2','SALE',v_c2,NOW(),20,0,0,20,0,20,'OPEN',v_owner),
    ('c4300000-0000-4000-8000-000000020103',v_store,'LEG-3','SALE',v_c2,NOW(),20,0,0,20,0,20,'OPEN',v_owner);
  INSERT INTO public.invoice_items(id,invoice_id,product_id,quantity,quantity_unit_id,unit_price,cost_per_unit,line_total)
  VALUES
    ('c4300000-0000-4000-8000-000000030101','c4300000-0000-4000-8000-000000020101',v_p1,2,'pcs',10,5,20),
    ('c4300000-0000-4000-8000-000000030102','c4300000-0000-4000-8000-000000020102',v_p1,2,'pcs',10,5,20),
    ('c4300000-0000-4000-8000-000000030103','c4300000-0000-4000-8000-000000020102',v_p1,1,'pcs',10,5,10),
    ('c4300000-0000-4000-8000-000000030104','c4300000-0000-4000-8000-000000020103',v_p1,2,'pcs',10,5,20);
  INSERT INTO public.stock_movements(store_id,product_id,location_id,type,quantity,unit_id,cost_per_unit,
    total_value,reference_id,reference_type,reason,user_id)
  VALUES
    (v_store,v_p1,v_loc,'OUT',2,'pcs',5,10,'c4300000-0000-4000-8000-000000020101','invoice','legacy provable',v_owner),
    (v_store,v_p1,v_loc,'OUT',2,'pcs',5,10,'c4300000-0000-4000-8000-000000020102','invoice','legacy ambiguous',v_owner),
    (v_store,v_p1,v_loc,'OUT',3,'pcs',5,15,'c4300000-0000-4000-8000-000000020103','invoice','legacy mismatch',v_owner);
  ALTER TABLE public.stock_movements ENABLE TRIGGER trg_stock_movements_c4_2_autolink;

  IF NOT EXISTS (SELECT 1 FROM public.preflight_invoice_stock_links_v2(v_store)
                  WHERE invoice_id='c4300000-0000-4000-8000-000000020101'
                    AND invoice_item_id='c4300000-0000-4000-8000-000000030101'
                    AND classification='PROVABLE' AND reason_code IS NULL) THEN
    RAISE EXCEPTION 'L16: provable legacy row not classified PROVABLE';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.preflight_invoice_stock_links_v2(v_store)
                  WHERE invoice_id='c4300000-0000-4000-8000-000000020102'
                    AND classification='UNPROVABLE' AND reason_code='AMBIGUOUS_MULTIPLE_ITEMS') THEN
    RAISE EXCEPTION 'L16: ambiguous legacy row not isolated with reason';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.preflight_invoice_stock_links_v2(v_store)
                  WHERE invoice_id='c4300000-0000-4000-8000-000000020103'
                    AND classification='UNPROVABLE' AND reason_code='QTY_MISMATCH') THEN
    RAISE EXCEPTION 'L16: quantity mismatch row not isolated with reason';
  END IF;
  IF (SELECT count(*) FROM public.stock_movements WHERE store_id=v_store
       AND reference_id IN ('c4300000-0000-4000-8000-000000020101','c4300000-0000-4000-8000-000000020102','c4300000-0000-4000-8000-000000020103')
       AND invoice_item_id IS NOT NULL) <> 0 THEN
    RAISE EXCEPTION 'L16: preflight/backfill changed legacy rows';
  END IF;
  -- Voiding an unprovable legacy invoice is refused, no writes.
  BEGIN
    PERFORM public.process_invoice_void(v_store,'c4300000-0000-4000-8000-000000010030',
      jsonb_build_object('id','c4300000-0000-4000-8000-000000040019','invoice_id','c4300000-0000-4000-8000-000000020102',
        'expected_billing_version',1,'expected_settlement_version',1,'reason','VOID LEGACY AMBIGUOUS'));
    RAISE EXCEPTION 'L11: void of unprovable legacy invoice was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'INVOICE_STOCK_LINK_UNPROVABLE%' THEN RAISE; END IF;
  END;
  IF (SELECT billing_version FROM public.invoices WHERE id='c4300000-0000-4000-8000-000000020102') <> 1 THEN
    RAISE EXCEPTION 'L11: failed void changed billing_version';
  END IF;

  -- =======================================================================
  -- Atomic rollback: a failure in journal posting leaves no partial write (L14)
  -- =======================================================================
  CREATE OR REPLACE FUNCTION pg_temp.c42_fail_void_journal() RETURNS trigger
  LANGUAGE plpgsql AS $fail$
  BEGIN
    IF NEW.source_type='INVOICE_VOID' AND NEW.source_id='c4300000-0000-4000-8000-000000040020' THEN
      RAISE EXCEPTION 'TEST_FORCED_JOURNAL_FAILURE' USING ERRCODE='23514';
    END IF;
    RETURN NEW;
  END
  $fail$;
  CREATE TRIGGER trg_c42_fail_void_journal
    BEFORE INSERT ON public.journal_entries
    FOR EACH ROW EXECUTE FUNCTION pg_temp.c42_fail_void_journal();
  BEGIN
    PERFORM public.process_invoice_void(v_store,'c4300000-0000-4000-8000-000000010031',
      jsonb_build_object('id','c4300000-0000-4000-8000-000000040020','invoice_id','c4300000-0000-4000-8000-000000020009',
        'expected_billing_version',1,'expected_settlement_version',1,'reason','L14 FORCED FAILURE'));
    RAISE EXCEPTION 'L14: forced journal failure did not abort';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'TEST_FORCED_JOURNAL_FAILURE%' THEN RAISE; END IF;
  END;
  IF (SELECT status FROM public.invoices WHERE id='c4300000-0000-4000-8000-000000020009') <> 'OPEN'
     OR EXISTS (SELECT 1 FROM public.invoice_correction_documents WHERE id='c4300000-0000-4000-8000-000000040020')
     OR EXISTS (SELECT 1 FROM public.processed_operations WHERE operation_id='c4300000-0000-4000-8000-000000010031') THEN
    RAISE EXCEPTION 'L14: forced failure left partial rows';
  END IF;
  DROP TRIGGER trg_c42_fail_void_journal ON public.journal_entries;

  RAISE NOTICE 'C4.2 Phase 1 lifecycle regression passed';
END
$c42_lifecycle$;

-- ===========================================================================
-- Phase 1 audit addendum: sequential reversals, decimal units, cross-invoice
-- isolation, 2120 with no side effects, replay and direct RPC privileges.
-- ===========================================================================
DO $c42_audit$
DECLARE
  v_store UUID := 'c4300000-0000-4000-8000-000000000001';
  v_owner UUID := 'c4300000-0000-4000-8000-000000000011';
  v_owner_auth UUID := 'c4300000-0000-4000-8000-000000000091';
  v_c1 UUID := 'c4300000-0000-4000-8000-000000000071';
  v_p1 UUID := 'c4300000-0000-4000-8000-000000000021';
  v_p2 UUID := 'c4300000-0000-4000-8000-000000000022';
  v_p3 UUID := 'c4700000-0000-4000-8000-000000000023';
  v_store2 UUID := 'c4700000-0000-4000-8000-000000000002';
  v_owner2 UUID := 'c4700000-0000-4000-8000-000000000012';
  v_owner2_auth UUID := 'c4700000-0000-4000-8000-000000000092';
  v_loc TEXT;
  v_stock0 NUMERIC(18,4);
  v_res2 JSONB;
  v_orig RECORD;
  v_conflict_id UUID; v_alloc UUID;
  v_err TEXT; v_failed BOOLEAN;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',v_owner_auth::TEXT,TRUE);
  SELECT id INTO v_loc FROM public.locations WHERE store_id=v_store AND code='main';
  SELECT quantity INTO v_stock0 FROM public.stock WHERE product_id=v_p1 AND location_id=v_loc;

  -- A1: 2120 for a new store has no obligation and no ledger entry.
  INSERT INTO public.stores(id,name) VALUES (v_store2,'C4.2 Audit Store 2');
  INSERT INTO public.users(id,auth_user_id,store_id,username,full_name,is_active)
  VALUES (v_owner2,v_owner2_auth,v_store2,'c42_owner2','Owner 2',TRUE);
  INSERT INTO public.user_roles(user_id,role_id) VALUES (v_owner2,'owner');
  IF (SELECT count(*) FROM public.chart_of_accounts
       WHERE store_id=v_store2 AND account_code='2120' AND is_active) <> 1 THEN
    RAISE EXCEPTION 'A1b: new store must have exactly one active 2120';
  END IF;
  IF EXISTS (SELECT 1 FROM public.invoice_refund_obligations WHERE store_id=v_store2)
     OR EXISTS (SELECT 1 FROM public.general_ledger gl JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
                 WHERE gl.store_id=v_store2 AND coa.account_code='2120') THEN
    RAISE EXCEPTION 'A1b: 2120 creation created a liability or ledger row';
  END IF;
  PERFORM public.seed_default_chart_of_accounts(v_store2);
  IF (SELECT count(*) FROM public.chart_of_accounts WHERE store_id=v_store2 AND account_code='2120') <> 1 THEN
    RAISE EXCEPTION 'A1b: seed replay duplicated 2120';
  END IF;

  -- B1: increase then decrease, then repeated decreases, with replay.
  PERFORM public.process_sale_invoice(v_store,'c4700000-0000-4000-8000-000000010001',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000020001','invoice_number','AUD-1',
      'customer_id',v_c1,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object('id','c4700000-0000-4000-8000-000000030001',
        'product_id',v_p1,'quantity',4,'unit_id','pcs','unit_price',10))));
  PERFORM public.process_invoice_amendment(v_store,'c4700000-0000-4000-8000-000000010002',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000040001','invoice_id','c4700000-0000-4000-8000-000000020001',
      'expected_billing_version',1,'expected_settlement_version',1,'reason','AUD INCREASE TO 5',
      'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_QTY',
        'invoice_item_id','c4700000-0000-4000-8000-000000030001','quantity',5))));
  PERFORM public.process_invoice_amendment(v_store,'c4700000-0000-4000-8000-000000010003',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000040002','invoice_id','c4700000-0000-4000-8000-000000020001',
      'expected_billing_version',2,'expected_settlement_version',2,'reason','AUD DECREASE TO 4',
      'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_QTY',
        'invoice_item_id','c4700000-0000-4000-8000-000000030001','quantity',4))));
  PERFORM public.process_invoice_amendment(v_store,'c4700000-0000-4000-8000-000000010004',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000040003','invoice_id','c4700000-0000-4000-8000-000000020001',
      'expected_billing_version',3,'expected_settlement_version',3,'reason','AUD DECREASE TO 3',
      'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_QTY',
        'invoice_item_id','c4700000-0000-4000-8000-000000030001','quantity',3))));
  PERFORM public.process_invoice_amendment(v_store,'c4700000-0000-4000-8000-000000010005',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000040004','invoice_id','c4700000-0000-4000-8000-000000020001',
      'expected_billing_version',4,'expected_settlement_version',4,'reason','AUD DECREASE TO 2',
      'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_QTY',
        'invoice_item_id','c4700000-0000-4000-8000-000000030001','quantity',2))));
  IF (SELECT quantity FROM public.stock WHERE product_id=v_p1 AND location_id=v_loc) <> v_stock0 - 2 THEN
    RAISE EXCEPTION 'B1: sequential stock result wrong';
  END IF;
  IF (SELECT COALESCE(SUM(rv.quantity),0) FROM public.stock_movements rv
        JOIN public.stock_movements orig ON orig.id = rv.reversal_of_movement_id
       WHERE orig.invoice_item_id='c4700000-0000-4000-8000-000000030001') <> 3 THEN
    RAISE EXCEPTION 'B1: total reversed quantity must be 3 across the layers';
  END IF;
  IF EXISTS (SELECT 1 FROM public.stock_movements orig
              WHERE orig.invoice_item_id='c4700000-0000-4000-8000-000000030001'
                AND orig.reversal_of_movement_id IS NULL
                AND COALESCE((SELECT SUM(rv.quantity) FROM public.stock_movements rv
                               WHERE rv.reversal_of_movement_id=orig.id),0) > orig.quantity) THEN
    RAISE EXCEPTION 'B1: a movement layer was reversed above its original quantity';
  END IF;
  IF (SELECT count(*) FROM public.invoice_line_revisions
       WHERE invoice_item_id='c4700000-0000-4000-8000-000000030001' AND action='CHANGE_QTY') <> 4 THEN
    RAISE EXCEPTION 'B1: expected four quantity revisions';
  END IF;
  v_res2 := public.process_invoice_amendment(v_store,'c4700000-0000-4000-8000-000000010005',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000040004','invoice_id','c4700000-0000-4000-8000-000000020001',
      'expected_billing_version',4,'expected_settlement_version',4,'reason','AUD DECREASE TO 2',
      'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_QTY',
        'invoice_item_id','c4700000-0000-4000-8000-000000030001','quantity',2))));
  IF COALESCE((v_res2->>'replayed')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'B1: amendment replay not reported';
  END IF;
  IF (SELECT quantity FROM public.stock WHERE product_id=v_p1 AND location_id=v_loc) <> v_stock0 - 2
     OR (SELECT count(*) FROM public.invoice_line_revisions
          WHERE invoice_item_id='c4700000-0000-4000-8000-000000030001' AND action='CHANGE_QTY') <> 4 THEN
    RAISE EXCEPTION 'B1: amendment replay changed stock or revisions';
  END IF;
  v_failed := FALSE;
  BEGIN
    PERFORM public.process_invoice_amendment(v_store,'c4700000-0000-4000-8000-000000010006',
      jsonb_build_object('id','c4700000-0000-4000-8000-000000040005','invoice_id','c4700000-0000-4000-8000-000000020001',
        'expected_billing_version',5,'expected_settlement_version',5,'reason','AUD DUPLICATE ITEM',
        'lines',jsonb_build_array(
          jsonb_build_object('action','CHANGE_PRICE','invoice_item_id','c4700000-0000-4000-8000-000000030001','unit_price',9),
          jsonb_build_object('action','CHANGE_DISCOUNT','invoice_item_id','c4700000-0000-4000-8000-000000030001','discount_amount',1))));
  EXCEPTION WHEN OTHERS THEN
    v_failed := TRUE; v_err := SQLERRM;
  END;
  IF NOT v_failed OR v_err NOT LIKE 'DUPLICATE_AMENDMENT_ITEM%' THEN
    RAISE EXCEPTION 'B1: duplicate amendment item not rejected: %', v_err;
  END IF;
  PERFORM set_config('request.jwt.claim.sub',v_owner2_auth::TEXT,TRUE);
  v_failed := FALSE;
  BEGIN
    PERFORM public.process_invoice_void(v_store2,'c4700000-0000-4000-8000-000000010007',
      jsonb_build_object('id','c4700000-0000-4000-8000-000000040006','invoice_id','c4700000-0000-4000-8000-000000020001',
        'expected_billing_version',5,'expected_settlement_version',5,'reason','AUD CROSS STORE VOID'));
  EXCEPTION WHEN OTHERS THEN
    v_failed := TRUE; v_err := SQLERRM;
  END;
  IF NOT v_failed OR v_err NOT LIKE 'INVOICE_NOT_FOUND%' THEN
    RAISE EXCEPTION 'B1: cross-store void not rejected: %', v_err;
  END IF;
  PERFORM set_config('request.jwt.claim.sub',v_owner_auth::TEXT,TRUE);

  -- B2: decimal quantity with a conversion unit: 1.5 kg * 12 = 18 pcs.
  INSERT INTO public.products(id,store_id,name,primary_unit_id,cost_price,default_sale_price,is_active)
  VALUES (v_p3,v_store,'AUD Decimal Product','pcs',5,10,TRUE);
  INSERT INTO public.product_units(product_id,unit_id,conversion_factor,sale_price)
  VALUES (v_p3,'kg',12,10);
  INSERT INTO public.stock(product_id,location_id,quantity,reserved_quantity)
  VALUES (v_p3,v_loc,100,0);
  PERFORM public.process_sale_invoice(v_store,'c4700000-0000-4000-8000-000000010010',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000020002','invoice_number','AUD-2',
      'customer_id',v_c1,'payment_method','CASH',
      'items',jsonb_build_array(
        jsonb_build_object('id','c4700000-0000-4000-8000-000000030002',
          'product_id',v_p3,'quantity',1.5,'unit_id','kg','unit_price',10),
        jsonb_build_object('id','c4700000-0000-4000-8000-000000030003',
          'product_id',v_p2,'quantity',1,'unit_id','pcs','unit_price',8))));
  IF (SELECT quantity FROM public.stock WHERE product_id=v_p3 AND location_id=v_loc) <> 82 THEN
    RAISE EXCEPTION 'B2: decimal sale did not move 18 base units';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.stock_movements
                  WHERE invoice_item_id='c4700000-0000-4000-8000-000000030002'
                    AND type='OUT' AND quantity=18 AND unit_id='pcs') THEN
    RAISE EXCEPTION 'B2: linked sale movement must carry 18 base pcs';
  END IF;
  PERFORM public.process_invoice_amendment(v_store,'c4700000-0000-4000-8000-000000010011',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000040010','invoice_id','c4700000-0000-4000-8000-000000020002',
      'expected_billing_version',1,'expected_settlement_version',1,'reason','AUD DECIMAL 1.25',
      'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_QTY',
        'invoice_item_id','c4700000-0000-4000-8000-000000030002','quantity',1.25))));
  PERFORM public.process_invoice_amendment(v_store,'c4700000-0000-4000-8000-000000010012',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000040011','invoice_id','c4700000-0000-4000-8000-000000020002',
      'expected_billing_version',2,'expected_settlement_version',2,'reason','AUD DECIMAL 0.5',
      'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_QTY',
        'invoice_item_id','c4700000-0000-4000-8000-000000030002','quantity',0.5))));
  IF (SELECT quantity FROM public.stock WHERE product_id=v_p3 AND location_id=v_loc) <> 94 THEN
    RAISE EXCEPTION 'B2: partial decimal reversals must return 12 pcs (stock 94)';
  END IF;
  PERFORM public.process_invoice_amendment(v_store,'c4700000-0000-4000-8000-000000010013',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000040012','invoice_id','c4700000-0000-4000-8000-000000020002',
      'expected_billing_version',3,'expected_settlement_version',3,'reason','AUD DECIMAL REMOVE',
      'lines',jsonb_build_array(jsonb_build_object('action','REMOVE',
        'invoice_item_id','c4700000-0000-4000-8000-000000030002'))));
  IF (SELECT quantity FROM public.stock WHERE product_id=v_p3 AND location_id=v_loc) <> 100 THEN
    RAISE EXCEPTION 'B2: removing decimal line must restore all 18 pcs';
  END IF;
  IF (SELECT COALESCE(SUM(rv.quantity),0) FROM public.stock_movements rv
        JOIN public.stock_movements orig ON orig.id = rv.reversal_of_movement_id
       WHERE orig.invoice_item_id='c4700000-0000-4000-8000-000000030002') <> 18 THEN
    RAISE EXCEPTION 'B2: reversed quantity must equal 18 pcs, no more';
  END IF;
  SELECT sm.id, sm.product_id, sm.location_id, sm.unit_id, sm.cost_per_unit
    INTO v_orig
    FROM public.stock_movements sm
   WHERE sm.invoice_item_id='c4700000-0000-4000-8000-000000030002'
     AND sm.correction_id IS NULL AND sm.reversal_of_movement_id IS NULL AND sm.type='OUT'
   LIMIT 1;
  v_failed := FALSE;
  BEGIN
    INSERT INTO public.stock_movements(
      store_id,product_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
      reference_id,reference_type,reason,user_id,invoice_item_id,correction_id,reversal_of_movement_id)
    VALUES (v_store,v_orig.product_id,v_orig.location_id,'RETURN_IN',1,v_orig.unit_id,
      v_orig.cost_per_unit,5,'c4700000-0000-4000-8000-000000020002','invoice','AUD OVER REVERSAL',
      v_owner,'c4700000-0000-4000-8000-000000030002','c4700000-0000-4000-8000-000000040012',v_orig.id);
  EXCEPTION WHEN OTHERS THEN
    v_failed := TRUE; v_err := SQLERRM;
  END;
  IF NOT v_failed OR v_err NOT LIKE 'STOCK_MOVEMENT_ALREADY_REVERSED%' THEN
    RAISE EXCEPTION 'B2: over-reversal not rejected: %', v_err;
  END IF;
  v_failed := FALSE;
  BEGIN
    INSERT INTO public.stock_movements(
      store_id,product_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
      reference_id,reference_type,reason,user_id,invoice_item_id,correction_id,reversal_of_movement_id)
    VALUES (v_store,v_p1,v_loc,'RETURN_IN',1,'pcs',5,5,'c4700000-0000-4000-8000-000000020001','invoice',
      'AUD CROSS INVOICE','c4300000-0000-4000-8000-000000000011',
      'c4700000-0000-4000-8000-000000030001','c4700000-0000-4000-8000-000000040012',NULL);
  EXCEPTION WHEN OTHERS THEN
    v_failed := TRUE; v_err := SQLERRM;
  END;
  IF NOT v_failed OR v_err NOT LIKE 'Correction document does not belong to this invoice and store%' THEN
    RAISE EXCEPTION 'B2: cross-invoice correction movement not rejected: %', v_err;
  END IF;

  -- D: invoice version conflicts are recorded, persist and write nothing.
  PERFORM public.process_sale_invoice(v_store,'c4700000-0000-4000-8000-000000010030',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000020003','invoice_number','AUD-3',
      'customer_id',v_c1,'payment_method','CASH',
      'items',jsonb_build_array(jsonb_build_object('id','c4700000-0000-4000-8000-000000030004',
        'product_id',v_p1,'quantity',2,'unit_id','pcs','unit_price',10))));

  v_res2 := public.process_invoice_amendment(v_store,'c4700000-0000-4000-8000-000000010031',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000040030','invoice_id','c4700000-0000-4000-8000-000000020003',
      'expected_billing_version',2,'expected_settlement_version',1,'reason','D AMENDMENT STALE',
      'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_QTY',
        'invoice_item_id','c4700000-0000-4000-8000-000000030004','quantity',1))));
  IF COALESCE((v_res2->>'conflict')::BOOLEAN,FALSE) IS NOT TRUE
     OR (v_res2->>'conflict_type') IS DISTINCT FROM 'INVOICE' THEN
    RAISE EXCEPTION 'D: amendment version mismatch not returned as conflict: %', v_res2;
  END IF;
  IF EXISTS (SELECT 1 FROM public.invoice_correction_documents
              WHERE id='c4700000-0000-4000-8000-000000040030')
     OR EXISTS (SELECT 1 FROM public.invoice_line_revisions
                 WHERE correction_id='c4700000-0000-4000-8000-000000040030')
     OR (SELECT billing_version FROM public.invoices
          WHERE id='c4700000-0000-4000-8000-000000020003') <> 1 THEN
    RAISE EXCEPTION 'D: amendment conflict wrote a business row';
  END IF;
  SELECT id INTO v_conflict_id FROM public.sync_conflicts
   WHERE operation_id='c4700000-0000-4000-8000-000000010031';
  IF v_conflict_id IS NULL THEN
    RAISE EXCEPTION 'D: amendment conflict row was not stored';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sync_conflict_events
                  WHERE conflict_id=v_conflict_id
                    AND reason_code='INVOICE_BILLING_VERSION_CHANGED') THEN
    RAISE EXCEPTION 'D: amendment conflict reason code wrong';
  END IF;
  IF (SELECT local_record_json->>'billing_version' FROM public.sync_conflicts
       WHERE id=v_conflict_id) <> '2'
     OR (SELECT remote_record_json->>'billing_version' FROM public.sync_conflicts
          WHERE id=v_conflict_id) <> '1' THEN
    RAISE EXCEPTION 'D: amendment conflict snapshots do not hold both versions';
  END IF;
  -- Same operation and payload replay returns the stored conflict, not success.
  v_res2 := public.process_invoice_amendment(v_store,'c4700000-0000-4000-8000-000000010031',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000040030','invoice_id','c4700000-0000-4000-8000-000000020003',
      'expected_billing_version',2,'expected_settlement_version',1,'reason','D AMENDMENT STALE',
      'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_QTY',
        'invoice_item_id','c4700000-0000-4000-8000-000000030004','quantity',1))));
  IF COALESCE((v_res2->>'conflict')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_res2->>'replayed')::BOOLEAN,FALSE) IS TRUE THEN
    RAISE EXCEPTION 'D: amendment conflict replay was not a conflict: %', v_res2;
  END IF;
  IF (SELECT count(*) FROM public.sync_conflicts
       WHERE operation_id='c4700000-0000-4000-8000-000000010031') <> 1 THEN
    RAISE EXCEPTION 'D: amendment conflict replay stored a second row';
  END IF;

  v_res2 := public.process_invoice_void(v_store,'c4700000-0000-4000-8000-000000010032',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000040031','invoice_id','c4700000-0000-4000-8000-000000020003',
      'expected_billing_version',2,'expected_settlement_version',1,'reason','D VOID STALE'));
  IF COALESCE((v_res2->>'conflict')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'D: void version mismatch not returned as conflict: %', v_res2;
  END IF;
  IF (SELECT status FROM public.invoices
       WHERE id='c4700000-0000-4000-8000-000000020003') <> 'OPEN'
     OR EXISTS (SELECT 1 FROM public.invoice_correction_documents
                 WHERE id='c4700000-0000-4000-8000-000000040031') THEN
    RAISE EXCEPTION 'D: void conflict wrote a business row';
  END IF;

  -- A settlement reversal with a stale settlement version records INVOICE.
  PERFORM public.process_customer_payment(v_store,'c4700000-0000-4000-8000-000000010033',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000060010','customer_id',v_c1,
      'amount',10,'payment_method','CASH',
      'allocations',jsonb_build_array(jsonb_build_object(
        'invoice_id','c4700000-0000-4000-8000-000000020003','amount',10))));
  SELECT pa.id INTO v_alloc FROM public.payment_allocations pa
   WHERE pa.invoice_id='c4700000-0000-4000-8000-000000020003'
     AND NOT EXISTS (SELECT 1 FROM public.invoice_settlement_reversal_lines rl
                      WHERE rl.allocation_id=pa.id)
   LIMIT 1;
  v_res2 := public.process_invoice_settlement_reversal(v_store,'c4700000-0000-4000-8000-000000010034',
    jsonb_build_object('id','c4700000-0000-4000-8000-000000040032','invoice_id','c4700000-0000-4000-8000-000000020003',
      'expected_billing_version',1,'expected_settlement_version',1,'reason','D REVERSAL STALE',
      'settlement_target','CREDIT','allocation_ids',jsonb_build_array(v_alloc)));
  IF COALESCE((v_res2->>'conflict')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'D: settlement version mismatch not returned as conflict: %', v_res2;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sync_conflict_events e
                  JOIN public.sync_conflicts c ON c.id=e.conflict_id
                 WHERE c.operation_id='c4700000-0000-4000-8000-000000010034'
                   AND e.reason_code='INVOICE_SETTLEMENT_VERSION_CHANGED') THEN
    RAISE EXCEPTION 'D: settlement conflict reason code wrong';
  END IF;
  IF EXISTS (SELECT 1 FROM public.invoice_correction_documents
              WHERE id='c4700000-0000-4000-8000-000000040032')
     OR EXISTS (SELECT 1 FROM public.invoice_settlement_reversal_lines
                 WHERE correction_id='c4700000-0000-4000-8000-000000040032')
     OR (SELECT settlement_version FROM public.invoices
          WHERE id='c4700000-0000-4000-8000-000000020003') <> 2
     OR (SELECT paid_amount FROM public.invoices
          WHERE id='c4700000-0000-4000-8000-000000020003') <> 10 THEN
    RAISE EXCEPTION 'D: settlement conflict wrote a business row';
  END IF;

  -- C: catalog privileges for the owner-only RPCs and new tables.
  IF NOT has_function_privilege('authenticated','public.process_invoice_void(uuid,uuid,jsonb,uuid,text)','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.process_invoice_amendment(uuid,uuid,jsonb,uuid,text)','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.process_invoice_settlement_reversal(uuid,uuid,jsonb,uuid,text)','EXECUTE') THEN
    RAISE EXCEPTION 'C: device-bound wrappers must be executable by authenticated';
  END IF;
  IF has_function_privilege('authenticated','public.process_invoice_void(uuid,uuid,jsonb)','EXECUTE')
     OR has_function_privilege('authenticated','public.process_invoice_amendment(uuid,uuid,jsonb)','EXECUTE')
     OR has_function_privilege('authenticated','public.process_invoice_settlement_reversal(uuid,uuid,jsonb)','EXECUTE')
     OR has_function_privilege('anon','public.process_invoice_void(uuid,uuid,jsonb)','EXECUTE')
     OR has_function_privilege('authenticated','public._require_active_store_owner(uuid)','EXECUTE')
     OR has_function_privilege('authenticated','public._c4_2_effective_line(uuid,uuid)','EXECUTE')
     OR has_function_privilege('authenticated','public.seed_default_chart_of_accounts(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'C: tokenless or internal C4.2 function is executable by a client role';
  END IF;
  IF has_table_privilege('authenticated','public.invoice_correction_documents','INSERT')
     OR has_table_privilege('authenticated','public.invoice_correction_documents','UPDATE')
     OR has_table_privilege('authenticated','public.invoice_correction_documents','DELETE')
     OR has_table_privilege('authenticated','public.invoice_line_revisions','INSERT')
     OR has_table_privilege('authenticated','public.invoice_settlement_reversal_lines','INSERT')
     OR has_table_privilege('authenticated','public.invoice_refund_obligations','INSERT')
     OR has_table_privilege('anon','public.invoice_correction_documents','SELECT') THEN
    RAISE EXCEPTION 'C: correction tables have unsafe direct grants';
  END IF;
  IF NOT has_table_privilege('authenticated','public.invoice_correction_documents','SELECT') THEN
    RAISE EXCEPTION 'C: authenticated must have read-only grant on correction documents';
  END IF;
END
$c42_audit$;

SET LOCAL ROLE authenticated;
DO $c42_privileges$
DECLARE
  v_store UUID := 'c4300000-0000-4000-8000-000000000001';
  v_owner_auth UUID := 'c4300000-0000-4000-8000-000000000091';
  v_seller_auth UUID := 'c4300000-0000-4000-8000-000000000092';
  v_failed BOOLEAN; v_err TEXT;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',v_owner_auth::TEXT,TRUE);
  v_failed := FALSE;
  BEGIN
    PERFORM public.process_invoice_void(v_store,'c4700000-0000-4000-8000-000000010020',
      jsonb_build_object('id','c4700000-0000-4000-8000-000000040020','invoice_id','c4700000-0000-4000-8000-000000020001',
        'expected_billing_version',5,'expected_settlement_version',5,'reason','DIRECT OWNER CALL'));
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := TRUE;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'C2: direct 3-arg void executed as authenticated'; END IF;

  v_failed := FALSE;
  BEGIN
    PERFORM public.process_invoice_amendment(v_store,'c4700000-0000-4000-8000-000000010021',
      jsonb_build_object('id','c4700000-0000-4000-8000-000000040021','invoice_id','c4700000-0000-4000-8000-000000020001',
        'expected_billing_version',5,'expected_settlement_version',5,'reason','DIRECT OWNER CALL'));
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := TRUE;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'C2: direct 3-arg amendment executed as authenticated'; END IF;

  v_failed := FALSE;
  BEGIN
    INSERT INTO public.invoice_correction_documents(
      id,store_id,invoice_id,correction_type,operation_id,request_hash,
      expected_billing_version,expected_settlement_version,
      billing_version_before,billing_version_after,settlement_version_before,settlement_version_after,
      total_before,total_after,reason,created_by)
    VALUES ('c4700000-0000-4000-8000-000000040022',v_store,'c4700000-0000-4000-8000-000000020001','VOID',
      'c4700000-0000-4000-8000-000000010022',repeat('a',64),5,5,5,6,5,6,10,10,'DIRECT INSERT',
      'c4300000-0000-4000-8000-000000000011');
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := TRUE;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'C2: authenticated inserted a correction document directly'; END IF;

  IF (SELECT count(*) FROM public.invoice_correction_documents WHERE store_id=v_store) <> 0 THEN
    RAISE EXCEPTION 'C2: correction documents must not be visible without an RLS policy';
  END IF;

  v_failed := FALSE;
  BEGIN
    PERFORM public.process_invoice_void(v_store,'c4700000-0000-4000-8000-000000010023',
      jsonb_build_object('id','c4700000-0000-4000-8000-000000040023','invoice_id','c4700000-0000-4000-8000-000000020001',
        'expected_billing_version',5,'expected_settlement_version',5,'reason','NO DEVICE'),
      'c4700000-0000-4000-8000-000000000099','not-a-real-token');
  EXCEPTION WHEN OTHERS THEN
    v_failed := TRUE; v_err := SQLERRM;
  END;
  IF NOT v_failed OR v_err NOT LIKE 'Device authentication failed%' THEN
    RAISE EXCEPTION 'C2: wrapper without valid device not rejected: %', v_err;
  END IF;

  -- C3: preflight is owner-only. A seller cannot read store-wide link data.
  PERFORM set_config('request.jwt.claim.sub',v_seller_auth::TEXT,TRUE);
  v_failed := FALSE;
  BEGIN
    PERFORM public.preflight_invoice_stock_links_v2(v_store);
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := TRUE;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'C3: seller executed preflight_invoice_stock_links_v2';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',v_owner_auth::TEXT,TRUE);
  IF (SELECT count(*) FROM public.preflight_invoice_stock_links_v2(v_store)) = 0 THEN
    RAISE EXCEPTION 'C3: owner preflight returned no classification rows';
  END IF;
END
$c42_privileges$;
RESET ROLE;

ROLLBACK;
