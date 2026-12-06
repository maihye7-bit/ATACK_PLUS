-- Product-specific unit conversions and price overrides are owner-managed.
-- Expected values guard conversion and money updates against offline races.
BEGIN;

CREATE OR REPLACE FUNCTION public.process_product_unit_upsert(
  p_store_id UUID,
  p_operation_id UUID,
  p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,extensions,public,pg_temp
AS $process_product_unit_upsert$
DECLARE
  v_unit_row UUID:=NULLIF(p_payload->>'id','')::UUID;
  v_product UUID:=NULLIF(p_payload->>'product_id','')::UUID;
  v_unit TEXT:=NULLIF(BTRIM(p_payload->>'unit_id'),'');
  v_expected_exists BOOLEAN:=COALESCE((p_payload->>'expected_exists')::BOOLEAN,FALSE);
  v_expected_factor NUMERIC:=NULLIF(p_payload->>'expected_conversion_factor','')::NUMERIC;
  v_expected_sale NUMERIC:=NULLIF(p_payload->>'expected_sale_price','')::NUMERIC;
  v_expected_purchase NUMERIC:=NULLIF(p_payload->>'expected_purchase_price','')::NUMERIC;
  v_factor NUMERIC:=NULLIF(p_payload->>'conversion_factor','')::NUMERIC;
  v_sale NUMERIC:=NULLIF(p_payload->>'sale_price','')::NUMERIC;
  v_purchase NUMERIC:=NULLIF(p_payload->>'purchase_price','')::NUMERIC;
  v_actor UUID;
  v_replay BOOLEAN;
  v_primary_unit TEXT;
  v_current_id UUID;
  v_current_factor NUMERIC(18,6);
  v_current_sale NUMERIC(18,4);
  v_current_purchase NUMERIC(18,4);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE='28000';
  END IF;
  SELECT u.id INTO v_actor
    FROM public.users u
    JOIN public.user_roles ur ON ur.user_id=u.id AND ur.role_id='owner'
   WHERE u.auth_user_id=auth.uid() AND u.store_id=p_store_id AND u.is_active;
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Only the active store owner may configure product units'
      USING ERRCODE='42501';
  END IF;
  IF v_unit_row IS NULL OR v_product IS NULL OR v_unit IS NULL
     OR v_factor IS NULL OR v_factor<=0
     OR v_factor<>trunc(v_factor,6) OR v_factor>=1000000000000
     OR (v_sale IS NOT NULL AND
         (v_sale<0 OR v_sale<>trunc(v_sale,4) OR v_sale>=100000000000000))
     OR (v_purchase IS NOT NULL AND
         (v_purchase<0 OR v_purchase<>trunc(v_purchase,4)
          OR v_purchase>=100000000000000)) THEN
    RAISE EXCEPTION 'Product unit conversion or prices are invalid'
      USING ERRCODE='22023';
  END IF;

  SELECT c.already_processed INTO v_replay
    FROM public._claim_business_operation(
      p_store_id,p_operation_id,'product_unit_upsert',v_unit_row,p_payload,'products.write'
    ) c;
  IF v_replay THEN
    RETURN jsonb_build_object(
      'success',TRUE,'replayed',TRUE,'product_unit_id',v_unit_row,
      'product_id',v_product,'unit_id',v_unit
    );
  END IF;

  SELECT p.primary_unit_id INTO v_primary_unit
    FROM public.products p
   WHERE p.id=v_product AND p.store_id=p_store_id
     AND p.is_active AND p.deleted_at IS NULL
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active product was not found in the owner store'
      USING ERRCODE='42501';
  END IF;
  IF v_unit=v_primary_unit OR NOT EXISTS (
    SELECT 1 FROM public.units u WHERE u.id=v_unit AND u.is_active
  ) THEN
    RAISE EXCEPTION 'Secondary unit must be active and differ from the primary unit'
      USING ERRCODE='23514';
  END IF;

  SELECT pu.id,pu.conversion_factor,pu.sale_price,pu.purchase_price
    INTO v_current_id,v_current_factor,v_current_sale,v_current_purchase
    FROM public.product_units pu
   WHERE pu.product_id=v_product AND pu.unit_id=v_unit
   FOR UPDATE;

  IF v_expected_exists THEN
    IF v_current_id IS DISTINCT FROM v_unit_row
       OR v_current_factor IS DISTINCT FROM v_expected_factor
       OR v_current_sale IS DISTINCT FROM v_expected_sale
       OR v_current_purchase IS DISTINCT FROM v_expected_purchase THEN
      RAISE EXCEPTION 'Product unit changed since it was loaded'
        USING ERRCODE='40001';
    END IF;
    UPDATE public.product_units
       SET conversion_factor=v_factor,sale_price=v_sale,purchase_price=v_purchase
     WHERE id=v_unit_row AND product_id=v_product AND unit_id=v_unit;
  ELSE
    IF v_current_id IS NOT NULL THEN
      RAISE EXCEPTION 'Product unit was added by another operation'
        USING ERRCODE='40001';
    END IF;
    INSERT INTO public.product_units(
      id,product_id,unit_id,conversion_factor,sale_price,purchase_price,
      is_primary,is_default
    ) VALUES (
      v_unit_row,v_product,v_unit,v_factor,v_sale,v_purchase,FALSE,FALSE
    );
  END IF;

  RETURN jsonb_build_object(
    'success',TRUE,'replayed',FALSE,'product_unit_id',v_unit_row,
    'product_id',v_product,'unit_id',v_unit
  );
END;
$process_product_unit_upsert$;

REVOKE ALL ON FUNCTION public.process_product_unit_upsert(UUID,UUID,JSONB)
  FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.process_product_unit_upsert(UUID,UUID,JSONB)
  TO authenticated;

COMMIT;
