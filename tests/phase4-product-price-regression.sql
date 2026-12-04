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
  v_product UUID:='50000000-0000-4000-8000-000000000001';
  v_operation UUID:='98000000-0000-4000-8000-000000000071';
  v_current NUMERIC(18,4);
  v_new NUMERIC(18,4);
  v_payload JSONB;
  v_first JSONB;
  v_replay JSONB;
  v_error TEXT;
  v_conflict BOOLEAN:=FALSE;
BEGIN
  IF NOT has_function_privilege(
    current_user,'public.process_product_price_update(uuid,uuid,jsonb)','EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Authenticated owner cannot execute product price RPC';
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
  v_first:=public.process_product_price_update(v_store,v_operation,v_payload);
  v_replay:=public.process_product_price_update(v_store,v_operation,v_payload);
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

  BEGIN
    PERFORM public.process_product_price_update(
      v_store,'98000000-0000-4000-8000-000000000072',
      jsonb_build_object(
        'id',v_product,
        'expected_default_sale_price',v_current::TEXT,
        'default_sale_price',(v_new+2)::TEXT
      )
    );
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%changed since it was loaded%' THEN
      RAISE;
    END IF;
    v_conflict:=TRUE;
  END;
  IF NOT v_conflict OR (SELECT default_sale_price FROM public.products
      WHERE id=v_product AND store_id=v_store) IS DISTINCT FROM v_new THEN
    RAISE EXCEPTION 'Stale product price update overwrote the current value';
  END IF;

  RAISE NOTICE 'PASS: owner-only price update, idempotent replay and stale-price conflict';
END
$product_price_regression$;

ROLLBACK;
