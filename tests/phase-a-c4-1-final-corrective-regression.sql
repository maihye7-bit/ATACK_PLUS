-- Phase A / C4.1 final corrective regression.
-- Self-contained fixtures; everything rolls back.
-- Covers post-lock revalidation, retryable retry budget, idempotency,
-- lazy counter cleanup and permission/store isolation on genuine pgcrypto.
\set ON_ERROR_STOP on

BEGIN;

-- Forced SQLSTATE trigger for Outbox classification tests.
CREATE OR REPLACE FUNCTION pg_temp.c41f_raise_category_sqlstate()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $c41f_trigger$
DECLARE
  v_code TEXT := NULLIF(current_setting('c41f.test_sqlstate', TRUE), '');
  v_record TEXT := NULLIF(current_setting('c41f.test_record', TRUE), '');
BEGIN
  IF v_code IS NOT NULL AND v_record IS NOT NULL AND NEW.id = v_record::UUID THEN
    RAISE EXCEPTION 'forced C4.1 final SQLSTATE %', v_code USING ERRCODE = v_code;
  END IF;
  RETURN NEW;
END;
$c41f_trigger$;

CREATE OR REPLACE FUNCTION pg_temp.c41f_delete_row_on_counter_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $c41f_counter_trigger$
DECLARE
  v_outbox UUID := NULLIF(current_setting('c41f.delete_outbox_id', TRUE), '')::UUID;
  v_conflict UUID := NULLIF(current_setting('c41f.delete_conflict_id', TRUE), '')::UUID;
BEGIN
  IF v_outbox IS NOT NULL THEN
    DELETE FROM public.sync_outbox WHERE id = v_outbox AND store_id = NEW.store_id;
  END IF;
  IF v_conflict IS NOT NULL THEN
    DELETE FROM public.sync_conflicts WHERE id = v_conflict AND store_id = NEW.store_id;
  END IF;
  RETURN NEW;
END;
$c41f_counter_trigger$;

DROP TRIGGER IF EXISTS trg_test_c41f_category_sqlstate ON public.categories;
CREATE TRIGGER trg_test_c41f_category_sqlstate
BEFORE INSERT ON public.categories
FOR EACH ROW EXECUTE FUNCTION pg_temp.c41f_raise_category_sqlstate();

DROP TRIGGER IF EXISTS trg_test_c41f_counter_cleanup ON public.store_sync_counters;
CREATE TRIGGER trg_test_c41f_counter_cleanup
BEFORE INSERT ON public.store_sync_counters
FOR EACH ROW EXECUTE FUNCTION pg_temp.c41f_delete_row_on_counter_insert();

-- Fixtures as the database owner.
DO $c41f_fixtures$
DECLARE
  v_store_a UUID := 'f4100000-0000-4000-8000-000000000001';
  v_store_b UUID := 'f4100000-0000-4000-8000-000000000002';
  v_store_c UUID := 'f4100000-0000-4000-8000-000000000003';
  v_owner_a UUID := 'f4100000-0000-4000-8000-000000000011';
  v_owner_b UUID := 'f4100000-0000-4000-8000-000000000012';
  v_seller_a UUID := 'f4100000-0000-4000-8000-000000000013';
  v_owner_c UUID := 'f4100000-0000-4000-8000-000000000014';
  v_owner_a_auth UUID := 'f4100000-0000-4000-8000-000000000091';
  v_owner_b_auth UUID := 'f4100000-0000-4000-8000-000000000092';
  v_seller_a_auth UUID := 'f4100000-0000-4000-8000-000000000093';
  v_owner_c_auth UUID := 'f4100000-0000-4000-8000-000000000094';
  v_cat_1 UUID := 'f4180000-0000-4000-8000-0000000000b1';
  v_cat_2 UUID := 'f4180000-0000-4000-8000-0000000000b2';
  v_cat_3 UUID := 'f4180000-0000-4000-8000-0000000000b3';
  v_cat_4 UUID := 'f4180000-0000-4000-8000-0000000000b4';
  v_cat_c UUID := 'f4180000-0000-4000-8000-0000000000b5';
  v_conflict_1 UUID := 'f4180000-0000-4000-8000-0000000000c1';
  v_conflict_2 UUID := 'f4180000-0000-4000-8000-0000000000c2';
  v_conflict_3 UUID := 'f4180000-0000-4000-8000-0000000000c3';
  v_conflict_4 UUID := 'f4180000-0000-4000-8000-0000000000c4';
  v_conflict_c UUID := 'f4180000-0000-4000-8000-0000000000c5';
