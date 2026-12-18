-- Phase A / C4.1: read-only Preflight for historical invoice stock links and
-- lock-ordering hardening of the legacy write paths.
--
-- Scope (authorized):
--   1. Add public._lock_store_sync_counter(p_store_id) helper.
--   2. Make the six legacy write paths acquire store_sync_counters first.
--   3. Add read-only public.preflight_invoice_stock_links(p_store_id).
--
-- This migration does NOT:
--   - modify or link any business record (Preflight is read-only);
--   - add invoice versions, correction documents, refund accounts, or lifecycle RPCs;
--   - touch Dart/Flutter or deploy anything.
BEGIN;

-- ---------------------------------------------------------------------------
-- 0. Preflight: required baseline objects must exist.
-- ---------------------------------------------------------------------------
DO $c4_1_preflight$
BEGIN
  IF to_regprocedure('public._claim_business_operation(uuid,uuid,text,uuid,jsonb,text)') IS NULL THEN
    RAISE EXCEPTION 'C4.1 preflight failed: _claim_business_operation is missing';
  END IF;
  IF to_regprocedure('public.apply_outbox_operation(uuid)') IS NULL
     OR to_regprocedure('public.soft_delete_record(text,uuid,uuid,uuid)') IS NULL
     OR to_regprocedure('public.resolve_sync_conflict(uuid,text,uuid,text,jsonb)') IS NULL
     OR to_regprocedure('public.create_store_location(uuid,text,text,boolean)') IS NULL
     OR to_regprocedure('public.deactivate_store_location(uuid,text)') IS NULL THEN
    RAISE EXCEPTION 'C4.1 preflight failed: a legacy write path is missing';
  END IF;
  IF to_regclass('public.store_sync_counters') IS NULL
     OR to_regclass('public.stock_movements') IS NULL
     OR to_regclass('public.invoice_items') IS NULL
     OR to_regclass('public.invoices') IS NULL THEN
    RAISE EXCEPTION 'C4.1 preflight failed: a required table is missing';
  END IF;
END
$c4_1_preflight$;

