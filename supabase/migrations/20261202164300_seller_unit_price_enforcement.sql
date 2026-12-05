-- Enforce owner-approved unit list prices for seller invoices.
-- Seller discounts remain available only through the existing owner-controlled
-- per-product ceiling and invoice-specific approval workflow. Sellers must put
-- the approved list price in invoice_items.unit_price and express any reduction
-- through discount_amount so the existing discount and audit triggers can verify it.
BEGIN;

CREATE OR REPLACE FUNCTION public.enforce_seller_sale_discount()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=public,pg_temp
AS $enforce_seller_discount$
DECLARE
  v_store_id UUID;
  v_invoice_actor UUID;
  v_invoice_type TEXT;
  v_actor_id UUID;
  v_is_owner BOOLEAN;
  v_list_price NUMERIC(18,4);
  v_cap NUMERIC(5,2);
  v_effective_price NUMERIC(18,4);
  v_actual_discount NUMERIC(8,4);
  v_approved_cap NUMERIC(5,2);
  v_snapshot_list_price NUMERIC(18,4);
BEGIN
  SELECT i.store_id,i.created_by,i.type
    INTO v_store_id,v_invoice_actor,v_invoice_type
    FROM public.invoices i
   WHERE i.id=NEW.invoice_id;

  IF v_store_id IS NULL OR v_invoice_type<>'SALE' THEN
    RETURN NEW;
  END IF;

  SELECT u.id
    INTO v_actor_id
    FROM public.users u
   WHERE u.auth_user_id=auth.uid()
     AND u.store_id=v_store_id
     AND u.is_active=TRUE
   LIMIT 1;

  IF v_actor_id IS NULL OR v_invoice_actor IS DISTINCT FROM v_actor_id THEN
    RAISE EXCEPTION 'Sale invoice actor does not match the authenticated user'
      USING ERRCODE='42501';
  END IF;

  SELECT EXISTS(
    SELECT 1 FROM public.user_roles ur
     WHERE ur.user_id=v_actor_id AND ur.role_id='owner'
  ) INTO v_is_owner;

  -- The owner retains the approved ability to set exceptional transaction prices.
  IF v_is_owner THEN
    RETURN NEW;
  END IF;

  SELECT COALESCE(
           pu.sale_price,
           CASE WHEN NEW.quantity_unit_id=p.primary_unit_id
                THEN p.default_sale_price
                ELSE p.default_sale_price*pu.conversion_factor
           END
         ),
         COALESCE(l.max_discount_percent,0)
    INTO v_list_price,v_cap
    FROM public.products p
    LEFT JOIN public.product_units pu
      ON pu.product_id=p.id AND pu.unit_id=NEW.quantity_unit_id
    LEFT JOIN public.product_seller_discount_limits l
      ON l.product_id=p.id AND l.store_id=p.store_id
   WHERE p.id=NEW.product_id
     AND p.store_id=v_store_id
     AND p.is_active=TRUE
     AND p.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sale product is not active in the invoice store';
  END IF;

  IF TG_OP='UPDATE' THEN
    SELECT s.list_unit_price
      INTO v_snapshot_list_price
      FROM public.sale_price_audit_snapshots s
     WHERE s.invoice_item_id=NEW.id
     ORDER BY s.recorded_at DESC,s.id DESC
     LIMIT 1;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Legacy sale line has no original price snapshot and cannot be repriced by a seller'
        USING ERRCODE='42501';
    END IF;
    v_list_price:=v_snapshot_list_price;
  END IF;

  IF NEW.quantity IS NULL OR NEW.quantity<=0
     OR NEW.unit_price IS NULL
     OR NEW.discount_amount IS NULL
     OR NEW.discount_amount<0 THEN
    RAISE EXCEPTION 'Invalid sale quantity, price or discount';
  END IF;

  IF v_list_price IS NULL OR v_list_price<=0 THEN
    RAISE EXCEPTION 'Owner must configure a positive sale price before seller sales';
  END IF;

  -- Do not let a seller replace the list price with a higher or lower price.
  -- The discount is represented only by discount_amount and checked below.
  IF NEW.unit_price IS DISTINCT FROM v_list_price THEN
    RAISE EXCEPTION 'Seller unit price must match the owner-approved list price'
      USING ERRCODE='42501';
  END IF;

  v_effective_price:=NEW.unit_price-(NEW.discount_amount/NEW.quantity);
  IF v_effective_price<0 THEN
    RAISE EXCEPTION 'Discount exceeds line gross amount';
  END IF;
  v_actual_discount:=GREATEST(
    ((v_list_price-v_effective_price)/v_list_price)*100,
    0
  );

  IF v_actual_discount>v_cap+0.0001 THEN
    SELECT a.approved_max_discount_percent
      INTO v_approved_cap
      FROM public.sale_discount_approvals a
     WHERE a.store_id=v_store_id
       AND a.invoice_id=NEW.invoice_id
       AND a.product_id=NEW.product_id
       AND a.seller_user_id=v_actor_id
       AND a.expires_at>NOW();

    IF NOT FOUND OR v_actual_discount>v_approved_cap+0.0001 THEN
      RAISE EXCEPTION 'Seller discount %.4f%% exceeds the owner-approved limit %.2f%%',
        v_actual_discount,v_cap
        USING ERRCODE='42501';
    END IF;
  END IF;

  RETURN NEW;
END;
$enforce_seller_discount$;

REVOKE ALL ON FUNCTION public.enforce_seller_sale_discount()
  FROM PUBLIC,anon,authenticated,service_role;

COMMIT;
