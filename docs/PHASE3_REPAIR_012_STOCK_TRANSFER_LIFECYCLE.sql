-- Stage 3 / Phase 2: auditable, idempotent inter-warehouse transfer lifecycle.
-- Transfers preserve stock value: send moves Inventory -> Goods in Transit;
-- receipt moves Goods in Transit -> Inventory; cancellation returns only the
-- unreceived in-transit balance to the source warehouse.
BEGIN;

SELECT pg_advisory_xact_lock(hashtext('atack_plus:stage3:stock_transfer_lifecycle'));
LOCK TABLE public.stock,public.stock_movements,public.locations,public.products
  IN SHARE ROW EXCLUSIVE MODE;

INSERT INTO public.permissions(code,description)
VALUES('inventory.transfer','Create, send, receive and cancel inter-warehouse transfers')
ON CONFLICT(code) DO NOTHING;
INSERT INTO public.role_permissions(role_id,permission_id)
SELECT 'owner',id FROM public.permissions WHERE code='inventory.transfer'
ON CONFLICT(role_id,permission_id) DO NOTHING;

-- Extend the canonical movement vocabulary without weakening other checks.
DO $constraints$
DECLARE r RECORD;
BEGIN
  FOR r IN
    SELECT conname,pg_get_constraintdef(oid) AS definition
      FROM pg_constraint
     WHERE conrelid='public.stock_movements'::regclass AND contype='c'
       AND (pg_get_constraintdef(oid) ILIKE '%reference_type%'
            OR (pg_get_constraintdef(oid) ILIKE '%type%' AND pg_get_constraintdef(oid) NOT ILIKE '%reference_type%'))
  LOOP
    EXECUTE format('ALTER TABLE public.stock_movements DROP CONSTRAINT %I',r.conname);
  END LOOP;
END
$constraints$;
ALTER TABLE public.stock_movements
  ADD CONSTRAINT ck_stock_movements_type_transfer
    CHECK(type IN ('IN','OUT','ADJUSTMENT','RETURN_IN','RETURN_OUT','TRANSFER_OUT','TRANSFER_IN','TRANSFER_RETURN')),
  ADD CONSTRAINT ck_stock_movements_reference_transfer
    CHECK(reference_type IS NULL OR reference_type IN ('invoice','purchase','adjustment','return','transfer'));

CREATE TABLE public.stock_transfers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id UUID NOT NULL REFERENCES public.stores(id) ON DELETE RESTRICT,
  transfer_number TEXT NOT NULL,
  source_location_id TEXT NOT NULL,
  destination_location_id TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'DRAFT'
    CHECK(status IN ('DRAFT','SENT','IN_TRANSIT','PARTIALLY_RECEIVED','RECEIVED','CANCELLED')),
  reason TEXT NOT NULL,
  created_by UUID NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
  sent_by UUID REFERENCES public.users(id) ON DELETE RESTRICT,
  completed_by UUID REFERENCES public.users(id) ON DELETE RESTRICT,
  device_id UUID,
  operation_id UUID NOT NULL,
  sent_at TIMESTAMPTZ,
  completed_at TIMESTAMPTZ,
  cancelled_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT uq_stock_transfers_store_number UNIQUE(store_id,transfer_number),
  CONSTRAINT uq_stock_transfers_id_store UNIQUE(id,store_id),
  CONSTRAINT fk_stock_transfers_source_store FOREIGN KEY(source_location_id,store_id)
    REFERENCES public.locations(id,store_id) ON DELETE RESTRICT,
  CONSTRAINT fk_stock_transfers_destination_store FOREIGN KEY(destination_location_id,store_id)
    REFERENCES public.locations(id,store_id) ON DELETE RESTRICT,
  CONSTRAINT fk_stock_transfers_device_store FOREIGN KEY(device_id,store_id)
    REFERENCES public.devices(id,store_id) ON DELETE RESTRICT,
  CONSTRAINT fk_stock_transfers_operation FOREIGN KEY(store_id,operation_id)
    REFERENCES public.processed_operations(store_id,operation_id) ON DELETE RESTRICT,
  CONSTRAINT ck_stock_transfers_distinct_locations CHECK(source_location_id<>destination_location_id)
);
CREATE INDEX idx_stock_transfers_store_status ON public.stock_transfers(store_id,status,created_at DESC);
CREATE INDEX idx_stock_transfers_source ON public.stock_transfers(store_id,source_location_id,status);
CREATE INDEX idx_stock_transfers_destination ON public.stock_transfers(store_id,destination_location_id,status);

CREATE TABLE public.stock_transfer_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  transfer_id UUID NOT NULL,
  store_id UUID NOT NULL,
  product_id UUID NOT NULL,
  unit_id TEXT NOT NULL REFERENCES public.units(id) ON DELETE RESTRICT,
  quantity NUMERIC(18,4) NOT NULL CHECK(quantity>0),
  sent_quantity NUMERIC(18,4) NOT NULL DEFAULT 0 CHECK(sent_quantity>=0),
  received_quantity NUMERIC(18,4) NOT NULL DEFAULT 0 CHECK(received_quantity>=0),
  cancelled_quantity NUMERIC(18,4) NOT NULL DEFAULT 0 CHECK(cancelled_quantity>=0),
  cost_per_unit NUMERIC(18,4) NOT NULL DEFAULT 0 CHECK(cost_per_unit>=0),
  total_value NUMERIC(18,4) NOT NULL DEFAULT 0 CHECK(total_value>=0),
  created_by UUID NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT fk_stock_transfer_items_transfer_store FOREIGN KEY(transfer_id,store_id)
    REFERENCES public.stock_transfers(id,store_id) ON DELETE RESTRICT,
  CONSTRAINT fk_stock_transfer_items_product_store FOREIGN KEY(product_id,store_id)
    REFERENCES public.products(id,store_id) ON DELETE RESTRICT,
  CONSTRAINT uq_stock_transfer_items_product UNIQUE(transfer_id,product_id),
  CONSTRAINT ck_stock_transfer_item_quantities CHECK(
    sent_quantity<=quantity AND received_quantity<=sent_quantity
    AND cancelled_quantity<=sent_quantity-received_quantity
  ),
  CONSTRAINT uq_stock_transfer_items_id_store UNIQUE(id,store_id)
);
CREATE INDEX idx_stock_transfer_items_transfer ON public.stock_transfer_items(store_id,transfer_id);

