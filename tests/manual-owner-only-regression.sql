\set ON_ERROR_STOP on

DO $manual_owner_only$
BEGIN
  IF to_regprocedure(
       'public.create_store_for_authenticated_user(text,text,text)'
     ) IS NOT NULL
     OR to_regprocedure(
       'public.create_store_for_authenticated_user(text,text,text,text,text)'
     ) IS NOT NULL THEN
    RAISE EXCEPTION 'Authenticated first-store RPC must not exist; owner setup is manual';
  END IF;
END
$manual_owner_only$;
