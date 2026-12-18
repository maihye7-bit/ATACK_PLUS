-- Phase A / C4.1 corrective regression.
-- Self-contained fixtures; everything rolls back.
-- Runs all application function calls as the authenticated role.
\set ON_ERROR_STOP on

BEGIN;

-- Test trigger used to force specific SQLSTATE errors inside apply_outbox_operation.
CREATE OR REPLACE FUNCTION pg_temp.c41c_raise_sqlstate()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $c41c_trigger$
DECLARE
  v_code TEXT := NULLIF(current_setting('c41c.test_sqlstate', TRUE), '');
BEGIN
  IF current_setting('c41c.check_lock_order', TRUE) = 'on' THEN
    -- A row locked FOR UPDATE by this transaction carries the current xid in
    -- xmax. This proves the lock is held before the target row is written.
    IF NOT EXISTS (
      SELECT 1 FROM public.store_sync_counters c
       WHERE c.store_id = NEW.store_id
         AND c.xmax = txid_current()::TEXT::xid
    ) THEN
      RAISE EXCEPTION 'C4.1c lock order: store_sync_counters lock missing before target write';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM public.sync_outbox o
       WHERE o.store_id = NEW.store_id
         AND o.status = 'IN_PROGRESS'
    ) THEN
      RAISE EXCEPTION 'C4.1c lock order: sync_outbox row is not IN_PROGRESS before target write';
    END IF;
  END IF;
  IF v_code IS NOT NULL THEN
    RAISE EXCEPTION 'forced C4.1 corrective SQLSTATE %', v_code USING ERRCODE = v_code;
  END IF;
  RETURN NEW;
END;
$c41c_trigger$;

CREATE OR REPLACE FUNCTION pg_temp.c41c_check_outbox_counter_order()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $c41c_outbox_counter_trigger$
BEGIN
  IF current_setting('c41c.check_lock_order', TRUE) = 'on' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.store_sync_counters c
       WHERE c.store_id = NEW.store_id
         AND c.xmax = txid_current()::TEXT::xid
    ) THEN
      RAISE EXCEPTION 'C4.1c lock order: store_sync_counters lock missing before Outbox row write';
    END IF;
  END IF;
  RETURN NEW;
END;
$c41c_outbox_counter_trigger$;

CREATE OR REPLACE FUNCTION pg_temp.c41c_check_conflict_lock_order()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $c41c_conflict_trigger$
BEGIN
  IF current_setting('c41c.check_lock_order', TRUE) = 'on' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.store_sync_counters c
       WHERE c.store_id = NEW.store_id
         AND c.xmax = txid_current()::TEXT::xid
    ) THEN
      RAISE EXCEPTION 'C4.1c lock order: store_sync_counters lock missing before conflict target write';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM public.sync_conflicts sc
       WHERE sc.store_id = NEW.store_id
         AND sc.xmax = txid_current()::TEXT::xid
    ) THEN
      RAISE EXCEPTION 'C4.1c lock order: sync_conflicts row lock missing before conflict target write';
    END IF;
  END IF;
  RETURN NEW;
END;
$c41c_conflict_trigger$;

DROP TRIGGER IF EXISTS trg_test_c41c_outbox_sqlstate ON public.categories;
CREATE TRIGGER trg_test_c41c_outbox_sqlstate
BEFORE INSERT ON public.categories
FOR EACH ROW EXECUTE FUNCTION pg_temp.c41c_raise_sqlstate();

DROP TRIGGER IF EXISTS trg_test_c41c_conflict_lock_order ON public.categories;
CREATE TRIGGER trg_test_c41c_conflict_lock_order
BEFORE UPDATE ON public.categories
FOR EACH ROW EXECUTE FUNCTION pg_temp.c41c_check_conflict_lock_order();

DROP TRIGGER IF EXISTS trg_test_c41c_outbox_counter_order ON public.sync_outbox;
CREATE TRIGGER trg_test_c41c_outbox_counter_order
BEFORE UPDATE ON public.sync_outbox
FOR EACH ROW EXECUTE FUNCTION pg_temp.c41c_check_outbox_counter_order();

-- Fixtures as the database owner (not the application role).
DO $c41c_fixtures$
DECLARE
  v_store_a UUID := 'c4200000-0000-4000-8000-000000000001';
  v_store_b UUID := 'c4200000-0000-4000-8000-000000000002';
  v_store_c UUID := 'c4200000-0000-4000-8000-000000000003';
  v_owner_a UUID := 'c4200000-0000-4000-8000-000000000011';
  v_owner_b UUID := 'c4200000-0000-4000-8000-000000000012';
  v_seller_a UUID := 'c4200000-0000-4000-8000-000000000013';
  v_owner_c UUID := 'c4200000-0000-4000-8000-000000000014';
  v_seller_c UUID := 'c4200000-0000-4000-8000-000000000015';
  v_owner_a_auth UUID := 'c4200000-0000-4000-8000-000000000091';
  v_owner_b_auth UUID := 'c4200000-0000-4000-8000-000000000092';
  v_seller_a_auth UUID := 'c4200000-0000-4000-8000-000000000093';
  v_owner_c_auth UUID := 'c4200000-0000-4000-8000-000000000094';
  v_seller_c_auth UUID := 'c4200000-0000-4000-8000-000000000095';
  v_cat_a UUID := 'c4200000-0000-4000-8000-0000000000b1';
  v_conflict_a UUID := 'c4200000-0000-4000-8000-0000000000c1';
  v_conflict_c UUID := 'c4200000-0000-4000-8000-0000000000c2';
  v_outbox_c UUID := 'c4200000-0000-4000-8000-0000000000d1';
  v_device_c UUID := 'c4200000-0000-4000-8000-0000000000e1';
  v_loc_main TEXT;
  v_loc_b TEXT;