CREATE TABLE public.stock_transfer_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  transfer_id UUID NOT NULL,
  store_id UUID NOT NULL,
  action TEXT NOT NULL CHECK(action IN ('CREATED','SENT','RECEIVED','CANCELLED')),
  operation_id UUID NOT NULL,
  device_id UUID NOT NULL,
  created_by UUID NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
  details JSONB NOT NULL DEFAULT '{}'::JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT fk_stock_transfer_events_transfer_store FOREIGN KEY(transfer_id,store_id)
    REFERENCES public.stock_transfers(id,store_id) ON DELETE RESTRICT,
  CONSTRAINT fk_stock_transfer_events_operation FOREIGN KEY(store_id,operation_id)
    REFERENCES public.processed_operations(store_id,operation_id) ON DELETE RESTRICT,
  CONSTRAINT fk_stock_transfer_events_device_store FOREIGN KEY(device_id,store_id)
    REFERENCES public.devices(id,store_id) ON DELETE RESTRICT,
  CONSTRAINT uq_stock_transfer_events_operation UNIQUE(store_id,operation_id)
);
CREATE INDEX idx_stock_transfer_events_transfer ON public.stock_transfer_events(store_id,transfer_id,created_at);

-- Extend the existing TRANSFER journal source contract to include both
-- purchase receipts (legacy accounting source) and immutable stock-transfer events.
-- Exactly one parent must resolve so a UUID collision cannot cross-link sources.
CREATE OR REPLACE FUNCTION public.validate_journal_source_same_store()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,public,pg_temp
AS $validate_transfer_journal_source$
DECLARE
  v_store UUID; v_count INTEGER; v_store_count INTEGER;
BEGIN
  IF (NEW.source_type IS NULL) <> (NEW.source_id IS NULL) THEN
    RAISE EXCEPTION 'Journal source type and source ID must both be NULL or both be set';
  END IF;
  IF NEW.source_type IS NULL THEN RETURN NEW; END IF;
  CASE NEW.source_type
    WHEN 'SALE' THEN
      SELECT store_id INTO v_store FROM public.invoices WHERE id=NEW.source_id AND type='SALE' FOR SHARE;
    WHEN 'PURCHASE' THEN
      SELECT store_id INTO v_store FROM public.purchases WHERE id=NEW.source_id FOR SHARE;
    WHEN 'EXPENSE' THEN
      SELECT store_id INTO v_store FROM public.expenses WHERE id=NEW.source_id FOR SHARE;
    WHEN 'REVENUE' THEN
      SELECT store_id INTO v_store FROM public.revenues WHERE id=NEW.source_id FOR SHARE;
    WHEN 'TRANSFER' THEN
      PERFORM 1 FROM public.purchase_receipts WHERE id=NEW.source_id FOR SHARE;
      PERFORM 1 FROM public.stock_transfer_events WHERE id=NEW.source_id FOR SHARE;
      SELECT COUNT(*),COUNT(DISTINCT store_id) INTO v_count,v_store_count
        FROM (
          SELECT store_id FROM public.purchase_receipts WHERE id=NEW.source_id
          UNION ALL
          SELECT store_id FROM public.stock_transfer_events WHERE id=NEW.source_id
        ) AS transfer_sources;
      IF v_count<>1 OR v_store_count<>1 THEN
        RAISE EXCEPTION 'Journal transfer source must resolve to exactly one receipt or stock-transfer event';
      END IF;
      SELECT store_id INTO v_store FROM (
        SELECT store_id FROM public.purchase_receipts WHERE id=NEW.source_id
        UNION ALL
        SELECT store_id FROM public.stock_transfer_events WHERE id=NEW.source_id
      ) AS transfer_sources LIMIT 1;
    WHEN 'RETURN' THEN
      PERFORM 1 FROM public.sales_returns WHERE id=NEW.source_id FOR SHARE;
      PERFORM 1 FROM public.purchase_returns WHERE id=NEW.source_id FOR SHARE;
      SELECT COUNT(*),COUNT(DISTINCT store_id) INTO v_count,v_store_count
        FROM (
          SELECT store_id FROM public.sales_returns WHERE id=NEW.source_id
          UNION ALL
          SELECT store_id FROM public.purchase_returns WHERE id=NEW.source_id
        ) AS return_sources;
      IF v_count<>1 OR v_store_count<>1 THEN
        RAISE EXCEPTION 'Journal return source must resolve to exactly one return record';
      END IF;
      SELECT store_id INTO v_store FROM (
        SELECT store_id FROM public.sales_returns WHERE id=NEW.source_id
        UNION ALL
        SELECT store_id FROM public.purchase_returns WHERE id=NEW.source_id
      ) AS return_sources LIMIT 1;
    WHEN 'RETURN_SETTLEMENT' THEN
      SELECT store_id INTO v_store FROM public.sales_returns
       WHERE id=NEW.source_id AND refund_method='OWNER_SETTLEMENT'
         AND settled_amount>0 FOR SHARE;
    WHEN 'PAYMENT' THEN
      PERFORM 1 FROM public.customer_payments WHERE id=NEW.source_id FOR SHARE;
      PERFORM 1 FROM public.supplier_payments WHERE id=NEW.source_id FOR SHARE;
      SELECT COUNT(*),COUNT(DISTINCT store_id) INTO v_count,v_store_count
        FROM (
          SELECT c.store_id FROM public.customer_payments cp JOIN public.customers c ON c.id=cp.customer_id
           WHERE cp.id=NEW.source_id
          UNION ALL
          SELECT s.store_id FROM public.supplier_payments sp JOIN public.suppliers s ON s.id=sp.supplier_id
           WHERE sp.id=NEW.source_id
        ) AS payment_sources;
      IF v_count<>1 OR v_store_count<>1 THEN
        RAISE EXCEPTION 'Journal payment source must resolve to exactly one payment record';
      END IF;
      SELECT store_id INTO v_store FROM (
        SELECT c.store_id FROM public.customer_payments cp JOIN public.customers c ON c.id=cp.customer_id
         WHERE cp.id=NEW.source_id
        UNION ALL
        SELECT s.store_id FROM public.supplier_payments sp JOIN public.suppliers s ON s.id=sp.supplier_id
         WHERE sp.id=NEW.source_id
      ) AS payment_sources LIMIT 1;
    WHEN 'ADJUSTMENT' THEN
      PERFORM 1 FROM public.stock_adjustments WHERE id=NEW.source_id FOR SHARE;
      PERFORM 1 FROM public.purchase_amendments WHERE id=NEW.source_id FOR SHARE;
      PERFORM 1 FROM public.purchase_closures WHERE id=NEW.source_id FOR SHARE;
      SELECT COUNT(*),COUNT(DISTINCT store_id) INTO v_count,v_store_count
        FROM (
          SELECT store_id FROM public.stock_adjustments WHERE id=NEW.source_id
          UNION ALL
          SELECT store_id FROM public.purchase_amendments WHERE id=NEW.source_id
          UNION ALL
          SELECT store_id FROM public.purchase_closures WHERE id=NEW.source_id
        ) AS adjustment_sources;
      IF v_count<>1 OR v_store_count<>1 THEN
        RAISE EXCEPTION 'Journal adjustment source must resolve to exactly one adjustment record';
      END IF;
      SELECT store_id INTO v_store FROM (
        SELECT store_id FROM public.stock_adjustments WHERE id=NEW.source_id
        UNION ALL
        SELECT store_id FROM public.purchase_amendments WHERE id=NEW.source_id
        UNION ALL
        SELECT store_id FROM public.purchase_closures WHERE id=NEW.source_id
      ) AS adjustment_sources LIMIT 1;
    ELSE
      RAISE EXCEPTION 'Unsupported journal source type %',NEW.source_type;
  END CASE;
  IF v_store IS NULL OR v_store IS DISTINCT FROM NEW.store_id THEN
    RAISE EXCEPTION 'Journal source must belong to the journal store';
  END IF;
  RETURN NEW;
