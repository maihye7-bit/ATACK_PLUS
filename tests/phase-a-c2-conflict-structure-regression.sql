-- Phase A / C2 regression: conflict structure, snapshot allowlist and audit actions.
-- Disposable PostgreSQL only. Runs inside one transaction and rolls back.
-- Covers the 13 planned checks of docs/PHASE_A_C2_DESIGN.md section 8.
BEGIN;

-- ---------------------------------------------------------------------------
-- Fixtures
-- ---------------------------------------------------------------------------
INSERT INTO public.stores(id, name)
VALUES ('ca000000-0000-4000-8000-000000000001','C2 Store');

INSERT INTO public.users(id, auth_user_id, store_id, username, full_name, is_active)
VALUES
 ('ca000000-0000-4000-8000-000000000011','cb000000-0000-4000-8000-000000000011',
  'ca000000-0000-4000-8000-000000000001','c2_owner','C2 Owner',TRUE),
 ('ca000000-0000-4000-8000-000000000012','cb000000-0000-4000-8000-000000000012',
  'ca000000-0000-4000-8000-000000000001','c2_seller','C2 Seller',TRUE);

INSERT INTO public.user_roles(user_id, role_id)
VALUES ('ca000000-0000-4000-8000-000000000011','owner'),
       ('ca000000-0000-4000-8000-000000000012','cashier');

INSERT INTO public.devices(id, store_id, device_name, device_type, is_online)
VALUES ('ca000000-0000-4000-8000-000000000021',
        'ca000000-0000-4000-8000-000000000001','C2 Device','PHONE',FALSE);

-- A second store proves that every same-store key rejects a cross-store value.
INSERT INTO public.stores(id, name)
VALUES ('ca000000-0000-4000-8000-000000000002','C2 Other Store');

INSERT INTO public.users(id, auth_user_id, store_id, username, full_name, is_active)
VALUES ('ca000000-0000-4000-8000-000000000013','cb000000-0000-4000-8000-000000000013',
        'ca000000-0000-4000-8000-000000000002','c2_other_owner','C2 Other Owner',TRUE);

INSERT INTO public.devices(id, store_id, device_name, device_type, is_online)
VALUES ('ca000000-0000-4000-8000-000000000022',
        'ca000000-0000-4000-8000-000000000002','C2 Other Device','PHONE',FALSE);

INSERT INTO public.sync_outbox(
  id, store_id, device_id, table_name, operation, record_uuid,
  idempotency_key, record_json, payload_hash
) VALUES
  ('ca000000-0000-4000-8000-000000000091',
   'ca000000-0000-4000-8000-000000000001','ca000000-0000-4000-8000-000000000021',
   'categories','INSERT','ca000000-0000-4000-8000-0000000000c1',
   'ca000000-0000-4000-8000-000000000093',
   '{"id":"ca000000-0000-4000-8000-0000000000c1","store_id":"ca000000-0000-4000-8000-000000000001"}',
   'c2-store-one-hash'),
  ('ca000000-0000-4000-8000-000000000092',
   'ca000000-0000-4000-8000-000000000002','ca000000-0000-4000-8000-000000000022',
   'categories','INSERT','ca000000-0000-4000-8000-0000000000c2',
   'ca000000-0000-4000-8000-000000000094',
   '{"id":"ca000000-0000-4000-8000-0000000000c2","store_id":"ca000000-0000-4000-8000-000000000002"}',
   'c2-store-two-hash');

INSERT INTO public.categories(id, store_id, name, is_active)
VALUES ('ca000000-0000-4000-8000-000000000031',
        'ca000000-0000-4000-8000-000000000001','C2 Category',TRUE),
       ('ca000000-0000-4000-8000-000000000032',
        'ca000000-0000-4000-8000-000000000001','C2 Queue Category',TRUE),
       ('ca000000-0000-4000-8000-000000000033',
        'ca000000-0000-4000-8000-000000000001','C2 Pending Category',TRUE),
       ('ca000000-0000-4000-8000-000000000034',
        'ca000000-0000-4000-8000-000000000001','C2 Cancelled Category',TRUE);

