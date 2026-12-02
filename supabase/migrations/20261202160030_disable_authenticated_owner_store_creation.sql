BEGIN;

DROP FUNCTION IF EXISTS public.create_store_for_authenticated_user(TEXT, TEXT, TEXT);
DROP FUNCTION IF EXISTS public.create_store_for_authenticated_user(TEXT, TEXT, TEXT, TEXT, TEXT);

COMMIT;
