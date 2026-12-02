-- Authenticated-role business RPC regression.
-- Fixtures are created by phase2-business-regression.sql; this test deliberately
-- switches from the PostgreSQL migration owner to the actual authenticated role.
BEGIN;

SELECT set_config('request.jwt.claim.sub',
  '20000000-0000-4000-8000-000000000001', TRUE);
SELECT set_config('request.jwt.claim.role','authenticated',TRUE);
SET LOCAL ROLE authenticated;

DO $authenticated_business_rpc$
DECLARE
  v_store UUID := '10000000-0000-4000-8000-000000000001';
  v_product UUID := '50000000-0000-4000-8000-000000000001';
  v_invoice UUID := '80000000-0000-4000-8000-000000000099';
  v_operation UUID := '60000000-0000-4000-8000-000000000099';
  v_user UUID := '30000000-0000-4000-8000-000000000001';
  v_device_result JSONB;
  v_device UUID;
  v_device_token TEXT;
  v_payload JSONB;
  v_result JSONB;
BEGIN
  IF current_user <> 'authenticated' THEN
    RAISE EXCEPTION 'Business RPC test is not running as authenticated: %', current_user;
  END IF;
  -- current_user_store_id() is SECURITY DEFINER and resolves the Auth subject
  -- through the compatibility layer without granting app roles direct auth-schema access.
  IF public.current_user_store_id() IS DISTINCT FROM v_store THEN
    RAISE EXCEPTION 'Authenticated RPC resolved the wrong store';
  END IF;
  IF has_function_privilege(current_user,
      'public.process_sale_invoice(uuid,uuid,jsonb)','EXECUTE')
     OR NOT has_function_privilege(current_user,
      'public.process_sale_invoice(uuid,uuid,jsonb,uuid,text)','EXECUTE') THEN
    RAISE EXCEPTION 'Authenticated sale RPC is not restricted to the device-bound overload';
  END IF;

  v_device_result := public.register_sync_device(
    v_user,'Authenticated business RPC regression','DESKTOP'
  );
  v_device := (v_device_result->>'device_id')::UUID;
  v_device_token := v_device_result->>'device_token';

  v_payload := jsonb_build_object(
    'id',v_invoice,
    'invoice_number','AUTHENTICATED-RPC-REGRESSION',
    'paid_amount',7,
    'payment_method','CASH',
    'items',jsonb_build_array(jsonb_build_object(
      'product_id',v_product,'quantity',1,'unit_id','pcs',
      'unit_price',7,'discount_amount',0
    ))
  );

  v_result := public.process_sale_invoice(
    v_store,v_operation,v_payload,v_device,v_device_token
  );
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Authenticated owner could not execute permitted sale RPC: %',v_result;
  END IF;

  v_result := public.process_sale_invoice(
    v_store,v_operation,v_payload,v_device,v_device_token
  );
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_result->>'replayed')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Authenticated sale RPC replay was not idempotent: %',v_result;
  END IF;

  RAISE NOTICE 'PASS: business sale RPC executed as authenticated with resolved Auth identity, store scope and idempotent replay';
END
$authenticated_business_rpc$;

ROLLBACK;
