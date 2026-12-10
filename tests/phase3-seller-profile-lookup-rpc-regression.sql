-- Seller profile lookup RPC regression (RPC-level, not full provisioning).
-- Runs on the disposable CI database as postgres; fixtures are rolled back.
BEGIN;

DO $seller_profile_lookup_rpc_test$
DECLARE
    v_store_a UUID := 'a0000000-0000-4000-8000-000000000001';
    v_store_b UUID := 'b0000000-0000-4000-8000-000000000002';
    v_auth_x  UUID := 'c0000000-0000-4000-8000-000000000003';
    v_auth_y  UUID := 'c0000000-0000-4000-8000-000000000004';
    v_user_a  UUID := 'd0000000-0000-4000-8000-000000000005';
    v_fn OID;
    v_expected_phone TEXT;
    v_id UUID;
    v_store_id UUID;
    v_auth_user_id UUID;
    v_phone TEXT;
    v_count INTEGER;
    v_owner TEXT;
    v_is_definer BOOLEAN;
    v_violations TEXT[] := ARRAY[]::TEXT[];
    v_priv TEXT;
    r RECORD;
BEGIN
    -- Fixtures as postgres. phone_normalized is derived by trg_users_phone_normalized.
    INSERT INTO public.stores(id, name)
    VALUES (v_store_a, 'Lookup Test Store A'),
           (v_store_b, 'Lookup Test Store B');

    INSERT INTO public.users(id, auth_user_id, store_id, username, full_name, phone, is_active)
    VALUES (v_user_a, v_auth_x, v_store_a,
            'lookup-test-seller-a', 'Lookup Test Seller A', '+213555000001', TRUE);

    -- Capture the trigger-derived value BEFORE dropping table access.
    SELECT phone_normalized
      INTO v_expected_phone
      FROM public.users
     WHERE id = v_user_a;

    IF v_expected_phone IS NULL THEN
        v_violations := array_append(v_violations,
            'trg_users_phone_normalized did not derive phone_normalized');
    END IF;

    v_fn := 'public.lookup_seller_profile_by_auth(uuid,uuid)'::regprocedure;

    -- Behavioral test: invoke the RPC AS service_role.
    EXECUTE 'SET LOCAL ROLE service_role';

    SELECT count(*)
      INTO v_count
      FROM public.lookup_seller_profile_by_auth(v_store_a, v_auth_x);

    IF v_count <> 1 THEN
        v_violations := array_append(v_violations,
            format('Expected one profile in store A; got %s', v_count));
    END IF;

    SELECT q.id, q.store_id, q.auth_user_id, q.phone_normalized
      INTO v_id, v_store_id, v_auth_user_id, v_phone
      FROM public.lookup_seller_profile_by_auth(v_store_a, v_auth_x) AS q;

    IF NOT FOUND THEN
        v_violations := array_append(v_violations, 'Expected profile was not returned');
    ELSE
        IF v_id IS DISTINCT FROM v_user_a
           OR v_store_id IS DISTINCT FROM v_store_a
           OR v_auth_user_id IS DISTINCT FROM v_auth_x
           OR v_phone IS DISTINCT FROM v_expected_phone THEN
            v_violations := array_append(v_violations,
                format('Returned fields mismatch: phone rpc=%s stored=%s',
                       v_phone, v_expected_phone));
        END IF;
    END IF;

    -- Missing Auth identity returns zero rows.
    SELECT count(*)
      INTO v_count
      FROM public.lookup_seller_profile_by_auth(v_store_a, v_auth_y);

    IF v_count <> 0 THEN
        v_violations := array_append(v_violations,
            format('Missing profile should return zero rows; got %s', v_count));
    END IF;

    -- Store isolation: store B must not see store A's profile.
    SELECT count(*)
      INTO v_count
      FROM public.lookup_seller_profile_by_auth(v_store_b, v_auth_x);

    IF v_count <> 0 THEN
        v_violations := array_append(v_violations,
            'Store isolation failed: store B received a store-A profile');
    END IF;

    EXECUTE 'RESET ROLE';

    -- Grant / ownership contract (catalog reads, role-agnostic).
    IF NOT has_function_privilege('service_role', v_fn, 'EXECUTE') THEN
        v_violations := array_append(v_violations, 'service_role lacks EXECUTE');
    END IF;

    IF has_function_privilege('authenticated', v_fn, 'EXECUTE') THEN
        v_violations := array_append(v_violations, 'authenticated has EXECUTE');
    END IF;

    IF has_function_privilege('anon', v_fn, 'EXECUTE') THEN
        v_violations := array_append(v_violations, 'anon has EXECUTE');
    END IF;

    SELECT pg_get_userbyid(p.proowner), p.prosecdef
      INTO v_owner, v_is_definer
      FROM pg_proc AS p
     WHERE p.oid = v_fn;

    IF v_owner IS DISTINCT FROM 'postgres' THEN
        v_violations := array_append(v_violations, 'Function owner is not postgres');
    END IF;

    IF v_is_definer IS DISTINCT FROM TRUE THEN
        v_violations := array_append(v_violations, 'Function is not SECURITY DEFINER');
    END IF;

    IF EXISTS (
        SELECT 1
          FROM pg_proc AS p,
               LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) AS a
         WHERE p.oid = v_fn
           AND a.grantee = 0
           AND a.privilege_type = 'EXECUTE'
    ) THEN
        v_violations := array_append(v_violations, 'PUBLIC has EXECUTE');
    END IF;

    -- search_path hardened in proconfig.
    IF NOT EXISTS (
        SELECT 1
          FROM pg_proc AS p,
               LATERAL unnest(COALESCE(p.proconfig, ARRAY[]::text[])) AS cfg
         WHERE p.oid = v_fn
           AND regexp_replace(cfg, '[[:space:]]+', '', 'g')
               = 'search_path=pg_catalog,extensions,public,pg_temp'
    ) THEN
        v_violations := array_append(v_violations, 'search_path not hardened in proconfig');
    END IF;

    -- Return shape: four columns, exact types.
    IF pg_get_function_result(v_fn) IS DISTINCT FROM
       'TABLE(id uuid, store_id uuid, auth_user_id uuid, phone_normalized text)' THEN
        v_violations := array_append(v_violations,
            format('Unexpected return shape: %s', pg_get_function_result(v_fn)));
    END IF;

    -- No direct privilege of ANY kind on public.users.
    FOREACH v_priv IN ARRAY ARRAY['SELECT','INSERT','UPDATE','DELETE',
                                  'TRUNCATE','REFERENCES','TRIGGER'] LOOP
        IF has_table_privilege('service_role', 'public.users', v_priv) THEN
            v_violations := array_append(v_violations,
                format('service_role has %s on public.users', v_priv));
        END IF;
    END LOOP;

    -- No privilege on any public sequence.
    FOR r IN
        SELECT c.oid, c.relname
          FROM pg_class AS c
          JOIN pg_namespace AS n ON n.oid = c.relnamespace
         WHERE n.nspname = 'public'
           AND c.relkind = 'S'
    LOOP
        IF has_sequence_privilege('service_role', r.oid, 'USAGE')
           OR has_sequence_privilege('service_role', r.oid, 'SELECT')
           OR has_sequence_privilege('service_role', r.oid, 'UPDATE') THEN
            v_violations := array_append(v_violations,
                format('service_role has a privilege on sequence %s', r.relname));
        END IF;
    END LOOP;

    IF cardinality(v_violations) > 0 THEN
        RAISE EXCEPTION USING MESSAGE =
            'SELLER PROFILE LOOKUP RPC REGRESSION FAILED ('
            || cardinality(v_violations) || '):'
            || E'\n - ' || array_to_string(v_violations, E'\n - ');
    END IF;

    RAISE NOTICE
        'PASS: seller lookup executes as service_role, returns trigger-derived phone, is isolated, hardened, exact-shape, and has no direct users/sequence grants';
END;
$seller_profile_lookup_rpc_test$;

ROLLBACK;