-- ---------------------------------------------------------------------------
-- 1. Internal helper: acquire the per-store sync counter lock.
-- Identical lock order used by _claim_business_operation. Every legacy writer
-- calls this before touching any business row, so the counter is always held
-- before a target row and never the other way around.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._lock_store_sync_counter(p_store_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $lock_counter$
BEGIN
  IF p_store_id IS NULL THEN
    RAISE EXCEPTION 'store_id is required' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.store_sync_counters(store_id, last_cursor)
  VALUES (p_store_id, 0)
  ON CONFLICT (store_id) DO NOTHING;
  PERFORM 1
    FROM public.store_sync_counters
   WHERE store_id = p_store_id
   FOR UPDATE;
END;
$lock_counter$;

REVOKE ALL ON FUNCTION public._lock_store_sync_counter(UUID)
  FROM PUBLIC, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. _claim_business_operation: use the helper (lock order unchanged).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._claim_business_operation(
    p_store_id UUID,
    p_operation_id UUID,
    p_operation_name TEXT,
    p_entity_id UUID,
    p_payload JSONB,
    p_permission TEXT
) RETURNS TABLE(app_user_id UUID, already_processed BOOLEAN)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, extensions, public, pg_temp
AS $claim$
DECLARE
    v_user_id UUID;
    v_hash TEXT;
    v_existing_hash TEXT;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF p_store_id IS NULL OR p_operation_id IS NULL OR p_entity_id IS NULL
       OR p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object' THEN
        RAISE EXCEPTION 'store_id, operation_id, entity_id and object payload are required';
    END IF;

    SELECT u.id INTO v_user_id
      FROM public.users u
     WHERE u.auth_user_id = auth.uid()
       AND u.store_id = p_store_id
       AND u.is_active = TRUE;
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'User is not an active member of this store' USING ERRCODE = '42501';
    END IF;
    IF NOT public.has_store_permission(p_store_id, p_permission) THEN
        RAISE EXCEPTION 'Missing permission: %', p_permission USING ERRCODE = '42501';
    END IF;

    -- Acquire the per-store change-cursor mutex before any business-row locks.
    PERFORM public._lock_store_sync_counter(p_store_id);

    v_hash := encode(public.atack_digest(convert_to(p_operation_name || ':' || p_payload::text, 'UTF8'), 'sha256'), 'hex');
    INSERT INTO public.processed_operations(
        store_id, operation_id, operation_type, entity_table, entity_uuid, payload_hash
    ) VALUES (
        p_store_id, p_operation_id, 'sync_insert', p_operation_name, p_entity_id, v_hash
    ) ON CONFLICT (store_id, operation_id) DO NOTHING;

    IF NOT FOUND THEN
        SELECT po.payload_hash INTO v_existing_hash
          FROM public.processed_operations po
         WHERE po.store_id = p_store_id AND po.operation_id = p_operation_id
         FOR UPDATE;
        IF v_existing_hash IS DISTINCT FROM v_hash THEN
            RAISE EXCEPTION 'Idempotency key reused with a different payload' USING ERRCODE = '23505';
        END IF;
        RETURN QUERY SELECT v_user_id, TRUE;
        RETURN;
    END IF;

    RETURN QUERY SELECT v_user_id, FALSE;
END;
$claim$;

REVOKE ALL ON FUNCTION public._claim_business_operation(UUID,UUID,TEXT,UUID,JSONB,TEXT)
  FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. apply_outbox_operation: acquire the counter before writing target rows.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.apply_outbox_operation(p_outbox_id UUID)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $apply_outbox$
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
BEGIN
    SELECT * INTO v_row FROM public.sync_outbox WHERE id = p_outbox_id FOR UPDATE;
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

    -- Lock the per-store counter before any target-row write. This matches the
    -- order used by commercial RPCs and prevents deadlocks through log_change.
    PERFORM public._lock_store_sync_counter(v_row.store_id);

    IF v_row.status = 'SYNCED' THEN
        RETURN jsonb_build_object('success', TRUE, 'duplicate', TRUE, 'outbox_id', p_outbox_id);
    END IF;
    IF v_row.status NOT IN ('PENDING','FAILED') THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Entry is not eligible for processing', 'status', v_row.status);
    END IF;
    IF v_row.retry_count >= v_row.max_retries THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Maximum Outbox retries reached');
    END IF;
    IF v_row.operation NOT IN ('INSERT','UPDATE')
       OR jsonb_typeof(v_row.record_json) <> 'object'
       OR NULLIF(v_row.record_json->>'id','')::UUID IS DISTINCT FROM v_row.record_uuid
       OR NULLIF(v_row.record_json->>'store_id','')::UUID IS DISTINCT FROM v_row.store_id THEN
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
    IF COALESCE(cardinality(v_invalid_columns),0) > 0 THEN
        RAISE EXCEPTION 'Outbox payload contains protected or unsupported fields: %', v_invalid_columns;
    END IF;

    IF v_row.operation='UPDATE' THEN
        v_allowed_columns := array_remove(v_allowed_columns,'is_active');
        IF v_row.table_name='products' THEN
            v_allowed_columns := array_remove(v_allowed_columns,'primary_unit_id');
        END IF;
    END IF;

    v_hash := encode(public.atack_digest(convert_to(jsonb_build_object(
        'store_id', v_row.store_id, 'table_name', v_row.table_name,
        'operation', v_row.operation, 'record_uuid', v_row.record_uuid,
        'record', v_row.record_json
    )::TEXT,'UTF8'), 'sha256'), 'hex');
    IF v_hash IS DISTINCT FROM v_row.payload_hash THEN
        RAISE EXCEPTION 'Outbox payload hash validation failed';
    END IF;

    BEGIN
        UPDATE public.sync_outbox
           SET status='IN_PROGRESS', last_attempt=NOW()
         WHERE id=p_outbox_id;

        SELECT * INTO v_idempotency FROM public.atomic_process_operation(
            v_row.store_id, v_row.idempotency_key, 'sync_' || lower(v_row.operation),
            v_row.table_name, v_row.record_uuid, v_row.payload_hash
        );
        IF v_idempotency.conflict THEN
            RAISE EXCEPTION 'Idempotency key reused with different operation identity or payload';
        END IF;
        IF NOT v_idempotency.success THEN
            RAISE EXCEPTION 'Could not register idempotency key';
        END IF;
        IF COALESCE((v_idempotency.result_json->>'new')::BOOLEAN,FALSE) = FALSE THEN
            UPDATE public.sync_outbox SET status='SYNCED', synced_at=NOW(), error_message=NULL
             WHERE id=p_outbox_id;
            RETURN jsonb_build_object('success',TRUE,'duplicate',TRUE,'outbox_id',p_outbox_id);
        END IF;

        IF v_row.operation='INSERT' THEN
            SELECT string_agg(format('%I',a.attname),', ' ORDER BY a.attnum)
              INTO v_insert_cols
              FROM pg_attribute a
             WHERE a.attrelid = format('public.%I',v_row.table_name)::regclass
               AND a.attnum>0 AND NOT a.attisdropped AND a.attgenerated=''
               AND (a.attname IN ('id','store_id') OR a.attname = ANY(v_allowed_columns))
               AND v_row.record_json ? a.attname;
            IF v_insert_cols IS NULL THEN RAISE EXCEPTION 'No permitted fields supplied for insert'; END IF;
            EXECUTE format(
                'INSERT INTO public.%I (%s) SELECT %s FROM jsonb_populate_record(NULL::public.%I,$1)',
                v_row.table_name,v_insert_cols,v_insert_cols,v_row.table_name
            ) USING v_row.record_json;
        ELSE
            SELECT string_agg(format('%I = r.%I',a.attname,a.attname),', ' ORDER BY a.attnum)
              INTO v_cols
              FROM pg_attribute a
             WHERE a.attrelid = format('public.%I',v_row.table_name)::regclass
               AND a.attnum>0 AND NOT a.attisdropped AND a.attgenerated=''
               AND a.attname = ANY(v_allowed_columns)
               AND v_row.record_json ? a.attname;
            IF v_cols IS NULL THEN RAISE EXCEPTION 'No permitted fields to update'; END IF;
            EXECUTE format(
                'UPDATE public.%I AS t SET %s FROM (SELECT (jsonb_populate_record(NULL::public.%I,$1)).*) AS r WHERE t.id=$2 AND t.store_id=$3',
                v_row.table_name,v_cols,v_row.table_name
            ) USING v_row.record_json,v_row.record_uuid,v_row.store_id;
            GET DIAGNOSTICS v_affected = ROW_COUNT;
            IF v_affected=0 THEN RAISE EXCEPTION 'Update target not found in this store'; END IF;
        END IF;

        UPDATE public.sync_outbox
           SET status='SYNCED', synced_at=NOW(), error_message=NULL
         WHERE id=p_outbox_id;
        RETURN jsonb_build_object('success',TRUE,'outbox_id',p_outbox_id);
    EXCEPTION WHEN OTHERS THEN
        UPDATE public.sync_outbox
           SET status='FAILED', error_message=SQLERRM,
               last_attempt=NOW(), retry_count=retry_count+1
         WHERE id=p_outbox_id;
        RETURN jsonb_build_object('success',FALSE,'error',SQLERRM);
    END;
END;
$apply_outbox$;

REVOKE ALL ON FUNCTION public.apply_outbox_operation(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.apply_outbox_operation(UUID) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. soft_delete_record: acquire the counter before locking target row.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.soft_delete_record(
    p_table_name TEXT, p_record_uuid UUID, p_store_id UUID, p_deleted_by UUID
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $soft_delete$
DECLARE
    v_user_id UUID;
    v_permission TEXT;
    v_old JSONB;
    v_new JSONB;
    v_existing_tombstone public.tombstones%ROWTYPE;
BEGIN
    IF auth.uid() IS NULL OR p_store_id IS DISTINCT FROM public.current_user_store_id() THEN
        RAISE EXCEPTION 'Authenticated store membership required';
    END IF;
    SELECT u.id INTO v_user_id FROM public.users u
     WHERE u.auth_user_id=auth.uid() AND u.store_id=p_store_id AND u.is_active=TRUE;
    IF v_user_id IS NULL OR p_deleted_by IS DISTINCT FROM v_user_id THEN
        RAISE EXCEPTION 'Deleted-by user must match the authenticated store user';
    END IF;
    v_permission := CASE p_table_name
      WHEN 'categories' THEN 'products.write'
      WHEN 'brands' THEN 'products.write'
      WHEN 'products' THEN 'products.write'
      WHEN 'customers' THEN 'customers.write'
      WHEN 'suppliers' THEN 'suppliers.write'
      ELSE NULL
    END;
    IF v_permission IS NULL THEN RAISE EXCEPTION 'Soft delete is not enabled for %',p_table_name; END IF;
    IF NOT public.has_store_permission(p_store_id,v_permission) THEN
        RAISE EXCEPTION 'Permission denied for soft delete';
    END IF;

    -- Lock the per-store counter before any target-row or tombstone write.
    PERFORM public._lock_store_sync_counter(p_store_id);

    -- Serialize repeated calls for the same live row before inspecting its tombstone.
    EXECUTE format('SELECT to_jsonb(t) FROM public.%I t WHERE t.id=$1 AND t.store_id=$2 FOR UPDATE',p_table_name)
       INTO v_old USING p_record_uuid,p_store_id;
    IF v_old IS NULL THEN RAISE EXCEPTION 'Delete target not found in this store'; END IF;

    SELECT * INTO v_existing_tombstone
      FROM public.tombstones
     WHERE table_name=p_table_name AND record_uuid=p_record_uuid
     FOR UPDATE;
    IF FOUND THEN
        IF v_existing_tombstone.store_id IS DISTINCT FROM p_store_id THEN
            RAISE EXCEPTION 'Tombstone identity belongs to another store';
        END IF;
        -- An existing tombstone plus a deleted row is a completed operation: no new
        -- audit row, live-row UPDATE, or change-log event is emitted on replay.
        IF COALESCE((v_old->>'is_active')::BOOLEAN,TRUE)=FALSE
           AND (p_table_name<>'products' OR NULLIF(v_old->>'deleted_at','') IS NOT NULL) THEN
            RETURN;
        END IF;
        RAISE EXCEPTION 'Existing tombstone conflicts with an active or incomplete record state';
    END IF;

    INSERT INTO public.tombstones(store_id,table_name,record_uuid,deleted_by)
    VALUES(p_store_id,p_table_name,p_record_uuid,v_user_id);

    IF p_table_name='products' THEN
        EXECUTE 'UPDATE public.products SET is_active=FALSE, deleted_at=COALESCE(deleted_at,NOW()) WHERE id=$1 AND store_id=$2'
          USING p_record_uuid,p_store_id;
    ELSE
        EXECUTE format('UPDATE public.%I SET is_active=FALSE WHERE id=$1 AND store_id=$2',p_table_name)
          USING p_record_uuid,p_store_id;
    END IF;
    EXECUTE format('SELECT to_jsonb(t) FROM public.%I t WHERE t.id=$1 AND t.store_id=$2',p_table_name)
       INTO v_new USING p_record_uuid,p_store_id;

    INSERT INTO public.audit_logs(store_id,user_id,entity_type,entity_id,action,old_values_json,new_values_json)
    VALUES(p_store_id,v_user_id,p_table_name,p_record_uuid,'DELETE',v_old,v_new);
END;
$soft_delete$;

REVOKE ALL ON FUNCTION public.soft_delete_record(TEXT,UUID,UUID,UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.soft_delete_record(TEXT,UUID,UUID,UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. resolve_sync_conflict: acquire the counter before locking rows.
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
BEGIN
  IF p_conflict_id IS NULL OR p_resolution IS NULL
     OR p_resolved_by IS NULL OR p_reason IS NULL
     OR length(btrim(p_reason)) < 5 OR length(btrim(p_reason)) > 500 THEN
    RAISE EXCEPTION 'Conflict ID, resolution, actor and a 5-500 character reason are required';
  END IF;

  -- Global lock order: conflict row, then target row. This serializes retries of
  -- one conflict; the partial unique index prevents parallel pending conflicts
  -- for the same target.
  SELECT * INTO v_conflict
    FROM public.sync_conflicts
   WHERE id=p_conflict_id
   FOR UPDATE;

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

  -- C4.1: acquire the per-store counter before any target-row write.
  PERFORM public._lock_store_sync_counter(v_conflict.store_id);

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
-- 6. create_store_location: lock counter before writing locations.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.create_store_location(
    p_store_id UUID,p_code TEXT,p_name TEXT,p_is_default BOOLEAN DEFAULT FALSE
) RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,public,pg_temp
AS $create_location$
DECLARE
    v_id TEXT;
BEGIN
    IF p_store_id IS DISTINCT FROM public.current_user_store_id()
       OR NOT public.has_store_permission(p_store_id,'users.manage') THEN
        RAISE EXCEPTION 'Only the store owner may create warehouses' USING ERRCODE='42501';
    END IF;
    IF p_code IS NULL OR p_code !~ '^[a-z][a-z0-9_-]{1,39}$'
       OR p_name IS NULL OR BTRIM(p_name)='' THEN
        RAISE EXCEPTION 'A valid warehouse code and name are required';
    END IF;

    -- Lock the per-store counter before any location write.
    PERFORM public._lock_store_sync_counter(p_store_id);

    IF p_is_default THEN
        UPDATE public.locations SET is_default=FALSE,updated_at=NOW()
         WHERE store_id=p_store_id AND is_default;
    END IF;
    INSERT INTO public.locations(id,store_id,code,name,is_default,is_active)
    VALUES(gen_random_uuid()::TEXT,p_store_id,p_code,BTRIM(p_name),COALESCE(p_is_default,FALSE),TRUE)
    RETURNING id INTO v_id;
    INSERT INTO public.audit_logs(store_id,user_id,entity_type,entity_id,action,new_values_json)
    SELECT p_store_id,u.id,'LOCATION',v_id::UUID,'CREATE',
           jsonb_build_object('code',p_code,'name',BTRIM(p_name),'is_default',COALESCE(p_is_default,FALSE))
      FROM public.users u WHERE u.auth_user_id=auth.uid() AND u.store_id=p_store_id;
    RETURN v_id;
END;
$create_location$;

REVOKE ALL ON FUNCTION public.create_store_location(UUID,TEXT,TEXT,BOOLEAN) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.create_store_location(UUID,TEXT,TEXT,BOOLEAN) TO authenticated;

-- ---------------------------------------------------------------------------
-- 7. deactivate_store_location: lock counter before writing locations/stock.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.deactivate_store_location(
    p_store_id UUID,p_location_id TEXT
) RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,public,pg_temp
AS $deactivate_location$
DECLARE
    v_user UUID;
BEGIN
    SELECT u.id INTO v_user FROM public.users u
     WHERE u.auth_user_id=auth.uid() AND u.store_id=p_store_id AND u.is_active;
    IF v_user IS NULL OR p_store_id IS DISTINCT FROM public.current_user_store_id()
       OR NOT public.has_store_permission(p_store_id,'users.manage') THEN
        RAISE EXCEPTION 'Only the store owner may deactivate warehouses' USING ERRCODE='42501';
    END IF;

    -- Lock the per-store counter before any location/stock write.
    PERFORM public._lock_store_sync_counter(p_store_id);

    IF EXISTS (SELECT 1 FROM public.locations WHERE id=p_location_id AND store_id=p_store_id AND is_default) THEN
        RAISE EXCEPTION 'Choose another default warehouse before deactivating this one';
    END IF;
    IF EXISTS (SELECT 1 FROM public.stock WHERE location_id=p_location_id AND store_id=p_store_id
                AND (quantity<>0 OR reserved_quantity<>0)) THEN
        RAISE EXCEPTION 'Warehouse has a non-zero stock balance';
    END IF;
    UPDATE public.locations SET is_active=FALSE,updated_at=NOW()
     WHERE id=p_location_id AND store_id=p_store_id AND is_active;
    IF NOT FOUND THEN RAISE EXCEPTION 'Warehouse not found or already inactive'; END IF;
    INSERT INTO public.audit_logs(store_id,user_id,entity_type,entity_id,action,old_values_json,new_values_json)
    VALUES(p_store_id,v_user,'LOCATION',p_location_id::UUID,'UPDATE',
           jsonb_build_object('location_id',p_location_id,'is_active',TRUE),
           jsonb_build_object('location_id',p_location_id,'is_active',FALSE));
END;
$deactivate_location$;

REVOKE ALL ON FUNCTION public.deactivate_store_location(UUID,TEXT) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.deactivate_store_location(UUID,TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 8. Read-only Preflight: classify historical invoice stock movements.
-- No data is modified, linked, deleted or inserted. Returns one row per
-- (invoice, item) plus NO_MOVEMENT rows for invoices without any OUT movement.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.preflight_invoice_stock_links(p_store_id UUID)
RETURNS TABLE (
  invoice_id UUID,
  invoice_item_id UUID,
  product_id UUID,
  movement_id UUID,
  location_id TEXT,
  classification TEXT,
  reason_code TEXT,
  detail TEXT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $preflight$
DECLARE
  v_default_location TEXT;
  v_invoice RECORD;
  v_item RECORD;
  v_movement RECORD;
  v_candidate_count INTEGER;
  v_item_count_for_product INTEGER;
  v_expected_base_qty NUMERIC(18,4);
  v_factor NUMERIC(18,6);
  v_product RECORD;
  v_movement_count INTEGER;
BEGIN
  IF p_store_id IS NULL THEN
    RAISE EXCEPTION 'store_id is required' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.stores s WHERE s.id = p_store_id) THEN
    RAISE EXCEPTION 'Store not found' USING ERRCODE = '42501';
  END IF;
  IF auth.uid() IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM public.users u
         WHERE u.auth_user_id = auth.uid() AND u.store_id = p_store_id AND u.is_active
  ) THEN
    RAISE EXCEPTION 'User is not an active member of this store' USING ERRCODE = '42501';
  END IF;

  -- Operational (default) location for this store.
  SELECT l.id INTO v_default_location
    FROM public.locations l
   WHERE l.store_id = p_store_id AND l.is_default = TRUE AND l.is_active = TRUE
   ORDER BY l.created_at, l.id
   LIMIT 1;

  FOR v_invoice IN
    SELECT i.id AS inv_id, i.invoice_number
      FROM public.invoices i
     WHERE i.store_id = p_store_id AND i.type = 'SALE'
     ORDER BY i.invoice_date, i.id
  LOOP
    -- Total OUT movements for this invoice.
    SELECT count(*) INTO v_movement_count
      FROM public.stock_movements sm
     WHERE sm.store_id = p_store_id
       AND sm.reference_type = 'invoice'
       AND sm.reference_id = v_invoice.inv_id
       AND sm.type = 'OUT';

    IF v_movement_count = 0 THEN
      invoice_id := v_invoice.inv_id;
      invoice_item_id := NULL;
      product_id := NULL;
      movement_id := NULL;
      location_id := NULL;
      classification := 'BLOCKED';
      reason_code := 'NO_MOVEMENT';
      detail := 'Sale invoice has no OUT stock movement';
      RETURN NEXT;
      CONTINUE;
    END IF;

    FOR v_item IN
      SELECT ii.id AS item_id, ii.product_id, ii.quantity, ii.quantity_unit_id
        FROM public.invoice_items ii
       WHERE ii.invoice_id = v_invoice.inv_id
       ORDER BY ii.id
    LOOP
      -- Candidate OUT movements for this product in this invoice.
      SELECT count(*) INTO v_candidate_count
        FROM public.stock_movements sm
       WHERE sm.store_id = p_store_id
         AND sm.reference_type = 'invoice'
         AND sm.reference_id = v_invoice.inv_id
         AND sm.type = 'OUT'
         AND sm.product_id = v_item.product_id;

      IF v_candidate_count = 0 THEN
        invoice_id := v_invoice.inv_id;
        invoice_item_id := v_item.item_id;
        product_id := v_item.product_id;
        movement_id := NULL;
        location_id := NULL;
        classification := 'BLOCKED';
        reason_code := 'NO_OUT_MOVEMENT_FOR_ITEM';
        detail := 'No OUT movement for this invoice item product';
        RETURN NEXT;
        CONTINUE;
      END IF;

      -- Multiple items with same product in this invoice -> ambiguous.
      SELECT count(*) INTO v_item_count_for_product
        FROM public.invoice_items ii
       WHERE ii.invoice_id = v_invoice.inv_id
         AND ii.product_id = v_item.product_id;

      IF v_candidate_count > 1 OR v_item_count_for_product > 1 THEN
        -- If exactly one candidate and one item, still provable; otherwise ambiguous.
        IF NOT (v_candidate_count = 1 AND v_item_count_for_product = 1) THEN
          invoice_id := v_invoice.inv_id;
          invoice_item_id := v_item.item_id;
          product_id := v_item.product_id;
          movement_id := NULL;
          location_id := NULL;
          classification := 'BLOCKED';
          reason_code := 'MULTIPLE_CANDIDATES';
          detail := format('ambiguous: %s movement(s), %s item(s) for product',
                           v_candidate_count, v_item_count_for_product);
          RETURN NEXT;
          CONTINUE;
        END IF;
      END IF;

      -- Single candidate movement.
      SELECT sm.* INTO v_movement
        FROM public.stock_movements sm
       WHERE sm.store_id = p_store_id
         AND sm.reference_type = 'invoice'
         AND sm.reference_id = v_invoice.inv_id
         AND sm.type = 'OUT'
         AND sm.product_id = v_item.product_id
       ORDER BY sm.created_at, sm.id
       LIMIT 1;

      -- WRONG_REFERENCE: store/invoice/product mismatch.
      IF v_movement.store_id IS DISTINCT FROM p_store_id
         OR v_movement.reference_id IS DISTINCT FROM v_invoice.inv_id
         OR v_movement.product_id IS DISTINCT FROM v_item.product_id THEN
        invoice_id := v_invoice.inv_id;
        invoice_item_id := v_item.item_id;
        product_id := v_item.product_id;
        movement_id := v_movement.id;
        location_id := v_movement.location_id;
        classification := 'BLOCKED';
        reason_code := 'WRONG_REFERENCE';
        detail := 'Movement references a different store, invoice or product';
        RETURN NEXT;
        CONTINUE;
      END IF;

      -- Location must be the operational (default) location.
      IF v_default_location IS NOT NULL
         AND v_movement.location_id IS DISTINCT FROM v_default_location THEN
        invoice_id := v_invoice.inv_id;
        invoice_item_id := v_item.item_id;
        product_id := v_item.product_id;
        movement_id := v_movement.id;
        location_id := v_movement.location_id;
        classification := 'BLOCKED';
        reason_code := 'WRONG_REFERENCE';
        detail := format('Movement location %s is not the operational location %s',
                         v_movement.location_id, v_default_location);
        RETURN NEXT;
        CONTINUE;
      END IF;

      -- Product info for conversion.
      SELECT p.primary_unit_id INTO v_product
        FROM public.products p
       WHERE p.id = v_item.product_id AND p.store_id = p_store_id;
      IF NOT FOUND THEN
        invoice_id := v_invoice.inv_id;
        invoice_item_id := v_item.item_id;
        product_id := v_item.product_id;
        movement_id := v_movement.id;
        location_id := v_movement.location_id;
        classification := 'BLOCKED';
        reason_code := 'WRONG_REFERENCE';
        detail := 'Product not found in store';
        RETURN NEXT;
        CONTINUE;
      END IF;

      -- Conversion factor for item unit -> base unit.
      IF v_item.quantity_unit_id IS NOT DISTINCT FROM v_product.primary_unit_id THEN
        v_factor := 1;
      ELSE
        SELECT pu.conversion_factor INTO v_factor
          FROM public.product_units pu
         WHERE pu.product_id = v_item.product_id
           AND pu.unit_id = v_item.quantity_unit_id;
        IF v_factor IS NULL OR v_factor <= 0 THEN
          invoice_id := v_invoice.inv_id;
          invoice_item_id := v_item.item_id;
          product_id := v_item.product_id;
          movement_id := v_movement.id;
          location_id := v_movement.location_id;
          classification := 'BLOCKED';
          reason_code := 'UNIT_MISMATCH';
          detail := 'Item unit has no valid conversion factor';
          RETURN NEXT;
          CONTINUE;
        END IF;
      END IF;

      v_expected_base_qty := v_item.quantity * v_factor;

      -- UNIT_MISMATCH: movement unit must be the base unit.
      IF v_movement.unit_id IS DISTINCT FROM v_product.primary_unit_id THEN
        invoice_id := v_invoice.inv_id;
        invoice_item_id := v_item.item_id;
        product_id := v_item.product_id;
        movement_id := v_movement.id;
        location_id := v_movement.location_id;
        classification := 'BLOCKED';
        reason_code := 'UNIT_MISMATCH';
        detail := format('Movement unit %s is not the base unit %s',
                         v_movement.unit_id, v_product.primary_unit_id);
        RETURN NEXT;
        CONTINUE;
      END IF;

      -- QUANTITY_MISMATCH.
      IF v_movement.quantity IS DISTINCT FROM v_expected_base_qty THEN
        invoice_id := v_invoice.inv_id;
        invoice_item_id := v_item.item_id;
        product_id := v_item.product_id;
        movement_id := v_movement.id;
        location_id := v_movement.location_id;
        classification := 'BLOCKED';
        reason_code := 'QUANTITY_MISMATCH';
        detail := format('Movement quantity %s does not match item base quantity %s',
                         v_movement.quantity, v_expected_base_qty);
        RETURN NEXT;
        CONTINUE;
      END IF;

      -- All checks passed.
      invoice_id := v_invoice.inv_id;
      invoice_item_id := v_item.item_id;
      product_id := v_item.product_id;
      movement_id := v_movement.id;
      location_id := v_movement.location_id;
      classification := 'PROVABLE';
      reason_code := NULL;
      detail := 'Movement can be proven to correspond to this invoice item';
      RETURN NEXT;
    END LOOP;
  END LOOP;

  RETURN;
END;
$preflight$;

REVOKE ALL ON FUNCTION public.preflight_invoice_stock_links(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.preflight_invoice_stock_links(UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 9. Postconditions.
-- ---------------------------------------------------------------------------
DO $c4_1_postconditions$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = '_lock_store_sync_counter'
  ) THEN
    RAISE EXCEPTION 'C4.1 postcondition failed: _lock_store_sync_counter missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = 'preflight_invoice_stock_links'
  ) THEN
    RAISE EXCEPTION 'C4.1 postcondition failed: preflight_invoice_stock_links missing';
  END IF;
  -- Preflight must be read-only: it is STABLE and has no side effects by construction.
  IF NOT has_function_privilege('authenticated', 'public.preflight_invoice_stock_links(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C4.1 postcondition failed: authenticated cannot execute preflight';
  END IF;
END
$c4_1_postconditions$;

COMMIT;