BEGIN
  INSERT INTO public.stores(id,name) VALUES
    (v_store_a,'C4.1c Store A'),
    (v_store_b,'C4.1c Store B'),
    (v_store_c,'C4.1c Store C');

  INSERT INTO public.users(id,auth_user_id,store_id,username,full_name,is_active) VALUES
    (v_owner_a,v_owner_a_auth,v_store_a,'c41c_owner_a','Owner A',TRUE),
    (v_seller_a,v_seller_a_auth,v_store_a,'c41c_seller_a','Seller A',TRUE),
    (v_owner_b,v_owner_b_auth,v_store_b,'c41c_owner_b','Owner B',TRUE),
    (v_owner_c,v_owner_c_auth,v_store_c,'c41c_owner_c','Owner C',TRUE),
    (v_seller_c,v_seller_c_auth,v_store_c,'c41c_seller_c','Seller C',TRUE);

  INSERT INTO public.user_roles(user_id,role_id) VALUES
    (v_owner_a,'owner'),(v_seller_a,'cashier'),(v_owner_b,'owner'),(v_owner_c,'owner'),(v_seller_c,'cashier');

  SELECT l.id INTO v_loc_main
    FROM public.locations l
   WHERE l.store_id=v_store_a AND l.is_default=TRUE AND l.is_active=TRUE
   LIMIT 1;
  IF v_loc_main IS NULL THEN
    RAISE EXCEPTION 'C4.1c fixture: default location missing for store A';
  END IF;
  SELECT l.id INTO v_loc_b
    FROM public.locations l
   WHERE l.store_id=v_store_b AND l.is_default=TRUE AND l.is_active=TRUE
   LIMIT 1;
  IF v_loc_b IS NULL THEN
    RAISE EXCEPTION 'C4.1c fixture: default location missing for store B';
  END IF;

  INSERT INTO public.locations(id,store_id,code,name,is_default,is_active)
  VALUES ('c4200000-0000-4000-8000-000000000061',v_store_a,'secondary','C4.1c Secondary',FALSE,TRUE);

  INSERT INTO public.products(id,store_id,name,primary_unit_id,cost_price,default_sale_price,is_active) VALUES
    ('c4200000-0000-4000-8000-000000000021',v_store_a,'C4.1c p_prov','pcs',5,10,TRUE),
    ('c4200000-0000-4000-8000-000000000022',v_store_a,'C4.1c p_nomove','pcs',5,10,TRUE),
    ('c4200000-0000-4000-8000-000000000023',v_store_a,'C4.1c p_noout','pcs',5,10,TRUE),
    ('c4200000-0000-4000-8000-000000000024',v_store_a,'C4.1c p_qty','pcs',5,10,TRUE),
    ('c4200000-0000-4000-8000-000000000025',v_store_a,'C4.1c p_wrongloc','pcs',5,10,TRUE),
    ('c4200000-0000-4000-8000-000000000026',v_store_a,'C4.1c p_unit','pcs',5,10,TRUE),
    ('c4200000-0000-4000-8000-000000000027',v_store_a,'C4.1c p_multi','pcs',5,10,TRUE),
    ('c4200000-0000-4000-8000-000000000028',v_store_b,'C4.1c p_b','pcs',5,10,TRUE);

  -- Invoice triggers validate the actor against auth.uid(); set the owner claim per store.
  PERFORM set_config('request.jwt.claim.sub', v_owner_a_auth::TEXT, TRUE);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', TRUE);

  INSERT INTO public.invoices(id,store_id,invoice_number,type,invoice_date,subtotal,discount_total,tax_total,total_amount,paid_amount,remaining_amount,status,created_by) VALUES
    ('c4200000-0000-4000-8000-000000000031',v_store_a,'C41C-P','SALE',now(),20,0,0,20,0,20,'OPEN',v_owner_a),
    ('c4200000-0000-4000-8000-000000000032',v_store_a,'C41C-Q','SALE',now(),20,0,0,20,0,20,'OPEN',v_owner_a),
    ('c4200000-0000-4000-8000-000000000033',v_store_a,'C41C-N','SALE',now(),10,0,0,10,0,10,'OPEN',v_owner_a),
    ('c4200000-0000-4000-8000-000000000034',v_store_a,'C41C-O','SALE',now(),20,0,0,20,0,20,'OPEN',v_owner_a),
    ('c4200000-0000-4000-8000-000000000035',v_store_a,'C41C-W','SALE',now(),10,0,0,10,0,10,'OPEN',v_owner_a),
    ('c4200000-0000-4000-8000-000000000036',v_store_a,'C41C-U','SALE',now(),10,0,0,10,0,10,'OPEN',v_owner_a),
    ('c4200000-0000-4000-8000-000000000037',v_store_a,'C41C-M','SALE',now(),10,0,0,10,0,10,'OPEN',v_owner_a);

  INSERT INTO public.invoice_items(id,invoice_id,product_id,quantity,quantity_unit_id,unit_price,cost_per_unit,discount_amount,tax_rate,tax_amount,line_total) VALUES
    ('c4200000-0000-4000-8000-000000000041','c4200000-0000-4000-8000-000000000031','c4200000-0000-4000-8000-000000000021',2,'pcs',10,5,0,0,0,20),
    ('c4200000-0000-4000-8000-000000000042','c4200000-0000-4000-8000-000000000032','c4200000-0000-4000-8000-000000000024',2,'pcs',10,5,0,0,0,20),
    ('c4200000-0000-4000-8000-000000000043','c4200000-0000-4000-8000-000000000033','c4200000-0000-4000-8000-000000000022',1,'pcs',10,5,0,0,0,10),
    ('c4200000-0000-4000-8000-000000000044','c4200000-0000-4000-8000-000000000034','c4200000-0000-4000-8000-000000000023',1,'pcs',10,5,0,0,0,10),
    ('c4200000-0000-4000-8000-000000000045','c4200000-0000-4000-8000-000000000034','c4200000-0000-4000-8000-000000000021',1,'pcs',10,5,0,0,0,10),
    ('c4200000-0000-4000-8000-000000000046','c4200000-0000-4000-8000-000000000035','c4200000-0000-4000-8000-000000000025',1,'pcs',10,5,0,0,0,10),
    ('c4200000-0000-4000-8000-000000000047','c4200000-0000-4000-8000-000000000036','c4200000-0000-4000-8000-000000000026',1,'pcs',10,5,0,0,0,10),
    ('c4200000-0000-4000-8000-000000000048','c4200000-0000-4000-8000-000000000037','c4200000-0000-4000-8000-000000000027',1,'pcs',10,5,0,0,0,10);

  INSERT INTO public.stock_movements(product_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,reference_id,reference_type,reason,user_id) VALUES
    -- PROVABLE
    ('c4200000-0000-4000-8000-000000000021',v_loc_main,'OUT',2,'pcs',5,10,'c4200000-0000-4000-8000-000000000031','invoice','sale',v_owner_a),
    -- QUANTITY_MISMATCH (3 instead of 2)
    ('c4200000-0000-4000-8000-000000000024',v_loc_main,'OUT',3,'pcs',5,15,'c4200000-0000-4000-8000-000000000032','invoice','sale',v_owner_a),
    -- invoice 034 has one valid OUT movement for p_prov and none for p_noout
    ('c4200000-0000-4000-8000-000000000021',v_loc_main,'OUT',1,'pcs',5,5,'c4200000-0000-4000-8000-000000000034','invoice','sale',v_owner_a),
    -- WRONG_REFERENCE: non-default location
    ('c4200000-0000-4000-8000-000000000025','c4200000-0000-4000-8000-000000000061','OUT',1,'pcs',5,5,'c4200000-0000-4000-8000-000000000035','invoice','sale',v_owner_a),
    -- UNIT_MISMATCH: movement unit is not the product base unit
    ('c4200000-0000-4000-8000-000000000026',v_loc_main,'OUT',1,'box',5,5,'c4200000-0000-4000-8000-000000000036','invoice','sale',v_owner_a),
    -- MULTIPLE_CANDIDATES: two OUT movements for the same product in one invoice
    ('c4200000-0000-4000-8000-000000000027',v_loc_main,'OUT',1,'pcs',5,5,'c4200000-0000-4000-8000-000000000037','invoice','sale',v_owner_a),
    ('c4200000-0000-4000-8000-000000000027',v_loc_main,'OUT',1,'pcs',5,5,'c4200000-0000-4000-8000-000000000037','invoice','sale',v_owner_a);

  -- Store B fixtures under its own owner claim.
  PERFORM set_config('request.jwt.claim.sub', v_owner_b_auth::TEXT, TRUE);
  INSERT INTO public.invoices(id,store_id,invoice_number,type,invoice_date,subtotal,discount_total,tax_total,total_amount,paid_amount,remaining_amount,status,created_by) VALUES
    ('c4200000-0000-4000-8000-000000000038',v_store_b,'C41C-B','SALE',now(),10,0,0,10,0,10,'OPEN',v_owner_b);
  INSERT INTO public.invoice_items(id,invoice_id,product_id,quantity,quantity_unit_id,unit_price,cost_per_unit,discount_amount,tax_rate,tax_amount,line_total) VALUES
    ('c4200000-0000-4000-8000-000000000049','c4200000-0000-4000-8000-000000000038','c4200000-0000-4000-8000-000000000028',1,'pcs',10,5,0,0,0,10);
  INSERT INTO public.stock_movements(product_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,reference_id,reference_type,reason,user_id) VALUES
    ('c4200000-0000-4000-8000-000000000028',v_loc_b,'OUT',1,'pcs',5,5,'c4200000-0000-4000-8000-000000000038','invoice','sale',v_owner_b);

  -- Pre-existing idempotency identity with a different payload for the ATK01 case.
  INSERT INTO public.processed_operations(store_id,operation_id,operation_type,entity_table,entity_uuid,payload_hash)
  VALUES (v_store_a,'c4220000-0000-4000-8000-0000000000a2','sync_insert','categories',
          'c4200000-0000-4000-8000-0000000000a9','deliberately-different-payload');

  -- Store C starts without a counter row so rollback behavior can be proven.
  DELETE FROM public.store_sync_counters WHERE store_id=v_store_c;

  -- Lock-order fixtures: one category target and one DUPLICATE conflict in
  -- store A, plus one conflict and one Outbox row in store C (no counter row).
  INSERT INTO public.categories(id,store_id,name,is_active)
  VALUES (v_cat_a,v_store_a,'C4.1c conflict before',TRUE);

  INSERT INTO public.sync_conflicts(
    id,store_id,table_name,record_uuid,conflict_type,
    local_record_json,remote_record_json,resolution_status
  ) VALUES
    (v_conflict_a,v_store_a,'categories',v_cat_a,'DUPLICATE',
     jsonb_build_object('id',v_cat_a,'store_id',v_store_a,'name','C4.1c conflict after'),
     jsonb_build_object('id',v_cat_a,'store_id',v_store_a,'name','C4.1c conflict before'),
     'PENDING'),
    (v_conflict_c,v_store_c,'categories','c4200000-0000-4000-8000-0000000000b2','DUPLICATE',
     jsonb_build_object('id','c4200000-0000-4000-8000-0000000000b2','store_id',v_store_c,'name','C4.1c store C after'),
     jsonb_build_object('id','c4200000-0000-4000-8000-0000000000b2','store_id',v_store_c,'name','C4.1c store C before'),
     'PENDING');

  INSERT INTO public.devices(id,store_id,device_name,device_type)
  VALUES (v_device_c,v_store_c,'C4.1c Store C device','DESKTOP');

  INSERT INTO public.sync_outbox(
    id,store_id,device_id,table_name,operation,record_uuid,
    idempotency_key,record_json,payload_hash,status
  ) VALUES (
    v_outbox_c,v_store_c,v_device_c::TEXT,'categories','INSERT',
    'c4200000-0000-4000-8000-0000000000b3',
    'c4220000-0000-4000-8000-0000000000d1',
    jsonb_build_object('id','c4200000-0000-4000-8000-0000000000b3','store_id',v_store_c,'name','C4.1c store C outbox'),
    'not-used-before-auth-check','PENDING'
  );
