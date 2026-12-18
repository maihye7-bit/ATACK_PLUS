\set ON_ERROR_STOP on

BEGIN;

DO $c4_1_regression$
DECLARE
  v_store UUID := 'c4100000-0000-4000-8000-000000000001';
  v_owner UUID := 'c4100000-0000-4000-8000-000000000011';
  v_owner_auth UUID := 'c4100000-0000-4000-8000-000000000091';
  v_other_store UUID := 'c4100000-0000-4000-8000-000000000002';
  v_other_auth UUID := 'c4100000-0000-4000-8000-000000000092';
  v_other_owner UUID := 'c4100000-0000-4000-8000-000000000012';
  v_product UUID := 'c4100000-0000-4000-8000-000000000021';
  v_product2 UUID := 'c4100000-0000-4000-8000-000000000022';
  v_invoice_provable UUID := 'c4100000-0000-4000-8000-000000000031';
  v_invoice_blocked UUID := 'c4100000-0000-4000-8000-000000000032';
  v_invoice_nomove UUID := 'c4100000-0000-4000-8000-000000000033';
  v_item_provable UUID := 'c4100000-0000-4000-8000-000000000041';
  v_item_blocked UUID := 'c4100000-0000-4000-8000-000000000042';
  v_loc TEXT;
  v_count INTEGER;
  v_result RECORD;
  v_before_count INTEGER;
  v_after_count INTEGER;
