-- Phase A / C4.1 final corrective migration.
--
-- Scope (only addresses the review findings):
--   1. resolve_sync_conflict(uuid,text,uuid,text,jsonb):
--      After the conflict row lock is acquired, re-read and revalidate every
--      field that affects the decision: actor/store identity, snapshots,
--      final payload, conflict_type, table_name, allowed columns, table
--      permission and resolution_status. No decision uses a value read
--      before the row lock.
--   2. apply_outbox_operation(uuid):
--      After the Outbox row lock is acquired, revalidate device_id,
--      table_name, table permission, status, retry budget, payload identity
--      and payload fingerprint from the locked row.
--   3. Missing-row path:
--      The counter lock and the row lock run in a subtransaction. If the
--      Outbox or conflict row disappears between the unlocked identity read
--      and the row lock, the subtransaction is rolled back before returning
--      NOT FOUND, so a lazily inserted store_sync_counters row is not left
--      behind.
--
-- Lock order is unchanged: identity and permission checks, then
-- store_sync_counters, then the Outbox/conflict row, then the target row.
-- Existing migration and regression files are not modified. This migration
-- does not touch business data, Dart/Flutter, or history.
BEGIN;

-- ---------------------------------------------------------------------------
-- 0. Corrective preconditions.
-- ---------------------------------------------------------------------------
DO $c4_1_final_preflight$
BEGIN
  IF to_regprocedure('public._lock_store_sync_counter(uuid)') IS NULL THEN
    RAISE EXCEPTION 'C4.1 final corrective failed: _lock_store_sync_counter is missing';
  END IF;
  IF to_regprocedure('public.apply_outbox_operation(uuid)') IS NULL THEN
    RAISE EXCEPTION 'C4.1 final corrective failed: apply_outbox_operation(uuid) is missing';
  END IF;
  IF to_regprocedure('public.resolve_sync_conflict(uuid,text,uuid,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'C4.1 final corrective failed: resolve_sync_conflict is missing';
  END IF;
  IF to_regprocedure('public.preflight_invoice_stock_links(uuid)') IS NULL THEN
    RAISE EXCEPTION 'C4.1 final corrective failed: preflight_invoice_stock_links is missing';
  END IF;
  IF to_regprocedure('public.apply_outbox_operation(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION 'C4.1 final corrective failed: credential-bound Outbox wrapper is missing';
  END IF;
END
$c4_1_final_preflight$;

-- ---------------------------------------------------------------------------
-- 1. apply_outbox_operation: post-lock validation and counter rollback.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.apply_outbox_operation(p_outbox_id UUID)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $apply_outbox$
DECLARE
  v_row public.sync_outbox%ROWTYPE;
  v_store_id UUID;
  v_permission TEXT;
  v_allowed_columns TEXT[];
  v_invalid_columns TEXT[];
  v_cols TEXT;
  v_insert_cols TEXT;
  v_hash TEXT;
  v_idempotency RECORD;
  v_affected BIGINT;
  v_sqlstate TEXT;
  v_transient BOOLEAN;
  v_locked_store_id UUID;
  v_created_counter BOOLEAN := FALSE;
  v_initial_device_id TEXT;
  v_initial_table_name TEXT;
BEGIN
  -- Read the Outbox row without a lock so identity and permission checks run
  -- before any row lock is taken.
  SELECT * INTO v_row FROM public.sync_outbox WHERE id = p_outbox_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', FALSE, 'error', 'Outbox entry not found');
  END IF;
  IF auth.uid() IS NULL AND COALESCE(auth.role(), '') <> 'service_role' THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;
  IF auth.uid() IS NOT NULL THEN
    v_store_id := public.current_user_store_id();
    IF v_store_id IS DISTINCT FROM v_row.store_id THEN
      RAISE EXCEPTION 'Outbox entry does not belong to the authenticated store';
    END IF;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.devices d
    WHERE d.id::TEXT = v_row.device_id AND d.store_id = v_row.store_id
  ) THEN
    RAISE EXCEPTION 'Outbox device is not registered for this store';
  END IF;
  v_permission := CASE v_row.table_name
    WHEN 'categories' THEN 'products.write'
    WHEN 'brands' THEN 'products.write'
    WHEN 'products' THEN 'products.write'
    WHEN 'customers' THEN 'customers.write'
    WHEN 'suppliers' THEN 'suppliers.write'
    ELSE NULL
  END;
  IF v_permission IS NULL THEN
    RAISE EXCEPTION 'Table % is not enabled for generic Push', v_row.table_name;
  END IF;
  IF COALESCE(auth.role(), '') <> 'service_role'
     AND NOT public.has_store_permission(v_row.store_id, v_permission) THEN
    RAISE EXCEPTION 'Permission denied for Outbox table %', v_row.table_name;
  END IF;

  -- C4.1 lock order: counter first, then the Outbox row, then the target row.
  -- This matches _claim_business_operation and the other legacy write paths
  -- and prevents deadlocks through log_change. Track whether this statement
  -- lazily created the counter row so a missing Outbox row can remove only
  -- that row before returning NOT FOUND.
  v_locked_store_id := v_row.store_id;
  v_initial_device_id := v_row.device_id;
  v_initial_table_name := v_row.table_name;
  INSERT INTO public.store_sync_counters(store_id, last_cursor)
  VALUES (v_locked_store_id, 0)
  ON CONFLICT (store_id) DO NOTHING
  RETURNING TRUE INTO v_created_counter;
  PERFORM public._lock_store_sync_counter(v_locked_store_id);
  SELECT * INTO v_row FROM public.sync_outbox WHERE id = p_outbox_id FOR UPDATE;
  IF NOT FOUND THEN
    IF v_created_counter THEN
      DELETE FROM public.store_sync_counters
       WHERE store_id = v_locked_store_id AND last_cursor = 0;
    END IF;
    RETURN jsonb_build_object('success', FALSE, 'error', 'Outbox entry not found');
  END IF;

  -- Post-lock validation: every field below is read from the locked row.
  IF v_row.store_id IS DISTINCT FROM v_locked_store_id THEN
    RAISE EXCEPTION 'Outbox entry store changed during processing';
  END IF;
  IF auth.uid() IS NULL AND COALESCE(auth.role(), '') <> 'service_role' THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;
  IF auth.uid() IS NOT NULL THEN
    v_store_id := public.current_user_store_id();
    IF v_store_id IS DISTINCT FROM v_row.store_id THEN
      RAISE EXCEPTION 'Outbox entry does not belong to the authenticated store';
    END IF;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.devices d
    WHERE d.id::TEXT = v_row.device_id AND d.store_id = v_row.store_id
  ) THEN
    RAISE EXCEPTION 'Outbox device is not registered for this store';
  END IF;
  v_permission := CASE v_row.table_name
    WHEN 'categories' THEN 'products.write'
    WHEN 'brands' THEN 'products.write'
    WHEN 'products' THEN 'products.write'
    WHEN 'customers' THEN 'customers.write'
    WHEN 'suppliers' THEN 'suppliers.write'
    ELSE NULL
  END;
  IF v_permission IS NULL THEN
    RAISE EXCEPTION 'Table % is not enabled for generic Push', v_row.table_name;
  END IF;
  IF COALESCE(auth.role(), '') <> 'service_role'
     AND NOT public.has_store_permission(v_row.store_id, v_permission) THEN
    RAISE EXCEPTION 'Permission denied for Outbox table %', v_row.table_name;
  END IF;
  IF v_row.device_id IS DISTINCT FROM v_initial_device_id
     OR v_row.table_name IS DISTINCT FROM v_initial_table_name THEN
    RAISE EXCEPTION 'Outbox entry identity changed during processing';
  END IF;

  IF v_row.status = 'SYNCED' THEN
    RETURN jsonb_build_object('success', TRUE, 'duplicate', TRUE, 'outbox_id', p_outbox_id);
  END IF;
  IF v_row.status NOT IN ('PENDING', 'FAILED') THEN
    RETURN jsonb_build_object('success', FALSE, 'error', 'Entry is not eligible for processing', 'status', v_row.status);
  END IF;
  IF v_row.retry_count >= v_row.max_retries THEN
    RETURN jsonb_build_object('success', FALSE, 'error', 'Maximum Outbox retries reached');
  END IF;
  IF v_row.operation NOT IN ('INSERT', 'UPDATE')
     OR jsonb_typeof(v_row.record_json) <> 'object'
     OR NULLIF(v_row.record_json->>'id', '')::UUID IS DISTINCT FROM v_row.record_uuid
     OR NULLIF(v_row.record_json->>'store_id', '')::UUID IS DISTINCT FROM v_row.store_id THEN
    RAISE EXCEPTION 'Outbox payload identity is invalid';
  END IF;
  v_allowed_columns := CASE v_row.table_name
    WHEN 'categories' THEN ARRAY['parent_id','name','code','sort_order','is_active']
    WHEN 'brands' THEN ARRAY['name','scent','size','is_active']
    WHEN 'products' THEN ARRAY['barcode','name','description','category_id','brand_id',
      'primary_unit_id','minimum_stock','max_stock','weight','length','width','height',
      'expiry_enabled','batch_enabled','is_active']
    WHEN 'customers' THEN ARRAY['code','name','email','phone','address','city','tax_number','is_active']
    WHEN 'suppliers' THEN ARRAY['code','name','email','phone','address','city','tax_number',
      'contact_person','payment_terms','is_active']
  END;
  SELECT array_agg(k) INTO v_invalid_columns
  FROM jsonb_object_keys(v_row.record_json) AS k
  WHERE k NOT IN ('id','store_id') AND NOT (k = ANY(v_allowed_columns));
  IF COALESCE(cardinality(v_invalid_columns), 0) > 0 THEN
    RAISE EXCEPTION 'Outbox payload contains protected or unsupported fields: %', v_invalid_columns;
  END IF;
  IF v_row.operation = 'UPDATE' THEN
    v_allowed_columns := array_remove(v_allowed_columns, 'is_active');
    IF v_row.table_name = 'products' THEN
      v_allowed_columns := array_remove(v_allowed_columns, 'primary_unit_id');
    END IF;
  END IF;
  v_hash := encode(public.atack_digest(convert_to(jsonb_build_object(
    'store_id', v_row.store_id, 'table_name', v_row.table_name,
    'operation', v_row.operation, 'record_uuid', v_row.record_uuid,
    'record', v_row.record_json
  )::TEXT, 'UTF8'), 'sha256'), 'hex');
  IF v_hash IS DISTINCT FROM v_row.payload_hash THEN
    RAISE EXCEPTION 'Outbox payload hash validation failed';
  END IF;

  BEGIN
    UPDATE public.sync_outbox
    SET status = 'IN_PROGRESS', last_attempt = NOW()
    WHERE id = p_outbox_id;

    SELECT * INTO v_idempotency FROM public.atomic_process_operation(
      v_row.store_id, v_row.idempotency_key, 'sync_' || lower(v_row.operation),
      v_row.table_name, v_row.record_uuid, v_row.payload_hash
    );
    IF v_idempotency.conflict THEN
      RAISE EXCEPTION 'Idempotency key reused with different operation identity or payload'
        USING ERRCODE = 'ATK01';
    END IF;
    IF NOT v_idempotency.success THEN
      RAISE EXCEPTION 'Could not register idempotency key';
    END IF;
    IF COALESCE((v_idempotency.result_json->>'new')::BOOLEAN, FALSE) = FALSE THEN
      UPDATE public.sync_outbox
      SET status = 'SYNCED', synced_at = NOW(), error_message = NULL
      WHERE id = p_outbox_id;
      RETURN jsonb_build_object('success', TRUE, 'duplicate', TRUE, 'outbox_id', p_outbox_id);
    END IF;

    IF v_row.operation = 'INSERT' THEN
      SELECT string_agg(format('%I', a.attname), ', ' ORDER BY a.attnum)
      INTO v_insert_cols
      FROM pg_attribute a
      WHERE a.attrelid = format('public.%I', v_row.table_name)::regclass
        AND a.attnum > 0 AND NOT a.attisdropped AND a.attgenerated = ''
        AND (a.attname IN ('id','store_id') OR a.attname = ANY(v_allowed_columns))
        AND v_row.record_json ? a.attname;
      IF v_insert_cols IS NULL THEN
        RAISE EXCEPTION 'No permitted fields supplied for insert';
      END IF;
      EXECUTE format(
        'INSERT INTO public.%I (%s) SELECT %s FROM jsonb_populate_record(NULL::public.%I, $1)',
        v_row.table_name, v_insert_cols, v_insert_cols, v_row.table_name
      ) USING v_row.record_json;
    ELSE
      SELECT string_agg(format('%I = r.%I', a.attname, a.attname), ', ' ORDER BY a.attnum)
      INTO v_cols
      FROM pg_attribute a
      WHERE a.attrelid = format('public.%I', v_row.table_name)::regclass
        AND a.attnum > 0 AND NOT a.attisdropped AND a.attgenerated = ''
        AND a.attname = ANY(v_allowed_columns)
        AND v_row.record_json ? a.attname;
      IF v_cols IS NULL THEN
        RAISE EXCEPTION 'No permitted fields to update';
      END IF;
      EXECUTE format(
        'UPDATE public.%I AS t SET %s FROM (SELECT (jsonb_populate_record(NULL::public.%I, $1)).*) AS r WHERE t.id = $2 AND t.store_id = $3',
        v_row.table_name, v_cols, v_row.table_name
      ) USING v_row.record_json, v_row.record_uuid, v_row.store_id;
      GET DIAGNOSTICS v_affected = ROW_COUNT;
      IF v_affected = 0 THEN
        RAISE EXCEPTION 'Update target not found in this store';
      END IF;
    END IF;

    UPDATE public.sync_outbox
    SET status = 'SYNCED', synced_at = NOW(), error_message = NULL
    WHERE id = p_outbox_id;
    RETURN jsonb_build_object('success', TRUE, 'outbox_id', p_outbox_id);

  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
    -- Transient classes: 40 (serialization/deadlock), 08 (connection),
    -- 53 (resources), plus lock-not-available and admin shutdown.
    -- QUERY_CANCELED (57014) is intentionally NOT trapped here; it propagates
    -- to the caller where the client retry schedule already handles class 57.
    v_transient := v_sqlstate IN ('40001', '40P01', '55P03', '57P01')
                   OR substr(v_sqlstate, 1, 2) IN ('08', '53');
    IF v_transient THEN
      -- The subtransaction rolled back the apply; keep the entry retryable
      -- and do NOT burn the permanent retry budget.
      UPDATE public.sync_outbox
      SET status = 'PENDING', error_message = SQLERRM, last_attempt = NOW()
      WHERE id = p_outbox_id;
      RETURN jsonb_build_object(
        'success', FALSE, 'retryable', TRUE,
        'error_code', v_sqlstate, 'error', SQLERRM
      );
    END IF;

    UPDATE public.sync_outbox
    SET status = 'FAILED', error_message = SQLERRM,
        last_attempt = NOW(), retry_count = retry_count + 1
    WHERE id = p_outbox_id;

    IF v_sqlstate = 'ATK01' THEN
      RETURN jsonb_build_object(
        'success', FALSE, 'conflict', TRUE,
        'error_code', 'IDEMPOTENCY_CONFLICT', 'error', SQLERRM
      );
    END IF;
    RETURN jsonb_build_object(
      'success', FALSE, 'retryable', FALSE,
      'error_code', v_sqlstate, 'error', SQLERRM
    );
  END;
