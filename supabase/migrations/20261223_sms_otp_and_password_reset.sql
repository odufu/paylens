-- ============================================================================
-- Migration: Rate-Limited SMS OTP, Phone Verification & Password Reset
-- Date: 2026-12-23
-- Target: PayLenze (fefreohwplsslphubodq)
-- ============================================================================

-- 1. Track verified phone state on profiles (protected against client spoofing)
ALTER TABLE public.profiles
    ADD COLUMN IF NOT EXISTS phone_verified BOOLEAN NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS phone_verified_at TIMESTAMPTZ;

-- Keep phone_verified & phone_verified_at immutable from direct client updates
CREATE OR REPLACE FUNCTION public.protect_sensitive_profile_columns()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF current_user IN ('authenticated', 'anon') THEN
    IF NEW.role IS DISTINCT FROM OLD.role
       OR NEW.wallet_balance IS DISTINCT FROM OLD.wallet_balance
       OR NEW.cashback_balance IS DISTINCT FROM OLD.cashback_balance
       OR NEW.loyalty_points IS DISTINCT FROM OLD.loyalty_points
       OR NEW.kyc_verified IS DISTINCT FROM OLD.kyc_verified
       OR NEW.kyc_tier IS DISTINCT FROM OLD.kyc_tier
       OR NEW.kyc_verified_name IS DISTINCT FROM OLD.kyc_verified_name
       OR NEW.bvn_hash IS DISTINCT FROM OLD.bvn_hash
       OR NEW.account_status IS DISTINCT FROM OLD.account_status
       OR NEW.risk_score IS DISTINCT FROM OLD.risk_score
       OR NEW.freeze_reason IS DISTINCT FROM OLD.freeze_reason
       OR NEW.first_funded_at IS DISTINCT FROM OLD.first_funded_at
       OR NEW.last_deposit_at IS DISTINCT FROM OLD.last_deposit_at
       OR NEW.last_payout_at IS DISTINCT FROM OLD.last_payout_at
       OR NEW.paystack_account_number IS DISTINCT FROM OLD.paystack_account_number
       OR NEW.paystack_bank_name IS DISTINCT FROM OLD.paystack_bank_name
       OR NEW.paystack_customer_code IS DISTINCT FROM OLD.paystack_customer_code
       OR NEW.transaction_pin_hash IS DISTINCT FROM OLD.transaction_pin_hash
       OR NEW.transaction_pin IS DISTINCT FROM OLD.transaction_pin
       OR NEW.pin_failed_attempts IS DISTINCT FROM OLD.pin_failed_attempts
       OR NEW.pin_locked_until IS DISTINCT FROM OLD.pin_locked_until
       OR NEW.phone_verified IS DISTINCT FROM OLD.phone_verified
       OR NEW.phone_verified_at IS DISTINCT FROM OLD.phone_verified_at
       OR (OLD.phone IS NOT NULL AND NEW.phone IS DISTINCT FROM OLD.phone) THEN
      RAISE EXCEPTION 'Forbidden: financial, KYC, PIN, Wallet ID, verification, and risk columns must be modified via authorized server RPCs.';
    END IF;
  END IF;
  NEW.updated_at := NOW();
  RETURN NEW;
END;
$function$;

