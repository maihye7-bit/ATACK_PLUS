-- Owner base-price changes are optimistic, auditable and replay-safe.
BEGIN;

SELECT set_config(
  'request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',TRUE
);
SELECT set_config('request.jwt.claim.role','authenticated',TRUE);
SET LOCAL ROLE authenticated;

DO $product_price_regression$
DECLARE
  v_store UUID:='10000000-0000-4000-8000-000000000001';
  v_user UUID:='30000000-0000-4000-8000-000000000001';
  v_product UUID:='50000000-0000-4000-8000-000000000001';
  v_operation UUID:='98000000-0000-4000-8000-000000000071';
  v_device UUID;
  v_device_token TEXT;
  v_device_result JSONB;
  v_current NUMERIC(18,4);
  v_new NUMERIC(18,4);
  v_payload JSONB;
  v_first JSONB;
  v_replay JSONB;
  v_stale JSONB;
  v_stale_retry JSONB;
  v_error TEXT;
  v_conflict BOOLEAN:=FALSE;
BEGIN
  IF has_function_privilege(
    current_user,'public.process_product_price_update(uuid,uuid,jsonb)','EXECUTE'
  ) OR NOT has_function_privilege(
    current_user,'public.process_product_price_update(uuid,uuid,jsonb,uuid,text)','EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Authenticated owner must use the device-bound product price RPC';
  END IF;
  v_device_result:=public.register_sync_device(
    v_user,'C3 price regression device','DESKTOP'
  );
  v_device:=(v_device_result->>'device_id')::UUID;
  v_device_token:=v_device_result->>'device_token';
  IF v_device IS NULL OR v_device_token IS NULL THEN
    RAISE EXCEPTION 'Could not register the price regression device';
  END IF;
  SELECT default_sale_price INTO v_current
    FROM public.products
   WHERE id=v_product AND store_id=v_store AND is_active AND deleted_at IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product price regression fixture is missing';
  END IF;
  v_new:=v_current+1.2345;
  v_payload:=jsonb_build_object(
    'id',v_product,
    'expected_default_sale_price',v_current::TEXT,
    'default_sale_price',v_new::TEXT
  );
  v_first:=public.process_product_price_update(v_store,v_operation,v_payload,v_device,v_device_token);
  v_replay:=public.process_product_price_update(v_store,v_operation,v_payload,v_device,v_device_token);
  IF COALESCE((v_first->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_first->>'replayed')::BOOLEAN,TRUE) IS NOT FALSE
     OR COALESCE((v_replay->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_replay->>'replayed')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Product price create/replay response is invalid: %, %',
      v_first,v_replay;
  END IF;
  IF (SELECT default_sale_price FROM public.products
       WHERE id=v_product AND store_id=v_store) IS DISTINCT FROM v_new THEN
    RAISE EXCEPTION 'Product base price did not persist';
  END IF;

  -- Phase A / C3: a stale expected price is a recorded PRICE conflict, not an
  -- exception. The rejected change is not applied and the retry returns the same
  -- conflict instead of a success.
  v_stale:=public.process_product_price_update(
    v_store,'98000000-0000-4000-8000-000000000072',
    jsonb_build_object(
      'id',v_product,
      'expected_default_sale_price',v_current::TEXT,
      'default_sale_price',(v_new+2)::TEXT
    ),
    v_device,v_device_token
  );
  IF COALESCE((v_stale->>'conflict')::BOOLEAN,FALSE) IS NOT TRUE
     OR v_stale->>'conflict_type' IS DISTINCT FROM 'PRICE'
     OR COALESCE((v_stale->>'success')::BOOLEAN,TRUE) IS NOT FALSE THEN
    RAISE EXCEPTION 'Stale product price was not a PRICE conflict: %',v_stale;
  END IF;
  v_stale_retry:=public.process_product_price_update(
    v_store,'98000000-0000-4000-8000-000000000072',
    jsonb_build_object(
      'id',v_product,
      'expected_default_sale_price',v_current::TEXT,
      'default_sale_price',(v_new+2)::TEXT
    ),
    v_device,v_device_token
  );
  IF v_stale_retry->>'conflict_id' IS DISTINCT FROM v_stale->>'conflict_id'
     OR COALESCE((v_stale_retry->>'conflict')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Stale price retry was not the recorded conflict: %',v_stale_retry;
  END IF;
  IF (SELECT default_sale_price FROM public.products
      WHERE id=v_product AND store_id=v_store) IS DISTINCT FROM v_new THEN
    RAISE EXCEPTION 'Stale product price update overwrote the current value';
  END IF;

  RAISE NOTICE 'PASS: owner-only price update, idempotent replay and stale-price conflict';
END
$product_price_regression$;

ROLLBACK;