END
$c41c_fixtures$;

-- ---------------------------------------------------------------------------
-- 1. Outbox classification as authenticated (via the credential-bound wrapper).
-- ---------------------------------------------------------------------------
SET LOCAL ROLE authenticated;

DO $c41c_outbox_authenticated$
DECLARE
  v_store UUID := 'c4200000-0000-4000-8000-000000000001';
  v_owner UUID := 'c4200000-0000-4000-8000-000000000011';
  v_owner_auth UUID := 'c4200000-0000-4000-8000-000000000091';
  v_codes TEXT[] := ARRAY['40001','40P01','55P03','57P01','53000','08006'];
  v_device_result JSONB;
  v_device TEXT;
  v_token TEXT;
  v_index INTEGER := 0;
  v_code TEXT;
  v_record UUID;
  v_key UUID;
  v_outbox UUID;
  v_first_outbox UUID;
  v_result JSONB;
BEGIN
  IF current_user <> 'authenticated' THEN
    RAISE EXCEPTION 'C4.1c Outbox test must run as authenticated, got %', current_user;
  END IF;
  PERFORM set_config('request.jwt.claim.sub', v_owner_auth::TEXT, TRUE);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', TRUE);
  IF public.current_user_store_id() IS DISTINCT FROM v_store THEN
    RAISE EXCEPTION 'C4.1c Outbox test resolved the wrong store';
  END IF;

  v_device_result := public.register_sync_device(v_owner,'C4.1c Outbox device','DESKTOP');
  v_device := v_device_result->>'device_id';
  v_token := v_device_result->>'device_token';
  IF v_device IS NULL OR v_token IS NULL THEN
    RAISE EXCEPTION 'C4.1c Outbox test could not register a device';
  END IF;

  FOREACH v_code IN ARRAY v_codes LOOP
    v_index := v_index + 1;
    v_record := ('c4210000-0000-4000-8000-' || lpad(v_index::TEXT,12,'0'))::UUID;
    v_key := ('c4220000-0000-4000-8000-' || lpad(v_index::TEXT,12,'0'))::UUID;
    v_outbox := public.create_outbox_entry(
      v_store, v_device, 'categories', 'INSERT', v_record, v_key,
      jsonb_build_object('id',v_record,'store_id',v_store,
        'name','C4.1c transient ' || v_code,'is_active',TRUE),
      v_token
    );
    IF v_index = 1 THEN
      v_first_outbox := v_outbox;
    END IF;
    PERFORM set_config('c41c.test_sqlstate', v_code, TRUE);
    v_result := public.apply_outbox_operation(v_outbox, v_device, v_token);
    IF COALESCE((v_result->>'success')::BOOLEAN, TRUE) IS NOT FALSE
       OR COALESCE((v_result->>'retryable')::BOOLEAN, FALSE) IS NOT TRUE
       OR v_result->>'error_code' IS DISTINCT FROM v_code THEN
      RAISE EXCEPTION 'C4.1c transient SQLSTATE % was misclassified: %', v_code, v_result;
    END IF;
  END LOOP;

  -- Clear the injected failure and retry the first entry: it must succeed
  -- without having consumed retry budget. The categories trigger checks that
  -- the counter and Outbox row locks are held before the target write.
  PERFORM set_config('c41c.test_sqlstate', '', TRUE);
  PERFORM set_config('c41c.check_lock_order', 'on', TRUE);
  v_result := public.apply_outbox_operation(v_first_outbox, v_device, v_token);
  PERFORM set_config('c41c.check_lock_order', 'off', TRUE);
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'C4.1c retry after transient failure did not succeed: %', v_result;
  END IF;

  -- Permanent failure remains terminal.
  v_record := 'c4210000-0000-4000-8000-000000000020';
  v_key := 'c4220000-0000-4000-8000-000000000020';
  v_outbox := public.create_outbox_entry(
    v_store, v_device, 'categories', 'INSERT', v_record, v_key,
    jsonb_build_object('id',v_record,'store_id',v_store,
      'name','C4.1c permanent','is_active',TRUE),
    v_token
  );
  PERFORM set_config('c41c.test_sqlstate', 'P0001', TRUE);
  v_result := public.apply_outbox_operation(v_outbox, v_device, v_token);
  IF COALESCE((v_result->>'success')::BOOLEAN, TRUE) IS NOT FALSE
     OR COALESCE((v_result->>'retryable')::BOOLEAN, TRUE) IS NOT FALSE
     OR v_result->>'error_code' IS DISTINCT FROM 'P0001' THEN
    RAISE EXCEPTION 'C4.1c permanent SQLSTATE was misclassified: %', v_result;
  END IF;

  -- ATK01 idempotency identity collision maps to IDEMPOTENCY_CONFLICT.
  PERFORM set_config('c41c.test_sqlstate', '', TRUE);
  v_record := 'c4210000-0000-4000-8000-0000000000a1';
  v_key := 'c4220000-0000-4000-8000-0000000000a2';
  v_outbox := public.create_outbox_entry(
    v_store, v_device, 'categories', 'INSERT', v_record, v_key,
    jsonb_build_object('id',v_record,'store_id',v_store,
      'name','C4.1c idempotency conflict','is_active',TRUE),
    v_token
  );
  v_result := public.apply_outbox_operation(v_outbox, v_device, v_token);
  IF COALESCE((v_result->>'success')::BOOLEAN, TRUE) IS NOT FALSE
     OR COALESCE((v_result->>'conflict')::BOOLEAN, FALSE) IS NOT TRUE
     OR v_result->>'error_code' IS DISTINCT FROM 'IDEMPOTENCY_CONFLICT' THEN
    RAISE EXCEPTION 'C4.1c ATK01 idempotency conflict was misclassified: %', v_result;
  END IF;
