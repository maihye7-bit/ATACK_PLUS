-- Stage 4 regression: explicit device lifecycle, same-store cursor FKs and canonical numeric progress.
-- Runs after D3.2 migrations 006-009 and PHASE4_REPAIR_001.
BEGIN;

DO $catalog$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema='public' AND table_name='sync_cursors'
       AND column_name='device_uuid' AND data_type='uuid' AND is_nullable='NO'
  ) THEN RAISE EXCEPTION 'sync_cursors.device_uuid typed FK column is missing'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid='public.sync_cursors'::regclass
       AND conname='fk_sync_cursors_device_store_stage4' AND contype='f'
  ) THEN RAISE EXCEPTION 'sync_cursors lacks the same-store device FK'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid='public.sync_cursors'::regclass
       AND conname='sync_cursors_nonnegative_cursor_stage4' AND contype='c'
  ) THEN RAISE EXCEPTION 'sync_cursors lacks the non-negative cursor constraint'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid='public.sync_cursors'::regclass
       AND conname='sync_cursors_cursor_mirror_stage4' AND contype='c'
  ) THEN RAISE EXCEPTION 'sync_cursors legacy cursor mirror is not constrained'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid='public.sync_delivery_pages'::regclass
       AND conname='fk_sync_delivery_pages_device_store_stage4' AND contype='f'
  ) THEN RAISE EXCEPTION 'Delivery pages lack the same-store device FK'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid='public.device_credentials'::regclass
       AND conname='fk_device_credentials_user_store_stage4' AND contype='f'
  ) THEN RAISE EXCEPTION 'Device credentials lack the same-store user FK'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid='public.device_credentials'::regclass
       AND conname='fk_device_credentials_device_store_stage4' AND contype='f'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid='public.device_credentials'::regclass
       AND conname='fk_device_credentials_registrar_store_stage4' AND contype='f'
  ) THEN RAISE EXCEPTION 'Device credentials lack same-store device/registrar FKs'; END IF;

  IF has_table_privilege('authenticated','public.devices','INSERT')
     OR has_table_privilege('authenticated','public.devices','UPDATE')
     OR has_table_privilege('authenticated','public.devices','DELETE') THEN
    RAISE EXCEPTION 'Authenticated users retain direct device lifecycle DML privileges';
  END IF;
  IF (
    SELECT count(*) FROM pg_policies
     WHERE schemaname='public' AND tablename='sync_cursors'
       AND permissive='RESTRICTIVE'
       AND policyname IN ('deny_direct_insert_sync_cursors',
                          'deny_direct_update_sync_cursors',
                          'deny_direct_delete_sync_cursors')
  ) <> 3 THEN
    RAISE EXCEPTION 'Direct client writes to sync_cursors are not denied by restrictive RLS policies';
  END IF;
  RAISE NOTICE 'PASS: Stage 4 catalog, FK, cursor and device-write ACL contracts exist';
END
$catalog$;

INSERT INTO auth.users(id)
VALUES
 ('a4200000-0000-4000-8000-000000000001'),
 ('a4200000-0000-4000-8000-000000000002')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.users(id,auth_user_id,store_id,username,full_name,is_active)
VALUES
 ('a4300000-0000-4000-8000-000000000001','a4200000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000001','stage4_owner_a','Stage 4 Owner A',TRUE),
 ('a4300000-0000-4000-8000-000000000002','a4200000-0000-4000-8000-000000000002',
  '10000000-0000-4000-8000-000000000002','stage4_owner_b','Stage 4 Owner B',TRUE)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.user_roles(user_id,role_id)
VALUES
 ('a4300000-0000-4000-8000-000000000001','owner'),
 ('a4300000-0000-4000-8000-000000000002','owner')
ON CONFLICT (user_id,role_id) DO NOTHING;

