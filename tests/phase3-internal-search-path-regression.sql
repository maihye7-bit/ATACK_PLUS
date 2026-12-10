-- Regression for the nine internal SECURITY INVOKER functions hardened in
-- 20261210150000_internal_function_search_path_hardening.sql.
-- Run as postgres in the disposable CI database. All fixtures roll back.
BEGIN;

INSERT INTO public.stores(id, name)
VALUES ('a9100000-0000-4000-8000-000000000001',
        'Internal Function Search Path Regression')
ON CONFLICT (id) DO NOTHING;

-- Explicitly create a same-named temporary relation. With pg_temp last in the
-- pinned path, unqualified references in check_and_mark_processed must resolve
-- public.processed_operations, not this temporary shadow.
CREATE TEMP TABLE processed_operations (shadow_marker TEXT);

DO $internal_search_path_regression$
DECLARE
  v_signatures TEXT[] := ARRAY[
    'public.check_and_mark_processed(uuid,uuid,text,text,uuid,text)',
    'public.check_idempotency_and_process(uuid,uuid,text,text,uuid,jsonb)',
    'public.log_change(uuid,text,uuid,text,jsonb,jsonb)',
    'public.process_outbox_entry(uuid,text,text)',
    'public.trg_stock_last_updated_fn()',
    'public.update_updated_at_column()',
    'public.validate_payment_allocations()',
    'public.validate_purchase_return_same_store()',
    'public.validate_supplier_payment_allocations()'
  ];
  v_signature TEXT;
  v_oid OID;
  v_config TEXT;
  v_trigger_count INTEGER;
  v_result BOOLEAN;
  v_temp_rows INTEGER;