-- ---------------------------------------------------------------------------
-- 1 + 2. Fail-closed preflight, before any DDL of the structure migration.
-- ---------------------------------------------------------------------------
DO $t1$
BEGIN
  BEGIN
    ALTER TABLE public.customers DROP COLUMN current_debt;
    PERFORM public.assert_phase_a_c2_preconditions();
    RAISE EXCEPTION 'preflight accepted a missing allowlisted column';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'preflight accepted%' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%allowlisted column%' THEN RAISE; END IF;
  END;
END
$t1$;

-- The preflight also rejects a non-scalar type on an allowlisted column.
DO $t1b$
BEGIN
  BEGIN
    ALTER TABLE public.products
      ALTER COLUMN name TYPE JSONB USING to_jsonb(name);
    PERFORM public.assert_phase_a_c2_preconditions();
    RAISE EXCEPTION 'preflight accepted a non-scalar allowlisted column';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'preflight accepted%' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%not a scalar column%' THEN RAISE; END IF;
  END;
END
$t1b$;

DO $t2$
BEGIN
  BEGIN
    ALTER TABLE public.sync_conflicts ALTER COLUMN conflict_fingerprint DROP NOT NULL;
    ALTER TABLE public.sync_conflicts DISABLE TRIGGER trg_sync_conflicts_fingerprint;
    INSERT INTO public.sync_conflicts(
      id, store_id, table_name, record_uuid, conflict_type,
      local_record_json, remote_record_json, conflict_fingerprint
    ) VALUES (
      'ca000000-0000-4000-8000-000000000041',
      'ca000000-0000-4000-8000-000000000001',
      'categories','ca000000-0000-4000-8000-000000000099','DUPLICATE',
      '{"id":"ca000000-0000-4000-8000-000000000099","store_id":"ca000000-0000-4000-8000-000000000001"}',
      '{"id":"ca000000-0000-4000-8000-000000000099","store_id":"ca000000-0000-4000-8000-000000000001"}',
      NULL
    );
    PERFORM public.assert_phase_a_c2_preconditions();
    RAISE EXCEPTION 'preflight accepted a NULL conflict_fingerprint row';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'preflight accepted%' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%NULL conflict_fingerprint%' THEN RAISE; END IF;
  END;
END
$t2$;

-- ---------------------------------------------------------------------------
-- 12. All eleven audit actions are accepted; SETTLE and an unknown value.
-- ---------------------------------------------------------------------------
DO $t12$
DECLARE
  v_action TEXT;
  v_actions TEXT[] := ARRAY[
    'CREATE','UPDATE','DELETE','VOID','SYNC','SETTLE',
    'CONFLICT_DETECTED','CONFLICT_QUEUED','CONFLICT_OPENED',
    'CONFLICT_RESOLVED','CONFLICT_CANCELLED'
  ];
  v_denied BOOLEAN;
BEGIN
  FOREACH v_action IN ARRAY v_actions LOOP
    INSERT INTO public.audit_logs(
      store_id, user_id, entity_type, action, new_values_json
    ) VALUES (
      'ca000000-0000-4000-8000-000000000001',
      'ca000000-0000-4000-8000-000000000011',
      'c2_regression', v_action, jsonb_build_object('action', v_action)
    );
  END LOOP;

  IF NOT EXISTS (
    SELECT 1 FROM public.audit_logs
     WHERE store_id = 'ca000000-0000-4000-8000-000000000001'
       AND entity_type = 'c2_regression' AND action = 'SETTLE'
  ) THEN
    RAISE EXCEPTION 'SETTLE was lost from audit_logs_action_check';
  END IF;

  v_denied := FALSE;
  BEGIN
    INSERT INTO public.audit_logs(
      store_id, user_id, entity_type, action
    ) VALUES (
      'ca000000-0000-4000-8000-000000000001',
      'ca000000-0000-4000-8000-000000000011',
      'c2_regression','CONFLICT_UNKNOWN'
    );
  EXCEPTION WHEN check_violation THEN
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'audit_logs_action_check accepted an unknown action';
  END IF;