END;
$validate_transfer_journal_source$;

-- Owner-only read model. Mutations are exclusively through SECURITY DEFINER RPCs.
ALTER TABLE public.stock_transfers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stock_transfer_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stock_transfer_events ENABLE ROW LEVEL SECURITY;
CREATE POLICY stock_transfers_owner_read ON public.stock_transfers
  FOR SELECT TO authenticated USING(store_id=public.current_user_store_id()
    AND public.has_store_permission(store_id,'inventory.transfer'));
CREATE POLICY stock_transfer_items_owner_read ON public.stock_transfer_items
  FOR SELECT TO authenticated USING(store_id=public.current_user_store_id()
    AND public.has_store_permission(store_id,'inventory.transfer'));
CREATE POLICY stock_transfer_events_owner_read ON public.stock_transfer_events
  FOR SELECT TO authenticated USING(store_id=public.current_user_store_id()
    AND public.has_store_permission(store_id,'inventory.transfer'));
REVOKE ALL ON public.stock_transfers,public.stock_transfer_items,public.stock_transfer_events
  FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.stock_transfers,public.stock_transfer_items,public.stock_transfer_events TO authenticated;

-- Sync and audit triggers are fail-closed and share the existing store cursor.
CREATE TRIGGER trg_stock_transfers_change_log AFTER INSERT OR UPDATE ON public.stock_transfers
  FOR EACH ROW EXECUTE FUNCTION public.trg_log_change();
CREATE TRIGGER trg_stock_transfer_items_change_log AFTER INSERT OR UPDATE ON public.stock_transfer_items
  FOR EACH ROW EXECUTE FUNCTION public.trg_log_change();
CREATE TRIGGER trg_stock_transfer_events_change_log AFTER INSERT ON public.stock_transfer_events
  FOR EACH ROW EXECUTE FUNCTION public.trg_log_change();

CREATE TRIGGER trg_audit_stock_transfers AFTER INSERT OR UPDATE OR DELETE ON public.stock_transfers
  FOR EACH ROW EXECUTE FUNCTION public.audit_business_row_change();
CREATE TRIGGER trg_audit_stock_transfer_items AFTER INSERT OR UPDATE OR DELETE ON public.stock_transfer_items
  FOR EACH ROW EXECUTE FUNCTION public.audit_business_row_change();
CREATE TRIGGER trg_audit_stock_transfer_events AFTER INSERT ON public.stock_transfer_events
  FOR EACH ROW EXECUTE FUNCTION public.audit_business_row_change();