END
$c41c_outbox_authenticated$;

RESET ROLE;

DO $c41c_outbox_state$
DECLARE
  v_store UUID := 'c4200000-0000-4000-8000-000000000001';
  v_pending INTEGER;
  v_synced INTEGER;
  v_permanent_failed INTEGER;
  v_conflict_failed INTEGER;
  v_src TEXT;
  v_cfg TEXT[];
BEGIN
  SELECT count(*) INTO v_synced
    FROM public.sync_outbox
   WHERE store_id=v_store
     AND idempotency_key='c4220000-0000-4000-8000-000000000001'
     AND status='SYNCED' AND retry_count=0;
  IF v_synced <> 1 THEN
    RAISE EXCEPTION 'C4.1c first transient entry was not SYNCED with retry_count 0';
  END IF;

  SELECT count(*) INTO v_pending
    FROM public.sync_outbox
   WHERE store_id=v_store
     AND idempotency_key IN (
       'c4220000-0000-4000-8000-000000000002',
       'c4220000-0000-4000-8000-000000000003',
       'c4220000-0000-4000-8000-000000000004',
       'c4220000-0000-4000-8000-000000000005',
       'c4220000-0000-4000-8000-000000000006'
     )
     AND status='PENDING' AND retry_count=0;
  IF v_pending <> 5 THEN
    RAISE EXCEPTION 'C4.1c expected 5 PENDING transient entries with retry_count 0, got %', v_pending;
  END IF;

  SELECT count(*) INTO v_permanent_failed
    FROM public.sync_outbox
   WHERE store_id=v_store
     AND idempotency_key='c4220000-0000-4000-8000-000000000020'
     AND status='FAILED' AND retry_count=1;
  IF v_permanent_failed <> 1 THEN
    RAISE EXCEPTION 'C4.1c permanent failure was not FAILED with retry_count 1';
  END IF;

  SELECT count(*) INTO v_conflict_failed
    FROM public.sync_outbox
   WHERE store_id=v_store
     AND idempotency_key='c4220000-0000-4000-8000-0000000000a2'
     AND status='FAILED' AND retry_count=1;
  IF v_conflict_failed <> 1 THEN
    RAISE EXCEPTION 'C4.1c idempotency conflict was not FAILED with retry_count 1';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.categories
    WHERE id='c4210000-0000-4000-8000-000000000001' AND store_id=v_store) THEN
    RAISE EXCEPTION 'C4.1c retried entry did not persist its category';
  END IF;
  IF EXISTS (SELECT 1 FROM public.categories
    WHERE id IN ('c4210000-0000-4000-8000-000000000020',
                 'c4210000-0000-4000-8000-0000000000a1')
      AND store_id=v_store) THEN
    RAISE EXCEPTION 'C4.1c failed/conflict entry unexpectedly inserted a category';
  END IF;

  -- Function contract and privilege assertions.
  SELECT p.prosrc, p.proconfig INTO v_src, v_cfg
    FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname='public' AND p.proname='apply_outbox_operation' AND p.pronargs=1;
  IF v_src IS NULL
     OR position('_lock_store_sync_counter' in v_src)=0
     OR position('ATK01' in v_src)=0
     OR position('IDEMPOTENCY_CONFLICT' in v_src)=0
     OR position('40P01' in v_src)=0
     OR position('''retryable''' in v_src)=0 THEN
    RAISE EXCEPTION 'C4.1c apply_outbox_operation lost the lock or transient classification';
  END IF;
  -- Lock order: identity/permission checks, then counter, then Outbox row.
  IF position('Authentication required' in v_src)=0
     OR position('_lock_store_sync_counter' in v_src) < position('Authentication required' in v_src)
     OR position('WHERE id = p_outbox_id FOR UPDATE' in v_src)=0
     OR position('WHERE id = p_outbox_id FOR UPDATE' in v_src) < position('_lock_store_sync_counter' in v_src) THEN
    RAISE EXCEPTION 'C4.1c apply_outbox_operation lock order is wrong';
  END IF;
  IF NOT ('search_path=pg_catalog, public, pg_temp' = ANY(COALESCE(v_cfg,ARRAY[]::TEXT[]))) THEN
    RAISE EXCEPTION 'C4.1c apply_outbox_operation search_path is not restricted';
  END IF;
  IF has_function_privilege('authenticated','public.apply_outbox_operation(uuid)','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.apply_outbox_operation(uuid,text,text)','EXECUTE')
     OR NOT has_function_privilege('service_role','public.apply_outbox_operation(uuid)','EXECUTE')
     OR has_function_privilege('anon','public.apply_outbox_operation(uuid,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'C4.1c apply_outbox_operation grants are wrong';
  END IF;
  IF has_function_privilege('authenticated','public._lock_store_sync_counter(uuid)','EXECUTE')
     OR has_function_privilege('anon','public._lock_store_sync_counter(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'C4.1c _lock_store_sync_counter must stay internal';
  END IF;

  -- resolve_sync_conflict lock order: identity/permission checks, then
  -- counter, then conflict row, then target row.
  SELECT p.prosrc INTO v_src
    FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname='public' AND p.proname='resolve_sync_conflict' AND p.pronargs=5;
  IF v_src IS NULL
     OR position('_lock_store_sync_counter' in v_src)=0
     OR position('Authenticated store membership required' in v_src)=0
     OR position('sync.manage permission required' in v_src)=0
     OR position('_lock_store_sync_counter' in v_src) < position('Authenticated store membership required' in v_src)
     OR position('_lock_store_sync_counter' in v_src) < position('sync.manage permission required' in v_src)
     OR position('FOR UPDATE' in v_src)=0
     OR position('FOR UPDATE' in v_src) < position('_lock_store_sync_counter' in v_src) THEN
    RAISE EXCEPTION 'C4.1c resolve_sync_conflict lock order is wrong';
  END IF;
  IF has_function_privilege('authenticated','public.resolve_sync_conflict(uuid,text,uuid,text,jsonb)','EXECUTE') IS NOT TRUE
     OR has_function_privilege('anon','public.resolve_sync_conflict(uuid,text,uuid,text,jsonb)','EXECUTE') THEN
    RAISE EXCEPTION 'C4.1c resolve_sync_conflict grants are wrong';
  END IF;
END
$c41c_outbox_state$;

-- ---------------------------------------------------------------------------
-- 2. Preflight classifications and isolation, as authenticated.
-- ---------------------------------------------------------------------------
SET LOCAL ROLE authenticated;

DO $c41c_preflight_authenticated$
DECLARE
  v_store_a UUID := 'c4200000-0000-4000-8000-000000000001';
  v_store_b UUID := 'c4200000-0000-4000-8000-000000000002';
  v_owner_a_auth UUID := 'c4200000-0000-4000-8000-000000000091';
  v_owner_b_auth UUID := 'c4200000-0000-4000-8000-000000000092';
  v_seller_a_auth UUID := 'c4200000-0000-4000-8000-000000000093';
  v_nonmember_auth UUID := 'c4200000-0000-4000-8000-000000000099';
  v_inv_prov UUID := 'c4200000-0000-4000-8000-000000000031';
  v_inv_qty UUID := 'c4200000-0000-4000-8000-000000000032';
  v_inv_nomove UUID := 'c4200000-0000-4000-8000-000000000033';
  v_inv_noout UUID := 'c4200000-0000-4000-8000-000000000034';
  v_inv_wrongloc UUID := 'c4200000-0000-4000-8000-000000000035';
  v_inv_unit UUID := 'c4200000-0000-4000-8000-000000000036';
  v_inv_multi UUID := 'c4200000-0000-4000-8000-000000000037';
  v_inv_b UUID := 'c4200000-0000-4000-8000-000000000038';
  v_item_prov UUID := 'c4200000-0000-4000-8000-000000000041';
  v_item_qty UUID := 'c4200000-0000-4000-8000-000000000042';
  v_item_noout UUID := 'c4200000-0000-4000-8000-000000000044';
  v_item_noout_prov UUID := 'c4200000-0000-4000-8000-000000000045';
  v_item_wrongloc UUID := 'c4200000-0000-4000-8000-000000000046';
  v_item_unit UUID := 'c4200000-0000-4000-8000-000000000047';
  v_item_multi UUID := 'c4200000-0000-4000-8000-000000000048';
  v_item_b UUID := 'c4200000-0000-4000-8000-000000000049';
  v_loc_main TEXT;
  v_row_count INTEGER;
  v_moves_before_md5 TEXT;
  v_moves_after_md5 TEXT;
  v_moves_before_count INTEGER;
  v_moves_after_count INTEGER;
  v_inv_before_md5 TEXT;
  v_inv_after_md5 TEXT;
  v_inv_before_count INTEGER;
  v_inv_after_count INTEGER;
  v_items_before_md5 TEXT;
  v_items_after_md5 TEXT;
  v_items_before_count INTEGER;
  v_items_after_count INTEGER;
  v_denied BOOLEAN;
BEGIN
  IF current_user <> 'authenticated' THEN
    RAISE EXCEPTION 'C4.1c Preflight test must run as authenticated, got %', current_user;
  END IF;
  PERFORM set_config('request.jwt.claim.sub', v_owner_a_auth::TEXT, TRUE);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', TRUE);

  IF NOT public.has_store_permission(v_store_a,'inventory.adjust')
     OR NOT public.has_store_permission(v_store_a,'sales.read') THEN
    RAISE EXCEPTION 'C4.1c owner fixture lacks required Preflight permissions';
  END IF;

  SELECT l.id INTO v_loc_main
    FROM public.locations l
   WHERE l.store_id=v_store_a AND l.is_default=TRUE AND l.is_active=TRUE
   LIMIT 1;

  SELECT md5(COALESCE(string_agg(t::TEXT,'|' ORDER BY t.id),'')), count(*)
    INTO v_moves_before_md5, v_moves_before_count
    FROM public.stock_movements t WHERE t.store_id=v_store_a;
  SELECT md5(COALESCE(string_agg(t::TEXT,'|' ORDER BY t.id),'')), count(*)
    INTO v_inv_before_md5, v_inv_before_count
    FROM public.invoices t WHERE t.store_id=v_store_a;
  SELECT md5(COALESCE(string_agg(t::TEXT,'|' ORDER BY t.id),'')), count(*)
    INTO v_items_before_md5, v_items_before_count
    FROM public.invoice_items t
    JOIN public.invoices i ON i.id=t.invoice_id
   WHERE i.store_id=v_store_a;

  -- Total rows: 8 (7 invoices, invoice 034 has two items).
  SELECT count(*) INTO v_row_count
    FROM public.preflight_invoice_stock_links(v_store_a);
  IF v_row_count <> 8 THEN
    RAISE EXCEPTION 'C4.1c expected 8 Preflight rows, got %', v_row_count;
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.preflight_invoice_stock_links(v_store_a) r
     WHERE r.invoice_id=v_inv_b
  ) THEN
    RAISE EXCEPTION 'C4.1c Preflight leaked store B invoice into store A';
  END IF;

  -- 1. PROVABLE
  IF NOT EXISTS (
    SELECT 1 FROM public.preflight_invoice_stock_links(v_store_a) r
     WHERE r.invoice_id=v_inv_prov AND r.invoice_item_id=v_item_prov
       AND r.classification='PROVABLE' AND r.reason_code IS NULL
       AND r.movement_id IS NOT NULL AND r.location_id=v_loc_main
  ) THEN
    RAISE EXCEPTION 'C4.1c PROVABLE not classified';
  END IF;

  -- 2. QUANTITY_MISMATCH
  IF NOT EXISTS (
    SELECT 1 FROM public.preflight_invoice_stock_links(v_store_a) r
     WHERE r.invoice_id=v_inv_qty AND r.invoice_item_id=v_item_qty
       AND r.classification='BLOCKED' AND r.reason_code='QUANTITY_MISMATCH'
  ) THEN
    RAISE EXCEPTION 'C4.1c QUANTITY_MISMATCH not classified';
  END IF;

  -- 3. NO_MOVEMENT (invoice-level; item id is NULL)
  IF NOT EXISTS (
    SELECT 1 FROM public.preflight_invoice_stock_links(v_store_a) r
     WHERE r.invoice_id=v_inv_nomove AND r.invoice_item_id IS NULL
       AND r.classification='BLOCKED' AND r.reason_code='NO_MOVEMENT'
  ) THEN
    RAISE EXCEPTION 'C4.1c NO_MOVEMENT not classified';
  END IF;

  -- 4. NO_OUT_MOVEMENT_FOR_ITEM (and the other item on the same invoice is PROVABLE)
  IF NOT EXISTS (
    SELECT 1 FROM public.preflight_invoice_stock_links(v_store_a) r
     WHERE r.invoice_id=v_inv_noout AND r.invoice_item_id=v_item_noout
       AND r.classification='BLOCKED' AND r.reason_code='NO_OUT_MOVEMENT_FOR_ITEM'
  ) THEN
    RAISE EXCEPTION 'C4.1c NO_OUT_MOVEMENT_FOR_ITEM not classified';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.preflight_invoice_stock_links(v_store_a) r
     WHERE r.invoice_id=v_inv_noout AND r.invoice_item_id=v_item_noout_prov
       AND r.classification='PROVABLE' AND r.reason_code IS NULL
  ) THEN
    RAISE EXCEPTION 'C4.1c second item on invoice 034 was not PROVABLE';
  END IF;

  -- 5. WRONG_REFERENCE (movement at a non-default location)
  IF NOT EXISTS (
    SELECT 1 FROM public.preflight_invoice_stock_links(v_store_a) r
     WHERE r.invoice_id=v_inv_wrongloc AND r.invoice_item_id=v_item_wrongloc
       AND r.classification='BLOCKED' AND r.reason_code='WRONG_REFERENCE'
  ) THEN
    RAISE EXCEPTION 'C4.1c WRONG_REFERENCE not classified';
  END IF;

  -- 6. UNIT_MISMATCH (movement unit is not the product base unit)
  IF NOT EXISTS (
    SELECT 1 FROM public.preflight_invoice_stock_links(v_store_a) r
     WHERE r.invoice_id=v_inv_unit AND r.invoice_item_id=v_item_unit
       AND r.classification='BLOCKED' AND r.reason_code='UNIT_MISMATCH'
  ) THEN
    RAISE EXCEPTION 'C4.1c UNIT_MISMATCH not classified';
  END IF;

  -- 7. MULTIPLE_CANDIDATES (two OUT movements for the same product)
  IF NOT EXISTS (
    SELECT 1 FROM public.preflight_invoice_stock_links(v_store_a) r
     WHERE r.invoice_id=v_inv_multi AND r.invoice_item_id=v_item_multi
       AND r.classification='BLOCKED' AND r.reason_code='MULTIPLE_CANDIDATES'
  ) THEN
    RAISE EXCEPTION 'C4.1c MULTIPLE_CANDIDATES not classified';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.preflight_invoice_stock_links(v_store_a) r
     WHERE r.classification NOT IN ('PROVABLE','BLOCKED')
  ) THEN
    RAISE EXCEPTION 'C4.1c Preflight returned an unknown classification';
  END IF;

  -- Read-only: nothing changed in stock_movements, invoices or invoice_items.
  SELECT md5(COALESCE(string_agg(t::TEXT,'|' ORDER BY t.id),'')), count(*)
    INTO v_moves_after_md5, v_moves_after_count
    FROM public.stock_movements t WHERE t.store_id=v_store_a;
  SELECT md5(COALESCE(string_agg(t::TEXT,'|' ORDER BY t.id),'')), count(*)
    INTO v_inv_after_md5, v_inv_after_count
    FROM public.invoices t WHERE t.store_id=v_store_a;
  SELECT md5(COALESCE(string_agg(t::TEXT,'|' ORDER BY t.id),'')), count(*)
    INTO v_items_after_md5, v_items_after_count
    FROM public.invoice_items t
    JOIN public.invoices i ON i.id=t.invoice_id
   WHERE i.store_id=v_store_a;
  IF v_moves_before_md5 IS DISTINCT FROM v_moves_after_md5
     OR v_moves_before_count IS DISTINCT FROM v_moves_after_count
     OR v_inv_before_md5 IS DISTINCT FROM v_inv_after_md5
     OR v_inv_before_count IS DISTINCT FROM v_inv_after_count
     OR v_items_before_md5 IS DISTINCT FROM v_items_after_md5
     OR v_items_before_count IS DISTINCT FROM v_items_after_count THEN
    RAISE EXCEPTION 'C4.1c Preflight modified business rows';
  END IF;

  -- Store isolation: owner A cannot inspect store B.
  v_denied := FALSE;
  BEGIN
    PERFORM count(*) FROM public.preflight_invoice_stock_links(v_store_b);
  EXCEPTION WHEN SQLSTATE '42501' THEN
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1c owner A could call Preflight for store B';
  END IF;

  -- Owner B sees only store B and cannot inspect store A.
  PERFORM set_config('request.jwt.claim.sub', v_owner_b_auth::TEXT, TRUE);
  SELECT count(*) INTO v_row_count
    FROM public.preflight_invoice_stock_links(v_store_b);
  IF v_row_count <> 1 THEN
    RAISE EXCEPTION 'C4.1c expected 1 Preflight row for store B, got %', v_row_count;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.preflight_invoice_stock_links(v_store_b) r
     WHERE r.invoice_id=v_inv_b AND r.invoice_item_id=v_item_b
       AND r.classification='PROVABLE' AND r.reason_code IS NULL
  ) THEN
    RAISE EXCEPTION 'C4.1c store B PROVABLE not classified';
  END IF;
  v_denied := FALSE;
  BEGIN
    PERFORM count(*) FROM public.preflight_invoice_stock_links(v_store_a);
  EXCEPTION WHEN SQLSTATE '42501' THEN
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1c owner B could call Preflight for store A';
  END IF;

  -- Authenticated non-member is rejected.
  PERFORM set_config('request.jwt.claim.sub', v_nonmember_auth::TEXT, TRUE);
  v_denied := FALSE;
  BEGIN
    PERFORM count(*) FROM public.preflight_invoice_stock_links(v_store_a);
  EXCEPTION WHEN SQLSTATE '42501' THEN
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1c non-member could call Preflight';
  END IF;

  -- Active seller without inventory.adjust is rejected, even with sales.read.
  PERFORM set_config('request.jwt.claim.sub', v_seller_a_auth::TEXT, TRUE);
  IF NOT public.has_store_permission(v_store_a,'sales.read')
     OR public.has_store_permission(v_store_a,'inventory.adjust') THEN
    RAISE EXCEPTION 'C4.1c seller fixture does not have the expected permissions';
  END IF;
  v_denied := FALSE;
  BEGIN
    PERFORM count(*) FROM public.preflight_invoice_stock_links(v_store_a);
  EXCEPTION WHEN SQLSTATE '42501' THEN
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1c seller without inventory.adjust could call Preflight';
  END IF;

  -- Restore owner context and confirm owner A still passes after denials.
  PERFORM set_config('request.jwt.claim.sub', v_owner_a_auth::TEXT, TRUE);
  PERFORM count(*) FROM public.preflight_invoice_stock_links(v_store_a);
