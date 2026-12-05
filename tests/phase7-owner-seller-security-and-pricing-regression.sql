-- Stage 7 regression: seller discount limits, one-invoice owner approval,
-- product-unit price/cost audit, and non-delegable owner role.
BEGIN;

DO $policy_table_privileges$
BEGIN
  IF has_table_privilege('authenticated','public.product_seller_discount_limits','INSERT')
     OR has_table_privilege('authenticated','public.product_seller_discount_limits','UPDATE')
     OR has_table_privilege('authenticated','public.product_seller_discount_limits','DELETE')
     OR has_table_privilege('authenticated','public.sale_discount_approvals','INSERT')
     OR has_table_privilege('authenticated','public.sale_discount_approvals','UPDATE')
     OR has_table_privilege('authenticated','public.sale_discount_approvals','DELETE')
     OR has_table_privilege('authenticated','public.sale_price_audit_snapshots','INSERT')
     OR has_table_privilege('authenticated','public.sale_price_audit_snapshots','UPDATE')
     OR has_table_privilege('authenticated','public.sale_price_audit_snapshots','DELETE') THEN
    RAISE EXCEPTION 'Authenticated clients have direct write access to server-only discount policy tables';
  END IF;
END
$policy_table_privileges$;

DO $stage7_function_acl$
BEGIN
  IF position('Legacy sale line has no original price snapshot' IN
      pg_get_functiondef('public.enforce_seller_sale_discount()'::regprocedure))=0 THEN
    RAISE EXCEPTION 'Seller repricing of legacy lines without historical price evidence is not fail-closed';
  END IF;
  IF NOT has_function_privilege('authenticated',
       'public.set_product_seller_discount_limit(uuid,numeric)','EXECUTE')
     OR NOT has_function_privilege('authenticated',
       'public.approve_sale_discount(uuid,uuid,uuid,numeric,text)','EXECUTE')
     OR NOT has_function_privilege('authenticated',
       'public.get_seller_product_discount_limit(uuid)','EXECUTE')
     OR NOT has_function_privilege('authenticated',
       'public.manage_store_user_role(uuid,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'Authenticated owner/seller RPC grants are missing';
  END IF;
  IF has_function_privilege('anon',
       'public.set_product_seller_discount_limit(uuid,numeric)','EXECUTE')
     OR has_function_privilege('service_role',
       'public.set_product_seller_discount_limit(uuid,numeric)','EXECUTE')
     OR has_function_privilege('anon',
       'public.get_seller_product_discount_limit(uuid)','EXECUTE')
     OR has_function_privilege('service_role',
       'public.get_seller_product_discount_limit(uuid)','EXECUTE')
     OR has_function_privilege('authenticated',
       'public.enforce_seller_sale_discount()','EXECUTE')
     OR has_function_privilege('authenticated',
       'public.audit_product_unit_price_change()','EXECUTE')
     OR has_function_privilege('authenticated',
       'public.capture_sale_price_audit_snapshot()','EXECUTE')
     OR has_function_privilege('authenticated',
       'public.reject_sale_price_snapshot_mutation()','EXECUTE') THEN
    RAISE EXCEPTION 'Stage 7 function execute privileges are broader than intended';
  END IF;
  IF has_schema_privilege('anon','public','CREATE')
     OR has_schema_privilege('authenticated','public','CREATE')
     OR has_schema_privilege('service_role','public','CREATE') THEN
    RAISE EXCEPTION 'Untrusted API roles can CREATE objects in public schema';
  END IF;
  IF EXISTS(SELECT 1 FROM pg_namespace n WHERE n.nspname='extensions')
     AND (has_schema_privilege('anon','extensions','CREATE')
       OR has_schema_privilege('authenticated','extensions','CREATE')
       OR has_schema_privilege('service_role','extensions','CREATE')) THEN
    RAISE EXCEPTION 'Untrusted API roles can CREATE objects in extensions schema';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_default_acl d
    WHERE d.defaclrole='postgres'::regrole AND d.defaclnamespace=0
      AND d.defaclobjtype='f'
  ) THEN
    RAISE EXCEPTION 'Global default function ACL hardening was not recorded';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_default_acl d
    CROSS JOIN LATERAL aclexplode(d.defaclacl) a
    WHERE d.defaclrole='postgres'::regrole AND d.defaclnamespace=0
      AND d.defaclobjtype='f'
      AND a.grantee=0 AND a.privilege_type='EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Postgres default function ACL still grants PUBLIC EXECUTE';
  END IF;
