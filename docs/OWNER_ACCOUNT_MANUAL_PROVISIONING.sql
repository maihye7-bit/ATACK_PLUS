-- ATACK PLUS: manually provision the first owner after creating the Auth user
-- in Supabase Dashboard > Authentication > Users > Add user > Create new user.
--
-- For Supabase SQL Editor, replace each psql token such as :'store_id' below
-- with its SQL-quoted literal (for example, 'xxxxxxxx-....') before execution.
-- Run the entire edited script as ONE SQL Editor batch. CI uses psql -v values.
--
-- The owner Auth identity must already exist with the owner's real, confirmed email.
-- This script binds that email to the initial store/profile/owner role. It does not
-- create Auth identities, alter Auth settings, or register devices. Test only on
-- disposable Supabase before any separately authorized hosted execution.

BEGIN;

-- In SQL Editor, replace the psql tokens with the exact SQL-quoted values
-- used when creating the Auth user. Do not run the template unchanged.
SELECT set_config('atack.manual_owner.store_id',  :'store_id', true);
SELECT set_config('atack.manual_owner.auth_user_id',  :'auth_user_id', true);
SELECT set_config('atack.manual_owner.owner_email',  :'owner_email', true);
SELECT set_config('atack.manual_owner.store_name',  :'store_name', true);
SELECT set_config('atack.manual_owner.full_name',  :'full_name', true);

DO $manual_owner_provision$
DECLARE
    v_store_id UUID := current_setting('atack.manual_owner.store_id')::UUID;
    v_auth_user_id UUID := current_setting('atack.manual_owner.auth_user_id')::UUID;
    v_owner_email TEXT := lower(btrim(current_setting('atack.manual_owner.owner_email')));
    v_store_name TEXT := btrim(current_setting('atack.manual_owner.store_name'));
    v_full_name TEXT := btrim(current_setting('atack.manual_owner.full_name'));
    v_auth_email TEXT;
    v_email_confirmed_at TIMESTAMPTZ;
    v_existing_store_name TEXT;
    v_existing_user_id UUID;
    v_existing_store_id UUID;
    v_existing_full_name TEXT;
    v_existing_email TEXT;
    v_existing_active BOOLEAN;
    v_owner_count INTEGER;
    v_username TEXT;
