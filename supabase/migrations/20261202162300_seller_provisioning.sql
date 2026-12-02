-- Idempotent, owner-authorized ledger for server-side seller Auth provisioning.
-- No temporary password or Auth secret is stored in this table.
BEGIN;

CREATE TABLE public.seller_provisioning_requests (
  idempotency_key UUID PRIMARY KEY,
  store_id UUID NOT NULL REFERENCES public.stores(id) ON DELETE RESTRICT,
  owner_user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
  full_name TEXT NOT NULL CHECK (length(btrim(full_name)) BETWEEN 1 AND 160),
  phone_normalized TEXT NOT NULL,
  phone_hash TEXT NOT NULL UNIQUE CHECK (phone_hash ~ '^[0-9a-f]{64}$'),
  internal_email TEXT NOT NULL UNIQUE,
  generated_username TEXT NOT NULL UNIQUE,
  request_hash TEXT NOT NULL CHECK (request_hash ~ '^[0-9a-f]{64}$'),
  auth_user_id UUID UNIQUE REFERENCES auth.users(id) ON DELETE RESTRICT,
  app_user_id UUID UNIQUE REFERENCES public.users(id) ON DELETE RESTRICT,
  status TEXT NOT NULL DEFAULT 'RESERVED'
    CHECK (status IN ('RESERVED', 'AUTH_CREATED', 'COMPLETED')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (
    (status = 'RESERVED' AND auth_user_id IS NULL AND app_user_id IS NULL)
    OR (status = 'AUTH_CREATED' AND auth_user_id IS NOT NULL AND app_user_id IS NULL)
    OR (status = 'COMPLETED' AND auth_user_id IS NOT NULL AND app_user_id IS NOT NULL)
  )
);

ALTER TABLE public.seller_provisioning_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.seller_provisioning_requests FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.seller_provisioning_requests
  FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT, INSERT, UPDATE ON TABLE public.seller_provisioning_requests
  TO service_role;

CREATE OR REPLACE FUNCTION public.reserve_seller_provisioning(
  p_idempotency_key UUID,
  p_full_name TEXT,
  p_phone_normalized TEXT,
  p_phone_hash TEXT,
  p_internal_email TEXT,
  p_generated_username TEXT,
  p_request_hash TEXT
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, extensions, public, auth, pg_temp
AS $reserve_seller$
DECLARE
  v_store_id UUID;
  v_owner_user_id UUID;
  v_existing public.seller_provisioning_requests%ROWTYPE;
  v_expected_hash TEXT;
  v_expected_email TEXT;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  v_store_id := public.current_user_store_id();
  IF v_store_id IS NULL OR NOT public.has_store_permission(v_store_id, 'users.manage') THEN
    RAISE EXCEPTION 'users.manage permission required';
  END IF;

  SELECT u.id INTO v_owner_user_id
    FROM public.users u
   WHERE u.auth_user_id = auth.uid()
     AND u.store_id = v_store_id
     AND u.is_active = TRUE;
  IF v_owner_user_id IS NULL THEN
    RAISE EXCEPTION 'Active owner account was not found';
  END IF;

  IF p_idempotency_key IS NULL
     OR NULLIF(btrim(p_full_name), '') IS NULL
     OR length(btrim(p_full_name)) > 160
     OR p_phone_normalized IS NULL
     OR p_phone_hash IS NULL
     OR p_internal_email IS NULL
     OR NULLIF(btrim(p_generated_username), '') IS NULL
     OR p_request_hash IS NULL THEN
    RAISE EXCEPTION 'Invalid seller provisioning request';
  END IF;

  IF public.normalize_phone_e164(p_phone_normalized) IS DISTINCT FROM p_phone_normalized THEN
    RAISE EXCEPTION 'Invalid canonical phone number';
  END IF;

  v_expected_hash := encode(
    public.atack_digest(convert_to(p_phone_normalized, 'UTF8'), 'sha256'),
    'hex'
  );
  v_expected_email := 'seller-' || v_expected_hash || '@auth.atack.invalid';
  IF p_phone_hash IS DISTINCT FROM v_expected_hash
     OR p_internal_email IS DISTINCT FROM v_expected_email THEN
    RAISE EXCEPTION 'Seller identity does not match canonical phone';
  END IF;

  IF p_request_hash IS DISTINCT FROM encode(
    public.atack_digest(
      convert_to(btrim(p_full_name) || E'\n' || p_phone_normalized, 'UTF8'),
      'sha256'
    ),
    'hex'
  ) THEN
    RAISE EXCEPTION 'Seller request fingerprint is invalid';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(p_phone_hash, 0));

  SELECT * INTO v_existing
    FROM public.seller_provisioning_requests
   WHERE idempotency_key = p_idempotency_key
   FOR UPDATE;

  IF FOUND THEN
    IF v_existing.owner_user_id IS DISTINCT FROM v_owner_user_id
       OR v_existing.store_id IS DISTINCT FROM v_store_id
       OR v_existing.full_name IS DISTINCT FROM btrim(p_full_name)
       OR v_existing.phone_normalized IS DISTINCT FROM p_phone_normalized
       OR v_existing.phone_hash IS DISTINCT FROM p_phone_hash
       OR v_existing.internal_email IS DISTINCT FROM p_internal_email
       OR v_existing.generated_username IS DISTINCT FROM p_generated_username
       OR v_existing.request_hash IS DISTINCT FROM p_request_hash THEN
      RAISE EXCEPTION 'Idempotency key was already used for a different request';
    END IF;
  ELSE
    IF EXISTS (
      SELECT 1 FROM public.users u
       WHERE u.phone_normalized = p_phone_normalized
    ) OR EXISTS (
      SELECT 1 FROM public.seller_provisioning_requests r
       WHERE r.phone_hash = p_phone_hash
    ) THEN
      RAISE EXCEPTION 'SELLER_PHONE_IN_USE';
    END IF;

    INSERT INTO public.seller_provisioning_requests(
      idempotency_key, store_id, owner_user_id, full_name, phone_normalized,
      phone_hash, internal_email, generated_username, request_hash
    ) VALUES (
      p_idempotency_key, v_store_id, v_owner_user_id, btrim(p_full_name),
      p_phone_normalized, p_phone_hash, p_internal_email,
      btrim(p_generated_username), p_request_hash
    )
    RETURNING * INTO v_existing;
  END IF;

  RETURN jsonb_build_object(
    'idempotency_key', v_existing.idempotency_key,
    'store_id', v_existing.store_id,
    'owner_user_id', v_existing.owner_user_id,
    'full_name', v_existing.full_name,
    'phone_normalized', v_existing.phone_normalized,
    'phone_hash', v_existing.phone_hash,
    'internal_email', v_existing.internal_email,
    'generated_username', v_existing.generated_username,
    'auth_user_id', v_existing.auth_user_id,
    'app_user_id', v_existing.app_user_id,
    'status', v_existing.status
  );
END;
$reserve_seller$;

CREATE OR REPLACE FUNCTION public.seller_provisioning_state(
  p_idempotency_key UUID
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, pg_temp
AS $seller_state$
DECLARE
  v_request public.seller_provisioning_requests%ROWTYPE;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'Service role required';
  END IF;

  SELECT * INTO v_request
    FROM public.seller_provisioning_requests
   WHERE idempotency_key = p_idempotency_key;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  RETURN jsonb_build_object(
    'idempotency_key', v_request.idempotency_key,
    'store_id', v_request.store_id,
    'owner_user_id', v_request.owner_user_id,
    'full_name', v_request.full_name,
    'phone_normalized', v_request.phone_normalized,
    'phone_hash', v_request.phone_hash,
    'internal_email', v_request.internal_email,
    'generated_username', v_request.generated_username,
    'auth_user_id', v_request.auth_user_id,
    'app_user_id', v_request.app_user_id,
    'status', v_request.status
  );
END;
$seller_state$;

CREATE OR REPLACE FUNCTION public.attach_seller_auth_identity(
  p_idempotency_key UUID,
  p_auth_user_id UUID
) RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, pg_temp
AS $attach_seller$
DECLARE
  v_request public.seller_provisioning_requests%ROWTYPE;
  v_auth_email TEXT;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'Service role required';
  END IF;

  SELECT * INTO v_request
    FROM public.seller_provisioning_requests
   WHERE idempotency_key = p_idempotency_key
   FOR UPDATE;
  IF NOT FOUND OR p_auth_user_id IS NULL THEN
    RAISE EXCEPTION 'Seller provisioning request was not found';
  END IF;

  SELECT au.email INTO v_auth_email
    FROM auth.users au
   WHERE au.id = p_auth_user_id;
  IF v_auth_email IS DISTINCT FROM v_request.internal_email THEN
    RAISE EXCEPTION 'Auth identity does not match seller request';
  END IF;
  IF v_request.auth_user_id IS NOT NULL
     AND v_request.auth_user_id IS DISTINCT FROM p_auth_user_id THEN
    RAISE EXCEPTION 'Seller request is attached to a different Auth identity';
  END IF;

  UPDATE public.seller_provisioning_requests
     SET auth_user_id = p_auth_user_id,
         status = CASE WHEN app_user_id IS NULL THEN 'AUTH_CREATED' ELSE 'COMPLETED' END,
         updated_at = NOW()
   WHERE idempotency_key = p_idempotency_key;
  RETURN TRUE;
END;
$attach_seller$;

CREATE OR REPLACE FUNCTION public.complete_seller_provisioning(
  p_idempotency_key UUID,
  p_app_user_id UUID
) RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, pg_temp
AS $complete_seller$
DECLARE
  v_request public.seller_provisioning_requests%ROWTYPE;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'Service role required';
  END IF;

  SELECT * INTO v_request
    FROM public.seller_provisioning_requests
   WHERE idempotency_key = p_idempotency_key
   FOR UPDATE;
  IF NOT FOUND OR v_request.auth_user_id IS NULL OR p_app_user_id IS NULL THEN
    RAISE EXCEPTION 'Seller provisioning request is incomplete';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM public.users u
      JOIN public.user_roles ur ON ur.user_id = u.id AND ur.role_id = 'cashier'
     WHERE u.id = p_app_user_id
       AND u.store_id = v_request.store_id
       AND u.auth_user_id = v_request.auth_user_id
       AND u.phone_normalized = v_request.phone_normalized
       AND u.is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'Seller profile does not match provisioning request';
  END IF;

  IF v_request.app_user_id IS NOT NULL
     AND v_request.app_user_id IS DISTINCT FROM p_app_user_id THEN
    RAISE EXCEPTION 'Seller request is attached to a different app profile';
  END IF;

  UPDATE public.seller_provisioning_requests
     SET app_user_id = p_app_user_id,
         status = 'COMPLETED',
         updated_at = NOW()
   WHERE idempotency_key = p_idempotency_key;
  RETURN TRUE;
END;
$complete_seller$;

REVOKE ALL ON FUNCTION public.reserve_seller_provisioning(
  UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT
) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.reserve_seller_provisioning(
  UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT
) TO authenticated;

REVOKE ALL ON FUNCTION public.seller_provisioning_state(UUID)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.attach_seller_auth_identity(UUID, UUID)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.complete_seller_provisioning(UUID, UUID)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.seller_provisioning_state(UUID)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.attach_seller_auth_identity(UUID, UUID)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.complete_seller_provisioning(UUID, UUID)
  TO service_role;

COMMIT;
