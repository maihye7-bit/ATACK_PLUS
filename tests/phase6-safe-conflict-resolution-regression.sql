-- Stage 6 adversarial regression: safe metadata conflict resolution.
-- Requires Phase 3 Push hardening and docs/PHASE6_REPAIR_001_SAFE_CONFLICT_RESOLUTION.sql.
BEGIN;

INSERT INTO public.categories(id,store_id,name)
VALUES
 ('96200000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','Stage6 update before'),
 ('96200000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000001','Stage6 delete target'),
 ('96200000-0000-4000-8000-000000000005','10000000-0000-4000-8000-000000000001','Stage6 cycle root'),
 ('96200000-0000-4000-8000-000000000006','10000000-0000-4000-8000-000000000001','Stage6 cycle child'),
 ('96200000-0000-4000-8000-000000000004','10000000-0000-4000-8000-000000000002','Stage6 cross-store target');

UPDATE public.categories
   SET parent_id='96200000-0000-4000-8000-000000000005'
 WHERE id='96200000-0000-4000-8000-000000000006'
   AND store_id='10000000-0000-4000-8000-000000000001';

INSERT INTO public.products(id,store_id,name,primary_unit_id)
VALUES ('96200000-0000-4000-8000-000000000010','10000000-0000-4000-8000-000000000001','Stage6 immutable-unit product','pcs');

INSERT INTO public.categories(id,store_id,name)
VALUES ('96200000-0000-4000-8000-000000000011','10000000-0000-4000-8000-000000000001','Stage6 merge target'),
       ('96200000-0000-4000-8000-000000000012','10000000-0000-4000-8000-000000000001','Stage6 active flag target'),
 ('96200000-0000-4000-8000-000000000013','10000000-0000-4000-8000-000000000001','Stage6 price conflict target');

INSERT INTO public.sync_conflicts(
 id,store_id,table_name,record_uuid,conflict_type,local_record_json,remote_record_json
) VALUES
 ('96300000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','categories','96200000-0000-4000-8000-000000000001','DUPLICATE',
  '{"id":"96200000-0000-4000-8000-000000000001","store_id":"10000000-0000-4000-8000-000000000001","name":"Stage6 local choice"}',
  '{"id":"96200000-0000-4000-8000-000000000001","store_id":"10000000-0000-4000-8000-000000000001","name":"Stage6 remote choice","is_active":true}'),
 ('96300000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000001','categories','96200000-0000-4000-8000-000000000002','DUPLICATE',
  '{"id":"96200000-0000-4000-8000-000000000002","store_id":"10000000-0000-4000-8000-000000000001","name":"Stage6 insert local"}',
  '{"id":"96200000-0000-4000-8000-000000000002","store_id":"10000000-0000-4000-8000-000000000001","name":"Stage6 insert remote"}'),
 ('96300000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000001','categories','96200000-0000-4000-8000-000000000003','DUPLICATE',
  '{"id":"96200000-0000-4000-8000-000000000003","store_id":"10000000-0000-4000-8000-000000000001","name":"Stage6 delete local"}',
  '{"id":"96200000-0000-4000-8000-000000000003","store_id":"10000000-0000-4000-8000-000000000001","name":"Stage6 delete remote"}'),
 ('96300000-0000-4000-8000-000000000005','10000000-0000-4000-8000-000000000001','categories','96200000-0000-4000-8000-000000000005','DUPLICATE',
  '{"id":"96200000-0000-4000-8000-000000000005","store_id":"10000000-0000-4000-8000-000000000001","name":"Cycle root"}',
  '{"id":"96200000-0000-4000-8000-000000000005","store_id":"10000000-0000-4000-8000-000000000001","parent_id":"96200000-0000-4000-8000-000000000006"}'),
 ('96300000-0000-4000-8000-000000000006','10000000-0000-4000-8000-000000000001','products','96200000-0000-4000-8000-000000000007','DUPLICATE',
  '{"id":"96200000-0000-4000-8000-000000000007","store_id":"10000000-0000-4000-8000-000000000001","cost_price":1}',
  '{"id":"96200000-0000-4000-8000-000000000007","store_id":"10000000-0000-4000-8000-000000000001","cost_price":2}'),
 ('96300000-0000-4000-8000-000000000007','10000000-0000-4000-8000-000000000001','invoices','80000000-0000-4000-8000-000000000002','INVOICE',
  '{"id":"80000000-0000-4000-8000-000000000002","store_id":"10000000-0000-4000-8000-000000000001","total_amount":1}',
  '{"id":"80000000-0000-4000-8000-000000000002","store_id":"10000000-0000-4000-8000-000000000001","total_amount":2}'),
 ('96300000-0000-4000-8000-000000000008','10000000-0000-4000-8000-000000000001','categories','96200000-0000-4000-8000-000000000013','PRICE',
  '{"id":"96200000-0000-4000-8000-000000000013","store_id":"10000000-0000-4000-8000-000000000001","name":"Price local"}',
  '{"id":"96200000-0000-4000-8000-000000000013","store_id":"10000000-0000-4000-8000-000000000001","name":"Price remote"}'),
 ('96300000-0000-4000-8000-000000000009','10000000-0000-4000-8000-000000000001','products','96200000-0000-4000-8000-000000000010','DUPLICATE',
  '{"id":"96200000-0000-4000-8000-000000000010","store_id":"10000000-0000-4000-8000-000000000001","name":"Unit local","primary_unit_id":"pcs"}',
  '{"id":"96200000-0000-4000-8000-000000000010","store_id":"10000000-0000-4000-8000-000000000001","name":"Unit remote","primary_unit_id":"kg"}'),
 ('96300000-0000-4000-8000-000000000010','10000000-0000-4000-8000-000000000001','categories','96200000-0000-4000-8000-000000000011','DUPLICATE',
  '{"id":"96200000-0000-4000-8000-000000000011","store_id":"10000000-0000-4000-8000-000000000001","name":"Merge local"}',
  '{"id":"96200000-0000-4000-8000-000000000011","store_id":"10000000-0000-4000-8000-000000000001","name":"Merge remote"}'),
 ('96300000-0000-4000-8000-000000000011','10000000-0000-4000-8000-000000000001','categories','96200000-0000-4000-8000-000000000012','DUPLICATE',
  '{"id":"96200000-0000-4000-8000-000000000012","store_id":"10000000-0000-4000-8000-000000000001","name":"Active local","is_active":true}',
  '{"id":"96200000-0000-4000-8000-000000000012","store_id":"10000000-0000-4000-8000-000000000001","name":"Active remote","is_active":false}');