END
$stage7_function_acl$;

DO $function_owner_inventory$
DECLARE
  r RECORD;
  v_inventory TEXT;
BEGIN
  FOR r IN
    SELECT p.oid,p.proname,pg_get_function_identity_arguments(p.oid) AS args,
           pg_get_userbyid(p.proowner) AS owner_name
      FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
     WHERE n.nspname='public' AND p.prosecdef
  LOOP
    IF r.owner_name IN ('anon','authenticated','service_role','authenticator') THEN
      RAISE EXCEPTION 'SECURITY DEFINER function public.%(%) has untrusted owner %',
        r.proname,r.args,r.owner_name;
    END IF;
  END LOOP;
  SELECT string_agg(format('%I(%s)[authenticated=%s,service_role=%s]',p.proname,
      pg_get_function_identity_arguments(p.oid),
      has_function_privilege('authenticated',p.oid,'EXECUTE'),
      has_function_privilege('service_role',p.oid,'EXECUTE')),'; ' ORDER BY p.proname)
    INTO v_inventory
    FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname='public' AND p.prosecdef
     AND (has_function_privilege('authenticated',p.oid,'EXECUTE')
       OR has_function_privilege('service_role',p.oid,'EXECUTE'));
  RAISE NOTICE 'SECURITY DEFINER RPC grant inventory (authenticated/service_role): %',
    COALESCE(v_inventory,'<none>');
END
$function_owner_inventory$;

DO $invoker_and_anon_grant_inventory$
DECLARE v_functions TEXT; v_anon_tables TEXT;
BEGIN
  IF EXISTS(
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
     WHERE n.nspname IN ('public','extensions')
       AND (EXISTS(SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a
          WHERE a.grantee=0 AND a.privilege_type='EXECUTE')
         OR has_function_privilege('anon',p.oid,'EXECUTE'))
  ) THEN
    RAISE EXCEPTION 'PUBLIC/anon can execute one or more functions in public/extensions';
  END IF;
  IF EXISTS(
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
     WHERE n.nspname IN ('public','extensions')
       AND p.prorettype='trigger'::regtype
       AND has_function_privilege('authenticated',p.oid,'EXECUTE')
  ) THEN
    RAISE EXCEPTION 'authenticated can directly execute an internal trigger function';
  END IF;
  IF EXISTS(
    SELECT 1 FROM pg_proc p
    JOIN pg_depend d ON d.classid='pg_proc'::regclass AND d.objid=p.oid AND d.deptype='e'
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname IN ('public','extensions')
      AND p.prokind IN ('f','w')
      AND (NOT has_function_privilege('authenticated',p.oid,'EXECUTE')
        OR NOT has_function_privilege('service_role',p.oid,'EXECUTE'))
  ) THEN
    RAISE EXCEPTION 'An installed extension function lost authenticated/service_role execution';
  END IF;
  SELECT string_agg(format('%I(%s)[public=%s,anon=%s,authenticated=%s,service_role=%s]',
      p.proname,pg_get_function_identity_arguments(p.oid),
      EXISTS(SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a
        WHERE a.grantee=0 AND a.privilege_type='EXECUTE'),
      has_function_privilege('anon',p.oid,'EXECUTE'),
      has_function_privilege('authenticated',p.oid,'EXECUTE'),
      has_function_privilege('service_role',p.oid,'EXECUTE')),
      '; ' ORDER BY p.proname)
    INTO v_functions
    FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname='public' AND NOT p.prosecdef
     AND (EXISTS(SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a
          WHERE a.grantee=0 AND a.privilege_type='EXECUTE')
       OR has_function_privilege('anon',p.oid,'EXECUTE'));
  SELECT string_agg(c.relname,', ' ORDER BY c.relname)
    INTO v_anon_tables
    FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
   WHERE n.nspname='public' AND c.relkind IN ('r','p','v','m')
     AND has_table_privilege('anon',c.oid,'SELECT');
  RAISE NOTICE 'SECURITY INVOKER PUBLIC/anon EXECUTE inventory: %',
    COALESCE(v_functions,'<none>');
  RAISE NOTICE 'Public schema tables/views readable by anon: %',
    COALESCE(v_anon_tables,'<none>');