END
$c41c_preflight_authenticated$;

-- ---------------------------------------------------------------------------
-- 2b. resolve_sync_conflict lock order: auth and permission checks run before
--     the counter lock; the target write sees the counter and conflict locks.
-- ---------------------------------------------------------------------------
DO $c41c_resolve_lock_order$
DECLARE
  v_store_a UUID := 'c4200000-0000-4000-8000-000000000001';
  v_owner_a UUID := 'c4200000-0000-4000-8000-000000000011';
  v_owner_a_auth UUID := 'c4200000-0000-4000-8000-000000000091';
  v_seller_c UUID := 'c4200000-0000-4000-8000-000000000015';
  v_seller_c_auth UUID := 'c4200000-0000-4000-8000-000000000095';
  v_cat_a UUID := 'c4200000-0000-4000-8000-0000000000b1';
  v_conflict_a UUID := 'c4200000-0000-4000-8000-0000000000c1';
  v_conflict_c UUID := 'c4200000-0000-4000-8000-0000000000c2';
  v_result JSONB;
  v_name TEXT;
  v_denied BOOLEAN;
  v_msg TEXT;
BEGIN
  IF current_user <> 'authenticated' THEN
    RAISE EXCEPTION 'C4.1c resolve lock order test must run as authenticated, got %', current_user;
  END IF;

  -- Caller from another store: rejected before the counter lock.
  PERFORM set_config('request.jwt.claim.sub', v_owner_a_auth::TEXT, TRUE);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', TRUE);
  v_denied := FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      v_conflict_c, 'ACCEPT_LOCAL', v_owner_a, 'C4.1c unauthorized store check', NULL);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    IF v_msg = 'Authenticated store membership required' THEN
      v_denied := TRUE;
    END IF;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1c resolve_sync_conflict did not reject a caller from another store';
  END IF;

  -- Active member without sync.manage: rejected before the counter lock.
  PERFORM set_config('request.jwt.claim.sub', v_seller_c_auth::TEXT, TRUE);
  v_denied := FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      v_conflict_c, 'ACCEPT_LOCAL', v_seller_c, 'C4.1c unauthorized permission check', NULL);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    IF v_msg = 'sync.manage permission required' THEN
      v_denied := TRUE;
    END IF;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1c resolve_sync_conflict did not reject a caller without sync.manage';
  END IF;

  -- Owner A resolves the store A conflict. The categories UPDATE trigger
  -- checks that the counter and conflict row locks are held before the write.
  PERFORM set_config('request.jwt.claim.sub', v_owner_a_auth::TEXT, TRUE);
  PERFORM set_config('c41c.check_lock_order', 'on', TRUE);
  v_result := public.resolve_sync_conflict(
    v_conflict_a, 'ACCEPT_LOCAL', v_owner_a, 'C4.1c lock order resolution', NULL);
  PERFORM set_config('c41c.check_lock_order', 'off', TRUE);
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'C4.1c resolve_sync_conflict lock order resolution failed: %', v_result;
  END IF;
  SELECT c.name INTO v_name
    FROM public.categories c
   WHERE c.id = v_cat_a AND c.store_id = v_store_a;
  IF v_name IS DISTINCT FROM 'C4.1c conflict after' THEN
    RAISE EXCEPTION 'C4.1c resolve_sync_conflict did not update the target category';
  END IF;