SELECT set_config('request.jwt.claim.sub','a4200000-0000-4000-8000-000000000001',TRUE);
SELECT set_config('request.jwt.claim.role','authenticated',TRUE);
SET LOCAL ROLE authenticated;

DO $register_device$
DECLARE
  v_store UUID := '10000000-0000-4000-8000-000000000001';
  v_device JSONB;
  v_device_id UUID;
  v_token TEXT;
  v_cursor BIGINT;
  v_mirror TEXT;
  v_device_uuid UUID;
  v_denied BOOLEAN;
  v_error TEXT;
  v_page JSONB;
  v_outbox UUID;
  v_record UUID := 'a4400000-0000-4000-8000-000000000001';
  v_idempotency UUID := 'a4500000-0000-4000-8000-000000000001';
  v_delivery UUID;
  v_replacement JSONB;
  v_replacement_page JSONB;
BEGIN
  v_device := public.register_sync_device(
    'a4300000-0000-4000-8000-000000000001',
    'Stage 4 Primary Device','DESKTOP'
  );
  IF COALESCE((v_device->>'success')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Owner registration/approval failed: %',v_device;
  END IF;
  v_device_id := (v_device->>'device_id')::UUID;
  v_token := v_device->>'device_token';
  IF v_token IS NULL OR v_token !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Device credential was not issued exactly once';
  END IF;
  PERFORM set_config('atack_test.stage4_device',v_device_id::TEXT,TRUE);
  PERFORM set_config('atack_test.stage4_token',v_token,TRUE);

  v_denied:=FALSE;
  BEGIN
    PERFORM public.register_sync_device(
      'a4300000-0000-4000-8000-000000000002',
      'Stage 4 Cross Store Device','PHONE'
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%active in this store%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Owner registered a device for a user in another store'; END IF;

END
$register_device$;
RESET ROLE;

-- Register a real device in Store B so Store A cannot impersonate it through any sync API.
SELECT set_config('request.jwt.claim.sub','a4200000-0000-4000-8000-000000000002',TRUE);
SET LOCAL ROLE authenticated;
DO $register_store_b_device$
DECLARE
  v_store UUID := '10000000-0000-4000-8000-000000000002';
  v_device JSONB;
  v_outbox UUID;
BEGIN
  v_device:=public.register_sync_device(
    'a4300000-0000-4000-8000-000000000002',
    'Stage 4 Store B Device','DESKTOP'
  );
  IF COALESCE((v_device->>'success')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Store B owner could not register its device: %',v_device;
  END IF;
  PERFORM set_config('atack_test.stage4_store_b_device',v_device->>'device_id',TRUE);
  PERFORM set_config('atack_test.stage4_store_b_token',v_device->>'device_token',TRUE);
  v_outbox:=public.create_outbox_entry(
    v_store,v_device->>'device_id','customers','INSERT',
    'a4400000-0000-4000-8000-000000000011',
    'a4500000-0000-4000-8000-000000000011',
    jsonb_build_object('id','a4400000-0000-4000-8000-000000000011',
                       'store_id',v_store,'code','STAGE4-STORE-B',
                       'name','Store B Pending Outbox','is_active',TRUE),
    v_device->>'device_token'
  );
  PERFORM set_config('atack_test.stage4_store_b_outbox',v_outbox::TEXT,TRUE);
END
$register_store_b_device$;
RESET ROLE;
SELECT set_config('request.jwt.claim.sub','a4200000-0000-4000-8000-000000000001',TRUE);

DO $cursor_integrity$
DECLARE
  v_store UUID := '10000000-0000-4000-8000-000000000001';
  v_device_id UUID := current_setting('atack_test.stage4_device')::UUID;
  v_device_uuid UUID;
  v_cursor BIGINT;
  v_record UUID := 'a4400000-0000-4000-8000-000000000001';
  v_mirror TEXT;
  v_denied BOOLEAN;
  v_error TEXT;
BEGIN
  -- Numeric last_pull_seq is authoritative; a supplied legacy mirror is normalized.
  INSERT INTO public.sync_cursors(store_id,device_id,table_name,last_pull_seq,cursor_value)
  VALUES(v_store,v_device_id::TEXT,'stage4-cursor-probe',17,'999');
  SELECT device_uuid,last_pull_seq,cursor_value
    INTO v_device_uuid,v_cursor,v_mirror
    FROM public.sync_cursors
   WHERE store_id=v_store AND device_id=v_device_id::TEXT
     AND table_name='stage4-cursor-probe';
  IF v_device_uuid IS DISTINCT FROM v_device_id OR v_cursor<>17 OR v_mirror<>'17' THEN
    RAISE EXCEPTION 'Cursor normalization failed: device %, numeric %, mirror %',
      v_device_uuid,v_cursor,v_mirror;
  END IF;

  v_denied:=FALSE;
  BEGIN
    INSERT INTO public.sync_cursors(store_id,device_id,table_name,last_pull_seq)
    VALUES(v_store,v_device_id::TEXT,'stage4-negative-cursor',-1);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%non-negative%' AND SQLSTATE<>'23514' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Negative cursor was accepted'; END IF;

  v_denied:=FALSE;
  BEGIN
    INSERT INTO public.sync_cursors(store_id,device_id,table_name,last_pull_seq)
    VALUES(v_store,'not-a-uuid','stage4-invalid-device',0);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%UUID%' AND v_error NOT ILIKE '%registered device%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Non-UUID device reference was accepted'; END IF;

  v_denied:=FALSE;
  BEGIN
    INSERT INTO public.sync_cursors(store_id,device_id,table_name,last_pull_seq)
    VALUES('10000000-0000-4000-8000-000000000002',v_device_id::TEXT,'stage4-cross-store',0);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%store%' AND SQLSTATE<>'23503' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Cross-store cursor/device reference was accepted'; END IF;
  PERFORM public.log_change(
    v_store,'stock_count_sessions',v_record,'INSERT',NULL,
    jsonb_build_object('id',v_record,'store_id',v_store,'name','Stage 4 device lifecycle fixture')
  );
  RAISE NOTICE 'PASS: canonical numeric cursor, legacy mirror, UUID parsing and same-store FK';
END
$cursor_integrity$;

SET LOCAL ROLE authenticated;
DO $device_sync$
DECLARE
  v_store UUID := '10000000-0000-4000-8000-000000000001';
  v_device_id UUID := current_setting('atack_test.stage4_device')::UUID;
  v_token TEXT := current_setting('atack_test.stage4_token');
  v_page JSONB;
  v_outbox UUID;
  v_record UUID := 'a4400000-0000-4000-8000-000000000001';
  v_idempotency UUID := 'a4500000-0000-4000-8000-000000000001';
  v_delivery UUID;
  v_denied BOOLEAN;
  v_error TEXT;
  v_replacement JSONB;
  v_replacement_page JSONB;
  v_store_b_device TEXT := current_setting('atack_test.stage4_store_b_device');
  v_store_b_token TEXT := current_setting('atack_test.stage4_store_b_token');
  v_store_b_outbox UUID := current_setting('atack_test.stage4_store_b_outbox')::UUID;
  v_unknown_device UUID := 'ffffffff-ffff-4fff-8fff-ffffffffffff';
  v_unknown_token TEXT := repeat('0',64);
BEGIN
  -- Unknown device identities must fail closed across every authenticated sync endpoint.
  v_denied:=FALSE;
  BEGIN
    PERFORM public.get_unsynced_records_page(v_store,v_unknown_device::TEXT,'stock_count_sessions',v_unknown_token);
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%Device authentication failed%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Unknown device was allowed to Pull'; END IF;

  v_denied:=FALSE;
  BEGIN
    PERFORM public.acknowledge_sync_cursor(v_store,v_unknown_device::TEXT,'stock_count_sessions',gen_random_uuid(),v_unknown_token);
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%Device authentication failed%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Unknown device was allowed to ACK'; END IF;

  v_denied:=FALSE;
  BEGIN
    PERFORM public.create_outbox_entry(
      v_store,v_unknown_device::TEXT,'customers','INSERT',
      'a4400000-0000-4000-8000-000000000013',
      'a4500000-0000-4000-8000-000000000013',
      jsonb_build_object('id','a4400000-0000-4000-8000-000000000013',
                         'store_id',v_store,'code','STAGE4-UNKNOWN-DEVICE',
                         'name','Unknown Device Push','is_active',TRUE),
      v_unknown_token
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%Device authentication failed%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Unknown device was allowed to create Push'; END IF;

  v_denied:=FALSE;
  BEGIN
    PERFORM public.apply_outbox_operation(gen_random_uuid(),v_unknown_device::TEXT,v_unknown_token);
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%Device authentication failed%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Unknown device was allowed to apply Outbox work'; END IF;

  -- Store B's valid device credential must not be usable from Store A for Pull, ACK or Push.
  v_denied:=FALSE;
  BEGIN
    PERFORM public.get_unsynced_records_page(v_store,v_store_b_device,'stock_count_sessions',v_store_b_token);
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%Device authentication failed%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Store A authenticated a Store B device for Pull'; END IF;

  v_denied:=FALSE;
  BEGIN
    PERFORM public.acknowledge_sync_cursor(v_store,v_store_b_device,'stock_count_sessions',gen_random_uuid(),v_store_b_token);
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%Device authentication failed%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Store A authenticated a Store B device for ACK'; END IF;

  v_denied:=FALSE;
  BEGIN
    PERFORM public.create_outbox_entry(
      v_store,v_store_b_device,'customers','INSERT',
      'a4400000-0000-4000-8000-000000000012',
      'a4500000-0000-4000-8000-000000000012',
      jsonb_build_object('id','a4400000-0000-4000-8000-000000000012',
                         'store_id',v_store,'code','STAGE4-CROSS-STORE',
                         'name','Cross Store Push','is_active',TRUE),
      v_store_b_token
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%Device authentication failed%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Store A created a Push using a Store B device'; END IF;

  v_denied:=FALSE;
  BEGIN
    PERFORM public.apply_outbox_operation(v_store_b_outbox,v_store_b_device,v_store_b_token);
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%Device authentication failed%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Store A applied a Store B Outbox operation'; END IF;

  IF NOT EXISTS (SELECT 1 FROM public.devices WHERE id=v_device_id AND is_online=FALSE) THEN
    RAISE EXCEPTION 'Test device must remain offline before Pull to prove is_online is not authorization';
  END IF;
  v_page:=public.get_unsynced_records_page(v_store,v_device_id::TEXT,'stock_count_sessions',v_token);
  IF COALESCE((v_page->>'event_count')::INTEGER,0)<1
     OR v_page->>'delivery_id' IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM jsonb_array_elements(v_page->'events') e
        WHERE e->>'record_uuid'=v_record::TEXT
     ) THEN
    RAISE EXCEPTION 'Active offline device could not Pull the expected page: %',v_page;
  END IF;
  v_delivery:=(v_page->>'delivery_id')::UUID;
  PERFORM set_config('atack_test.stage4_delivery',v_delivery::TEXT,TRUE);

  v_outbox:=public.create_outbox_entry(
    v_store,v_device_id::TEXT,'customers','INSERT',v_record,v_idempotency,
    jsonb_build_object('id',v_record,'store_id',v_store,
                       'code','STAGE4-CURSOR-CUSTOMER','name','Stage 4 Cursor Customer',
                       'is_active',TRUE),
    v_token
  );
  PERFORM set_config('atack_test.stage4_outbox',v_outbox::TEXT,TRUE);

  IF NOT public.revoke_sync_device(v_device_id) THEN
    RAISE EXCEPTION 'Owner could not revoke the device';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.audit_logs
     WHERE entity_type='device' AND entity_id=v_device_id AND action='UPDATE'
       AND new_values_json->>'credential_state'='REVOKED'
  ) THEN RAISE EXCEPTION 'Device revocation did not create the required audit event'; END IF;
  RAISE NOTICE 'PASS: owner-controlled registration, same-store assignment, offline sync and audited revocation';

  -- Every authenticated sync entry point must reject the revoked device, including
  -- an ACK for a page issued before revocation and an Outbox row created before it.
  v_denied:=FALSE;
  BEGIN
    PERFORM public.get_unsynced_records_page(v_store,v_device_id::TEXT,'products',v_token);
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%Device authentication failed%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Revoked device was allowed to Pull'; END IF;

  v_denied:=FALSE;
  BEGIN
    PERFORM public.acknowledge_sync_cursor(
      v_store,v_device_id::TEXT,'stock_count_sessions',v_delivery,v_token
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%Device authentication failed%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Revoked device was allowed to ACK'; END IF;

  v_denied:=FALSE;
  BEGIN
    PERFORM public.create_outbox_entry(
      v_store,v_device_id::TEXT,'customers','INSERT',
      'a4400000-0000-4000-8000-000000000002',
      'a4500000-0000-4000-8000-000000000002',
      jsonb_build_object('id','a4400000-0000-4000-8000-000000000002',
                         'store_id',v_store,'code','STAGE4-REVOKED-PUSH',
                         'name','Revoked Push','is_active',TRUE),
      v_token
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%Device authentication failed%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Revoked device was allowed to create a Push/Outbox entry'; END IF;

  v_denied:=FALSE;
  BEGIN
    PERFORM public.apply_outbox_operation(v_outbox,v_device_id::TEXT,v_token);
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%Device authentication failed%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Revoked device was allowed to apply a pending Outbox entry'; END IF;

  v_denied:=FALSE;
  BEGIN
    PERFORM public.rotate_sync_device_credential(v_device_id);
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT ILIKE '%revoked devices cannot be reactivated%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Revoked device credential was reactivated by rotation'; END IF;

  -- Replacement is a new device identity with an independent cursor, never a
  -- reactivation or cursor transfer from the revoked device.
  v_replacement:=public.register_sync_device(
    'a4300000-0000-4000-8000-000000000001',
    'Stage 4 Replacement Device','DESKTOP'
  );
  IF COALESCE((v_replacement->>'success')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Replacement device registration failed: %',v_replacement;
  END IF;
  v_replacement_page:=public.get_unsynced_records_page(
    v_store,v_replacement->>'device_id','stock_count_sessions',v_replacement->>'device_token'
  );
  IF COALESCE((v_replacement_page->>'event_count')::INTEGER,0)<1
     OR NOT EXISTS (
       SELECT 1 FROM jsonb_array_elements(v_replacement_page->'events') e
        WHERE e->>'record_uuid'=v_record::TEXT
     ) THEN
    RAISE EXCEPTION 'Replacement device did not start an independent Pull stream: %',v_replacement_page;
  END IF;
  RAISE NOTICE 'PASS: revoked device denied Pull/Push/ACK and replacement starts a new independent stream';
END
$device_sync$;
RESET ROLE;

-- The cursor FK prevents device deletion from silently orphaning per-device progress.
DO $delete_guard$
DECLARE
  v_device UUID:=current_setting('atack_test.stage4_device')::UUID;
  v_denied BOOLEAN:=FALSE;
BEGIN
  BEGIN
    DELETE FROM public.devices WHERE id=v_device;
  EXCEPTION WHEN foreign_key_violation THEN
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Device deletion orphaned sync cursor/credential evidence'; END IF;
  RAISE NOTICE 'PASS: device deletion is restricted while cursor or credential evidence exists';
END
$delete_guard$;

ROLLBACK;
