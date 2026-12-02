-- Stage 6 / R1: safe, auditable and idempotent metadata conflict resolution.
-- Apply after docs/ATACK_PLUS_PHASE3_SYNC_PUSH_HARDENING.sql and Stage 5 migrations.
-- Generic resolution is limited to metadata entities; financial/inventory events
-- require their dedicated domain RPCs. Logical deletes always use Tombstones.

BEGIN;

DO $stage6_preflight$
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.sync_conflicts WHERE resolution_status IS NULL
  ) THEN
    RAISE EXCEPTION
      'Stage 6 blocked: sync_conflicts contains NULL resolution_status values; review them before migration';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM public.sync_conflicts
     WHERE resolution_status='PENDING'
     GROUP BY store_id, table_name, record_uuid
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION
      'Stage 6 blocked: multiple pending conflicts target the same store/table/record; resolve or consolidate them before migration';
  END IF;
END
$stage6_preflight$;

ALTER TABLE public.sync_conflicts
  ALTER COLUMN resolution_status SET DEFAULT 'PENDING',
  ALTER COLUMN resolution_status SET NOT NULL;

ALTER TABLE public.sync_conflicts
  DROP CONSTRAINT IF EXISTS sync_conflicts_resolution_status_check;

ALTER TABLE public.sync_conflicts
  ADD CONSTRAINT sync_conflicts_resolution_status_check
  CHECK (resolution_status IN (
    'PENDING','ACCEPT_LOCAL','ACCEPT_REMOTE','MERGE','ACCEPT_DELETE'
  ));

ALTER TABLE public.sync_conflicts
  ADD COLUMN IF NOT EXISTS resolution_request_hash TEXT;

ALTER TABLE public.sync_conflicts
  DROP CONSTRAINT IF EXISTS sync_conflicts_resolution_request_hash_check;

ALTER TABLE public.sync_conflicts
  ADD CONSTRAINT sync_conflicts_resolution_request_hash_check
  CHECK (
    resolution_request_hash IS NULL
    OR resolution_request_hash ~ '^[0-9a-f]{64}$'
  );

-- Permit a conflict candidate for a not-yet-created metadata identity only
-- when both snapshots carry the exact id/store identity and the conflict is
-- DUPLICATE. Existing targets must still resolve to the same store; financial,
-- inventory and all other entity references remain existence-checked.
CREATE OR REPLACE FUNCTION public.validate_sync_conflict_store_payload()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=public,pg_temp
AS $validate_conflict_store$
DECLARE
  v_target_store UUID;
BEGIN
  IF NEW.local_record_json IS NULL
     OR jsonb_typeof(NEW.local_record_json)<>'object'
     OR NEW.remote_record_json IS NULL
     OR jsonb_typeof(NEW.remote_record_json)<>'object' THEN
    RAISE EXCEPTION 'Sync conflict snapshots must be JSON objects';
  END IF;

  IF (NEW.local_record_json ? 'store_id'
      AND NULLIF(NEW.local_record_json->>'store_id','')::UUID IS DISTINCT FROM NEW.store_id)
     OR (NEW.remote_record_json ? 'store_id'
      AND NULLIF(NEW.remote_record_json->>'store_id','')::UUID IS DISTINCT FROM NEW.store_id)
     OR (NEW.local_record_json ? 'id'
      AND NULLIF(NEW.local_record_json->>'id','')::UUID IS DISTINCT FROM NEW.record_uuid)
     OR (NEW.remote_record_json ? 'id'
      AND NULLIF(NEW.remote_record_json->>'id','')::UUID IS DISTINCT FROM NEW.record_uuid) THEN
    RAISE EXCEPTION 'Sync conflict snapshots must preserve the conflict record identity and store';
  END IF;

  -- Role grants have no single-row UUID identity and remain non-resolvable by
  -- the generic metadata resolver.
  IF NEW.table_name='user_roles' THEN
    RETURN NEW;
  END IF;

  v_target_store := public.resolve_sync_entity_store(NEW.table_name,NEW.record_uuid);

  IF v_target_store IS NULL THEN
    IF NEW.table_name NOT IN ('categories','brands','products','customers','suppliers')
       OR NEW.conflict_type IS DISTINCT FROM 'DUPLICATE'
       OR NULLIF(NEW.local_record_json->>'id','')::UUID IS DISTINCT FROM NEW.record_uuid
       OR NULLIF(NEW.remote_record_json->>'id','')::UUID IS DISTINCT FROM NEW.record_uuid
       OR NULLIF(NEW.local_record_json->>'store_id','')::UUID IS DISTINCT FROM NEW.store_id
       OR NULLIF(NEW.remote_record_json->>'store_id','')::UUID IS DISTINCT FROM NEW.store_id THEN
      RAISE EXCEPTION 'Sync conflict target must exist in the same store unless it is a fully identified metadata duplicate candidate';
    END IF;
    RETURN NEW;
  END IF;

  IF v_target_store IS DISTINCT FROM NEW.store_id THEN
    RAISE EXCEPTION 'Sync conflict target must exist in the same store';
  END IF;

  RETURN NEW;
END;
$validate_conflict_store$;

REVOKE ALL ON FUNCTION public.validate_sync_conflict_store_payload()
  FROM PUBLIC,anon,authenticated;

-- One pending decision per target prevents two independent conflict rows from
-- concurrently overwriting the same metadata entity. The function lock order is
-- always conflict row first, then target row.
CREATE UNIQUE INDEX IF NOT EXISTS uq_sync_conflicts_one_pending_target
  ON public.sync_conflicts(store_id, table_name, record_uuid)
  WHERE resolution_status='PENDING';

DROP FUNCTION IF EXISTS public.resolve_sync_conflict(UUID,TEXT,UUID,JSONB);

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

COMMIT;
