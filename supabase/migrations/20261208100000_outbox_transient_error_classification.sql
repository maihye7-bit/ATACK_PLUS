-- Phase 2 / Batch 2A (G1): classify transient failures inside generic Push.
-- A transient SQLSTATE (deadlock/serialization/connection/resources) must keep
-- the Outbox entry PENDING without burning retry_count, and the response must
-- carry retryable=true + error_code so the client never marks it FAILED.
-- Idempotency identity reuse is classified as conflict=true (not a generic
-- failure). All other errors stay terminal FAILED with an explicit error_code.
-- Behavior of the success/duplicate paths is unchanged from 20261202161700.

BEGIN;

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

COMMIT;
