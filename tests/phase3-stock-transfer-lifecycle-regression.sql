-- Stage 3 / Phase 2: transfer send, partial receipt, cancellation, idempotency,
-- owner authorization, source reservation protection, audit and balanced journals.
BEGIN;
DO $transfer_test$
DECLARE
  v_store UUID:='a3000000-0000-4000-8000-000000000001';
  v_owner UUID:='a3000000-0000-4000-8000-000000000011';
  v_owner_auth UUID:='a3000000-0000-4000-8000-000000000101';
  v_seller UUID:='a3000000-0000-4000-8000-000000000181';
  v_seller_auth UUID:='a3000000-0000-4000-8000-000000000182';
  v_product UUID:='a3000000-0000-4000-8000-000000000021';
  v_device UUID:='a3000000-0000-4000-8000-000000000183';
  v_seller_device UUID:='a3000000-0000-4000-8000-000000000208';
  v_seller_token TEXT:=repeat('d',64);
  v_transfer UUID:='a3000000-0000-4000-8000-000000000184';
  v_item UUID;
  v_source TEXT;
  v_destination TEXT;
  v_other_store_location TEXT;
  v_token TEXT:=repeat('b',64);
  v_result JSONB;
  v_payload JSONB;
  v_count INTEGER;
  v_rejected BOOLEAN;
  v_source_qty NUMERIC;
  v_dest_qty NUMERIC;