END
$invoker_and_anon_grant_inventory$;

DO $table_sequence_grant_inventory$
DECLARE v_table_writes TEXT; v_sequence_grants TEXT;
BEGIN
  SELECT string_agg(format('%I[I=%s,U=%s,D=%s,T=%s]',c.relname,
      has_table_privilege('authenticated',c.oid,'INSERT'),
      has_table_privilege('authenticated',c.oid,'UPDATE'),
      has_table_privilege('authenticated',c.oid,'DELETE'),
      has_table_privilege('authenticated',c.oid,'TRUNCATE')),
      '; ' ORDER BY c.relname)
    INTO v_table_writes
    FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
   WHERE n.nspname='public' AND c.relkind IN ('r','p')
     AND (has_table_privilege('authenticated',c.oid,'INSERT')
       OR has_table_privilege('authenticated',c.oid,'UPDATE')
       OR has_table_privilege('authenticated',c.oid,'DELETE')
       OR has_table_privilege('authenticated',c.oid,'TRUNCATE'));
  IF EXISTS(
    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
     WHERE n.nspname='public' AND c.relkind='S'
       AND (has_sequence_privilege('anon',c.oid,'USAGE')
         OR has_sequence_privilege('anon',c.oid,'SELECT')
         OR has_sequence_privilege('anon',c.oid,'UPDATE'))
  ) THEN
    RAISE EXCEPTION 'anon has privileges on one or more public sequences';
  END IF;
  SELECT string_agg(format('%I[anon=%s/%s/%s,authenticated=%s/%s/%s]',
      c.relname,
      has_sequence_privilege('anon',c.oid,'USAGE'),
      has_sequence_privilege('anon',c.oid,'SELECT'),
      has_sequence_privilege('anon',c.oid,'UPDATE'),
      has_sequence_privilege('authenticated',c.oid,'USAGE'),
      has_sequence_privilege('authenticated',c.oid,'SELECT'),
      has_sequence_privilege('authenticated',c.oid,'UPDATE')),
      '; ' ORDER BY c.relname)
    INTO v_sequence_grants
    FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
   WHERE n.nspname='public' AND c.relkind='S'
     AND (has_sequence_privilege('anon',c.oid,'USAGE')
       OR has_sequence_privilege('anon',c.oid,'SELECT')
       OR has_sequence_privilege('anon',c.oid,'UPDATE')
       OR has_sequence_privilege('authenticated',c.oid,'USAGE')
       OR has_sequence_privilege('authenticated',c.oid,'SELECT')
       OR has_sequence_privilege('authenticated',c.oid,'UPDATE'));
  RAISE NOTICE 'Authenticated direct table DML grant inventory: %',
    COALESCE(v_table_writes,'<none>');
  RAISE NOTICE 'Public sequence privilege inventory: %',
    COALESCE(v_sequence_grants,'<none>');
END
$table_sequence_grant_inventory$;