END
$t12$;

-- ---------------------------------------------------------------------------
-- 4. New statuses pass; an unknown status is rejected.
-- ---------------------------------------------------------------------------
INSERT INTO public.sync_conflicts(
  id, store_id, table_name, record_uuid, conflict_type,
  local_record_json, remote_record_json, resolution_status, resolution_notes
) VALUES (
  'ca000000-0000-4000-8000-000000000051',
  'ca000000-0000-4000-8000-000000000001',
  'categories','ca000000-0000-4000-8000-000000000031','DUPLICATE',
  '{"id":"ca000000-0000-4000-8000-000000000031","store_id":"ca000000-0000-4000-8000-000000000001","name":"local"}',
  '{"id":"ca000000-0000-4000-8000-000000000031","store_id":"ca000000-0000-4000-8000-000000000001","name":"remote"}',
  'QUEUED', NULL
);

UPDATE public.sync_conflicts
   SET resolution_status = 'CANCELLED',
       resolution_notes = 'Owner cancelled this queued conflict decision'
 WHERE id = 'ca000000-0000-4000-8000-000000000051';

DO $t4$
DECLARE
  v_id UUID := 'ca000000-0000-4000-8000-000000000051';
  v_denied BOOLEAN := FALSE;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflicts
     WHERE id = v_id AND resolution_status = 'CANCELLED'
  ) THEN
    RAISE EXCEPTION 'CANCELLED status was not stored';
  END IF;

  BEGIN
    UPDATE public.sync_conflicts SET resolution_status = 'BOGUS' WHERE id = v_id;
  EXCEPTION WHEN check_violation THEN
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'resolution_status accepted an unknown value';
  END IF;
END
$t4$;

-- ---------------------------------------------------------------------------
-- 5. Reason length: 19/20 for a cancellation, 4/5 otherwise.
-- ---------------------------------------------------------------------------
DO $t5$
DECLARE
  v_id UUID := 'ca000000-0000-4000-8000-000000000051';
  v_denied BOOLEAN;
BEGIN
  v_denied := FALSE;
  BEGIN
    UPDATE public.sync_conflicts
       SET resolution_notes = repeat('a', 19)
     WHERE id = v_id;
  EXCEPTION WHEN check_violation THEN
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'A 19-character cancellation reason was accepted';
  END IF;

  UPDATE public.sync_conflicts
     SET resolution_notes = repeat('a', 20)
   WHERE id = v_id;

  UPDATE public.sync_conflicts
     SET resolution_status = 'ACCEPT_LOCAL'
   WHERE id = v_id;

  v_denied := FALSE;
  BEGIN
    UPDATE public.sync_conflicts
       SET resolution_notes = repeat('b', 4)
     WHERE id = v_id;
  EXCEPTION WHEN check_violation THEN
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'A 4-character resolution reason was accepted';
  END IF;

  v_denied := FALSE;
  BEGIN
    UPDATE public.sync_conflicts
       SET resolution_notes = repeat('b', 5)
     WHERE id = v_id;
  EXCEPTION WHEN check_violation THEN
    v_denied := TRUE;
  END;
  IF v_denied THEN
    RAISE EXCEPTION 'A 5-character resolution reason was rejected';
  END IF;
END
$t5$;

-- ---------------------------------------------------------------------------
-- 6 + 7. One PENDING per target, many QUEUED, fixed queue order.
-- ---------------------------------------------------------------------------
DO $t6t7$
DECLARE
  v_store UUID := 'ca000000-0000-4000-8000-000000000001';
  v_target UUID := 'ca000000-0000-4000-8000-000000000032';
  v_denied BOOLEAN := FALSE;
  v_order UUID[];
