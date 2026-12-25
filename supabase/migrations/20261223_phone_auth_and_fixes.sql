-- ============================================================================
-- Migration: Native Phone + Password Auth & Schema Hardening
-- Date: 2026-12-23
-- Use this incremental migration on existing databases.
-- For the fresh project (fefreohwplsslphubodq), run supabase_schema.sql directly.
-- ============================================================================

-- 1. Make email nullable, add phone & created_at columns to profiles
ALTER TABLE public.profiles ALTER COLUMN email DROP NOT NULL;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS phone TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT NOW() NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS idx_profiles_phone_unique
    ON public.profiles(phone) WHERE phone IS NOT NULL;

-- 2. Add 3-tier bulk disbursement pricing columns to fees_config
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS disbursement_provider_fee NUMERIC(15,2) DEFAULT 100.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS disbursement_business_fee NUMERIC(15,2) DEFAULT 10.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS disbursement_account_holder_fee NUMERIC(15,2) DEFAULT 10.00 NOT NULL;

-- 3. Update handle_new_user trigger for phone-only signups
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER AS $$
DECLARE
    v_full_name TEXT;
    v_phone TEXT;
    v_email TEXT;
BEGIN
    v_full_name := COALESCE(
        NULLIF(TRIM(NEW.raw_user_meta_data->>'full_name'), ''),
        NULLIF(TRIM(NEW.raw_user_meta_data->>'name'), ''),
        'Pay Lenses User'
    );

    v_phone := NULLIF(TRIM(COALESCE(NEW.phone, NEW.raw_user_meta_data->>'phone', '')), '');
    IF v_phone IS NOT NULL THEN
        v_phone := '+' || regexp_replace(v_phone, '\D', '', 'g');
    END IF;

    v_email := NULLIF(TRIM(COALESCE(NEW.email, NEW.raw_user_meta_data->>'email', '')), '');

    INSERT INTO public.profiles (
        id,
        full_name,
        phone,
        email,
        role,
        wallet_balance,
        cashback_balance,
        paystack_account_number,
        paystack_bank_name,
        paystack_customer_code,
        loyalty_points,
        kyc_verified
    ) VALUES (
        NEW.id,
        v_full_name,
        v_phone,
        v_email,
        'user',
        0.00,
        0.00,
        'Verify BVN to activate',
        'Not Activated',
        'UNVERIFIED',
        0,
        false
    )
    ON CONFLICT (id) DO NOTHING;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- 4. Prevent non-admin role escalation
CREATE OR REPLACE FUNCTION public.prevent_profile_role_escalation()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.role IS DISTINCT FROM OLD.role
       AND auth.uid() IS NOT NULL
       AND NOT public.is_admin(auth.uid()) THEN
        RAISE EXCEPTION 'Unauthorized: Only Super Admins can change user roles.';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

DROP TRIGGER IF EXISTS trg_prevent_profile_role_escalation ON public.profiles;
CREATE TRIGGER trg_prevent_profile_role_escalation
    BEFORE UPDATE ON public.profiles
    FOR EACH ROW EXECUTE FUNCTION public.prevent_profile_role_escalation();

-- 5. Add idempotent credit_user_wallet RPC for Paystack webhook
CREATE OR REPLACE FUNCTION public.credit_user_wallet(
    target_user_id UUID,
    amount_to_credit NUMERIC,
    tx_reference TEXT
) RETURNS JSONB AS $$
DECLARE
    v_current_balance NUMERIC(15, 2);
    v_new_balance NUMERIC(15, 2);
BEGIN
    IF amount_to_credit <= 0 THEN
        RAISE EXCEPTION 'Amount to credit must be greater than zero.';
    END IF;

    IF EXISTS (SELECT 1 FROM public.transactions WHERE reference = tx_reference) THEN
        SELECT wallet_balance INTO v_current_balance FROM public.profiles WHERE id = target_user_id;
        RETURN jsonb_build_object(
            'success', true,
            'duplicate', true,
            'balance', v_current_balance
        );
    END IF;

    SELECT wallet_balance INTO v_current_balance
    FROM public.profiles
    WHERE id = target_user_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'User profile not found.';
    END IF;

    v_new_balance := v_current_balance + amount_to_credit;

    UPDATE public.profiles
    SET wallet_balance = v_new_balance,
        updated_at = NOW()
    WHERE id = target_user_id;

    INSERT INTO public.transactions (
        profile_id,
        title,
        subtitle,
        amount,
        category,
        status,
        reference,
        provider
    ) VALUES (
        target_user_id,
        'Wallet Funding',
        'Paystack deposit (' || tx_reference || ')',
        amount_to_credit,
        'wallet',
        'success',
        tx_reference,
        'Paystack'
    );

    RETURN jsonb_build_object(
        'success', true,
        'duplicate', false,
        'previous_balance', v_current_balance,
        'new_balance', v_new_balance
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

REVOKE EXECUTE ON FUNCTION public.credit_user_wallet(UUID, NUMERIC, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.credit_user_wallet(UUID, NUMERIC, TEXT) TO service_role;

-- 6. Storage bucket & avatar policies
INSERT INTO storage.buckets (id, name, public)
VALUES ('profile', 'profile', true)
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS "Public can view profile avatars" ON storage.objects;
DROP POLICY IF EXISTS "Users can upload their own avatar" ON storage.objects;
DROP POLICY IF EXISTS "Users can update their own avatar" ON storage.objects;

CREATE POLICY "Public can view profile avatars"
    ON storage.objects FOR SELECT
    USING (bucket_id = 'profile');

CREATE POLICY "Users can upload their own avatar"
    ON storage.objects FOR INSERT TO authenticated
    WITH CHECK (bucket_id = 'profile' AND split_part(name, '.', 1) = auth.uid()::text);

CREATE POLICY "Users can update their own avatar"
    ON storage.objects FOR UPDATE TO authenticated
    USING (bucket_id = 'profile' AND split_part(name, '.', 1) = auth.uid()::text);

-- 7. Notifications INSERT policy
DROP POLICY IF EXISTS "Users can insert their own notifications" ON public.notifications;
CREATE POLICY "Users can insert their own notifications"
    ON public.notifications FOR INSERT
    WITH CHECK (auth.uid() = profile_id OR public.is_staff(auth.uid()));
