-- Product-specific unit configuration is owner-only, idempotent and optimistic.
BEGIN;

INSERT INTO public.products(
  id,store_id,name,primary_unit_id,default_sale_price,is_active
) VALUES (
  '50000000-0000-4000-8000-000000000092',
  '10000000-0000-4000-8000-000000000001',
  'Product unit regression fixture','pcs',10,TRUE
);
INSERT INTO public.users(id,auth_user_id,store_id,username,full_name,is_active)
VALUES (
  '99200000-0000-4000-8000-000000000001',
  '20200000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000001',
  'product_unit_regression_seller','Product Unit Regression Seller',TRUE
);
INSERT INTO public.user_roles(user_id,role_id)
VALUES ('99200000-0000-4000-8000-000000000001','cashier');

SELECT set_config(
  'request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',TRUE
);
SELECT set_config('request.jwt.claim.role','authenticated',TRUE);
SET LOCAL ROLE authenticated;

DO $product_unit_regression$
DECLARE
  v_store UUID:='10000000-0000-4000-8000-000000000001';
  v_product UUID:='50000000-0000-4000-8000-000000000092';
  v_unit UUID:='51000000-0000-4000-8000-000000000092';
  v_create_operation UUID:='98000000-0000-4000-8000-000000000073';
  v_update_operation UUID:='98000000-0000-4000-8000-000000000074';
  v_stale_operation UUID:='98000000-0000-4000-8000-000000000075';
  v_payload JSONB;
  v_first JSONB;
  v_replay JSONB;
  v_error TEXT;
  v_conflict BOOLEAN:=FALSE;
  v_seller_denied BOOLEAN:=FALSE;
BEGIN
  IF NOT has_function_privilege(
    current_user,'public.process_product_unit_upsert(uuid,uuid,jsonb)','EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Authenticated owner cannot execute product unit RPC';
  END IF;

  v_payload:=jsonb_build_object(
    'id',v_unit,'product_id',v_product,'unit_id','box',
    'expected_exists',FALSE,'expected_conversion_factor',NULL,
    'expected_sale_price',NULL,'expected_purchase_price',NULL,
    'conversion_factor','12.000000','sale_price','100.0000',
    'purchase_price','60.0000'
  );
  v_first:=public.process_product_unit_upsert(v_store,v_create_operation,v_payload);
  v_replay:=public.process_product_unit_upsert(v_store,v_create_operation,v_payload);
  IF COALESCE((v_first->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_first->>'replayed')::BOOLEAN,TRUE) IS NOT FALSE
     OR COALESCE((v_replay->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_replay->>'replayed')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Product unit create/replay response is invalid: %, %',
      v_first,v_replay;
  END IF;

  v_payload:=jsonb_build_object(
    'id',v_unit,'product_id',v_product,'unit_id','box',
    'expected_exists',TRUE,'expected_conversion_factor','12.000000',
    'expected_sale_price','100.0000','expected_purchase_price','60.0000',
    'conversion_factor','24.000000','sale_price','190.0000',
    'purchase_price','110.0000'
  );
  v_first:=public.process_product_unit_upsert(
    v_store,v_update_operation,v_payload
  );
  IF COALESCE((v_first->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_first->>'replayed')::BOOLEAN,TRUE) IS NOT FALSE THEN
    RAISE EXCEPTION 'Product unit update response is invalid: %',v_first;
  END IF;

  BEGIN
    PERFORM public.process_product_unit_upsert(
      v_store,v_stale_operation,jsonb_build_object(
        'id',v_unit,'product_id',v_product,'unit_id','box',
        'expected_exists',TRUE,'expected_conversion_factor','12.000000',
        'expected_sale_price','100.0000','expected_purchase_price','60.0000',
        'conversion_factor','48.000000','sale_price','380.0000',
        'purchase_price','220.0000'
      )
    );
  EXCEPTION WHEN serialization_failure THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%changed since it was loaded%' THEN RAISE; END IF;
    v_conflict:=TRUE;
  END;
  IF NOT v_conflict OR NOT EXISTS (
    SELECT 1 FROM public.product_units
     WHERE id=v_unit AND product_id=v_product AND unit_id='box'
       AND conversion_factor=24 AND sale_price=190 AND purchase_price=110
  ) THEN
    RAISE EXCEPTION 'Stale product unit update overwrote current values';
  END IF;

  PERFORM set_config(
    'request.jwt.claim.sub','20200000-0000-4000-8000-000000000001',TRUE
  );
  BEGIN
    PERFORM public.process_product_unit_upsert(
      v_store,'98000000-0000-4000-8000-000000000076',
      jsonb_build_object(
        'id',v_unit,'product_id',v_product,'unit_id','box',
        'expected_exists',TRUE,'expected_conversion_factor','24.000000',
        'expected_sale_price','190.0000','expected_purchase_price','110.0000',
        'conversion_factor','48.000000','sale_price','380.0000',
        'purchase_price','220.0000'
      )
    );
  EXCEPTION WHEN insufficient_privilege THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%Only the active store owner%' THEN RAISE; END IF;
    v_seller_denied:=TRUE;
  END;
  IF NOT v_seller_denied THEN
    RAISE EXCEPTION 'Seller was allowed to change a product unit or unit price';
  END IF;

  RAISE NOTICE 'PASS: owner unit create/update, idempotency, stale conflict and seller denial';
END
$product_unit_regression$;

ROLLBACK;
