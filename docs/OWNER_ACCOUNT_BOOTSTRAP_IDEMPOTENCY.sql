-- Trusted first-owner bootstrap ledger and rate-limit boundary.
-- Apply only to disposable/local CI databases until separately approved.
BEGIN;

CREATE TABLE IF NOT EXISTS public.owner_bootstrap_requests (
  idempotency_hash TEXT PRIMARY KEY CHECK (idempotency_hash ~ '^[0-9a-f]{64}$'),
  request_hash TEXT NOT NULL CHECK (request_hash ~ '^[0-9a-f]{64}$'),
  internal_email TEXT NOT NULL UNIQUE,
  generated_username TEXT NOT NULL UNIQUE,
  store_name TEXT NOT NULL,
  full_name TEXT NOT NULL,
  auth_user_id UUID UNIQUE,
  store_id UUID,
  app_user_id UUID,
  state TEXT NOT NULL DEFAULT 'reserved'
    CHECK (state IN ('reserved', 'auth_created', 'completed')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT owner_bootstrap_store_fk
    FOREIGN KEY (store_id) REFERENCES public.stores(id) ON DELETE SET NULL,
  CONSTRAINT owner_bootstrap_app_user_fk
    FOREIGN KEY (app_user_id) REFERENCES public.users(id) ON DELETE SET NULL
);

CREATE TABLE IF NOT EXISTS public.owner_bootstrap_rate_limits (
  ip_fingerprint TEXT PRIMARY KEY CHECK (ip_fingerprint ~ '^[0-9a-f]{64}$'),
  window_started_at TIMESTAMPTZ NOT NULL,
  attempt_count INTEGER NOT NULL CHECK (attempt_count >= 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.owner_bootstrap_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.owner_bootstrap_rate_limits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.owner_bootstrap_requests FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.owner_bootstrap_rate_limits FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.owner_bootstrap_requests TO service_role;
GRANT SELECT, INSERT, UPDATE ON TABLE public.owner_bootstrap_rate_limits TO service_role;

CREATE OR REPLACE FUNCTION public.reserve_owner_bootstrap(
  p_idempotency_hash TEXT,
  p_request_hash TEXT,
  p_internal_email TEXT,
  p_generated_username TEXT,
  p_store_name TEXT,
  p_full_name TEXT,
  p_ip_fingerprint TEXT
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, pg_temp
AS $$
DECLARE
  v_request public.owner_bootstrap_requests%ROWTYPE;
  v_attempts INTEGER;
BEGIN
  IF p_idempotency_hash !~ '^[0-9a-f]{64}$'
     OR p_request_hash !~ '^[0-9a-f]{64}$'
     OR p_ip_fingerprint !~ '^[0-9a-f]{64}$'
     OR p_internal_email !~ '^owner-[0-9a-f]{64}@auth[.]atack[.]invalid$'
     OR p_generated_username !~ '^owner_[0-9a-f]{32}$'
     OR NULLIF(btrim(p_store_name), '') IS NULL
     OR NULLIF(btrim(p_full_name), '') IS NULL THEN
    RAISE EXCEPTION 'Invalid owner bootstrap reservation';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(p_idempotency_hash, 0));

  -- Count every request, including retries with an existing idempotency key.
  INSERT INTO public.owner_bootstrap_rate_limits(
    ip_fingerprint, window_started_at, attempt_count
  ) VALUES (p_ip_fingerprint, now(), 1)
  ON CONFLICT (ip_fingerprint) DO UPDATE
    SET window_started_at = CASE
          WHEN public.owner_bootstrap_rate_limits.window_started_at <= now() - interval '1 hour'
            THEN now()
          ELSE public.owner_bootstrap_rate_limits.window_started_at
        END,
        attempt_count = CASE
          WHEN public.owner_bootstrap_rate_limits.window_started_at <= now() - interval '1 hour'
            THEN 1
          ELSE public.owner_bootstrap_rate_limits.attempt_count + 1
        END,
        updated_at = now()
  RETURNING attempt_count INTO v_attempts;

  IF v_attempts > 8 THEN
    RAISE EXCEPTION 'OWNER_BOOTSTRAP_RATE_LIMITED';
  END IF;

  SELECT * INTO v_request
    FROM public.owner_bootstrap_requests
   WHERE idempotency_hash = p_idempotency_hash
   FOR UPDATE;

  IF FOUND THEN
    IF v_request.request_hash <> p_request_hash THEN
      RAISE EXCEPTION 'OWNER_BOOTSTRAP_IDEMPOTENCY_MISMATCH';
    END IF;
    RETURN jsonb_build_object(
      'state', v_request.state,
      'internal_email', v_request.internal_email,
      'generated_username', v_request.generated_username,
      'store_name', v_request.store_name,
      'full_name', v_request.full_name,
      'auth_user_id', v_request.auth_user_id,
      'store_id', v_request.store_id,
      'app_user_id', v_request.app_user_id
    );
  END IF;

  INSERT INTO public.owner_bootstrap_requests(
    idempotency_hash, request_hash, internal_email, generated_username,
    store_name, full_name, state
  ) VALUES (
    p_idempotency_hash, p_request_hash, p_internal_email, p_generated_username,
    btrim(p_store_name), btrim(p_full_name), 'reserved'
  )
  RETURNING * INTO v_request;

  RETURN jsonb_build_object(
    'state', v_request.state,
    'internal_email', v_request.internal_email,
    'generated_username', v_request.generated_username,
      'store_name', v_request.store_name,
      'full_name', v_request.full_name,
    'auth_user_id', v_request.auth_user_id,
    'store_id', v_request.store_id,
    'app_user_id', v_request.app_user_id
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.lookup_owner_bootstrap_auth_user(p_internal_email TEXT)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, pg_temp
AS $$
DECLARE
  v_auth_user_id UUID;
BEGIN
  IF p_internal_email !~ '^owner-[0-9a-f]{64}@auth[.]atack[.]invalid$' THEN
    RAISE EXCEPTION 'Invalid internal owner identifier';
  END IF;
  SELECT id INTO v_auth_user_id
    FROM auth.users
   WHERE email = p_internal_email
   LIMIT 1;
  RETURN v_auth_user_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.attach_owner_bootstrap_auth_user(
  p_idempotency_hash TEXT,
  p_auth_user_id UUID
) RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, pg_temp
AS $$
DECLARE
  v_email TEXT;
  v_existing UUID;
BEGIN
  SELECT internal_email, auth_user_id
    INTO v_email, v_existing
    FROM public.owner_bootstrap_requests
   WHERE idempotency_hash = p_idempotency_hash
   FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (
    SELECT 1 FROM auth.users WHERE id = p_auth_user_id AND email = v_email
  ) THEN
    RETURN FALSE;
  END IF;
  IF v_existing IS NOT NULL AND v_existing <> p_auth_user_id THEN
    RETURN FALSE;
  END IF;
  UPDATE public.owner_bootstrap_requests
     SET auth_user_id = p_auth_user_id,
         state = CASE WHEN state = 'completed' THEN state ELSE 'auth_created' END,
         updated_at = now()
   WHERE idempotency_hash = p_idempotency_hash;
  RETURN TRUE;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_owner_bootstrap_result(p_auth_user_id UUID)
RETURNS JSONB
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, pg_temp
AS $$
  SELECT jsonb_build_object(
    'auth_user_id', u.auth_user_id,
    'app_user_id', u.id,
    'store_id', u.store_id
  )
  FROM public.users u
  JOIN public.user_roles ur ON ur.user_id = u.id AND ur.role_id = 'owner'
  JOIN public.stores s ON s.id = u.store_id
  WHERE u.auth_user_id = p_auth_user_id
    AND u.is_active = TRUE
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.complete_owner_bootstrap(
  p_idempotency_hash TEXT,
  p_auth_user_id UUID,
  p_store_id UUID,
  p_app_user_id UUID
) RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, pg_temp
AS $$
DECLARE
  v_updated INTEGER;
BEGIN
  IF NOT EXISTS (
    SELECT 1
      FROM public.users u
      JOIN public.user_roles ur ON ur.user_id = u.id AND ur.role_id = 'owner'
    WHERE u.id = p_app_user_id
      AND u.auth_user_id = p_auth_user_id
      AND u.store_id = p_store_id
      AND u.is_active = TRUE
  ) THEN
    RETURN FALSE;
  END IF;

  UPDATE public.owner_bootstrap_requests
     SET auth_user_id = p_auth_user_id,
         store_id = p_store_id,
         app_user_id = p_app_user_id,
         state = 'completed',
         updated_at = now()
   WHERE idempotency_hash = p_idempotency_hash
     AND (auth_user_id IS NULL OR auth_user_id = p_auth_user_id);
  GET DIAGNOSTICS v_updated = ROW_COUNT;
  RETURN v_updated = 1;
END;
$$;

REVOKE ALL ON FUNCTION public.reserve_owner_bootstrap(TEXT,TEXT,TEXT,TEXT,TEXT,TEXT,TEXT)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.lookup_owner_bootstrap_auth_user(TEXT)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.attach_owner_bootstrap_auth_user(TEXT,UUID)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_owner_bootstrap_result(UUID)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.complete_owner_bootstrap(TEXT,UUID,UUID,UUID)
  FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.reserve_owner_bootstrap(TEXT,TEXT,TEXT,TEXT,TEXT,TEXT,TEXT)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.lookup_owner_bootstrap_auth_user(TEXT)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.attach_owner_bootstrap_auth_user(TEXT,UUID)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.get_owner_bootstrap_result(UUID)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.complete_owner_bootstrap(TEXT,UUID,UUID,UUID)
  TO service_role;

COMMIT;