DO $seller_financial_read_policy_catalog$
DECLARE v_policy TEXT;
BEGIN
  FOREACH v_policy IN ARRAY ARRAY[
    'rbac_owner_or_creator_customer_payments',
    'rbac_owner_or_creator_customer_ledgers',
    'rbac_owner_or_creator_payment_allocations'
  ] LOOP
    IF NOT EXISTS(SELECT 1 FROM pg_policies
      WHERE schemaname='public' AND policyname=v_policy
        AND permissive='RESTRICTIVE' AND cmd='SELECT') THEN
      RAISE EXCEPTION 'Missing owner-or-creator financial read policy %',v_policy;
    END IF;
  END LOOP;
END
$seller_financial_read_policy_catalog$;

INSERT INTO public.users(id,auth_user_id,store_id,username,full_name,is_active)
VALUES ('99300000-0000-4000-8000-000000000001','20300000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000001','stage7_discount_seller','Stage 7 Discount Seller',TRUE)
ON CONFLICT(id) DO NOTHING;
INSERT INTO public.user_roles(user_id,role_id)
VALUES ('99300000-0000-4000-8000-000000000001','cashier')
ON CONFLICT(user_id,role_id) DO NOTHING;

SELECT set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',TRUE);
SELECT set_config('request.jwt.claim.role','authenticated',TRUE);
UPDATE public.products SET default_sale_price=100,cost_price=55
 WHERE id='50000000-0000-4000-8000-000000000001'
   AND store_id='10000000-0000-4000-8000-000000000001';
DO $fixture_check$
BEGIN
  IF NOT EXISTS(SELECT 1 FROM public.products
    WHERE id='50000000-0000-4000-8000-000000000001'
      AND store_id='10000000-0000-4000-8000-000000000001') THEN
    RAISE EXCEPTION 'Stage 7 fixture product is missing';
  END IF;
END
$fixture_check$;

DO $product_master_price_audit$
BEGIN
  IF NOT EXISTS(SELECT 1 FROM public.audit_logs
    WHERE entity_type='products' AND action='UPDATE'
      AND entity_id='50000000-0000-4000-8000-000000000001'
      AND (new_values_json->>'default_sale_price')::NUMERIC=100
      AND (new_values_json->>'cost_price')::NUMERIC=55) THEN
    RAISE EXCEPTION 'Product base sale price or purchase cost change was not audited';
  END IF;
END
$product_master_price_audit$;

INSERT INTO public.stock(product_id,store_id,location_id,quantity,reserved_quantity)
SELECT p.id,p.store_id,public.resolve_store_location_id(p.store_id,'main'),1000,0
  FROM public.products p
 WHERE p.id='50000000-0000-4000-8000-000000000001'
ON CONFLICT(product_id,location_id)
DO UPDATE SET quantity=GREATEST(stock.quantity,1000),
              reserved_quantity=LEAST(stock.reserved_quantity,stock.quantity);

SELECT set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',TRUE);
SELECT set_config('request.jwt.claim.role','authenticated',TRUE);
INSERT INTO public.product_units(product_id,unit_id,conversion_factor,sale_price,purchase_price,is_primary)
VALUES ('50000000-0000-4000-8000-000000000001','pcs',1,103,63,TRUE)
ON CONFLICT(product_id,unit_id)
DO UPDATE SET sale_price=EXCLUDED.sale_price,purchase_price=EXCLUDED.purchase_price;

DO $product_unit_audit$
BEGIN
  IF NOT EXISTS(SELECT 1 FROM public.audit_logs
    WHERE store_id='10000000-0000-4000-8000-000000000001'
      AND entity_type='product_units'
      AND entity_id=(SELECT id FROM public.product_units
        WHERE product_id='50000000-0000-4000-8000-000000000001' AND unit_id='pcs')
      AND action IN ('CREATE','UPDATE')
      AND (new_values_json->>'sale_price')::NUMERIC=103
      AND (new_values_json->>'purchase_price')::NUMERIC=63) THEN
    RAISE EXCEPTION 'Product unit sale/purchase price changes were not audited';
  END IF;
