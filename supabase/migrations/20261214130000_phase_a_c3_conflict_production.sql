-- Phase A / C3: conflict production for the five money and inventory domains.
--
-- Detection is bound to the commercial RPCs that own the affected rows, not to
-- apply_outbox_operation: that generic Push path refuses every transaction-derived
-- commercial table and never inserts a conflict row.
--
-- Design (approved Option B):
--   * operation_id is the canonical identity of a commercial operation.
--   * outbox_id stays NULL for a direct commercial RPC path. No synthetic Outbox
--     row is created.
--   * The recorder verifies (store_id, operation_id) inside processed_operations
--     instead of adding a foreign key, so the C2 fingerprint guarantee stands.
--
-- Durability (P0): a genuine commercial conflict is detected before any
-- commercial write. The conflict, its event, its audit row and the operation's
-- idempotency row then commit together, and the function returns a structured
-- conflict result instead of raising. A retry finds the recorded conflict and
-- returns it: no duplicate row, no re-applied mutation, no false success.
-- If the event or the audit row cannot be written, the exception rolls back the
-- whole transaction, so no partial conflict and no commercial mutation remain.
--
-- Snapshot allowlist: every production insert path calls
-- sanitize_sync_conflict_snapshot(). A caller cannot store a column that the C2
-- allowlist does not list for the target table.
--
-- Identity: store, actor and device are re-derived from the authenticated
-- context. A client-supplied user id or device UUID is never trusted.
BEGIN;

-- ---------------------------------------------------------------------------
-- 1. C3 postconditions for the objects C2 created and C3 depends on.
-- ---------------------------------------------------------------------------
DO $c3_preflight$
DECLARE
  v_missing TEXT;