BEGIN
  INSERT INTO public.sync_conflicts(
    id, store_id, table_name, record_uuid, conflict_type,
    local_record_json, remote_record_json, resolution_status,
    operation_id, created_at
  ) VALUES (
    'ca000000-0000-4000-8000-000000000061', v_store, 'categories', v_target,
    'DUPLICATE',
    jsonb_build_object('id', v_target, 'store_id', v_store, 'name', 'pending one'),
    jsonb_build_object('id', v_target, 'store_id', v_store, 'name', 'pending one'),
    'PENDING', 'ca000000-0000-4000-8000-000000000071', '2026-01-01T00:00:00Z'
  );

  BEGIN
    INSERT INTO public.sync_conflicts(
      id, store_id, table_name, record_uuid, conflict_type,
      local_record_json, remote_record_json, resolution_status,
      operation_id, created_at
    ) VALUES (
      'ca000000-0000-4000-8000-000000000062', v_store, 'categories', v_target,
      'DUPLICATE',
      jsonb_build_object('id', v_target, 'store_id', v_store, 'name', 'pending two'),
      jsonb_build_object('id', v_target, 'store_id', v_store, 'name', 'pending two'),
      'PENDING', 'ca000000-0000-4000-8000-000000000072', '2026-01-02T00:00:00Z'
    );
  EXCEPTION WHEN unique_violation THEN
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'A second PENDING conflict for one target was accepted';
  END IF;

  UPDATE public.sync_conflicts
     SET resolution_status = 'QUEUED', resolution_notes = NULL
   WHERE id = 'ca000000-0000-4000-8000-000000000061';

  INSERT INTO public.sync_conflicts(
    id, store_id, table_name, record_uuid, conflict_type,
    local_record_json, remote_record_json, resolution_status,
    operation_id, created_at
  ) VALUES (
    'ca000000-0000-4000-8000-000000000062', v_store, 'categories', v_target,
    'DUPLICATE',
    jsonb_build_object('id', v_target, 'store_id', v_store, 'name', 'pending two'),
    jsonb_build_object('id', v_target, 'store_id', v_store, 'name', 'pending two'),
    'QUEUED', 'ca000000-0000-4000-8000-000000000072', '2026-01-02T00:00:00Z'
  );

  SELECT array_agg(id ORDER BY created_at, id) INTO v_order
    FROM public.sync_conflicts
   WHERE store_id = v_store AND table_name = 'categories'
     AND record_uuid = v_target AND resolution_status = 'QUEUED';

  IF array_length(v_order, 1) <> 2
     OR v_order[1] <> 'ca000000-0000-4000-8000-000000000061'
     OR v_order[2] <> 'ca000000-0000-4000-8000-000000000062' THEN
    RAISE EXCEPTION 'QUEUED queue order is not created_at then id: %', v_order;
  END IF;
END
$t6t7$;

-- ---------------------------------------------------------------------------
-- 8. Conflict events are append-only and not writable by authenticated.
-- ---------------------------------------------------------------------------
INSERT INTO public.sync_conflict_events(
  id, store_id, conflict_id, event_type, actor_user_id, device_id,
  reason_code, reason_text, status_before, status_after
) VALUES (
  'ca000000-0000-4000-8000-000000000081',
  'ca000000-0000-4000-8000-000000000001',
  'ca000000-0000-4000-8000-000000000061',
  'CONFLICT_QUEUED',
  'ca000000-0000-4000-8000-000000000011',
  'ca000000-0000-4000-8000-000000000021',
  'QUEUE', 'Conflict queued for the owner decision', 'PENDING', 'QUEUED'
);

DO $t8$
DECLARE
  v_denied BOOLEAN := FALSE;
BEGIN
  IF has_table_privilege('authenticated','public.sync_conflict_events','INSERT')
     OR has_table_privilege('authenticated','public.sync_conflict_events','UPDATE')
     OR has_table_privilege('authenticated','public.sync_conflict_events','DELETE') THEN
    RAISE EXCEPTION 'authenticated has write privileges on sync_conflict_events';
  END IF;

  BEGIN
    UPDATE public.sync_conflict_events
       SET reason_text = 'rewritten reason text'
     WHERE id = 'ca000000-0000-4000-8000-000000000081';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'sync_conflict_events update was accepted';
  END IF;
END
$t8$;