END
$product_unit_audit$;

-- Reset the unit's sale price to the configured list price used in the floor test.
UPDATE public.product_units SET sale_price=100
 WHERE product_id='50000000-0000-4000-8000-000000000001' AND unit_id='pcs';

SELECT set_config('atack.stage7.seller_device_id',
  device_result->>'device_id',TRUE),
       set_config('atack.stage7.seller_device_token',
  device_result->>'device_token',TRUE)
  FROM (SELECT public.register_sync_device(
    '99300000-0000-4000-8000-000000000001',
    'Stage 7 discount seller device','DESKTOP'
  ) AS device_result) AS registered_device;

SET LOCAL ROLE authenticated;
DO $owner_configuration$
DECLARE v_result JSONB; v_denied BOOLEAN:=FALSE;
BEGIN
  v_result:=public.set_product_seller_discount_limit('50000000-0000-4000-8000-000000000001',10);
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Owner could not set seller discount ceiling';
  END IF;
  IF (SELECT max_discount_percent FROM public.product_seller_discount_limits
      WHERE product_id='50000000-0000-4000-8000-000000000001') IS DISTINCT FROM 10::NUMERIC THEN
    RAISE EXCEPTION 'Owner cannot read back the configured product discount ceiling';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.audit_logs
    WHERE entity_type='product_seller_discount_limits' AND action='CREATE'
      AND entity_id='50000000-0000-4000-8000-000000000001'
      AND (new_values_json->>'max_discount_percent')::NUMERIC=10) THEN
    RAISE EXCEPTION 'Owner discount ceiling change was not audited';
  END IF;
  BEGIN
    PERFORM public.manage_store_user_role('99300000-0000-4000-8000-000000000001','owner','GRANT');
  EXCEPTION WHEN OTHERS THEN v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Owner role was delegable through manage_store_user_role'; END IF;
END
$owner_configuration$;

SELECT set_config('request.jwt.claim.sub','20300000-0000-4000-8000-000000000001',TRUE);
DO $seller_denials$
DECLARE v_denied BOOLEAN;
BEGIN
  v_denied:=FALSE;
  BEGIN
    PERFORM public.set_product_seller_discount_limit('50000000-0000-4000-8000-000000000001',50);
  EXCEPTION WHEN OTHERS THEN v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Seller changed the owner discount ceiling'; END IF;
  IF (SELECT count(*) FROM public.product_seller_discount_limits)<>0 THEN
    RAISE EXCEPTION 'Seller can read another user''s product discount policy';
  END IF;
  IF public.get_seller_product_discount_limit('50000000-0000-4000-8000-000000000001') IS DISTINCT FROM 10::NUMERIC THEN
    RAISE EXCEPTION 'Seller cannot read the permitted discount ceiling for an accessible product';
  END IF;

  -- The seller cannot directly alter either unit sale price or purchase cost.
  v_denied:=FALSE;
  BEGIN
    UPDATE public.product_units SET sale_price=999,purchase_price=999
     WHERE product_id='50000000-0000-4000-8000-000000000001' AND unit_id='pcs';
    IF NOT FOUND THEN v_denied:=TRUE; END IF;
  EXCEPTION WHEN insufficient_privilege THEN
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Seller directly changed product-unit prices/cost'; END IF;
  IF EXISTS(SELECT 1 FROM public.product_units
    WHERE product_id='50000000-0000-4000-8000-000000000001' AND unit_id='pcs'
      AND (sale_price=999 OR purchase_price=999)) THEN
    RAISE EXCEPTION 'Seller price/cost mutation persisted';
  END IF;

  v_denied:=FALSE;
  BEGIN
    PERFORM public.approve_sale_discount('80300000-0000-4000-8000-000000000001',
      '99300000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000001',
      20,'Seller self-approval attempt');
  EXCEPTION WHEN OTHERS THEN v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Seller approved own exceptional discount'; END IF;
