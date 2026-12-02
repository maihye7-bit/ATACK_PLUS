-- Return only the authenticated user's own store context and single active role.
BEGIN;

CREATE OR REPLACE FUNCTION public.get_my_account_context()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $account_context$
DECLARE
  v_context JSONB;
  v_role_count INTEGER;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  SELECT count(*) INTO v_role_count
    FROM public.users u
    JOIN public.user_roles ur ON ur.user_id = u.id
    JOIN public.roles r ON r.id = ur.role_id AND r.is_active = TRUE
   WHERE u.auth_user_id = auth.uid()
     AND u.is_active = TRUE;

  IF v_role_count <> 1 THEN
    RAISE EXCEPTION 'Active account must have exactly one active role';
  END IF;

  SELECT jsonb_build_object(
      'user_id', u.id,
      'store_id', u.store_id,
      'full_name', u.full_name,
      'phone', u.phone,
      'role_id', ur.role_id
    )
    INTO v_context
    FROM public.users u
    JOIN public.user_roles ur ON ur.user_id = u.id
    JOIN public.roles r ON r.id = ur.role_id AND r.is_active = TRUE
   WHERE u.auth_user_id = auth.uid()
     AND u.is_active = TRUE;

  IF v_context IS NULL THEN
    RAISE EXCEPTION 'Active account context was not found';
  END IF;
  RETURN v_context;
END;
$account_context$;

REVOKE ALL ON FUNCTION public.get_my_account_context() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_account_context() TO authenticated;

COMMIT;