END
$c41c_resolve_lock_order$;

-- ---------------------------------------------------------------------------
-- 3. Lock rollback: a failed authenticated write leaves no counter row.
-- ---------------------------------------------------------------------------
DO $c41c_lock_authenticated$
DECLARE
  v_store_c UUID := 'c4200000-0000-4000-8000-000000000003';
  v_owner_c_auth UUID := 'c4200000-0000-4000-8000-000000000094';
  v_denied BOOLEAN := FALSE;
BEGIN
  IF current_user <> 'authenticated' THEN
    RAISE EXCEPTION 'C4.1c lock rollback test must run as authenticated, got %', current_user;
  END IF;
  PERFORM set_config('request.jwt.claim.sub', v_owner_c_auth::TEXT, TRUE);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', TRUE);
  BEGIN
    -- Valid permission and code; the duplicate 'main' code fails after the lock.
    PERFORM public.create_store_location(v_store_c,'main','C4.1c duplicate rollback',FALSE);
  EXCEPTION WHEN unique_violation THEN
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1c duplicate location code did not fail';
  END IF;
END
$c41c_lock_authenticated$;

RESET ROLE;

DO $c41c_lock_rollback_assertions$
DECLARE
  v_store_c UUID := 'c4200000-0000-4000-8000-000000000003';
  v_outbox_c UUID := 'c4200000-0000-4000-8000-0000000000d1';
  v_forced BOOLEAN := FALSE;
  v_denied BOOLEAN := FALSE;
  v_msg TEXT;