BEGIN
  INSERT INTO public.stores(id, name) VALUES
    (v_store_a, 'C4.1f Store A'),
    (v_store_b, 'C4.1f Store B'),
    (v_store_c, 'C4.1f Store C');

  INSERT INTO public.users(id, auth_user_id, store_id, username, full_name, is_active) VALUES
    (v_owner_a, v_owner_a_auth, v_store_a, 'c41f_owner_a', 'C4.1f Owner A', TRUE),
    (v_seller_a, v_seller_a_auth, v_store_a, 'c41f_seller_a', 'C4.1f Seller A', TRUE),
    (v_owner_b, v_owner_b_auth, v_store_b, 'c41f_owner_b', 'C4.1f Owner B', TRUE),
    (v_owner_c, v_owner_c_auth, v_store_c, 'c41f_owner_c', 'C4.1f Owner C', TRUE);

  INSERT INTO public.user_roles(user_id, role_id) VALUES
    (v_owner_a, 'owner'), (v_seller_a, 'cashier'),
    (v_owner_b, 'owner'), (v_owner_c, 'owner');

  INSERT INTO public.categories(id, store_id, name, is_active) VALUES
    (v_cat_1, v_store_a, 'C4.1f conflict one before', TRUE),
    (v_cat_2, v_store_a, 'C4.1f conflict two before', TRUE),
    (v_cat_3, v_store_a, 'C4.1f conflict three before', TRUE),
    (v_cat_4, v_store_a, 'C4.1f conflict four before', TRUE),
    (v_cat_c, v_store_c, 'C4.1f conflict C before', TRUE);

  INSERT INTO public.sync_conflicts(
    id, store_id, table_name, record_uuid, conflict_type,
    local_record_json, remote_record_json, resolution_status
  ) VALUES
    (v_conflict_1, v_store_a, 'categories', v_cat_1, 'DUPLICATE',
     jsonb_build_object('id', v_cat_1, 'store_id', v_store_a, 'name', 'C4.1f local one'),
     jsonb_build_object('id', v_cat_1, 'store_id', v_store_a, 'name', 'C4.1f remote one'),
     'PENDING'),
    (v_conflict_2, v_store_a, 'categories', v_cat_2, 'PRICE',
     jsonb_build_object('id', v_cat_2, 'store_id', v_store_a, 'name', 'C4.1f local two'),
     jsonb_build_object('id', v_cat_2, 'store_id', v_store_a, 'name', 'C4.1f remote two'),
     'PENDING'),
    (v_conflict_4, v_store_a, 'categories', v_cat_4, 'DUPLICATE',
     jsonb_build_object('id', v_cat_4, 'store_id', v_store_a, 'name', 'C4.1f local four'),
     jsonb_build_object('id', v_cat_4, 'store_id', v_store_a, 'name', 'C4.1f remote four'),
     'PENDING'),
    (v_conflict_c, v_store_c, 'categories', v_cat_c, 'DUPLICATE',
     jsonb_build_object('id', v_cat_c, 'store_id', v_store_c, 'name', 'C4.1f local C'),
     jsonb_build_object('id', v_cat_c, 'store_id', v_store_c, 'name', 'C4.1f remote C'),
     'PENDING');

  -- Snapshot carries a different store_id on purpose. The normal snapshot
  -- guard blocks this, so the corrupt fixture is inserted with row triggers
  -- disabled and a matching raw fingerprint to test the resolver's own
  -- post-lock snapshot validation.
  PERFORM set_config('session_replication_role', 'replica', TRUE);
  INSERT INTO public.sync_conflicts(
    id, store_id, table_name, record_uuid, conflict_type,
    local_record_json, remote_record_json, resolution_status, conflict_fingerprint
  ) VALUES (
    v_conflict_3, v_store_a, 'categories', v_cat_3, 'DUPLICATE',
    jsonb_build_object('id', v_cat_3, 'store_id', v_store_b, 'name', 'C4.1f wrong-store snapshot'),
    jsonb_build_object('id', v_cat_3, 'store_id', v_store_a, 'name', 'C4.1f remote three'),
    'PENDING',
    encode(public.atack_digest(convert_to(concat_ws('|',
      v_store_a::TEXT, 'categories', v_cat_3::TEXT, '',
      encode(public.atack_digest(convert_to(jsonb_build_object(
        'id', v_cat_3, 'store_id', v_store_b, 'name', 'C4.1f wrong-store snapshot')::TEXT, 'UTF8'), 'sha256'), 'hex'),
      encode(public.atack_digest(convert_to(jsonb_build_object(
        'id', v_cat_3, 'store_id', v_store_a, 'name', 'C4.1f remote three')::TEXT, 'UTF8'), 'sha256'), 'hex')
    ), 'UTF8'), 'sha256'), 'hex')
  );
  PERFORM set_config('session_replication_role', 'origin', TRUE);

  -- Store C starts without a counter row so lazy cleanup can be proven.
  DELETE FROM public.store_sync_counters WHERE store_id = v_store_c;
END
$c41f_fixtures$;

-- ---------------------------------------------------------------------------
-- 1. Authenticated scenarios.
-- ---------------------------------------------------------------------------
SET LOCAL ROLE authenticated;

