-- Phase A / C3 regression: conflict production for the five money and inventory
-- domains. Disposable PostgreSQL only. Runs inside one transaction and rolls back.
--
-- Covers the C3 acceptance gate: detection in every domain, correct identity and
-- snapshots, durable recording without the rejected mutation, atomic rollback when
-- the event trail cannot be written, retry idempotency, QUEUED ordering, and the
-- security rules of the recording path.
BEGIN;

DO $c3_regression$
DECLARE
  -- Store one: the store under test.
  v_store UUID := 'c3000000-0000-4000-8000-000000000001';
  v_owner UUID := 'c3000000-0000-4000-8000-000000000011';
  v_owner_auth UUID := 'c4000000-0000-4000-8000-000000000011';
  v_seller UUID := 'c3000000-0000-4000-8000-000000000012';
  v_seller_auth UUID := 'c4000000-0000-4000-8000-000000000012';
  -- Store two: proves that no conflict crosses a store boundary.
  v_other_store UUID := 'c3000000-0000-4000-8000-000000000002';
  v_other_owner UUID := 'c3000000-0000-4000-8000-000000000021';
  v_other_auth UUID := 'c4000000-0000-4000-8000-000000000021';
  v_other_device UUID := 'c5000000-0000-4000-8000-000000000002';

  v_device UUID := 'c5000000-0000-4000-8000-000000000001';
  v_token TEXT := repeat('c', 64);
  v_owner_device UUID := 'c5000000-0000-4000-8000-000000000011';
  v_owner_token TEXT := repeat('e', 64);
  v_product UUID := 'c6000000-0000-4000-8000-000000000001';
  v_product2 UUID := 'c6000000-0000-4000-8000-000000000002';
  v_stock_id UUID;
  v_stock2_id UUID;
  v_location TEXT;

  v_customer1 UUID := 'c7000000-0000-4000-8000-000000000001';
  v_invoice1 UUID := 'c8000000-0000-4000-8000-000000000001';
  v_customer2 UUID := 'c7000000-0000-4000-8000-000000000002';
  v_invoice2 UUID := 'c8000000-0000-4000-8000-000000000002';
  v_customer3 UUID := 'c7000000-0000-4000-8000-000000000003';
  v_invoice3 UUID := 'c8000000-0000-4000-8000-000000000003';
  v_customer4 UUID := 'c7000000-0000-4000-8000-000000000004';
  v_invoice4 UUID := 'c8000000-0000-4000-8000-000000000004';
  v_customer5 UUID := 'c7000000-0000-4000-8000-000000000005';
  v_invoice5 UUID := 'c8000000-0000-4000-8000-000000000006';
  v_supplier UUID := 'c9000000-0000-4000-8000-000000000001';

  v_op UUID;
  v_sqlstate TEXT;
  v_payload JSONB;
  v_result JSONB;
  v_retry JSONB;
  v_conflict_id UUID;
  v_retry_id UUID;
  v_count INTEGER;
  v_json JSONB;
  v_rejected BOOLEAN;
  v_outbox_before INTEGER;
  v_outbox_after INTEGER;
