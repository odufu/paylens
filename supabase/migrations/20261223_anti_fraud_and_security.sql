-- ============================================================================
-- Pay Lenses (mspay) — Anti-Fraud, Anti-Mule Ring & Security Hardening Migration
-- Date: 2026-12-23
--
-- Mitigates synthetic identity harvesting, mule rings, probe accounts,
-- client-side balance tampering, plaintext PIN storage, and forged credits.
-- Safe to run multiple times (idempotent).
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ----------------------------------------------------------------------------
-- 1. PROFILE SECURITY, KYC TIER & PIN HASH COLUMNS
-- ----------------------------------------------------------------------------
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS kyc_tier SMALLINT NOT NULL DEFAULT 0;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS kyc_verified_name TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS bvn_hash TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS account_status TEXT NOT NULL DEFAULT 'active';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS risk_score SMALLINT NOT NULL DEFAULT 0;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS freeze_reason TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS first_funded_at TIMESTAMPTZ;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS last_deposit_at TIMESTAMPTZ;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS last_payout_at TIMESTAMPTZ;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS transaction_pin_hash TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS pin_failed_attempts SMALLINT NOT NULL DEFAULT 0;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS pin_locked_until TIMESTAMPTZ;

CREATE UNIQUE INDEX IF NOT EXISTS idx_profiles_bvn_hash_unique
    ON public.profiles(bvn_hash) WHERE bvn_hash IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_profiles_account_status
    ON public.profiles(account_status);

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'profiles_account_status_check' AND conrelid = 'public.profiles'::regclass
    ) THEN
        ALTER TABLE public.profiles
            ADD CONSTRAINT profiles_account_status_check
            CHECK (account_status IN ('active', 'under_review', 'restricted', 'frozen'));
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'profiles_kyc_tier_check' AND conrelid = 'public.profiles'::regclass
    ) THEN
        ALTER TABLE public.profiles
            ADD CONSTRAINT profiles_kyc_tier_check
            CHECK (kyc_tier BETWEEN 0 AND 3);
    END IF;
END $$;

-- Allow 'spend_cashback' entries in loyalty_ledgers
DO $$
BEGIN
    ALTER TABLE public.loyalty_ledgers DROP CONSTRAINT IF EXISTS loyalty_ledgers_type_check;
    ALTER TABLE public.loyalty_ledgers
        ADD CONSTRAINT loyalty_ledgers_type_check
        CHECK (type IN ('earn_cashback', 'earn_points', 'redeem_points', 'spend_cashback'));
EXCEPTION WHEN undefined_table THEN
    NULL;
END $$;

