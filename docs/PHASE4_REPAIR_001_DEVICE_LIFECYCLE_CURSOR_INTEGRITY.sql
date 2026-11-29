-- Stage 4 / Repair 001: explicit device lifecycle references and cursor integrity.
-- Apply after D3.2 R2/R3 migrations (006/007) and before client/staging acceptance.
-- last_pull_seq is the sole authoritative numeric checkpoint. cursor_value is retained
-- only as a synchronized legacy text mirror; it cannot diverge from last_pull_seq.
-- device_id remains the existing text API key while device_uuid provides a real FK.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('public.devices') IS NULL
     OR to_regclass('public.users') IS NULL
     OR to_regclass('public.device_credentials') IS NULL
     OR to_regclass('public.sync_cursors') IS NULL
     OR to_regclass('public.sync_delivery_pages') IS NULL THEN
    RAISE EXCEPTION 'Stage 4 requires devices, users, device_credentials, sync_cursors and sync_delivery_pages';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM public.device_credentials dc
      LEFT JOIN public.devices d ON d.id=dc.device_id
      LEFT JOIN public.users u ON u.id=dc.user_id
      LEFT JOIN public.users rb ON rb.id=dc.registered_by
     WHERE d.id IS NULL OR d.store_id IS DISTINCT FROM dc.store_id
        OR u.id IS NULL OR u.store_id IS DISTINCT FROM dc.store_id
        OR rb.id IS NULL OR rb.store_id IS DISTINCT FROM dc.store_id
  ) THEN
    RAISE EXCEPTION 'Device credentials contain missing or cross-store device/user references';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM public.sync_cursors sc
     WHERE sc.device_id !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        OR NOT EXISTS (
          SELECT 1 FROM public.devices d
           WHERE d.id::TEXT=sc.device_id AND d.store_id=sc.store_id
        )
  ) THEN
    RAISE EXCEPTION 'sync_cursors contains an invalid, unregistered or cross-store device reference';
  END IF;

  IF EXISTS (SELECT 1 FROM public.sync_cursors WHERE last_pull_seq < 0) THEN
    RAISE EXCEPTION 'sync_cursors contains a negative numeric cursor';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.sync_cursors
     WHERE cursor_value IS NOT NULL
       AND cursor_value !~ '^[0-9]+$'
  ) THEN
    RAISE EXCEPTION 'sync_cursors contains a non-numeric legacy cursor_value; manual review is required';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.sync_cursors
     WHERE cursor_value IS NOT NULL
       AND cursor_value::NUMERIC <> last_pull_seq::NUMERIC
  ) THEN
    RAISE EXCEPTION 'sync_cursors cursor_value disagrees with last_pull_seq; refusing to guess the authoritative checkpoint';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM public.sync_delivery_pages dp
      LEFT JOIN public.devices d ON d.id=dp.device_id
     WHERE d.id IS NULL OR d.store_id IS DISTINCT FROM dp.store_id
  ) THEN
    RAISE EXCEPTION 'sync_delivery_pages contains a missing or cross-store device reference';
  END IF;
END
$preflight$;

-- Composite unique keys are required as FK targets. UUID primary keys already
-- guarantee uniqueness; these indexes make the store pairing enforceable.
CREATE UNIQUE INDEX IF NOT EXISTS uq_devices_id_store_repair
    ON public.devices(id,store_id);
CREATE UNIQUE INDEX IF NOT EXISTS uq_users_id_store_stage4
    ON public.users(id,store_id);

-- A credential is valid only for a device and both user identities in the
-- same store. Existing single-column FKs remain as additional protection.
DO $credential_fks$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.device_credentials'::regclass
                 AND conname='fk_device_credentials_device_store_stage4') THEN
    ALTER TABLE public.device_credentials
      ADD CONSTRAINT fk_device_credentials_device_store_stage4
      FOREIGN KEY(device_id,store_id)
      REFERENCES public.devices(id,store_id) ON DELETE RESTRICT;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.device_credentials'::regclass
                 AND conname='fk_device_credentials_user_store_stage4') THEN
    ALTER TABLE public.device_credentials
      ADD CONSTRAINT fk_device_credentials_user_store_stage4
      FOREIGN KEY(user_id,store_id)
      REFERENCES public.users(id,store_id) ON DELETE RESTRICT;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.device_credentials'::regclass
                 AND conname='fk_device_credentials_registrar_store_stage4') THEN
    ALTER TABLE public.device_credentials
      ADD CONSTRAINT fk_device_credentials_registrar_store_stage4
      FOREIGN KEY(registered_by,store_id)
      REFERENCES public.users(id,store_id) ON DELETE RESTRICT;
  END IF;
END
$credential_fks$;

-- Keep the existing TEXT device_id API compatible, but back it with a UUID
-- column that participates in a real same-store FK. The trigger always derives
-- both compatibility fields from their authoritative values.
ALTER TABLE public.sync_cursors
  ADD COLUMN IF NOT EXISTS device_uuid UUID;