BEGIN
    IF v_store_id IS NULL OR v_auth_user_id IS NULL
       OR v_owner_email IS NULL
       OR v_owner_email !~ '^[^[:space:]@]+@[^[:space:]@]+\\.[^[:space:]@]+
        RAISE EXCEPTION 'Invalid manual owner provisioning input';
    END IF;

    IF v_store_id::TEXT !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' THEN
        RAISE EXCEPTION 'Store ID must be a lowercase UUIDv4';
    END IF;

    SELECT au.email, au.email_confirmed_at
      INTO v_auth_email, v_email_confirmed_at
      FROM auth.users au
     WHERE au.id = v_auth_user_id;

    IF NOT FOUND
       OR lower(COALESCE(v_auth_email, '')) <> v_owner_email
       OR v_email_confirmed_at IS NULL THEN
        RAISE EXCEPTION 'A matching, email-confirmed Supabase Auth identity is required';
    END IF;

    IF NOT EXISTS (
        SELECT 1
          FROM public.roles r
          JOIN public.role_permissions rp ON rp.role_id = r.id
          JOIN public.permissions p ON p.id = rp.permission_id
         WHERE r.id = 'owner'
           AND r.is_active = TRUE
           AND p.code = 'sync.manage'
    ) THEN
        RAISE EXCEPTION 'Active owner role with sync.manage permission is not configured';
    END IF;

    -- Exact reruns are harmless; partial or conflicting prior state fails closed.
    SELECT u.id, u.store_id, u.full_name, u.email, u.is_active
      INTO v_existing_user_id, v_existing_store_id, v_existing_full_name, v_existing_email, v_existing_active
      FROM public.users u
     WHERE u.auth_user_id = v_auth_user_id;

    IF FOUND THEN
        SELECT s.name INTO v_existing_store_name
          FROM public.stores s
         WHERE s.id = v_store_id;

        SELECT count(*) INTO v_owner_count
          FROM public.users u
          JOIN public.user_roles ur ON ur.user_id = u.id AND ur.role_id = 'owner'
         WHERE u.store_id = v_store_id;

        IF v_existing_store_id IS DISTINCT FROM v_store_id
           OR v_existing_full_name IS DISTINCT FROM v_full_name
           OR lower(COALESCE(v_existing_email, '')) IS DISTINCT FROM v_owner_email
           OR v_existing_active IS DISTINCT FROM TRUE
           OR v_existing_store_name IS DISTINCT FROM v_store_name
           OR NOT EXISTS (
                SELECT 1 FROM public.user_roles ur
                 WHERE ur.user_id = v_existing_user_id AND ur.role_id = 'owner'
           )
           OR v_owner_count <> 1 THEN
            RAISE EXCEPTION 'Existing Auth-to-owner mapping conflicts with this request; manual review required';
        END IF;

        RAISE NOTICE 'Exact owner provisioning already exists; no rows changed.';
        RETURN;
    END IF;

    IF EXISTS (SELECT 1 FROM public.stores s WHERE s.id = v_store_id)
       OR EXISTS (SELECT 1 FROM public.users u WHERE u.store_id = v_store_id)
       OR EXISTS (SELECT 1 FROM public.users u WHERE u.auth_user_id = v_auth_user_id) THEN
        RAISE EXCEPTION 'Conflicting or partial store/owner rows already exist; manual review required';
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.users u
         WHERE lower(COALESCE(u.email, '')) = v_owner_email
           AND u.auth_user_id IS DISTINCT FROM v_auth_user_id
    ) THEN
        RAISE EXCEPTION 'Owner email is already linked to another application user';
    END IF;

    INSERT INTO public.stores(id, name)
    VALUES (v_store_id, v_store_name);

    LOOP
        v_username := 'owner_' || replace(gen_random_uuid()::TEXT, '-', '');
        EXIT WHEN NOT EXISTS (
            SELECT 1 FROM public.users u WHERE u.username = v_username
        );
    END LOOP;

    INSERT INTO public.users(
        auth_user_id, store_id, username, password_hash,
        full_name, email, phone, is_active
    )
    VALUES (
        v_auth_user_id, v_store_id, v_username, NULL,
        v_full_name, v_owner_email, NULL, TRUE
    )
    RETURNING id INTO v_existing_user_id;

    INSERT INTO public.user_roles(user_id, role_id, granted_by)
    VALUES (v_existing_user_id, 'owner', v_existing_user_id);

    SELECT count(*) INTO v_owner_count
      FROM public.users u
      JOIN public.user_roles ur ON ur.user_id = u.id AND ur.role_id = 'owner'
     WHERE u.store_id = v_store_id;

    IF v_owner_count <> 1
       OR NOT EXISTS (
            SELECT 1 FROM public.users u
            WHERE u.id = v_existing_user_id
              AND u.auth_user_id = v_auth_user_id
              AND u.store_id = v_store_id
              AND u.is_active = TRUE
              AND lower(COALESCE(u.email, '')) = v_owner_email
              AND u.password_hash IS NULL
       )
       OR NOT EXISTS (
            SELECT 1
              FROM public.role_permissions rp
              JOIN public.permissions p ON p.id = rp.permission_id
             WHERE rp.role_id = 'owner' AND p.code = 'sync.manage'
       ) THEN
        RAISE EXCEPTION 'Post-provisioning owner invariants failed; transaction rolled back';
    END IF;

    RAISE NOTICE 'Initial owner provisioned. Store ID: %, application user ID: %',
        v_store_id, v_existing_user_id;
END;
$manual_owner_provision$;

