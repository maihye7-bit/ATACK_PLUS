-- Stage 3 / Parts D-E: D-021 full/partial inventory count, immutable approval,
-- movement/valuation posting, stale-snapshot rejection and ledger reconciliation.
-- Entire test is rolled back; requires the standard two-store Phase 3 CI fixtures.
BEGIN;

DO $inventory_count_ledger$
DECLARE
  v_store UUID:='a3000000-0000-4000-8000-000000000001';
  v_owner_auth UUID:='a3000000-0000-4000-8000-000000000101';
  v_owner UUID:='a3000000-0000-4000-8000-000000000011';
  v_seller UUID:='a3000000-0000-4000-8000-000000000251';
  v_seller_auth UUID:='a3000000-0000-4000-8000-000000000252';
  v_seller_device UUID:='a3000000-0000-4000-8000-000000000253';
  v_seller_token TEXT:=repeat('d',64);
  v_product UUID:='a3000000-0000-4000-8000-000000000221';
  v_device UUID:='a3000000-0000-4000-8000-000000000222';
  v_token TEXT:=repeat('c',64);
  v_location TEXT;
  v_session UUID:='a3000000-0000-4000-8000-000000000223';
  v_full_session UUID:='a3000000-0000-4000-8000-000000000224';
  v_stale_session UUID:='a3000000-0000-4000-8000-000000000225';
  v_item UUID;
  v_stale_item UUID;
  v_result JSONB;
  v_rejected BOOLEAN;
  v_qty NUMERIC(18,4);
  v_count INTEGER;
  v_operation UUID;
  v_adjustment UUID;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',v_owner_auth::TEXT,TRUE);
  SELECT id INTO v_location FROM public.locations
   WHERE store_id=v_store AND code='main' AND is_active;
  IF v_location IS NULL THEN RAISE EXCEPTION 'Inventory count fixture warehouse is missing'; END IF;
  IF NOT public.has_store_permission(v_store,'inventory.adjust') THEN
    RAISE EXCEPTION 'Owner fixture lacks inventory.adjust';
  END IF;

  INSERT INTO public.products(id,store_id,name,primary_unit_id,cost_price,default_sale_price,is_active)
  VALUES(v_product,v_store,'D-021 Inventory Count Product','pcs',10,15,TRUE);
  INSERT INTO public.devices(id,store_id,device_name,device_type,is_online)
  VALUES(v_device,v_store,'D-021 inventory count device','DESKTOP',TRUE);
  INSERT INTO public.device_credentials(device_id,store_id,user_id,registered_by,token_hash,credential_version,issued_at)
  VALUES(v_device,v_store,v_owner,v_owner,
    encode(public.atack_digest(convert_to(v_token,'UTF8'),'sha256'),'hex'),1,NOW());

  -- Seed stock only through the trusted adjustment RPC so the post-baseline ledger
  -- has an opening movement rather than an unexplained direct balance write.
  v_operation:='a3000000-0000-4000-8000-000000000226';
  v_adjustment:='a3000000-0000-4000-8000-000000000227';
  v_result:=public.process_stock_adjustment(v_store,v_operation,
    jsonb_build_object('id',v_adjustment,'product_id',v_product,'adjustment_type','INCREASE',
      'reason','D-021 test opening stock','quantity',10,'unit_id','pcs','location_id',v_location,
      'adjustment_number','D021-OPENING-001'));
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Could not seed inventory through trusted adjustment RPC: %',v_result;
  END IF;

  -- Partial count snapshots only the selected product and records a discrepancy.
  v_result:=public.create_inventory_count_session(v_store,
    'a3000000-0000-4000-8000-000000000228',
    jsonb_build_object('id',v_session,'location_id',v_location,'count_mode','PARTIAL',
      'count_number','D021-PARTIAL-001','device_id',v_device,'device_token',v_token,
      'product_ids',jsonb_build_array(v_product)));
  IF v_result->>'status'<>'COUNTING' OR (v_result->>'products')::INTEGER<>1 THEN
    RAISE EXCEPTION 'Partial count session was not created with exactly one product: %',v_result;
  END IF;
  SELECT id INTO v_item FROM public.stock_count_items
   WHERE session_id=v_session AND store_id=v_store AND product_id=v_product;
  IF v_item IS NULL OR (SELECT system_quantity FROM public.stock_count_items WHERE id=v_item)<>10 THEN
    RAISE EXCEPTION 'Count session did not freeze the correct system quantity';
  END IF;

  -- A discrepancy without a reason is rejected.
  v_rejected:=FALSE;
  BEGIN
    PERFORM public.record_inventory_count(v_store,
      'a3000000-0000-4000-8000-000000000229',
      jsonb_build_object('session_id',v_session,'item_id',v_item,'counted_quantity',7,
        'device_id',v_device,'device_token',v_token));
  EXCEPTION WHEN OTHERS THEN v_rejected:=TRUE;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'Inventory discrepancy without reason was accepted'; END IF;

  v_result:=public.record_inventory_count(v_store,
    'a3000000-0000-4000-8000-000000000230',
    jsonb_build_object('session_id',v_session,'item_id',v_item,'counted_quantity',7,
      'reason','Physical count found three units missing','device_id',v_device,'device_token',v_token));
  IF (v_result->>'variance_quantity')::NUMERIC<>-3 THEN
    RAISE EXCEPTION 'Partial count variance was not calculated correctly: %',v_result;
  END IF;
  v_result:=public.submit_inventory_count_session(v_store,
    'a3000000-0000-4000-8000-000000000231',
    jsonb_build_object('session_id',v_session,'device_id',v_device,'device_token',v_token));
  IF v_result->>'status'<>'SUBMITTED' OR (v_result->>'discrepancies')::INTEGER<>1 THEN
    RAISE EXCEPTION 'Count submission did not report one discrepancy: %',v_result;
  END IF;

  -- Approval posts one independent adjustment/movement/journal and freezes the session.
  v_result:=public.approve_inventory_count_session(v_store,
    'a3000000-0000-4000-8000-000000000232',
    jsonb_build_object('session_id',v_session,'device_id',v_device,'device_token',v_token));
  IF v_result->>'status'<>'APPROVED' OR (v_result->>'adjustments_applied')::INTEGER<>1 THEN
    RAISE EXCEPTION 'Count approval did not post exactly one adjustment: %',v_result;
  END IF;
  SELECT quantity INTO v_qty FROM public.stock
   WHERE store_id=v_store AND product_id=v_product AND location_id=v_location;
  IF v_qty<>7 THEN RAISE EXCEPTION 'Approved count did not reconcile stock to 7, got %',v_qty; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.stock_count_items
     WHERE id=v_item AND approved_adjustment_id IS NOT NULL AND variance_quantity=-3) THEN
    RAISE EXCEPTION 'Approved count item is not linked to its independent adjustment'; END IF;
  SELECT COUNT(*) INTO v_count FROM public.stock_movements
   WHERE store_id=v_store AND reference_type='adjustment'
     AND reference_id=(SELECT approved_adjustment_id FROM public.stock_count_items WHERE id=v_item)
     AND type='ADJUSTMENT';
  IF v_count<>1 THEN RAISE EXCEPTION 'Count approval did not create exactly one inventory movement'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.journal_entries je
      JOIN public.stock_count_items i ON i.approved_adjustment_id=je.source_id
     WHERE i.id=v_item AND je.store_id=v_store AND je.source_type='ADJUSTMENT'
       AND je.total_debit=je.total_credit AND je.is_posted) THEN
    RAISE EXCEPTION 'Count adjustment accounting journal is missing or unbalanced'; END IF;

  v_rejected:=FALSE;
  BEGIN
    PERFORM public.record_inventory_count(v_store,
      'a3000000-0000-4000-8000-000000000233',
      jsonb_build_object('session_id',v_session,'item_id',v_item,'counted_quantity',8,
        'reason','Attempt to edit approved count','device_id',v_device,'device_token',v_token));
  EXCEPTION WHEN OTHERS THEN v_rejected:=TRUE;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'Approved inventory count was editable'; END IF;

  -- Full count snapshots every active product in the selected warehouse.
  v_result:=public.create_inventory_count_session(v_store,
    'a3000000-0000-4000-8000-000000000234',
    jsonb_build_object('id',v_full_session,'location_id',v_location,'count_mode','FULL',
      'count_number','D021-FULL-001','device_id',v_device,'device_token',v_token));
  SELECT COUNT(*) INTO v_count FROM public.stock_count_items
   WHERE session_id=v_full_session AND store_id=v_store;
  IF v_count<1 OR v_result->>'status'<>'COUNTING' THEN
    RAISE EXCEPTION 'Full count did not snapshot active products'; END IF;
  PERFORM public.cancel_inventory_count_session(v_store,
    'a3000000-0000-4000-8000-000000000235',
    jsonb_build_object('session_id',v_full_session,'reason','Full-count fixture cleanup',
      'device_id',v_device,'device_token',v_token));

  -- A submitted count is rejected if any movement touched its warehouse after snapshot.
  v_result:=public.create_inventory_count_session(v_store,
    'a3000000-0000-4000-8000-000000000236',
    jsonb_build_object('id',v_stale_session,'location_id',v_location,'count_mode','PARTIAL',
      'count_number','D021-STALE-001','device_id',v_device,'device_token',v_token,
      'product_ids',jsonb_build_array(v_product)));
  SELECT id INTO v_stale_item FROM public.stock_count_items
   WHERE session_id=v_stale_session AND store_id=v_store AND product_id=v_product;
  PERFORM public.record_inventory_count(v_store,
    'a3000000-0000-4000-8000-000000000237',
    jsonb_build_object('session_id',v_stale_session,'item_id',v_stale_item,'counted_quantity',7,
      'reason','Stale snapshot fixture','device_id',v_device,'device_token',v_token));
  PERFORM public.submit_inventory_count_session(v_store,
    'a3000000-0000-4000-8000-000000000238',
    jsonb_build_object('session_id',v_stale_session,'device_id',v_device,'device_token',v_token));
  v_result:=public.process_stock_adjustment(v_store,
    'a3000000-0000-4000-8000-000000000239',
    jsonb_build_object('id','a3000000-0000-4000-8000-000000000240',
      'product_id',v_product,'adjustment_type','INCREASE','reason','Movement after count snapshot',
      'quantity',1,'unit_id','pcs','location_id',v_location,'adjustment_number','D021-STALE-MOVE'));
  v_rejected:=FALSE;
  BEGIN
    PERFORM public.approve_inventory_count_session(v_store,
      'a3000000-0000-4000-8000-000000000241',
      jsonb_build_object('session_id',v_stale_session,'device_id',v_device,'device_token',v_token));
  EXCEPTION WHEN serialization_failure THEN v_rejected:=TRUE;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'Count approval accepted a stale inventory snapshot'; END IF;

  -- Owner Pull can receive the count session and its audit events; sellers cannot.
  SELECT COUNT(*) INTO v_count FROM public.get_unsynced_records(
    v_store,v_device::TEXT,'stock_count_sessions',0,v_token)
   WHERE record_uuid=v_session;
  IF v_count<1 THEN RAISE EXCEPTION 'Owner Pull did not return the inventory count session'; END IF;
  SELECT COUNT(*) INTO v_count FROM public.get_unsynced_records(
    v_store,v_device::TEXT,'stock_count_events',0,v_token)
   WHERE record_uuid IN (SELECT id FROM public.stock_count_events WHERE session_id=v_session);
  IF v_count<1 THEN RAISE EXCEPTION 'Owner Pull did not return inventory count audit events'; END IF;

  INSERT INTO public.users(id,auth_user_id,store_id,username,full_name,is_active)
  VALUES(v_seller,v_seller_auth,v_store,'stage3_count_seller','Count Seller',TRUE);
  INSERT INTO public.user_roles(user_id,role_id) VALUES(v_seller,'cashier');
  INSERT INTO public.devices(id,store_id,device_name,device_type,is_online)
  VALUES(v_seller_device,v_store,'Inventory count seller device','DESKTOP',TRUE);
  INSERT INTO public.device_credentials(device_id,store_id,user_id,registered_by,token_hash,credential_version,issued_at)
  VALUES(v_seller_device,v_store,v_seller,v_owner,
    encode(public.atack_digest(convert_to(v_seller_token,'UTF8'),'sha256'),'hex'),1,NOW());
  PERFORM set_config('request.jwt.claim.sub',v_seller_auth::TEXT,TRUE);
  SELECT COUNT(*) INTO v_count FROM public.get_unsynced_records(
    v_store,v_seller_device::TEXT,'stock_count_sessions',0,v_seller_token)
   WHERE record_uuid=v_session;
  IF v_count<>0 THEN RAISE EXCEPTION 'Seller Pull leaked an owner-only inventory count'; END IF;
  v_rejected:=FALSE;
  BEGIN
    PERFORM public.create_inventory_count_session(v_store,
      'a3000000-0000-4000-8000-000000000254',
      jsonb_build_object('id','a3000000-0000-4000-8000-000000000255',
        'location_id',v_location,'count_mode','PARTIAL','count_number','D021-SELLER-DENIED',
        'device_id',v_seller_device,'device_token',v_seller_token,
        'product_ids',jsonb_build_array(v_product)));
  EXCEPTION WHEN insufficient_privilege THEN v_rejected:=TRUE;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'Seller without inventory.adjust created a count session'; END IF;
  PERFORM set_config('request.jwt.claim.sub',v_owner_auth::TEXT,TRUE);

  -- Ledger quantity must equal baseline plus signed post-baseline movements.
  v_result:=public.reconcile_stock_ledger(v_store);
  IF COALESCE((v_result->>'balanced')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Stock ledger reconciliation failed: %',v_result;
  END IF;
  IF (v_result->>'mismatch_count')::INTEGER<>0
     OR (v_result->>'unclassified_adjustment_count')::INTEGER<>0 THEN
    RAISE EXCEPTION 'Stock ledger reconciliation returned mismatches: %',v_result;
  END IF;

  -- The new count tables are not writable directly by authenticated clients.
  IF has_table_privilege('authenticated','public.stock_count_sessions','INSERT')
     OR has_table_privilege('authenticated','public.stock_count_items','UPDATE')
     OR has_table_privilege('authenticated','public.stock_count_events','DELETE') THEN
    RAISE EXCEPTION 'Authenticated role retains direct inventory-count DML privileges';
  END IF;
  RAISE NOTICE 'PASS: D-021 partial/full counts, reason enforcement, approval immutability, stale snapshot rejection and stock-ledger reconciliation';
END
$inventory_count_ledger$;

ROLLBACK;