-- A warehouse with an outstanding sent balance cannot be deactivated.
CREATE OR REPLACE FUNCTION public.guard_transfer_warehouse_deactivation()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,public,pg_temp
AS $guard_transfer_warehouse$
BEGIN
  IF OLD.is_active AND NOT NEW.is_active AND EXISTS(
    SELECT 1 FROM public.stock_transfers t
     WHERE t.store_id=OLD.store_id
       AND t.status IN ('SENT','IN_TRANSIT','PARTIALLY_RECEIVED')
       AND (t.source_location_id=OLD.id OR t.destination_location_id=OLD.id)
  ) THEN
    RAISE EXCEPTION 'Warehouse has an unresolved stock transfer' USING ERRCODE='23514';
  END IF;
  RETURN NEW;
END;
$guard_transfer_warehouse$;
CREATE TRIGGER trg_guard_transfer_warehouse_deactivation
BEFORE UPDATE OF is_active ON public.locations
FOR EACH ROW EXECUTE FUNCTION public.guard_transfer_warehouse_deactivation();

-- Guard immutable transfer identity, legal lifecycle transitions and append-only history.
CREATE OR REPLACE FUNCTION public.guard_stock_transfer_mutation()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,public,pg_temp
AS $guard_transfer_mutation$
DECLARE v_status TEXT;
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'Stock transfer business history cannot be physically deleted' USING ERRCODE='23514';
  END IF;
  IF TG_TABLE_NAME='stock_transfer_events' THEN
    RAISE EXCEPTION 'Stock transfer events are immutable' USING ERRCODE='23514';
  ELSIF TG_TABLE_NAME='stock_transfers' THEN
    IF NEW.id IS DISTINCT FROM OLD.id OR NEW.store_id IS DISTINCT FROM OLD.store_id
       OR NEW.transfer_number IS DISTINCT FROM OLD.transfer_number
       OR NEW.source_location_id IS DISTINCT FROM OLD.source_location_id
       OR NEW.destination_location_id IS DISTINCT FROM OLD.destination_location_id
       OR NEW.reason IS DISTINCT FROM OLD.reason OR NEW.created_by IS DISTINCT FROM OLD.created_by
       OR NEW.device_id IS DISTINCT FROM OLD.device_id OR NEW.operation_id IS DISTINCT FROM OLD.operation_id THEN
      RAISE EXCEPTION 'Transfer identity and source/destination are immutable after creation' USING ERRCODE='23514';
    END IF;
    IF NOT (
      (OLD.status='DRAFT' AND NEW.status IN ('IN_TRANSIT','CANCELLED'))
      OR (OLD.status='IN_TRANSIT' AND NEW.status IN ('PARTIALLY_RECEIVED','RECEIVED','CANCELLED'))
      OR (OLD.status='PARTIALLY_RECEIVED' AND NEW.status IN ('PARTIALLY_RECEIVED','RECEIVED','CANCELLED'))
      OR OLD.status=NEW.status
    ) THEN
      RAISE EXCEPTION 'Invalid stock transfer state transition % -> %',OLD.status,NEW.status USING ERRCODE='23514';
    END IF;
  ELSIF TG_TABLE_NAME='stock_transfer_items' THEN
    IF NEW.id IS DISTINCT FROM OLD.id OR NEW.transfer_id IS DISTINCT FROM OLD.transfer_id
       OR NEW.store_id IS DISTINCT FROM OLD.store_id OR NEW.product_id IS DISTINCT FROM OLD.product_id
       OR NEW.unit_id IS DISTINCT FROM OLD.unit_id OR NEW.quantity IS DISTINCT FROM OLD.quantity
       OR NEW.created_by IS DISTINCT FROM OLD.created_by THEN
      RAISE EXCEPTION 'Transfer item identity and requested quantity are immutable' USING ERRCODE='23514';
    END IF;
    SELECT status INTO v_status FROM public.stock_transfers
     WHERE id=OLD.transfer_id AND store_id=OLD.store_id;
    IF NEW.sent_quantity IS DISTINCT FROM OLD.sent_quantity AND v_status<>'DRAFT' THEN
      RAISE EXCEPTION 'Sent quantity can only be fixed while sending a draft transfer' USING ERRCODE='23514';
    END IF;
    IF (NEW.cost_per_unit IS DISTINCT FROM OLD.cost_per_unit
        OR NEW.total_value IS DISTINCT FROM OLD.total_value) AND v_status<>'DRAFT' THEN
      RAISE EXCEPTION 'Transfer valuation can only be fixed while sending a draft transfer' USING ERRCODE='23514';
    END IF;
    IF (NEW.received_quantity IS DISTINCT FROM OLD.received_quantity)
       AND v_status NOT IN ('IN_TRANSIT','PARTIALLY_RECEIVED') THEN
      RAISE EXCEPTION 'Receipt quantity can change only while transfer is in transit' USING ERRCODE='23514';
    END IF;
    IF (NEW.cancelled_quantity IS DISTINCT FROM OLD.cancelled_quantity)
       AND v_status NOT IN ('IN_TRANSIT','PARTIALLY_RECEIVED') THEN
      RAISE EXCEPTION 'Cancelled quantity can change only while transfer is in transit' USING ERRCODE='23514';
    END IF;
    IF NEW.sent_quantity<OLD.sent_quantity OR NEW.received_quantity<OLD.received_quantity
       OR NEW.cancelled_quantity<OLD.cancelled_quantity
       OR NEW.sent_quantity>NEW.quantity OR NEW.received_quantity>NEW.sent_quantity
       OR NEW.cancelled_quantity>NEW.sent_quantity-NEW.received_quantity THEN
      RAISE EXCEPTION 'Transfer quantities must be monotonic and within sent quantity' USING ERRCODE='23514';
    END IF;
  END IF;
  RETURN NEW;
