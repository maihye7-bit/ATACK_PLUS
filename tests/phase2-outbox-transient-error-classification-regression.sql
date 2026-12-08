-- Phase 2 / Batch 2A: real PostgreSQL regression for generic Push error classification.
-- Uses a disposable CI database and rolls back every fixture.
BEGIN;

SELECT set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',TRUE);
SELECT set_config('request.jwt.claim.role','authenticated',TRUE);

CREATE OR REPLACE FUNCTION pg_temp.raise_outbox_test_sqlstate()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $test_trigger$
DECLARE
  v_code TEXT := NULLIF(current_setting('atack_plus.test_sqlstate', TRUE), '');
BEGIN
  IF v_code IS NOT NULL THEN
    RAISE EXCEPTION 'forced Outbox regression SQLSTATE %', v_code
      USING ERRCODE = v_code;
  END IF;
  RETURN NEW;
END;
$test_trigger$;

CREATE TRIGGER trg_test_outbox_error_classification
BEFORE INSERT ON public.categories
FOR EACH ROW EXECUTE FUNCTION pg_temp.raise_outbox_test_sqlstate();

SET LOCAL ROLE authenticated;

DO $outbox_error_classification$
DECLARE
  v_store UUID := '10000000-0000-4000-8000-000000000001';
  v_user UUID := '30000000-0000-4000-8000-000000000001';
  v_device_result JSONB;
  v_device TEXT;
  v_token TEXT;
  v_outbox UUID;
  v_result JSONB;
  v_code TEXT;
  v_codes TEXT[] := ARRAY['40001','40P01','55P03','57P01','53000','08006'];
  v_index INTEGER := 0;
BEGIN
  IF public.current_user_store_id() IS DISTINCT FROM v_store THEN
    RAISE EXCEPTION 'Outbox classification test resolved the wrong store';
  END IF;

  v_device_result := public.register_sync_device(
    v_user, 'Batch 2A SQLSTATE classification regression', 'DESKTOP'
  );
  v_device := v_device_result->>'device_id';
  v_token := v_device_result->>'device_token';
  IF v_device IS NULL OR v_token IS NULL THEN
    RAISE EXCEPTION 'Could not register the regression device';
  END IF;

  FOREACH v_code IN ARRAY v_codes LOOP
    v_index := v_index + 1;
    v_outbox := public.create_outbox_entry(
      v_store, v_device, 'categories', 'INSERT',
      ('97000000-0000-4000-8000-' || lpad(v_index::TEXT,12,'0'))::UUID,
      ('98000000-0000-4000-8000-' || lpad(v_index::TEXT,12,'0'))::UUID,
      jsonb_build_object(
        'id', ('97000000-0000-4000-8000-' || lpad(v_index::TEXT,12,'0'))::UUID,
        'store_id', v_store, 'name', 'Transient regression ' || v_code,
        'is_active', TRUE
      ),
      v_token
    );
    PERFORM set_config('atack_plus.test_sqlstate', v_code, TRUE);
    v_result := public.apply_outbox_operation(v_outbox, v_device, v_token);
    IF COALESCE((v_result->>'success')::BOOLEAN, FALSE)
       OR COALESCE((v_result->>'retryable')::BOOLEAN, FALSE) IS NOT TRUE
       OR v_result->>'error_code' IS DISTINCT FROM v_code THEN
      RAISE EXCEPTION 'Transient SQLSTATE % was misclassified: %', v_code, v_result;
    END IF;
  END LOOP;

  -- A permanent constraint/business failure must remain terminal.
  v_outbox := public.create_outbox_entry(
    v_store, v_device, 'categories', 'INSERT',
    '97000000-0000-4000-8000-000000000020',
    '98000000-0000-4000-8000-000000000020',
    jsonb_build_object(
      'id','97000000-0000-4000-8000-000000000020',
      'store_id',v_store,'name','Permanent regression','is_active',TRUE
    ),
    v_token
  );
  PERFORM set_config('atack_plus.test_sqlstate', 'P0001', TRUE);
  v_result := public.apply_outbox_operation(v_outbox, v_device, v_token);
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE)
     OR COALESCE((v_result->>'retryable')::BOOLEAN, TRUE)
     OR v_result->>'error_code' IS DISTINCT FROM 'P0001' THEN
    RAISE EXCEPTION 'Permanent SQLSTATE was misclassified: %', v_result;
  END IF;

  -- Query cancellation is deliberately not swallowed by WHEN OTHERS.
  v_outbox := public.create_outbox_entry(
    v_store, v_device, 'categories', 'INSERT',
    '97000000-0000-4000-8000-000000000021',
    '98000000-0000-4000-8000-000000000021',
    jsonb_build_object(
      'id','97000000-0000-4000-8000-000000000021',
      'store_id',v_store,'name','Cancellation regression','is_active',TRUE
    ),
    v_token
  );
  PERFORM set_config('atack_plus.test_sqlstate', '57014', TRUE);
  BEGIN
    PERFORM public.apply_outbox_operation(v_outbox, v_device, v_token);
    RAISE EXCEPTION '57014 was unexpectedly swallowed by generic Push';
  EXCEPTION WHEN SQLSTATE '57014' THEN
    NULL;
  END;

  PERFORM set_config('atack_plus.test_sqlstate', '', TRUE);
  RAISE NOTICE 'PASS: transient SQLSTATE classification, permanent failure, and uncaught query cancellation';