-- 2. Single-row SMS OTP rate-limit & spending-cap configuration
CREATE TABLE IF NOT EXISTS public.sms_otp_config (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    enabled BOOLEAN NOT NULL DEFAULT true,
    sms_provider TEXT NOT NULL DEFAULT 'auto' CHECK (sms_provider IN ('auto', 'termii', 'twilio')),
    require_phone_verification BOOLEAN NOT NULL DEFAULT false,
    otp_expiry_minutes INTEGER NOT NULL DEFAULT 10 CHECK (otp_expiry_minutes BETWEEN 3 AND 30),
    per_phone_cooldown_seconds INTEGER NOT NULL DEFAULT 60 CHECK (per_phone_cooldown_seconds BETWEEN 30 AND 600),
    per_phone_hourly_cap INTEGER NOT NULL DEFAULT 3 CHECK (per_phone_hourly_cap BETWEEN 1 AND 20),
    per_phone_daily_cap INTEGER NOT NULL DEFAULT 5 CHECK (per_phone_daily_cap BETWEEN 1 AND 50),
    per_ip_hourly_cap INTEGER NOT NULL DEFAULT 8 CHECK (per_ip_hourly_cap BETWEEN 1 AND 100),
    global_daily_cap INTEGER NOT NULL DEFAULT 200 CHECK (global_daily_cap BETWEEN 1 AND 50000),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO public.sms_otp_config (id)
VALUES (1)
ON CONFLICT (id) DO NOTHING;

ALTER TABLE public.sms_otp_config ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins can read sms_otp_config" ON public.sms_otp_config;
CREATE POLICY "Admins can read sms_otp_config"
    ON public.sms_otp_config FOR SELECT
    TO authenticated
    USING (public.is_admin((SELECT auth.uid())));

DROP POLICY IF EXISTS "Admins can update sms_otp_config" ON public.sms_otp_config;
CREATE POLICY "Admins can update sms_otp_config"
    ON public.sms_otp_config FOR UPDATE
    TO authenticated
    USING (public.is_admin((SELECT auth.uid())))
    WITH CHECK (public.is_admin((SELECT auth.uid())));

REVOKE ALL ON public.sms_otp_config FROM PUBLIC, anon;
GRANT SELECT, UPDATE ON public.sms_otp_config TO authenticated;
GRANT ALL ON public.sms_otp_config TO service_role;

-- 3. Hashed SMS OTP & single-use password reset tokens (service_role only)
CREATE TABLE IF NOT EXISTS public.sms_otp_codes (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    phone TEXT NOT NULL,
    purpose TEXT NOT NULL CHECK (purpose IN ('phone_verify', 'password_reset')),
    code_hash TEXT NOT NULL,
    reset_token_hash TEXT,
    attempts SMALLINT NOT NULL DEFAULT 0,
    max_attempts SMALLINT NOT NULL DEFAULT 5,
    expires_at TIMESTAMPTZ NOT NULL,
    verified_at TIMESTAMPTZ,
    consumed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_sms_otp_codes_lookup
    ON public.sms_otp_codes (phone, purpose, created_at DESC)
    WHERE consumed_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_sms_otp_codes_expiry
    ON public.sms_otp_codes (expires_at);

ALTER TABLE public.sms_otp_codes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.sms_otp_codes FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.sms_otp_codes TO service_role;

-- 4. SMS send audit & rate-limiting ledger (admin read-only, service_role writes)
CREATE TABLE IF NOT EXISTS public.sms_send_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    phone TEXT NOT NULL,
    ip_address TEXT NOT NULL DEFAULT 'unknown',
    purpose TEXT NOT NULL,
    provider TEXT NOT NULL DEFAULT 'none',
    status TEXT NOT NULL CHECK (status IN ('pending', 'sent', 'failed', 'suppressed', 'rate_limited')),
    provider_message_id TEXT,
    error_detail TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_sms_send_logs_phone_time
    ON public.sms_send_logs (phone, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_sms_send_logs_ip_time
    ON public.sms_send_logs (ip_address, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_sms_send_logs_created_status
    ON public.sms_send_logs (created_at DESC, status);

ALTER TABLE public.sms_send_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins can view sms_send_logs" ON public.sms_send_logs;
CREATE POLICY "Admins can view sms_send_logs"
    ON public.sms_send_logs FOR SELECT
    TO authenticated
    USING (public.is_admin((SELECT auth.uid())));

REVOKE ALL ON public.sms_send_logs FROM PUBLIC, anon;
GRANT SELECT ON public.sms_send_logs TO authenticated;
GRANT ALL ON public.sms_send_logs TO service_role;

-- 5. Atomic check-and-reserve RPC (prevents concurrent SMS pumping & budget overrun)
CREATE OR REPLACE FUNCTION public.check_and_reserve_sms_send(
    p_phone TEXT,
    p_ip TEXT,
    p_purpose TEXT
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $function$
DECLARE
    v_cfg public.sms_otp_config%ROWTYPE;
    v_global_24h INTEGER;
    v_ip_1h INTEGER;
    v_phone_1h INTEGER;
    v_phone_24h INTEGER;
    v_last_sent TIMESTAMPTZ;
    v_wait INTEGER;
    v_log_id UUID;
    v_clean_ip TEXT := COALESCE(NULLIF(TRIM(p_ip), ''), 'unknown');
BEGIN
    -- Serialize reservation checks so parallel bots cannot bypass spending caps
    PERFORM pg_advisory_xact_lock(7291048821);

    SELECT * INTO v_cfg FROM public.sms_otp_config WHERE id = 1;
    IF NOT FOUND THEN
        RETURN jsonb_build_object(
            'allowed', false,
            'reason', 'missing_config',
            'message', 'SMS service configuration is missing.'
        );
    END IF;

    IF NOT v_cfg.enabled THEN
        RETURN jsonb_build_object(
            'allowed', false,
            'reason', 'disabled',
            'message', 'SMS verification is temporarily disabled.'
        );
    END IF;

    -- Hard global daily SMS budget circuit breaker (counts only billable pending/sent attempts)
    SELECT COUNT(*) INTO v_global_24h
    FROM public.sms_send_logs
    WHERE status IN ('pending', 'sent')
      AND created_at > NOW() - INTERVAL '24 hours';

    IF v_global_24h >= v_cfg.global_daily_cap THEN
        INSERT INTO public.sms_send_logs (phone, ip_address, purpose, status, error_detail)
        VALUES (p_phone, v_clean_ip, p_purpose, 'rate_limited', 'global_daily_cap');
        RETURN jsonb_build_object(
            'allowed', false,
            'reason', 'global_daily_cap',
            'message', 'Daily SMS limit reached. Please try again later.'
        );
    END IF;

    -- Per-IP hourly limit (blocks distributed SMS pumping / phone probing)
    SELECT COUNT(*) INTO v_ip_1h
    FROM public.sms_send_logs
    WHERE ip_address = v_clean_ip
      AND status IN ('pending', 'sent', 'suppressed')
      AND created_at > NOW() - INTERVAL '1 hour';

    IF v_clean_ip <> 'unknown' AND v_ip_1h >= v_cfg.per_ip_hourly_cap THEN
        INSERT INTO public.sms_send_logs (phone, ip_address, purpose, status, error_detail)
        VALUES (p_phone, v_clean_ip, p_purpose, 'rate_limited', 'per_ip_hourly_cap');
        RETURN jsonb_build_object(
            'allowed', false,
            'reason', 'per_ip_hourly_cap',
            'retry_after_seconds', 900,
            'message', 'Too many SMS requests from this network. Please wait and try again.'
        );
    END IF;

    -- Per-phone cooldown
    SELECT created_at INTO v_last_sent
    FROM public.sms_send_logs
    WHERE phone = p_phone
      AND status IN ('pending', 'sent', 'suppressed')
    ORDER BY created_at DESC
    LIMIT 1;

    IF v_last_sent IS NOT NULL THEN
        v_wait := CEIL(v_cfg.per_phone_cooldown_seconds - EXTRACT(EPOCH FROM (NOW() - v_last_sent)))::INTEGER;
        IF v_wait > 0 THEN
            RETURN jsonb_build_object(
                'allowed', false,
                'reason', 'cooldown',
                'retry_after_seconds', v_wait,
                'message', 'Please wait ' || v_wait || ' seconds before requesting another code.'
            );
        END IF;
    END IF;

    -- Per-phone hourly limit
    SELECT COUNT(*) INTO v_phone_1h
    FROM public.sms_send_logs
    WHERE phone = p_phone
      AND status IN ('pending', 'sent', 'suppressed')
      AND created_at > NOW() - INTERVAL '1 hour';

    IF v_phone_1h >= v_cfg.per_phone_hourly_cap THEN
        INSERT INTO public.sms_send_logs (phone, ip_address, purpose, status, error_detail)
        VALUES (p_phone, v_clean_ip, p_purpose, 'rate_limited', 'per_phone_hourly_cap');
        RETURN jsonb_build_object(
            'allowed', false,
            'reason', 'per_phone_hourly_cap',
            'retry_after_seconds', 1800,
            'message', 'Maximum codes per hour reached for this number. Please try again later.'
        );
    END IF;

    -- Per-phone daily limit
    SELECT COUNT(*) INTO v_phone_24h
    FROM public.sms_send_logs
    WHERE phone = p_phone
      AND status IN ('pending', 'sent', 'suppressed')
      AND created_at > NOW() - INTERVAL '24 hours';

    IF v_phone_24h >= v_cfg.per_phone_daily_cap THEN
        INSERT INTO public.sms_send_logs (phone, ip_address, purpose, status, error_detail)
        VALUES (p_phone, v_clean_ip, p_purpose, 'rate_limited', 'per_phone_daily_cap');
        RETURN jsonb_build_object(
            'allowed', false,
            'reason', 'per_phone_daily_cap',
            'retry_after_seconds', 3600,
            'message', 'Daily code limit reached for this phone number. Please try again tomorrow.'
        );
    END IF;

    -- Reserve slot before making external paid SMS call
    INSERT INTO public.sms_send_logs (phone, ip_address, purpose, status)
    VALUES (p_phone, v_clean_ip, p_purpose, 'pending')
    RETURNING id INTO v_log_id;

    RETURN jsonb_build_object(
        'allowed', true,
        'log_id', v_log_id,
        'sms_provider', v_cfg.sms_provider,
        'otp_expiry_minutes', v_cfg.otp_expiry_minutes,
        'cooldown_seconds', v_cfg.per_phone_cooldown_seconds
    );
END;
$function$;

REVOKE ALL ON FUNCTION public.check_and_reserve_sms_send(TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.check_and_reserve_sms_send(TEXT, TEXT, TEXT) TO service_role;

-- 6. Finalize SMS send log after provider call
CREATE OR REPLACE FUNCTION public.finalize_sms_send_log(
    p_log_id UUID,
    p_status TEXT,
    p_provider TEXT,
    p_message_id TEXT DEFAULT NULL,
    p_error TEXT DEFAULT NULL
) RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
BEGIN
    IF p_status NOT IN ('sent', 'failed', 'suppressed', 'rate_limited') THEN
        RAISE EXCEPTION 'Invalid SMS log status.';
    END IF;

    UPDATE public.sms_send_logs
       SET status = p_status,
           provider = COALESCE(NULLIF(TRIM(p_provider), ''), 'none'),
           provider_message_id = p_message_id,
           error_detail = LEFT(p_error, 300)
     WHERE id = p_log_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.finalize_sms_send_log(UUID, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.finalize_sms_send_log(UUID, TEXT, TEXT, TEXT, TEXT) TO service_role;

-- 7. Store bcrypt-hashed OTP (invalidating prior active OTPs for same phone+purpose)
CREATE OR REPLACE FUNCTION public.store_sms_otp_hash(
    p_user_id UUID,
    p_phone TEXT,
    p_purpose TEXT,
    p_code TEXT,
    p_expiry_minutes INTEGER DEFAULT 10
) RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $function$
DECLARE
    v_id UUID;
BEGIN
    IF p_purpose NOT IN ('phone_verify', 'password_reset') THEN
        RAISE EXCEPTION 'Invalid OTP purpose.';
    END IF;
    IF p_code IS NULL OR p_code !~ '^[0-9]{6}$' THEN
        RAISE EXCEPTION 'OTP must be 6 digits.';
    END IF;

    UPDATE public.sms_otp_codes
       SET consumed_at = NOW()
     WHERE phone = p_phone
       AND purpose = p_purpose
       AND consumed_at IS NULL;

    INSERT INTO public.sms_otp_codes (
        user_id,
        phone,
        purpose,
        code_hash,
        expires_at
    ) VALUES (
        p_user_id,
        p_phone,
        p_purpose,
        extensions.crypt(p_code, extensions.gen_salt('bf')),
        NOW() + make_interval(mins => LEAST(GREATEST(COALESCE(p_expiry_minutes, 10), 3), 30))
    )
    RETURNING id INTO v_id;

    RETURN v_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.store_sms_otp_hash(UUID, TEXT, TEXT, TEXT, INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.store_sms_otp_hash(UUID, TEXT, TEXT, TEXT, INTEGER) TO service_role;

-- 8. Verify 6-digit OTP with attempt lockout & optional reset token issuance
CREATE OR REPLACE FUNCTION public.verify_sms_otp_code(
    p_phone TEXT,
    p_purpose TEXT,
    p_code TEXT,
    p_reset_token_hash TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $function$
DECLARE
    v_row public.sms_otp_codes%ROWTYPE;
BEGIN
    SELECT * INTO v_row
    FROM public.sms_otp_codes
    WHERE phone = p_phone
      AND purpose = p_purpose
      AND consumed_at IS NULL
      AND verified_at IS NULL
    ORDER BY created_at DESC
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object(
            'valid', false,
            'error', 'No active verification code found. Please request a new code.'
        );
    END IF;

    IF v_row.expires_at < NOW() THEN
        UPDATE public.sms_otp_codes SET consumed_at = NOW() WHERE id = v_row.id;
        RETURN jsonb_build_object(
            'valid', false,
            'error', 'This code has expired. Please request a new one.'
        );
    END IF;

    IF v_row.attempts >= v_row.max_attempts THEN
        UPDATE public.sms_otp_codes SET consumed_at = NOW() WHERE id = v_row.id;
        RETURN jsonb_build_object(
            'valid', false,
            'locked', true,
            'error', 'Too many incorrect attempts. Please request a new code.'
        );
    END IF;

    IF extensions.crypt(COALESCE(p_code, ''), v_row.code_hash) = v_row.code_hash THEN
        IF p_purpose = 'phone_verify' THEN
            UPDATE public.sms_otp_codes
               SET verified_at = NOW(),
                   consumed_at = NOW()
             WHERE id = v_row.id;

            IF v_row.user_id IS NOT NULL THEN
                UPDATE public.profiles
                   SET phone_verified = true,
                       phone_verified_at = NOW(),
                       updated_at = NOW()
                 WHERE id = v_row.user_id;
            END IF;

            RETURN jsonb_build_object('valid', true, 'user_id', v_row.user_id);
        ELSE
            -- password_reset: bind single-use reset token hash valid for 10 minutes
            IF p_reset_token_hash IS NULL OR length(p_reset_token_hash) < 32 THEN
                RAISE EXCEPTION 'Reset token hash is required.';
            END IF;

            UPDATE public.sms_otp_codes
               SET verified_at = NOW(),
                   reset_token_hash = p_reset_token_hash,
                   expires_at = NOW() + INTERVAL '10 minutes'
             WHERE id = v_row.id;

            RETURN jsonb_build_object('valid', true, 'user_id', v_row.user_id);
        END IF;
    END IF;

    -- Wrong OTP
    UPDATE public.sms_otp_codes
       SET attempts = attempts + 1,
           consumed_at = CASE WHEN attempts + 1 >= max_attempts THEN NOW() ELSE NULL END
     WHERE id = v_row.id;

    IF v_row.attempts + 1 >= v_row.max_attempts THEN
        RETURN jsonb_build_object(
            'valid', false,
            'locked', true,
            'attempts_remaining', 0,
            'error', 'Too many incorrect attempts. Please request a new code.'
        );
    END IF;

    RETURN jsonb_build_object(
        'valid', false,
        'attempts_remaining', v_row.max_attempts - (v_row.attempts + 1),
        'error', 'Incorrect code. ' || (v_row.max_attempts - (v_row.attempts + 1)) || ' attempts remaining.'
    );
END;
$function$;

REVOKE ALL ON FUNCTION public.verify_sms_otp_code(TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_sms_otp_code(TEXT, TEXT, TEXT, TEXT) TO service_role;

-- 9. Atomically consume single-use password reset token
CREATE OR REPLACE FUNCTION public.consume_password_reset_token(
    p_phone TEXT,
    p_reset_token_hash TEXT
) RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
    v_user_id UUID;
BEGIN
    UPDATE public.sms_otp_codes
       SET consumed_at = NOW()
     WHERE phone = p_phone
       AND purpose = 'password_reset'
       AND verified_at IS NOT NULL
       AND consumed_at IS NULL
       AND expires_at > NOW()
       AND reset_token_hash = p_reset_token_hash
    RETURNING user_id INTO v_user_id;

    RETURN v_user_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.consume_password_reset_token(TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.consume_password_reset_token(TEXT, TEXT) TO service_role;