END
$seller_denials$;

DO $seller_at_cap$
DECLARE
  v_result JSONB;
  v_payload JSONB;
  v_device UUID:=current_setting('atack.stage7.seller_device_id')::UUID;
  v_device_token TEXT:=current_setting('atack.stage7.seller_device_token');
BEGIN
  v_payload:=jsonb_build_object('id','80400000-0000-4000-8000-000000000001',
    'invoice_number','STAGE7-SELLER-AT-CAP','paid_amount',90,'payment_method','CASH',
    'items',jsonb_build_array(jsonb_build_object('product_id','50000000-0000-4000-8000-000000000001',
      'quantity',1,'unit_id','pcs','unit_price',100,'discount_amount',10)));
  v_result:=public.process_sale_invoice('10000000-0000-4000-8000-000000000001',
    '60400000-0000-4000-8000-000000000001',v_payload,v_device,v_device_token);
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Seller discount at the exact owner ceiling was rejected: %',v_result;
  END IF;
END
$seller_at_cap$;

DO $seller_price_floor$
DECLARE
  v_denied BOOLEAN:=FALSE;
  v_payload JSONB;
  v_device UUID:=current_setting('atack.stage7.seller_device_id')::UUID;
  v_device_token TEXT:=current_setting('atack.stage7.seller_device_token');
BEGIN
  v_payload:=jsonb_build_object('id','80300000-0000-4000-8000-000000000001',
    'invoice_number','STAGE7-SELLER-OVER-CAP','paid_amount',80,'payment_method','CASH',
    'items',jsonb_build_array(jsonb_build_object('product_id','50000000-0000-4000-8000-000000000001',
      'quantity',1,'unit_id','pcs','unit_price',100,'discount_amount',20)));
  BEGIN
    PERFORM public.process_sale_invoice('10000000-0000-4000-8000-000000000001',
      '60300000-0000-4000-8000-000000000001',v_payload,v_device,v_device_token);
  EXCEPTION WHEN SQLSTATE '42501' THEN v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Seller completed a 20%% discount without owner approval'; END IF;
END
$seller_price_floor$;

SELECT set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',TRUE);
DO $owner_exception$
DECLARE v_result JSONB;
BEGIN
  v_result:=public.approve_sale_discount('80300000-0000-4000-8000-000000000001',
    '99300000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000001',
    20,'Owner approved a one-time customer discount');
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Owner exceptional discount approval failed';
  END IF;
END
$owner_exception$;

SELECT set_config('request.jwt.claim.sub','20300000-0000-4000-8000-000000000001',TRUE);
DO $approved_sale$
DECLARE
  v_result JSONB;
  v_payload JSONB;
  v_device UUID:=current_setting('atack.stage7.seller_device_id')::UUID;
  v_device_token TEXT:=current_setting('atack.stage7.seller_device_token');
BEGIN
  v_payload:=jsonb_build_object('id','80300000-0000-4000-8000-000000000001',
    'invoice_number','STAGE7-SELLER-OWNER-APPROVED','paid_amount',80,'payment_method','CASH',
    'items',jsonb_build_array(jsonb_build_object('product_id','50000000-0000-4000-8000-000000000001',
      'quantity',1,'unit_id','pcs','unit_price',100,'discount_amount',20)));
  v_result:=public.process_sale_invoice('10000000-0000-4000-8000-000000000001',
    '60300000-0000-4000-8000-000000000001',v_payload,v_device,v_device_token);
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Owner-approved seller discount was rejected: %',v_result;
  END IF;
END
$approved_sale$;

