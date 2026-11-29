-- Stage 7: owner/seller authorization, controlled sale discounts and price audit.
-- This migration is CI-only until a separately approved persistent deployment.
BEGIN;

CREATE TABLE IF NOT EXISTS public.product_seller_discount_limits (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id UUID NOT NULL REFERENCES public.stores(id),
  product_id UUID NOT NULL UNIQUE REFERENCES public.products(id),
  max_discount_percent NUMERIC(5,2) NOT NULL CHECK(max_discount_percent BETWEEN 0 AND 100),
  updated_by UUID NOT NULL REFERENCES public.users(id),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE public.product_seller_discount_limits ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS product_seller_discount_limits_owner_select ON public.product_seller_discount_limits;
CREATE POLICY product_seller_discount_limits_owner_select ON public.product_seller_discount_limits
  FOR SELECT TO authenticated
  USING (store_id=public.current_user_store_id()
         AND public.has_store_permission(store_id,'users.manage'));
REVOKE ALL ON TABLE public.product_seller_discount_limits FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON TABLE public.product_seller_discount_limits TO authenticated;

CREATE TABLE IF NOT EXISTS public.sale_discount_approvals (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id UUID NOT NULL REFERENCES public.stores(id),
  invoice_id UUID NOT NULL,
  product_id UUID NOT NULL REFERENCES public.products(id),
  seller_user_id UUID NOT NULL REFERENCES public.users(id),
  approved_max_discount_percent NUMERIC(5,2) NOT NULL CHECK(approved_max_discount_percent BETWEEN 0 AND 100),
  reason TEXT NOT NULL CHECK(length(btrim(reason)) BETWEEN 5 AND 500),
  approved_by UUID NOT NULL REFERENCES public.users(id),
  approved_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  expires_at TIMESTAMPTZ NOT NULL DEFAULT (NOW()+INTERVAL '15 minutes'),
  UNIQUE(store_id,invoice_id,product_id)
);
ALTER TABLE public.sale_discount_approvals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.sale_discount_approvals FROM PUBLIC,anon,authenticated,service_role;

-- Immutable, server-only sale price evidence; separate from invoice_items so
-- the existing SQLite/Pull schema remains unchanged.
CREATE TABLE IF NOT EXISTS public.sale_price_audit_snapshots (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id UUID NOT NULL REFERENCES public.stores(id),
  invoice_id UUID NOT NULL REFERENCES public.invoices(id),
  invoice_item_id UUID NOT NULL REFERENCES public.invoice_items(id),
  product_id UUID NOT NULL REFERENCES public.products(id),
  seller_user_id UUID NOT NULL REFERENCES public.users(id),
  event_type TEXT NOT NULL CHECK(event_type IN ('CREATE','UPDATE')),
  quantity NUMERIC(18,4) NOT NULL CHECK(quantity>0),
  unit_id TEXT NOT NULL,
  list_unit_price NUMERIC(18,4),
  actual_unit_price NUMERIC(18,4) NOT NULL CHECK(actual_unit_price>=0),
  line_discount_amount NUMERIC(18,4) NOT NULL CHECK(line_discount_amount>=0),
  effective_unit_price NUMERIC(18,4) NOT NULL CHECK(effective_unit_price>=0),
  discount_percent NUMERIC(8,4) CHECK(discount_percent BETWEEN 0 AND 100),
  old_values_json JSONB,
  new_values_json JSONB NOT NULL,
  recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_sale_price_audit_invoice
  ON public.sale_price_audit_snapshots(store_id,invoice_id,recorded_at DESC);
ALTER TABLE public.sale_price_audit_snapshots ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS sale_price_audit_owner_select ON public.sale_price_audit_snapshots;
CREATE POLICY sale_price_audit_owner_select ON public.sale_price_audit_snapshots
  FOR SELECT TO authenticated
  USING(store_id=public.current_user_store_id()
        AND public.has_store_permission(store_id,'audit.read'));
REVOKE ALL ON TABLE public.sale_price_audit_snapshots FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON TABLE public.sale_price_audit_snapshots TO authenticated;

CREATE OR REPLACE FUNCTION public.set_product_seller_discount_limit(
  p_product_id UUID,p_max_discount_percent NUMERIC
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp
AS $set_discount_limit$
DECLARE v_store_id UUID; v_actor_id UUID; v_old_cap NUMERIC(5,2);
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  IF p_product_id IS NULL OR p_max_discount_percent IS NULL OR p_max_discount_percent NOT BETWEEN 0 AND 100 THEN
    RAISE EXCEPTION 'Product and a discount percentage between 0 and 100 are required';
  END IF;
  v_store_id:=public.current_user_store_id();
  SELECT u.id INTO v_actor_id FROM public.users u
   JOIN public.user_roles ur ON ur.user_id=u.id AND ur.role_id='owner'
   WHERE u.auth_user_id=auth.uid() AND u.store_id=v_store_id AND u.is_active=TRUE;
  IF v_store_id IS NULL OR v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Only the active store owner may change seller discount limits' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.products p WHERE p.id=p_product_id AND p.store_id=v_store_id
      AND p.is_active=TRUE AND p.deleted_at IS NULL) THEN
    RAISE EXCEPTION 'Product not found in the owner store';
  END IF;
  SELECT l.max_discount_percent INTO v_old_cap FROM public.product_seller_discount_limits l
   WHERE l.product_id=p_product_id AND l.store_id=v_store_id;
  INSERT INTO public.product_seller_discount_limits(store_id,product_id,max_discount_percent,updated_by)
  VALUES(v_store_id,p_product_id,p_max_discount_percent,v_actor_id)
  ON CONFLICT(product_id) DO UPDATE
    SET max_discount_percent=EXCLUDED.max_discount_percent,
        updated_by=EXCLUDED.updated_by,updated_at=NOW()
    WHERE product_seller_discount_limits.store_id=EXCLUDED.store_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Discount policy product/store identity mismatch'; END IF;
  INSERT INTO public.audit_logs(store_id,user_id,entity_type,entity_id,action,old_values_json,new_values_json)
  VALUES(v_store_id,v_actor_id,'product_seller_discount_limits',p_product_id,
    CASE WHEN v_old_cap IS NULL THEN 'CREATE' ELSE 'UPDATE' END,
    CASE WHEN v_old_cap IS NULL THEN NULL ELSE jsonb_build_object('max_discount_percent',v_old_cap) END,
    jsonb_build_object('max_discount_percent',p_max_discount_percent));
  RETURN jsonb_build_object('success',TRUE,'product_id',p_product_id,'max_discount_percent',p_max_discount_percent);
END;
$set_discount_limit$;
REVOKE ALL ON FUNCTION public.set_product_seller_discount_limit(UUID,NUMERIC) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.set_product_seller_discount_limit(UUID,NUMERIC) TO authenticated;

-- Sellers can read only the ceiling for a product they can already read in
-- their own store; the policy table itself remains owner-select-only.
CREATE OR REPLACE FUNCTION public.get_seller_product_discount_limit(p_product_id UUID)
RETURNS NUMERIC(5,2)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp
AS $get_seller_discount_limit$
DECLARE v_store_id UUID; v_cap NUMERIC(5,2);
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  v_store_id:=public.current_user_store_id();
  IF v_store_id IS NULL OR NOT public.has_store_permission(v_store_id,'products.read')
     OR NOT EXISTS(SELECT 1 FROM public.users u
       WHERE u.auth_user_id=auth.uid() AND u.store_id=v_store_id AND u.is_active=TRUE) THEN
    RAISE EXCEPTION 'Active store product access is required' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.products p WHERE p.id=p_product_id
      AND p.store_id=v_store_id AND p.is_active=TRUE AND p.deleted_at IS NULL) THEN
    RAISE EXCEPTION 'Product not found in the current store' USING ERRCODE='42501';
  END IF;
  SELECT l.max_discount_percent INTO v_cap
    FROM public.product_seller_discount_limits l
   WHERE l.product_id=p_product_id AND l.store_id=v_store_id;
  RETURN COALESCE(v_cap,0);
END;
$get_seller_discount_limit$;
REVOKE ALL ON FUNCTION public.get_seller_product_discount_limit(UUID)
  FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.get_seller_product_discount_limit(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.approve_sale_discount(
  p_invoice_id UUID,p_seller_user_id UUID,p_product_id UUID,
  p_approved_max_discount_percent NUMERIC,p_reason TEXT
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp
AS $approve_sale_discount$
DECLARE v_store_id UUID; v_owner_id UUID; v_product_cap NUMERIC(5,2); v_approval_id UUID;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  v_store_id:=public.current_user_store_id();
  SELECT u.id INTO v_owner_id FROM public.users u
   JOIN public.user_roles ur ON ur.user_id=u.id AND ur.role_id='owner'
   WHERE u.auth_user_id=auth.uid() AND u.store_id=v_store_id AND u.is_active=TRUE;
  IF v_store_id IS NULL OR v_owner_id IS NULL THEN
    RAISE EXCEPTION 'Only the active store owner may approve an exceptional sale discount' USING ERRCODE='42501';
  END IF;
  IF p_invoice_id IS NULL OR p_seller_user_id IS NULL OR p_product_id IS NULL
     OR p_approved_max_discount_percent IS NULL OR p_approved_max_discount_percent NOT BETWEEN 0 AND 100
     OR length(btrim(COALESCE(p_reason,''))) NOT BETWEEN 5 AND 500 THEN
    RAISE EXCEPTION 'Invoice, seller, product, valid discount ceiling and reason are required';
  END IF;
  IF EXISTS(SELECT 1 FROM public.invoices i WHERE i.id=p_invoice_id) THEN
    RAISE EXCEPTION 'Discount approval must be created before the invoice';
  END IF;
  SELECT COALESCE(l.max_discount_percent,0) INTO v_product_cap
    FROM public.products p LEFT JOIN public.product_seller_discount_limits l
      ON l.product_id=p.id AND l.store_id=p.store_id
   WHERE p.id=p_product_id AND p.store_id=v_store_id AND p.is_active=TRUE AND p.deleted_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Product not found in the owner store'; END IF;
  IF p_approved_max_discount_percent<=v_product_cap THEN
    RAISE EXCEPTION 'Exceptional approval must exceed the configured product ceiling';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.users u JOIN public.user_roles ur
      ON ur.user_id=u.id AND ur.role_id='cashier'
      WHERE u.id=p_seller_user_id AND u.store_id=v_store_id AND u.is_active=TRUE) THEN
    RAISE EXCEPTION 'Target seller is missing, inactive or outside this store';
  END IF;
  INSERT INTO public.sale_discount_approvals(store_id,invoice_id,product_id,seller_user_id,
    approved_max_discount_percent,reason,approved_by)
  VALUES(v_store_id,p_invoice_id,p_product_id,p_seller_user_id,
    p_approved_max_discount_percent,btrim(p_reason),v_owner_id)
  RETURNING id INTO v_approval_id;
  INSERT INTO public.audit_logs(store_id,user_id,entity_type,entity_id,action,new_values_json)
  VALUES(v_store_id,v_owner_id,'sale_discount_approvals',v_approval_id,'CREATE',
    jsonb_build_object('event','APPROVE_DISCOUNT','invoice_id',p_invoice_id,'product_id',p_product_id,'seller_user_id',p_seller_user_id,
      'approved_max_discount_percent',p_approved_max_discount_percent,'reason',btrim(p_reason),
      'expires_at',(SELECT a.expires_at FROM public.sale_discount_approvals a WHERE a.id=v_approval_id)));
  RETURN jsonb_build_object('success',TRUE,'approval_id',v_approval_id,'invoice_id',p_invoice_id);
END;
$approve_sale_discount$;
REVOKE ALL ON FUNCTION public.approve_sale_discount(UUID,UUID,UUID,NUMERIC,TEXT) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.approve_sale_discount(UUID,UUID,UUID,NUMERIC,TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.enforce_seller_sale_discount()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp
AS $enforce_seller_discount$
DECLARE
  v_store_id UUID; v_invoice_actor UUID; v_invoice_type TEXT; v_actor_id UUID; v_is_owner BOOLEAN;
  v_list_price NUMERIC(18,4); v_cap NUMERIC(5,2); v_effective_price NUMERIC(18,4);
  v_actual_discount NUMERIC(8,4); v_approved_cap NUMERIC(5,2);
  v_snapshot_list_price NUMERIC(18,4);
BEGIN
  SELECT i.store_id,i.created_by,i.type INTO v_store_id,v_invoice_actor,v_invoice_type
    FROM public.invoices i WHERE i.id=NEW.invoice_id;
  IF v_store_id IS NULL OR v_invoice_type<>'SALE' THEN RETURN NEW; END IF;
  SELECT u.id INTO v_actor_id FROM public.users u
   WHERE u.auth_user_id=auth.uid() AND u.store_id=v_store_id AND u.is_active=TRUE LIMIT 1;
  IF v_actor_id IS NULL OR v_invoice_actor IS DISTINCT FROM v_actor_id THEN
    RAISE EXCEPTION 'Sale invoice actor does not match the authenticated user' USING ERRCODE='42501';
  END IF;
  SELECT EXISTS(SELECT 1 FROM public.user_roles ur WHERE ur.user_id=v_actor_id AND ur.role_id='owner')
    INTO v_is_owner;
  IF v_is_owner THEN RETURN NEW; END IF;
  SELECT COALESCE(pu.sale_price,
                CASE WHEN NEW.quantity_unit_id=p.primary_unit_id THEN p.default_sale_price
                     ELSE p.default_sale_price*pu.conversion_factor END),
         COALESCE(l.max_discount_percent,0)
    INTO v_list_price,v_cap
    FROM public.products p
    LEFT JOIN public.product_units pu ON pu.product_id=p.id AND pu.unit_id=NEW.quantity_unit_id
    LEFT JOIN public.product_seller_discount_limits l ON l.product_id=p.id AND l.store_id=p.store_id
   WHERE p.id=NEW.product_id AND p.store_id=v_store_id AND p.is_active=TRUE AND p.deleted_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Sale product is not active in the invoice store'; END IF;
  IF TG_OP='UPDATE' THEN
    SELECT s.list_unit_price INTO v_snapshot_list_price
      FROM public.sale_price_audit_snapshots s
     WHERE s.invoice_item_id=NEW.id
     ORDER BY s.recorded_at DESC,s.id DESC LIMIT 1;
    IF FOUND THEN v_list_price:=v_snapshot_list_price; END IF;
  END IF;
  IF NEW.quantity IS NULL OR NEW.quantity<=0 OR NEW.unit_price IS NULL
     OR NEW.discount_amount IS NULL OR NEW.discount_amount<0 THEN
    RAISE EXCEPTION 'Invalid sale quantity, price or discount';
  END IF;
  IF v_list_price IS NULL OR v_list_price<=0 THEN
    RAISE EXCEPTION 'Owner must configure a positive sale price before seller sales';
  END IF;
  BEGIN
    v_effective_price:=NEW.unit_price-(NEW.discount_amount/NEW.quantity);
    IF v_effective_price<0 THEN RAISE EXCEPTION 'Discount exceeds line gross amount'; END IF;
    v_actual_discount:=GREATEST(((v_list_price-v_effective_price)/v_list_price)*100,0);
  END;
  IF v_actual_discount>v_cap+0.0001 THEN
    SELECT a.approved_max_discount_percent INTO v_approved_cap
      FROM public.sale_discount_approvals a
     WHERE a.store_id=v_store_id AND a.invoice_id=NEW.invoice_id
       AND a.product_id=NEW.product_id AND a.seller_user_id=v_actor_id
       AND a.expires_at>NOW();
    IF NOT FOUND OR v_actual_discount>v_approved_cap+0.0001 THEN
      RAISE EXCEPTION 'Seller discount %.4f%% exceeds the owner-approved limit %.2f%%',
        v_actual_discount,v_cap USING ERRCODE='42501';
    END IF;
  END IF;
  RETURN NEW;
END;
$enforce_seller_discount$;
REVOKE ALL ON FUNCTION public.enforce_seller_sale_discount() FROM PUBLIC,anon,authenticated,service_role;
DROP TRIGGER IF EXISTS trg_enforce_seller_sale_discount ON public.invoice_items;
CREATE TRIGGER trg_enforce_seller_sale_discount
BEFORE INSERT OR UPDATE OF invoice_id,product_id,quantity,quantity_unit_id,unit_price,discount_amount
ON public.invoice_items FOR EACH ROW EXECUTE FUNCTION public.enforce_seller_sale_discount();

CREATE OR REPLACE FUNCTION public.audit_product_unit_price_change()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp
AS $audit_product_unit$
DECLARE v_store_id UUID; v_actor_id UUID; v_old JSONB; v_new JSONB;
BEGIN
  SELECT p.store_id INTO v_store_id FROM public.products p WHERE p.id=NEW.product_id;
  IF v_store_id IS NULL THEN RAISE EXCEPTION 'Cannot resolve product unit store for audit'; END IF;
  SELECT u.id INTO v_actor_id FROM public.users u
   WHERE u.auth_user_id=auth.uid() AND u.store_id=v_store_id AND u.is_active=TRUE LIMIT 1;
  IF v_actor_id IS NULL THEN RETURN NEW; END IF;
  IF TG_OP='UPDATE' THEN
    v_old:=to_jsonb(OLD); v_new:=to_jsonb(NEW);
    IF v_old IS NOT DISTINCT FROM v_new THEN RETURN NEW; END IF;
  ELSE v_new:=to_jsonb(NEW);
  END IF;
  INSERT INTO public.audit_logs(store_id,user_id,entity_type,entity_id,action,old_values_json,new_values_json)
  VALUES(v_store_id,v_actor_id,'product_units',NEW.id,
    CASE WHEN TG_OP='INSERT' THEN 'CREATE' ELSE 'UPDATE' END,v_old,v_new);
  RETURN NEW;
END;
$audit_product_unit$;
REVOKE ALL ON FUNCTION public.audit_product_unit_price_change() FROM PUBLIC,anon,authenticated,service_role;
DROP TRIGGER IF EXISTS trg_audit_product_unit_price_change ON public.product_units;
CREATE TRIGGER trg_audit_product_unit_price_change
AFTER INSERT OR UPDATE OF product_id,unit_id,conversion_factor,sale_price,purchase_price
ON public.product_units FOR EACH ROW EXECUTE FUNCTION public.audit_product_unit_price_change();

-- Capture original list price, actual selling price, discount and seller for
-- every sale line; later product price changes cannot rewrite the snapshot.
CREATE OR REPLACE FUNCTION public.capture_sale_price_audit_snapshot()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp
AS $capture_sale_price_snapshot$
DECLARE
  v_store_id UUID; v_seller_id UUID; v_invoice_type TEXT;
  v_list_price NUMERIC(18,4); v_effective_price NUMERIC(18,4);
  v_discount_percent NUMERIC(8,4); v_old_json JSONB; v_new_json JSONB;
  v_snapshot_id UUID;
BEGIN
  SELECT i.store_id,i.created_by,i.type
    INTO v_store_id,v_seller_id,v_invoice_type
    FROM public.invoices i WHERE i.id=NEW.invoice_id;
  IF v_store_id IS NULL OR v_invoice_type<>'SALE' THEN RETURN NEW; END IF;
  IF v_seller_id IS NULL OR NEW.quantity IS NULL OR NEW.quantity<=0
     OR NEW.unit_price IS NULL OR NEW.unit_price<0
     OR COALESCE(NEW.discount_amount,0)<0 THEN
    RAISE EXCEPTION 'Cannot capture an invalid sale price snapshot';
  END IF;

  IF TG_OP='UPDATE' THEN
    SELECT s.list_unit_price,s.new_values_json INTO v_list_price,v_old_json
      FROM public.sale_price_audit_snapshots s
     WHERE s.invoice_item_id=NEW.id
     ORDER BY s.recorded_at DESC,s.id DESC LIMIT 1;
    IF NOT FOUND THEN
      SELECT COALESCE(pu.sale_price,
        CASE WHEN NEW.quantity_unit_id=p.primary_unit_id THEN p.default_sale_price
             ELSE p.default_sale_price*pu.conversion_factor END)
        INTO v_list_price
        FROM public.products p
        LEFT JOIN public.product_units pu ON pu.product_id=p.id AND pu.unit_id=NEW.quantity_unit_id
       WHERE p.id=NEW.product_id AND p.store_id=v_store_id;
      v_old_json:=jsonb_build_object('list_unit_price',v_list_price,
        'actual_unit_price',OLD.unit_price,'line_discount_amount',COALESCE(OLD.discount_amount,0),
        'quantity',OLD.quantity,'unit_id',OLD.quantity_unit_id,'product_id',OLD.product_id);
    END IF;
  ELSE
    SELECT COALESCE(pu.sale_price,
      CASE WHEN NEW.quantity_unit_id=p.primary_unit_id THEN p.default_sale_price
           ELSE p.default_sale_price*pu.conversion_factor END)
      INTO v_list_price
      FROM public.products p
      LEFT JOIN public.product_units pu ON pu.product_id=p.id AND pu.unit_id=NEW.quantity_unit_id
     WHERE p.id=NEW.product_id AND p.store_id=v_store_id;
  END IF;

  v_effective_price:=NEW.unit_price-(COALESCE(NEW.discount_amount,0)/NEW.quantity);
  IF v_effective_price<0 THEN RAISE EXCEPTION 'Sale line discount exceeds its gross amount'; END IF;
  IF v_list_price>0 THEN
    v_discount_percent:=GREATEST(((v_list_price-v_effective_price)/v_list_price)*100,0);
  ELSE
    v_discount_percent:=NULL;
  END IF;
  v_new_json:=jsonb_build_object(
    'invoice_id',NEW.invoice_id,'invoice_item_id',NEW.id,
    'list_unit_price',v_list_price,'actual_unit_price',NEW.unit_price,
    'line_discount_amount',COALESCE(NEW.discount_amount,0),
    'effective_unit_price',v_effective_price,'discount_percent',v_discount_percent,
    'quantity',NEW.quantity,'unit_id',NEW.quantity_unit_id,
    'product_id',NEW.product_id,'seller_user_id',v_seller_id
  );
  INSERT INTO public.sale_price_audit_snapshots(
    store_id,invoice_id,invoice_item_id,product_id,seller_user_id,event_type,
    quantity,unit_id,list_unit_price,actual_unit_price,line_discount_amount,
    effective_unit_price,discount_percent,old_values_json,new_values_json
  ) VALUES (
    v_store_id,NEW.invoice_id,NEW.id,NEW.product_id,v_seller_id,
    CASE WHEN TG_OP='INSERT' THEN 'CREATE' ELSE 'UPDATE' END,
    NEW.quantity,NEW.quantity_unit_id,v_list_price,NEW.unit_price,
    COALESCE(NEW.discount_amount,0),v_effective_price,v_discount_percent,
    v_old_json,v_new_json
  ) RETURNING id INTO v_snapshot_id;

  INSERT INTO public.audit_logs(
    store_id,user_id,entity_type,entity_id,action,old_values_json,new_values_json
  ) VALUES (
    v_store_id,v_seller_id,'sale_price_audit_snapshots',v_snapshot_id,
    CASE WHEN TG_OP='INSERT' THEN 'CREATE' ELSE 'UPDATE' END,v_old_json,v_new_json
  );
  RETURN NEW;
END;
$capture_sale_price_snapshot$;
REVOKE ALL ON FUNCTION public.capture_sale_price_audit_snapshot()
  FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.reject_sale_price_snapshot_mutation()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp
AS $reject_sale_price_snapshot_mutation$
BEGIN
  RAISE EXCEPTION 'Sale price audit snapshots are append-only';
END;
$reject_sale_price_snapshot_mutation$;
REVOKE ALL ON FUNCTION public.reject_sale_price_snapshot_mutation()
  FROM PUBLIC,anon,authenticated,service_role;
DROP TRIGGER IF EXISTS trg_capture_sale_price_audit_snapshot ON public.invoice_items;
CREATE TRIGGER trg_capture_sale_price_audit_snapshot
AFTER INSERT OR UPDATE OF invoice_id,product_id,quantity,quantity_unit_id,unit_price,discount_amount
ON public.invoice_items FOR EACH ROW EXECUTE FUNCTION public.capture_sale_price_audit_snapshot();
DROP TRIGGER IF EXISTS trg_sale_price_snapshot_no_row_mutation ON public.sale_price_audit_snapshots;
CREATE TRIGGER trg_sale_price_snapshot_no_row_mutation
BEFORE UPDATE OR DELETE ON public.sale_price_audit_snapshots
FOR EACH ROW EXECUTE FUNCTION public.reject_sale_price_snapshot_mutation();
DROP TRIGGER IF EXISTS trg_sale_price_snapshot_no_truncate ON public.sale_price_audit_snapshots;
CREATE TRIGGER trg_sale_price_snapshot_no_truncate
BEFORE TRUNCATE ON public.sale_price_audit_snapshots
FOR EACH STATEMENT EXECUTE FUNCTION public.reject_sale_price_snapshot_mutation();

-- The owner role is created only by first-store provisioning, never delegated.
CREATE OR REPLACE FUNCTION public.manage_store_user_role(
  p_target_user_id UUID,p_role_id TEXT,p_action TEXT
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp
AS $manage_role$
DECLARE
  v_store_id UUID; v_actor_id UUID; v_target_store UUID; v_target_role_active BOOLEAN;
  v_missing_permissions TEXT[]; v_remaining_roles INTEGER; v_changed INTEGER;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  v_store_id:=public.current_user_store_id();
  IF v_store_id IS NULL OR NOT public.has_store_permission(v_store_id,'users.manage') THEN
    RAISE EXCEPTION 'users.manage permission required';
  END IF;
  SELECT u.id INTO v_actor_id FROM public.users u
   WHERE u.auth_user_id=auth.uid() AND u.store_id=v_store_id AND u.is_active=TRUE;
  IF v_actor_id IS NULL THEN RAISE EXCEPTION 'Active store user not found'; END IF;
  IF p_action IS NULL OR p_action NOT IN ('GRANT','REVOKE') THEN RAISE EXCEPTION 'Action must be GRANT or REVOKE'; END IF;
  IF p_target_user_id IS NULL OR NULLIF(btrim(p_role_id),'') IS NULL THEN
    RAISE EXCEPTION 'Target user and role are required';
  END IF;
  IF p_role_id='owner' THEN
    RAISE EXCEPTION 'The owner role is reserved for initial store provisioning and cannot be delegated';
  END IF;
  SELECT u.store_id INTO v_target_store FROM public.users u WHERE u.id=p_target_user_id AND u.is_active=TRUE;
  IF v_target_store IS DISTINCT FROM v_store_id THEN
    RAISE EXCEPTION 'Target user is missing, inactive or belongs to another store';
  END IF;
  SELECT r.is_active INTO v_target_role_active FROM public.roles r WHERE r.id=p_role_id;
  IF v_target_role_active IS DISTINCT FROM TRUE THEN RAISE EXCEPTION 'Target role does not exist or is inactive'; END IF;
  SELECT array_agg(p.code ORDER BY p.code) INTO v_missing_permissions
    FROM public.role_permissions target_rp JOIN public.permissions p ON p.id=target_rp.permission_id
   WHERE target_rp.role_id=p_role_id AND NOT EXISTS (
     SELECT 1 FROM public.user_roles actor_ur JOIN public.role_permissions actor_rp
       ON actor_rp.role_id=actor_ur.role_id
      WHERE actor_ur.user_id=v_actor_id AND actor_rp.permission_id=target_rp.permission_id
   );
  IF COALESCE(cardinality(v_missing_permissions),0)>0 THEN
    RAISE EXCEPTION 'Cannot manage a role containing permissions the caller does not hold: %',
      array_to_string(v_missing_permissions,', ');
  END IF;
  IF p_action='GRANT' THEN
    INSERT INTO public.user_roles(user_id,role_id,granted_by) VALUES(p_target_user_id,p_role_id,v_actor_id)
    ON CONFLICT(user_id,role_id) DO NOTHING;
    GET DIAGNOSTICS v_changed=ROW_COUNT;
    RETURN jsonb_build_object('success',TRUE,'action','GRANT','changed',v_changed=1);
  END IF;
  SELECT count(*) INTO v_remaining_roles FROM public.user_roles WHERE user_id=p_target_user_id;
  IF EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=p_target_user_id AND role_id=p_role_id)
     AND v_remaining_roles<=1 THEN RAISE EXCEPTION 'Cannot revoke the target user''s final role'; END IF;
  DELETE FROM public.user_roles WHERE user_id=p_target_user_id AND role_id=p_role_id;
  GET DIAGNOSTICS v_changed=ROW_COUNT;
  RETURN jsonb_build_object('success',TRUE,'action','REVOKE','changed',v_changed=1);
END;
$manage_role$;
REVOKE ALL ON FUNCTION public.manage_store_user_role(UUID,TEXT,TEXT) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.manage_store_user_role(UUID,TEXT,TEXT) TO authenticated;

-- Seller financial visibility is row-scoped, not merely store-scoped.
-- Owners retain full store visibility; sellers see only payments/ledger rows
-- they created and allocations attached to their own invoices.
DROP POLICY IF EXISTS rbac_owner_or_creator_customer_payments ON public.customer_payments;
CREATE POLICY rbac_owner_or_creator_customer_payments ON public.customer_payments
  AS RESTRICTIVE FOR SELECT TO authenticated
  USING (
    public.has_store_permission(public.current_user_store_id(),'users.manage')
    OR created_by=(SELECT u.id FROM public.users u
       WHERE u.auth_user_id=auth.uid()
         AND u.store_id=public.current_user_store_id()
         AND u.is_active=TRUE)
  );

DROP POLICY IF EXISTS rbac_owner_or_creator_customer_ledgers ON public.customer_ledgers;
CREATE POLICY rbac_owner_or_creator_customer_ledgers ON public.customer_ledgers
  AS RESTRICTIVE FOR SELECT TO authenticated
  USING (
    public.has_store_permission(public.current_user_store_id(),'users.manage')
    OR created_by=(SELECT u.id FROM public.users u
       WHERE u.auth_user_id=auth.uid()
         AND u.store_id=public.current_user_store_id()
         AND u.is_active=TRUE)
  );

DROP POLICY IF EXISTS rbac_owner_or_creator_payment_allocations ON public.payment_allocations;
CREATE POLICY rbac_owner_or_creator_payment_allocations ON public.payment_allocations
  AS RESTRICTIVE FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.invoices i
       WHERE i.id=payment_allocations.invoice_id
         AND i.store_id=public.current_user_store_id()
         AND (
           public.has_store_permission(i.store_id,'users.manage')
           OR i.created_by=(SELECT u.id FROM public.users u
             WHERE u.auth_user_id=auth.uid()
               AND u.store_id=i.store_id
               AND u.is_active=TRUE)
         )
    )
  );

-- Remove implicit PUBLIC/anon RPC exposure from every function in public.
-- Extension functions remain available to authenticated/service_role only;
-- trigger functions and internal helpers are not directly callable by clients.
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public FROM PUBLIC,anon;
DO $extensions_function_acl$
DECLARE r RECORD;
BEGIN
  IF EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='extensions') THEN
    EXECUTE 'REVOKE ALL ON ALL FUNCTIONS IN SCHEMA extensions FROM PUBLIC,anon';
  END IF;
  FOR r IN
    SELECT p.oid::regprocedure AS signature
      FROM pg_proc p
      JOIN pg_depend d ON d.classid='pg_proc'::regclass
        AND d.objid=p.oid AND d.deptype='e'
      JOIN pg_extension e ON e.oid=d.refobjid
      JOIN pg_namespace n ON n.oid=p.pronamespace
     WHERE n.nspname IN ('public','extensions')
       AND p.prokind IN ('f','w')
  LOOP
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated,service_role',r.signature);
  END LOOP;
END
$extensions_function_acl$;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres
  REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

-- Search-path schemas used by SECURITY DEFINER functions must not be writable
-- by untrusted API roles. Keep USAGE; remove only CREATE.
REVOKE CREATE ON SCHEMA public FROM PUBLIC,anon,authenticated,service_role;
DO $trusted_extension_schema$
BEGIN
  IF EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='extensions') THEN
    EXECUTE 'REVOKE CREATE ON SCHEMA extensions FROM PUBLIC,anon,authenticated,service_role';
  END IF;
END
$trusted_extension_schema$;

COMMIT;
