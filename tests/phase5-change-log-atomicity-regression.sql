-- Stage 5: transactional Change Log cursor rollback regression.
-- Disposable PostgreSQL CI database only; no persistent database is touched.
BEGIN;

DO $fixture_preflight$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.stores
     WHERE id='10000000-0000-4000-8000-000000000001'::uuid
  ) THEN
    RAISE EXCEPTION 'Stage 5 rollback fixture store is missing';
  END IF;
END
$fixture_preflight$;

-- Capture the committed counter before a deliberately rolled-back Change Log write.
SELECT set_config(
  'atack_test.stage5_base_cursor',
  COALESCE((
    SELECT last_cursor::text
      FROM public.store_sync_counters
     WHERE store_id='10000000-0000-4000-8000-000000000001'::uuid
  ),'0'),
  TRUE
);

SAVEPOINT stage5_change_log_write;

SELECT public.log_change(
  '10000000-0000-4000-8000-000000000001'::uuid,
  'products',
  '99500000-0000-4000-8000-000000000051'::uuid,
  'UPDATE',
  NULL,
  jsonb_build_object(
    'id','99500000-0000-4000-8000-000000000051',
    'store_id','10000000-0000-4000-8000-000000000001',
    'name','Stage 5 deliberately rolled-back event'
  )
);

ROLLBACK TO SAVEPOINT stage5_change_log_write;

DO $assert_rollback$
DECLARE
  v_expected BIGINT := current_setting('atack_test.stage5_base_cursor')::BIGINT;
  v_actual BIGINT;
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.change_log
     WHERE store_id='10000000-0000-4000-8000-000000000001'::uuid
       AND table_name='products'
       AND record_uuid='99500000-0000-4000-8000-000000000051'::uuid
  ) THEN
    RAISE EXCEPTION 'Rolled-back Change Log event remained visible';
  END IF;

  SELECT COALESCE((
    SELECT last_cursor FROM public.store_sync_counters
     WHERE store_id='10000000-0000-4000-8000-000000000001'::uuid
  ),0) INTO v_actual;

  IF v_actual IS DISTINCT FROM v_expected THEN
    RAISE EXCEPTION 'Rolled-back Change Log write consumed a committed cursor: expected %, actual %',
      v_expected,v_actual;
  END IF;

  RAISE NOTICE 'PASS: rolled-back Change Log write leaves neither a committed event nor a phantom cursor';
END
$assert_rollback$;

ROLLBACK;