COMMIT;

       OR v_store_name IS NULL OR length(v_store_name) NOT BETWEEN 2 AND 120
       OR v_full_name IS NULL OR length(v_full_name) NOT BETWEEN 2 AND 120 THEN
        RAISE EXCEPTION 'Invalid manual owner provisioning input';
    END IF;

    IF v_store_id::TEXT !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' THEN
        RAISE EXCEPTION 'Store locator must be a lowercase UUIDv4';
    END IF;

    SELECT au.email, au.email_confirmed_at
      INTO v_auth_email, v_email_confirmed_at
      FROM auth.users au
     WHERE au.id = v_auth_user_id;

    IF NOT FOUND
       OR lower(COALESCE(v_auth_email, '')) <> v_owner_email
       OR v_email_confirmed_at IS NULL THEN
        RAISE EXCEPTION 'A matching, email-confirmed Supabase Auth identity is required';
    END IF;

    IF NOT EXISTS (
        SELECT 1
          FROM public.roles r
          JOIN public.role_permissions rp ON rp.role_id = r.id
          JOIN public.permissions p ON p.id = rp.permission_id
         WHERE r.id = 'owner'
           AND r.is_active = TRUE
           AND p.code = 'sync.manage'
    ) THEN
        RAISE EXCEPTION 'Active owner role with sync.manage permission is not configured';
    END IF;

    -- Exact reruns are harmless; partial or conflicting prior state fails closed.
    SELECT u.id, u.store_id, u.full_name, u.is_active
      INTO v_existing_user_id, v_existing_store_id, v_existing_full_name, v_existing_active
      FROM public.users u
     WHERE u.auth_user_id = v_auth_user_id;

    IF FOUND THEN
        SELECT s.name INTO v_existing_store_name
          FROM public.stores s
         WHERE s.id = v_store_id;

        SELECT count(*) INTO v_owner_count
          FROM public.users u
          JOIN public.user_roles ur ON ur.user_id = u.id AND ur.role_id = 'owner'
         WHERE u.store_id = v_store_id;

        IF v_existing_store_id IS DISTINCT FROM v_store_id
           OR v_existing_full_name IS DISTINCT FROM v_full_name
           OR v_existing_active IS DISTINCT FROM TRUE
           OR v_existing_store_name IS DISTINCT FROM v_store_name
           OR NOT EXISTS (
                SELECT 1 FROM public.user_roles ur
                 WHERE ur.user_id = v_existing_user_id AND ur.role_id = 'owner'
           )
           OR v_owner_count <> 1 THEN
            RAISE EXCEPTION 'Existing Auth-to-owner mapping conflicts with this request; manual review required';
        END IF;

        RAISE NOTICE 'Exact owner provisioning already exists; no rows changed.';
        RETURN;
    END IF;

    IF EXISTS (SELECT 1 FROM public.stores s WHERE s.id = v_store_id)
       OR EXISTS (SELECT 1 FROM public.users u WHERE u.store_id = v_store_id)
       OR EXISTS (SELECT 1 FROM public.users u WHERE u.auth_user_id = v_auth_user_id) THEN
        RAISE EXCEPTION 'Conflicting or partial store/owner rows already exist; manual review required';
    END IF;

    INSERT INTO public.stores(id, name)
    VALUES (v_store_id, v_store_name);

    LOOP
        v_username := 'owner_' || replace(gen_random_uuid()::TEXT, '-', '');
        EXIT WHEN NOT EXISTS (
            SELECT 1 FROM public.users u WHERE u.username = v_username
        );
    END LOOP;

    INSERT INTO public.users(
        auth_user_id, store_id, username, password_hash,
        full_name, email, phone, is_active
    )
    VALUES (
        v_auth_user_id, v_store_id, v_username, NULL,
        v_full_name, NULL, NULL, TRUE
    )
    RETURNING id INTO v_existing_user_id;

    INSERT INTO public.user_roles(user_id, role_id, granted_by)
    VALUES (v_existing_user_id, 'owner', v_existing_user_id);

    SELECT count(*) INTO v_owner_count
      FROM public.users u
      JOIN public.user_roles ur ON ur.user_id = u.id AND ur.role_id = 'owner'
     WHERE u.store_id = v_store_id;

    IF v_owner_count <> 1
       OR NOT EXISTS (
            SELECT 1 FROM public.users u
            WHERE u.id = v_existing_user_id
              AND u.auth_user_id = v_auth_user_id
              AND u.store_id = v_store_id
              AND u.is_active = TRUE
              AND u.password_hash IS NULL
       )
       OR NOT EXISTS (
            SELECT 1
              FROM public.role_permissions rp
              JOIN public.permissions p ON p.id = rp.permission_id
             WHERE rp.role_id = 'owner' AND p.code = 'sync.manage'
       ) THEN
        RAISE EXCEPTION 'Post-provisioning owner invariants failed; transaction rolled back';
    END IF;

    RAISE NOTICE 'Initial owner provisioned. Store ID: %, application user ID: %',
        v_store_id, v_existing_user_id;
END;
$manual_owner_provision$;

COMMIT;