-- Audit visibility is owner-only; verify the approval event using the owner JWT.
SELECT set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',TRUE);
DO $approval_audit$
BEGIN
  IF NOT EXISTS(SELECT 1 FROM public.audit_logs
    WHERE entity_type='sale_discount_approvals' AND action='CREATE'
      AND new_values_json->>'event'='APPROVE_DISCOUNT'
      AND new_values_json->>'invoice_id'='80300000-0000-4000-8000-000000000001'
      AND (new_values_json->>'approved_max_discount_percent')::NUMERIC=20) THEN
    RAISE EXCEPTION 'Owner discount approval was not audited';
  END IF;
END
$approval_audit$;

-- Seller cannot read price audit evidence; the owner can see the exact list
-- price, actual price, discount and seller recorded at transaction time.
SELECT set_config('request.jwt.claim.sub','20300000-0000-4000-8000-000000000001',TRUE);
DO $seller_price_snapshot_hidden$
BEGIN
  IF (SELECT count(*) FROM public.sale_price_audit_snapshots
       WHERE invoice_id='80300000-0000-4000-8000-000000000001')<>0 THEN
    RAISE EXCEPTION 'Seller can read owner-only sale price audit snapshots';
  END IF;
END
$seller_price_snapshot_hidden$;

SELECT set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',TRUE);
DO $owner_price_snapshot_visible$
DECLARE v_row RECORD;
BEGIN
  SELECT list_unit_price,actual_unit_price,effective_unit_price,
         line_discount_amount,discount_percent,seller_user_id
    INTO v_row
    FROM public.sale_price_audit_snapshots
   WHERE invoice_id='80300000-0000-4000-8000-000000000001'
     AND event_type='CREATE';
  IF NOT FOUND OR v_row.list_unit_price IS DISTINCT FROM 100::NUMERIC
     OR v_row.actual_unit_price IS DISTINCT FROM 100::NUMERIC
     OR v_row.effective_unit_price IS DISTINCT FROM 80::NUMERIC
     OR v_row.line_discount_amount IS DISTINCT FROM 20::NUMERIC
     OR v_row.discount_percent IS DISTINCT FROM 20::NUMERIC
     OR v_row.seller_user_id IS DISTINCT FROM '99300000-0000-4000-8000-000000000001'::UUID THEN
    RAISE EXCEPTION 'Owner price audit snapshot does not preserve list/actual/discount/seller details';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM public.audit_logs a
    JOIN public.sale_price_audit_snapshots s ON s.id=a.entity_id
    WHERE a.entity_type='sale_price_audit_snapshots' AND a.action='CREATE'
      AND s.invoice_id='80300000-0000-4000-8000-000000000001'
      AND (a.new_values_json->>'list_unit_price')::NUMERIC=100
      AND (a.new_values_json->>'actual_unit_price')::NUMERIC=100
      AND (a.new_values_json->>'discount_percent')::NUMERIC=20
      AND a.new_values_json->>'seller_user_id'='99300000-0000-4000-8000-000000000001'
  ) THEN
    RAISE EXCEPTION 'Sale price snapshot was not mirrored to the append-only audit log';
  END IF;
END
$owner_price_snapshot_visible$;

-- Even the database owner cannot rewrite or delete the append-only snapshot.
RESET ROLE;
DO $snapshot_immutability$
DECLARE v_denied BOOLEAN;
BEGIN
  v_denied:=FALSE;
  BEGIN
    UPDATE public.sale_price_audit_snapshots SET actual_unit_price=1
     WHERE invoice_id='80300000-0000-4000-8000-000000000001';
  EXCEPTION WHEN OTHERS THEN v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Sale price audit snapshot UPDATE was not blocked'; END IF;
  v_denied:=FALSE;
  BEGIN
    DELETE FROM public.sale_price_audit_snapshots
     WHERE invoice_id='80300000-0000-4000-8000-000000000001';
  EXCEPTION WHEN OTHERS THEN v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Sale price audit snapshot DELETE was not blocked'; END IF;
END
$snapshot_immutability$;

ROLLBACK;