DO $cross_store_conflict_guard$
DECLARE v_denied BOOLEAN:=FALSE; v_error TEXT;
BEGIN
  BEGIN
    INSERT INTO public.sync_conflicts(
      id,store_id,table_name,record_uuid,conflict_type,local_record_json,remote_record_json
    ) VALUES (
      '96300000-0000-4000-8000-000000000004',
      '10000000-0000-4000-8000-000000000001',
      'categories','96200000-0000-4000-8000-000000000004','DUPLICATE',
      '{"id":"96200000-0000-4000-8000-000000000004","store_id":"10000000-0000-4000-8000-000000000001","name":"Cross-store local"}',
      '{"id":"96200000-0000-4000-8000-000000000004","store_id":"10000000-0000-4000-8000-000000000001","name":"Cross-store remote"}'
    );
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%must exist in the same store%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Cross-store conflict candidate was inserted'; END IF;
END
$cross_store_conflict_guard$;

DO $pending_conflict_uniqueness$
DECLARE v_denied BOOLEAN:=FALSE;
BEGIN
  BEGIN
    INSERT INTO public.sync_conflicts(
      id,store_id,table_name,record_uuid,conflict_type,local_record_json,remote_record_json
    ) VALUES (
      '96300000-0000-4000-8000-000000000012',
      '10000000-0000-4000-8000-000000000001',
      'categories','96200000-0000-4000-8000-000000000001','DUPLICATE',
      '{"id":"96200000-0000-4000-8000-000000000001","store_id":"10000000-0000-4000-8000-000000000001","name":"duplicate pending"}',
      '{"id":"96200000-0000-4000-8000-000000000001","store_id":"10000000-0000-4000-8000-000000000001","name":"duplicate pending"}'
    );
  EXCEPTION WHEN unique_violation THEN
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'Multiple pending conflicts for one target were accepted';
  END IF;
END
$pending_conflict_uniqueness$;

SET LOCAL ROLE authenticated;