-- ---------------------------------------------------------------------------
-- 8b. DELETE and TRUNCATE are rejected too, not only UPDATE.
-- ---------------------------------------------------------------------------
DO $t8b$
DECLARE
  v_denied BOOLEAN := FALSE;
BEGIN
  BEGIN
    DELETE FROM public.sync_conflict_events
     WHERE id = 'ca000000-0000-4000-8000-000000000081';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'sync_conflict_events delete was accepted';
  END IF;

  v_denied := FALSE;
  BEGIN
    EXECUTE 'TRUNCATE public.sync_conflict_events';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'sync_conflict_events truncate was accepted';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflict_events
     WHERE id = 'ca000000-0000-4000-8000-000000000081'
  ) THEN
    RAISE EXCEPTION 'A denied event mutation removed the event row';
  END IF;
END
$t8b$;

-- ---------------------------------------------------------------------------
-- 8c. The snapshot pair is immutable. The fingerprint follows the snapshots.
-- ---------------------------------------------------------------------------
DO $snapshot_immutable$
DECLARE
  v_denied BOOLEAN := FALSE;
BEGIN
  BEGIN
    UPDATE public.sync_conflicts
       SET local_record_json = jsonb_set(
             local_record_json, '{name}', '"changed after detection"')
     WHERE id = 'ca000000-0000-4000-8000-000000000051';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    IF SQLERRM NOT LIKE '%immutable%' THEN RAISE; END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'A conflict snapshot was changed after insert';
  END IF;

  v_denied := FALSE;
  BEGIN
    UPDATE public.sync_conflicts
       SET local_record_json = jsonb_set(local_record_json, '{name}', '"changed"'),
           conflict_fingerprint = repeat('0', 64)
     WHERE id = 'ca000000-0000-4000-8000-000000000051';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    IF SQLERRM NOT LIKE '%immutable%' THEN RAISE; END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'A snapshot and its fingerprint were changed together';
  END IF;

  v_denied := FALSE;
  BEGIN
    INSERT INTO public.sync_conflicts(
      store_id, table_name, record_uuid, conflict_type,
      local_record_json, remote_record_json, conflict_fingerprint
    ) VALUES (
      'ca000000-0000-4000-8000-000000000001','categories',
      'ca000000-0000-4000-8000-0000000000c3','DUPLICATE',
      '{"id":"ca000000-0000-4000-8000-0000000000c3"}',
      '{"id":"ca000000-0000-4000-8000-0000000000c3"}',
      repeat('f', 64)
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    IF SQLERRM NOT LIKE '%does not match%' THEN RAISE; END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'A fingerprint that does not match its snapshots was accepted';
  END IF;
END
$snapshot_immutable$;

-- ---------------------------------------------------------------------------
-- 8d. Every same-store key accepts the row store and rejects another store.
-- ---------------------------------------------------------------------------
INSERT INTO public.sync_conflicts(
  id, store_id, table_name, record_uuid, conflict_type,
  local_record_json, remote_record_json, operation_id,
  outbox_id, device_id, detected_by_user_id
) VALUES (
  'ca000000-0000-4000-8000-0000000000a1',
  'ca000000-0000-4000-8000-000000000001','categories',
  'ca000000-0000-4000-8000-0000000000c1','DUPLICATE',
  '{"id":"ca000000-0000-4000-8000-0000000000c1","store_id":"ca000000-0000-4000-8000-000000000001"}',
  '{"id":"ca000000-0000-4000-8000-0000000000c1","store_id":"ca000000-0000-4000-8000-000000000001"}',
  'ca000000-0000-4000-8000-0000000000c4',
  'ca000000-0000-4000-8000-000000000091',
  'ca000000-0000-4000-8000-000000000021',
  'ca000000-0000-4000-8000-000000000011'
);

INSERT INTO public.sync_conflicts(
  id, store_id, table_name, record_uuid, conflict_type,
  local_record_json, remote_record_json
) VALUES (
  'ca000000-0000-4000-8000-0000000000b1',
  'ca000000-0000-4000-8000-000000000002','categories',
  'ca000000-0000-4000-8000-0000000000c2','DUPLICATE',
  '{"id":"ca000000-0000-4000-8000-0000000000c2","store_id":"ca000000-0000-4000-8000-000000000002"}',
  '{"id":"ca000000-0000-4000-8000-0000000000c2","store_id":"ca000000-0000-4000-8000-000000000002"}'
);

DO $same_store$
DECLARE
  v_denied BOOLEAN;
  v_id UUID;
  v_sql TEXT;
  v_case RECORD;
BEGIN
  FOR v_case IN SELECT * FROM (VALUES
      ('device',    'ca000000-0000-4000-8000-0000000000a2',
       'ca000000-0000-4000-8000-000000000022'),
      ('outbox',    'ca000000-0000-4000-8000-0000000000a3',
       'ca000000-0000-4000-8000-000000000092'),
      ('detected',  'ca000000-0000-4000-8000-0000000000a4',
       'ca000000-0000-4000-8000-000000000013')
    ) AS t(kind, conflict_id, foreign_id)
  LOOP
    v_id := v_case.conflict_id::uuid;
    v_sql := format(
      'INSERT INTO public.sync_conflicts(id, store_id, table_name, record_uuid, conflict_type, local_record_json, remote_record_json, %s) VALUES ($1, $2, ''categories'', $3, ''DUPLICATE'', $4, $4, $5)',
      CASE v_case.kind
        WHEN 'device' THEN 'device_id'
        WHEN 'outbox' THEN 'outbox_id'
        ELSE 'detected_by_user_id'
      END
    );
    v_denied := FALSE;
    BEGIN
      EXECUTE v_sql USING v_id,
        'ca000000-0000-4000-8000-000000000001'::uuid,
        'ca000000-0000-4000-8000-0000000000c5'::uuid,
        '{"id":"ca000000-0000-4000-8000-0000000000c5","store_id":"ca000000-0000-4000-8000-000000000001"}'::jsonb,
        v_case.foreign_id::uuid;
    EXCEPTION WHEN foreign_key_violation THEN
      v_denied := TRUE;
    END;
    IF NOT v_denied THEN
      RAISE EXCEPTION 'A cross-store % reference was accepted on sync_conflicts', v_case.kind;
    END IF;
  END LOOP;

  FOR v_case IN SELECT * FROM (VALUES
      ('conflict', 'ca000000-0000-4000-8000-0000000000e1',
       'ca000000-0000-4000-8000-0000000000b1',
       'ca000000-0000-4000-8000-000000000011',
       NULL::uuid),
      ('actor',    'ca000000-0000-4000-8000-0000000000e2',
       'ca000000-0000-4000-8000-0000000000a1',
       'ca000000-0000-4000-8000-000000000013',
       NULL::uuid),
      ('device',   'ca000000-0000-4000-8000-0000000000e3',
       'ca000000-0000-4000-8000-0000000000a1',
       'ca000000-0000-4000-8000-000000000011',
       'ca000000-0000-4000-8000-000000000022')
    ) AS t(kind, event_id, conflict_id, actor_id, device_id)
  LOOP
    v_denied := FALSE;
    BEGIN
      INSERT INTO public.sync_conflict_events(
        id, store_id, conflict_id, event_type, actor_user_id, device_id
      ) VALUES (
        v_case.event_id::uuid, 'ca000000-0000-4000-8000-000000000001',
        v_case.conflict_id::uuid, 'CONFLICT_QUEUED',
        v_case.actor_id::uuid, v_case.device_id::uuid
      );
    EXCEPTION WHEN foreign_key_violation THEN
      v_denied := TRUE;
    END;
    IF NOT v_denied THEN
      RAISE EXCEPTION 'A cross-store % reference was accepted on sync_conflict_events', v_case.kind;
    END IF;
  END LOOP;
END
$same_store$;

-- ---------------------------------------------------------------------------
-- The project has exactly two role ids: owner and cashier. The cashier role
-- is the seller role: its display name is البائع. No role id 'seller' exists.
-- ---------------------------------------------------------------------------
DO $roles$
BEGIN
  IF EXISTS (SELECT 1 FROM public.roles WHERE id = 'seller') THEN
    RAISE EXCEPTION 'An unexpected role id seller exists';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.roles WHERE id = 'cashier' AND is_active) THEN
    RAISE EXCEPTION 'The cashier (seller) role is missing or inactive';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.role_permissions rp
      JOIN public.permissions p ON p.id = rp.permission_id
     WHERE rp.role_id = 'cashier' AND p.code = 'sync.manage'
  ) THEN
    RAISE EXCEPTION 'The seller role holds sync.manage';
  END IF;