-- ----------------------------------------------------------------------------
-- 2. ANTI-FRAUD TABLES (Config, Device Fingerprints, Deposit Signals, Alerts, KYC)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.risk_config (
    id TEXT PRIMARY KEY DEFAULT 'main',
    tier0_daily_outflow_limit NUMERIC(15,2) NOT NULL DEFAULT 20000.00,
    tier1_daily_outflow_limit NUMERIC(15,2) NOT NULL DEFAULT 50000.00,
    tier2_daily_outflow_limit NUMERIC(15,2) NOT NULL DEFAULT 200000.00,
    tier3_daily_outflow_limit NUMERIC(15,2) NOT NULL DEFAULT 5000000.00,
    tier1_single_transfer_limit NUMERIC(15,2) NOT NULL DEFAULT 50000.00,
    pass_through_cooldown_mins INTEGER NOT NULL DEFAULT 15,
    pass_through_ratio NUMERIC(5,2) NOT NULL DEFAULT 0.85,
    new_account_days INTEGER NOT NULL DEFAULT 7,
    max_tx_per_hour INTEGER NOT NULL DEFAULT 5,
    max_unique_recipients_24h INTEGER NOT NULL DEFAULT 3,
    max_accounts_per_device INTEGER NOT NULL DEFAULT 2,
    step_up_amount_threshold NUMERIC(15,2) NOT NULL DEFAULT 50000.00,
    min_name_match_score NUMERIC(4,2) NOT NULL DEFAULT 0.50,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO public.risk_config (id) VALUES ('main') ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.device_fingerprints (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    device_hash TEXT NOT NULL,
    platform TEXT,
    device_model TEXT,
    app_version TEXT,
    first_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (profile_id, device_hash)
);

CREATE INDEX IF NOT EXISTS idx_device_fingerprints_hash ON public.device_fingerprints(device_hash);
CREATE INDEX IF NOT EXISTS idx_device_fingerprints_profile ON public.device_fingerprints(profile_id);

CREATE TABLE IF NOT EXISTS public.deposit_signals (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    reference TEXT NOT NULL UNIQUE,
    amount NUMERIC(15,2) NOT NULL,
    sender_name TEXT,
    sender_bank TEXT,
    provider TEXT NOT NULL DEFAULT 'Paystack',
    name_match_score NUMERIC(4,2),
    is_third_party BOOLEAN NOT NULL DEFAULT false,
    email_name_mismatch BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_deposit_signals_profile_created
    ON public.deposit_signals(profile_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.risk_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    rule_code TEXT NOT NULL,
    severity TEXT NOT NULL CHECK (severity IN ('low', 'medium', 'high', 'critical')),
    decision TEXT NOT NULL CHECK (decision IN ('allow', 'step_up', 'hold', 'block')),
    details JSONB NOT NULL DEFAULT '{}'::jsonb,
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'reviewed', 'resolved', 'false_positive')),
    reviewed_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_risk_events_profile_created
    ON public.risk_events(profile_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_risk_events_open
    ON public.risk_events(status, severity);

CREATE TABLE IF NOT EXISTS public.kyc_verifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    provider TEXT NOT NULL,
    verification_type TEXT NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('submitted', 'verified', 'failed')),
    bvn_hash TEXT,
    verified_name TEXT,
    raw_status TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- RLS on anti-fraud tables
ALTER TABLE public.risk_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.device_fingerprints ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.deposit_signals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.risk_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.kyc_verifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins manage risk_config" ON public.risk_config;
CREATE POLICY "Admins manage risk_config"
    ON public.risk_config FOR ALL
    USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Users read own devices or staff" ON public.device_fingerprints;
CREATE POLICY "Users read own devices or staff"
    ON public.device_fingerprints FOR SELECT
    USING (auth.uid() = profile_id OR public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Staff read deposit_signals" ON public.deposit_signals;
CREATE POLICY "Staff read deposit_signals"
    ON public.deposit_signals FOR SELECT
    USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Staff manage risk_events" ON public.risk_events;
CREATE POLICY "Staff manage risk_events"
    ON public.risk_events FOR SELECT
    USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Admins update risk_events" ON public.risk_events;
CREATE POLICY "Admins update risk_events"
    ON public.risk_events FOR UPDATE
    USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Users or staff read kyc_verifications" ON public.kyc_verifications;
CREATE POLICY "Users or staff read kyc_verifications"
    ON public.kyc_verifications FOR SELECT
    USING (auth.uid() = profile_id OR public.is_staff(auth.uid()));

-- ----------------------------------------------------------------------------
-- 3. COLUMN-LEVEL PROTECTION TRIGGERS (STOP CLIENT BALANCE/ROLE/KYC TAMPERING)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.protect_sensitive_profile_columns()
RETURNS TRIGGER AS $$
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
           OR NEW.pin_locked_until IS DISTINCT FROM OLD.pin_locked_until THEN
            RAISE EXCEPTION 'Forbidden: financial, KYC, PIN, and risk columns must be modified via authorized server RPCs.';
        END IF;
    END IF;
    NEW.updated_at := NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

DROP TRIGGER IF EXISTS trg_protect_sensitive_profile_columns ON public.profiles;
CREATE TRIGGER trg_protect_sensitive_profile_columns
    BEFORE UPDATE ON public.profiles
    FOR EACH ROW EXECUTE FUNCTION public.protect_sensitive_profile_columns();

-- Guard direct client INSERTs on profiles so users cannot seed fake balances/roles/KYC
CREATE OR REPLACE FUNCTION public.protect_profile_insert_defaults()
RETURNS TRIGGER AS $$
BEGIN
    IF current_user IN ('authenticated', 'anon') THEN
        NEW.role := 'user';
        NEW.wallet_balance := 0.00;
        NEW.cashback_balance := 0.00;
        NEW.loyalty_points := 0;
        NEW.kyc_verified := false;
        NEW.kyc_tier := 0;
        NEW.kyc_verified_name := NULL;
        NEW.bvn_hash := NULL;
        NEW.account_status := 'active';
        NEW.risk_score := 0;
        NEW.freeze_reason := NULL;
        NEW.transaction_pin := NULL;
        NEW.transaction_pin_hash := NULL;
        NEW.pin_failed_attempts := 0;
        NEW.pin_locked_until := NULL;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

DROP TRIGGER IF EXISTS trg_protect_profile_insert_defaults ON public.profiles;
CREATE TRIGGER trg_protect_profile_insert_defaults
    BEFORE INSERT ON public.profiles
    FOR EACH ROW EXECUTE FUNCTION public.protect_profile_insert_defaults();

-- Prevent direct client insertion of forged positive credit transactions
CREATE OR REPLACE FUNCTION public.prevent_forged_credit_transactions()
RETURNS TRIGGER AS $$
BEGIN
    IF current_user IN ('authenticated', 'anon') THEN
        IF NEW.amount > 0 THEN
            RAISE EXCEPTION 'Forbidden: credit transactions can only be created by verified server functions.';
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

DROP TRIGGER IF EXISTS trg_prevent_forged_credit_transactions ON public.transactions;
CREATE TRIGGER trg_prevent_forged_credit_transactions
    BEFORE INSERT ON public.transactions
    FOR EACH ROW EXECUTE FUNCTION public.prevent_forged_credit_transactions();

-- ----------------------------------------------------------------------------
-- 4. FUZZY NAME MATCHER (HANDLES COMPOUND / MAIDEN / REORDERED NIGERIAN NAMES)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.compute_name_match_score(
    p_name_a TEXT,
    p_name_b TEXT
) RETURNS NUMERIC AS $$
DECLARE
    v_norm_a TEXT;
    v_norm_b TEXT;
    v_tokens_a TEXT[];
    v_tokens_b TEXT[];
    v_min_len INTEGER;
    v_matches INTEGER;
BEGIN
    v_norm_a := trim(regexp_replace(lower(COALESCE(p_name_a, '')), '[^a-z\s]', ' ', 'g'));
    v_norm_a := regexp_replace(v_norm_a, '\s+', ' ', 'g');
    v_norm_b := trim(regexp_replace(lower(COALESCE(p_name_b, '')), '[^a-z\s]', ' ', 'g'));
    v_norm_b := regexp_replace(v_norm_b, '\s+', ' ', 'g');

    IF v_norm_a = '' OR v_norm_b = '' THEN
        RETURN NULL;
    END IF;

    IF v_norm_a = v_norm_b THEN
        RETURN 1.00;
    END IF;

    SELECT ARRAY_AGG(DISTINCT t) INTO v_tokens_a
    FROM unnest(string_to_array(v_norm_a, ' ')) AS t
    WHERE length(t) >= 2;

    SELECT ARRAY_AGG(DISTINCT t) INTO v_tokens_b
    FROM unnest(string_to_array(v_norm_b, ' ')) AS t
    WHERE length(t) >= 2;

    IF COALESCE(array_length(v_tokens_a, 1), 0) = 0 OR COALESCE(array_length(v_tokens_b, 1), 0) = 0 THEN
        RETURN 0.00;
    END IF;

    v_min_len := LEAST(array_length(v_tokens_a, 1), array_length(v_tokens_b, 1));

    SELECT COUNT(*) INTO v_matches
    FROM (
        SELECT unnest(v_tokens_a)
        INTERSECT
        SELECT unnest(v_tokens_b)
    ) AS s;

    RETURN ROUND((v_matches::numeric / GREATEST(v_min_len, 1)::numeric), 2);
END;
$$ LANGUAGE plpgsql IMMUTABLE SET search_path = public;

-- ----------------------------------------------------------------------------
-- 5. DEVICE FINGERPRINTING & MULTI-ACCOUNT RING TRIPWIRE
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.register_device_fingerprint(
    p_device_hash TEXT,
    p_platform TEXT DEFAULT NULL,
    p_device_model TEXT DEFAULT NULL,
    p_app_version TEXT DEFAULT NULL
) RETURNS JSONB AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_max_accounts INTEGER;
    v_linked_accounts INTEGER;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required.';
    END IF;

    IF p_device_hash IS NULL OR length(trim(p_device_hash)) < 16 THEN
        RETURN jsonb_build_object('ok', false, 'reason', 'invalid_hash');
    END IF;

    INSERT INTO public.device_fingerprints (profile_id, device_hash, platform, device_model, app_version, last_seen_at)
    VALUES (v_uid, trim(p_device_hash), p_platform, p_device_model, p_app_version, NOW())
    ON CONFLICT (profile_id, device_hash)
    DO UPDATE SET last_seen_at = NOW(),
                  platform = COALESCE(EXCLUDED.platform, device_fingerprints.platform),
                  device_model = COALESCE(EXCLUDED.device_model, device_fingerprints.device_model),
                  app_version = COALESCE(EXCLUDED.app_version, device_fingerprints.app_version);

    SELECT max_accounts_per_device INTO v_max_accounts FROM public.risk_config WHERE id = 'main';
    v_max_accounts := COALESCE(v_max_accounts, 2);

    SELECT COUNT(DISTINCT profile_id) INTO v_linked_accounts
    FROM public.device_fingerprints
    WHERE device_hash = trim(p_device_hash);

    IF v_linked_accounts > v_max_accounts THEN
        IF NOT EXISTS (
            SELECT 1 FROM public.risk_events
            WHERE profile_id = v_uid
              AND rule_code = 'MULTI_ACCOUNT_DEVICE'
              AND status = 'open'
              AND created_at > NOW() - INTERVAL '24 hours'
        ) THEN
            INSERT INTO public.risk_events (profile_id, rule_code, severity, decision, details)
            VALUES (
                v_uid,
                'MULTI_ACCOUNT_DEVICE',
                'high',
                'step_up',
                jsonb_build_object('linked_accounts', v_linked_accounts, 'device_hash_prefix', left(trim(p_device_hash), 12))
            );

            UPDATE public.profiles
            SET risk_score = LEAST(100, risk_score + 25),
                updated_at = NOW()
            WHERE id = v_uid;
        END IF;
    END IF;

    RETURN jsonb_build_object('ok', true, 'linked_accounts', v_linked_accounts);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

GRANT EXECUTE ON FUNCTION public.register_device_fingerprint(TEXT, TEXT, TEXT, TEXT) TO authenticated;

-- ----------------------------------------------------------------------------
-- 6. OUTBOUND RISK & VELOCITY ENGINE (ANTI-"PROBE ACCOUNT" BRAKE)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.evaluate_outbound_risk(
    p_profile_id UUID,
    p_amount NUMERIC,
    p_recipient_account TEXT DEFAULT NULL,
    p_device_hash TEXT DEFAULT NULL
) RETURNS JSONB AS $$
DECLARE
    v_profile RECORD;
    v_cfg RECORD;
    v_decision TEXT := 'allow';
    v_score INTEGER := 0;
    v_reasons TEXT[] := ARRAY[]::TEXT[];
    v_daily_limit NUMERIC;
    v_daily_spent NUMERIC := 0;
    v_hourly_count INTEGER := 0;
    v_unique_recipients INTEGER := 0;
    v_last_deposit RECORD;
    v_device_accounts INTEGER := 1;
    v_is_new_account BOOLEAN := false;
    v_is_new_recipient BOOLEAN := false;
BEGIN
    SELECT * INTO v_profile FROM public.profiles WHERE id = p_profile_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('decision', 'block', 'risk_score', 100, 'reasons', ARRAY['PROFILE_NOT_FOUND']);
    END IF;

    SELECT * INTO v_cfg FROM public.risk_config WHERE id = 'main';
    v_score := COALESCE(v_profile.risk_score, 0);

    -- 1. Account freeze / manual review gate
    IF v_profile.account_status IN ('frozen', 'restricted') THEN
        RETURN jsonb_build_object(
            'decision', 'block',
            'risk_score', GREATEST(v_score, 90),
            'reasons', ARRAY['ACCOUNT_' || upper(v_profile.account_status)]
        );
    END IF;

    IF v_profile.account_status = 'under_review' THEN
        RETURN jsonb_build_object(
            'decision', 'hold',
            'risk_score', GREATEST(v_score, 75),
            'reasons', ARRAY['ACCOUNT_UNDER_REVIEW']
        );
    END IF;

    v_is_new_account := v_profile.created_at > NOW() - make_interval(days => COALESCE(v_cfg.new_account_days, 7));

    -- 2. Tiered daily outflow limit
    v_daily_limit := CASE v_profile.kyc_tier
        WHEN 0 THEN COALESCE(v_cfg.tier0_daily_outflow_limit, 20000)
        WHEN 1 THEN COALESCE(v_cfg.tier1_daily_outflow_limit, 50000)
        WHEN 2 THEN COALESCE(v_cfg.tier2_daily_outflow_limit, 200000)
        ELSE COALESCE(v_cfg.tier3_daily_outflow_limit, 5000000)
    END;

    SELECT COALESCE(SUM(ABS(amount)), 0) INTO v_daily_spent
    FROM public.transactions
    WHERE profile_id = p_profile_id
      AND amount < 0
      AND category = 'transfers'
      AND created_at > NOW() - INTERVAL '24 hours';

    IF (v_daily_spent + p_amount) > v_daily_limit THEN
        v_decision := 'block';
        v_score := LEAST(100, v_score + 20);
        v_reasons := array_append(v_reasons, 'KYC_TIER_DAILY_LIMIT_EXCEEDED');
    END IF;

    -- 3. Hourly transfer velocity check
    SELECT COUNT(*) INTO v_hourly_count
    FROM public.transactions
    WHERE profile_id = p_profile_id
      AND amount < 0
      AND category = 'transfers'
      AND created_at > NOW() - INTERVAL '1 hour';

    IF v_hourly_count >= COALESCE(v_cfg.max_tx_per_hour, 5) THEN
        v_decision := CASE WHEN v_decision = 'block' THEN 'block' ELSE 'hold' END;
        v_score := LEAST(100, v_score + 25);
        v_reasons := array_append(v_reasons, 'HOURLY_VELOCITY_EXCEEDED');
    END IF;

    -- 4. Unique beneficiaries in 24h (Tier 0 / Tier 1)
    IF p_recipient_account IS NOT NULL AND v_profile.kyc_tier <= 1 THEN
        SELECT COUNT(DISTINCT account_number) INTO v_unique_recipients
        FROM public.beneficiaries
        WHERE profile_id = p_profile_id
          AND created_at > NOW() - INTERVAL '24 hours';

        SELECT NOT EXISTS (
            SELECT 1 FROM public.beneficiaries
            WHERE profile_id = p_profile_id AND account_number = p_recipient_account
        ) INTO v_is_new_recipient;

        IF v_is_new_recipient AND v_unique_recipients >= COALESCE(v_cfg.max_unique_recipients_24h, 3) THEN
            v_decision := CASE WHEN v_decision = 'block' THEN 'block' ELSE 'hold' END;
            v_score := LEAST(100, v_score + 20);
            v_reasons := array_append(v_reasons, 'NEW_BENEFICIARY_BURST');
        END IF;
    END IF;

    -- 5. Rapid Inflow -> Outflow (Pass-Through Mule Tripwire)
    SELECT * INTO v_last_deposit
    FROM public.deposit_signals
    WHERE profile_id = p_profile_id
      AND created_at > NOW() - make_interval(mins => COALESCE(v_cfg.pass_through_cooldown_mins, 15))
    ORDER BY created_at DESC
    LIMIT 1;

    IF FOUND
       AND p_amount >= (v_last_deposit.amount * COALESCE(v_cfg.pass_through_ratio, 0.85))
       AND (v_is_new_account OR v_last_deposit.is_third_party OR v_last_deposit.email_name_mismatch) THEN
        v_decision := CASE WHEN v_decision = 'block' THEN 'block' ELSE 'hold' END;
        v_score := LEAST(100, v_score + 40);
        v_reasons := array_append(v_reasons, 'RAPID_PASS_THROUGH_CASHOUT');
    END IF;

    -- 6. Shared-device syndicate ring signal
    IF p_device_hash IS NOT NULL AND length(trim(p_device_hash)) >= 16 THEN
        SELECT COUNT(DISTINCT profile_id) INTO v_device_accounts
        FROM public.device_fingerprints
        WHERE device_hash = trim(p_device_hash);

        IF v_device_accounts > COALESCE(v_cfg.max_accounts_per_device, 2) THEN
            v_score := LEAST(100, v_score + 25);
            v_reasons := array_append(v_reasons, 'MULTI_ACCOUNT_DEVICE');
            IF v_is_new_account OR p_amount >= COALESCE(v_cfg.step_up_amount_threshold, 50000) THEN
                v_decision := CASE WHEN v_decision = 'block' THEN 'block' ELSE 'hold' END;
            ELSIF v_decision = 'allow' THEN
                v_decision := 'step_up';
            END IF;
        END IF;
    END IF;

    -- 7. Step-up only for large transfers (no blanket friction on small everyday tx)
    IF v_decision = 'allow' AND p_amount >= COALESCE(v_cfg.step_up_amount_threshold, 50000) THEN
        v_decision := 'step_up';
        v_reasons := array_append(v_reasons, 'HIGH_VALUE_STEP_UP');
    END IF;

    -- Persist risk alerts and apply instant brake on probable probe accounts
    IF array_length(v_reasons, 1) > 0 THEN
        INSERT INTO public.risk_events (profile_id, rule_code, severity, decision, details)
        VALUES (
            p_profile_id,
            v_reasons[1],
            CASE
                WHEN v_decision = 'block' THEN 'critical'
                WHEN v_decision = 'hold' THEN 'high'
                ELSE 'medium'
            END,
            v_decision,
            jsonb_build_object(
                'amount', p_amount,
                'reasons', v_reasons,
                'risk_score', v_score,
                'recipient', p_recipient_account,
                'device_accounts', v_device_accounts,
                'is_new_account', v_is_new_account
            )
        );

        IF v_decision = 'hold' AND (
            'RAPID_PASS_THROUGH_CASHOUT' = ANY(v_reasons)
            OR ('MULTI_ACCOUNT_DEVICE' = ANY(v_reasons) AND v_is_new_account)
        ) THEN
            UPDATE public.profiles
            SET account_status = 'under_review',
                freeze_reason = array_to_string(v_reasons, ', '),
                risk_score = LEAST(100, v_score),
                updated_at = NOW()
            WHERE id = p_profile_id;
        ELSE
            UPDATE public.profiles
            SET risk_score = LEAST(100, v_score),
                updated_at = NOW()
            WHERE id = p_profile_id;
        END IF;
    END IF;

    RETURN jsonb_build_object(
        'decision', v_decision,
        'risk_score', v_score,
        'reasons', v_reasons
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

REVOKE EXECUTE ON FUNCTION public.evaluate_outbound_risk(UUID, NUMERIC, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.evaluate_outbound_risk(UUID, NUMERIC, TEXT, TEXT) TO service_role;

-- ----------------------------------------------------------------------------
-- 7. BCRYPT TRANSACTION PIN RPCs WITH BRUTE-FORCE LOCKOUT
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.has_transaction_pin()
RETURNS BOOLEAN AS $$
DECLARE
    v_uid UUID := auth.uid();
BEGIN
    IF v_uid IS NULL THEN RETURN FALSE; END IF;
    RETURN COALESCE((SELECT transaction_pin_hash IS NOT NULL FROM public.profiles WHERE id = v_uid), FALSE);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

GRANT EXECUTE ON FUNCTION public.has_transaction_pin() TO authenticated;

CREATE OR REPLACE FUNCTION public.set_transaction_pin(p_pin TEXT)
RETURNS BOOLEAN AS $$
DECLARE
    v_uid UUID := auth.uid();
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required.';
    END IF;

    IF p_pin IS NULL OR p_pin !~ '^\d{4}$' THEN
        RAISE EXCEPTION 'PIN must be exactly 4 numeric digits.';
    END IF;

    UPDATE public.profiles
    SET transaction_pin_hash = crypt(p_pin, gen_salt('bf')),
        transaction_pin = NULL, -- clear legacy plaintext if present
        pin_failed_attempts = 0,
        pin_locked_until = NULL,
        updated_at = NOW()
    WHERE id = v_uid;

    RETURN TRUE;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

GRANT EXECUTE ON FUNCTION public.set_transaction_pin(TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.verify_transaction_pin(p_pin TEXT)
RETURNS JSONB AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_hash TEXT;
    v_attempts SMALLINT;
    v_locked_until TIMESTAMPTZ;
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
        RETURN jsonb_build_object(
            'valid', false,
            'locked', true,
            'error', 'PIN temporarily locked due to too many failed attempts. Try again later.'
        );
    END IF;

    IF crypt(COALESCE(p_pin, ''), v_hash) = v_hash THEN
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
        RETURN jsonb_build_object(
            'valid', false,
            'locked', true,
            'error', 'Too many failed attempts. PIN locked for 15 minutes.'
        );
    END IF;

    UPDATE public.profiles
    SET pin_failed_attempts = v_attempts,
        updated_at = NOW()
    WHERE id = v_uid;

    RETURN jsonb_build_object(
        'valid', false,
        'attempts_remaining', 5 - v_attempts,
        'error', 'Incorrect Transaction PIN.'
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

GRANT EXECUTE ON FUNCTION public.verify_transaction_pin(TEXT) TO authenticated;

-- ----------------------------------------------------------------------------
-- 8. UPGRADED ATOMIC WALLET & DEPOSIT RPCs
-- ----------------------------------------------------------------------------

-- 8.1 Service-Role-Only Deposit Credit with Anti-Mule Name-Match Scoring
DROP FUNCTION IF EXISTS public.credit_user_wallet(UUID, NUMERIC, TEXT);
CREATE OR REPLACE FUNCTION public.credit_user_wallet(
    target_user_id UUID,
    amount_to_credit NUMERIC,
    tx_reference TEXT,
    p_sender_name TEXT DEFAULT NULL,
    p_sender_bank TEXT DEFAULT NULL,
    p_provider TEXT DEFAULT 'Paystack'
) RETURNS JSONB AS $$
DECLARE
    v_profile RECORD;
    v_new_balance NUMERIC(15, 2);
    v_match_score NUMERIC(4, 2) := NULL;
    v_min_score NUMERIC(4, 2) := 0.50;
    v_is_third_party BOOLEAN := false;
    v_email_local TEXT;
    v_email_mismatch BOOLEAN := false;
    v_kyc_name TEXT;
BEGIN
    IF amount_to_credit <= 0 THEN
        RAISE EXCEPTION 'Amount to credit must be greater than zero.';
    END IF;

    IF EXISTS (SELECT 1 FROM public.transactions WHERE reference = tx_reference) THEN
        SELECT wallet_balance INTO v_new_balance FROM public.profiles WHERE id = target_user_id;
        RETURN jsonb_build_object('success', true, 'duplicate', true, 'balance', v_new_balance);
    END IF;

    SELECT * INTO v_profile
    FROM public.profiles
    WHERE id = target_user_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'User profile not found.';
    END IF;

    SELECT COALESCE(min_name_match_score, 0.50) INTO v_min_score FROM public.risk_config WHERE id = 'main';
    v_kyc_name := COALESCE(NULLIF(TRIM(v_profile.kyc_verified_name), ''), v_profile.full_name);

    -- Soft name-match scoring (never auto-rejects valid compound/maiden name variations)
    IF p_sender_name IS NOT NULL AND trim(p_sender_name) <> '' THEN
        v_match_score := public.compute_name_match_score(p_sender_name, v_kyc_name);
        v_is_third_party := COALESCE(v_match_score, 0) < v_min_score;
    END IF;

    -- Soft email-vs-KYC footprint signal (catches synthetic mule email mismatch)
    IF v_profile.email IS NOT NULL AND v_profile.email NOT LIKE '%@users.paylenses.com' THEN
        v_email_local := split_part(v_profile.email, '@', 1);
        IF COALESCE(public.compute_name_match_score(regexp_replace(v_email_local, '[._0-9-]', ' ', 'g'), v_kyc_name), 1) = 0 THEN
            v_email_mismatch := true;
        END IF;
    END IF;

    v_new_balance := v_profile.wallet_balance + amount_to_credit;

    UPDATE public.profiles
    SET wallet_balance = v_new_balance,
        first_funded_at = COALESCE(first_funded_at, NOW()),
        last_deposit_at = NOW(),
        risk_score = LEAST(100, risk_score + (CASE WHEN v_is_third_party THEN 15 ELSE 0 END) + (CASE WHEN v_is_third_party AND v_email_mismatch THEN 10 ELSE 0 END)),
        updated_at = NOW()
    WHERE id = target_user_id;

    INSERT INTO public.deposit_signals (
        profile_id, reference, amount, sender_name, sender_bank, provider,
        name_match_score, is_third_party, email_name_mismatch
    ) VALUES (
        target_user_id, tx_reference, amount_to_credit, p_sender_name, p_sender_bank, p_provider,
        v_match_score, v_is_third_party, v_email_mismatch
    )
    ON CONFLICT (reference) DO NOTHING;

    IF v_is_third_party THEN
        INSERT INTO public.risk_events (profile_id, rule_code, severity, decision, details)
        VALUES (
            target_user_id,
            CASE WHEN v_email_mismatch THEN 'THIRD_PARTY_INFLOW_EMAIL_MISMATCH' ELSE 'THIRD_PARTY_INFLOW' END,
            CASE WHEN v_email_mismatch THEN 'high' ELSE 'low' END,
            'allow',
            jsonb_build_object(
                'reference', tx_reference,
                'amount', amount_to_credit,
                'sender_name', p_sender_name,
                'kyc_name', v_kyc_name,
                'name_match_score', v_match_score,
                'email_name_mismatch', v_email_mismatch
            )
        );
    END IF;

    INSERT INTO public.transactions (
        profile_id, title, subtitle, amount, category, status, reference, provider
    ) VALUES (
        target_user_id,
        'Wallet Funding',
        COALESCE(p_provider, 'Paystack') || ' deposit (' || tx_reference || ')',
        amount_to_credit,
        'wallet',
        'success',
        tx_reference,
        COALESCE(p_provider, 'Paystack')
    );

    RETURN jsonb_build_object(
        'success', true,
        'duplicate', false,
        'previous_balance', v_profile.wallet_balance,
        'new_balance', v_new_balance,
        'is_third_party', v_is_third_party,
        'name_match_score', v_match_score
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

REVOKE EXECUTE ON FUNCTION public.credit_user_wallet(UUID, NUMERIC, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.credit_user_wallet(UUID, NUMERIC, TEXT, TEXT, TEXT, TEXT) TO service_role;

-- 8.2 Lock down reward_loyalty to service_role only (prevents self-minted cashback/points)
REVOKE EXECUTE ON FUNCTION public.reward_loyalty(UUID, NUMERIC, INTEGER, UUID, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reward_loyalty(UUID, NUMERIC, INTEGER, UUID, TEXT) TO service_role;

-- 8.3 Atomic Transfer RPC with Risk Engine Check
CREATE OR REPLACE FUNCTION public.execute_wallet_transfer(
    p_amount NUMERIC,
    p_beneficiary_name TEXT,
    p_bank_name TEXT,
    p_account_number TEXT,
    p_narrative TEXT DEFAULT NULL,
    p_device_hash TEXT DEFAULT NULL
) RETURNS JSONB AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_balance NUMERIC(15, 2);
    v_risk JSONB;
    v_decision TEXT;
    v_ref TEXT;
    v_initials TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required.';
    END IF;
    IF p_amount IS NULL OR p_amount <= 0 THEN
        RETURN jsonb_build_object('success', false, 'message', 'Invalid transfer amount.');
    END IF;

    SELECT wallet_balance INTO v_balance
    FROM public.profiles
    WHERE id = v_uid
    FOR UPDATE;

    IF v_balance IS NULL THEN
        RETURN jsonb_build_object('success', false, 'message', 'Profile not found.');
    END IF;
    IF v_balance < p_amount THEN
        RETURN jsonb_build_object('success', false, 'message', 'Insufficient wallet balance.');
    END IF;

    -- Evaluate anti-mule & velocity risk engine (persists alerts even on hold/block)
    v_risk := public.evaluate_outbound_risk(v_uid, p_amount, p_account_number, p_device_hash);
    v_decision := v_risk->>'decision';

    IF v_decision IN ('hold', 'block') THEN
        RETURN jsonb_build_object(
            'success', false,
            'decision', v_decision,
            'reasons', v_risk->'reasons',
            'risk_score', v_risk->'risk_score',
            'message', CASE
                WHEN v_decision = 'hold' THEN 'Transfer temporarily held for security review.'
                ELSE 'Transfer blocked by security policy or account tier limit.'
            END
        );
    END IF;

    v_ref := 'PL-TRF-' || floor(extract(epoch from now()))::bigint || '-' || floor(random() * 8999 + 1000)::text;

    UPDATE public.profiles
    SET wallet_balance = wallet_balance - p_amount,
        last_payout_at = NOW(),
        updated_at = NOW()
    WHERE id = v_uid;

    INSERT INTO public.transactions (
        profile_id, title, subtitle, amount, category, status, reference, provider
    ) VALUES (
        v_uid,
        'Transfer to ' || p_beneficiary_name,
        COALESCE(NULLIF(trim(p_narrative), ''), 'P2P Transfer'),
        -p_amount,
        'transfers',
        'success',
        v_ref,
        p_bank_name
    );

    IF NOT EXISTS (
        SELECT 1 FROM public.beneficiaries
        WHERE profile_id = v_uid AND account_number = p_account_number
    ) THEN
        v_initials := upper(left(regexp_replace(p_beneficiary_name, '[^A-Za-z]', '', 'g'), 2));
        INSERT INTO public.beneficiaries (profile_id, name, account_number, bank_name, initials)
        VALUES (v_uid, p_beneficiary_name, p_account_number, p_bank_name, COALESCE(NULLIF(v_initials, ''), 'BN'));
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'decision', v_decision,
        'reference', v_ref,
        'new_balance', v_balance - p_amount
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

GRANT EXECUTE ON FUNCTION public.execute_wallet_transfer(NUMERIC, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;

-- 8.4 Atomic Bill Payment / Pending Bill Debit RPC (server computes cashback & points)
CREATE OR REPLACE FUNCTION public.debit_wallet_for_bill(
    p_amount NUMERIC,
    p_service_name TEXT,
    p_bill_details TEXT,
    p_category TEXT,
    p_gateway TEXT,
    p_reference TEXT,
    p_vendor_reference TEXT DEFAULT NULL,
    p_status TEXT DEFAULT 'success',
    p_cashback_applied NUMERIC DEFAULT 0,
    p_base_amount NUMERIC DEFAULT NULL,
    p_service_type TEXT DEFAULT NULL,
    p_provider_name TEXT DEFAULT NULL,
    p_is_budget_execution BOOLEAN DEFAULT false
) RETURNS JSONB AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_profile RECORD;
    v_cashback_used NUMERIC(15, 2) := 0;
    v_wallet_debit NUMERIC(15, 2);
    v_tx_id UUID;
    v_target_base NUMERIC(15, 2);
    v_points INTEGER := 0;
    v_earned_cashback NUMERIC(15, 2) := 0;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required.';
    END IF;
    IF p_amount IS NULL OR p_amount <= 0 THEN
        RETURN jsonb_build_object('success', false, 'message', 'Invalid amount.');
    END IF;
    IF p_status NOT IN ('success', 'pending') THEN
        RETURN jsonb_build_object('success', false, 'message', 'Invalid status.');
    END IF;

    SELECT * INTO v_profile FROM public.profiles WHERE id = v_uid FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'message', 'Profile not found.');
    END IF;

    IF v_profile.account_status IN ('frozen', 'restricted', 'under_review') THEN
        RETURN jsonb_build_object('success', false, 'message', 'Account is restricted for security review.');
    END IF;

    IF NOT p_is_budget_execution THEN
        v_cashback_used := LEAST(GREATEST(COALESCE(p_cashback_applied, 0), 0), v_profile.cashback_balance, p_amount);
        v_wallet_debit := p_amount - v_cashback_used;

        IF v_profile.wallet_balance < v_wallet_debit THEN
            RETURN jsonb_build_object('success', false, 'message', 'Insufficient wallet balance.');
        END IF;

        UPDATE public.profiles
        SET wallet_balance = wallet_balance - v_wallet_debit,
            cashback_balance = cashback_balance - v_cashback_used,
            updated_at = NOW()
        WHERE id = v_uid;
    END IF;

    INSERT INTO public.transactions (
        profile_id, title, subtitle, amount, category, status, reference, provider, vendor_reference
    ) VALUES (
        v_uid, p_service_name, p_bill_details, -p_amount,
        CASE WHEN p_category IN ('transfers', 'bills', 'wallet') THEN p_category ELSE 'bills' END,
        p_status, p_reference, p_gateway, p_vendor_reference
    ) RETURNING id INTO v_tx_id;

    IF v_cashback_used > 0 THEN
        INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
        VALUES (v_uid, v_tx_id, 0, -v_cashback_used, 'spend_cashback', 'Applied cashback on ' || p_service_name);
    END IF;

    IF p_status = 'success' THEN
        v_target_base := COALESCE(p_base_amount, p_amount);
        v_points := floor(v_target_base / 100)::integer;
        v_earned_cashback := ROUND(v_target_base * 0.005, 2); -- conservative server-computed 0.5%

        UPDATE public.profiles
        SET cashback_balance = cashback_balance + v_earned_cashback,
            loyalty_points = loyalty_points + v_points,
            updated_at = NOW()
        WHERE id = v_uid;

        IF v_earned_cashback > 0 THEN
            INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
            VALUES (v_uid, v_tx_id, 0, v_earned_cashback, 'earn_cashback', 'Cashback earned on ' || p_service_name);
        END IF;
        IF v_points > 0 THEN
            INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
            VALUES (v_uid, v_tx_id, v_points, 0, 'earn_points', 'Points earned on ' || p_service_name);
        END IF;
    END IF;

    RETURN jsonb_build_object('success', true, 'transaction_id', v_tx_id);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

GRANT EXECUTE ON FUNCTION public.debit_wallet_for_bill(NUMERIC, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, NUMERIC, NUMERIC, TEXT, TEXT, BOOLEAN) TO authenticated;

-- 8.5 Atomic Loyalty Points Redemption RPC
CREATE OR REPLACE FUNCTION public.redeem_loyalty_points(p_points INTEGER)
RETURNS JSONB AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_current_points INTEGER;
    v_cash NUMERIC(15, 2);
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required.';
    END IF;
    IF p_points IS NULL OR p_points <= 0 THEN
        RETURN jsonb_build_object('success', false, 'message', 'Points must be positive.');
    END IF;

    SELECT loyalty_points INTO v_current_points
    FROM public.profiles
    WHERE id = v_uid
    FOR UPDATE;

    IF v_current_points IS NULL OR v_current_points < p_points THEN
        RETURN jsonb_build_object('success', false, 'message', 'Insufficient loyalty points.');
    END IF;

    v_cash := p_points::numeric(15, 2);

    UPDATE public.profiles
    SET loyalty_points = loyalty_points - p_points,
        wallet_balance = wallet_balance + v_cash,
        updated_at = NOW()
    WHERE id = v_uid;

    INSERT INTO public.transactions (
        profile_id, title, subtitle, amount, category, status, reference, provider
    ) VALUES (
        v_uid,
        'Points Redemption',
        'Converted ' || p_points || ' LensPoints to Cash',
        v_cash,
        'wallet',
        'success',
        'REDEEM-' || floor(extract(epoch from now()))::bigint || '-' || floor(random() * 8999 + 1000)::text,
        'System'
    );

    INSERT INTO public.loyalty_ledgers (profile_id, points_change, cashback_change, type, description)
    VALUES (v_uid, -p_points, 0, 'redeem_points', 'Redeemed ' || p_points || ' LensPoints');

    RETURN jsonb_build_object('success', true, 'redeemed_amount', v_cash);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

GRANT EXECUTE ON FUNCTION public.redeem_loyalty_points(INTEGER) TO authenticated;

-- 8.6 Atomic Budget Lock / Unlock RPCs (prevents double-refund race condition)
CREATE OR REPLACE FUNCTION public.create_locked_budget(
    p_title TEXT,
    p_amount NUMERIC,
    p_service_type TEXT,
    p_provider_name TEXT DEFAULT NULL,
    p_target TEXT DEFAULT NULL,
    p_variation_code TEXT DEFAULT NULL,
    p_is_automatic BOOLEAN DEFAULT false,
    p_frequency TEXT DEFAULT 'one_time',
    p_next_run_date TIMESTAMPTZ DEFAULT NULL,
    p_subscription_cost NUMERIC DEFAULT NULL
) RETURNS JSONB AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_balance NUMERIC(15, 2);
    v_budget_id UUID;
BEGIN
    IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
    IF p_amount IS NULL OR p_amount <= 0 THEN
        RETURN jsonb_build_object('success', false, 'message', 'Invalid budget amount.');
    END IF;

    SELECT wallet_balance INTO v_balance FROM public.profiles WHERE id = v_uid FOR UPDATE;
    IF v_balance IS NULL OR v_balance < p_amount THEN
        RETURN jsonb_build_object('success', false, 'message', 'Insufficient wallet balance.');
    END IF;

    UPDATE public.profiles
    SET wallet_balance = wallet_balance - p_amount,
        updated_at = NOW()
    WHERE id = v_uid;

    INSERT INTO public.budgets (
        profile_id, title, amount, service_type, provider_name, target,
        variation_code, is_automatic, frequency, next_run_date, status, subscription_cost
    ) VALUES (
        v_uid, p_title, p_amount, p_service_type, p_provider_name, p_target,
        p_variation_code, p_is_automatic, p_frequency, p_next_run_date, 'active', p_subscription_cost
    ) RETURNING id INTO v_budget_id;

    INSERT INTO public.transactions (
        profile_id, title, subtitle, amount, category, status, reference, provider
    ) VALUES (
        v_uid, 'Budget Locked: ' || p_title, 'Locked sum for ' || p_service_type,
        -p_amount, 'wallet', 'success',
        'BGT-LOCK-' || floor(extract(epoch from now()))::bigint || '-' || floor(random() * 8999 + 1000)::text,
        'System'
    );

    RETURN jsonb_build_object('success', true, 'budget_id', v_budget_id);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

GRANT EXECUTE ON FUNCTION public.create_locked_budget(TEXT, NUMERIC, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT, TIMESTAMPTZ, NUMERIC) TO authenticated;

CREATE OR REPLACE FUNCTION public.cancel_locked_budget(p_budget_id UUID)
RETURNS JSONB AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_budget RECORD;
BEGIN
    IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;

    SELECT * INTO v_budget
    FROM public.budgets
    WHERE id = p_budget_id AND profile_id = v_uid
    FOR UPDATE;

    IF NOT FOUND OR v_budget.status <> 'active' THEN
        RETURN jsonb_build_object('success', false, 'message', 'Active budget not found.');
    END IF;

    UPDATE public.budgets SET status = 'cancelled' WHERE id = p_budget_id;

    UPDATE public.profiles
    SET wallet_balance = wallet_balance + v_budget.amount,
        updated_at = NOW()
    WHERE id = v_uid;

    INSERT INTO public.transactions (
        profile_id, title, subtitle, amount, category, status, reference, provider
    ) VALUES (
        v_uid, 'Budget Unlocked: ' || v_budget.title, 'Refunded locked budget sum',
        v_budget.amount, 'wallet', 'success',
        'BGT-RFD-' || floor(extract(epoch from now()))::bigint || '-' || floor(random() * 8999 + 1000)::text,
        'System'
    );

    RETURN jsonb_build_object('success', true, 'refunded_amount', v_budget.amount);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

GRANT EXECUTE ON FUNCTION public.cancel_locked_budget(UUID) TO authenticated;

-- 8.7 Upgrade Bulk Disbursement RPC to run Risk Engine before debit (returns JSONB so alerts persist on hold/block)
DROP FUNCTION IF EXISTS public.process_bulk_disbursement(UUID, TEXT, TEXT, INTEGER, NUMERIC, NUMERIC, NUMERIC, NUMERIC);
CREATE OR REPLACE FUNCTION public.process_bulk_disbursement(
    p_profile_id UUID,
    p_title TEXT,
    p_gateway_provider TEXT,
    p_total_count INTEGER,
    p_total_principal NUMERIC(15,2),
    p_total_gateway_fees NUMERIC(15,2),
    p_total_client_fees NUMERIC(15,2),
    p_total_charged NUMERIC(15,2)
)
RETURNS JSONB AS $$
DECLARE
    v_current_balance NUMERIC(15,2);
    v_disbursement_id UUID;
    v_risk JSONB;
BEGIN
    IF auth.uid() IS NOT NULL AND auth.uid() <> p_profile_id AND NOT public.is_admin(auth.uid()) THEN
        RETURN jsonb_build_object('success', false, 'message', 'Unauthorized bulk disbursement request.');
    END IF;

    SELECT wallet_balance INTO v_current_balance
    FROM public.profiles
    WHERE id = p_profile_id
    FOR UPDATE;

    IF v_current_balance IS NULL THEN
        RETURN jsonb_build_object('success', false, 'message', 'User profile not found.');
    END IF;

    IF v_current_balance < p_total_charged THEN
        RETURN jsonb_build_object(
            'success', false,
            'message', 'Insufficient wallet balance. Required: ₦' || to_char(p_total_charged, 'FM999,999,999.00') ||
                       ', Available: ₦' || to_char(v_current_balance, 'FM999,999,999.00')
        );
    END IF;

    -- Gate bulk payouts through outbound risk engine (alerts commit because we return JSONB)
    IF NOT public.is_admin(COALESCE(auth.uid(), p_profile_id)) THEN
        v_risk := public.evaluate_outbound_risk(p_profile_id, p_total_charged, NULL, NULL);
        IF (v_risk->>'decision') IN ('hold', 'block') THEN
            RETURN jsonb_build_object(
                'success', false,
                'decision', v_risk->>'decision',
                'reasons', v_risk->'reasons',
                'message', 'Bulk disbursement held/blocked by security policy.'
            );
        END IF;
    END IF;

    UPDATE public.profiles
    SET wallet_balance = wallet_balance - p_total_charged,
        last_payout_at = NOW(),
        updated_at = NOW()
    WHERE id = p_profile_id;

    INSERT INTO public.bulk_disbursements (
        profile_id, title, gateway_provider, total_count, total_principal_amount,
        total_gateway_fees, total_client_fees, total_charged_amount, status
    ) VALUES (
        p_profile_id, p_title, p_gateway_provider, p_total_count, p_total_principal,
        p_total_gateway_fees, p_total_client_fees, p_total_charged, 'processing'
    ) RETURNING id INTO v_disbursement_id;

    INSERT INTO public.transactions (
        profile_id, title, subtitle, amount, category, status, reference, provider
    ) VALUES (
        p_profile_id, p_title, 'Bulk Grant Payout (' || p_total_count || ' Recipients)',
        -p_total_charged, 'transfers', 'success',
        'BULK-' || floor(extract(epoch from now())) || '-' || floor(random() * 8999 + 1000),
        p_gateway_provider
    );

    RETURN jsonb_build_object('success', true, 'disbursement_id', v_disbursement_id);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

GRANT EXECUTE ON FUNCTION public.process_bulk_disbursement(UUID, TEXT, TEXT, INTEGER, NUMERIC, NUMERIC, NUMERIC, NUMERIC) TO authenticated;
