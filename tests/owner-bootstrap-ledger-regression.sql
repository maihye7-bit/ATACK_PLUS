\set ON_ERROR_STOP on
BEGIN;

DO $access_boundary$
DECLARE
  v_signature regprocedure := 'public.reserve_owner_bootstrap(text,text,text,text,text,text,text)'::regprocedure;
BEGIN
  IF has_table_privilege('anon','public.owner_bootstrap_requests','SELECT')
     OR has_table_privilege('authenticated','public.owner_bootstrap_requests','SELECT')
     OR has_table_privilege('anon','public.owner_bootstrap_requests','INSERT')
     OR has_table_privilege('authenticated','public.owner_bootstrap_requests','UPDATE') THEN
    RAISE EXCEPTION 'Untrusted roles have direct access to owner bootstrap ledger';
  END IF;
  IF has_function_privilege('anon',v_signature,'EXECUTE')
     OR has_function_privilege('authenticated',v_signature,'EXECUTE')
     OR NOT has_function_privilege('service_role',v_signature,'EXECUTE') THEN
    RAISE EXCEPTION 'Owner bootstrap reservation function ACL is incorrect';
  END IF;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='owner_bootstrap_requests'
      AND column_name IN ('password','password_hash','access_token','refresh_token','recovery_code')
  ) THEN
    RAISE EXCEPTION 'Owner bootstrap ledger contains a prohibited secret column';
  END IF;
END
$access_boundary$;

SET LOCAL ROLE service_role;

DO $idempotency$
DECLARE
  v_first JSONB;
  v_replay JSONB;
  v_failed BOOLEAN := FALSE;
BEGIN
  v_first := public.reserve_owner_bootstrap(
    repeat('a',64), repeat('b',64),
    'owner-'||repeat('a',64)||'@auth.atack.invalid',
    'owner_'||repeat('1',32), 'Test Store', 'Test Owner', repeat('c',64)
  );
  v_replay := public.reserve_owner_bootstrap(
    repeat('a',64), repeat('b',64),
    'owner-'||repeat('a',64)||'@auth.atack.invalid',
    'owner_'||repeat('2',32), 'Test Store', 'Test Owner', repeat('c',64)
  );
  IF v_first->>'state' <> 'reserved'
     OR v_replay->>'state' <> 'reserved'
     OR v_first->>'generated_username' <> v_replay->>'generated_username' THEN
    RAISE EXCEPTION 'Idempotent reservation did not return the original generated username';
  END IF;

  -- Edge Function consumes these exact JSON properties to provision the store.
  -- Assert both the initial reservation and an idempotent replay return them.
  IF v_first->>'store_name' <> 'Test Store'
     OR v_first->>'full_name' <> 'Test Owner'
     OR v_replay->>'store_name' <> 'Test Store'
     OR v_replay->>'full_name' <> 'Test Owner' THEN
    RAISE EXCEPTION 'Reservation response omitted store_name/full_name required by Edge provisioning';
  END IF;

  BEGIN
    PERFORM public.reserve_owner_bootstrap(
      repeat('a',64), repeat('d',64),
      'owner-'||repeat('a',64)||'@auth.atack.invalid',
      'owner_'||repeat('3',32), 'Different Store', 'Test Owner', repeat('c',64)
    );
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'OWNER_BOOTSTRAP_IDEMPOTENCY_MISMATCH' THEN
      v_failed := TRUE;
    ELSE
      RAISE;
    END IF;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'Reused idempotency key with different payload was accepted';
  END IF;
END
$idempotency$;

DO $rate_limit$
DECLARE
  i INTEGER;
  v_blocked BOOLEAN := FALSE;
BEGIN
  FOR i IN 1..8 LOOP
    PERFORM public.reserve_owner_bootstrap(
      lpad(to_hex(i),64,'0'),
      repeat('e',64),
      'owner-'||lpad(to_hex(i),64,'0')||'@auth.atack.invalid',
      'owner_'||lpad(to_hex(i),32,'0'),
      'Rate Test Store', 'Rate Test Owner', repeat('f',64)
    );
  END LOOP;
  BEGIN
    PERFORM public.reserve_owner_bootstrap(
      lpad(to_hex(9),64,'0'),
      repeat('e',64),
      'owner-'||lpad(to_hex(9),64,'0')||'@auth.atack.invalid',
      'owner_'||lpad(to_hex(9),32,'0'),
      'Rate Test Store', 'Rate Test Owner', repeat('f',64)
    );
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'OWNER_BOOTSTRAP_RATE_LIMITED' THEN
      v_blocked := TRUE;
    ELSE
      RAISE;
    END IF;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'Owner bootstrap rate limit did not block the ninth distinct request';
  END IF;
END
$rate_limit$;

RESET ROLE;
ROLLBACK;