END;
$guard_transfer_mutation$;
CREATE TRIGGER trg_guard_stock_transfers_update BEFORE UPDATE ON public.stock_transfers
  FOR EACH ROW EXECUTE FUNCTION public.guard_stock_transfer_mutation();
CREATE TRIGGER trg_guard_stock_transfers_delete BEFORE DELETE ON public.stock_transfers
  FOR EACH ROW EXECUTE FUNCTION public.guard_stock_transfer_mutation();
CREATE TRIGGER trg_guard_stock_transfer_items_update BEFORE UPDATE ON public.stock_transfer_items
  FOR EACH ROW EXECUTE FUNCTION public.guard_stock_transfer_mutation();
CREATE TRIGGER trg_guard_stock_transfer_items_delete BEFORE DELETE ON public.stock_transfer_items
  FOR EACH ROW EXECUTE FUNCTION public.guard_stock_transfer_mutation();
CREATE TRIGGER trg_guard_stock_transfer_events_update BEFORE UPDATE ON public.stock_transfer_events
  FOR EACH ROW EXECUTE FUNCTION public.guard_stock_transfer_mutation();
CREATE TRIGGER trg_guard_stock_transfer_events_delete BEFORE DELETE ON public.stock_transfer_events
  FOR EACH ROW EXECUTE FUNCTION public.guard_stock_transfer_mutation();
REVOKE ALL ON FUNCTION public.guard_stock_transfer_mutation() FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public._assert_transfer_device(p_store_id UUID,p_payload JSONB)
RETURNS UUID LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,public,pg_temp
AS $assert_transfer_device$
DECLARE v_device UUID;
BEGIN
  IF NULLIF(p_payload->>'device_id','') IS NULL OR NULLIF(p_payload->>'device_token','') IS NULL THEN
    RAISE EXCEPTION 'A registered device credential is required for stock transfer operations' USING ERRCODE='42501';
  END IF;
  v_device:=(p_payload->>'device_id')::UUID;
  PERFORM public.assert_sync_device_credential(p_store_id,v_device::TEXT,p_payload->>'device_token');
  RETURN v_device;
END;
$assert_transfer_device$;

CREATE OR REPLACE FUNCTION public.create_stock_transfer(
  p_store_id UUID,p_operation_id UUID,p_payload JSONB
) RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,extensions,public,pg_temp
AS $create_transfer$
DECLARE
  v_user UUID; v_replay BOOLEAN; v_id UUID:=(p_payload->>'id')::UUID;
  v_source TEXT; v_destination TEXT; v_reason TEXT;
  v_device UUID; v_item JSONB; v_product UUID; v_unit TEXT; v_qty NUMERIC(18,4);
  v_primary TEXT; v_active BOOLEAN; v_count INTEGER:=0; v_number TEXT;
BEGIN
  SELECT c.app_user_id,c.already_processed INTO v_user,v_replay
    FROM public._claim_business_operation(p_store_id,p_operation_id,'stock_transfer_create',
      v_id,p_payload-'device_token','inventory.transfer') c;
  v_device:=public._assert_transfer_device(p_store_id,p_payload);
  IF v_replay THEN RETURN jsonb_build_object('success',TRUE,'replayed',TRUE,'transfer_id',v_id); END IF;
  v_source:=public.resolve_store_location_id(p_store_id,p_payload->>'source_location_id');
  v_destination:=public.resolve_store_location_id(p_store_id,p_payload->>'destination_location_id');
  IF v_source=v_destination THEN RAISE EXCEPTION 'Source and destination warehouses must differ'; END IF;
  v_reason:=NULLIF(BTRIM(p_payload->>'reason'),'');
  IF v_reason IS NULL THEN RAISE EXCEPTION 'Transfer reason is required'; END IF;
  IF jsonb_typeof(p_payload->'items')<>'array' OR jsonb_array_length(p_payload->'items')=0 THEN
    RAISE EXCEPTION 'At least one transfer item is required';
  END IF;
  v_number:=COALESCE(NULLIF(BTRIM(p_payload->>'transfer_number'),''),'TR-'||to_char(NOW(),'YYYYMMDD')||'-'||right(replace(v_id::TEXT,'-',''),8));
  INSERT INTO public.stock_transfers(id,store_id,transfer_number,source_location_id,destination_location_id,
    reason,created_by,device_id,operation_id)
  VALUES(v_id,p_store_id,v_number,v_source,v_destination,v_reason,v_user,v_device,p_operation_id);
  FOR v_item IN SELECT value FROM jsonb_array_elements(p_payload->'items')
  LOOP
    v_product:=(v_item->>'product_id')::UUID;
    v_qty:=(v_item->>'quantity')::NUMERIC;
    v_unit:=v_item->>'unit_id';
    IF v_qty IS NULL OR v_qty<=0 THEN RAISE EXCEPTION 'Transfer quantity must be positive'; END IF;
    SELECT primary_unit_id INTO v_primary FROM public.products
     WHERE id=v_product AND store_id=p_store_id AND is_active AND deleted_at IS NULL FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Transfer product is inactive or belongs to another store'; END IF;
    IF v_unit IS DISTINCT FROM v_primary THEN
      RAISE EXCEPTION 'Transfers must use the product primary unit (%)',v_primary;
    END IF;
    INSERT INTO public.stock_transfer_items(transfer_id,store_id,product_id,unit_id,quantity,created_by)
    VALUES(v_id,p_store_id,v_product,v_unit,v_qty,v_user);
    v_count:=v_count+1;
  END LOOP;
  INSERT INTO public.stock_transfer_events(transfer_id,store_id,action,operation_id,device_id,created_by,details)
  VALUES(v_id,p_store_id,'CREATED',p_operation_id,v_device,v_user,
    jsonb_build_object('source_location_id',v_source,'destination_location_id',v_destination,'items',v_count,'reason',v_reason));
  RETURN jsonb_build_object('success',TRUE,'replayed',FALSE,'transfer_id',v_id,'status','DRAFT');
