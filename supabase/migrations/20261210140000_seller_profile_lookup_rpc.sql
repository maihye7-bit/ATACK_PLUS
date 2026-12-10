-- ATACK PLUS: narrow service-role lookup for seller profile recovery.
-- Replaces the direct serviceClient.from("users").select() fallback.
-- No direct grant on public.users or any sequence.
-- PostgreSQL 16 / 17.

BEGIN;

CREATE OR REPLACE FUNCTION public.lookup_seller_profile_by_auth(
    p_store_id UUID,
    p_auth_user_id UUID
)
RETURNS TABLE (
    id UUID,
    store_id UUID,
    auth_user_id UUID,
    phone_normalized TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = pg_catalog, extensions, public, pg_temp
AS $lookup_seller_profile$
BEGIN
    IF p_store_id IS NULL OR p_auth_user_id IS NULL THEN
        RETURN;
    END IF;

    RETURN QUERY
    SELECT u.id, u.store_id, u.auth_user_id, u.phone_normalized
      FROM public.users AS u
     WHERE u.store_id = p_store_id
       AND u.auth_user_id = p_auth_user_id
     LIMIT 1;
END;
$lookup_seller_profile$;

ALTER FUNCTION public.lookup_seller_profile_by_auth(UUID, UUID)
    OWNER TO postgres;

REVOKE ALL ON FUNCTION public.lookup_seller_profile_by_auth(UUID, UUID)
    FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.lookup_seller_profile_by_auth(UUID, UUID)
    TO service_role;

-- Supabase grants service_role broad table access by default. This lookup is
-- intentionally the only supported path from service_role to public.users.
-- SECURITY DEFINER RPCs owned by postgres retain their required table access.
REVOKE ALL ON TABLE public.users FROM service_role;

DO $verify$
DECLARE
    v_oid OID;
    v_owner TEXT;
    v_is_definer BOOLEAN;
BEGIN
    v_oid := 'public.lookup_seller_profile_by_auth(uuid,uuid)'::regprocedure;

    SELECT pg_get_userbyid(p.proowner), p.prosecdef
      INTO v_owner, v_is_definer
      FROM pg_proc AS p
     WHERE p.oid = v_oid;

    IF v_owner IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Unexpected function owner: %', v_owner;
    END IF;

    IF v_is_definer IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'lookup_seller_profile_by_auth must be SECURITY DEFINER';
    END IF;

    IF NOT has_function_privilege('service_role', v_oid, 'EXECUTE') THEN
        RAISE EXCEPTION 'service_role lacks EXECUTE';
    END IF;

    IF has_function_privilege('authenticated', v_oid, 'EXECUTE')
       OR has_function_privilege('anon', v_oid, 'EXECUTE') THEN
        RAISE EXCEPTION 'Unexpected API-role EXECUTE privilege';
    END IF;

    IF EXISTS (
        SELECT 1
          FROM pg_proc AS p,
               LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) AS a
         WHERE p.oid = v_oid
           AND a.grantee = 0
           AND a.privilege_type = 'EXECUTE'
    ) THEN
        RAISE EXCEPTION 'PUBLIC unexpectedly has EXECUTE';
    END IF;

    -- No direct privilege of any kind on public.users.
    IF EXISTS (
        SELECT 1
          FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE',
                            'TRUNCATE','REFERENCES','TRIGGER']) AS priv
         WHERE has_table_privilege('service_role', 'public.users', priv)
    ) THEN
        RAISE EXCEPTION 'service_role holds a direct privilege on public.users';
    END IF;

    -- No privilege on any public sequence.
    IF EXISTS (
        SELECT 1
          FROM pg_class AS c
          JOIN pg_namespace AS n ON n.oid = c.relnamespace
         WHERE n.nspname = 'public'
           AND c.relkind = 'S'
           AND (has_sequence_privilege('service_role', c.oid, 'USAGE')
             OR has_sequence_privilege('service_role', c.oid, 'SELECT')
             OR has_sequence_privilege('service_role', c.oid, 'UPDATE'))
    ) THEN
        RAISE EXCEPTION 'service_role holds a privilege on a public sequence';
    END IF;

    -- search_path must actually be stored in pg_proc.proconfig.
    IF NOT EXISTS (
        SELECT 1
          FROM pg_proc AS p,
               LATERAL unnest(COALESCE(p.proconfig, ARRAY[]::text[])) AS cfg
         WHERE p.oid = v_oid
           AND regexp_replace(cfg, '[[:space:]]+', '', 'g')
               = 'search_path=pg_catalog,extensions,public,pg_temp'
    ) THEN
        RAISE EXCEPTION 'search_path is not hardened in pg_proc.proconfig';
    END IF;

    -- Return shape: exactly the four columns, exact names and types.
    IF pg_get_function_result(v_oid) IS DISTINCT FROM
       'TABLE(id uuid, store_id uuid, auth_user_id uuid, phone_normalized text)' THEN
        RAISE EXCEPTION 'Unexpected return shape: %', pg_get_function_result(v_oid);
    END IF;

    RAISE NOTICE
        'PASS: seller lookup is postgres-owned, SECURITY DEFINER, hardened search_path, exact 4-column shape, service_role-only, no users/sequence grants';
END;
$verify$;

COMMIT;