DO $c41f_authenticated$
DECLARE
  v_store_a UUID := 'f4100000-0000-4000-8000-000000000001';
  v_store_b UUID := 'f4100000-0000-4000-8000-000000000002';
  v_store_c UUID := 'f4100000-0000-4000-8000-000000000003';
  v_owner_a UUID := 'f4100000-0000-4000-8000-000000000011';
  v_seller_a UUID := 'f4100000-0000-4000-8000-000000000013';
  v_owner_c UUID := 'f4100000-0000-4000-8000-000000000014';
  v_owner_a_auth UUID := 'f4100000-0000-4000-8000-000000000091';
  v_owner_c_auth UUID := 'f4100000-0000-4000-8000-000000000094';
  v_seller_a_auth UUID := 'f4100000-0000-4000-8000-000000000093';
  v_conflict_1 UUID := 'f4180000-0000-4000-8000-0000000000c1';
  v_conflict_2 UUID := 'f4180000-0000-4000-8000-0000000000c2';
  v_conflict_3 UUID := 'f4180000-0000-4000-8000-0000000000c3';
  v_conflict_4 UUID := 'f4180000-0000-4000-8000-0000000000c4';
  v_conflict_c UUID := 'f4180000-0000-4000-8000-0000000000c5';
  v_record_1 UUID := 'f4190000-0000-4000-8000-0000000000d1';
  v_record_2 UUID := 'f4190000-0000-4000-8000-0000000000d2';
  v_record_3 UUID := 'f4190000-0000-4000-8000-0000000000d3';
  v_record_4 UUID := 'f4190000-0000-4000-8000-0000000000d4';
  v_record_c UUID := 'f4190000-0000-4000-8000-0000000000d5';
  v_key_1 UUID := 'f41a0000-0000-4000-8000-0000000000e1';
  v_key_2 UUID := 'f41a0000-0000-4000-8000-0000000000e2';
  v_key_3 UUID := 'f41a0000-0000-4000-8000-0000000000e3';
  v_key_4 UUID := 'f41a0000-0000-4000-8000-0000000000e4';
  v_key_c UUID := 'f41a0000-0000-4000-8000-0000000000e5';
  v_device_a_json JSONB;
  v_device_c_json JSONB;
  v_device_a TEXT;
  v_token_a TEXT;
  v_device_c TEXT;
  v_token_c TEXT;
  v_outbox_1 UUID;
  v_outbox_2 UUID;
  v_outbox_3 UUID;
  v_outbox_4 UUID;
  v_outbox_c UUID;
  v_result JSONB;
  v_state TEXT;
  v_message TEXT;
  v_denied BOOLEAN;
