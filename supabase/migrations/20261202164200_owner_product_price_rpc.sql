-- Owner-only base price changes use optimistic concurrency and the audited
-- products.default_sale_price field; per-unit overrides remain independent.
BEGIN;

CREATE OR REPLACE FUNCTION public.process_product_price_update(
  p_store_id UUID,
  p_operation_id UUID,
  p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,extensions,public,pg_temp
AS $process_product_price_update$
DECLARE
  v_product UUID:=NULLIF(p_payload->>'id','')::UUID;
  v_expected NUMERIC:=NULLIF(p_payload->>'expected_default_sale_price','')::NUMERIC;
  v_new NUMERIC:=NULLIF(p_payload->>'default_sale_price','')::NUMERIC;
  v_actor UUID;
  v_replay BOOLEAN;
  v_current NUMERIC(18,4);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE='28000';
  END IF;
  SELECT u.id INTO v_actor
    FROM public.users u
    JOIN public.user_roles ur ON ur.user_id=u.id AND ur.role_id='owner'
   WHERE u.auth_user_id=auth.uid() AND u.store_id=p_store_id AND u.is_active;
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Only the active store owner may change product prices'
      USING ERRCODE='42501';
  END IF;
  IF v_product IS NULL OR v_expected IS NULL OR v_new IS NULL THEN
    RAISE EXCEPTION 'Product, expected price and new price are required'
      USING ERRCODE='22023';
  END IF;
  IF v_expected<0 OR v_new<0
     OR v_expected<>trunc(v_expected,4) OR v_new<>trunc(v_new,4)
     OR v_expected>=100000000000000 OR v_new>=100000000000000 THEN
    RAISE EXCEPTION 'Product prices must be non-negative with at most four decimals'
      USING ERRCODE='22003';
  END IF;

  SELECT c.already_processed INTO v_replay
    FROM public._claim_business_operation(
      p_store_id,p_operation_id,'product_price_update',v_product,p_payload,'products.write'
    ) c;
  IF v_replay THEN
    RETURN jsonb_build_object(
      'success',TRUE,'replayed',TRUE,'product_id',v_product,
      'previous_price',v_expected,'default_sale_price',v_new
    );
  END IF;

  SELECT p.default_sale_price INTO v_current
    FROM public.products p
   WHERE p.id=v_product AND p.store_id=p_store_id
     AND p.is_active AND p.deleted_at IS NULL
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active product was not found in the owner store'
      USING ERRCODE='42501';
  END IF;
  IF v_current IS DISTINCT FROM v_expected THEN
    RAISE EXCEPTION 'Product base price changed since it was loaded'
      USING ERRCODE='40001';
  END IF;

  UPDATE public.products
     SET default_sale_price=v_new
   WHERE id=v_product AND store_id=p_store_id;

  RETURN jsonb_build_object(
    'success',TRUE,'replayed',FALSE,'product_id',v_product,
    'previous_price',v_current,'default_sale_price',v_new
  );
END;
$process_product_price_update$;

REVOKE ALL ON FUNCTION public.process_product_price_update(UUID,UUID,JSONB)
  FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.process_product_price_update(UUID,UUID,JSONB)
  TO authenticated;

COMMIT;
