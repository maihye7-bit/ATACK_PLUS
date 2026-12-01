-- ATACK PLUS: globally unique canonical phone identity for app users.
-- Apply only to a disposable/local database until separately approved for hosted use.
BEGIN;

CREATE OR REPLACE FUNCTION public.normalize_phone_e164(p_phone TEXT)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
STRICT
SET search_path=pg_catalog
AS $normalize_phone$
DECLARE
  v TEXT;
  v_digits TEXT;
BEGIN
  v := btrim(p_phone);
  IF v = '' THEN RETURN NULL; END IF;

  -- Permit only common visual separators; reject extensions and alphabetic input.
  v := regexp_replace(v, '[[:space:]().-]', '', 'g');
  IF v !~ '^\+?[0-9]+$' THEN RETURN NULL; END IF;

  IF left(v, 2) = '00' THEN
    v := '+' || substr(v, 3);
  ELSIF left(v, 1) <> '+' THEN
    -- Algeria is the agreed default only for national-format input.
    IF v ~ '^0[0-9]{9}$' THEN
      v := '+213' || substr(v, 2);
    ELSE
      RETURN NULL;
    END IF;
  END IF;

  v_digits := substr(v, 2);
  IF v !~ '^\+[1-9][0-9]{7,14}$' THEN RETURN NULL; END IF;
  RETURN '+' || v_digits;
END;
$normalize_phone$;

ALTER TABLE public.users
  ADD COLUMN IF NOT EXISTS phone_normalized TEXT;

DO $preflight$
DECLARE
  v_invalid INTEGER;
BEGIN
  SELECT count(*) INTO v_invalid
    FROM public.users
   WHERE NULLIF(btrim(phone), '') IS NOT NULL
     AND public.normalize_phone_e164(phone) IS NULL;

  IF v_invalid > 0 THEN
    RAISE EXCEPTION
      'PHONE_NORMALIZATION_PREFLIGHT_FAILED: % existing user phone value(s) are invalid; correct them before retrying',
      v_invalid;
  END IF;
END;
$preflight$;

UPDATE public.users
   SET phone_normalized = public.normalize_phone_e164(phone);

DO $duplicate_preflight$
DECLARE
  v_duplicates TEXT;
BEGIN
  SELECT string_agg(phone_normalized, ', ' ORDER BY phone_normalized)
    INTO v_duplicates
    FROM (
      SELECT phone_normalized
        FROM public.users
       WHERE phone_normalized IS NOT NULL
       GROUP BY phone_normalized
      HAVING count(*) > 1
       ORDER BY phone_normalized
       LIMIT 20
    ) d;

  IF v_duplicates IS NOT NULL THEN
    RAISE EXCEPTION
      'PHONE_NORMALIZATION_DUPLICATES: resolve globally duplicated canonical phone values before retrying: %',
      v_duplicates;
  END IF;
END;
$duplicate_preflight$;

CREATE OR REPLACE FUNCTION public.set_user_phone_normalized()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path=public,pg_temp
AS $set_phone$
BEGIN
  NEW.phone_normalized := public.normalize_phone_e164(NEW.phone);
  IF NULLIF(btrim(NEW.phone), '') IS NOT NULL
     AND NEW.phone_normalized IS NULL THEN
    RAISE EXCEPTION 'Invalid phone number; use an Algerian national number or an international number';
  END IF;
  RETURN NEW;
END;
$set_phone$;

DROP TRIGGER IF EXISTS trg_users_phone_normalized ON public.users;
CREATE TRIGGER trg_users_phone_normalized
BEFORE INSERT OR UPDATE OF phone ON public.users
FOR EACH ROW EXECUTE FUNCTION public.set_user_phone_normalized();

CREATE UNIQUE INDEX IF NOT EXISTS uq_users_phone_normalized_global
  ON public.users(phone_normalized)
  WHERE phone_normalized IS NOT NULL;

REVOKE ALL ON FUNCTION public.normalize_phone_e164(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.set_user_phone_normalized() FROM PUBLIC, anon, authenticated;

COMMIT;