END
$roles$;

-- ---------------------------------------------------------------------------
-- 9. A seller reads zero rows; the owner reads the store rows.
-- ---------------------------------------------------------------------------
SET LOCAL ROLE authenticated;

DO $t9$
DECLARE
  v_conflicts BIGINT;
  v_events BIGINT;
  v_denied BOOLEAN := FALSE;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','cb000000-0000-4000-8000-000000000012',TRUE);
  SELECT count(*) INTO v_conflicts FROM public.sync_conflicts;
  SELECT count(*) INTO v_events FROM public.sync_conflict_events;
  IF v_conflicts <> 0 OR v_events <> 0 THEN
    RAISE EXCEPTION 'A seller can read conflict snapshots or events: % / %', v_conflicts, v_events;
  END IF;

  BEGIN
    UPDATE public.sync_conflict_events SET reason_text = 'seller rewrite attempt'
     WHERE id = 'ca000000-0000-4000-8000-000000000081';
  EXCEPTION WHEN insufficient_privilege THEN
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'A seller can update conflict events';
  END IF;

  PERFORM set_config('request.jwt.claim.sub','cb000000-0000-4000-8000-000000000011',TRUE);
  SELECT count(*) INTO v_conflicts FROM public.sync_conflicts;
  SELECT count(*) INTO v_events FROM public.sync_conflict_events;
  IF v_conflicts = 0 OR v_events = 0 THEN
    RAISE EXCEPTION 'The owner cannot read the store conflict trail';
  END IF;