END;
$apply_outbox$;

-- Authenticated clients must use the credential-bound 3-argument wrapper.
-- Trusted service_role jobs retain the 1-argument entry point.
REVOKE ALL ON FUNCTION public.apply_outbox_operation(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_outbox_operation(UUID) TO service_role;

-- ---------------------------------------------------------------------------
-- 2. resolve_sync_conflict: identity and permission checks first, then the
--    per-store counter, then the conflict row, then the target row. Every
--    decision after the counter lock is based on the locked conflict row.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.resolve_sync_conflict(
  p_conflict_id UUID,
  p_resolution TEXT,
  p_resolved_by UUID,
  p_reason TEXT,
  p_merged_json JSONB DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $resolve_conflict$
DECLARE
  v_conflict public.sync_conflicts%ROWTYPE;
  v_user_id UUID;
  v_final JSONB;
  v_old JSONB;
  v_new JSONB;
  v_columns TEXT[];
  v_update_columns TEXT[];
  v_invalid TEXT[];
  v_cols TEXT;
  v_insert_cols TEXT;
  v_operation TEXT;
  v_request_hash TEXT;
  v_affected BIGINT;
  v_target_store UUID;
  v_parent UUID;
  v_locked_store_id UUID;
  v_created_counter BOOLEAN := FALSE;
BEGIN
  IF p_conflict_id IS NULL OR p_resolution IS NULL
     OR p_resolved_by IS NULL OR p_reason IS NULL
     OR length(btrim(p_reason)) < 5 OR length(btrim(p_reason)) > 500 THEN
    RAISE EXCEPTION 'Conflict ID, resolution, actor and a 5-500 character reason are required';
  END IF;

  -- Read the conflict row without a lock so identity and permission checks run
  -- before any row lock is taken.
  SELECT * INTO v_conflict
    FROM public.sync_conflicts
   WHERE id=p_conflict_id;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success',FALSE,'error','Conflict not found');
  END IF;

  IF auth.uid() IS NULL
     OR v_conflict.store_id IS DISTINCT FROM public.current_user_store_id() THEN
    RAISE EXCEPTION 'Authenticated store membership required';
  END IF;

  SELECT u.id INTO v_user_id
    FROM public.users u
   WHERE u.auth_user_id=auth.uid()
     AND u.store_id=v_conflict.store_id
     AND u.is_active=TRUE;

  IF v_user_id IS NULL OR p_resolved_by IS DISTINCT FROM v_user_id THEN
    RAISE EXCEPTION 'Resolved-by user does not match authenticated user';
  END IF;

  IF NOT public.has_store_permission(v_conflict.store_id,'sync.manage') THEN
    RAISE EXCEPTION 'sync.manage permission required';
  END IF;

  IF p_resolution NOT IN ('ACCEPT_LOCAL','ACCEPT_REMOTE','MERGE','ACCEPT_DELETE') THEN
    RAISE EXCEPTION 'Invalid resolution type';
  END IF;

  IF p_resolution='MERGE' AND (
       p_merged_json IS NULL OR jsonb_typeof(p_merged_json)<>'object'
     ) THEN
    RAISE EXCEPTION 'MERGE requires a non-null JSON object payload';
  END IF;

  IF p_resolution<>'MERGE' AND p_merged_json IS NOT NULL THEN
    RAISE EXCEPTION 'A merged payload is valid only for MERGE';
  END IF;

  -- C4.1 lock order: counter first, then the conflict row, then the target row.
  -- Track whether this statement lazily created the counter row so a missing
  -- conflict row can remove only that row before returning NOT FOUND.
  v_locked_store_id := v_conflict.store_id;
  INSERT INTO public.store_sync_counters(store_id, last_cursor)
  VALUES (v_locked_store_id, 0)
  ON CONFLICT (store_id) DO NOTHING
  RETURNING TRUE INTO v_created_counter;
  PERFORM public._lock_store_sync_counter(v_locked_store_id);
  SELECT * INTO v_conflict
    FROM public.sync_conflicts
   WHERE id=p_conflict_id
   FOR UPDATE;
  IF NOT FOUND THEN
    IF v_created_counter THEN
      DELETE FROM public.store_sync_counters
       WHERE store_id = v_locked_store_id AND last_cursor = 0;
    END IF;
    RETURN jsonb_build_object('success',FALSE,'error','Conflict not found');
  END IF;

  IF v_conflict.store_id IS DISTINCT FROM v_locked_store_id THEN
    RAISE EXCEPTION 'Conflict store changed during resolution';
  END IF;

  -- Post-lock revalidation: actor, store, snapshots, conflict metadata and
  -- permissions are all checked again against the locked conflict row.
  IF auth.uid() IS NULL
     OR v_conflict.store_id IS DISTINCT FROM public.current_user_store_id() THEN
    RAISE EXCEPTION 'Authenticated store membership required';
  END IF;

  SELECT u.id INTO v_user_id
    FROM public.users u
   WHERE u.auth_user_id=auth.uid()
     AND u.store_id=v_conflict.store_id
     AND u.is_active=TRUE;

  IF v_user_id IS NULL OR p_resolved_by IS DISTINCT FROM v_user_id THEN
    RAISE EXCEPTION 'Resolved-by user does not match authenticated user';
  END IF;

  IF NOT public.has_store_permission(v_conflict.store_id,'sync.manage') THEN
    RAISE EXCEPTION 'sync.manage permission required';
  END IF;

  -- Both stored snapshots must describe the exact conflict identity. They are
  -- used for ACCEPT_LOCAL / ACCEPT_REMOTE, the request hash and the audit log.
  IF jsonb_typeof(v_conflict.local_record_json) <> 'object'
     OR jsonb_typeof(v_conflict.remote_record_json) <> 'object'
     OR NULLIF(v_conflict.local_record_json->>'id','')::UUID IS DISTINCT FROM v_conflict.record_uuid
     OR NULLIF(v_conflict.local_record_json->>'store_id','')::UUID IS DISTINCT FROM v_conflict.store_id
     OR NULLIF(v_conflict.remote_record_json->>'id','')::UUID IS DISTINCT FROM v_conflict.record_uuid
     OR NULLIF(v_conflict.remote_record_json->>'store_id','')::UUID IS DISTINCT FROM v_conflict.store_id THEN
    RAISE EXCEPTION 'Conflict snapshots must describe the exact conflict id and store_id';
  END IF;

  -- Compute the final payload from the locked snapshots or the caller input.
  IF p_resolution='ACCEPT_DELETE' THEN
    v_final := NULL;
  ELSIF p_resolution='ACCEPT_LOCAL' THEN
    v_final := v_conflict.local_record_json;
  ELSIF p_resolution='ACCEPT_REMOTE' THEN
    v_final := v_conflict.remote_record_json;
  ELSE
    v_final := p_merged_json;
  END IF;

  IF p_resolution<>'ACCEPT_DELETE' AND (
       v_final IS NULL OR jsonb_typeof(v_final)<>'object'
       OR NOT (v_final ? 'id') OR NOT (v_final ? 'store_id')
       OR NULLIF(v_final->>'id','')::UUID IS DISTINCT FROM v_conflict.record_uuid
       OR NULLIF(v_final->>'store_id','')::UUID IS DISTINCT FROM v_conflict.store_id
     ) THEN
    RAISE EXCEPTION 'Resolution payload must contain the exact conflict id and store_id';
  END IF;

  -- Generic row reconciliation is intentionally DUPLICATE-only and limited to
  -- non-financial master metadata. PRICE, inventory, invoice, debt and other
  -- business conflicts must use a dedicated domain workflow.
  IF v_conflict.conflict_type IS DISTINCT FROM 'DUPLICATE' THEN
    RAISE EXCEPTION 'Conflict type % requires a dedicated domain resolution workflow',
      v_conflict.conflict_type;
  END IF;

  v_columns := CASE v_conflict.table_name
    WHEN 'categories' THEN ARRAY['parent_id','name','code','sort_order']
    WHEN 'brands' THEN ARRAY['name','scent','size']
    WHEN 'products' THEN ARRAY[
      'barcode','name','description','category_id','brand_id','primary_unit_id',
      'minimum_stock','max_stock','weight','length','width','height',
      'expiry_enabled','batch_enabled'
    ]
    WHEN 'customers' THEN ARRAY['code','name','email','phone','address','city','tax_number']
    WHEN 'suppliers' THEN ARRAY[
      'code','name','email','phone','address','city','tax_number',
      'contact_person','payment_terms'
    ]
    ELSE NULL
  END;

  IF v_columns IS NULL THEN
    RAISE EXCEPTION 'Generic conflict resolution is disabled for table %',
      v_conflict.table_name;
  END IF;

  IF NOT public.has_store_permission(
    v_conflict.store_id,
    CASE v_conflict.table_name
      WHEN 'customers' THEN 'customers.write'
      WHEN 'suppliers' THEN 'suppliers.write'
      ELSE 'products.write'
    END
  ) THEN
    RAISE EXCEPTION 'Permission denied for conflict table %',v_conflict.table_name;
  END IF;

  -- Hash the entire decision request, including actor, reason and selected
  -- source payload. An exact retry is successful; a changed retry is rejected.
  v_request_hash := encode(public.atack_digest(convert_to(jsonb_build_object(
    'conflict_id',v_conflict.id,
    'store_id',v_conflict.store_id,
    'table_name',v_conflict.table_name,
    'record_uuid',v_conflict.record_uuid,
    'resolution',p_resolution,
    'resolved_by',v_user_id,
    'reason',btrim(p_reason),
    'payload',v_final,
    'local_snapshot',v_conflict.local_record_json,
    'remote_snapshot',v_conflict.remote_record_json
  )::TEXT,'UTF8'),'sha256'),'hex');

  IF v_conflict.resolution_status<>'PENDING' THEN
    IF v_conflict.resolution_status=p_resolution
       AND v_conflict.resolved_by=v_user_id
       AND v_conflict.resolution_request_hash=v_request_hash THEN
      RETURN jsonb_build_object(
        'success',TRUE,'duplicate',TRUE,'conflict_id',v_conflict.id,
        'action',p_resolution
      );
    END IF;
    RAISE EXCEPTION 'Conflict was already resolved by a different decision request';
  END IF;

  -- Lock by globally unique record ID first, then validate store ownership. A
  -- same UUID found in another store is a hard rejection, never an INSERT fallback.
  EXECUTE format(
    'SELECT to_jsonb(t) FROM public.%I t WHERE t.id=$1 FOR UPDATE',
    v_conflict.table_name
  ) INTO v_old USING v_conflict.record_uuid;

  IF v_old IS NOT NULL THEN
    v_target_store := NULLIF(v_old->>'store_id','')::UUID;
    IF v_target_store IS DISTINCT FROM v_conflict.store_id THEN
      RAISE EXCEPTION 'Conflict target belongs to another store';
    END IF;
  END IF;

  IF p_resolution='ACCEPT_DELETE' THEN
    IF v_old IS NULL THEN
      RAISE EXCEPTION 'Delete resolution target does not exist; no physical delete is permitted';
    END IF;

    -- Logical deletion only: soft_delete_record creates the Tombstone and audit
    -- evidence atomically. No generic SQL DELETE is ever issued.
    PERFORM public.soft_delete_record(
      v_conflict.table_name,
      v_conflict.record_uuid,
      v_conflict.store_id,
      v_user_id
    );
    v_operation := 'SOFT_DELETE';

  ELSE
    -- Never allow a generic conflict to alter deletion state, price/cost/tax,
    -- creator/audit fields, derived balances, or immutable product unit identity.
    SELECT array_agg(k ORDER BY k) INTO v_invalid
      FROM jsonb_object_keys(v_final) AS k
     WHERE k NOT IN ('id','store_id')
       AND NOT (k=ANY(v_columns))
       -- Complete snapshots may carry server-owned fields. They are ignored only
       -- when unchanged; any attempted mutation remains a hard rejection.
       AND (
         v_old IS NULL
         OR (v_old->k) IS DISTINCT FROM (v_final->k)
       );

    IF COALESCE(cardinality(v_invalid),0)>0 THEN
      -- Preserve the specific terminal-tombstone diagnostic for attempted revival.
      IF v_final ? 'is_active'
         AND (v_final->>'is_active')::BOOLEAN IS TRUE
         AND EXISTS (
           SELECT 1 FROM public.tombstones ts
            WHERE ts.store_id=v_conflict.store_id
              AND ts.table_name=v_conflict.table_name
              AND ts.record_uuid=v_conflict.record_uuid
         ) THEN
        RAISE EXCEPTION 'Cannot reactivate a tombstoned record; use a dedicated restore workflow';
      END IF;
      RAISE EXCEPTION 'Resolution contains protected or unsupported fields: %',v_invalid;
    END IF;

    v_update_columns := v_columns;
    IF v_conflict.table_name='products' THEN
      -- The primary unit defines historical quantity meaning and is insert-only.
      IF v_old IS NOT NULL
         AND v_final ? 'primary_unit_id'
         AND (v_final->'primary_unit_id') IS DISTINCT FROM (v_old->'primary_unit_id') THEN
        RAISE EXCEPTION 'Product primary_unit_id is immutable after creation';
      END IF;
      v_update_columns := array_remove(v_update_columns,'primary_unit_id');
    END IF;

    IF v_conflict.table_name='categories' AND v_final ? 'parent_id'
       AND NULLIF(v_final->>'parent_id','') IS NOT NULL THEN
      v_parent := (v_final->>'parent_id')::UUID;
      IF v_parent=v_conflict.record_uuid THEN
        RAISE EXCEPTION 'Category cannot be its own parent';
      END IF;

      IF v_old IS NOT NULL AND EXISTS (
        WITH RECURSIVE ancestors(id,parent_id) AS (
          SELECT c.id,c.parent_id
            FROM public.categories c
           WHERE c.id=v_parent AND c.store_id=v_conflict.store_id
          UNION
          SELECT c.id,c.parent_id
            FROM public.categories c
            JOIN ancestors a ON c.id=a.parent_id
           WHERE c.store_id=v_conflict.store_id
        )
        SELECT 1 FROM ancestors WHERE id=v_conflict.record_uuid
      ) THEN
        RAISE EXCEPTION 'Category parent change would create a hierarchy cycle';
      END IF;
    END IF;

    IF v_old IS NULL THEN
      -- Safe INSERT path for a genuinely absent metadata entity. A tombstone is
      -- terminal; a new row cannot reuse a deleted identity.
      IF EXISTS (
        SELECT 1 FROM public.tombstones ts
         WHERE ts.store_id=v_conflict.store_id
           AND ts.table_name=v_conflict.table_name
           AND ts.record_uuid=v_conflict.record_uuid
      ) THEN
        RAISE EXCEPTION 'Cannot insert a tombstoned identity';
      END IF;

      SELECT string_agg(format('%I',a.attname),', ' ORDER BY a.attnum)
        INTO v_insert_cols
        FROM pg_attribute a
       WHERE a.attrelid=format('public.%I',v_conflict.table_name)::regclass
         AND a.attnum>0 AND NOT a.attisdropped AND a.attgenerated=''
         AND (
           a.attname IN ('id','store_id')
           OR a.attname=ANY(v_columns)
         )
         AND v_final ? a.attname;

      IF v_insert_cols IS NULL OR NOT (v_final ? 'name') THEN
        RAISE EXCEPTION 'Insert resolution is missing required metadata fields';
      END IF;

      EXECUTE format(
        'INSERT INTO public.%I (%s) SELECT %s FROM jsonb_populate_record(NULL::public.%I,$1)',
        v_conflict.table_name,v_insert_cols,v_insert_cols,v_conflict.table_name
      ) USING v_final;

      v_operation := 'INSERT';

    ELSE
      SELECT string_agg(format('%I = r.%I',a.attname,a.attname),', ' ORDER BY a.attnum)
        INTO v_cols
        FROM pg_attribute a
       WHERE a.attrelid=format('public.%I',v_conflict.table_name)::regclass
         AND a.attnum>0 AND NOT a.attisdropped AND a.attgenerated=''
         AND a.attname=ANY(v_update_columns)
         AND v_final ? a.attname;

      IF v_cols IS NULL THEN
        RAISE EXCEPTION 'No mutable permitted fields in resolution payload';
      END IF;

      EXECUTE format(
        'UPDATE public.%I AS t SET %s
          FROM (SELECT (jsonb_populate_record(NULL::public.%I,$1)).*) AS r
         WHERE t.id=$2 AND t.store_id=$3',
        v_conflict.table_name,v_cols,v_conflict.table_name
      ) USING v_final,v_conflict.record_uuid,v_conflict.store_id;

      GET DIAGNOSTICS v_affected=ROW_COUNT;
      IF v_affected=0 THEN
        RAISE EXCEPTION 'Conflict target update failed';
      END IF;

      v_operation := 'UPDATE';
    END IF;
  END IF;

  EXECUTE format(
    'SELECT to_jsonb(t) FROM public.%I t WHERE t.id=$1 AND t.store_id=$2',
    v_conflict.table_name
  ) INTO v_new USING v_conflict.record_uuid,v_conflict.store_id;

  UPDATE public.sync_conflicts
     SET resolution_status=p_resolution,
         resolved_by=v_user_id,
         resolved_at=NOW(),
         resolution_notes=btrim(p_reason),
         resolution_request_hash=v_request_hash
   WHERE id=p_conflict_id AND resolution_status='PENDING';

  GET DIAGNOSTICS v_affected=ROW_COUNT;
  IF v_affected<>1 THEN
    RAISE EXCEPTION 'Conflict state changed during resolution';
  END IF;

  INSERT INTO public.audit_logs(
    store_id,user_id,entity_type,entity_id,action,old_values_json,new_values_json
  ) VALUES (
    v_conflict.store_id,v_user_id,'sync_conflicts',v_conflict.id,'SYNC',
    jsonb_build_object(
      'table_name',v_conflict.table_name,
      'record_uuid',v_conflict.record_uuid,
      'operation',v_operation,
      'before',v_old
    ),
    jsonb_build_object(
      'resolution',p_resolution,
      'reason',btrim(p_reason),
      'conflict_type',v_conflict.conflict_type,
      'after',v_new,
      'outcome','SUCCESS'
    )
  );

  RETURN jsonb_build_object(
    'success',TRUE,'duplicate',FALSE,'conflict_id',v_conflict.id,
    'action',p_resolution,'operation',v_operation
  );
END;
$resolve_conflict$;

REVOKE ALL ON FUNCTION public.resolve_sync_conflict(UUID,TEXT,UUID,TEXT,JSONB)
  FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.resolve_sync_conflict(UUID,TEXT,UUID,TEXT,JSONB)
  TO authenticated;

-- ---------------------------------------------------------------------------
-- 3. Postconditions.
-- ---------------------------------------------------------------------------
DO $c4_1_final_postconditions$
DECLARE
  v_src TEXT;
  v_cfg TEXT[];
  v_secdef BOOLEAN;
  v_volatile "char";
BEGIN
  SELECT p.prosrc, p.proconfig INTO v_src, v_cfg
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'apply_outbox_operation' AND p.pronargs = 1;
  IF v_src IS NULL THEN
    RAISE EXCEPTION 'C4.1 final postcondition failed: apply_outbox_operation(uuid) missing';
  END IF;
  -- Lock order: identity/permission checks, then counter, then Outbox row.
  IF position('Authentication required' in v_src) = 0
     OR position('_lock_store_sync_counter' in v_src) = 0
     OR position('_lock_store_sync_counter' in v_src) < position('Authentication required' in v_src)
     OR position('WHERE id = p_outbox_id FOR UPDATE' in v_src) = 0
     OR position('WHERE id = p_outbox_id FOR UPDATE' in v_src) < position('_lock_store_sync_counter' in v_src) THEN
    RAISE EXCEPTION 'C4.1 final postcondition failed: apply_outbox_operation lock order is wrong';
  END IF;
  -- Post-lock validation and missing-row lazy counter cleanup markers.
  IF position('DELETE FROM public.store_sync_counters' in v_src) = 0
     OR position('RETURNING TRUE INTO v_created_counter' in v_src) = 0
     OR position('Outbox payload hash validation failed' in v_src) = 0
     OR position('Outbox payload hash validation failed' in v_src) < position('WHERE id = p_outbox_id FOR UPDATE' in v_src) THEN
    RAISE EXCEPTION 'C4.1 final postcondition failed: apply_outbox_operation post-lock validation or counter cleanup is missing';
  END IF;
  -- The post-lock device validation must appear after the row lock. The
  -- message is also used pre-lock, so compare the last occurrence.
  IF position('Outbox device is not registered for this store' in v_src) = 0
     OR (length(v_src) - position('Outbox device is not registered for this store' in reverse(v_src)) + 1)
        < position('WHERE id = p_outbox_id FOR UPDATE' in v_src) THEN
    RAISE EXCEPTION 'C4.1 final postcondition failed: apply_outbox_operation device revalidation is not post-lock';
  END IF;
  IF position('ATK01' in v_src) = 0
     OR position('IDEMPOTENCY_CONFLICT' in v_src) = 0
     OR position('40P01' in v_src) = 0
     OR position('''retryable''' in v_src) = 0 THEN
    RAISE EXCEPTION 'C4.1 final postcondition failed: transient classification is missing';
  END IF;
  IF NOT ('search_path=pg_catalog, public, pg_temp' = ANY(COALESCE(v_cfg, ARRAY[]::TEXT[]))) THEN
    RAISE EXCEPTION 'C4.1 final postcondition failed: apply_outbox_operation search_path is not restricted';
  END IF;
  IF has_function_privilege('authenticated', 'public.apply_outbox_operation(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C4.1 final postcondition failed: tokenless 1-arg apply_outbox_operation is granted to authenticated';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.apply_outbox_operation(uuid,text,text)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.apply_outbox_operation(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C4.1 final postcondition failed: expected apply_outbox_operation grants are missing';
  END IF;

  SELECT p.prosrc, p.proconfig, p.prosecdef INTO v_src, v_cfg, v_secdef
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'resolve_sync_conflict' AND p.pronargs = 5;
  IF v_src IS NULL THEN
    RAISE EXCEPTION 'C4.1 final postcondition failed: resolve_sync_conflict missing';
  END IF;
  -- Lock order: identity/permission checks, then counter, then conflict row.
  -- The first FOR UPDATE in the function body is the conflict-row lock.
  IF position('_lock_store_sync_counter' in v_src) = 0
     OR position('Authenticated store membership required' in v_src) = 0
     OR position('sync.manage permission required' in v_src) = 0
     OR position('_lock_store_sync_counter' in v_src) < position('Authenticated store membership required' in v_src)
     OR position('_lock_store_sync_counter' in v_src) < position('sync.manage permission required' in v_src)
     OR position('FOR UPDATE' in v_src) = 0
     OR position('FOR UPDATE' in v_src) < position('_lock_store_sync_counter' in v_src) THEN
    RAISE EXCEPTION 'C4.1 final postcondition failed: resolve_sync_conflict lock order is wrong';
  END IF;
  -- Post-lock revalidation markers must appear after the conflict row lock.
  IF position('Conflict snapshots must describe the exact conflict id and store_id' in v_src) = 0
     OR position('Conflict snapshots must describe the exact conflict id and store_id' in v_src)
        < position('FOR UPDATE' in v_src)
     OR position('Resolution payload must contain the exact conflict id and store_id' in v_src) = 0
     OR position('Resolution payload must contain the exact conflict id and store_id' in v_src)
        < position('FOR UPDATE' in v_src)
     OR position('Conflict type % requires a dedicated domain resolution workflow' in v_src) = 0
     OR position('Conflict type % requires a dedicated domain resolution workflow' in v_src)
        < position('FOR UPDATE' in v_src)
     OR position('RETURNING TRUE INTO v_created_counter' in v_src) = 0
     OR position('DELETE FROM public.store_sync_counters' in v_src) = 0 THEN
    RAISE EXCEPTION 'C4.1 final postcondition failed: resolve_sync_conflict post-lock revalidation or counter cleanup is missing';
  END IF;
  IF NOT v_secdef THEN
    RAISE EXCEPTION 'C4.1 final postcondition failed: resolve_sync_conflict is not SECURITY DEFINER';
  END IF;
  IF has_function_privilege('anon', 'public.resolve_sync_conflict(uuid,text,uuid,text,jsonb)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.resolve_sync_conflict(uuid,text,uuid,text,jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C4.1 final postcondition failed: resolve_sync_conflict grants are wrong';
  END IF;

  SELECT p.prosrc, p.proconfig, p.provolatile, p.prosecdef
    INTO v_src, v_cfg, v_volatile, v_secdef
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'preflight_invoice_stock_links' AND p.pronargs = 1;
  IF v_src IS NULL
     OR position('inventory.adjust' in v_src) = 0
     OR position('sales.read' in v_src) = 0
     OR NOT has_function_privilege('authenticated', 'public.preflight_invoice_stock_links(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.preflight_invoice_stock_links(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C4.1 final postcondition failed: preflight scope or grants changed';
  END IF;
  IF has_function_privilege('authenticated', 'public._lock_store_sync_counter(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C4.1 final postcondition failed: lock helper must stay internal';
  END IF;
END
$c4_1_final_postconditions$;

COMMIT;