END;
$create_transfer$;

CREATE OR REPLACE FUNCTION public.send_stock_transfer(
  p_store_id UUID,p_operation_id UUID,p_payload JSONB
) RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,extensions,public,pg_temp
AS $send_transfer$
DECLARE
  v_user UUID; v_replay BOOLEAN; v_transfer UUID:=(p_payload->>'transfer_id')::UUID;
  v_device UUID; v_header public.stock_transfers%ROWTYPE; v_item RECORD;
  v_stock_id UUID; v_stock_qty NUMERIC(18,4); v_reserved NUMERIC(18,4);
  v_cost NUMERIC(18,4); v_value NUMERIC(18,4):=0; v_event UUID;
  v_lines JSONB;
BEGIN
  SELECT c.app_user_id,c.already_processed INTO v_user,v_replay
    FROM public._claim_business_operation(p_store_id,p_operation_id,'stock_transfer_send',
      v_transfer,p_payload-'device_token','inventory.transfer') c;
  v_device:=public._assert_transfer_device(p_store_id,p_payload);
  IF v_replay THEN RETURN jsonb_build_object('success',TRUE,'replayed',TRUE,'transfer_id',v_transfer); END IF;
  SELECT * INTO v_header FROM public.stock_transfers
   WHERE id=v_transfer AND store_id=p_store_id FOR UPDATE;
  IF NOT FOUND OR v_header.status<>'DRAFT' THEN RAISE EXCEPTION 'Only a draft transfer can be sent'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.locations WHERE id=v_header.source_location_id
                 AND store_id=p_store_id AND is_active)
     OR NOT EXISTS(SELECT 1 FROM public.locations WHERE id=v_header.destination_location_id
                    AND store_id=p_store_id AND is_active) THEN
    RAISE EXCEPTION 'Both transfer warehouses must remain active at dispatch';
  END IF;

  FOR v_item IN SELECT i.* FROM public.stock_transfer_items i
    WHERE i.transfer_id=v_transfer AND i.store_id=p_store_id ORDER BY i.product_id FOR UPDATE
  LOOP
    INSERT INTO public.stock(product_id,store_id,location_id,quantity,reserved_quantity)
    VALUES(v_item.product_id,p_store_id,v_header.source_location_id,0,0)
    ON CONFLICT(product_id,location_id) DO NOTHING;
    SELECT id,quantity,reserved_quantity INTO v_stock_id,v_stock_qty,v_reserved
      FROM public.stock WHERE product_id=v_item.product_id AND store_id=p_store_id
       AND location_id=v_header.source_location_id FOR UPDATE;
    IF v_stock_qty-v_reserved<v_item.quantity THEN
      RAISE EXCEPTION 'Insufficient unreserved stock for product %',v_item.product_id USING ERRCODE='23514';
    END IF;
    SELECT cost_price INTO v_cost FROM public.products WHERE id=v_item.product_id AND store_id=p_store_id;
    v_cost:=COALESCE(v_cost,0);
    UPDATE public.stock SET quantity=quantity-v_item.quantity WHERE id=v_stock_id;
    UPDATE public.stock_transfer_items SET sent_quantity=quantity,cost_per_unit=v_cost,
      total_value=round(quantity*v_cost,4) WHERE id=v_item.id;
    INSERT INTO public.stock_movements(store_id,product_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
      reference_id,reference_type,reason,user_id)
    VALUES(p_store_id,v_item.product_id,v_header.source_location_id,'TRANSFER_OUT',v_item.quantity,v_item.unit_id,
      v_cost,round(v_item.quantity*v_cost,4),v_transfer,'transfer','Transfer sent: '||v_header.reason,v_user);
    v_value:=v_value+round(v_item.quantity*v_cost,4);
  END LOOP;
  UPDATE public.stock_transfers SET status='IN_TRANSIT',sent_by=v_user,sent_at=NOW(),updated_at=NOW()
   WHERE id=v_transfer AND store_id=p_store_id;
  v_event:=gen_random_uuid();
  INSERT INTO public.stock_transfer_events(id,transfer_id,store_id,action,operation_id,device_id,created_by,details)
  VALUES(v_event,v_transfer,p_store_id,'SENT',p_operation_id,v_device,v_user,
    jsonb_build_object('total_value',v_value,'items',(SELECT COUNT(*) FROM public.stock_transfer_items WHERE transfer_id=v_transfer)));
  IF v_value>0 THEN
    v_lines:=jsonb_build_array(
      jsonb_build_object('account_code','1210','entry_type','DEBIT','amount',v_value,'description','Goods in transit'),
      jsonb_build_object('account_code','1200','entry_type','CREDIT','amount',v_value,'description','Inventory dispatched')
    );
    PERFORM public._post_journal_entry(p_store_id,'TRANSFER',v_event,'Stock transfer sent '||v_header.transfer_number,v_user,v_lines,NOW());
  END IF;
  RETURN jsonb_build_object('success',TRUE,'replayed',FALSE,'transfer_id',v_transfer,'status','IN_TRANSIT','transferred_value',v_value);
END;
$send_transfer$;