BEGIN
  IF current_user <> 'authenticated' THEN
    RAISE EXCEPTION 'C4.1f tests must run as authenticated, got %', current_user;
  END IF;

  ---------------------------------------------------------------------------
  -- Register one device for store A and one for store C through the RPC.
  ---------------------------------------------------------------------------
  PERFORM set_config('request.jwt.claim.sub', v_owner_a_auth::TEXT, TRUE);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', TRUE);
  v_device_a_json := public.register_sync_device(v_owner_a, 'C4.1f A device', 'DESKTOP');
  v_device_a := v_device_a_json->>'device_id';
  v_token_a := v_device_a_json->>'device_token';
  IF v_device_a IS NULL OR v_token_a IS NULL THEN
    RAISE EXCEPTION 'C4.1f could not register store A device: %', v_device_a_json;
  END IF;

  PERFORM set_config('request.jwt.claim.sub', v_owner_c_auth::TEXT, TRUE);
  v_device_c_json := public.register_sync_device(v_owner_c, 'C4.1f C device', 'DESKTOP');
  v_device_c := v_device_c_json->>'device_id';
  v_token_c := v_device_c_json->>'device_token';
  IF v_device_c IS NULL OR v_token_c IS NULL THEN
    RAISE EXCEPTION 'C4.1f could not register store C device: %', v_device_c_json;
  END IF;

  ---------------------------------------------------------------------------
  -- Cross-store isolation and permission boundaries.
  ---------------------------------------------------------------------------
  PERFORM set_config('request.jwt.claim.sub', v_owner_a_auth::TEXT, TRUE);

  v_denied := FALSE;
  BEGIN
    PERFORM 1 FROM public.preflight_invoice_stock_links(v_store_b);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_message = MESSAGE_TEXT;
    IF v_state <> '42501' OR v_message NOT LIKE '%active member of this store%' THEN
      RAISE EXCEPTION 'C4.1f cross-store preflight failed with unexpected error: % %', v_state, v_message;
    END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1f cross-store preflight was allowed';
  END IF;

  v_denied := FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      v_conflict_c, 'ACCEPT_REMOTE', v_owner_a, 'C4.1f cross-store resolution attempt', NULL);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    IF v_message NOT LIKE '%Authenticated store membership required%' THEN
      RAISE EXCEPTION 'C4.1f cross-store conflict failed with unexpected error: %', v_message;
    END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1f cross-store conflict resolution was allowed';
  END IF;

  -- Seller has no sync.manage permission.
  PERFORM set_config('request.jwt.claim.sub', v_seller_a_auth::TEXT, TRUE);
  v_denied := FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      v_conflict_1, 'ACCEPT_REMOTE', v_seller_a, 'C4.1f seller resolution attempt', NULL);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    IF v_message NOT LIKE '%sync.manage permission required%' THEN
      RAISE EXCEPTION 'C4.1f seller conflict failed with unexpected error: %', v_message;
    END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1f seller without sync.manage resolved a conflict';
  END IF;

  ---------------------------------------------------------------------------
  -- Store C outbox and lazy counter cleanup fixtures.
  ---------------------------------------------------------------------------
  PERFORM set_config('request.jwt.claim.sub', v_owner_c_auth::TEXT, TRUE);

  v_outbox_c := public.create_outbox_entry(
    v_store_c, v_device_c, 'categories', 'INSERT', v_record_c, v_key_c,
    jsonb_build_object('id', v_record_c, 'store_id', v_store_c,
      'name', 'C4.1f lazy counter outbox', 'is_active', TRUE),
    v_token_c
  );
  IF v_outbox_c IS NULL THEN
    RAISE EXCEPTION 'C4.1f could not create store C outbox fixture';
  END IF;

  -- A cross-store caller cannot execute the 3-argument Outbox wrapper.
  PERFORM set_config('request.jwt.claim.sub', v_owner_a_auth::TEXT, TRUE);
  v_denied := FALSE;
  BEGIN
    PERFORM public.apply_outbox_operation(v_outbox_c, v_device_c, v_token_c);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    IF v_message NOT LIKE '%Device authentication failed%' THEN
      RAISE EXCEPTION 'C4.1f cross-store Outbox wrapper failed unexpectedly: %', v_message;
    END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1f cross-store Outbox wrapper was allowed';
  END IF;

  -- Authenticated cannot call the 1-argument service entry point.
  v_denied := FALSE;
  BEGIN
    PERFORM public.apply_outbox_operation(v_outbox_c);
  EXCEPTION WHEN insufficient_privilege THEN
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1f authenticated executed the tokenless Outbox function';
  END IF;

  ---------------------------------------------------------------------------
  -- Outbox idempotency after successful application (store A).
  ---------------------------------------------------------------------------
  v_outbox_1 := public.create_outbox_entry(
    v_store_a, v_device_a, 'categories', 'INSERT', v_record_1, v_key_1,
    jsonb_build_object('id', v_record_1, 'store_id', v_store_a,
      'name', 'C4.1f idempotent category', 'is_active', TRUE),
    v_token_a
  );
  IF v_outbox_1 IS NULL THEN
    RAISE EXCEPTION 'C4.1f could not create store A outbox fixture';
  END IF;

  v_result := public.apply_outbox_operation(v_outbox_1, v_device_a, v_token_a);
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE) IS NOT TRUE
     OR COALESCE((v_result->>'duplicate')::BOOLEAN, FALSE) IS TRUE THEN
    RAISE EXCEPTION 'C4.1f first Outbox application failed: %', v_result;
  END IF;

  v_result := public.apply_outbox_operation(v_outbox_1, v_device_a, v_token_a);
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE) IS NOT TRUE
     OR COALESCE((v_result->>'duplicate')::BOOLEAN, FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'C4.1f second Outbox application was not an idempotent duplicate: %', v_result;
  END IF;

  ---------------------------------------------------------------------------
  -- Retryable classification preserves retry_count; permanent failure burns it.
  ---------------------------------------------------------------------------
  v_outbox_2 := public.create_outbox_entry(
    v_store_a, v_device_a, 'categories', 'INSERT', v_record_2, v_key_2,
    jsonb_build_object('id', v_record_2, 'store_id', v_store_a,
      'name', 'C4.1f retryable category', 'is_active', TRUE),
    v_token_a
  );
  PERFORM set_config('c41f.test_record', v_record_2::TEXT, TRUE);
  PERFORM set_config('c41f.test_sqlstate', '40P01', TRUE);
  v_result := public.apply_outbox_operation(v_outbox_2, v_device_a, v_token_a);
  IF COALESCE((v_result->>'success')::BOOLEAN, TRUE) IS NOT FALSE
     OR COALESCE((v_result->>'retryable')::BOOLEAN, FALSE) IS NOT TRUE
     OR v_result->>'error_code' IS DISTINCT FROM '40P01' THEN
    RAISE EXCEPTION 'C4.1f 40P01 was not retryable: %', v_result;
  END IF;

  PERFORM set_config('c41f.test_sqlstate', '55P03', TRUE);
  v_result := public.apply_outbox_operation(v_outbox_2, v_device_a, v_token_a);
  IF COALESCE((v_result->>'success')::BOOLEAN, TRUE) IS NOT FALSE
     OR COALESCE((v_result->>'retryable')::BOOLEAN, FALSE) IS NOT TRUE
     OR v_result->>'error_code' IS DISTINCT FROM '55P03' THEN
    RAISE EXCEPTION 'C4.1f 55P03 was not retryable: %', v_result;
  END IF;

  PERFORM set_config('c41f.test_sqlstate', '', TRUE);
  v_result := public.apply_outbox_operation(v_outbox_2, v_device_a, v_token_a);
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'C4.1f retry after transient errors did not succeed: %', v_result;
  END IF;

  v_outbox_3 := public.create_outbox_entry(
    v_store_a, v_device_a, 'categories', 'INSERT', v_record_3, v_key_3,
    jsonb_build_object('id', v_record_3, 'store_id', v_store_a,
      'name', 'C4.1f permanent category', 'is_active', TRUE),
    v_token_a
  );
  PERFORM set_config('c41f.test_record', v_record_3::TEXT, TRUE);
  PERFORM set_config('c41f.test_sqlstate', 'P0001', TRUE);
  v_result := public.apply_outbox_operation(v_outbox_3, v_device_a, v_token_a);
  IF COALESCE((v_result->>'success')::BOOLEAN, TRUE) IS NOT FALSE
     OR COALESCE((v_result->>'retryable')::BOOLEAN, TRUE) IS NOT FALSE
     OR v_result->>'error_code' IS DISTINCT FROM 'P0001' THEN
    RAISE EXCEPTION 'C4.1f permanent failure was misclassified: %', v_result;
  END IF;
  PERFORM set_config('c41f.test_sqlstate', '', TRUE);
  PERFORM set_config('c41f.test_record', '', TRUE);

  ---------------------------------------------------------------------------
  -- Conflict resolution: happy path, idempotent retry, changed retry rejection.
  ---------------------------------------------------------------------------
  v_result := public.resolve_sync_conflict(
    v_conflict_1, 'ACCEPT_REMOTE', v_owner_a,
    'C4.1f owner accepted remote metadata', NULL);
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE) IS NOT TRUE
     OR COALESCE((v_result->>'duplicate')::BOOLEAN, TRUE) IS NOT FALSE
     OR v_result->>'operation' IS DISTINCT FROM 'UPDATE' THEN
    RAISE EXCEPTION 'C4.1f happy conflict resolution failed: %', v_result;
  END IF;

  v_result := public.resolve_sync_conflict(
    v_conflict_1, 'ACCEPT_REMOTE', v_owner_a,
    'C4.1f owner accepted remote metadata', NULL);
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE) IS NOT TRUE
     OR COALESCE((v_result->>'duplicate')::BOOLEAN, FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'C4.1f exact conflict retry was not an idempotent duplicate: %', v_result;
  END IF;

  v_denied := FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      v_conflict_1, 'ACCEPT_LOCAL', v_owner_a,
      'C4.1f owner changed the decision later', NULL);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    IF v_message NOT LIKE '%already resolved by a different decision request%' THEN
      RAISE EXCEPTION 'C4.1f changed conflict retry failed unexpectedly: %', v_message;
    END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1f changed conflict decision was accepted after resolution';
  END IF;

  ---------------------------------------------------------------------------
  -- Conflict validation: non-DUPLICATE type, wrong snapshot identity,
  -- wrong final payload identity.
  ---------------------------------------------------------------------------
  v_denied := FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      v_conflict_2, 'ACCEPT_REMOTE', v_owner_a,
      'C4.1f price conflict attempt', NULL);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    IF v_message NOT LIKE '%requires a dedicated domain resolution workflow%' THEN
      RAISE EXCEPTION 'C4.1f non-DUPLICATE conflict failed unexpectedly: %', v_message;
    END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1f non-DUPLICATE conflict was resolved generically';
  END IF;

  v_denied := FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      v_conflict_3, 'ACCEPT_LOCAL', v_owner_a,
      'C4.1f wrong snapshot identity attempt', NULL);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    IF v_message NOT LIKE '%Conflict snapshots must describe the exact conflict id and store_id%' THEN
      RAISE EXCEPTION 'C4.1f wrong snapshot conflict failed unexpectedly: %', v_message;
    END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1f wrong snapshot identity was accepted';
  END IF;

  v_denied := FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      v_conflict_4, 'MERGE', v_owner_a,
      'C4.1f wrong merge payload identity attempt',
      jsonb_build_object('id', 'f4180000-0000-4000-8000-0000000000b9',
        'store_id', v_store_a, 'name', 'C4.1f merged name'));
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    IF v_message NOT LIKE '%Resolution payload must contain the exact conflict id and store_id%' THEN
      RAISE EXCEPTION 'C4.1f wrong merge payload failed unexpectedly: %', v_message;
    END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'C4.1f wrong merge payload identity was accepted';
  END IF;

  ---------------------------------------------------------------------------
  -- Lazy counter cleanup through the missing-row path (single-session
  -- simulation of deletion between the unlocked read and the row lock).
  ---------------------------------------------------------------------------
  PERFORM set_config('request.jwt.claim.sub', v_owner_c_auth::TEXT, TRUE);
  PERFORM set_config('c41f.delete_outbox_id', v_outbox_c::TEXT, TRUE);
  v_result := public.apply_outbox_operation(v_outbox_c, v_device_c, v_token_c);
  PERFORM set_config('c41f.delete_outbox_id', '', TRUE);
  IF COALESCE((v_result->>'success')::BOOLEAN, TRUE) IS NOT FALSE
     OR v_result->>'error' IS DISTINCT FROM 'Outbox entry not found' THEN
    RAISE EXCEPTION 'C4.1f missing Outbox row was not reported correctly: %', v_result;
  END IF;

  PERFORM set_config('request.jwt.claim.sub', v_owner_c_auth::TEXT, TRUE);
  PERFORM set_config('c41f.delete_conflict_id', v_conflict_c::TEXT, TRUE);
  v_result := public.resolve_sync_conflict(
    v_conflict_c, 'ACCEPT_REMOTE', v_owner_c,
    'C4.1f lazy counter conflict fixture', NULL);
  PERFORM set_config('c41f.delete_conflict_id', '', TRUE);
  IF COALESCE((v_result->>'success')::BOOLEAN, TRUE) IS NOT FALSE
     OR v_result->>'error' IS DISTINCT FROM 'Conflict not found' THEN
    RAISE EXCEPTION 'C4.1f missing conflict row was not reported correctly: %', v_result;
  END IF;

  -- Existing counter rows must not be deleted by the missing-row path.
  PERFORM set_config('request.jwt.claim.sub', v_owner_a_auth::TEXT, TRUE);
  v_outbox_4 := public.create_outbox_entry(
    v_store_a, v_device_a, 'categories', 'INSERT', v_record_4, v_key_4,
    jsonb_build_object('id', v_record_4, 'store_id', v_store_a,
      'name', 'C4.1f existing counter outbox', 'is_active', TRUE),
    v_token_a
  );
  PERFORM set_config('c41f.delete_outbox_id', v_outbox_4::TEXT, TRUE);
  v_result := public.apply_outbox_operation(v_outbox_4, v_device_a, v_token_a);
  PERFORM set_config('c41f.delete_outbox_id', '', TRUE);
  IF COALESCE((v_result->>'success')::BOOLEAN, TRUE) IS NOT FALSE
     OR v_result->>'error' IS DISTINCT FROM 'Outbox entry not found' THEN
    RAISE EXCEPTION 'C4.1f existing-counter missing row was not reported correctly: %', v_result;
  END IF;