BEGIN
  ---------------------------------------------------------------------------
  -- Fixtures
  ---------------------------------------------------------------------------
  INSERT INTO public.stores(id, name) VALUES
    (v_store, 'C3 Store'),
    (v_other_store, 'C3 Other Store');

  INSERT INTO public.users(id, auth_user_id, store_id, username, full_name, is_active) VALUES
    (v_owner, v_owner_auth, v_store, 'c3_owner', 'C3 Owner', TRUE),
    (v_seller, v_seller_auth, v_store, 'c3_seller', 'C3 Seller', TRUE),
    (v_other_owner, v_other_auth, v_other_store, 'c3_other_owner', 'C3 Other Owner', TRUE);

  INSERT INTO public.user_roles(user_id, role_id) VALUES
    (v_owner, 'owner'), (v_seller, 'cashier'), (v_other_owner, 'owner');

  INSERT INTO public.devices(id, store_id, device_name, device_type, is_online) VALUES
    (v_device, v_store, 'C3 Seller Device', 'PHONE', FALSE),
    (v_owner_device, v_store, 'C3 Owner Device', 'DESKTOP', FALSE),
    (v_other_device, v_other_store, 'C3 Other Device', 'PHONE', FALSE);

  INSERT INTO public.device_credentials(
    device_id, store_id, user_id, registered_by, token_hash, credential_version, issued_at
  ) VALUES
    (v_device, v_store, v_seller, v_owner,
     encode(public.atack_digest(convert_to(v_token, 'UTF8'), 'sha256'), 'hex'), 1, NOW()),
    (v_owner_device, v_store, v_owner, v_owner,
     encode(public.atack_digest(convert_to(v_owner_token, 'UTF8'), 'sha256'), 'hex'), 1, NOW()),
    (v_other_device, v_other_store, v_other_owner, v_other_owner,
     encode(public.atack_digest(convert_to(repeat('d', 64), 'UTF8'), 'sha256'), 'hex'), 1, NOW());

  INSERT INTO public.products(id, store_id, name, primary_unit_id, cost_price, default_sale_price, is_active)
  VALUES
    (v_product, v_store, 'C3 Test Product', 'pcs', 6, 10, TRUE),
    (v_product2, v_store, 'C3 Repeated Line Product', 'pcs', 6, 10, TRUE);

  SELECT id INTO v_location FROM public.locations WHERE store_id = v_store AND code = 'main';

  INSERT INTO public.stock(product_id, location_id, quantity, reserved_quantity)
  VALUES (v_product, v_location, 0, 0), (v_product2, v_location, 3, 0);
  SELECT id INTO v_stock_id FROM public.stock
   WHERE product_id = v_product AND location_id = v_location;
  SELECT id INTO v_stock2_id FROM public.stock
   WHERE product_id = v_product2 AND location_id = v_location;

  INSERT INTO public.customers(id, store_id, code, name, current_debt, is_active) VALUES
    (v_customer1, v_store, 'C3-C1', 'C3 Debt Customer', 40, TRUE),
    (v_customer2, v_store, 'C3-C2', 'C3 Partly Settled Customer', 1000, TRUE),
    (v_customer3, v_store, 'C3-C3', 'C3 Fully Settled Customer', 500, TRUE),
    (v_customer4, v_store, 'C3-C4', 'C3 Two Payments Customer', 100, TRUE),
    (v_customer5, v_store, 'C3-C5', 'C3 Voided Invoice Customer', 100, TRUE);

  INSERT INTO public.invoices(
    id, store_id, invoice_number, type, customer_id, invoice_date,
    subtotal, discount_total, tax_total, total_amount, paid_amount, remaining_amount,
    payment_method, status, created_by
  ) VALUES
    (v_invoice1, v_store, 'C3-INV-1', 'SALE', v_customer1, NOW(),
     40, 0, 0, 40, 0, 40, 'CASH', 'OPEN', v_seller),
    (v_invoice2, v_store, 'C3-INV-2', 'SALE', v_customer2, NOW(),
     100, 0, 0, 100, 60, 40, 'CASH', 'PARTIAL', v_seller),
    (v_invoice3, v_store, 'C3-INV-3', 'SALE', v_customer3, NOW(),
     60, 0, 0, 60, 60, 0, 'CASH', 'PAID', v_seller),
    (v_invoice4, v_store, 'C3-INV-4', 'SALE', v_customer4, NOW(),
     100, 0, 0, 100, 0, 100, 'CASH', 'OPEN', v_seller),
    (v_invoice5, v_store, 'C3-INV-5', 'SALE', v_customer5, NOW(),
     30, 0, 0, 30, 0, 30, 'CASH', 'CANCELLED', v_seller);

  INSERT INTO public.suppliers(id, store_id, code, name, current_debt, is_active)
  VALUES (v_supplier, v_store, 'C3-S1', 'C3 Supplier', 40, TRUE);

  SELECT count(*) INTO v_outbox_before FROM public.sync_outbox WHERE store_id = v_store;

  ---------------------------------------------------------------------------
  -- 1. INVENTORY: the device saw five units, a committed movement took them,
  -- the sale can no longer be covered. The conflict is recorded and the sale is
  -- not applied.
  ---------------------------------------------------------------------------
  PERFORM set_config('request.jwt.claim.sub', v_seller_auth::TEXT, TRUE);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', TRUE);

  v_op := 'c1000000-0000-4000-8000-000000000001';
  v_payload := jsonb_build_object(
    'id', 'c2000000-0000-4000-8000-000000000001',
    'invoice_number', 'C3-SALE-1', 'paid_amount', 20, 'payment_method', 'CASH',
    'items', jsonb_build_array(jsonb_build_object(
      'product_id', v_product, 'quantity', 2, 'unit_id', 'pcs', 'unit_price', 10,
      'expected_available_quantity', 5
    ))
  );
  v_result := public.process_sale_invoice(v_store, v_op, v_payload, v_device, v_token);

  IF COALESCE((v_result->>'success')::BOOLEAN, TRUE) IS NOT FALSE
     OR COALESCE((v_result->>'conflict')::BOOLEAN, FALSE) IS NOT TRUE
     OR v_result->>'conflict_type' IS DISTINCT FROM 'INVENTORY' THEN
    RAISE EXCEPTION 'C3 inventory conflict was not returned: %', v_result;
  END IF;
  v_conflict_id := (v_result->>'conflict_id')::UUID;

  SELECT to_jsonb(sc) INTO v_json FROM public.sync_conflicts sc WHERE sc.id = v_conflict_id;
  IF v_json->>'operation_id' IS DISTINCT FROM v_op::TEXT
     OR v_json->>'table_name' IS DISTINCT FROM 'stock'
     OR v_json->>'record_uuid' IS DISTINCT FROM v_stock_id::TEXT
     OR v_json->>'device_id' IS DISTINCT FROM v_device::TEXT
     OR v_json->>'detected_by_user_id' IS DISTINCT FROM v_seller::TEXT
     OR v_json->>'outbox_id' IS NOT NULL
     OR (v_json->>'conflict_fingerprint') !~ '^[0-9a-f]{64}$'
     OR v_json->>'resolution_status' IS DISTINCT FROM 'PENDING' THEN
    RAISE EXCEPTION 'C3 inventory conflict identity is wrong: %', v_json;
  END IF;
  IF (v_json->'local_record_json'->>'available_quantity')::NUMERIC IS DISTINCT FROM 5
     OR (v_json->'remote_record_json'->>'available_quantity')::NUMERIC IS DISTINCT FROM 0
     OR v_json->'local_record_json'->>'id' IS DISTINCT FROM v_stock_id::TEXT THEN
    RAISE EXCEPTION 'C3 inventory snapshots are wrong: %', v_json;
  END IF;

  -- The rejected commercial mutation is absent.
  IF EXISTS (SELECT 1 FROM public.invoices WHERE id = (v_payload->>'id')::UUID) THEN
    RAISE EXCEPTION 'C3 recorded a conflict but still inserted the sale invoice';
  END IF;
  IF EXISTS (SELECT 1 FROM public.stock_movements
              WHERE reference_id = (v_payload->>'id')::UUID) THEN
    RAISE EXCEPTION 'C3 recorded a conflict but still moved stock';
  END IF;
  IF (SELECT quantity FROM public.stock WHERE id = v_stock_id) IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'C3 conflict changed the stock balance';
  END IF;

  -- The operation is claimed, so the retry cannot look like a fresh success.
  IF NOT EXISTS (SELECT 1 FROM public.processed_operations po
                  WHERE po.store_id = v_store AND po.operation_id = v_op) THEN
    RAISE EXCEPTION 'C3 conflict did not keep the operation claim';
  END IF;

  -- One detection event and one audit row, both with the real actor and device.
  SELECT count(*) INTO v_count FROM public.sync_conflict_events e
   WHERE e.conflict_id = v_conflict_id AND e.event_type = 'CONFLICT_DETECTED';
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'C3 wrote % detection events, expected 1', v_count;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflict_events e
     WHERE e.conflict_id = v_conflict_id
       AND e.actor_user_id = v_seller AND e.device_id = v_device
       AND e.status_after = 'PENDING' AND e.store_id = v_store
  ) THEN
    RAISE EXCEPTION 'C3 detection event identity is wrong';
  END IF;
  SELECT count(*) INTO v_count FROM public.audit_logs a
   WHERE a.store_id = v_store AND a.action = 'CONFLICT_DETECTED'
     AND a.entity_id = v_conflict_id AND a.user_id = v_seller;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'C3 wrote % detection audit rows, expected 1', v_count;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.audit_logs a
     WHERE a.entity_id = v_conflict_id AND a.action = 'CONFLICT_DETECTED'
       AND a.new_values_json->>'operation_id' = v_op::TEXT
       AND a.new_values_json->>'conflict_fingerprint' = v_json->>'conflict_fingerprint'
       AND a.new_values_json->>'device_id' = v_device::TEXT
       AND length(a.new_values_json->>'base_record_hash') = 64
       AND length(a.new_values_json->>'current_record_hash') = 64
  ) THEN
    RAISE EXCEPTION 'C3 detection audit row is incomplete';
  END IF;

  -- No synthetic Outbox row was created for a direct commercial RPC.
  SELECT count(*) INTO v_outbox_after FROM public.sync_outbox WHERE store_id = v_store;
  IF v_outbox_after <> v_outbox_before THEN
    RAISE EXCEPTION 'C3 created a synthetic Outbox row';
  END IF;

  ---------------------------------------------------------------------------
  -- 2. Retry: the same operation returns the recorded conflict.
  -- ---------------------------------------------------------------------------
  FOR v_count IN 1..5 LOOP
    v_retry := public.process_sale_invoice(v_store, v_op, v_payload, v_device, v_token);
    IF COALESCE((v_retry->>'conflict')::BOOLEAN, FALSE) IS NOT TRUE
       OR (v_retry->>'conflict_id')::UUID IS DISTINCT FROM v_conflict_id
       OR COALESCE((v_retry->>'success')::BOOLEAN, TRUE) IS NOT FALSE THEN
      RAISE EXCEPTION 'C3 retry % did not return the recorded conflict: %', v_count, v_retry;
    END IF;
  END LOOP;
  SELECT count(*) INTO v_count FROM public.sync_conflicts WHERE operation_id = v_op;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'C3 retry created % conflict rows, expected 1', v_count;
  END IF;
  SELECT count(*) INTO v_count FROM public.sync_conflict_events WHERE conflict_id = v_conflict_id;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'C3 retry created % events, expected 1', v_count;
  END IF;
  IF EXISTS (SELECT 1 FROM public.invoices WHERE id = (v_payload->>'id')::UUID) THEN
    RAISE EXCEPTION 'C3 retry applied the rejected sale';
  END IF;

  ---------------------------------------------------------------------------
  -- 3. A second conflicting operation on the same target is QUEUED, not PENDING.
  ---------------------------------------------------------------------------
  v_op := 'c1000000-0000-4000-8000-000000000002';
  v_payload := jsonb_build_object(
    'id', 'c2000000-0000-4000-8000-000000000002',
    'invoice_number', 'C3-SALE-2', 'paid_amount', 30, 'payment_method', 'CASH',
    'items', jsonb_build_array(jsonb_build_object(
      'product_id', v_product, 'quantity', 3, 'unit_id', 'pcs', 'unit_price', 10,
      'expected_available_quantity', 7
    ))
  );
  v_result := public.process_sale_invoice(v_store, v_op, v_payload, v_device, v_token);
  IF v_result->>'resolution_status' IS DISTINCT FROM 'QUEUED' THEN
    RAISE EXCEPTION 'C3 queued conflict has status %', v_result->>'resolution_status';
  END IF;
  SELECT count(*) INTO v_count FROM public.sync_conflicts
   WHERE store_id = v_store AND table_name = 'stock' AND record_uuid = v_stock_id
     AND resolution_status = 'PENDING';
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'C3 holds % PENDING conflicts on one target, expected 1', v_count;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflict_events e
     WHERE e.conflict_id = (v_result->>'conflict_id')::UUID
       AND e.event_type = 'CONFLICT_DETECTED' AND e.status_after = 'QUEUED'
  ) THEN
    RAISE EXCEPTION 'C3 queued conflict event is wrong';
  END IF;

  ---------------------------------------------------------------------------
  -- 4. PRICE: the owner sends the price the device read; the server holds a
  -- newer committed price. A conflict is recorded and no re-price happens.
  ---------------------------------------------------------------------------
  PERFORM set_config('request.jwt.claim.sub', v_owner_auth::TEXT, TRUE);
  UPDATE public.products SET default_sale_price = 12 WHERE id = v_product;

  -- The wrapper must restore the previous session device context after the
  -- call, so one operation cannot leak its device into the next one.
  PERFORM set_config('atack.business_device_id', 'c3-sentinel-device', TRUE);
  PERFORM set_config('atack.business_device_token', 'c3-sentinel-token', TRUE);

  v_op := 'c1000000-0000-4000-8000-000000000004';
  v_payload := jsonb_build_object(
    'id', v_product,
    'expected_default_sale_price', '10',
    'default_sale_price', '11'
  );
  v_result := public.process_product_price_update(
    v_store, v_op, v_payload, v_owner_device, v_owner_token);
  IF v_result->>'conflict_type' IS DISTINCT FROM 'PRICE'
     OR v_result->>'resolution_status' IS DISTINCT FROM 'PENDING' THEN
    RAISE EXCEPTION 'C3 price conflict was not recorded: %', v_result;
  END IF;
  IF (SELECT default_sale_price FROM public.products WHERE id = v_product)
       IS DISTINCT FROM 12 THEN
    RAISE EXCEPTION 'C3 price conflict overwrote the committed price';
  END IF;
  IF current_setting('atack.business_device_id', TRUE) IS DISTINCT FROM 'c3-sentinel-device'
     OR current_setting('atack.business_device_token', TRUE) IS DISTINCT FROM 'c3-sentinel-token' THEN
    RAISE EXCEPTION 'C3 price wrapper leaked or lost the previous device context';
  END IF;
  PERFORM set_config('atack.business_device_id', '', TRUE);
  PERFORM set_config('atack.business_device_token', '', TRUE);
  v_conflict_id := (v_result->>'conflict_id')::UUID;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflicts sc
     WHERE sc.id = v_conflict_id
       AND sc.device_id = v_owner_device
       AND sc.detected_by_user_id = v_owner
  ) THEN
    RAISE EXCEPTION 'C3 price conflict did not record the verified owner device';
  END IF;
  v_retry := public.process_product_price_update(
    v_store, v_op, v_payload, v_owner_device, v_owner_token);
  IF (v_retry->>'conflict_id')::UUID IS DISTINCT FROM v_conflict_id
     OR COALESCE((v_retry->>'conflict')::BOOLEAN, FALSE) IS NOT TRUE
     OR COALESCE((v_retry->>'success')::BOOLEAN, TRUE) IS NOT FALSE THEN
    RAISE EXCEPTION 'C3 price retry was not the recorded conflict: %', v_retry;
  END IF;
  SELECT count(*) INTO v_count FROM public.sync_conflict_events WHERE conflict_id = v_conflict_id;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'C3 price retry duplicated the detection event';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflict_events e
     WHERE e.conflict_id = v_conflict_id AND e.device_id = v_owner_device
  ) THEN
    RAISE EXCEPTION 'C3 price detection event did not record the verified owner device';
  END IF;

  ---------------------------------------------------------------------------
  -- 5. CUSTOMER_DEBT: the declared balance covered the payment, a committed
  -- operation settled it first. The seller device is authenticated again.
  ---------------------------------------------------------------------------
  PERFORM set_config('request.jwt.claim.sub', v_seller_auth::TEXT, TRUE);
  v_op := 'c1000000-0000-4000-8000-000000000005';
  v_payload := jsonb_build_object(
    'id', 'c2000000-0000-4000-8000-000000000005',
    'customer_id', v_customer1, 'amount', 100, 'payment_method', 'CASH',
    'expected_customer_debt', 100
  );
  v_result := public.process_customer_payment(v_store, v_op, v_payload, v_device, v_token);
  IF v_result->>'conflict_type' IS DISTINCT FROM 'CUSTOMER_DEBT'
     OR v_result->>'table_name' IS DISTINCT FROM 'customers' THEN
    RAISE EXCEPTION 'C3 customer debt conflict was not recorded: %', v_result;
  END IF;
  IF (SELECT current_debt FROM public.customers WHERE id = v_customer1)
       IS DISTINCT FROM 40 THEN
    RAISE EXCEPTION 'C3 customer debt conflict changed the debt';
  END IF;
  IF EXISTS (SELECT 1 FROM public.customer_payments
              WHERE id = (v_payload->>'id')::UUID) THEN
    RAISE EXCEPTION 'C3 customer debt conflict inserted the payment';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflicts sc
     WHERE sc.id = (v_result->>'conflict_id')::UUID
       AND sc.device_id = v_device
       AND sc.detected_by_user_id = v_seller
       AND (sc.local_record_json->>'current_debt')::NUMERIC = 100
       AND (sc.remote_record_json->>'current_debt')::NUMERIC = 40
  ) THEN
    RAISE EXCEPTION 'C3 customer debt snapshots or device identity are wrong';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflict_events e
     WHERE e.conflict_id = (v_result->>'conflict_id')::UUID
       AND e.device_id = v_device AND e.actor_user_id = v_seller
  ) THEN
    RAISE EXCEPTION 'C3 customer debt detection event device identity is wrong';
  END IF;

  ---------------------------------------------------------------------------
  -- 6. CUSTOMER_DEBT: a partly settled invoice makes the allocation invalid.
  ---------------------------------------------------------------------------
  v_op := 'c1000000-0000-4000-8000-000000000006';
  v_payload := jsonb_build_object(
    'id', 'c2000000-0000-4000-8000-000000000006',
    'customer_id', v_customer2, 'amount', 100, 'payment_method', 'CASH',
    'allocations', jsonb_build_array(jsonb_build_object(
      'invoice_id', v_invoice2, 'amount', 100, 'expected_remaining_amount', 100
    ))
  );
  v_result := public.process_customer_payment(v_store, v_op, v_payload, v_device, v_token);
  IF v_result->>'conflict_type' IS DISTINCT FROM 'CUSTOMER_DEBT'
     OR v_result->>'table_name' IS DISTINCT FROM 'invoices'
     OR v_result->>'record_uuid' IS DISTINCT FROM v_invoice2::TEXT THEN
    RAISE EXCEPTION 'C3 settled-invoice debt conflict was not recorded: %', v_result;
  END IF;
  IF (SELECT remaining_amount FROM public.invoices WHERE id = v_invoice2)
       IS DISTINCT FROM 40 THEN
    RAISE EXCEPTION 'C3 debt conflict changed the invoice balance';
  END IF;

  ---------------------------------------------------------------------------
  -- 7. C1 contract §3.3 / acceptance test 7: a payment on a fully settled
  -- invoice is a CUSTOMER_DEBT conflict, not an INVOICE conflict.
  ---------------------------------------------------------------------------
  v_op := 'c1000000-0000-4000-8000-000000000007';
  v_payload := jsonb_build_object(
    'id', 'c2000000-0000-4000-8000-000000000007',
    'customer_id', v_customer3, 'amount', 50, 'payment_method', 'CASH',
    'allocations', jsonb_build_array(jsonb_build_object(
      'invoice_id', v_invoice3, 'amount', 50, 'expected_remaining_amount', 60
    ))
  );
  v_result := public.process_customer_payment(v_store, v_op, v_payload, v_device, v_token);
  IF v_result->>'conflict_type' IS DISTINCT FROM 'CUSTOMER_DEBT'
     OR v_result->>'table_name' IS DISTINCT FROM 'invoices' THEN
    RAISE EXCEPTION 'C3 fully-settled invoice payment was not a CUSTOMER_DEBT conflict: %', v_result;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflicts sc
     WHERE sc.id = (v_result->>'conflict_id')::UUID
       AND sc.device_id = v_device
       AND sc.local_record_json->>'status' = 'OPEN'
       AND sc.remote_record_json->>'status' = 'PAID'
       AND (sc.local_record_json->>'remaining_amount')::NUMERIC = 60
       AND (sc.remote_record_json->>'remaining_amount')::NUMERIC = 0
  ) THEN
    RAISE EXCEPTION 'C3 settled invoice snapshots or device identity are wrong';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflict_events e
     WHERE e.conflict_id = (v_result->>'conflict_id')::UUID
       AND e.reason_code = 'INVOICE_SETTLED_BY_ANOTHER_OPERATION'
  ) THEN
    RAISE EXCEPTION 'C3 settled invoice conflict reason is wrong';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.invoices WHERE id = v_invoice3 AND status = 'PAID' AND remaining_amount = 0
  ) OR EXISTS (
    SELECT 1 FROM public.customer_payments
     WHERE id = 'c2000000-0000-4000-8000-000000000007'
  ) THEN
    RAISE EXCEPTION 'C3 settled invoice conflict changed the invoice or inserted the payment';
  END IF;

  ---------------------------------------------------------------------------
  -- 7b. C1 contract §3.2: the posted invoice was voided after the device read
  -- its state. No void RPC exists in C3, so the fixture sets status CANCELLED.
  -- The payment is not applied and the conflict is INVOICE.
  ---------------------------------------------------------------------------
  v_op := 'c1000000-0000-4000-8000-000000000071';
  v_payload := jsonb_build_object(
    'id', 'c2000000-0000-4000-8000-000000000071',
    'customer_id', v_customer5, 'amount', 10, 'payment_method', 'CASH',
    'allocations', jsonb_build_array(jsonb_build_object(
      'invoice_id', v_invoice5, 'amount', 10, 'expected_remaining_amount', 30
    ))
  );
  v_result := public.process_customer_payment(v_store, v_op, v_payload, v_device, v_token);
  IF v_result->>'conflict_type' IS DISTINCT FROM 'INVOICE'
     OR v_result->>'table_name' IS DISTINCT FROM 'invoices'
     OR v_result->>'record_uuid' IS DISTINCT FROM v_invoice5::TEXT THEN
    RAISE EXCEPTION 'C3 voided invoice conflict was not recorded: %', v_result;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflicts sc
     WHERE sc.id = (v_result->>'conflict_id')::UUID
       AND sc.device_id = v_device
       AND sc.detected_by_user_id = v_seller
       AND sc.local_record_json->>'status' = 'OPEN'
       AND sc.remote_record_json->>'status' = 'CANCELLED'
       AND (sc.local_record_json->>'remaining_amount')::NUMERIC = 30
  ) THEN
    RAISE EXCEPTION 'C3 voided invoice snapshots or device identity are wrong';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflict_events e
     WHERE e.conflict_id = (v_result->>'conflict_id')::UUID
       AND e.reason_code = 'INVOICE_VOIDED_AFTER_BASE_STATE'
       AND e.device_id = v_device
  ) THEN
    RAISE EXCEPTION 'C3 voided invoice conflict event is wrong';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.customer_payments
     WHERE id = 'c2000000-0000-4000-8000-000000000071'
  ) OR (SELECT current_debt FROM public.customers WHERE id = v_customer5) IS DISTINCT FROM 100 THEN
    RAISE EXCEPTION 'C3 voided invoice conflict applied the payment';
  END IF;
  -- Without a declared base state the cancelled invoice stays a plain rejection
  -- and never creates an INVOICE conflict based on a guess.
  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_customer_payment(v_store,
      'c1000000-0000-4000-8000-000000000072'::UUID,
      jsonb_build_object(
        'id', 'c2000000-0000-4000-8000-000000000072',
        'customer_id', v_customer5, 'amount', 10, 'payment_method', 'CASH',
        'allocations', jsonb_build_array(jsonb_build_object(
          'invoice_id', v_invoice5, 'amount', 10
        ))
      ), v_device, v_token);
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  IF v_sqlstate IS NULL THEN
    RAISE EXCEPTION 'C3 accepted an allocation to a cancelled invoice without a base state';
  END IF;
  IF EXISTS (SELECT 1 FROM public.sync_conflicts
              WHERE store_id = v_store
                AND operation_id = 'c1000000-0000-4000-8000-000000000072') THEN
    RAISE EXCEPTION 'C3 created an INVOICE conflict without a declared base state';
  END IF;

  ---------------------------------------------------------------------------
  -- 8. SUPPLIER_DEBT.
  ---------------------------------------------------------------------------
  PERFORM set_config('request.jwt.claim.sub', v_owner_auth::TEXT, TRUE);
  v_op := 'c1000000-0000-4000-8000-000000000008';
  v_payload := jsonb_build_object(
    'id', 'c2000000-0000-4000-8000-000000000008',
    'supplier_id', v_supplier, 'amount', 100, 'payment_method', 'CASH',
    'expected_supplier_debt', 100
  );
  v_result := public.process_supplier_payment(
    v_store, v_op, v_payload, v_owner_device, v_owner_token);
  IF v_result->>'conflict_type' IS DISTINCT FROM 'SUPPLIER_DEBT'
     OR v_result->>'table_name' IS DISTINCT FROM 'suppliers' THEN
    RAISE EXCEPTION 'C3 supplier debt conflict was not recorded: %', v_result;
  END IF;
  IF (SELECT current_debt FROM public.suppliers WHERE id = v_supplier)
       IS DISTINCT FROM 40 THEN
    RAISE EXCEPTION 'C3 supplier debt conflict changed the debt';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflicts sc
     WHERE sc.id = (v_result->>'conflict_id')::UUID
       AND sc.device_id = v_owner_device
       AND sc.detected_by_user_id = v_owner
  ) THEN
    RAISE EXCEPTION 'C3 supplier debt conflict did not record the verified owner device';
  END IF;
  PERFORM set_config('request.jwt.claim.sub', v_seller_auth::TEXT, TRUE);

  ---------------------------------------------------------------------------
  -- 9. Two correct independent payments both apply and create no conflict.
  -- Payment allocations here are automatic: the device sends no base state for
  -- allocation, so C3 never guesses an INVOICE conflict.
  ---------------------------------------------------------------------------
  v_op := 'c1000000-0000-4000-8000-000000000009';
  v_result := public.process_customer_payment(v_store, v_op, jsonb_build_object(
    'id', 'c2000000-0000-4000-8000-000000000009',
    'customer_id', v_customer4, 'amount', 30, 'payment_method', 'CASH'
  ), v_device, v_token);
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'C3 first valid payment failed: %', v_result;
  END IF;
  v_op := 'c1000000-0000-4000-8000-00000000000a';
  v_result := public.process_customer_payment(v_store, v_op, jsonb_build_object(
    'id', 'c2000000-0000-4000-8000-00000000000a',
    'customer_id', v_customer4, 'amount', 30, 'payment_method', 'CASH'
  ), v_device, v_token);
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'C3 second valid payment failed: %', v_result;
  END IF;
  IF EXISTS (SELECT 1 FROM public.sync_conflicts
              WHERE store_id = v_store AND record_uuid = v_customer4) THEN
    RAISE EXCEPTION 'C3 created a false debt conflict for two valid payments';
  END IF;

  ---------------------------------------------------------------------------
  -- 10. A shortfall without a declared base balance keeps the old behavior: it
  -- is a permission rejection, not a conflict.
  ---------------------------------------------------------------------------
  v_rejected := FALSE;
  BEGIN
    PERFORM public.process_sale_invoice(v_store,
      'c1000000-0000-4000-8000-00000000000b'::UUID,
      jsonb_build_object(
        'id', 'c2000000-0000-4000-8000-00000000000b',
        'invoice_number', 'C3-SALE-NOBASE', 'paid_amount', 20, 'payment_method', 'CASH',
        'items', jsonb_build_array(jsonb_build_object(
          'product_id', v_product, 'quantity', 2, 'unit_id', 'pcs', 'unit_price', 10
        ))
      ), v_device, v_token);
  EXCEPTION WHEN OTHERS THEN
    v_rejected := TRUE;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'C3 turned an undeclared shortfall into a success or a conflict';
  END IF;

  ---------------------------------------------------------------------------
  -- 11. Atomicity: when the event trail cannot be written, nothing is kept.
  ---------------------------------------------------------------------------
  CREATE FUNCTION public.c3_test_reject_event() RETURNS TRIGGER
  LANGUAGE plpgsql AS $reject$
  BEGIN
    RAISE EXCEPTION 'C3 test: conflict event write forced to fail';
  END;
  $reject$;
  CREATE TRIGGER c3_test_reject_event BEFORE INSERT ON public.sync_conflict_events
    FOR EACH ROW EXECUTE FUNCTION public.c3_test_reject_event();

  v_rejected := FALSE;
  BEGIN
    PERFORM public.process_sale_invoice(v_store,
      'c1000000-0000-4000-8000-00000000000c'::UUID,
      jsonb_build_object(
        'id', 'c2000000-0000-4000-8000-00000000000c',
        'invoice_number', 'C3-SALE-EVENTFAIL', 'paid_amount', 10, 'payment_method', 'CASH',
        'items', jsonb_build_array(jsonb_build_object(
          'product_id', v_product, 'quantity', 1, 'unit_id', 'pcs', 'unit_price', 10,
          'expected_available_quantity', 9
        ))
      ), v_device, v_token);
  EXCEPTION WHEN OTHERS THEN
    v_rejected := TRUE;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'C3 reported success while the conflict event write failed';
  END IF;
  IF EXISTS (SELECT 1 FROM public.sync_conflicts
              WHERE store_id = v_store
                AND operation_id = 'c1000000-0000-4000-8000-00000000000c') THEN
    RAISE EXCEPTION 'C3 kept a partial conflict after a failed event write';
  END IF;
  IF EXISTS (SELECT 1 FROM public.processed_operations
              WHERE store_id = v_store
                AND operation_id = 'c1000000-0000-4000-8000-00000000000c') THEN
    RAISE EXCEPTION 'C3 kept the operation claim after a failed event write';
  END IF;
  IF EXISTS (SELECT 1 FROM public.invoices
              WHERE id = 'c2000000-0000-4000-8000-00000000000c') THEN
    RAISE EXCEPTION 'C3 kept a commercial mutation after a failed event write';
  END IF;

  DROP TRIGGER c3_test_reject_event ON public.sync_conflict_events;
  DROP FUNCTION public.c3_test_reject_event();

  ---------------------------------------------------------------------------
  -- 11b. Atomicity: when the audit row cannot be written, nothing is kept.
  ---------------------------------------------------------------------------
  CREATE FUNCTION public.c3_test_reject_audit() RETURNS TRIGGER
  LANGUAGE plpgsql AS $reject$
  BEGIN
    IF NEW.entity_type = 'sync_conflicts' THEN
      RAISE EXCEPTION 'C3 test: audit write forced to fail';
    END IF;
    RETURN NEW;
  END;
  $reject$;
  CREATE TRIGGER c3_test_reject_audit BEFORE INSERT ON public.audit_logs
    FOR EACH ROW EXECUTE FUNCTION public.c3_test_reject_audit();

  SELECT count(*) INTO v_count FROM public.sync_conflict_events WHERE store_id = v_store;
  v_rejected := FALSE;
  BEGIN
    PERFORM public.process_sale_invoice(v_store,
      'c1000000-0000-4000-8000-00000000001c'::UUID,
      jsonb_build_object(
        'id', 'c2000000-0000-4000-8000-00000000001c',
        'invoice_number', 'C3-SALE-AUDITFAIL', 'paid_amount', 10, 'payment_method', 'CASH',
        'items', jsonb_build_array(jsonb_build_object(
          'product_id', v_product, 'quantity', 1, 'unit_id', 'pcs', 'unit_price', 10,
          'expected_available_quantity', 9
        ))
      ), v_device, v_token);
  EXCEPTION WHEN OTHERS THEN
    v_rejected := TRUE;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'C3 reported success while the audit row write failed';
  END IF;
  IF EXISTS (SELECT 1 FROM public.sync_conflicts
              WHERE store_id = v_store
                AND operation_id = 'c1000000-0000-4000-8000-00000000001c') THEN
    RAISE EXCEPTION 'C3 kept a partial conflict after a failed audit write';
  END IF;
  IF EXISTS (SELECT 1 FROM public.processed_operations
              WHERE store_id = v_store
                AND operation_id = 'c1000000-0000-4000-8000-00000000001c') THEN
    RAISE EXCEPTION 'C3 kept the operation claim after a failed audit write';
  END IF;
  IF EXISTS (SELECT 1 FROM public.invoices
              WHERE id = 'c2000000-0000-4000-8000-00000000001c') THEN
    RAISE EXCEPTION 'C3 kept a commercial mutation after a failed audit write';
  END IF;
  IF (SELECT count(*) FROM public.sync_conflict_events WHERE store_id = v_store) <> v_count THEN
    RAISE EXCEPTION 'C3 kept a conflict event after a failed audit write';
  END IF;
  IF (SELECT quantity FROM public.stock WHERE id = v_stock_id) IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'C3 changed stock after a failed audit write';
  END IF;

  DROP TRIGGER c3_test_reject_audit ON public.audit_logs;
  DROP FUNCTION public.c3_test_reject_audit();

  ---------------------------------------------------------------------------
  -- 12. Security of the recording path.
  ---------------------------------------------------------------------------
  IF has_function_privilege('authenticated',
       'public._record_sync_conflict(uuid,uuid,text,uuid,text,jsonb,jsonb,text,uuid)',
       'EXECUTE') THEN
    RAISE EXCEPTION 'C3 recorder is executable by authenticated';
  END IF;
  IF has_function_privilege('authenticated',
       'public._c3_conflict_result(uuid,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C3 conflict lookup is executable by authenticated';
  END IF;
  IF has_function_privilege('authenticated',
       'public._c3_verified_device_id(uuid,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C3 device resolver is executable by authenticated';
  END IF;
  IF has_function_privilege('authenticated',
       'public.process_customer_payment(uuid,uuid,jsonb)', 'EXECUTE')
     OR has_function_privilege('authenticated',
       'public.process_supplier_payment(uuid,uuid,jsonb)', 'EXECUTE')
     OR has_function_privilege('authenticated',
       'public.process_product_price_update(uuid,uuid,jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C3 tokenless money or price RPC is executable by authenticated';
  END IF;
  IF NOT has_function_privilege('authenticated',
       'public.process_customer_payment(uuid,uuid,jsonb,uuid,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated',
       'public.process_supplier_payment(uuid,uuid,jsonb,uuid,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated',
       'public.process_product_price_update(uuid,uuid,jsonb,uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C3 device-bound money or price RPC is missing an authenticated grant';
  END IF;

  ---------------------------------------------------------------------------
  -- Seller permission checks for supplier and financial operations.
  ---------------------------------------------------------------------------
  PERFORM set_config('request.jwt.claim.sub', v_seller_auth::TEXT, TRUE);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', TRUE);

  -- A seller cannot pay a supplier, even with a declared base debt and a valid
  -- seller device credential.
  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_supplier_payment(v_store,
      'c1000000-0000-4000-8000-000000000021'::UUID,
      jsonb_build_object(
        'id', 'c2000000-0000-4000-8000-000000000021',
        'supplier_id', v_supplier, 'amount', 10, 'payment_method', 'CASH',
        'expected_supplier_debt', 40
      ), v_device, v_token);
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  IF v_sqlstate IS DISTINCT FROM '42501' THEN
    RAISE EXCEPTION 'C3 let a seller pay a supplier or rejected it with the wrong code: %', v_sqlstate;
  END IF;
  IF EXISTS (SELECT 1 FROM public.sync_conflicts
              WHERE store_id = v_store
                AND operation_id = 'c1000000-0000-4000-8000-000000000021') THEN
    RAISE EXCEPTION 'C3 recorded a conflict for a seller supplier payment';
  END IF;
  IF EXISTS (SELECT 1 FROM public.supplier_payments
              WHERE id = 'c2000000-0000-4000-8000-000000000021') THEN
    RAISE EXCEPTION 'C3 inserted a supplier payment for a seller';
  END IF;
  IF (SELECT current_debt FROM public.suppliers WHERE id = v_supplier)
       IS DISTINCT FROM 40 THEN
    RAISE EXCEPTION 'C3 changed supplier debt for a seller payment attempt';
  END IF;

  -- A seller cannot change a product price, even with a valid seller device.
  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_product_price_update(v_store,
      'c1000000-0000-4000-8000-000000000022'::UUID,
      jsonb_build_object(
        'id', v_product,
        'expected_default_sale_price', 12,
        'default_sale_price', 13
      ), v_device, v_token);
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  IF v_sqlstate IS DISTINCT FROM '42501' THEN
    RAISE EXCEPTION 'C3 let a seller change a product price or rejected it with the wrong code: %', v_sqlstate;
  END IF;
  IF EXISTS (SELECT 1 FROM public.sync_conflicts
              WHERE store_id = v_store
                AND operation_id = 'c1000000-0000-4000-8000-000000000022') THEN
    RAISE EXCEPTION 'C3 recorded a price conflict for a seller';
  END IF;

  -- A seller cannot allocate a customer payment to another user's invoice.
  INSERT INTO public.invoices(
    id, store_id, invoice_number, type, customer_id, invoice_date,
    subtotal, discount_total, tax_total, total_amount, paid_amount, remaining_amount,
    payment_method, status, created_by
  ) VALUES (
    'c8000000-0000-4000-8000-000000000005', v_store, 'C3-INV-OWNER', 'SALE',
    v_customer1, NOW(), 10, 0, 0, 10, 0, 10, 'CASH', 'OPEN', v_owner
  );
  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_customer_payment(v_store,
      'c1000000-0000-4000-8000-000000000023'::UUID,
      jsonb_build_object(
        'id', 'c2000000-0000-4000-8000-000000000023',
        'customer_id', v_customer1, 'amount', 10, 'payment_method', 'CASH',
        'allocations', jsonb_build_array(jsonb_build_object(
          'invoice_id', 'c8000000-0000-4000-8000-000000000005',
          'amount', 10, 'expected_remaining_amount', 10
        ))
      ), v_device, v_token);
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  IF v_sqlstate IS NULL THEN
    RAISE EXCEPTION 'C3 let a seller allocate another user invoice payment';
  END IF;
  IF EXISTS (SELECT 1 FROM public.sync_conflicts
              WHERE store_id = v_store
                AND operation_id = 'c1000000-0000-4000-8000-000000000023') THEN
    RAISE EXCEPTION 'C3 recorded a conflict for a seller allocation';
  END IF;
  IF EXISTS (SELECT 1 FROM public.customer_payments
              WHERE id = 'c2000000-0000-4000-8000-000000000023') THEN
    RAISE EXCEPTION 'C3 inserted a payment for a seller allocation attempt';
  END IF;

  -- A device identifier from another store never becomes a conflict device.
  PERFORM set_config('atack.business_device_id', v_other_device::TEXT, TRUE);
  PERFORM set_config('atack.business_device_token', repeat('d', 64), TRUE);
  IF public._c3_verified_device_id(v_store, v_seller) IS NOT NULL THEN
    RAISE EXCEPTION 'C3 accepted a device that belongs to another store';
  END IF;
  PERFORM set_config('atack.business_device_id', '', TRUE);
  PERFORM set_config('atack.business_device_token', '', TRUE);

  -- Device-bound wrappers: wrong token and foreign device are rejected before
  -- any write, and a rejected call keeps the previous session device context.
  PERFORM set_config('request.jwt.claim.sub', v_seller_auth::TEXT, TRUE);
  PERFORM set_config('atack.business_device_id', 'c3-sentinel-device', TRUE);
  PERFORM set_config('atack.business_device_token', 'c3-sentinel-token', TRUE);

  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_customer_payment(v_store,
      'c1000000-0000-4000-8000-000000000031'::UUID,
      jsonb_build_object(
        'id', 'c2000000-0000-4000-8000-000000000031',
        'customer_id', v_customer1, 'amount', 10, 'payment_method', 'CASH'
      ), v_device, repeat('0', 64));
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  IF v_sqlstate IS NULL THEN
    RAISE EXCEPTION 'C3 accepted a payment with a wrong device token';
  END IF;
  IF EXISTS (SELECT 1 FROM public.customer_payments
              WHERE id = 'c2000000-0000-4000-8000-000000000031')
     OR EXISTS (SELECT 1 FROM public.sync_conflicts
              WHERE store_id = v_store
                AND operation_id = 'c1000000-0000-4000-8000-000000000031')
     OR EXISTS (SELECT 1 FROM public.processed_operations
              WHERE store_id = v_store
                AND operation_id = 'c1000000-0000-4000-8000-000000000031') THEN
    RAISE EXCEPTION 'C3 wrong-token call left commercial, conflict or claim state';
  END IF;

  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_supplier_payment(v_store,
      'c1000000-0000-4000-8000-000000000032'::UUID,
      jsonb_build_object(
        'id', 'c2000000-0000-4000-8000-000000000032',
        'supplier_id', v_supplier, 'amount', 10, 'payment_method', 'CASH'
      ), v_other_device, repeat('d', 64));
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  IF v_sqlstate IS NULL THEN
    RAISE EXCEPTION 'C3 accepted a device from another store';
  END IF;
  IF EXISTS (SELECT 1 FROM public.supplier_payments
              WHERE id = 'c2000000-0000-4000-8000-000000000032')
     OR EXISTS (SELECT 1 FROM public.sync_conflicts
              WHERE store_id = v_store
                AND operation_id = 'c1000000-0000-4000-8000-000000000032') THEN
    RAISE EXCEPTION 'C3 foreign-device call left commercial or conflict state';
  END IF;

  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_product_price_update(v_store,
      'c1000000-0000-4000-8000-000000000033'::UUID,
      jsonb_build_object(
        'id', v_product,
        'expected_default_sale_price', 12,
        'default_sale_price', 13
      ), v_owner_device, repeat('f', 64));
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  IF v_sqlstate IS NULL THEN
    RAISE EXCEPTION 'C3 accepted a price update with a wrong device token';
  END IF;
  IF current_setting('atack.business_device_id', TRUE) IS DISTINCT FROM 'c3-sentinel-device'
     OR current_setting('atack.business_device_token', TRUE) IS DISTINCT FROM 'c3-sentinel-token' THEN
    RAISE EXCEPTION 'C3 rejected device call changed the session device context';
  END IF;
  IF (SELECT default_sale_price FROM public.products WHERE id = v_product) IS DISTINCT FROM 12 THEN
    RAISE EXCEPTION 'C3 wrong-token price call changed the price';
  END IF;
  PERFORM set_config('atack.business_device_id', '', TRUE);
  PERFORM set_config('atack.business_device_token', '', TRUE);

  -- A target table outside the C2 allowlist is rejected.
  v_rejected := FALSE;
  BEGIN
    PERFORM public._record_sync_conflict(
      v_store, 'c1000000-0000-4000-8000-00000000000d'::UUID, 'users',
      v_seller, 'INVENTORY', '{"id":"x"}'::JSONB, '{"id":"x"}'::JSONB, 'TEST_TARGET');
  EXCEPTION WHEN OTHERS THEN
    v_rejected := TRUE;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'C3 recorder accepted a forbidden conflict target';
  END IF;

  -- A cross-store actor cannot record a conflict.
  PERFORM set_config('request.jwt.claim.sub', v_other_auth::TEXT, TRUE);
  v_rejected := FALSE;
  BEGIN
    PERFORM public._record_sync_conflict(
      v_store, 'c1000000-0000-4000-8000-00000000000e'::UUID, 'products',
      v_product, 'PRICE', '{"id":"x"}'::JSONB, '{"id":"x"}'::JSONB, 'TEST_ACTOR');
  EXCEPTION WHEN OTHERS THEN
    v_rejected := TRUE;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'C3 recorder accepted an actor from another store';
  END IF;

  -- The allowlist drops credential-like fields from a stored snapshot.
  PERFORM set_config('request.jwt.claim.sub', v_owner_auth::TEXT, TRUE);
  INSERT INTO public.processed_operations(
    store_id, operation_id, operation_type, entity_table, entity_uuid, payload_hash
  ) VALUES (
    v_store, 'c1000000-0000-4000-8000-00000000000f', 'sync_insert',
    'product_price_update', v_product, 'c3-allowlist-test'
  );
  v_result := public._record_sync_conflict(
    v_store, 'c1000000-0000-4000-8000-00000000000f'::UUID, 'products', v_product, 'PRICE',
    jsonb_build_object(
      'id', v_product, 'store_id', v_store, 'default_sale_price', 99,
      'device_token', repeat('e', 64), 'api_key', 'forbidden', 'description', 'free text'
    ),
    jsonb_build_object(
      'id', v_product, 'store_id', v_store, 'default_sale_price', 12,
      'password_hash', 'forbidden'
    ),
    'ALLOWLIST_TEST');
  SELECT to_jsonb(sc) INTO v_json FROM public.sync_conflicts sc
   WHERE sc.id = (v_result->>'conflict_id')::UUID;
  IF v_json->'local_record_json' ? 'device_token'
     OR v_json->'local_record_json' ? 'api_key'
     OR v_json->'local_record_json' ? 'description'
     OR v_json->'remote_record_json' ? 'password_hash' THEN
    RAISE EXCEPTION 'C3 stored a field outside the snapshot allowlist: %', v_json;
  END IF;

  -- Store isolation: the other store holds no conflict from this test.
  IF EXISTS (SELECT 1 FROM public.sync_conflicts WHERE store_id = v_other_store) THEN
    RAISE EXCEPTION 'C3 created a conflict in another store';
  END IF;

  ---------------------------------------------------------------------------
  -- 14. INVENTORY aggregation: repeated lines of one product are summed before
  -- the comparison. Stock balance is 3, the two lines need 4 in total, and the
  -- device declared a base balance of 5.
  ---------------------------------------------------------------------------
  PERFORM set_config('request.jwt.claim.sub', v_seller_auth::TEXT, TRUE);
  v_op := 'c1000000-0000-4000-8000-000000000041';
  v_payload := jsonb_build_object(
    'id', 'c2000000-0000-4000-8000-000000000041',
    'invoice_number', 'C3-SALE-AGG', 'paid_amount', 40, 'payment_method', 'CASH',
    'items', jsonb_build_array(
      jsonb_build_object(
        'product_id', v_product2, 'quantity', 2, 'unit_id', 'pcs', 'unit_price', 10,
        'expected_available_quantity', 5
      ),
      jsonb_build_object(
        'product_id', v_product2, 'quantity', 2, 'unit_id', 'pcs', 'unit_price', 10,
        'expected_available_quantity', 5
      )
    )
  );
  v_result := public.process_sale_invoice(v_store, v_op, v_payload, v_device, v_token);
  IF v_result->>'conflict_type' IS DISTINCT FROM 'INVENTORY' THEN
    RAISE EXCEPTION 'C3 aggregated inventory conflict was not recorded: %', v_result;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflicts sc
     WHERE sc.id = (v_result->>'conflict_id')::UUID
       AND sc.record_uuid = v_stock2_id
       AND sc.device_id = v_device
       AND (sc.local_record_json->>'available_quantity')::NUMERIC = 5
       AND (sc.remote_record_json->>'available_quantity')::NUMERIC = 3
  ) THEN
    RAISE EXCEPTION 'C3 aggregated inventory conflict snapshots are wrong';
  END IF;
  IF EXISTS (SELECT 1 FROM public.invoices WHERE id = 'c2000000-0000-4000-8000-000000000041')
     OR (SELECT quantity FROM public.stock WHERE id = v_stock2_id) IS DISTINCT FROM 3 THEN
    RAISE EXCEPTION 'C3 aggregated inventory conflict applied the sale or changed stock';
  END IF;

  -- The declared base balance must be consistent across repeated lines.
  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_sale_invoice(v_store,
      'c1000000-0000-4000-8000-000000000042'::UUID,
      jsonb_build_object(
        'id', 'c2000000-0000-4000-8000-000000000042',
        'invoice_number', 'C3-SALE-AGG-BADBASE', 'paid_amount', 20, 'payment_method', 'CASH',
        'items', jsonb_build_array(
          jsonb_build_object(
            'product_id', v_product2, 'quantity', 1, 'unit_id', 'pcs', 'unit_price', 10,
            'expected_available_quantity', 5
          ),
          jsonb_build_object(
            'product_id', v_product2, 'quantity', 1, 'unit_id', 'pcs', 'unit_price', 10,
            'expected_available_quantity', 4
          )
        )
      ), v_device, v_token);
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  IF v_sqlstate IS DISTINCT FROM '22023' THEN
    RAISE EXCEPTION 'C3 accepted inconsistent expected_available_quantity lines: %', v_sqlstate;
  END IF;
  IF EXISTS (SELECT 1 FROM public.sync_conflicts
              WHERE operation_id = 'c1000000-0000-4000-8000-000000000042') THEN
    RAISE EXCEPTION 'C3 recorded a conflict for inconsistent base lines';
  END IF;

  -- A declared base below the total request is not a conflict: the normal
  -- domain rule decides. The sale is rejected because stock cannot cover it.
  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_sale_invoice(v_store,
      'c1000000-0000-4000-8000-000000000043'::UUID,
      jsonb_build_object(
        'id', 'c2000000-0000-4000-8000-000000000043',
        'invoice_number', 'C3-SALE-AGG-SHORT', 'paid_amount', 40, 'payment_method', 'CASH',
        'items', jsonb_build_array(
          jsonb_build_object(
            'product_id', v_product2, 'quantity', 2, 'unit_id', 'pcs', 'unit_price', 10,
            'expected_available_quantity', 2
          ),
          jsonb_build_object(
            'product_id', v_product2, 'quantity', 2, 'unit_id', 'pcs', 'unit_price', 10,
            'expected_available_quantity', 2
          )
        )
      ), v_device, v_token);
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  IF v_sqlstate IS NULL THEN
    RAISE EXCEPTION 'C3 accepted a sale that stock cannot cover';
  END IF;
  IF EXISTS (SELECT 1 FROM public.sync_conflicts
              WHERE operation_id = 'c1000000-0000-4000-8000-000000000043') THEN
    RAISE EXCEPTION 'C3 turned a base below the request into a conflict';
  END IF;

  ---------------------------------------------------------------------------
  -- 15. Numeric validation: negative values and extra decimals are rejected
  -- with explicit SQLSTATE codes before any conflict or write.
  ---------------------------------------------------------------------------
  -- Sale with a negative expected balance.
  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_sale_invoice(v_store,
      'c1000000-0000-4000-8000-000000000051'::UUID,
      jsonb_build_object(
        'id', 'c2000000-0000-4000-8000-000000000051',
        'invoice_number', 'C3-SALE-BADBASE', 'paid_amount', 10, 'payment_method', 'CASH',
        'items', jsonb_build_array(jsonb_build_object(
          'product_id', v_product2, 'quantity', 1, 'unit_id', 'pcs', 'unit_price', 10,
          'expected_available_quantity', '-1'
        ))
      ), v_device, v_token);
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  IF v_sqlstate IS DISTINCT FROM '22023' THEN
    RAISE EXCEPTION 'C3 accepted a negative expected_available_quantity: %', v_sqlstate;
  END IF;
  IF EXISTS (SELECT 1 FROM public.invoices WHERE id = 'c2000000-0000-4000-8000-000000000051')
     OR EXISTS (SELECT 1 FROM public.sync_conflicts
              WHERE operation_id = 'c1000000-0000-4000-8000-000000000051') THEN
    RAISE EXCEPTION 'C3 wrote state for a negative expected_available_quantity';
  END IF;

  -- Sale quantity with five decimals.
  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_sale_invoice(v_store,
      'c1000000-0000-4000-8000-000000000052'::UUID,
      jsonb_build_object(
        'id', 'c2000000-0000-4000-8000-000000000052',
        'invoice_number', 'C3-SALE-DECIMAL', 'paid_amount', 10, 'payment_method', 'CASH',
        'items', jsonb_build_array(jsonb_build_object(
          'product_id', v_product2, 'quantity', '1.00000', 'unit_id', 'pcs', 'unit_price', 10
        ))
      ), v_device, v_token);
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  IF v_sqlstate IS DISTINCT FROM '22023' THEN
    RAISE EXCEPTION 'C3 accepted a five-decimal quantity: %', v_sqlstate;
  END IF;

  -- Customer payment with a negative amount.
  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_customer_payment(v_store,
      'c1000000-0000-4000-8000-000000000053'::UUID,
      jsonb_build_object(
        'id', 'c2000000-0000-4000-8000-000000000053',
        'customer_id', v_customer4, 'amount', '-5', 'payment_method', 'CASH'
      ), v_device, v_token);
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  IF v_sqlstate IS DISTINCT FROM '22023' THEN
    RAISE EXCEPTION 'C3 accepted a negative payment amount: %', v_sqlstate;
  END IF;

  -- Customer payment with five decimals and a negative expected debt.
  FOR v_count IN 1..2 LOOP
    v_sqlstate := NULL;
    BEGIN
      PERFORM public.process_customer_payment(v_store,
        ('c1000000-0000-4000-8000-00000000005' || (3 + v_count))::UUID,
        jsonb_build_object(
          'id', ('c2000000-0000-4000-8000-00000000005' || (3 + v_count))::UUID,
          'customer_id', v_customer4,
          'amount', CASE WHEN v_count = 1 THEN '1.23456' ELSE '5' END,
          'payment_method', 'CASH',
          'expected_customer_debt', CASE WHEN v_count = 2 THEN '-1' ELSE NULL END
        ), v_device, v_token);
    EXCEPTION WHEN OTHERS THEN
      v_sqlstate := SQLSTATE;
    END;
    IF v_sqlstate IS DISTINCT FROM '22023' THEN
      RAISE EXCEPTION 'C3 accepted invalid payment precision or base: %', v_sqlstate;
    END IF;
  END LOOP;
  IF EXISTS (SELECT 1 FROM public.customer_payments
              WHERE id IN ('c2000000-0000-4000-8000-000000000054',
                           'c2000000-0000-4000-8000-000000000055'))
     OR EXISTS (SELECT 1 FROM public.sync_conflicts
              WHERE operation_id IN ('c1000000-0000-4000-8000-000000000054',
                                     'c1000000-0000-4000-8000-000000000055')) THEN
    RAISE EXCEPTION 'C3 wrote state for an invalid payment amount or base';
  END IF;

  -- Allocation expected remaining amount with five decimals.
  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_customer_payment(v_store,
      'c1000000-0000-4000-8000-000000000056'::UUID,
      jsonb_build_object(
        'id', 'c2000000-0000-4000-8000-000000000056',
        'customer_id', v_customer4, 'amount', 5, 'payment_method', 'CASH',
        'allocations', jsonb_build_array(jsonb_build_object(
          'invoice_id', v_invoice4, 'amount', 5,
          'expected_remaining_amount', '10.00001'
        ))
      ), v_device, v_token);
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  IF v_sqlstate IS DISTINCT FROM '22023' THEN
    RAISE EXCEPTION 'C3 accepted a five-decimal expected_remaining_amount: %', v_sqlstate;
  END IF;

  -- Supplier payment with a negative expected debt.
  PERFORM set_config('request.jwt.claim.sub', v_owner_auth::TEXT, TRUE);
  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_supplier_payment(v_store,
      'c1000000-0000-4000-8000-000000000057'::UUID,
      jsonb_build_object(
        'id', 'c2000000-0000-4000-8000-000000000057',
        'supplier_id', v_supplier, 'amount', 1, 'payment_method', 'CASH',
        'expected_supplier_debt', '-1'
      ), v_owner_device, v_owner_token);
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  IF v_sqlstate IS DISTINCT FROM '22023' THEN
    RAISE EXCEPTION 'C3 accepted a negative expected_supplier_debt: %', v_sqlstate;
  END IF;

  -- Price update with a negative expected price.
  v_sqlstate := NULL;
  BEGIN
    PERFORM public.process_product_price_update(v_store,
      'c1000000-0000-4000-8000-000000000058'::UUID,
      jsonb_build_object(
        'id', v_product,
        'expected_default_sale_price', '-1',
        'default_sale_price', 13
      ), v_owner_device, v_owner_token);
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  IF v_sqlstate IS DISTINCT FROM '22023' THEN
    RAISE EXCEPTION 'C3 accepted a negative expected sale price: %', v_sqlstate;
  END IF;
  IF EXISTS (SELECT 1 FROM public.supplier_payments
              WHERE id = 'c2000000-0000-4000-8000-000000000057')
     OR (SELECT default_sale_price FROM public.products WHERE id = v_product) IS DISTINCT FROM 12
     OR EXISTS (SELECT 1 FROM public.sync_conflicts
              WHERE operation_id IN ('c1000000-0000-4000-8000-000000000056',
                                     'c1000000-0000-4000-8000-000000000057',
                                     'c1000000-0000-4000-8000-000000000058')) THEN
    RAISE EXCEPTION 'C3 wrote state for an invalid supplier, allocation or price base';
  END IF;

  ---------------------------------------------------------------------------
  -- 13. Every conflict in this test is fully recorded.
  ---------------------------------------------------------------------------
  SELECT count(*) INTO v_count FROM public.sync_conflicts sc
   WHERE sc.store_id = v_store AND sc.operation_id IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.sync_conflict_events e
                      WHERE e.conflict_id = sc.id)
      ;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'C3 left % conflicts without a detection event', v_count;
  END IF;

  RAISE NOTICE 'PASS: C3 conflict production, durability, retry and security';
END
$c3_regression$;

-- ---------------------------------------------------------------------------
-- 16. Authenticated callers cannot reach the tokenless internal functions.
-- The grants are inspected and the three tokenless money and price functions
-- are called directly under the authenticated role; each call must fail with
-- insufficient_privilege before any business code runs.
-- ---------------------------------------------------------------------------
DO $c3_device_privileges$
DECLARE
  v_store UUID := 'c3000000-0000-4000-8000-000000000001';
  v_seller_auth UUID := 'c4000000-0000-4000-8000-000000000012';
BEGIN
  IF has_function_privilege('authenticated',
       'public.process_customer_payment(uuid,uuid,jsonb)', 'EXECUTE')
     OR has_function_privilege('authenticated',
       'public.process_supplier_payment(uuid,uuid,jsonb)', 'EXECUTE')
     OR has_function_privilege('authenticated',
       'public.process_product_price_update(uuid,uuid,jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C3 tokenless money or price RPC is executable by authenticated';
  END IF;
  IF has_function_privilege('anon',
       'public.process_customer_payment(uuid,uuid,jsonb)', 'EXECUTE')
     OR has_function_privilege('anon',
       'public.process_supplier_payment(uuid,uuid,jsonb)', 'EXECUTE')
     OR has_function_privilege('anon',
       'public.process_product_price_update(uuid,uuid,jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C3 tokenless money or price RPC is executable by anon';
  END IF;
  IF NOT has_function_privilege('authenticated',
       'public.process_customer_payment(uuid,uuid,jsonb,uuid,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated',
       'public.process_supplier_payment(uuid,uuid,jsonb,uuid,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated',
       'public.process_product_price_update(uuid,uuid,jsonb,uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C3 device-bound money or price RPC is missing an authenticated grant';
  END IF;
  IF has_function_privilege('authenticated',
       'public._c3_parse_nonneg_amount(text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'C3 amount parser is executable by authenticated';
  END IF;

  PERFORM set_config('request.jwt.claim.sub', v_seller_auth::TEXT, TRUE);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.process_customer_payment(v_store, gen_random_uuid(), '{}'::JSONB);
    RAISE EXCEPTION 'C3 direct tokenless customer payment call succeeded as authenticated';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  BEGIN
    PERFORM public.process_supplier_payment(v_store, gen_random_uuid(), '{}'::JSONB);
    RAISE EXCEPTION 'C3 direct tokenless supplier payment call succeeded as authenticated';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  BEGIN
    PERFORM public.process_product_price_update(v_store, gen_random_uuid(), '{}'::JSONB);
    RAISE EXCEPTION 'C3 direct tokenless price call succeeded as authenticated';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  EXECUTE 'RESET ROLE';

  RAISE NOTICE 'PASS: C3 device-bound overloads and internal function privileges';
END
$c3_device_privileges$;

ROLLBACK;