END
$t9$;

RESET ROLE;

-- ---------------------------------------------------------------------------
-- 10. The generic resolver still rejects every money and inventory domain.
-- ---------------------------------------------------------------------------
DO $t10$
DECLARE
  v_store UUID := 'ca000000-0000-4000-8000-000000000001';
  v_target UUID := 'ca000000-0000-4000-8000-000000000033';
  v_type TEXT;
  v_index INTEGER := 0;
  v_denied BOOLEAN;
BEGIN
  FOREACH v_type IN ARRAY ARRAY[
    'INVENTORY','INVOICE','CUSTOMER_DEBT','SUPPLIER_DEBT','PRICE'
  ] LOOP
    v_index := v_index + 1;
    INSERT INTO public.sync_conflicts(
      id, store_id, table_name, record_uuid, conflict_type,
      local_record_json, remote_record_json, resolution_status, operation_id
    ) VALUES (
      ('ca000000-0000-4000-8000-00000000009' || v_index)::uuid,
      v_store, 'categories', v_target, v_type,
      jsonb_build_object('id', v_target, 'store_id', v_store, 'name', 'domain local'),
      jsonb_build_object('id', v_target, 'store_id', v_store, 'name', 'domain remote'),
      'QUEUED', ('ca000000-0000-4000-8000-00000000008' || v_index)::uuid
    );

    v_denied := FALSE;
    BEGIN
      PERFORM public.resolve_sync_conflict(
        ('ca000000-0000-4000-8000-00000000009' || v_index)::uuid,
        'ACCEPT_REMOTE',
        'ca000000-0000-4000-8000-000000000011',
        'Owner tried a generic resolution for a protected domain',
        NULL
      );
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
      IF SQLERRM NOT LIKE '%dedicated domain resolution workflow%' THEN RAISE; END IF;
      v_denied := TRUE;
    END;
    IF NOT v_denied THEN
      RAISE EXCEPTION 'Generic resolver accepted conflict type %', v_type;
    END IF;
  END LOOP;