END
$c41f_authenticated$;

RESET ROLE;

-- ---------------------------------------------------------------------------
-- 2. Final database state, genuine extension, contract and privilege checks.
-- ---------------------------------------------------------------------------
DO $c41f_state$
DECLARE
  v_store_a UUID := 'f4100000-0000-4000-8000-000000000001';
  v_store_c UUID := 'f4100000-0000-4000-8000-000000000003';
  v_owner_a UUID := 'f4100000-0000-4000-8000-000000000011';
  v_owner_c UUID := 'f4100000-0000-4000-8000-000000000014';
  v_conflict_1 UUID := 'f4180000-0000-4000-8000-0000000000c1';
  v_conflict_2 UUID := 'f4180000-0000-4000-8000-0000000000c2';
  v_conflict_3 UUID := 'f4180000-0000-4000-8000-0000000000c3';
  v_conflict_4 UUID := 'f4180000-0000-4000-8000-0000000000c4';
  v_conflict_c UUID := 'f4180000-0000-4000-8000-0000000000c5';
  v_record_1 UUID := 'f4190000-0000-4000-8000-0000000000d1';
  v_record_2 UUID := 'f4190000-0000-4000-8000-0000000000d2';
  v_record_3 UUID := 'f4190000-0000-4000-8000-0000000000d3';
  v_record_4 UUID := 'f4190000-0000-4000-8000-0000000000d4';
  v_record_c UUID := 'f4190000-0000-4000-8000-0000000000d5';
  v_key_1 UUID := 'f41a0000-0000-4000-8000-0000000000e1';
  v_key_2 UUID := 'f41a0000-0000-4000-8000-0000000000e2';
  v_key_3 UUID := 'f41a0000-0000-4000-8000-0000000000e3';
  v_key_4 UUID := 'f41a0000-0000-4000-8000-0000000000e4';
  v_cat_1 UUID := 'f4180000-0000-4000-8000-0000000000b1';
  v_cat_2 UUID := 'f4180000-0000-4000-8000-0000000000b2';
  v_cat_3 UUID := 'f4180000-0000-4000-8000-0000000000b3';
  v_cat_4 UUID := 'f4180000-0000-4000-8000-0000000000b4';
  v_src TEXT;
  v_cfg TEXT[];
  v_secdef BOOLEAN;
  v_volatile "char";
  v_digest TEXT;