UPDATE public.sync_cursors
   SET device_uuid=device_id::UUID,
       cursor_value=last_pull_seq::TEXT
 WHERE device_uuid IS DISTINCT FROM device_id::UUID
    OR cursor_value IS DISTINCT FROM last_pull_seq::TEXT;

ALTER TABLE public.sync_cursors
  ALTER COLUMN device_uuid SET NOT NULL,
  ALTER COLUMN cursor_value SET NOT NULL;

DO $cursor_constraints$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.sync_cursors'::regclass
                 AND conname='sync_cursors_nonnegative_cursor_stage4') THEN
    ALTER TABLE public.sync_cursors
      ADD CONSTRAINT sync_cursors_nonnegative_cursor_stage4
      CHECK(last_pull_seq >= 0);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.sync_cursors'::regclass
                 AND conname='sync_cursors_cursor_mirror_stage4') THEN
    ALTER TABLE public.sync_cursors
      ADD CONSTRAINT sync_cursors_cursor_mirror_stage4
      CHECK(cursor_value = last_pull_seq::TEXT);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.sync_cursors'::regclass
                 AND conname='fk_sync_cursors_device_store_stage4') THEN
    ALTER TABLE public.sync_cursors
      ADD CONSTRAINT fk_sync_cursors_device_store_stage4
      FOREIGN KEY(device_uuid,store_id)
      REFERENCES public.devices(id,store_id) ON DELETE RESTRICT;
  END IF;
END
$cursor_constraints$;

-- Delivery pages are retained as ACK evidence. They must never outlive or point
-- across the store boundary of their issuing device.
DO $delivery_constraints$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.sync_delivery_pages'::regclass
                 AND conname='fk_sync_delivery_pages_device_store_stage4') THEN
    ALTER TABLE public.sync_delivery_pages
      ADD CONSTRAINT fk_sync_delivery_pages_device_store_stage4
      FOREIGN KEY(device_id,store_id)
      REFERENCES public.devices(id,store_id) ON DELETE RESTRICT;
  END IF;
END
$delivery_constraints$;

CREATE OR REPLACE FUNCTION public.normalize_sync_cursor_stage4()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,public,pg_temp
AS $normalize_cursor$
DECLARE
  v_device_uuid UUID;
BEGIN
  IF NEW.device_id IS NULL OR NULLIF(btrim(NEW.device_id),'') IS NULL THEN
    RAISE EXCEPTION 'A registered device ID is required for a sync cursor';
  END IF;
  BEGIN
    v_device_uuid := btrim(NEW.device_id)::UUID;
  EXCEPTION WHEN invalid_text_representation THEN
    RAISE EXCEPTION 'Sync cursor device_id must be a UUID';
  END;
  IF NEW.last_pull_seq IS NULL OR NEW.last_pull_seq < 0 THEN
    RAISE EXCEPTION 'Sync cursor must be a non-negative numeric value';
  END IF;

  NEW.device_uuid := v_device_uuid;
  NEW.device_id := v_device_uuid::TEXT;
  NEW.cursor_value := NEW.last_pull_seq::TEXT;
  RETURN NEW;
END;
$normalize_cursor$;

REVOKE ALL ON FUNCTION public.normalize_sync_cursor_stage4()
  FROM PUBLIC,anon,authenticated,service_role;

DROP TRIGGER IF EXISTS trg_sync_cursors_00_stage4_integrity ON public.sync_cursors;
CREATE TRIGGER trg_sync_cursors_00_stage4_integrity
  BEFORE INSERT OR UPDATE ON public.sync_cursors
  FOR EACH ROW EXECUTE FUNCTION public.normalize_sync_cursor_stage4();

COMMENT ON COLUMN public.sync_cursors.last_pull_seq IS
  'Canonical non-negative numeric per-device/per-table checkpoint. All cursor decisions use this column.';
COMMENT ON COLUMN public.sync_cursors.cursor_value IS
  'Legacy TEXT compatibility mirror maintained by normalize_sync_cursor_stage4; never an independent checkpoint.';
COMMENT ON COLUMN public.sync_cursors.device_uuid IS
  'Typed device identity used by the composite same-store FK; derived from the legacy TEXT device_id API key.';

-- The device credential lifecycle is intentionally derived from the credential
-- record: registration through register_sync_device (sync.manage) is approval;
-- token_hash present + revoked_at NULL is ACTIVE; token_hash NULL + revoked_at
-- set is REVOKED. Rotation is allowed only while ACTIVE. A revoked device is
-- never reactivated; replacement means registering a new device with a new ID.
-- devices.is_online is telemetry only and is never an authorization signal.
COMMENT ON TABLE public.device_credentials IS
  'Device lifecycle authority: owner-managed registration/approval, active credential rotation, irreversible revocation; is_online is not authorization.';

COMMIT;