CREATE OR REPLACE FUNCTION public.receive_stock_transfer(
  p_store_id UUID,p_operation_id UUID,p_payload JSONB
) RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,extensions,public,pg_temp
AS $receive_transfer$
DECLARE
  v_user UUID; v_replay BOOLEAN; v_transfer UUID:=(p_payload->>'transfer_id')::UUID;
  v_device UUID; v_header public.stock_transfers%ROWTYPE; v_line JSONB; v_item public.stock_transfer_items%ROWTYPE;
  v_qty NUMERIC(18,4); v_stock_id UUID; v_value NUMERIC(18,4):=0; v_event UUID; v_lines JSONB;
  v_count INTEGER:=0;
BEGIN
  SELECT c.app_user_id,c.already_processed INTO v_user,v_replay
    FROM public._claim_business_operation(p_store_id,p_operation_id,'stock_transfer_receive',
      v_transfer,p_payload-'device_token','inventory.transfer') c;
  v_device:=public._assert_transfer_device(p_store_id,p_payload);
  IF v_replay THEN RETURN jsonb_build_object('success',TRUE,'replayed',TRUE,'transfer_id',v_transfer); END IF;
  SELECT * INTO v_header FROM public.stock_transfers
   WHERE id=v_transfer AND store_id=p_store_id FOR UPDATE;
  IF NOT FOUND OR v_header.status NOT IN ('IN_TRANSIT','PARTIALLY_RECEIVED') THEN
    RAISE EXCEPTION 'Transfer is not awaiting receipt';
  END IF;
  IF jsonb_typeof(p_payload->'items')<>'array' OR jsonb_array_length(p_payload->'items')=0 THEN
    RAISE EXCEPTION 'At least one receipt item is required';
  END IF;
  IF EXISTS(
    SELECT 1 FROM jsonb_array_elements(p_payload->'items') AS x(value)
     GROUP BY value->>'transfer_item_id' HAVING COUNT(*)>1
  ) THEN
    RAISE EXCEPTION 'A transfer item may appear only once in a receipt request';
  END IF;
  FOR v_line IN SELECT value FROM jsonb_array_elements(p_payload->'items')
  LOOP
    SELECT * INTO v_item FROM public.stock_transfer_items
     WHERE id=(v_line->>'transfer_item_id')::UUID AND transfer_id=v_transfer AND store_id=p_store_id
     FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Transfer item does not belong to this transfer'; END IF;
    v_qty:=(v_line->>'quantity')::NUMERIC;
    IF v_qty IS NULL OR v_qty<=0 OR v_item.received_quantity+v_qty>v_item.sent_quantity-v_item.cancelled_quantity THEN
      RAISE EXCEPTION 'Receipt quantity exceeds the outstanding sent quantity for item %',v_item.id;
    END IF;
    INSERT INTO public.stock(product_id,store_id,location_id,quantity,reserved_quantity)
    VALUES(v_item.product_id,p_store_id,v_header.destination_location_id,0,0)
    ON CONFLICT(product_id,location_id) DO NOTHING;
    SELECT id INTO v_stock_id FROM public.stock WHERE product_id=v_item.product_id AND store_id=p_store_id
      AND location_id=v_header.destination_location_id FOR UPDATE;
    UPDATE public.stock SET quantity=quantity+v_qty WHERE id=v_stock_id;
    INSERT INTO public.stock_movements(store_id,product_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
      reference_id,reference_type,reason,user_id)
    VALUES(p_store_id,v_item.product_id,v_header.destination_location_id,'TRANSFER_IN',v_qty,v_item.unit_id,
      v_item.cost_per_unit,round(v_qty*v_item.cost_per_unit,4),v_transfer,'transfer','Transfer received: '||v_header.reason,v_user);
    UPDATE public.stock_transfer_items SET received_quantity=received_quantity+v_qty WHERE id=v_item.id;
    v_value:=v_value+round(v_qty*v_item.cost_per_unit,4);
    v_count:=v_count+1;
  END LOOP;
  UPDATE public.stock_transfers t SET
    status=CASE WHEN NOT EXISTS(
      SELECT 1 FROM public.stock_transfer_items i WHERE i.transfer_id=v_transfer
       AND i.received_quantity+i.cancelled_quantity<i.sent_quantity
    ) THEN 'RECEIVED' ELSE 'PARTIALLY_RECEIVED' END,
    completed_by=CASE WHEN NOT EXISTS(
      SELECT 1 FROM public.stock_transfer_items i WHERE i.transfer_id=v_transfer
       AND i.received_quantity+i.cancelled_quantity<i.sent_quantity
    ) THEN v_user ELSE completed_by END,
    completed_at=CASE WHEN NOT EXISTS(
      SELECT 1 FROM public.stock_transfer_items i WHERE i.transfer_id=v_transfer
       AND i.received_quantity+i.cancelled_quantity<i.sent_quantity
    ) THEN NOW() ELSE completed_at END,
    updated_at=NOW()
   WHERE t.id=v_transfer AND t.store_id=p_store_id;
  v_event:=gen_random_uuid();
  INSERT INTO public.stock_transfer_events(id,transfer_id,store_id,action,operation_id,device_id,created_by,details)
  VALUES(v_event,v_transfer,p_store_id,'RECEIVED',p_operation_id,v_device,v_user,
    jsonb_build_object('received_value',v_value,'item_count',v_count,'items',p_payload->'items'));
  IF v_value>0 THEN
    v_lines:=jsonb_build_array(
      jsonb_build_object('account_code','1200','entry_type','DEBIT','amount',v_value,'description','Inventory received'),
      jsonb_build_object('account_code','1210','entry_type','CREDIT','amount',v_value,'description','Goods in transit cleared')
    );
    PERFORM public._post_journal_entry(p_store_id,'TRANSFER',v_event,'Stock transfer receipt '||v_header.transfer_number,v_user,v_lines,NOW());
  END IF;
  RETURN jsonb_build_object('success',TRUE,'replayed',FALSE,'transfer_id',v_transfer,
    'status',(SELECT status FROM public.stock_transfers WHERE id=v_transfer),'received_value',v_value);