BEGIN
  -- Unauthenticated apply_outbox_operation: rejected before the counter lock.
  PERFORM set_config('request.jwt.claim.sub', '', TRUE);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', TRUE);
  BEGIN
    PERFORM public.apply_outbox_operation(v_outbox_c);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    IF v_msg = 'Authentication required' THEN
      v_denied := TRUE;
    END IF;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1c unauthenticated apply_outbox_operation was not rejected before the counter lock';
  END IF;

  IF EXISTS (SELECT 1 FROM public.store_sync_counters WHERE store_id=v_store_c) THEN
    RAISE EXCEPTION 'C4.1c failed authenticated operation left a store_sync_counters row';
  END IF;
  IF EXISTS (SELECT 1 FROM public.locations
    WHERE store_id=v_store_c AND name='C4.1c duplicate rollback') THEN
    RAISE EXCEPTION 'C4.1c failed authenticated operation left a locations row';
  END IF;

  -- Direct helper failure: the lazily inserted counter row must roll back.
  BEGIN
    PERFORM public._lock_store_sync_counter(v_store_c);
    RAISE EXCEPTION 'forced C4.1c helper rollback' USING ERRCODE='P0001';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    NULL;
  END;
  IF EXISTS (SELECT 1 FROM public.store_sync_counters WHERE store_id=v_store_c) THEN
    RAISE EXCEPTION 'C4.1c lock helper left a counter row after rollback';
  END IF;

  -- Direct helper success inside a subtransaction: visible then rolled back.
  BEGIN
    PERFORM public._lock_store_sync_counter(v_store_c);
    IF NOT EXISTS (SELECT 1 FROM public.store_sync_counters WHERE store_id=v_store_c) THEN
      RAISE EXCEPTION 'C4.1c lock helper did not create a counter row' USING ERRCODE='P0004';
    END IF;
    v_forced := TRUE;
    RAISE EXCEPTION 'forced C4.1c helper rollback after lock' USING ERRCODE='P0001';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    NULL;
  END;
  IF NOT v_forced THEN
    RAISE EXCEPTION 'C4.1c helper success rollback marker was not reached';
  END IF;
  IF EXISTS (SELECT 1 FROM public.store_sync_counters WHERE store_id=v_store_c) THEN
    RAISE EXCEPTION 'C4.1c lock helper state survived rollback';
  END IF;