BEGIN
  SELECT id INTO v_source FROM public.locations WHERE store_id=v_store AND code='main' AND is_active;
  SELECT id INTO v_destination FROM public.locations WHERE store_id=v_store AND code='warehouse' AND is_active;
  SELECT id INTO v_other_store_location FROM public.locations
   WHERE store_id='a3000000-0000-4000-8000-000000000002' AND code='main' AND is_active;
  IF v_source IS NULL OR v_destination IS NULL OR v_other_store_location IS NULL THEN
    RAISE EXCEPTION 'Transfer test warehouse fixtures are missing';
  END IF;

  INSERT INTO public.devices(id,store_id,device_name,device_type,is_online)
  VALUES(v_device,v_store,'Transfer regression device','DESKTOP',TRUE);
  INSERT INTO public.device_credentials(device_id,store_id,user_id,registered_by,token_hash,credential_version,issued_at)
  VALUES(v_device,v_store,v_owner,v_owner,
    encode(public.atack_digest(convert_to(v_token,'UTF8'),'sha256'),'hex'),1,NOW());

  PERFORM set_config('request.jwt.claim.sub',v_owner_auth::TEXT,TRUE);
  IF NOT public.has_store_permission(v_store,'inventory.transfer') THEN
    RAISE EXCEPTION 'Owner does not have inventory.transfer permission';
  END IF;

  v_payload:=jsonb_build_object(
    'id',v_transfer,'source_location_id',v_source,'destination_location_id',v_destination,
    'reason','Rebalance stock between warehouses','device_id',v_device,'device_token',v_token,
    'items',jsonb_build_array(jsonb_build_object('product_id',v_product,'quantity',5,'unit_id','pcs'))
  );
  v_result:=public.create_stock_transfer(v_store,'a3000000-0000-4000-8000-000000000185',v_payload);
  IF v_result->>'status'<>'DRAFT' OR v_result->>'transfer_id'<>v_transfer::TEXT THEN
    RAISE EXCEPTION 'Transfer draft creation failed: %',v_result;
  END IF;
  SELECT id INTO v_item FROM public.stock_transfer_items WHERE transfer_id=v_transfer AND store_id=v_store;
  IF v_item IS NULL THEN RAISE EXCEPTION 'Transfer line was not persisted'; END IF;

  -- Sending removes source stock but does not create destination stock.
  v_payload:=jsonb_build_object('transfer_id',v_transfer,'device_id',v_device,'device_token',v_token);
  v_result:=public.send_stock_transfer(v_store,'a3000000-0000-4000-8000-000000000186',v_payload);
  IF v_result->>'status'<>'IN_TRANSIT' THEN RAISE EXCEPTION 'Transfer send failed: %',v_result; END IF;
  SELECT quantity INTO v_source_qty FROM public.stock
   WHERE product_id=v_product AND store_id=v_store AND location_id=v_source;
  IF v_source_qty<>7 THEN RAISE EXCEPTION 'Source stock should be 7 after sending 5, got %',v_source_qty; END IF;
  IF EXISTS(SELECT 1 FROM public.stock WHERE product_id=v_product AND store_id=v_store
             AND location_id=v_destination AND quantity<>0) THEN
    RAISE EXCEPTION 'Destination stock changed before receipt';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.stock_movements WHERE store_id=v_store
      AND reference_id=v_transfer AND reference_type='transfer' AND type='TRANSFER_OUT' AND quantity=5) THEN
    RAISE EXCEPTION 'Transfer-out movement is missing';
  END IF;

  -- Replay of send cannot duplicate movement or journal.
  v_result:=public.send_stock_transfer(v_store,'a3000000-0000-4000-8000-000000000186',v_payload);
  IF COALESCE((v_result->>'replayed')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Send retry did not return idempotent replay';
  END IF;
  SELECT COUNT(*) INTO v_count FROM public.stock_movements
   WHERE store_id=v_store AND reference_id=v_transfer AND type='TRANSFER_OUT';
  IF v_count<>1 THEN RAISE EXCEPTION 'Send retry duplicated transfer-out movement'; END IF;

  -- An outstanding transfer prevents warehouse deactivation.
  v_rejected:=FALSE;
  BEGIN
    UPDATE public.locations SET is_active=FALSE WHERE id=v_destination AND store_id=v_store;
  EXCEPTION WHEN check_violation THEN v_rejected:=TRUE;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'Warehouse with an in-transit transfer was deactivated'; END IF;

  -- A receipt above the remaining sent quantity is rejected atomically.
  v_rejected:=FALSE;
  BEGIN
    PERFORM public.receive_stock_transfer(v_store,'a3000000-0000-4000-8000-000000000187',
      jsonb_build_object('transfer_id',v_transfer,'device_id',v_device,'device_token',v_token,
        'items',jsonb_build_array(jsonb_build_object('transfer_item_id',v_item,'quantity',6))));
  EXCEPTION WHEN OTHERS THEN v_rejected:=TRUE;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'Over-receipt was accepted'; END IF;

  -- Partial receipt is posted only to the destination and is independently idempotent.
  v_payload:=jsonb_build_object('transfer_id',v_transfer,'device_id',v_device,'device_token',v_token,
    'items',jsonb_build_array(jsonb_build_object('transfer_item_id',v_item,'quantity',2)));
  v_result:=public.receive_stock_transfer(v_store,'a3000000-0000-4000-8000-000000000188',v_payload);
  IF v_result->>'status'<>'PARTIALLY_RECEIVED' THEN RAISE EXCEPTION 'Partial receipt status incorrect: %',v_result; END IF;
  v_result:=public.receive_stock_transfer(v_store,'a3000000-0000-4000-8000-000000000188',v_payload);
  IF COALESCE((v_result->>'replayed')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Receipt retry did not return idempotent replay';
  END IF;
  SELECT quantity INTO v_dest_qty FROM public.stock
   WHERE product_id=v_product AND store_id=v_store AND location_id=v_destination;
  IF v_dest_qty<>2 THEN RAISE EXCEPTION 'Destination stock should be 2 after partial receipt, got %',v_dest_qty; END IF;

  -- Cancellation returns only the 3 unreceived units to source; received 2 stay at destination.
  v_result:=public.cancel_stock_transfer(v_store,'a3000000-0000-4000-8000-000000000189',
    jsonb_build_object('transfer_id',v_transfer,'device_id',v_device,'device_token',v_token));
  IF v_result->>'status'<>'CANCELLED' THEN RAISE EXCEPTION 'Transfer cancellation failed: %',v_result; END IF;
  SELECT quantity INTO v_source_qty FROM public.stock
   WHERE product_id=v_product AND store_id=v_store AND location_id=v_source;
  SELECT quantity INTO v_dest_qty FROM public.stock
   WHERE product_id=v_product AND store_id=v_store AND location_id=v_destination;
  IF v_source_qty<>10 OR v_dest_qty<>2 THEN
    RAISE EXCEPTION 'Cancellation balances wrong: source %, destination %',v_source_qty,v_dest_qty;
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.stock_movements WHERE store_id=v_store
      AND reference_id=v_transfer AND type='TRANSFER_RETURN' AND quantity=3) THEN
    RAISE EXCEPTION 'Unreceived transfer quantity was not returned to source';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.stock_movements WHERE store_id=v_store
      AND reference_id=v_transfer AND type='TRANSFER_IN' AND quantity=2) THEN
    RAISE EXCEPTION 'Partial receipt movement is missing';
  END IF;
  IF (SELECT sent_quantity FROM public.stock_transfer_items WHERE id=v_item)<>5
     OR (SELECT received_quantity FROM public.stock_transfer_items WHERE id=v_item)<>2
     OR (SELECT cancelled_quantity FROM public.stock_transfer_items WHERE id=v_item)<>3 THEN
    RAISE EXCEPTION 'Transfer item quantities do not reconcile';
  END IF;
  SELECT COUNT(*) INTO v_count FROM public.stock_transfer_events WHERE transfer_id=v_transfer;
  IF v_count<>4 THEN RAISE EXCEPTION 'Expected CREATED/SENT/RECEIVED/CANCELLED events, got %',v_count; END IF;
  SELECT COUNT(*) INTO v_count FROM public.journal_entries je
   JOIN public.stock_transfer_events e ON e.id=je.source_id
   WHERE e.transfer_id=v_transfer AND je.source_type='TRANSFER';
  IF v_count<>3 THEN RAISE EXCEPTION 'Expected three balanced transfer journals (send, receipt, return), got %',v_count; END IF;
  IF EXISTS(
    SELECT 1 FROM public.journal_entries je
    JOIN public.stock_transfer_events e ON e.id=je.source_id
    WHERE e.transfer_id=v_transfer AND (je.total_debit<>je.total_credit OR NOT je.is_posted)
  ) THEN RAISE EXCEPTION 'Transfer journal is not balanced and posted'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.audit_logs WHERE store_id=v_store
      AND entity_type='stock_transfers' AND entity_id=v_transfer AND action='CREATE') THEN
    RAISE EXCEPTION 'Transfer header audit event is missing';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.audit_logs WHERE store_id=v_store
      AND entity_type='stock_transfer_events' AND action='CREATE'
      AND new_values_json->>'transfer_id'=v_transfer::TEXT) THEN
    RAISE EXCEPTION 'Transfer event audit trail is missing';
  END IF;

  -- Direct PostgREST DML cannot bypass the trusted transfer RPC contract.
  IF has_table_privilege('authenticated','public.stock_transfers','INSERT')
     OR has_table_privilege('authenticated','public.stock_transfers','UPDATE')
     OR has_table_privilege('authenticated','public.stock_transfer_items','INSERT')
     OR has_table_privilege('authenticated','public.stock_transfer_events','DELETE') THEN
    RAISE EXCEPTION 'Authenticated role retains direct transfer DML privileges';
  END IF;

  -- A draft can be cancelled without inventory or accounting effects.
  v_result:=public.create_stock_transfer(v_store,'a3000000-0000-4000-8000-000000000194',
    jsonb_build_object('id','a3000000-0000-4000-8000-000000000195',
      'source_location_id',v_source,'destination_location_id',v_destination,'reason','draft cancellation',
      'device_id',v_device,'device_token',v_token,
      'items',jsonb_build_array(jsonb_build_object('product_id',v_product,'quantity',1,'unit_id','pcs'))));
  v_item:= (SELECT id FROM public.stock_transfer_items WHERE transfer_id='a3000000-0000-4000-8000-000000000195');
  v_result:=public.cancel_stock_transfer(v_store,'a3000000-0000-4000-8000-000000000196',
    jsonb_build_object('transfer_id','a3000000-0000-4000-8000-000000000195',
      'device_id',v_device,'device_token',v_token));
  IF v_result->>'status'<>'CANCELLED'
     OR EXISTS(SELECT 1 FROM public.stock_movements WHERE reference_id='a3000000-0000-4000-8000-000000000195')
     OR EXISTS(SELECT 1 FROM public.journal_entries je JOIN public.stock_transfer_events e ON e.id=je.source_id
                WHERE e.transfer_id='a3000000-0000-4000-8000-000000000195') THEN
    RAISE EXCEPTION 'Draft cancellation changed inventory or accounting';
  END IF;

  -- Sending more than unreserved stock is rejected and rolls back the complete send.
  v_result:=public.create_stock_transfer(v_store,'a3000000-0000-4000-8000-000000000197',
    jsonb_build_object('id','a3000000-0000-4000-8000-000000000198',
      'source_location_id',v_source,'destination_location_id',v_destination,'reason','excess send rejection',
      'device_id',v_device,'device_token',v_token,
      'items',jsonb_build_array(jsonb_build_object('product_id',v_product,'quantity',9,'unit_id','pcs'))));
  v_rejected:=FALSE;
  BEGIN
    PERFORM public.send_stock_transfer(v_store,'a3000000-0000-4000-8000-000000000199',
      jsonb_build_object('transfer_id','a3000000-0000-4000-8000-000000000198',
        'device_id',v_device,'device_token',v_token));
  EXCEPTION WHEN check_violation THEN v_rejected:=TRUE;
  END;
  IF NOT v_rejected
     OR (SELECT status FROM public.stock_transfers WHERE id='a3000000-0000-4000-8000-000000000198')<>'DRAFT'
     OR EXISTS(SELECT 1 FROM public.stock_movements WHERE reference_id='a3000000-0000-4000-8000-000000000198') THEN
    RAISE EXCEPTION 'Over-available send was not rejected atomically';
  END IF;

  -- Seller must not create or manage transfers.
  INSERT INTO public.users(id,auth_user_id,store_id,username,full_name,is_active)
  VALUES(v_seller,v_seller_auth,v_store,'stage3_transfer_seller','Transfer Seller',TRUE);
  INSERT INTO public.user_roles(user_id,role_id) VALUES(v_seller,'cashier');
  INSERT INTO public.devices(id,store_id,device_name,device_type,is_online)
  VALUES(v_seller_device,v_store,'Seller transfer Pull device','DESKTOP',TRUE);
  INSERT INTO public.device_credentials(device_id,store_id,user_id,registered_by,token_hash,credential_version,issued_at)
  VALUES(v_seller_device,v_store,v_seller,v_owner,
    encode(public.atack_digest(convert_to(v_seller_token,'UTF8'),'sha256'),'hex'),1,NOW());

  -- Owner Pull can see transfer headers; seller Pull cannot see them even
  -- when the seller has a valid credential for their own registered device.
  PERFORM set_config('request.jwt.claim.sub',v_owner_auth::TEXT,TRUE);
  SELECT COUNT(*) INTO v_count FROM public.get_unsynced_records(
    v_store,v_device::TEXT,'stock_transfers',0,v_token
  ) WHERE record_uuid=v_transfer;
  IF v_count<1 THEN RAISE EXCEPTION 'Owner Pull did not return the stock transfer'; END IF;

  PERFORM set_config('request.jwt.claim.sub',v_seller_auth::TEXT,TRUE);
  SELECT COUNT(*) INTO v_count FROM public.get_unsynced_records(
    v_store,v_seller_device::TEXT,'stock_transfers',0,v_seller_token
  ) WHERE record_uuid=v_transfer;
  IF v_count<>0 THEN RAISE EXCEPTION 'Seller Pull leaked an owner-only stock transfer'; END IF;
  v_rejected:=FALSE;
  BEGIN
    PERFORM public.create_stock_transfer(v_store,'a3000000-0000-4000-8000-000000000190',
      jsonb_build_object('id','a3000000-0000-4000-8000-000000000191',
        'source_location_id',v_source,'destination_location_id',v_destination,'reason','unauthorized',
        'device_id',v_device,'device_token',v_token,
        'items',jsonb_build_array(jsonb_build_object('product_id',v_product,'quantity',1,'unit_id','pcs'))));
  EXCEPTION WHEN insufficient_privilege THEN v_rejected:=TRUE;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'Seller without inventory.transfer created a transfer'; END IF;

  -- A foreign-store warehouse cannot be selected even with a valid owner token.
  PERFORM set_config('request.jwt.claim.sub',v_owner_auth::TEXT,TRUE);
  v_rejected:=FALSE;
  BEGIN
    PERFORM public.create_stock_transfer(v_store,'a3000000-0000-4000-8000-000000000192',
      jsonb_build_object('id','a3000000-0000-4000-8000-000000000193',
        'source_location_id',v_source,'destination_location_id',v_other_store_location,'reason','cross store',
        'device_id',v_device,'device_token',v_token,
        'items',jsonb_build_array(jsonb_build_object('product_id',v_product,'quantity',1,'unit_id','pcs'))));
  EXCEPTION WHEN check_violation THEN v_rejected:=TRUE;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'Cross-store destination warehouse was accepted'; END IF;
END
$transfer_test$;
ROLLBACK;