END
$t10$;

-- ---------------------------------------------------------------------------
-- Snapshot allowlist, forbidden keys and forbidden targets.
-- ---------------------------------------------------------------------------
DO $allowlist$
DECLARE
  v_store UUID := 'ca000000-0000-4000-8000-000000000001';
  v_out JSONB;
  v_denied BOOLEAN;
BEGIN
  v_out := public.sanitize_sync_conflict_snapshot(
    'customers',
    jsonb_build_object(
      'id','ca000000-0000-4000-8000-000000000099',
      'store_id',v_store,'name','Customer','email','a@b.c','phone','+213000',
      'address','Street','city','City','tax_number','T1'
    )
  );
  IF v_out ? 'email' OR v_out ? 'phone' OR v_out ? 'address'
     OR v_out ? 'city' OR v_out ? 'tax_number' OR NOT (v_out ? 'name') THEN
    RAISE EXCEPTION 'Customer contact fields were not dropped: %', v_out;
  END IF;

  v_out := public.sanitize_sync_conflict_snapshot(
    'sale_price_audit_snapshots',
    jsonb_build_object('id','ca000000-0000-4000-8000-000000000098','store_id',v_store,
      'quantity',3,'old_values_json',jsonb_build_object('a',1),
      'new_values_json',jsonb_build_array(1,2))
  );
  IF v_out ? 'old_values_json' OR v_out ? 'new_values_json' OR NOT (v_out ? 'quantity') THEN
    RAISE EXCEPTION 'Sale price audit JSON fields were not dropped: %', v_out;
  END IF;

  v_out := public.sanitize_sync_conflict_snapshot(
    'products',
    jsonb_build_object('id','ca000000-0000-4000-8000-000000000097','store_id',v_store,
      'name', repeat('x', 600), 'device_token','secret-value')
  );
  IF length(v_out->>'name') <> 500 THEN
    RAISE EXCEPTION 'Long text was not truncated to 500 characters';
  END IF;
  IF v_out ? 'device_token' THEN
    RAISE EXCEPTION 'A credential-like key survived the allowlist';
  END IF;

  v_denied := FALSE;
  BEGIN
    PERFORM public.sanitize_sync_conflict_snapshot('users', '{"id":null}'::jsonb);
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'The allowlist accepted a forbidden target table';
  END IF;

  v_denied := FALSE;
  BEGIN
    INSERT INTO public.sync_conflicts(
      store_id, table_name, record_uuid, conflict_type,
      local_record_json, remote_record_json
    ) VALUES (
      v_store, 'device_credentials', 'ca000000-0000-4000-8000-000000000021',
      'DUPLICATE', '{"id":"ca000000-0000-4000-8000-000000000021"}',
      '{"id":"ca000000-0000-4000-8000-000000000021"}'
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    IF SQLERRM NOT LIKE '%cannot be a conflict target%' THEN RAISE; END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'A device credential table was accepted as a conflict target';
  END IF;

  v_denied := FALSE;
  BEGIN
    INSERT INTO public.sync_conflicts(
      store_id, table_name, record_uuid, conflict_type,
      local_record_json, remote_record_json
    ) VALUES (
      v_store, 'categories', 'ca000000-0000-4000-8000-000000000034',
      'DUPLICATE',
      jsonb_build_object('id','ca000000-0000-4000-8000-000000000034','store_id',v_store,
        'name','x','password_hash','deadbeef'),
      jsonb_build_object('id','ca000000-0000-4000-8000-000000000034','store_id',v_store,
        'name','x')
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    IF SQLERRM NOT LIKE '%forbidden%' THEN RAISE; END IF;
    v_denied := TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'A credential-like snapshot key was accepted';
  END IF;
END
$allowlist$;

DO $pass$
BEGIN
  RAISE NOTICE 'PASS: Phase A C2 conflict structure, allowlist, audit actions, queue order, RLS and append-only checks';
END
$pass$;

ROLLBACK;
