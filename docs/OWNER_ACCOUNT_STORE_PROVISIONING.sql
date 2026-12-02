-- DEPRECATED: do not apply this file.
-- It grants authenticated callers access to self-service first-store creation,
-- which conflicts with the approved manual first-owner provisioning decision.
-- The canonical migration chain drops this RPC. See
-- docs/OWNER_ACCOUNT_MANUAL_PROVISIONING_RUNBOOK.md.
--
-- Historical owner account bootstrap: first authenticated owner creates exactly one store.
-- This migration replaces the definition that previously existed only in a legacy
-- archived schema file, which is not part of the CI migration sequence.

BEGIN;

-- Remove the legacy five-argument overload (whose last two arguments had defaults).
-- PostgREST cannot disambiguate it from the three-argument RPC when called with named JSON keys.
DROP FUNCTION IF EXISTS public.create_store_for_authenticated_user(TEXT, TEXT, TEXT, TEXT, TEXT);

CREATE OR REPLACE FUNCTION public.create_store_for_authenticated_user(
    p_store_name TEXT,
    p_full_name TEXT,
    p_username TEXT
)
RETURNS TABLE(app_user_id UUID, store_id UUID)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, pg_temp
AS $function$
DECLARE
    v_auth_uid UUID;
    v_store_id UUID;
    v_app_user_id UUID;
BEGIN
    v_auth_uid := auth.uid();

    IF v_auth_uid IS NULL THEN
        RAISE EXCEPTION 'A Supabase-authenticated user is required'
            USING ERRCODE = '42501';
    END IF;

    IF NULLIF(btrim(p_store_name), '') IS NULL
       OR NULLIF(btrim(p_full_name), '') IS NULL
       OR NULLIF(btrim(p_username), '') IS NULL THEN
        RAISE EXCEPTION 'Store name, full name and username are required'
            USING ERRCODE = '22023';
    END IF;

    -- A previously provisioned Auth identity must never create a second store.
    IF EXISTS (
        SELECT 1
          FROM public.users u
         WHERE u.auth_user_id = v_auth_uid
    ) THEN
        RAISE EXCEPTION 'This Auth user already belongs to a store'
            USING ERRCODE = '23505';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM public.roles r WHERE r.id = 'owner' AND r.is_active) THEN
        RAISE EXCEPTION 'The active owner role is not configured'
            USING ERRCODE = '55000';
    END IF;

    INSERT INTO public.stores(name)
    VALUES (btrim(p_store_name))
    RETURNING id INTO v_store_id;

    INSERT INTO public.users(
        auth_user_id, store_id, username, password_hash,
        full_name, email, phone, is_active
    )
    VALUES (
        v_auth_uid, v_store_id, btrim(p_username), NULL,
        btrim(p_full_name), NULL, NULL, TRUE
    )
    RETURNING id INTO v_app_user_id;

    INSERT INTO public.user_roles(user_id, role_id, granted_by)
    VALUES (v_app_user_id, 'owner', v_app_user_id);

    RETURN QUERY SELECT v_app_user_id, v_store_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.create_store_for_authenticated_user(TEXT, TEXT, TEXT)
    FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.create_store_for_authenticated_user(TEXT, TEXT, TEXT)
    TO authenticated;

COMMIT;