BEGIN
  -- Fixtures
  INSERT INTO public.stores(id,name) VALUES (v_store,'C4.1 Store'),(v_other_store,'C4.1 Other');
  INSERT INTO public.users(id,auth_user_id,store_id,username,full_name,is_active) VALUES
    (v_owner,v_owner_auth,v_store,'c41_owner','Owner',TRUE),
    (v_other_owner,v_other_auth,v_other_store,'c41_other','OtherOwner',TRUE);
  INSERT INTO public.user_roles(user_id,role_id) VALUES (v_owner,'owner'),(v_other_owner,'owner');
  INSERT INTO public.products(id,store_id,name,primary_unit_id,cost_price,default_sale_price,is_active) VALUES
    (v_product,v_store,'P1','pcs',5,10,TRUE),
    (v_product2,v_store,'P2','pcs',5,10,TRUE);
  SELECT id INTO v_loc FROM public.locations WHERE store_id=v_store AND is_default;

  -- Auth context as owner (must be set before invoice_items inserts)
  PERFORM set_config('request.jwt.claim.sub',v_owner_auth::TEXT,TRUE);
  PERFORM set_config('request.jwt.claim.role','authenticated',TRUE);

  -- Invoice with a provable movement: 2 pcs, movement 2 pcs base
  INSERT INTO public.invoices(id,store_id,invoice_number,type,invoice_date,subtotal,discount_total,tax_total,total_amount,paid_amount,remaining_amount,status,created_by)
  VALUES (v_invoice_provable,v_store,'C41-INV-P','SALE',now(),20,0,0,20,0,20,'OPEN',v_owner);
  INSERT INTO public.invoice_items(id,invoice_id,product_id,quantity,quantity_unit_id,unit_price,cost_per_unit,discount_amount,tax_rate,tax_amount,line_total)
  VALUES (v_item_provable,v_invoice_provable,v_product,2,'pcs',10,5,0,0,0,20);
  INSERT INTO public.stock_movements(product_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,reference_id,reference_type,reason,user_id)
  VALUES (v_product,v_loc,'OUT',2,'pcs',5,10,v_invoice_provable,'invoice','sale',v_owner);

  -- Invoice with blocked movement: quantity mismatch (3 vs 2)
  INSERT INTO public.invoices(id,store_id,invoice_number,type,invoice_date,subtotal,discount_total,tax_total,total_amount,paid_amount,remaining_amount,status,created_by)
  VALUES (v_invoice_blocked,v_store,'C41-INV-B','SALE',now(),20,0,0,20,0,20,'OPEN',v_owner);
  INSERT INTO public.invoice_items(id,invoice_id,product_id,quantity,quantity_unit_id,unit_price,cost_per_unit,discount_amount,tax_rate,tax_amount,line_total)
  VALUES (v_item_blocked,v_invoice_blocked,v_product,2,'pcs',10,5,0,0,0,20);
  INSERT INTO public.stock_movements(product_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,reference_id,reference_type,reason,user_id)
  VALUES (v_product,v_loc,'OUT',3,'pcs',5,15,v_invoice_blocked,'invoice','sale',v_owner);

  -- Invoice with no movement
  INSERT INTO public.invoices(id,store_id,invoice_number,type,invoice_date,subtotal,discount_total,tax_total,total_amount,paid_amount,remaining_amount,status,created_by)
  VALUES (v_invoice_nomove,v_store,'C41-INV-N','SALE',now(),10,0,0,10,0,10,'OPEN',v_owner);
  INSERT INTO public.invoice_items(id,invoice_id,product_id,quantity,quantity_unit_id,unit_price,cost_per_unit,discount_amount,tax_rate,tax_amount,line_total)
  VALUES (gen_random_uuid(),v_invoice_nomove,v_product2,1,'pcs',10,5,0,0,0,10);

  -- Preflight is read-only: count rows before
  SELECT count(*) INTO v_before_count FROM public.stock_movements WHERE store_id=v_store;

  -- Run preflight
  -- PROVABLE case
  IF NOT EXISTS (
    SELECT 1 FROM public.preflight_invoice_stock_links(v_store) r
     WHERE r.invoice_id=v_invoice_provable
       AND r.invoice_item_id=v_item_provable
       AND r.classification='PROVABLE'
       AND r.reason_code IS NULL
  ) THEN
    RAISE EXCEPTION 'C4.1: provable case not classified PROVABLE';
  END IF;

  -- QUANTITY_MISMATCH case
  IF NOT EXISTS (
    SELECT 1 FROM public.preflight_invoice_stock_links(v_store) r
     WHERE r.invoice_id=v_invoice_blocked
       AND r.reason_code='QUANTITY_MISMATCH'
       AND r.classification='BLOCKED'
  ) THEN
    RAISE EXCEPTION 'C4.1: quantity mismatch not detected';
  END IF;

  -- NO_MOVEMENT case
  IF NOT EXISTS (
    SELECT 1 FROM public.preflight_invoice_stock_links(v_store) r
     WHERE r.invoice_id=v_invoice_nomove
       AND r.reason_code='NO_MOVEMENT'
       AND r.classification='BLOCKED'
  ) THEN
    RAISE EXCEPTION 'C4.1: no-movement invoice not detected';
  END IF;

  -- Preflight is read-only: count rows after
  SELECT count(*) INTO v_after_count FROM public.stock_movements WHERE store_id=v_store;
  IF v_before_count IS DISTINCT FROM v_after_count THEN
    RAISE EXCEPTION 'C4.1: Preflight mutated stock_movements';
  END IF;

  -- No stock_movements were linked (invoice_item_id column doesn't exist yet, so
  -- nothing to link; verify movements unchanged by checking count and no new rows)
  -- Store isolation: other store preflight returns nothing for this store's invoices
  PERFORM set_config('request.jwt.claim.sub',v_other_auth::TEXT,TRUE);
  IF EXISTS (
    SELECT 1 FROM public.preflight_invoice_stock_links(v_other_store) r
     WHERE r.invoice_id IN (v_invoice_provable,v_invoice_blocked,v_invoice_nomove)
  ) THEN
    RAISE EXCEPTION 'C4.1: preflight leaked across stores';
  END IF;

  -- Restore owner context
  PERFORM set_config('request.jwt.claim.sub',v_owner_auth::TEXT,TRUE);

  -- Permission: authenticated owner can execute preflight
  IF NOT has_function_privilege('authenticated','public.preflight_invoice_stock_links(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'C4.1: authenticated lacks preflight execute';
  END IF;

  -- _lock_store_sync_counter exists and is internal
  IF has_function_privilege('authenticated','public._lock_store_sync_counter(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'C4.1: _lock_store_sync_counter must not be executable by authenticated';
  END IF;

  -- Lock ordering sanity: calling _lock_store_sync_counter twice in same tx is safe
  PERFORM public._lock_store_sync_counter(v_store);
  PERFORM public._lock_store_sync_counter(v_store);

  RAISE NOTICE 'C4.1 preflight and lock ordering regression passed';
END
$c4_1_regression$;

ROLLBACK;