END
$outbox_error_classification$;

RESET ROLE;

-- Force an idempotency identity collision on a separate queued operation.
INSERT INTO public.processed_operations
  (store_id, operation_id, operation_type, entity_table, entity_uuid, payload_hash)
VALUES
  ('10000000-0000-4000-8000-000000000001',
   '98000000-0000-4000-8000-000000000022',
   'sync_insert', 'categories',
   '97000000-0000-4000-8000-000000000099',
   'deliberately-different-payload');

SET LOCAL ROLE authenticated;
DO $idempotency_conflict$
DECLARE
  v_store UUID := '10000000-0000-4000-8000-000000000001';
  v_user UUID := '30000000-0000-4000-8000-000000000001';
  v_device_result JSONB;
  v_device TEXT;
  v_token TEXT;
  v_outbox UUID;
  v_result JSONB;
BEGIN
  v_device_result := public.register_sync_device(
    v_user, 'Batch 2A idempotency conflict regression', 'DESKTOP'
  );
  v_device := v_device_result->>'device_id';
  v_token := v_device_result->>'device_token';
  v_outbox := public.create_outbox_entry(
    v_store, v_device, 'categories', 'INSERT',
    '97000000-0000-4000-8000-000000000022',
    '98000000-0000-4000-8000-000000000022',
    jsonb_build_object(
      'id','97000000-0000-4000-8000-000000000022',
      'store_id',v_store,'name','Idempotency collision regression','is_active',TRUE
    ),
    v_token
  );
  v_result := public.apply_outbox_operation(v_outbox, v_device, v_token);
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE)
     OR COALESCE((v_result->>'conflict')::BOOLEAN, FALSE) IS NOT TRUE
     OR v_result->>'error_code' IS DISTINCT FROM 'IDEMPOTENCY_CONFLICT' THEN
    RAISE EXCEPTION 'Idempotency identity collision was misclassified: %', v_result;
  END IF;
  RAISE NOTICE 'PASS: idempotency identity collision is reported as a conflict';
END
$idempotency_conflict$;

RESET ROLE;

DO $outbox_state_assertions$
DECLARE
  v_pending INTEGER;
  v_failed INTEGER;
  v_conflict_retry_count INTEGER;
BEGIN
  SELECT count(*) INTO v_pending
  FROM public.sync_outbox
  WHERE idempotency_key IN (
    '98000000-0000-4000-8000-000000000001',
    '98000000-0000-4000-8000-000000000002',
    '98000000-0000-4000-8000-000000000003',
    '98000000-0000-4000-8000-000000000004',
    '98000000-0000-4000-8000-000000000005',
    '98000000-0000-4000-8000-000000000021'
  ) AND status = 'PENDING' AND retry_count = 0;
  IF v_pending <> 6 THEN
    RAISE EXCEPTION 'Expected 6 retryable/cancelled entries to remain PENDING with retry_count 0; got %', v_pending;
  END IF;

  SELECT count(*) INTO v_failed
  FROM public.sync_outbox
  WHERE idempotency_key = '98000000-0000-4000-8000-000000000020'
    AND status = 'FAILED' AND retry_count = 1;
  IF v_failed <> 1 THEN
    RAISE EXCEPTION 'Permanent failure did not become FAILED with retry_count 1';
  END IF;

  SELECT retry_count INTO v_conflict_retry_count
  FROM public.sync_outbox
  WHERE idempotency_key = '98000000-0000-4000-8000-000000000022'
    AND status = 'FAILED';
  IF v_conflict_retry_count IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'Idempotency conflict did not remain a terminal audited Outbox failure';
  END IF;
  RAISE NOTICE 'PASS: persisted Outbox states and retry counters match classification';
END
$outbox_state_assertions$;

ROLLBACK;
