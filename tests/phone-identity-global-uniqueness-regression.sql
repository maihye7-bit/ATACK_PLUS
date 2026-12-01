-- Regression tests for canonical phone normalization and global uniqueness.
-- Run after ATACK_PLUS_PHONE_IDENTITY_GLOBAL_UNIQUENESS.sql in a disposable DB.
BEGIN;

DO $test$
DECLARE
  v TEXT;
  v_duplicate_rejected BOOLEAN := FALSE;
BEGIN
  v := public.normalize_phone_e164('0550 123 456');
  IF v IS DISTINCT FROM '+213550123456' THEN
    RAISE EXCEPTION 'Algerian national format normalization failed: %', v;
  END IF;

  IF public.normalize_phone_e164('+213 (550) 123-456') IS DISTINCT FROM '+213550123456' THEN
    RAISE EXCEPTION 'International formatted number normalization failed';
  END IF;

  IF public.normalize_phone_e164('00213550123456') IS DISTINCT FROM '+213550123456' THEN
    RAISE EXCEPTION '00 international prefix normalization failed';
  END IF;

  IF public.normalize_phone_e164('0550123456 ext 2') IS NOT NULL THEN
    RAISE EXCEPTION 'Phone extension or alphabetic input must be rejected';
  END IF;

  IF public.normalize_phone_e164('550123456') IS NOT NULL THEN
    RAISE EXCEPTION 'Ambiguous national number without leading zero must be rejected';
  END IF;

  CREATE TEMP TABLE phone_uniqueness_probe (
    phone_normalized TEXT UNIQUE
  ) ON COMMIT DROP;

  INSERT INTO phone_uniqueness_probe VALUES ('+213550123456');
  BEGIN
    INSERT INTO phone_uniqueness_probe
    VALUES (public.normalize_phone_e164('+213 550 123 456'));
  EXCEPTION WHEN unique_violation THEN
    v_duplicate_rejected := TRUE;
  END;

  IF NOT v_duplicate_rejected THEN
    RAISE EXCEPTION 'Equivalent phone formats were not treated as duplicates';
  END IF;
END;
$test$;

ROLLBACK;