BEGIN
  IF to_regprocedure('public._claim_business_operation(uuid,uuid,text,uuid,jsonb,text)') IS NULL THEN
    RAISE EXCEPTION 'C3 preflight failed: _claim_business_operation is missing';
  END IF;
  IF to_regprocedure('public.process_sale_invoice_pre_accounting(uuid,uuid,jsonb)') IS NULL
     OR to_regprocedure('public.process_customer_payment_pre_accounting(uuid,uuid,jsonb)') IS NULL
     OR to_regprocedure('public.process_supplier_payment_pre_accounting(uuid,uuid,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'C3 preflight failed: a pre-accounting business RPC is missing';
  END IF;
  IF to_regprocedure('public.process_product_price_update(uuid,uuid,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'C3 preflight failed: process_product_price_update is missing';
  END IF;
  IF to_regprocedure('public.sanitize_sync_conflict_snapshot(text,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'C3 preflight failed: the C2 snapshot sanitizer is missing';
  END IF;
  IF to_regclass('public.sync_conflict_events') IS NULL THEN
    RAISE EXCEPTION 'C3 preflight failed: sync_conflict_events is missing';
  END IF;

  SELECT string_agg(c.name, ', ') INTO v_missing
    FROM (VALUES ('operation_id'),('outbox_id'),('device_id'),('detected_by_user_id'))
      AS c(name)
   WHERE NOT EXISTS (
     SELECT 1 FROM information_schema.columns col
      WHERE col.table_schema = 'public'
        AND col.table_name = 'sync_conflicts'
        AND col.column_name = c.name
   );
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'C3 preflight failed: missing C2 sync_conflicts columns: %', v_missing;
  END IF;

  IF position('CONFLICT_DETECTED' IN pg_get_constraintdef((
       SELECT c.oid FROM pg_constraint c
        WHERE c.conrelid = 'public.audit_logs'::regclass
          AND c.conname = 'audit_logs_action_check'
     ))) = 0 THEN
    RAISE EXCEPTION 'C3 preflight failed: CONFLICT_DETECTED is not an audit action';
  END IF;

  IF position('CONFLICT_DETECTED' IN pg_get_constraintdef((
       SELECT c.oid FROM pg_constraint c
        WHERE c.conrelid = 'public.sync_conflict_events'::regclass
          AND c.conname = 'sync_conflict_events_event_type_check'
     ))) = 0 THEN
    RAISE EXCEPTION 'C3 preflight failed: CONFLICT_DETECTED is not a conflict event type';
  END IF;
END
$c3_preflight$;

-- ---------------------------------------------------------------------------
-- 2. Verified device identity for the recording path.
-- The device comes from the server-set session variable, which only the
-- device-bound RPC wrapper writes after assert_sync_device_credential(). The
-- credential hash must still match the active row of the authenticated user.
-- No verified device context gives NULL, as C2 allows.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._c3_verified_device_id(
    p_store_id UUID,
    p_user_id UUID
) RETURNS UUID
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $c3_device$
DECLARE
  v_device UUID;
  v_token TEXT;
BEGIN
  IF p_store_id IS NULL OR p_user_id IS NULL THEN
    RETURN NULL;
  END IF;

  BEGIN
    v_device := NULLIF(btrim(current_setting('atack.business_device_id', TRUE)), '')::UUID;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN NULL;
  END;
  v_token := NULLIF(btrim(current_setting('atack.business_device_token', TRUE)), '');

  IF v_device IS NULL OR v_token IS NULL OR v_token !~ '^[0-9a-f]{64}$' THEN
    RETURN NULL;
  END IF;

  PERFORM 1
    FROM public.devices d
    JOIN public.device_credentials dc
      ON dc.device_id = d.id AND dc.store_id = d.store_id
   WHERE d.id = v_device
     AND d.store_id = p_store_id
     AND dc.user_id = p_user_id
     AND dc.revoked_at IS NULL
     AND dc.token_hash = encode(
           public.atack_digest(convert_to(v_token, 'UTF8'), 'sha256'), 'hex');

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  RETURN v_device;
END;
$c3_device$;

REVOKE ALL ON FUNCTION public._c3_verified_device_id(UUID, UUID)
  FROM PUBLIC, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2b. Numeric base-state validation.
-- Expected values and amounts follow the 18,4 money and quantity columns.
-- Negative values, more than four decimals and out-of-range values are rejected
-- with an explicit SQLSTATE before any lock or write.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._c3_parse_nonneg_amount(
    p_value TEXT,
    p_field TEXT
) RETURNS NUMERIC
LANGUAGE plpgsql
IMMUTABLE
SET search_path = pg_catalog, public, pg_temp
AS $c3_parse_amount$
DECLARE
  v_text TEXT := btrim(COALESCE(p_value, ''));
  v_value NUMERIC;
BEGIN
  IF v_text = '' THEN
    RAISE EXCEPTION '% is required', p_field USING ERRCODE = '22023';
  END IF;
  IF v_text !~ '^[0-9]+(\.[0-9]{1,4})?$' THEN
    RAISE EXCEPTION '% must be a non-negative number with at most four decimals',
      p_field USING ERRCODE = '22023';
  END IF;
  v_value := v_text::NUMERIC;
  IF v_value >= 100000000000000 THEN
    RAISE EXCEPTION '% is out of range', p_field USING ERRCODE = '22003';
  END IF;
  RETURN v_value;
END;
$c3_parse_amount$;

REVOKE ALL ON FUNCTION public._c3_parse_nonneg_amount(TEXT, TEXT)
  FROM PUBLIC, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. Structured conflict result. One shape for the first detection and for
-- every retry, so the client never reads a conflict as a success.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._c3_conflict_result(
    p_store_id UUID,
    p_operation_id UUID
) RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $c3_result$
DECLARE
  v_row public.sync_conflicts%ROWTYPE;
BEGIN
  SELECT * INTO v_row
    FROM public.sync_conflicts sc
   WHERE sc.store_id = p_store_id
     AND sc.operation_id = p_operation_id
   ORDER BY sc.created_at, sc.id
   LIMIT 1;

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  RETURN jsonb_build_object(
    'success', FALSE,
    'conflict', TRUE,
    'conflict_id', v_row.id,
    'conflict_type', v_row.conflict_type,
    'resolution_status', v_row.resolution_status,
    'operation_id', v_row.operation_id,
    'table_name', v_row.table_name,
    'record_uuid', v_row.record_uuid,
    'conflict_fingerprint', v_row.conflict_fingerprint,
    'error_code', 'COMMERCIAL_CONFLICT',
    'error', 'Operation conflicts with a committed change; owner review is required'
  );
END;
$c3_result$;

REVOKE ALL ON FUNCTION public._c3_conflict_result(UUID, UUID)
  FROM PUBLIC, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. The one protected recording path.
-- Writes the conflict, its queue state, one detection event and one audit row.
-- A duplicate fingerprint returns the stored conflict and writes nothing new.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._record_sync_conflict(
    p_store_id UUID,
    p_operation_id UUID,
    p_table_name TEXT,
    p_record_uuid UUID,
    p_conflict_type TEXT,
    p_base_record JSONB,
    p_current_record JSONB,
    p_reason_code TEXT,
    p_outbox_id UUID DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $record_conflict$
DECLARE
  v_actor UUID;
  v_device UUID;
  v_base JSONB;
  v_current JSONB;
  v_base_hash TEXT;
  v_current_hash TEXT;
  v_status TEXT := 'PENDING';
  v_pending BOOLEAN;
  v_id UUID;
  v_existing UUID;
  v_fingerprint TEXT;
  c_domains CONSTANT TEXT[] := ARRAY[
    'INVENTORY','INVOICE','CUSTOMER_DEBT','SUPPLIER_DEBT','PRICE'
  ];
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
  END IF;
  IF p_store_id IS NULL OR p_operation_id IS NULL OR p_record_uuid IS NULL THEN
    RAISE EXCEPTION 'Store, operation and target identity are required'
      USING ERRCODE = '22023';
  END IF;
  IF p_conflict_type IS NULL OR NOT (p_conflict_type = ANY (c_domains)) THEN
    RAISE EXCEPTION 'Conflict type % is not a C3 money or inventory domain',
      p_conflict_type USING ERRCODE = '22023';
  END IF;
  IF p_reason_code IS NULL OR p_reason_code !~ '^[A-Z][A-Z0-9_]{2,63}$' THEN
    RAISE EXCEPTION 'A conflict reason code is required' USING ERRCODE = '22023';
  END IF;

  -- Actor: authenticated user of the operation store. Never a payload value.
  SELECT u.id INTO v_actor
    FROM public.users u
   WHERE u.auth_user_id = auth.uid()
     AND u.store_id = p_store_id
     AND u.is_active = TRUE;
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'User is not an active member of this store'
      USING ERRCODE = '42501';
  END IF;

  -- Operation identity: the claim row is the proof that this operation exists
  -- in this store. Checked here, not enforced by a foreign key.
  IF NOT EXISTS (
    SELECT 1 FROM public.processed_operations po
     WHERE po.store_id = p_store_id
       AND po.operation_id = p_operation_id
  ) THEN
    RAISE EXCEPTION 'Operation % is not claimed for this store', p_operation_id
      USING ERRCODE = '23503';
  END IF;

  IF p_outbox_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.sync_outbox o
     WHERE o.id = p_outbox_id AND o.store_id = p_store_id
  ) THEN
    RAISE EXCEPTION 'Outbox entry does not belong to this store'
      USING ERRCODE = '23503';
  END IF;

  v_device := public._c3_verified_device_id(p_store_id, v_actor);

  -- Allowlist enforcement on the production path.
  v_base := public.sanitize_sync_conflict_snapshot(p_table_name, p_base_record);
  v_current := public.sanitize_sync_conflict_snapshot(p_table_name, p_current_record);

  v_base_hash := encode(public.atack_digest(
    convert_to(v_base::text, 'UTF8'), 'sha256'), 'hex');
  v_current_hash := encode(public.atack_digest(
    convert_to(v_current::text, 'UTF8'), 'sha256'), 'hex');

  -- Same operation on the same target: return the stored decision.
  SELECT sc.id INTO v_existing
    FROM public.sync_conflicts sc
   WHERE sc.store_id = p_store_id
     AND sc.operation_id = p_operation_id
     AND sc.table_name = p_table_name
     AND sc.record_uuid = p_record_uuid
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    RETURN public._c3_conflict_result(p_store_id, p_operation_id);
  END IF;

  -- Queue placement: a pending decision on the target stays the only PENDING one.
  SELECT EXISTS (
    SELECT 1 FROM public.sync_conflicts sc
     WHERE sc.store_id = p_store_id
       AND sc.table_name = p_table_name
       AND sc.record_uuid = p_record_uuid
       AND sc.resolution_status = 'PENDING'
  ) INTO v_pending;
  IF v_pending THEN
    v_status := 'QUEUED';
  END IF;

  BEGIN
    INSERT INTO public.sync_conflicts(
      store_id, table_name, record_uuid, conflict_type,
      local_record_json, remote_record_json,
      operation_id, outbox_id, device_id, detected_by_user_id, resolution_status
    ) VALUES (
      p_store_id, p_table_name, p_record_uuid, p_conflict_type,
      v_base, v_current,
      p_operation_id, p_outbox_id, v_device, v_actor, v_status
    )
    RETURNING id, conflict_fingerprint INTO v_id, v_fingerprint;
  EXCEPTION WHEN unique_violation THEN
    -- (a) the same snapshot pair is already stored, or
    -- (b) another PENDING decision exists for this target.
    SELECT sc.id, sc.conflict_fingerprint INTO v_id, v_fingerprint
      FROM public.sync_conflicts sc
     WHERE sc.store_id = p_store_id
       AND sc.operation_id = p_operation_id
       AND sc.table_name = p_table_name
       AND sc.record_uuid = p_record_uuid
     LIMIT 1;
    IF v_id IS NOT NULL THEN
      RETURN public._c3_conflict_result(p_store_id, p_operation_id);
    END IF;

    v_status := 'QUEUED';
    INSERT INTO public.sync_conflicts(
      store_id, table_name, record_uuid, conflict_type,
      local_record_json, remote_record_json,
      operation_id, outbox_id, device_id, detected_by_user_id, resolution_status
    ) VALUES (
      p_store_id, p_table_name, p_record_uuid, p_conflict_type,
      v_base, v_current,
      p_operation_id, p_outbox_id, v_device, v_actor, v_status
    )
    RETURNING id, conflict_fingerprint INTO v_id, v_fingerprint;
  END;

  INSERT INTO public.sync_conflict_events(
    store_id, conflict_id, event_type, actor_user_id, device_id,
    reason_code, reason_text, status_after
  ) VALUES (
    p_store_id, v_id, 'CONFLICT_DETECTED', v_actor, v_device,
    p_reason_code, p_reason_code, v_status
  );

  INSERT INTO public.audit_logs(
    store_id, user_id, entity_type, entity_id, action, new_values_json
  ) VALUES (
    p_store_id, v_actor, 'sync_conflicts', v_id, 'CONFLICT_DETECTED',
    jsonb_build_object(
      'conflict_id', v_id,
      'conflict_type', p_conflict_type,
      'table_name', p_table_name,
      'record_uuid', p_record_uuid,
      'operation_id', p_operation_id,
      'outbox_id', p_outbox_id,
      'device_id', v_device,
      'reason_code', p_reason_code,
      'resolution_status', v_status,
      'conflict_fingerprint', v_fingerprint,
      'base_record_hash', v_base_hash,
      'current_record_hash', v_current_hash
    )
  );

  RETURN jsonb_build_object(
    'success', FALSE,
    'conflict', TRUE,
    'conflict_id', v_id,
    'conflict_type', p_conflict_type,
    'resolution_status', v_status,
    'operation_id', p_operation_id,
    'table_name', p_table_name,
    'record_uuid', p_record_uuid,
    'conflict_fingerprint', v_fingerprint,
    'error_code', 'COMMERCIAL_CONFLICT',
    'error', 'Operation conflicts with a committed change; owner review is required'
  );
END;
$record_conflict$;

REVOKE ALL ON FUNCTION public._record_sync_conflict(
  UUID, UUID, TEXT, UUID, TEXT, JSONB, JSONB, TEXT, UUID)
  FROM PUBLIC, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 5. PRICE domain: owner base-price change against a stale expected price.
-- The device declared the price it read. A different stored price means another
-- committed operation changed it. The mutation is not applied and no price is
-- re-computed automatically.
-- A seller line above the discount ceiling stays a permission rejection and
-- never reaches this path.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_product_price_update(
  p_store_id UUID,
  p_operation_id UUID,
  p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,extensions,public,pg_temp
AS $process_product_price_update$
DECLARE
  v_product UUID:=NULLIF(btrim(p_payload->>'id'),'')::UUID;
  v_expected NUMERIC;
  v_new NUMERIC;
  v_actor UUID;
  v_replay BOOLEAN;
  v_current NUMERIC(18,4);
  v_row JSONB;
  v_result JSONB;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE='28000';
  END IF;
  SELECT u.id INTO v_actor
    FROM public.users u
    JOIN public.user_roles ur ON ur.user_id=u.id AND ur.role_id='owner'
   WHERE u.auth_user_id=auth.uid() AND u.store_id=p_store_id AND u.is_active;
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Only the active store owner may change product prices'
      USING ERRCODE='42501';
  END IF;
  IF v_product IS NULL THEN
    RAISE EXCEPTION 'Product is required' USING ERRCODE='22023';
  END IF;
  v_expected:=public._c3_parse_nonneg_amount(
    p_payload->>'expected_default_sale_price','expected_default_sale_price');
  v_new:=public._c3_parse_nonneg_amount(
    p_payload->>'default_sale_price','default_sale_price');

  SELECT c.already_processed INTO v_replay
    FROM public._claim_business_operation(
      p_store_id,p_operation_id,'product_price_update',v_product,p_payload,'products.write'
    ) c;
  IF v_replay THEN
    -- A recorded conflict is never reported as a successful replay.
    v_result:=public._c3_conflict_result(p_store_id,p_operation_id);
    IF v_result IS NOT NULL THEN RETURN v_result; END IF;
    RETURN jsonb_build_object(
      'success',TRUE,'replayed',TRUE,'product_id',v_product,
      'previous_price',v_expected,'default_sale_price',v_new
    );
  END IF;

  SELECT p.default_sale_price,to_jsonb(p) INTO v_current,v_row
    FROM public.products p
   WHERE p.id=v_product AND p.store_id=p_store_id
     AND p.is_active AND p.deleted_at IS NULL
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active product was not found in the owner store'
      USING ERRCODE='42501';
  END IF;
  IF v_current IS DISTINCT FROM v_expected THEN
    -- P0: record and return. No exception, so the conflict row commits.
    RETURN public._record_sync_conflict(
      p_store_id,p_operation_id,'products',v_product,'PRICE',
      jsonb_build_object(
        'id',v_product,'store_id',p_store_id,
        'default_sale_price',v_expected
      ),
      v_row,
      'STALE_PRODUCT_PRICE'
    );
  END IF;

  UPDATE public.products
     SET default_sale_price=v_new
   WHERE id=v_product AND store_id=p_store_id;

  RETURN jsonb_build_object(
    'success',TRUE,'replayed',FALSE,'product_id',v_product,
    'previous_price',v_current,'default_sale_price',v_new
  );
END;
$process_product_price_update$;

-- ---------------------------------------------------------------------------
-- 6. CUSTOMER_DEBT and INVOICE domains in the customer payment path.
-- A debt difference alone is not a conflict. A conflict needs a declared base
-- state from the device and a committed change that makes the operation
-- invalid. Two correct independent payments still both apply.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_customer_payment_pre_accounting(
    p_store_id UUID,p_operation_id UUID,p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,extensions,public,pg_temp
AS $customer_payment_c3$
DECLARE
    v_user UUID; v_replay BOOLEAN; v_id UUID:=(p_payload->>'id')::UUID;
    v_customer UUID:=(p_payload->>'customer_id')::UUID; v_amount NUMERIC;
    v_method TEXT:=p_payload->>'payment_method'; v_debt NUMERIC(18,4); v_alloc NUMERIC(18,4):=0;
    v_row JSONB; v_invoice UUID; v_part NUMERIC(18,4); v_payment UUID;
    v_remaining NUMERIC(18,4); v_invoice_row RECORD;
    v_result JSONB; v_customer_json JSONB;
    v_invoice_json JSONB; v_invoice_status TEXT; v_invoice_remaining NUMERIC(18,4);
    v_expected NUMERIC(18,4); v_expected_debt NUMERIC(18,4);
BEGIN
    SELECT c.app_user_id,c.already_processed INTO v_user,v_replay FROM public._claim_business_operation(
        p_store_id,p_operation_id,'customer_payment',v_id,p_payload,'customers.payments') c;
    IF v_replay THEN
        v_result:=public._c3_conflict_result(p_store_id,p_operation_id);
        IF v_result IS NOT NULL THEN RETURN v_result; END IF;
        RETURN jsonb_build_object('success',TRUE,'replayed',TRUE,'payment_id',v_id);
    END IF;
    v_amount:=public._c3_parse_nonneg_amount(p_payload->>'amount','amount');
    IF v_amount<=0 THEN
        RAISE EXCEPTION 'Payment amount must be greater than zero' USING ERRCODE='22023';
    END IF;
    IF v_method IS NULL OR v_method NOT IN ('CASH','CARD','BANK_TRANSFER','MOBILE') THEN
        RAISE EXCEPTION 'Invalid payment method' USING ERRCODE='22023';
    END IF;
    IF NULLIF(btrim(COALESCE(p_payload->>'expected_customer_debt','')),'') IS NOT NULL THEN
        v_expected_debt:=public._c3_parse_nonneg_amount(
            p_payload->>'expected_customer_debt','expected_customer_debt');
    END IF;
    SELECT current_debt,to_jsonb(c) INTO v_debt,v_customer_json
      FROM public.customers c
     WHERE c.id=v_customer AND c.store_id=p_store_id AND c.is_active FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Customer does not belong to this store or is inactive'; END IF;
    IF v_amount>v_debt THEN
        -- The device declared a balance that covered this payment. A committed
        -- operation settled part of the debt first, so the payment is invalid.
        IF v_expected_debt IS NOT NULL AND v_expected_debt>=v_amount THEN
            RETURN public._record_sync_conflict(
                p_store_id,p_operation_id,'customers',v_customer,'CUSTOMER_DEBT',
                jsonb_build_object(
                    'id',v_customer,'store_id',p_store_id,'current_debt',v_expected_debt
                ),
                v_customer_json,'CUSTOMER_DEBT_CHANGED_BY_COMMITTED_OPERATION');
        END IF;
        RAISE EXCEPTION 'Payment exceeds outstanding customer debt';
    END IF;
    IF p_payload ? 'allocations' THEN
        IF jsonb_typeof(p_payload->'allocations')<>'array' THEN RAISE EXCEPTION 'allocations must be an array'; END IF;
        FOR v_row IN SELECT e.value FROM jsonb_array_elements(p_payload->'allocations') AS e(value) ORDER BY e.value->>'invoice_id' LOOP
            IF NULLIF(btrim(COALESCE(v_row->>'invoice_id','')),'') IS NULL THEN
                RAISE EXCEPTION 'Allocation invoice_id is required' USING ERRCODE='22023';
            END IF;
            v_invoice:=(v_row->>'invoice_id')::UUID;
            v_part:=public._c3_parse_nonneg_amount(v_row->>'amount','allocation amount');
            IF v_part<=0 THEN
                RAISE EXCEPTION 'Allocation amount must be greater than zero' USING ERRCODE='22023';
            END IF;
            v_expected:=NULL;
            IF NULLIF(btrim(COALESCE(v_row->>'expected_remaining_amount','')),'') IS NOT NULL THEN
                v_expected:=public._c3_parse_nonneg_amount(
                    v_row->>'expected_remaining_amount','expected_remaining_amount');
            END IF;
            SELECT i.status,i.remaining_amount,to_jsonb(i)
              INTO v_invoice_status,v_invoice_remaining,v_invoice_json
              FROM public.invoices i
             WHERE i.id=v_invoice AND i.store_id=p_store_id AND i.customer_id=v_customer
               AND i.type='SALE' FOR UPDATE;
            IF NOT FOUND THEN RAISE EXCEPTION 'Allocated invoice is not an open sale invoice for this customer'; END IF;
            IF NOT public.has_store_permission(p_store_id,'users.manage')
               AND NOT EXISTS (
                 SELECT 1 FROM public.invoices i
                  WHERE i.id=v_invoice AND i.store_id=p_store_id AND i.created_by=v_user
               ) THEN
                RAISE EXCEPTION 'Seller cannot allocate a customer payment to another seller''s invoice';
            END IF;
            IF v_invoice_status='CANCELLED' THEN
                -- C1 contract §3.2: the posted invoice was voided after the
                -- device read its state. The payment is not applied.
                IF v_expected IS NOT NULL THEN
                    RETURN public._record_sync_conflict(
                        p_store_id,p_operation_id,'invoices',v_invoice,'INVOICE',
                        jsonb_build_object(
                            'id',v_invoice,'store_id',p_store_id,
                            'status','OPEN','remaining_amount',v_expected
                        ),
                        v_invoice_json,'INVOICE_VOIDED_AFTER_BASE_STATE');
                END IF;
                RAISE EXCEPTION 'Allocated invoice is not an open sale invoice for this customer';
            END IF;
            IF v_part>v_invoice_remaining THEN
                IF v_expected IS NOT NULL AND v_expected>=v_part THEN
                    -- C1 contract §3.3 and acceptance test 7: a payment on an
                    -- invoice already settled, fully or partly, by a committed
                    -- operation is a CUSTOMER_DEBT conflict.
                    RETURN public._record_sync_conflict(
                        p_store_id,p_operation_id,'invoices',v_invoice,'CUSTOMER_DEBT',
                        jsonb_build_object(
                            'id',v_invoice,'store_id',p_store_id,
                            'status','OPEN','remaining_amount',v_expected
                        ),
                        v_invoice_json,'INVOICE_SETTLED_BY_ANOTHER_OPERATION');
                END IF;
                RAISE EXCEPTION 'Allocation exceeds invoice remaining amount';
            END IF;
            v_alloc:=v_alloc+v_part;
        END LOOP;
        IF v_alloc>v_amount THEN RAISE EXCEPTION 'Allocations exceed payment amount'; END IF;
    END IF;
    INSERT INTO public.customer_payments(id,customer_id,amount,payment_method,reference_no,notes,created_by)
    VALUES(v_id,v_customer,v_amount,v_method,p_payload->>'reference_no',p_payload->>'notes',v_user) RETURNING id INTO v_payment;
    IF p_payload ? 'allocations' THEN
        FOR v_row IN SELECT value FROM jsonb_array_elements(p_payload->'allocations') LOOP
            v_invoice:=(v_row->>'invoice_id')::UUID; v_part:=(v_row->>'amount')::NUMERIC;
            INSERT INTO public.payment_allocations(payment_id,invoice_id,allocated_amount) VALUES(v_payment,v_invoice,v_part);
            UPDATE public.invoices SET paid_amount=paid_amount+v_part,remaining_amount=remaining_amount-v_part,
                status=CASE WHEN remaining_amount-v_part=0 THEN 'PAID' ELSE 'PARTIAL' END WHERE id=v_invoice;
        END LOOP;
    END IF;

    -- Any unassigned part is automatically allocated to the oldest outstanding
    -- sale invoices. This keeps customer debt and invoice balances reconcilable.
    v_remaining := v_amount-v_alloc;
    FOR v_invoice_row IN
        SELECT i.id,i.remaining_amount FROM public.invoices i
         WHERE i.store_id=p_store_id AND i.customer_id=v_customer AND i.type='SALE'
           AND i.status IN ('OPEN','PARTIAL') AND i.remaining_amount>0
           AND (public.has_store_permission(p_store_id,'users.manage') OR i.created_by=v_user)
           AND NOT EXISTS (SELECT 1 FROM public.payment_allocations pa
                            WHERE pa.payment_id=v_payment AND pa.invoice_id=i.id)
         ORDER BY i.invoice_date,i.id FOR UPDATE OF i
    LOOP
        EXIT WHEN v_remaining<=0;
        v_part := LEAST(v_remaining,v_invoice_row.remaining_amount);
        INSERT INTO public.payment_allocations(payment_id,invoice_id,allocated_amount)
        VALUES(v_payment,v_invoice_row.id,v_part);
        UPDATE public.invoices SET paid_amount=paid_amount+v_part,remaining_amount=remaining_amount-v_part,
            status=CASE WHEN remaining_amount-v_part=0 THEN 'PAID' ELSE 'PARTIAL' END
         WHERE id=v_invoice_row.id;
        v_remaining := v_remaining-v_part;
    END LOOP;
    IF v_remaining>0 THEN
        RAISE EXCEPTION 'Payment cannot be fully allocated to outstanding sale invoices';
    END IF;
    UPDATE public.customers SET current_debt=current_debt-v_amount WHERE id=v_customer;
    INSERT INTO public.customer_ledgers(customer_id,type,amount,balance,reference_id,description,created_by)
    VALUES(v_customer,'PAYMENT',-v_amount,v_debt-v_amount,v_payment,'Customer payment',v_user);
    RETURN jsonb_build_object('success',TRUE,'replayed',FALSE,'payment_id',v_payment,'amount',v_amount,
        'allocated',v_amount,'unallocated',0,'remaining_debt',v_debt-v_amount);
END;
$customer_payment_c3$;

-- The accounting wrapper must pass a conflict result through unchanged. Posting
-- a journal entry for a rejected operation would be a false success.
CREATE OR REPLACE FUNCTION public.process_customer_payment(
 p_store_id UUID,p_operation_id UUID,p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,extensions,public,pg_temp
AS $customer_payment_accounting_c3$
DECLARE
 v_result JSONB; v_id UUID:=(p_payload->>'id')::UUID; v_user UUID;
 v_amount NUMERIC(18,4); v_method TEXT; v_tender TEXT; v_lines JSONB;
BEGIN
 v_result:=public.process_customer_payment_pre_accounting(p_store_id,p_operation_id,p_payload);
 IF v_result ? 'conflict' THEN RETURN v_result; END IF;
 IF COALESCE((v_result->>'replayed')::BOOLEAN,FALSE) THEN RETURN v_result; END IF;
 SELECT cp.created_by,cp.amount,cp.payment_method INTO v_user,v_amount,v_method
   FROM public.customer_payments cp JOIN public.customers c ON c.id=cp.customer_id
  WHERE cp.id=v_id AND c.store_id=p_store_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Customer payment missing after successful RPC'; END IF;
 v_tender:=CASE v_method WHEN 'CASH' THEN '1000' WHEN 'CARD' THEN '1110'
   WHEN 'BANK_TRANSFER' THEN '1100' ELSE '1120' END;
 v_lines:=jsonb_build_array(
   jsonb_build_object('account_code',v_tender,'entry_type','DEBIT','amount',v_amount,'description','Customer payment received'),
   jsonb_build_object('account_code','1300','entry_type','CREDIT','amount',v_amount,'description','Customer receivable settled')
 );
 PERFORM public._post_journal_entry(p_store_id,'PAYMENT',v_id,'Customer payment '||v_id::TEXT,v_user,v_lines);
 RETURN v_result;
END;
$customer_payment_accounting_c3$;

-- ---------------------------------------------------------------------------
-- 7. SUPPLIER_DEBT domain in the supplier payment path.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_supplier_payment_pre_accounting(
    p_store_id UUID,p_operation_id UUID,p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,extensions,public,pg_temp
AS $supplier_payment_c3$
DECLARE
    v_user UUID; v_replay BOOLEAN; v_id UUID:=(p_payload->>'id')::UUID;
    v_supplier UUID:=(p_payload->>'supplier_id')::UUID; v_amount NUMERIC;
    v_method TEXT:=p_payload->>'payment_method'; v_debt NUMERIC(18,4); v_payment UUID;
    v_result JSONB; v_supplier_json JSONB; v_expected NUMERIC(18,4);
BEGIN
    SELECT c.app_user_id,c.already_processed INTO v_user,v_replay FROM public._claim_business_operation(
        p_store_id,p_operation_id,'supplier_payment',v_id,p_payload,'suppliers.payments') c;
    IF v_replay THEN
        v_result:=public._c3_conflict_result(p_store_id,p_operation_id);
        IF v_result IS NOT NULL THEN RETURN v_result; END IF;
        RETURN jsonb_build_object('success',TRUE,'replayed',TRUE,'payment_id',v_id);
    END IF;
    v_amount:=public._c3_parse_nonneg_amount(p_payload->>'amount','amount');
    IF v_amount<=0 THEN
        RAISE EXCEPTION 'Payment amount must be greater than zero' USING ERRCODE='22023';
    END IF;
    IF v_method IS NULL OR v_method NOT IN ('CASH','CARD','BANK_TRANSFER','MOBILE') THEN
        RAISE EXCEPTION 'Invalid payment method' USING ERRCODE='22023';
    END IF;
    IF NULLIF(btrim(COALESCE(p_payload->>'expected_supplier_debt','')),'') IS NOT NULL THEN
        v_expected:=public._c3_parse_nonneg_amount(
            p_payload->>'expected_supplier_debt','expected_supplier_debt');
    END IF;
    SELECT current_debt,to_jsonb(s) INTO v_debt,v_supplier_json
      FROM public.suppliers s
     WHERE s.id=v_supplier AND s.store_id=p_store_id AND s.is_active FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Supplier does not belong to this store or is inactive'; END IF;
    IF v_amount>v_debt THEN
        IF v_expected IS NOT NULL AND v_expected>=v_amount THEN
            RETURN public._record_sync_conflict(
                p_store_id,p_operation_id,'suppliers',v_supplier,'SUPPLIER_DEBT',
                jsonb_build_object(
                    'id',v_supplier,'store_id',p_store_id,'current_debt',v_expected
                ),
                v_supplier_json,'SUPPLIER_DEBT_CHANGED_BY_COMMITTED_OPERATION');
        END IF;
        RAISE EXCEPTION 'Payment exceeds outstanding supplier debt';
    END IF;
    INSERT INTO public.supplier_payments(id,supplier_id,amount,payment_method,reference_no,notes,created_by)
    VALUES(v_id,v_supplier,v_amount,v_method,p_payload->>'reference_no',p_payload->>'notes',v_user) RETURNING id INTO v_payment;
    UPDATE public.suppliers SET current_debt=current_debt-v_amount WHERE id=v_supplier;
    INSERT INTO public.supplier_ledger(supplier_id,type,amount,balance,reference_id,description,created_by)
    VALUES(v_supplier,'PAYMENT',-v_amount,v_debt-v_amount,v_payment,'Supplier payment',v_user);
    RETURN jsonb_build_object('success',TRUE,'replayed',FALSE,'payment_id',v_payment,'amount',v_amount,
        'remaining_debt',v_debt-v_amount);
END;
$supplier_payment_c3$;

CREATE OR REPLACE FUNCTION public.process_supplier_payment(
 p_store_id UUID,p_operation_id UUID,p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,extensions,public,pg_temp
AS $supplier_payment_accounting_c3$
DECLARE
 v_result JSONB; v_id UUID:=(p_payload->>'id')::UUID; v_user UUID;
 v_amount NUMERIC(18,4); v_method TEXT; v_tender TEXT; v_lines JSONB;
BEGIN
 v_result:=public.process_supplier_payment_pre_accounting(p_store_id,p_operation_id,p_payload);
 IF v_result ? 'conflict' THEN RETURN v_result; END IF;
 IF COALESCE((v_result->>'replayed')::BOOLEAN,FALSE) THEN RETURN v_result; END IF;
 SELECT sp.created_by,sp.amount,sp.payment_method INTO v_user,v_amount,v_method
   FROM public.supplier_payments sp JOIN public.suppliers s ON s.id=sp.supplier_id
  WHERE sp.id=v_id AND s.store_id=p_store_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Supplier payment missing after successful RPC'; END IF;
 v_tender:=CASE v_method WHEN 'CASH' THEN '1000' WHEN 'CARD' THEN '1110'
   WHEN 'BANK_TRANSFER' THEN '1100' ELSE '1120' END;
 v_lines:=jsonb_build_array(
   jsonb_build_object('account_code','2000','entry_type','DEBIT','amount',v_amount,'description','Supplier payable settled'),
   jsonb_build_object('account_code',v_tender,'entry_type','CREDIT','amount',v_amount,'description','Supplier payment')
 );
 PERFORM public._post_journal_entry(p_store_id,'PAYMENT',v_id,'Supplier payment '||v_id::TEXT,v_user,v_lines);
 RETURN v_result;
END;
$supplier_payment_accounting_c3$;

-- ---------------------------------------------------------------------------
-- 8. INVENTORY domain in the sale path.
-- A conflict exists only when the device declared the unreserved balance it saw,
-- that balance covered the requested quantity, and the current balance no longer
-- covers it. The rejected sale is not inserted, and its stock is not touched.
-- Without a declared base balance the current business behavior is unchanged:
-- an authorized negative sale applies, and an unauthorized one is rejected.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_sale_invoice_pre_accounting(
    p_store_id UUID, p_operation_id UUID, p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, extensions, public, pg_temp
AS $sale_pre_accounting_c3$
DECLARE
    v_user UUID; v_replay BOOLEAN;
    v_invoice_id UUID := (p_payload->>'id')::UUID;
    v_customer_id UUID := NULLIF(p_payload->>'customer_id','')::UUID;
    v_location TEXT := COALESCE(NULLIF(p_payload->>'location_id',''), 'main');
    v_invoice_no TEXT := NULLIF(btrim(p_payload->>'invoice_number'), '');
    v_date TIMESTAMPTZ := COALESCE(NULLIF(p_payload->>'invoice_date','')::TIMESTAMPTZ, NOW());
    v_paid NUMERIC(18,4) := 0;
    v_subtotal NUMERIC(18,4) := 0; v_discount NUMERIC(18,4) := 0;
    v_tax NUMERIC(18,4) := 0; v_total NUMERIC(18,4) := 0;
    v_due NUMERIC(18,4); v_customer_debt NUMERIC(18,4);
    v_item JSONB; v_product UUID; v_item_id UUID; v_qty NUMERIC(18,4);
    v_unit TEXT; v_price NUMERIC(18,4); v_discount_line NUMERIC(18,4);
    v_tax_rate NUMERIC(5,2); v_tax_line NUMERIC(18,4); v_line_total NUMERIC(18,4);
    v_factor NUMERIC(18,6); v_base_qty NUMERIC(18,4); v_cost NUMERIC(18,4);
    v_stock_id UUID; v_payment_id UUID; v_method TEXT;
    v_available NUMERIC(18,4); v_shortage NUMERIC(18,4);
    v_reason TEXT; v_device_id UUID; v_device_token TEXT;
    v_result JSONB; v_expected NUMERIC(18,4); v_available_now NUMERIC(18,4);
    v_stock_json JSONB;
    v_group RECORD; v_total_base_qty NUMERIC(18,4);
BEGIN
    IF COALESCE(jsonb_typeof(p_payload->'items'),'') <> 'array' THEN
        RAISE EXCEPTION 'Sale items must be a JSON array';
    END IF;
    IF jsonb_array_length(p_payload->'items') = 0 THEN
        RAISE EXCEPTION 'Sale must contain at least one item';
    END IF;
    SELECT c.app_user_id, c.already_processed INTO v_user, v_replay
      FROM public._claim_business_operation(p_store_id, p_operation_id, 'sale_invoice', v_invoice_id,
                                            p_payload - 'device_token', 'sales.write') c;
    IF v_replay THEN
        v_result:=public._c3_conflict_result(p_store_id,p_operation_id);
        IF v_result IS NOT NULL THEN RETURN v_result; END IF;
        RETURN jsonb_build_object('success', TRUE, 'replayed', TRUE, 'invoice_id', v_invoice_id);
    END IF;
    v_location := public.resolve_store_location_id(p_store_id,v_location);
    IF v_invoice_no IS NULL THEN RAISE EXCEPTION 'invoice_number is required'; END IF;
    IF NULLIF(btrim(COALESCE(p_payload->>'paid_amount','')),'') IS NOT NULL THEN
        v_paid := public._c3_parse_nonneg_amount(p_payload->>'paid_amount','paid_amount');
    END IF;
    IF v_customer_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM public.customers c WHERE c.id=v_customer_id AND c.store_id=p_store_id AND c.is_active
    ) THEN RAISE EXCEPTION 'Customer does not belong to this store or is inactive'; END IF;

    -- Validate every line before any lock or conflict decision. Quantities,
    -- prices, discounts and base values follow the 18,4 columns; invalid values
    -- are rejected with an explicit SQLSTATE.
    FOR v_item IN SELECT e.value FROM jsonb_array_elements(p_payload->'items') AS e(value) ORDER BY e.value->>'product_id' LOOP
        IF NULLIF(btrim(COALESCE(v_item->>'product_id','')),'') IS NULL THEN
            RAISE EXCEPTION 'A product is required on every sale line' USING ERRCODE='22023';
        END IF;
        v_product := (v_item->>'product_id')::UUID;
        v_qty := public._c3_parse_nonneg_amount(v_item->>'quantity','quantity');
        v_price := public._c3_parse_nonneg_amount(v_item->>'unit_price','unit_price');
        v_discount_line := 0;
        IF NULLIF(btrim(COALESCE(v_item->>'discount_amount','')),'') IS NOT NULL THEN
            v_discount_line := public._c3_parse_nonneg_amount(v_item->>'discount_amount','discount_amount');
        END IF;
        IF NULLIF(btrim(COALESCE(v_item->>'expected_available_quantity','')),'') IS NOT NULL THEN
            PERFORM public._c3_parse_nonneg_amount(v_item->>'expected_available_quantity','expected_available_quantity');
        END IF;
        v_unit := v_item->>'unit_id';
        IF v_qty <= 0 THEN
            RAISE EXCEPTION 'Sale line quantity must be greater than zero' USING ERRCODE='22023';
        END IF;
        IF NOT EXISTS (SELECT 1 FROM public.products p WHERE p.id=v_product AND p.store_id=p_store_id AND p.is_active AND p.deleted_at IS NULL) THEN
            RAISE EXCEPTION 'Product % is not active in this store', v_product;
        END IF;
        SELECT CASE WHEN v_unit=p.primary_unit_id THEN 1 ELSE pu.conversion_factor END
          INTO v_factor FROM public.products p LEFT JOIN public.product_units pu
            ON pu.product_id=p.id AND pu.unit_id=v_unit WHERE p.id=v_product AND p.store_id=p_store_id;
        IF v_factor IS NULL OR v_factor <= 0 THEN RAISE EXCEPTION 'Unit % is not configured for product %', v_unit, v_product; END IF;
        v_line_total := v_qty*v_price-v_discount_line;
        IF v_line_total < 0 THEN RAISE EXCEPTION 'Line discount exceeds line gross amount'; END IF;
        v_subtotal := v_subtotal + v_qty*v_price;
        v_discount := v_discount + v_discount_line;
    END LOOP;

    -- Repeated lines of one product must declare one consistent base balance.
    FOR v_group IN
        SELECT e.value->>'product_id' AS product_id,
               COUNT(*) AS line_count,
               COUNT(NULLIF(btrim(COALESCE(e.value->>'expected_available_quantity','')),'')) AS expected_count,
               MIN(NULLIF(btrim(COALESCE(e.value->>'expected_available_quantity','')),'')::NUMERIC) AS min_expected,
               MAX(NULLIF(btrim(COALESCE(e.value->>'expected_available_quantity','')),'')::NUMERIC) AS max_expected
          FROM jsonb_array_elements(p_payload->'items') AS e(value)
         GROUP BY e.value->>'product_id'
    LOOP
        IF v_group.expected_count > 0
           AND (v_group.expected_count <> v_group.line_count
                OR v_group.min_expected IS DISTINCT FROM v_group.max_expected) THEN
            RAISE EXCEPTION 'expected_available_quantity must be declared once and consistently for product %',
                v_group.product_id USING ERRCODE='22023';
        END IF;
    END LOOP;

    -- Conflict detection. This runs before the invoice row exists, so a rejected
    -- sale leaves no commercial write behind. Base quantities are summed per
    -- product, and stock rows are locked in product order, the same order the
    -- commercial loop below uses. The current balance is read from the locked
    -- database row; the expected balance is only the base of the comparison.
    FOR v_group IN
        SELECT e.value->>'product_id' AS product_id,
               SUM(
                 public._c3_parse_nonneg_amount(e.value->>'quantity','quantity') *
                 CASE WHEN (e.value->>'unit_id')=p.primary_unit_id THEN 1 ELSE pu.conversion_factor END
               )::NUMERIC(18,4) AS base_quantity,
               MIN(NULLIF(btrim(COALESCE(e.value->>'expected_available_quantity','')),'')::NUMERIC)::NUMERIC(18,4) AS expected_available
          FROM jsonb_array_elements(p_payload->'items') AS e(value)
          JOIN public.products p ON p.id=(e.value->>'product_id')::UUID AND p.store_id=p_store_id
          LEFT JOIN public.product_units pu ON pu.product_id=p.id AND pu.unit_id=e.value->>'unit_id'
         GROUP BY e.value->>'product_id'
         ORDER BY e.value->>'product_id'
    LOOP
        CONTINUE WHEN v_group.expected_available IS NULL;
        v_product := v_group.product_id::UUID;
        v_total_base_qty := v_group.base_quantity;
        -- Project the allowlisted stock columns. stock.store_id is not part of
        -- the approved stock snapshot, so it is not copied.
        SELECT jsonb_build_object(
                   'id',s.id,'product_id',s.product_id,'location_id',s.location_id,
                   'quantity',s.quantity,'reserved_quantity',s.reserved_quantity,
                   'available_quantity',s.available_quantity,'last_updated',s.last_updated
               )
          INTO v_stock_json
          FROM public.stock s
         WHERE s.product_id=v_product AND s.location_id=v_location
         FOR UPDATE;
        CONTINUE WHEN v_stock_json IS NULL;
        v_stock_id := (v_stock_json->>'id')::UUID;
        v_available_now := COALESCE(
            (v_stock_json->>'available_quantity')::NUMERIC,
            (v_stock_json->>'quantity')::NUMERIC - (v_stock_json->>'reserved_quantity')::NUMERIC);
        IF v_available_now < v_total_base_qty AND v_group.expected_available >= v_total_base_qty THEN
            RETURN public._record_sync_conflict(
                p_store_id, p_operation_id, 'stock', v_stock_id, 'INVENTORY',
                jsonb_build_object(
                    'id', v_stock_id,
                    'product_id', v_product,
                    'location_id', v_location,
                    'available_quantity', v_group.expected_available
                ),
                v_stock_json,
                'INVENTORY_SHORTFALL_AFTER_COMMITTED_MOVEMENT');
        END IF;
    END LOOP;

    v_total := v_subtotal-v_discount+v_tax;
    IF v_paid > v_total THEN RAISE EXCEPTION 'Paid amount exceeds invoice total'; END IF;
    v_due := v_total-v_paid;
    IF v_due > 0 AND v_customer_id IS NULL THEN RAISE EXCEPTION 'Credit sale requires a customer'; END IF;

    INSERT INTO public.invoices(id,store_id,invoice_number,type,customer_id,invoice_date,due_date,
        subtotal,discount_total,tax_total,total_amount,paid_amount,remaining_amount,payment_method,
        notes,created_by,status)
    VALUES(v_invoice_id,p_store_id,v_invoice_no,'SALE',v_customer_id,v_date,
        NULLIF(p_payload->>'due_date','')::TIMESTAMPTZ,v_subtotal,v_discount,v_tax,v_total,0,v_total,
        NULLIF(p_payload->>'payment_method',''),p_payload->>'notes',v_user,'OPEN');

    FOR v_item IN SELECT e.value FROM jsonb_array_elements(p_payload->'items') AS e(value) ORDER BY e.value->>'product_id' LOOP
        v_product := (v_item->>'product_id')::UUID; v_qty := (v_item->>'quantity')::NUMERIC;
        v_unit := v_item->>'unit_id'; v_price := (v_item->>'unit_price')::NUMERIC;
        v_discount_line := COALESCE(NULLIF(v_item->>'discount_amount','')::NUMERIC,0);
        -- D-029: TVA is deferred in v1. Keep tax columns, but never calculate tax.
        v_tax_rate := 0;
        SELECT CASE WHEN v_unit=p.primary_unit_id THEN 1 ELSE pu.conversion_factor END, p.cost_price, p.primary_unit_id
          INTO v_factor,v_cost,v_method FROM public.products p LEFT JOIN public.product_units pu
            ON pu.product_id=p.id AND pu.unit_id=v_unit WHERE p.id=v_product AND p.store_id=p_store_id;
        v_base_qty := v_qty*v_factor;
        v_line_total := v_qty*v_price-v_discount_line;
        v_tax_line := 0;
        v_item_id := COALESCE(NULLIF(v_item->>'id','')::UUID,gen_random_uuid());

        INSERT INTO public.invoice_items(id,invoice_id,product_id,quantity,quantity_unit_id,unit_price,
            cost_per_unit,discount_amount,tax_rate,tax_amount,line_total,batch_number,expiry_date)
        VALUES(v_item_id,v_invoice_id,v_product,v_qty,v_unit,v_price,v_cost,v_discount_line,
            v_tax_rate,v_tax_line,v_line_total+v_tax_line,v_item->>'batch_number',
            NULLIF(v_item->>'expiry_date','')::TIMESTAMPTZ);

        INSERT INTO public.stock(product_id,location_id,quantity,reserved_quantity)
        VALUES(v_product,v_location,0,0) ON CONFLICT(product_id,location_id) DO NOTHING;
        SELECT s.id INTO v_stock_id FROM public.stock s WHERE s.product_id=v_product AND s.location_id=v_location FOR UPDATE;
        SELECT quantity-reserved_quantity INTO v_available
          FROM public.stock WHERE id=v_stock_id FOR UPDATE;
        v_shortage := GREATEST(v_base_qty-v_available,0);

        IF v_shortage>0 THEN
            IF (SELECT reserved_quantity FROM public.stock WHERE id=v_stock_id)>0 THEN
                RAISE EXCEPTION 'Negative stock cannot consume reserved inventory'
                    USING ERRCODE='23514';
            END IF;
            IF NOT public.has_store_permission(p_store_id,'inventory.allow_negative') THEN
                RAISE EXCEPTION 'Insufficient available stock; inventory.allow_negative is required'
                    USING ERRCODE='42501';
            END IF;
            v_reason := NULLIF(BTRIM(p_payload->>'reason'),'');
            IF v_reason IS NULL THEN
                RAISE EXCEPTION 'A reason is required for negative-stock authorization'
                    USING ERRCODE='23514';
            END IF;
            v_device_id := COALESCE(
                NULLIF(current_setting('atack.business_device_id',TRUE),'')::UUID,
                NULLIF(BTRIM(p_payload->>'device_id'),'')::UUID
            );
            v_device_token := COALESCE(
                NULLIF(current_setting('atack.business_device_token',TRUE),''),
                NULLIF(p_payload->>'device_token','')
            );
            IF v_device_id IS NULL OR v_device_token IS NULL THEN
                RAISE EXCEPTION 'A registered device credential is required for negative stock'
                    USING ERRCODE='42501';
            END IF;
            PERFORM public.assert_sync_device_credential(
                p_store_id,v_device_id::TEXT,v_device_token
            );
        END IF;

        UPDATE public.stock SET quantity=quantity-v_base_qty WHERE id=v_stock_id;
        INSERT INTO public.stock_movements(product_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
            reference_id,reference_type,batch_number,expiry_date,reason,user_id,
            operation_id,device_id,shortage_quantity,negative_stock_authorized)
        VALUES(v_product,v_location,'OUT',v_base_qty,v_method,v_cost,v_base_qty*v_cost,
            v_invoice_id,'invoice',v_item->>'batch_number',NULLIF(v_item->>'expiry_date','')::TIMESTAMPTZ,
            CASE WHEN v_shortage>0 THEN 'Negative stock sale: '||v_reason
                 ELSE 'Sale invoice '||v_invoice_no END,
            v_user,p_operation_id,CASE WHEN v_shortage>0 THEN v_device_id ELSE NULL END,
            v_shortage,(v_shortage>0));

        IF v_shortage>0 THEN
            INSERT INTO public.audit_logs(store_id,user_id,entity_type,entity_id,action,new_values_json)
            VALUES(p_store_id,v_user,'STOCK',v_stock_id,'UPDATE',
                jsonb_build_object(
                    'event','NEGATIVE_STOCK_SALE','invoice_id',v_invoice_id,
                    'product_id',v_product,'location_id',v_location,
                    'available_before_sale',v_available,
                    'sold_quantity',v_base_qty,'shortage_quantity',v_shortage,
                    'new_quantity',v_available-v_base_qty,'reason',v_reason,
                    'permission','inventory.allow_negative','operation_id',p_operation_id,
                    'device_id',v_device_id
                ));
        END IF;
    END LOOP;

    IF v_customer_id IS NOT NULL THEN
        SELECT current_debt INTO v_customer_debt FROM public.customers WHERE id=v_customer_id FOR UPDATE;
        INSERT INTO public.customer_ledgers(customer_id,type,amount,balance,reference_id,description,created_by)
        VALUES(v_customer_id,'SALE',v_total,v_customer_debt+v_total,v_invoice_id,'Sale invoice '||v_invoice_no,v_user);
        UPDATE public.customers SET current_debt=current_debt+v_due,total_sales=total_sales+v_total WHERE id=v_customer_id;
        IF v_paid > 0 THEN
            v_method := COALESCE(NULLIF(p_payload->>'payment_method',''),'CASH');
            INSERT INTO public.customer_payments(customer_id,amount,payment_method,notes,created_by)
            VALUES(v_customer_id,v_paid,v_method,'Payment on sale invoice '||v_invoice_no,v_user)
            RETURNING id INTO v_payment_id;
            INSERT INTO public.payment_allocations(payment_id,invoice_id,allocated_amount)
            VALUES(v_payment_id,v_invoice_id,v_paid);
            UPDATE public.invoices SET paid_amount=v_paid,remaining_amount=v_due,
                status=CASE WHEN v_due=0 THEN 'PAID' ELSE 'PARTIAL' END WHERE id=v_invoice_id;
            INSERT INTO public.customer_ledgers(customer_id,type,amount,balance,reference_id,description,created_by)
            VALUES(v_customer_id,'PAYMENT',-v_paid,v_customer_debt+v_total-v_paid,v_payment_id,'Payment on sale invoice '||v_invoice_no,v_user);
        END IF;
    ELSE
        UPDATE public.invoices SET paid_amount=v_paid,remaining_amount=v_due,
            status=CASE WHEN v_due=0 THEN 'PAID' WHEN v_paid>0 THEN 'PARTIAL' ELSE 'OPEN' END
         WHERE id=v_invoice_id;
    END IF;
    RETURN jsonb_build_object('success',TRUE,'replayed',FALSE,'invoice_id',v_invoice_id,
        'subtotal',v_subtotal,'discount',v_discount,'tax',v_tax,'total',v_total,'paid',v_paid,'remaining',v_due);
END;
$sale_pre_accounting_c3$;

CREATE OR REPLACE FUNCTION public.process_sale_invoice(
 p_store_id UUID,p_operation_id UUID,p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,extensions,public,pg_temp
AS $sale_accounting_c3$
DECLARE
 v_result JSONB; v_invoice UUID:=(p_payload->>'id')::UUID;
 v_user UUID; v_customer UUID; v_total NUMERIC(18,4); v_paid NUMERIC(18,4);
 v_due NUMERIC(18,4); v_method TEXT; v_cogs NUMERIC(18,4);
 v_lines JSONB:='[]'::JSONB; v_tender TEXT;
BEGIN
 v_result:=public.process_sale_invoice_pre_accounting(p_store_id,p_operation_id,p_payload);
 IF v_result ? 'conflict' THEN RETURN v_result; END IF;
 IF COALESCE((v_result->>'replayed')::BOOLEAN,FALSE) THEN RETURN v_result; END IF;
 SELECT created_by,customer_id,total_amount,paid_amount,remaining_amount,
        COALESCE(payment_method,'CASH')
   INTO v_user,v_customer,v_total,v_paid,v_due,v_method
   FROM public.invoices WHERE id=v_invoice AND store_id=p_store_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Sale invoice missing after successful RPC'; END IF;
 v_tender:=CASE v_method WHEN 'CASH' THEN '1000' WHEN 'CARD' THEN '1110'
   WHEN 'BANK_TRANSFER' THEN '1100' ELSE '1120' END;
 IF v_due>0 THEN
   v_lines:=v_lines||jsonb_build_array(jsonb_build_object('account_code','1300','entry_type','DEBIT','amount',v_due,'description','Sale receivable'));
 END IF;
 IF v_paid>0 THEN
   v_lines:=v_lines||jsonb_build_array(jsonb_build_object('account_code',v_tender,'entry_type','DEBIT','amount',v_paid,'description','Sale settlement'));
 END IF;
 IF v_total>0 THEN
   v_lines:=v_lines||jsonb_build_array(jsonb_build_object('account_code','4000','entry_type','CREDIT','amount',v_total,'description','Sales revenue'));
 END IF;
 SELECT COALESCE(SUM(total_value),0) INTO v_cogs
   FROM public.stock_movements
  WHERE reference_id=v_invoice AND reference_type='invoice' AND type='OUT';
 IF v_cogs>0 THEN
   v_lines:=v_lines||jsonb_build_array(
     jsonb_build_object('account_code','5000','entry_type','DEBIT','amount',v_cogs,'description','Cost of goods sold'),
     jsonb_build_object('account_code','1200','entry_type','CREDIT','amount',v_cogs,'description','Inventory issued')
   );
 END IF;
 IF jsonb_array_length(v_lines)>=2 THEN
   PERFORM public._post_journal_entry(p_store_id,'SALE',v_invoice,'Sale invoice '||v_invoice::TEXT,v_user,v_lines,
     (SELECT invoice_date FROM public.invoices WHERE id=v_invoice));
 END IF;
 RETURN v_result;
END;
$sale_accounting_c3$;

-- ---------------------------------------------------------------------------
-- 8b. Device-bound overloads for the money RPCs.
-- The 3-parameter versions stay internal. These wrappers verify the registered
-- device credential, expose the verified device through session variables for
-- the C3 conflict recorder, call the internal function, and restore the previous
-- session values so one operation cannot leak a device identity into the next.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_customer_payment(
    p_store_id UUID,
    p_operation_id UUID,
    p_payload JSONB,
    p_device_id UUID,
    p_device_token TEXT
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, extensions, public, pg_temp
AS $customer_payment_with_device_c3$
DECLARE
    v_result JSONB;
    v_previous_device_id TEXT;
    v_previous_device_token TEXT;
BEGIN
    PERFORM public.assert_sync_device_credential(
        p_store_id, p_device_id::TEXT, p_device_token
    );
    v_previous_device_id := current_setting('atack.business_device_id', TRUE);
    v_previous_device_token := current_setting('atack.business_device_token', TRUE);
    PERFORM set_config('atack.business_device_id', p_device_id::TEXT, TRUE);
    PERFORM set_config('atack.business_device_token', p_device_token, TRUE);
    v_result := public.process_customer_payment(p_store_id, p_operation_id, p_payload);
    PERFORM set_config('atack.business_device_id', COALESCE(v_previous_device_id, ''), TRUE);
    PERFORM set_config('atack.business_device_token', COALESCE(v_previous_device_token, ''), TRUE);
    RETURN v_result;
END;
$customer_payment_with_device_c3$;

CREATE OR REPLACE FUNCTION public.process_supplier_payment(
    p_store_id UUID,
    p_operation_id UUID,
    p_payload JSONB,
    p_device_id UUID,
    p_device_token TEXT
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, extensions, public, pg_temp
AS $supplier_payment_with_device_c3$
DECLARE
    v_result JSONB;
    v_previous_device_id TEXT;
    v_previous_device_token TEXT;
BEGIN
    PERFORM public.assert_sync_device_credential(
        p_store_id, p_device_id::TEXT, p_device_token
    );
    v_previous_device_id := current_setting('atack.business_device_id', TRUE);
    v_previous_device_token := current_setting('atack.business_device_token', TRUE);
    PERFORM set_config('atack.business_device_id', p_device_id::TEXT, TRUE);
    PERFORM set_config('atack.business_device_token', p_device_token, TRUE);
    v_result := public.process_supplier_payment(p_store_id, p_operation_id, p_payload);
    PERFORM set_config('atack.business_device_id', COALESCE(v_previous_device_id, ''), TRUE);
    PERFORM set_config('atack.business_device_token', COALESCE(v_previous_device_token, ''), TRUE);
    RETURN v_result;
END;
$supplier_payment_with_device_c3$;

CREATE OR REPLACE FUNCTION public.process_product_price_update(
    p_store_id UUID,
    p_operation_id UUID,
    p_payload JSONB,
    p_device_id UUID,
    p_device_token TEXT
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, extensions, public, pg_temp
AS $product_price_with_device_c3$
DECLARE
    v_result JSONB;
    v_previous_device_id TEXT;
    v_previous_device_token TEXT;
BEGIN
    PERFORM public.assert_sync_device_credential(
        p_store_id, p_device_id::TEXT, p_device_token
    );
    v_previous_device_id := current_setting('atack.business_device_id', TRUE);
    v_previous_device_token := current_setting('atack.business_device_token', TRUE);
    PERFORM set_config('atack.business_device_id', p_device_id::TEXT, TRUE);
    PERFORM set_config('atack.business_device_token', p_device_token, TRUE);
    v_result := public.process_product_price_update(p_store_id, p_operation_id, p_payload);
    PERFORM set_config('atack.business_device_id', COALESCE(v_previous_device_id, ''), TRUE);
    PERFORM set_config('atack.business_device_token', COALESCE(v_previous_device_token, ''), TRUE);
    RETURN v_result;
END;
$product_price_with_device_c3$;

-- ---------------------------------------------------------------------------
-- 9. Privileges: the new helpers stay internal. Authenticated clients may
-- execute only the device-bound overloads; the tokenless money and price
-- overloads stay callable by the internal wrappers and the migration owner.
-- ---------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.process_sale_invoice_pre_accounting(UUID,UUID,JSONB)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.process_customer_payment_pre_accounting(UUID,UUID,JSONB)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.process_supplier_payment_pre_accounting(UUID,UUID,JSONB)
  FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.process_sale_invoice(UUID,UUID,JSONB)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.process_customer_payment(UUID,UUID,JSONB)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.process_supplier_payment(UUID,UUID,JSONB)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.process_product_price_update(UUID,UUID,JSONB)
  FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.process_customer_payment(UUID,UUID,JSONB,UUID,TEXT)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.process_supplier_payment(UUID,UUID,JSONB,UUID,TEXT)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.process_product_price_update(UUID,UUID,JSONB,UUID,TEXT)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.process_customer_payment(UUID,UUID,JSONB,UUID,TEXT)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.process_supplier_payment(UUID,UUID,JSONB,UUID,TEXT)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.process_product_price_update(UUID,UUID,JSONB,UUID,TEXT)
  TO authenticated;

-- ---------------------------------------------------------------------------
-- 10. Postconditions.
-- ---------------------------------------------------------------------------
DO $c3_postconditions$
BEGIN
  IF has_function_privilege('authenticated',
       'public._record_sync_conflict(uuid,uuid,text,uuid,text,jsonb,jsonb,text,uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'C3 postcondition failed: authenticated can execute the conflict recorder';
  END IF;
  IF has_function_privilege('authenticated',
       'public._c3_conflict_result(uuid,uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'C3 postcondition failed: authenticated can execute the conflict lookup';
  END IF;
  IF has_function_privilege('authenticated',
       'public.process_customer_payment(uuid,uuid,jsonb)','EXECUTE')
     OR has_function_privilege('authenticated',
       'public.process_supplier_payment(uuid,uuid,jsonb)','EXECUTE')
     OR has_function_privilege('authenticated',
       'public.process_product_price_update(uuid,uuid,jsonb)','EXECUTE') THEN
    RAISE EXCEPTION 'C3 postcondition failed: authenticated can execute a tokenless money RPC';
  END IF;
  IF NOT has_function_privilege('authenticated',
       'public.process_customer_payment(uuid,uuid,jsonb,uuid,text)','EXECUTE')
     OR NOT has_function_privilege('authenticated',
       'public.process_supplier_payment(uuid,uuid,jsonb,uuid,text)','EXECUTE')
     OR NOT has_function_privilege('authenticated',
       'public.process_product_price_update(uuid,uuid,jsonb,uuid,text)','EXECUTE') THEN
    RAISE EXCEPTION 'C3 postcondition failed: authenticated lost a device-bound money RPC grant';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public'
       AND p.proname IN ('_record_sync_conflict','_c3_conflict_result','_c3_verified_device_id')
       AND p.proconfig IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'C3 postcondition failed: a C3 helper has no fixed search_path';
  END IF;
END
$c3_postconditions$;

COMMIT;
