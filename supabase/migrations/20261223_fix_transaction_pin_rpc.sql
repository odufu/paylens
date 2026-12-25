-- Fix Transaction PIN RPCs:
-- 1. pgcrypto is installed in `extensions` schema, so qualify extensions.crypt / extensions.gen_salt.
-- 2. Replace double-escaped regex '^\\d{4}$' with unambiguous '^[0-9]{4}$'.
-- Target project: PayLense (fefreohwplsslphubodq)

CREATE OR REPLACE FUNCTION public.set_transaction_pin(p_pin text)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;
  IF p_pin IS NULL OR p_pin !~ '^[0-9]{4}$' THEN
    RAISE EXCEPTION 'PIN must be exactly 4 numeric digits.';
  END IF;

  UPDATE public.profiles
     SET transaction_pin_hash = extensions.crypt(p_pin, extensions.gen_salt('bf')),
         transaction_pin = NULL,
         pin_failed_attempts = 0,
         pin_locked_until = NULL,
         updated_at = NOW()
   WHERE id = v_uid;

  RETURN TRUE;
END;
$$;

CREATE OR REPLACE FUNCTION public.verify_transaction_pin(p_pin text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_hash text;
  v_attempts smallint;
  v_locked_until timestamptz;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('valid', false, 'error', 'Authentication required.');
  END IF;

  SELECT transaction_pin_hash, pin_failed_attempts, pin_locked_until
    INTO v_hash, v_attempts, v_locked_until
  FROM public.profiles
  WHERE id = v_uid
  FOR UPDATE;

  IF v_hash IS NULL THEN
    RETURN jsonb_build_object('valid', false, 'error', 'No transaction PIN configured.');
  END IF;

  IF v_locked_until IS NOT NULL AND v_locked_until > NOW() THEN
    RETURN jsonb_build_object('valid', false, 'locked', true, 'error', 'PIN temporarily locked due to too many failed attempts. Try again later.');
  END IF;

  IF extensions.crypt(COALESCE(p_pin, ''), v_hash) = v_hash THEN
    UPDATE public.profiles
       SET pin_failed_attempts = 0,
           pin_locked_until = NULL,
           updated_at = NOW()
     WHERE id = v_uid;
    RETURN jsonb_build_object('valid', true);
  END IF;

  v_attempts := COALESCE(v_attempts, 0) + 1;
  IF v_attempts >= 5 THEN
    UPDATE public.profiles
       SET pin_failed_attempts = v_attempts,
           pin_locked_until = NOW() + INTERVAL '15 minutes',
           updated_at = NOW()
     WHERE id = v_uid;
    RETURN jsonb_build_object('valid', false, 'locked', true, 'error', 'Too many failed attempts. PIN locked for 15 minutes.');
  END IF;

  UPDATE public.profiles
     SET pin_failed_attempts = v_attempts,
         updated_at = NOW()
   WHERE id = v_uid;

  RETURN jsonb_build_object('valid', false, 'attempts_remaining', 5 - v_attempts, 'error', 'Incorrect Transaction PIN.');
END;
$$;

REVOKE ALL ON FUNCTION public.set_transaction_pin(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.verify_transaction_pin(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_transaction_pin(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.verify_transaction_pin(text) TO authenticated, service_role;