DO $stage6_regression$
DECLARE
  v_store UUID := '10000000-0000-4000-8000-000000000001';
  v_user UUID := '30000000-0000-4000-8000-000000000001';
  v_result JSONB;
  v_denied BOOLEAN;
  v_error TEXT;
  v_audit_count BIGINT;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',TRUE);

  IF has_table_privilege('authenticated','public.sync_conflicts','INSERT')
     OR has_table_privilege('authenticated','public.sync_conflicts','UPDATE')
     OR has_table_privilege('authenticated','public.sync_conflicts','DELETE') THEN
    RAISE EXCEPTION 'Authenticated users retain direct DML on sync_conflicts';
  END IF;

  -- A meaningful reason is mandatory.
  v_denied:=FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      '96300000-0000-4000-8000-000000000001','ACCEPT_REMOTE',v_user,'  ',NULL
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%5-500 character reason are required%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Conflict resolution accepted an empty reason'; END IF;

  -- UPDATE / ACCEPT_REMOTE: only metadata fields are changed; actor, reason,
  -- before/after snapshots and outcome are persisted in one audit event.
  v_result := public.resolve_sync_conflict(
    '96300000-0000-4000-8000-000000000001','ACCEPT_REMOTE',v_user,
    'Owner selected the server metadata snapshot',NULL
  );
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR v_result->>'operation'<>'UPDATE'
     OR NOT EXISTS (
       SELECT 1 FROM public.categories
        WHERE id='96200000-0000-4000-8000-000000000001'
          AND name='Stage6 remote choice'
     )
     OR NOT EXISTS (
       SELECT 1 FROM public.audit_logs
        WHERE entity_type='sync_conflicts'
          AND entity_id='96300000-0000-4000-8000-000000000001'
          AND action='SYNC'
          AND new_values_json->>'reason'='Owner selected the server metadata snapshot'
          AND new_values_json->>'outcome'='SUCCESS'
          AND old_values_json->'before'->>'name'='Stage6 update before'
          AND new_values_json->'after'->>'name'='Stage6 remote choice'
     ) THEN
    RAISE EXCEPTION 'Audited metadata UPDATE resolution failed: %',v_result;
  END IF;

  SELECT count(*) INTO v_audit_count FROM public.audit_logs
   WHERE entity_type='sync_conflicts'
     AND entity_id='96300000-0000-4000-8000-000000000001'
     AND action='SYNC';
  v_result := public.resolve_sync_conflict(
    '96300000-0000-4000-8000-000000000001','ACCEPT_REMOTE',v_user,
    'Owner selected the server metadata snapshot',NULL
  );
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_result->>'duplicate')::BOOLEAN,FALSE) IS NOT TRUE
     OR (SELECT count(*) FROM public.audit_logs
          WHERE entity_type='sync_conflicts'
            AND entity_id='96300000-0000-4000-8000-000000000001'
            AND action='SYNC')<>v_audit_count THEN
    RAISE EXCEPTION 'Exact resolution retry was not idempotent: %',v_result;
  END IF;

  v_denied:=FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      '96300000-0000-4000-8000-000000000001','ACCEPT_REMOTE',v_user,
      'Changed reason must not replay',NULL
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%already resolved by a different decision request%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Changed decision request reused a resolved conflict'; END IF;

  -- INSERT / ACCEPT_LOCAL: only a genuinely absent identity can be created.
  v_result := public.resolve_sync_conflict(
    '96300000-0000-4000-8000-000000000002','ACCEPT_LOCAL',v_user,
    'Owner accepted the local category proposal',NULL
  );
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR v_result->>'operation'<>'INSERT'
     OR NOT EXISTS (
       SELECT 1 FROM public.categories
        WHERE id='96200000-0000-4000-8000-000000000002'
          AND store_id=v_store AND name='Stage6 insert local'
     ) THEN
    RAISE EXCEPTION 'Safe metadata INSERT resolution failed: %',v_result;
  END IF;

  -- MERGE must contain an explicit object payload.
  v_denied:=FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      '96300000-0000-4000-8000-000000000005','MERGE',v_user,
      'Missing merge payload is invalid',NULL
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%MERGE requires a non-null JSON object payload%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'MERGE accepted a missing payload'; END IF;

  v_denied:=FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      '96300000-0000-4000-8000-000000000005','MERGE',v_user,
      'Cycle-forming merge must be rejected',
      jsonb_build_object(
        'id','96200000-0000-4000-8000-000000000005',
        'store_id',v_store,
        'parent_id','96200000-0000-4000-8000-000000000006'
      )
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%hierarchy cycle%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Category hierarchy cycle was accepted'; END IF;

  -- Valid MERGE applies only the supplied allowlisted fields.
  v_result := public.resolve_sync_conflict(
    '96300000-0000-4000-8000-000000000010','MERGE',v_user,
    'Owner merged the reviewed category fields',
    jsonb_build_object(
      'id','96200000-0000-4000-8000-000000000011',
      'store_id',v_store,
      'name','Stage6 merged category'
    )
  );
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR v_result->>'operation'<>'UPDATE'
     OR NOT EXISTS (
       SELECT 1 FROM public.categories
        WHERE id='96200000-0000-4000-8000-000000000011'
          AND name='Stage6 merged category'
     ) THEN
    RAISE EXCEPTION 'Valid explicit MERGE failed: %',v_result;
  END IF;

  -- Product primary unit is insert-only and cannot be changed by conflict resolution.
  v_denied:=FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      '96300000-0000-4000-8000-000000000009','ACCEPT_REMOTE',v_user,
      'Reject immutable product unit change',
      NULL
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%primary_unit_id is immutable after creation%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Generic resolver changed the product primary unit'; END IF;

  -- is_active is lifecycle state and must use soft_delete_record, not metadata merge.
  v_denied:=FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      '96300000-0000-4000-8000-000000000011','ACCEPT_REMOTE',v_user,
      'Reject generic lifecycle state update',NULL
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%protected or unsupported fields%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Generic resolver changed is_active lifecycle state'; END IF;

  -- Protected cost, identity, deletion and derived fields are never generic writes.
  v_denied:=FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      '96300000-0000-4000-8000-000000000006','ACCEPT_REMOTE',v_user,
      'Protected product cost must be rejected',NULL
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%protected or unsupported fields%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Generic resolver accepted product cost fields'; END IF;

  v_denied:=FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      '96300000-0000-4000-8000-000000000008','ACCEPT_REMOTE',v_user,
      'Price conflict must use a domain-specific process',NULL
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%requires a dedicated domain resolution workflow%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Generic resolver accepted a non-duplicate conflict type'; END IF;

  v_denied:=FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      '96300000-0000-4000-8000-000000000007','ACCEPT_REMOTE',v_user,
      'Invoice conflict must use an accounting workflow',NULL
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%requires a dedicated domain resolution workflow%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Generic resolver accepted an invoice conflict'; END IF;

  -- Seller has no sync.manage and cannot resolve another user's store conflict.
  PERFORM set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',TRUE);
  v_denied:=FALSE;
  BEGIN
    PERFORM public.resolve_sync_conflict(
      '96300000-0000-4000-8000-000000000003','ACCEPT_REMOTE',
      '30000000-0000-4000-8000-000000000002',
      'Seller must not resolve owner conflicts',NULL
    );
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%sync.manage permission required%' THEN RAISE; END IF;
    v_denied:=TRUE;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Seller resolved a conflict without sync.manage'; END IF;

  -- Return to owner for the logical DELETE path and exact retry.
  PERFORM set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',TRUE);
  v_result := public.resolve_sync_conflict(
    '96300000-0000-4000-8000-000000000003','ACCEPT_DELETE',v_user,
    'Owner approved logical deletion of duplicate metadata',NULL
  );
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR v_result->>'operation'<>'SOFT_DELETE'
     OR NOT EXISTS (
       SELECT 1 FROM public.categories
        WHERE id='96200000-0000-4000-8000-000000000003'
          AND is_active=FALSE
     ) THEN
    RAISE EXCEPTION 'Conflict DELETE did not use the Tombstone workflow: %',v_result;
  END IF;

  SELECT count(*) INTO v_audit_count FROM public.audit_logs
   WHERE entity_type='sync_conflicts'
     AND entity_id='96300000-0000-4000-8000-000000000003'
     AND action='SYNC';
  v_result := public.resolve_sync_conflict(
    '96300000-0000-4000-8000-000000000003','ACCEPT_DELETE',v_user,
    'Owner approved logical deletion of duplicate metadata',NULL
  );
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_result->>'duplicate')::BOOLEAN,FALSE) IS NOT TRUE
     OR (SELECT count(*) FROM public.audit_logs
          WHERE entity_type='sync_conflicts'
            AND entity_id='96300000-0000-4000-8000-000000000003'
            AND action='SYNC')<>v_audit_count THEN
    RAISE EXCEPTION 'Logical DELETE retry was not idempotent: %',v_result;
  END IF;

  RAISE NOTICE 'PASS: Stage 6 metadata INSERT/UPDATE/MERGE/soft-delete, store and role isolation, protected fields, audit and idempotent retries';
END
$stage6_regression$;

RESET ROLE;
DO $tombstone_verified$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.tombstones
     WHERE store_id='10000000-0000-4000-8000-000000000001'
       AND table_name='categories'
       AND record_uuid='96200000-0000-4000-8000-000000000003'
  ) THEN
    RAISE EXCEPTION 'Conflict DELETE did not persist its Tombstone';
  END IF;
END
$tombstone_verified$;

ROLLBACK;