BEGIN
  -- Genuine pgcrypto extension verification.
  IF NOT EXISTS (
    SELECT 1 FROM pg_extension e JOIN pg_namespace n ON n.oid = e.extnamespace
     WHERE e.extname = 'pgcrypto' AND e.extversion = '1.3' AND n.nspname = 'extensions'
  ) THEN
    RAISE EXCEPTION 'C4.1f genuine pgcrypto 1.3 is not installed in extensions';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'uuid-ossp' AND extversion = '1.1') THEN
    RAISE EXCEPTION 'C4.1f genuine uuid-ossp 1.1 is not installed';
  END IF;
  v_digest := encode(public.atack_digest(convert_to('abc', 'UTF8'), 'sha256'), 'hex');
  IF v_digest IS DISTINCT FROM 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad' THEN
    RAISE EXCEPTION 'C4.1f atack_digest sha256 mismatch: %', v_digest;
  END IF;
  v_digest := encode(extensions.digest(convert_to('abc', 'UTF8'), 'sha256'), 'hex');
  IF v_digest IS DISTINCT FROM 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad' THEN
    RAISE EXCEPTION 'C4.1f genuine pgcrypto digest sha256 mismatch: %', v_digest;
  END IF;

  -- Outbox idempotency and retry state.
  IF NOT EXISTS (SELECT 1 FROM public.categories WHERE id = v_record_1 AND store_id = v_store_a) THEN
    RAISE EXCEPTION 'C4.1f idempotent Outbox target was not created';
  END IF;
  IF (SELECT count(*) FROM public.categories WHERE id = v_record_1 AND store_id = v_store_a) <> 1 THEN
    RAISE EXCEPTION 'C4.1f idempotent Outbox created duplicate targets';
  END IF;
  IF (SELECT count(*) FROM public.processed_operations
       WHERE store_id = v_store_a AND operation_id = v_key_1) <> 1 THEN
    RAISE EXCEPTION 'C4.1f idempotent Outbox registered more than one processed operation';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_outbox
     WHERE store_id = v_store_a AND idempotency_key = v_key_1
       AND status = 'SYNCED' AND retry_count = 0
  ) THEN
    RAISE EXCEPTION 'C4.1f idempotent Outbox row state is wrong';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.categories WHERE id = v_record_2 AND store_id = v_store_a) THEN
    RAISE EXCEPTION 'C4.1f retryable Outbox target missing after retry';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_outbox
     WHERE store_id = v_store_a AND idempotency_key = v_key_2
       AND status = 'SYNCED' AND retry_count = 0
  ) THEN
    RAISE EXCEPTION 'C4.1f transient errors did not preserve retry_count 0';
  END IF;
  IF EXISTS (SELECT 1 FROM public.categories WHERE id = v_record_3 AND store_id = v_store_a) THEN
    RAISE EXCEPTION 'C4.1f permanent Outbox failure inserted a target';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_outbox
     WHERE store_id = v_store_a AND idempotency_key = v_key_3
       AND status = 'FAILED' AND retry_count = 1
  ) THEN
    RAISE EXCEPTION 'C4.1f permanent Outbox failure did not burn retry_count';
  END IF;

  -- Lazy counter cleanup: store C has no counter row, store A keeps its row.
  IF EXISTS (SELECT 1 FROM public.store_sync_counters WHERE store_id = v_store_c) THEN
    RAISE EXCEPTION 'C4.1f lazy counter row remained for store C';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.store_sync_counters WHERE store_id = v_store_a) THEN
    RAISE EXCEPTION 'C4.1f pre-existing counter row for store A was deleted';
  END IF;
  IF EXISTS (SELECT 1 FROM public.sync_outbox WHERE store_id = v_store_c) THEN
    RAISE EXCEPTION 'C4.1f store C outbox row was not removed by the simulated race';
  END IF;
  IF EXISTS (SELECT 1 FROM public.sync_conflicts WHERE id = v_conflict_c) THEN
    RAISE EXCEPTION 'C4.1f store C conflict row was not removed by the simulated race';
  END IF;
  IF EXISTS (SELECT 1 FROM public.categories WHERE id IN (v_record_c, v_record_4)) THEN
    RAISE EXCEPTION 'C4.1f missing-row path created a category target';
  END IF;

  -- Conflict resolution final state and single audit event.
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflicts
     WHERE id = v_conflict_1 AND resolution_status = 'ACCEPT_REMOTE'
       AND resolved_by = v_owner_a AND resolution_request_hash IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'C4.1f happy conflict was not persisted';
  END IF;
  IF (SELECT count(*) FROM public.audit_logs
       WHERE entity_type = 'sync_conflicts' AND entity_id = v_conflict_1 AND action = 'SYNC') <> 1 THEN
    RAISE EXCEPTION 'C4.1f idempotent conflict retry produced a duplicate audit event';
  END IF;
  IF (SELECT name FROM public.categories WHERE id = v_cat_1) IS DISTINCT FROM 'C4.1f remote one' THEN
    RAISE EXCEPTION 'C4.1f happy conflict did not apply the selected metadata';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflicts
     WHERE id = v_conflict_2 AND resolution_status = 'PENDING'
  ) OR (SELECT name FROM public.categories WHERE id = v_cat_2) IS DISTINCT FROM 'C4.1f conflict two before' THEN
    RAISE EXCEPTION 'C4.1f non-DUPLICATE conflict was modified';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflicts
     WHERE id = v_conflict_3 AND resolution_status = 'PENDING'
  ) OR (SELECT name FROM public.categories WHERE id = v_cat_3) IS DISTINCT FROM 'C4.1f conflict three before' THEN
    RAISE EXCEPTION 'C4.1f wrong-snapshot conflict was modified';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflicts
     WHERE id = v_conflict_4 AND resolution_status = 'PENDING'
  ) OR (SELECT name FROM public.categories WHERE id = v_cat_4) IS DISTINCT FROM 'C4.1f conflict four before' THEN
    RAISE EXCEPTION 'C4.1f wrong-payload conflict was modified';
  END IF;

  -- Function contract: lock order and post-lock revalidation text markers.
  SELECT p.prosrc, p.proconfig, p.prosecdef INTO v_src, v_cfg, v_secdef
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'apply_outbox_operation' AND p.pronargs = 1;
  IF v_src IS NULL OR NOT v_secdef THEN
    RAISE EXCEPTION 'C4.1f apply_outbox_operation is missing or not SECURITY DEFINER';
  END IF;
  IF position('_lock_store_sync_counter' in v_src) = 0
     OR position('Authentication required' in v_src) = 0
     OR position('_lock_store_sync_counter' in v_src) < position('Authentication required' in v_src)
     OR position('WHERE id = p_outbox_id FOR UPDATE' in v_src) = 0
     OR position('WHERE id = p_outbox_id FOR UPDATE' in v_src) < position('_lock_store_sync_counter' in v_src)
     OR position('RETURNING TRUE INTO v_created_counter' in v_src) = 0
     OR position('DELETE FROM public.store_sync_counters' in v_src) = 0 THEN
    RAISE EXCEPTION 'C4.1f apply_outbox_operation lock order or counter cleanup is wrong';
  END IF;
  -- Post-lock device, table and payload checks must occur after the row lock.
  IF (length(v_src) - position('Outbox device is not registered for this store' in reverse(v_src)) + 1)
        < position('WHERE id = p_outbox_id FOR UPDATE' in v_src)
     OR (length(v_src) - position('Permission denied for Outbox table %' in reverse(v_src)) + 1)
        < position('WHERE id = p_outbox_id FOR UPDATE' in v_src)
     OR position('Outbox payload hash validation failed' in v_src) = 0
     OR position('Outbox payload hash validation failed' in v_src)
        < position('WHERE id = p_outbox_id FOR UPDATE' in v_src) THEN
    RAISE EXCEPTION 'C4.1f apply_outbox_operation post-lock revalidation is missing';
  END IF;
  IF NOT ('search_path=pg_catalog, public, pg_temp' = ANY(COALESCE(v_cfg, ARRAY[]::TEXT[]))) THEN
    RAISE EXCEPTION 'C4.1f apply_outbox_operation search_path is not restricted';
  END IF;

  SELECT p.prosrc, p.proconfig, p.prosecdef INTO v_src, v_cfg, v_secdef
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'resolve_sync_conflict' AND p.pronargs = 5;
  IF v_src IS NULL OR NOT v_secdef THEN
    RAISE EXCEPTION 'C4.1f resolve_sync_conflict is missing or not SECURITY DEFINER';
  END IF;
  IF position('_lock_store_sync_counter' in v_src) = 0
     OR position('_lock_store_sync_counter' in v_src) < position('Authenticated store membership required' in v_src)
     OR position('_lock_store_sync_counter' in v_src) < position('sync.manage permission required' in v_src)
     OR position('FOR UPDATE' in v_src) = 0
     OR position('FOR UPDATE' in v_src) < position('_lock_store_sync_counter' in v_src)
     OR position('RETURNING TRUE INTO v_created_counter' in v_src) = 0
     OR position('DELETE FROM public.store_sync_counters' in v_src) = 0 THEN
    RAISE EXCEPTION 'C4.1f resolve_sync_conflict lock order or counter cleanup is wrong';
  END IF;
  IF position('Conflict snapshots must describe the exact conflict id and store_id' in v_src) = 0
     OR position('Conflict snapshots must describe the exact conflict id and store_id' in v_src)
        < position('FOR UPDATE' in v_src)
     OR position('Resolution payload must contain the exact conflict id and store_id' in v_src) = 0
     OR position('Resolution payload must contain the exact conflict id and store_id' in v_src)
        < position('FOR UPDATE' in v_src)
     OR position('Conflict type % requires a dedicated domain resolution workflow' in v_src) = 0
     OR position('Conflict type % requires a dedicated domain resolution workflow' in v_src)
        < position('FOR UPDATE' in v_src) THEN
    RAISE EXCEPTION 'C4.1f resolve_sync_conflict post-lock revalidation is missing';
  END IF;

  SELECT p.prosrc, p.proconfig, p.provolatile, p.prosecdef
    INTO v_src, v_cfg, v_volatile, v_secdef
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'preflight_invoice_stock_links' AND p.pronargs = 1;
  IF v_src IS NULL OR NOT v_secdef OR v_volatile <> 's'
     OR position('inventory.adjust' in v_src) = 0
     OR position('sales.read' in v_src) = 0 THEN
    RAISE EXCEPTION 'C4.1f preflight scope changed';
  END IF;

  -- Privilege boundary assertions.
  IF has_function_privilege('authenticated', 'public.apply_outbox_operation(uuid)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.apply_outbox_operation(uuid,text,text)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.apply_outbox_operation(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.apply_outbox_operation(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.apply_outbox_operation(uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C4.1f apply_outbox_operation grants are wrong';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.resolve_sync_conflict(uuid,text,uuid,text,jsonb)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.resolve_sync_conflict(uuid,text,uuid,text,jsonb)', 'EXECUTE')
     OR has_function_privilege('service_role', 'public.resolve_sync_conflict(uuid,text,uuid,text,jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C4.1f resolve_sync_conflict grants are wrong';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.preflight_invoice_stock_links(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.preflight_invoice_stock_links(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C4.1f preflight grants are wrong';
  END IF;
  IF has_function_privilege('authenticated', 'public._lock_store_sync_counter(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public._lock_store_sync_counter(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C4.1f lock helper is executable by a client role';
  END IF;

  RAISE NOTICE 'PASS: C4.1 final corrective regression (post-lock revalidation, retries, idempotency, lazy counter cleanup, isolation)';
END
$c41f_state$;

ROLLBACK;