BEGIN
  FOREACH v_signature IN ARRAY v_signatures LOOP
    v_oid := to_regprocedure(v_signature);
    IF v_oid IS NULL THEN
      RAISE EXCEPTION 'Missing hardened internal function %', v_signature;
    END IF;

    IF (SELECT prosecdef FROM pg_proc WHERE oid=v_oid) IS DISTINCT FROM FALSE THEN
      RAISE EXCEPTION 'Function % changed SECURITY INVOKER/DEFINER mode', v_signature;
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc WHERE oid=v_oid) IS DISTINCT FROM 'postgres' THEN
      RAISE EXCEPTION 'Function % changed owner', v_signature;
    END IF;

    SELECT regexp_replace(cfg, '[[:space:]]+', '', 'g')
      INTO v_config
      FROM pg_proc p
      CROSS JOIN LATERAL unnest(COALESCE(p.proconfig, ARRAY[]::TEXT[])) cfg
     WHERE p.oid=v_oid AND cfg LIKE 'search_path=%';
    IF v_config IS DISTINCT FROM 'search_path=pg_catalog,extensions,public,pg_temp' THEN
      RAISE EXCEPTION 'Function % has unexpected search_path: %', v_signature, v_config;
    END IF;

    IF has_function_privilege('anon',v_oid,'EXECUTE')
       OR has_function_privilege('authenticated',v_oid,'EXECUTE')
       OR has_function_privilege('service_role',v_oid,'EXECUTE')
       OR EXISTS (
         SELECT 1
           FROM pg_proc p,
                LATERAL aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a
          WHERE p.oid=v_oid AND a.grantee=0 AND a.privilege_type='EXECUTE'
       ) THEN
      RAISE EXCEPTION 'Internal function % is unexpectedly executable by an application role or PUBLIC', v_signature;
    END IF;
    IF NOT has_function_privilege('postgres',v_oid,'EXECUTE') THEN
      RAISE EXCEPTION 'Function owner lost EXECUTE on %', v_signature;
    END IF;
  END LOOP;

  -- Trigger wiring is part of the behavior contract: this migration must not
  -- replace or detach any existing trigger.
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger t
    JOIN pg_class c ON c.oid=t.tgrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace
    JOIN pg_proc p ON p.oid=t.tgfoid
    WHERE n.nspname='public' AND c.relname='stock'
      AND t.tgname='trg_stock_last_updated'
      AND p.oid=to_regprocedure('public.trg_stock_last_updated_fn()')
      AND NOT t.tgisinternal
  ) THEN
    RAISE EXCEPTION 'Stock last_updated trigger binding changed';
  END IF;

  SELECT count(*) INTO v_trigger_count
    FROM pg_trigger t
    JOIN pg_class c ON c.oid=t.tgrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND NOT t.tgisinternal
      AND t.tgfoid=to_regprocedure('public.update_updated_at_column()');
  IF v_trigger_count <> 14 THEN
    RAISE EXCEPTION 'Expected 14 updated_at trigger bindings, found %', v_trigger_count;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger t
    JOIN pg_class c ON c.oid=t.tgrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND c.relname='payment_allocations'
      AND t.tgname='trg_validate_payment_allocations'
      AND t.tgfoid=to_regprocedure('public.validate_payment_allocations()')
      AND NOT t.tgisinternal
  ) THEN
    RAISE EXCEPTION 'Payment allocation validation trigger binding changed';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger t
    JOIN pg_class c ON c.oid=t.tgrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND c.relname='purchase_returns'
      AND t.tgname='trg_purchase_returns_same_store'
      AND t.tgfoid=to_regprocedure('public.validate_purchase_return_same_store()')
      AND NOT t.tgisinternal
  ) THEN
    RAISE EXCEPTION 'Purchase-return same-store trigger binding changed';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger t
    JOIN pg_class c ON c.oid=t.tgrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND c.relname='supplier_payments'
      AND t.tgname='trg_validate_supplier_payment'
      AND t.tgfoid=to_regprocedure('public.validate_supplier_payment_allocations()')
      AND NOT t.tgisinternal
  ) THEN
    RAISE EXCEPTION 'Supplier-payment validation trigger binding changed';
  END IF;

  -- Defense in depth: untrusted application roles cannot create objects in
  -- public. They may create temp objects, but pg_temp is deliberately last.
  IF has_schema_privilege('anon','public','CREATE')
     OR has_schema_privilege('authenticated','public','CREATE') THEN
    RAISE EXCEPTION 'anon/authenticated unexpectedly have CREATE on public';
  END IF;

  -- The temp table above deliberately shadows the unqualified table name.
  -- First claim and exact replay must use the real public table; a different
  -- payload for the same idempotency key must retain the original false result.
  v_result := public.check_and_mark_processed(
    'a9100000-0000-4000-8000-000000000001',
    'a9100000-0000-4000-8000-000000000002',
    'sync_insert','categories',
    'a9100000-0000-4000-8000-000000000003',
    'search-path-payload-hash'
  );
  IF v_result IS DISTINCT FROM TRUE THEN
    RAISE EXCEPTION 'Initial idempotency claim did not succeed';
  END IF;

  v_result := public.check_and_mark_processed(
    'a9100000-0000-4000-8000-000000000001',
    'a9100000-0000-4000-8000-000000000002',
    'sync_insert','categories',
    'a9100000-0000-4000-8000-000000000003',
    'search-path-payload-hash'
  );
  IF v_result IS DISTINCT FROM TRUE THEN
    RAISE EXCEPTION 'Exact idempotency replay did not remain successful';
  END IF;

  v_result := public.check_and_mark_processed(
    'a9100000-0000-4000-8000-000000000001',
    'a9100000-0000-4000-8000-000000000002',
    'sync_insert','categories',
    'a9100000-0000-4000-8000-000000000003',
    'different-payload-hash'
  );
  IF v_result IS DISTINCT FROM FALSE THEN
    RAISE EXCEPTION 'Payload mismatch did not remain rejected';
  END IF;

  SELECT count(*) INTO v_temp_rows FROM pg_temp.processed_operations;
  IF v_temp_rows <> 0 THEN
    RAISE EXCEPTION 'Unqualified internal function resolved the temporary shadow relation';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.processed_operations
    WHERE store_id='a9100000-0000-4000-8000-000000000001'
      AND operation_id='a9100000-0000-4000-8000-000000000002'
      AND payload_hash='search-path-payload-hash'
  ) THEN
    RAISE EXCEPTION 'Internal function did not write to public.processed_operations';
  END IF;

  RAISE NOTICE 'PASS: nine internal search_path contracts, owner-only ACLs, trigger bindings, public CREATE denial, temp-shadow resistance and idempotency replay';
END
$internal_search_path_regression$;

ROLLBACK;