END
$c41c_lock_rollback_assertions$;

-- Preflight contract checks that do not need the application role.
DO $c41c_preflight_contract$
DECLARE
  v_src TEXT;
  v_cfg TEXT[];
  v_volatile "char";
  v_secdef BOOLEAN;
BEGIN
  SELECT p.prosrc, p.proconfig, p.provolatile, p.prosecdef
    INTO v_src, v_cfg, v_volatile, v_secdef
    FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname='public' AND p.proname='preflight_invoice_stock_links' AND p.pronargs=1;
  IF v_src IS NULL OR v_volatile<>'s' OR NOT v_secdef THEN
    RAISE EXCEPTION 'C4.1c Preflight must be STABLE SECURITY DEFINER';
  END IF;
  IF position('inventory.adjust' in v_src)=0 OR position('sales.read' in v_src)=0 THEN
    RAISE EXCEPTION 'C4.1c Preflight is missing its explicit permission scope';
  END IF;
  IF NOT ('search_path=pg_catalog, public, pg_temp' = ANY(COALESCE(v_cfg,ARRAY[]::TEXT[]))) THEN
    RAISE EXCEPTION 'C4.1c Preflight search_path is not restricted';
  END IF;
  IF NOT has_function_privilege('authenticated','public.preflight_invoice_stock_links(uuid)','EXECUTE')
     OR has_function_privilege('anon','public.preflight_invoice_stock_links(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'C4.1c Preflight grants are wrong';
  END IF;
END
$c41c_preflight_contract$;

DROP TRIGGER IF EXISTS trg_test_c41c_outbox_sqlstate ON public.categories;
DROP TRIGGER IF EXISTS trg_test_c41c_conflict_lock_order ON public.categories;
DROP TRIGGER IF EXISTS trg_test_c41c_outbox_counter_order ON public.sync_outbox;

ROLLBACK;