END;
$receive_transfer$;

CREATE OR REPLACE FUNCTION public.cancel_stock_transfer(
  p_store_id UUID,p_operation_id UUID,p_payload JSONB
) RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,extensions,public,pg_temp
AS $cancel_transfer$
DECLARE
  v_user UUID; v_replay BOOLEAN; v_transfer UUID:=(p_payload->>'transfer_id')::UUID;
  v_device UUID; v_header public.stock_transfers%ROWTYPE; v_item RECORD;
  v_stock_id UUID; v_return_qty NUMERIC(18,4); v_value NUMERIC(18,4):=0; v_event UUID; v_lines JSONB;
BEGIN
  SELECT c.app_user_id,c.already_processed INTO v_user,v_replay
    FROM public._claim_business_operation(p_store_id,p_operation_id,'stock_transfer_cancel',
      v_transfer,p_payload-'device_token','inventory.transfer') c;
  v_device:=public._assert_transfer_device(p_store_id,p_payload);
  IF v_replay THEN RETURN jsonb_build_object('success',TRUE,'replayed',TRUE,'transfer_id',v_transfer); END IF;
  SELECT * INTO v_header FROM public.stock_transfers
   WHERE id=v_transfer AND store_id=p_store_id FOR UPDATE;
  IF NOT FOUND OR v_header.status NOT IN ('DRAFT','IN_TRANSIT','PARTIALLY_RECEIVED') THEN
    RAISE EXCEPTION 'Only draft or unresolved in-transit transfers can be cancelled';
  END IF;
  IF v_header.status='DRAFT' THEN
    UPDATE public.stock_transfers SET status='CANCELLED',completed_by=v_user,cancelled_at=NOW(),updated_at=NOW()
     WHERE id=v_transfer AND store_id=p_store_id;
  ELSE
    FOR v_item IN SELECT * FROM public.stock_transfer_items
      WHERE transfer_id=v_transfer AND store_id=p_store_id ORDER BY product_id FOR UPDATE
    LOOP
      v_return_qty:=v_item.sent_quantity-v_item.received_quantity-v_item.cancelled_quantity;
      IF v_return_qty>0 THEN
        INSERT INTO public.stock(product_id,store_id,location_id,quantity,reserved_quantity)
        VALUES(v_item.product_id,p_store_id,v_header.source_location_id,0,0)
        ON CONFLICT(product_id,location_id) DO NOTHING;
        SELECT id INTO v_stock_id FROM public.stock WHERE product_id=v_item.product_id AND store_id=p_store_id
          AND location_id=v_header.source_location_id FOR UPDATE;
        UPDATE public.stock SET quantity=quantity+v_return_qty WHERE id=v_stock_id;
        INSERT INTO public.stock_movements(store_id,product_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
          reference_id,reference_type,reason,user_id)
        VALUES(p_store_id,v_item.product_id,v_header.source_location_id,'TRANSFER_RETURN',v_return_qty,v_item.unit_id,
          v_item.cost_per_unit,round(v_return_qty*v_item.cost_per_unit,4),v_transfer,'transfer',
          'Unreceived transfer quantity returned: '||v_header.reason,v_user);
        UPDATE public.stock_transfer_items SET cancelled_quantity=cancelled_quantity+v_return_qty WHERE id=v_item.id;
        v_value:=v_value+round(v_return_qty*v_item.cost_per_unit,4);
      END IF;
    END LOOP;
    UPDATE public.stock_transfers SET status='CANCELLED',completed_by=v_user,cancelled_at=NOW(),updated_at=NOW()
     WHERE id=v_transfer AND store_id=p_store_id;
  END IF;
  v_event:=gen_random_uuid();
  INSERT INTO public.stock_transfer_events(id,transfer_id,store_id,action,operation_id,device_id,created_by,details)
  VALUES(v_event,v_transfer,p_store_id,'CANCELLED',p_operation_id,v_device,v_user,
    jsonb_build_object('returned_to_source_value',v_value));
  IF v_value>0 THEN
    v_lines:=jsonb_build_array(
      jsonb_build_object('account_code','1200','entry_type','DEBIT','amount',v_value,'description','Unreceived goods returned to source inventory'),
      jsonb_build_object('account_code','1210','entry_type','CREDIT','amount',v_value,'description','Goods in transit reversed')
    );
    PERFORM public._post_journal_entry(p_store_id,'TRANSFER',v_event,'Stock transfer cancellation '||v_header.transfer_number,v_user,v_lines,NOW());
  END IF;
  RETURN jsonb_build_object('success',TRUE,'replayed',FALSE,'transfer_id',v_transfer,'status','CANCELLED',
    'returned_to_source_value',v_value);
END;
$cancel_transfer$;

REVOKE ALL ON FUNCTION public._assert_transfer_device(UUID,JSONB) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.guard_transfer_warehouse_deactivation() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.create_stock_transfer(UUID,UUID,JSONB) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.send_stock_transfer(UUID,UUID,JSONB) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.receive_stock_transfer(UUID,UUID,JSONB) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.cancel_stock_transfer(UUID,UUID,JSONB) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.create_stock_transfer(UUID,UUID,JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.send_stock_transfer(UUID,UUID,JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.receive_stock_transfer(UUID,UUID,JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_stock_transfer(UUID,UUID,JSONB) TO authenticated;

COMMIT;
