-- ============================================================================
-- Pay Lenses (mspay) — Consolidated Idempotent Supabase Schema Setup
-- Target Project: fefreohwplsslphubodq
-- Safe to run multiple times in Supabase Dashboard -> SQL Editor.
--
-- IMPORTANT: After running this file, also run:
--   supabase/migrations/20261223_anti_fraud_and_security.sql
-- to install anti-mule tripwires, velocity blockers, device fingerprinting,
-- bcrypt PIN lockout RPCs, and column-level wallet/balance tamper guards.
--
-- Supports:
--   * Native Supabase Phone + Password authentication (email optional)
--   * Role-Based Access Control (admin, accountant, support, user)
--   * Atomic wallet RPCs (credit_user_wallet, refund, admin credit, bulk payout)
--   * Realtime Live Support Chat & Bulk Disbursement progress
--   * Storage bucket ('profile') for user avatars
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ----------------------------------------------------------------------------
-- 1. TABLES
-- ----------------------------------------------------------------------------

-- 1.1 Profiles Table (extends auth.users; email is nullable for phone-only auth)
CREATE TABLE IF NOT EXISTS public.profiles (
    id UUID REFERENCES auth.users ON DELETE CASCADE PRIMARY KEY,
    full_name TEXT NOT NULL DEFAULT 'Pay Lenses User',
    phone TEXT UNIQUE,
    email TEXT,
    role TEXT NOT NULL DEFAULT 'user' CHECK (role IN ('admin', 'accountant', 'support', 'user')),
    avatar_url TEXT,
    wallet_balance NUMERIC(15, 2) DEFAULT 0.00 NOT NULL,
    cashback_balance NUMERIC(15, 2) DEFAULT 0.00 NOT NULL,
    paystack_account_number TEXT DEFAULT 'Verify BVN to activate' NOT NULL,
    paystack_bank_name TEXT DEFAULT 'Not Activated' NOT NULL,
    paystack_customer_code TEXT DEFAULT 'UNVERIFIED' NOT NULL,
    loyalty_points INTEGER DEFAULT 0 NOT NULL,
    kyc_verified BOOLEAN DEFAULT false NOT NULL,
    bvn_verified_at TIMESTAMPTZ,
    transaction_pin TEXT,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL,
    updated_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

-- Ensure columns/constraints match when upgrading an older database
ALTER TABLE public.profiles ALTER COLUMN email DROP NOT NULL;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS phone TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS role TEXT NOT NULL DEFAULT 'user';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS cashback_balance NUMERIC(15, 2) DEFAULT 0.00 NOT NULL;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS transaction_pin TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT NOW() NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS idx_profiles_phone_unique ON public.profiles(phone) WHERE phone IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_profiles_role ON public.profiles(role);

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'profiles_role_check' AND conrelid = 'public.profiles'::regclass
    ) THEN
        ALTER TABLE public.profiles
            ADD CONSTRAINT profiles_role_check
            CHECK (role IN ('admin', 'accountant', 'support', 'user'));
    END IF;
END $$;

-- 1.2 Platform Fees Configuration Table
CREATE TABLE IF NOT EXISTS public.fees_config (
    id TEXT PRIMARY KEY DEFAULT 'main',
    electricity_fee NUMERIC(15, 2) DEFAULT 150.00 NOT NULL,
    cable_fee NUMERIC(15, 2) DEFAULT 150.00 NOT NULL,
    transfer_fee NUMERIC(15, 2) DEFAULT 25.00 NOT NULL,
    referral_bonus NUMERIC(15, 2) DEFAULT 100.00 NOT NULL,
    points_rate NUMERIC(15, 4) DEFAULT 0.0100 NOT NULL,
    airtime_markup_percent NUMERIC(5,2) DEFAULT 0.00 NOT NULL,
    airtime_markup_flat NUMERIC(15,2) DEFAULT 0.00 NOT NULL,
    data_markup_percent NUMERIC(5,2) DEFAULT 0.00 NOT NULL,
    data_markup_flat NUMERIC(15,2) DEFAULT 0.00 NOT NULL,
    cable_markup_percent NUMERIC(5,2) DEFAULT 0.00 NOT NULL,
    cable_markup_flat NUMERIC(15,2) DEFAULT 0.00 NOT NULL,
    electricity_markup_percent NUMERIC(5,2) DEFAULT 0.00 NOT NULL,
    electricity_markup_flat NUMERIC(15,2) DEFAULT 0.00 NOT NULL,
    airtime_mtn_total_comm NUMERIC(5,2) DEFAULT 3.00 NOT NULL,
    airtime_mtn_admin_share NUMERIC(5,2) DEFAULT 2.00 NOT NULL,
    airtime_glo_total_comm NUMERIC(5,2) DEFAULT 8.00 NOT NULL,
    airtime_glo_admin_share NUMERIC(5,2) DEFAULT 5.00 NOT NULL,
    airtime_9mobile_total_comm NUMERIC(5,2) DEFAULT 7.00 NOT NULL,
    airtime_9mobile_admin_share NUMERIC(5,2) DEFAULT 4.00 NOT NULL,
    airtime_airtel_total_comm NUMERIC(5,2) DEFAULT 3.00 NOT NULL,
    airtime_airtel_admin_share NUMERIC(5,2) DEFAULT 2.00 NOT NULL,
    data_mtn_total_comm NUMERIC(5,2) DEFAULT 3.00 NOT NULL,
    data_mtn_admin_share NUMERIC(5,2) DEFAULT 2.00 NOT NULL,
    data_glo_total_comm NUMERIC(5,2) DEFAULT 4.50 NOT NULL,
    data_glo_admin_share NUMERIC(5,2) DEFAULT 3.00 NOT NULL,
    data_9mobile_total_comm NUMERIC(5,2) DEFAULT 7.00 NOT NULL,
    data_9mobile_admin_share NUMERIC(5,2) DEFAULT 4.00 NOT NULL,
    data_airtel_total_comm NUMERIC(5,2) DEFAULT 3.00 NOT NULL,
    data_airtel_admin_share NUMERIC(5,2) DEFAULT 2.00 NOT NULL,
    electricity_total_comm NUMERIC(5,2) DEFAULT 0.01 NOT NULL,
    electricity_admin_share NUMERIC(5,2) DEFAULT 0.005 NOT NULL,
    cable_total_comm NUMERIC(5,2) DEFAULT 0.00 NOT NULL,
    cable_admin_share NUMERIC(5,2) DEFAULT 0.00 NOT NULL,
    disbursement_provider_fee NUMERIC(15,2) DEFAULT 100.00 NOT NULL,
    disbursement_business_fee NUMERIC(15,2) DEFAULT 10.00 NOT NULL,
    disbursement_account_holder_fee NUMERIC(15,2) DEFAULT 10.00 NOT NULL
);

ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS disbursement_provider_fee NUMERIC(15,2) DEFAULT 100.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS disbursement_business_fee NUMERIC(15,2) DEFAULT 10.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS disbursement_account_holder_fee NUMERIC(15,2) DEFAULT 10.00 NOT NULL;

INSERT INTO public.fees_config (id, electricity_fee, cable_fee, transfer_fee, referral_bonus, points_rate)
VALUES ('main', 150.00, 150.00, 25.00, 100.00, 0.0100)
ON CONFLICT (id) DO NOTHING;

-- 1.3 Transactions Table
CREATE TABLE IF NOT EXISTS public.transactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    title TEXT NOT NULL,
    subtitle TEXT NOT NULL,
    amount NUMERIC(15, 2) NOT NULL, -- positive for credits, negative for debits
    category TEXT NOT NULL CHECK (category IN ('transfers', 'bills', 'wallet')),
    status TEXT NOT NULL CHECK (status IN ('success', 'pending', 'failed')),
    reference TEXT NOT NULL UNIQUE,
    provider TEXT NOT NULL,
    vendor_reference TEXT,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_transactions_profile_id ON public.transactions(profile_id);
CREATE INDEX IF NOT EXISTS idx_transactions_created_at ON public.transactions(created_at DESC);

-- 1.4 Beneficiaries Table
CREATE TABLE IF NOT EXISTS public.beneficiaries (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    name TEXT NOT NULL,
    account_number TEXT NOT NULL,
    bank_name TEXT NOT NULL,
    initials TEXT NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

-- 1.5 Support Tickets & Live Chat Messages
CREATE TABLE IF NOT EXISTS public.support_tickets (
    id TEXT PRIMARY KEY, -- e.g. #TKT-12934
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    transaction_id UUID REFERENCES public.transactions(id) ON DELETE SET NULL,
    title TEXT NOT NULL,
    description TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'escalated' CHECK (status IN ('escalated', 'resolved', 'closed')),
    admin_unread BOOLEAN NOT NULL DEFAULT false,
    user_unread BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL,
    updated_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

ALTER TABLE public.support_tickets ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT NOW() NOT NULL;
CREATE INDEX IF NOT EXISTS idx_support_tickets_profile_id ON public.support_tickets(profile_id);
CREATE INDEX IF NOT EXISTS idx_support_tickets_status ON public.support_tickets(status);
CREATE INDEX IF NOT EXISTS idx_support_tickets_admin_unread ON public.support_tickets(admin_unread);

CREATE TABLE IF NOT EXISTS public.support_messages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    ticket_id TEXT REFERENCES public.support_tickets(id) ON DELETE CASCADE NOT NULL,
    sender_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    message TEXT NOT NULL,
    is_admin BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_support_messages_ticket_id ON public.support_messages(ticket_id);
CREATE INDEX IF NOT EXISTS idx_support_messages_created_at ON public.support_messages(created_at);

-- 1.6 Notifications Table
CREATE TABLE IF NOT EXISTS public.notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    category TEXT NOT NULL CHECK (category IN ('transactions', 'alerts', 'promos')),
    is_read BOOLEAN DEFAULT false NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

-- 1.7 Loyalty, Referrals & Settlement Reconciliation Tables
CREATE TABLE IF NOT EXISTS public.referrals (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    referrer_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    referred_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL UNIQUE,
    reward_amount NUMERIC(15, 2) DEFAULT 100.00 NOT NULL,
    is_completed BOOLEAN DEFAULT false NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.loyalty_ledgers (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    transaction_id UUID REFERENCES public.transactions(id) ON DELETE SET NULL,
    points_change INTEGER DEFAULT 0 NOT NULL,
    cashback_change NUMERIC(15, 2) DEFAULT 0.00 NOT NULL,
    type TEXT NOT NULL CHECK (type IN ('earn_cashback', 'earn_points', 'redeem_points')),
    description TEXT NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.settlement_ledger (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    transaction_id UUID REFERENCES public.transactions(id) ON DELETE CASCADE NOT NULL,
    user_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    intake_amount NUMERIC(15, 2) NOT NULL,
    expected_paystack_settlement NUMERIC(15, 2) NOT NULL,
    vtpass_cost NUMERIC(15, 2),
    net_profit NUMERIC(15, 2),
    reconciliation_status TEXT NOT NULL DEFAULT 'pending' CHECK (reconciliation_status IN ('pending', 'matched', 'discrepancy')),
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

-- 1.8 Dynamic Vending Routes
CREATE TABLE IF NOT EXISTS public.vending_routes (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    service_type TEXT NOT NULL,
    network_provider TEXT NOT NULL,
    active_gateway TEXT NOT NULL,
    commission_rate NUMERIC(5,4) NOT NULL DEFAULT 0.0200,
    is_active BOOLEAN DEFAULT true NOT NULL,
    updated_at TIMESTAMPTZ DEFAULT NOW() NOT NULL,
    UNIQUE (service_type, network_provider)
);

INSERT INTO public.vending_routes (service_type, network_provider, active_gateway, commission_rate)
VALUES
    ('Airtime', 'MTN', 'ClubKonnect', 0.0300),
    ('Airtime', 'Airtel', 'ClubKonnect', 0.0300),
    ('Airtime', 'Glo', 'ClubKonnect', 0.0800),
    ('Airtime', '9mobile', 'ClubKonnect', 0.0700),
    ('Data', 'MTN', 'ClubKonnect', 0.0300),
    ('Data', 'Airtel', 'ClubKonnect', 0.0300),
    ('Data', 'Glo', 'ClubKonnect', 0.0450),
    ('Data', '9mobile', 'ClubKonnect', 0.0700),
    ('Data', 'Smile', 'ClubKonnect', 0.0100),
    ('Data', 'Spectranet', 'ClubKonnect', 0.0100)
ON CONFLICT (service_type, network_provider) DO NOTHING;

-- 1.9 Budgets Table
CREATE TABLE IF NOT EXISTS public.budgets (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    title TEXT NOT NULL,
    amount NUMERIC(15, 2) NOT NULL,
    service_type TEXT NOT NULL,
    provider_name TEXT,
    target TEXT,
    variation_code TEXT,
    is_automatic BOOLEAN DEFAULT false NOT NULL,
    frequency TEXT DEFAULT 'one_time' NOT NULL CHECK (frequency IN ('one_time', 'daily', 'weekly', 'monthly')),
    next_run_date TIMESTAMPTZ,
    status TEXT DEFAULT 'active' NOT NULL CHECK (status IN ('active', 'completed', 'cancelled')),
    subscription_cost NUMERIC(15, 2),
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

-- 1.10 Marketing Banners Table
CREATE TABLE IF NOT EXISTS public.marketing_banners (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    image_url TEXT NOT NULL,
    title TEXT,
    action_url TEXT,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

INSERT INTO public.marketing_banners (image_url, title, action_url)
SELECT v.image_url, v.title, v.action_url
FROM (VALUES
    ('https://images.unsplash.com/photo-1616077168712-fc6c788bc4ee?w=800&auto=format&fit=crop&q=60', 'Paylens Budgeting: Lock and Save Automatically!', '/budgeting'),
    ('https://images.unsplash.com/photo-1554224155-8d04cb21cd6c?w=800&auto=format&fit=crop&q=60', 'Zero Outbound Transfer Fees - Limitless Transfers!', '/transfers'),
    ('https://images.unsplash.com/photo-1563013544-824ae1d704d3?w=800&auto=format&fit=crop&q=60', 'Earn 1 LensPoint for every N100 spent on Bills!', '/loyalty')
) AS v(image_url, title, action_url)
WHERE NOT EXISTS (SELECT 1 FROM public.marketing_banners);

-- 1.11 Third-Party Provider Configs (admin-only — do NOT commit real API secrets)
CREATE TABLE IF NOT EXISTS public.provider_configs (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    category TEXT NOT NULL CHECK (category IN ('vending', 'payment', 'kyc')),
    is_active BOOLEAN NOT NULL DEFAULT true,
    is_primary BOOLEAN NOT NULL DEFAULT false,
    environment TEXT NOT NULL DEFAULT 'live' CHECK (environment IN ('sandbox', 'live')),
    api_key TEXT DEFAULT '',
    public_key TEXT DEFAULT '',
    secret_key TEXT DEFAULT '',
    user_id_val TEXT DEFAULT '',
    base_url TEXT DEFAULT '',
    webhook_secret TEXT DEFAULT '',
    service_verticals TEXT[] DEFAULT ARRAY['airtime', 'data', 'cable', 'electricity'],
    admin_profit_margin_pct NUMERIC(5,2) DEFAULT 1.50,
    cashback_lensepoints_pct NUMERIC(5,2) DEFAULT 0.50,
    referral_bonus_pct NUMERIC(5,2) DEFAULT 0.20,
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

INSERT INTO public.provider_configs (id, name, category, is_active, is_primary, environment, base_url, service_verticals)
VALUES
    ('clubkonnect', 'ClubKonnect API', 'vending', true, true, 'live', 'https://api.nellobytesystems.com/v1', ARRAY['airtime', 'data', 'cable', 'electricity']),
    ('vtpass', 'VTPass API', 'vending', false, false, 'live', 'https://vtpass.com/api', ARRAY['airtime', 'data', 'cable', 'electricity']),
    ('paystack', 'Paystack Gateway', 'payment', true, true, 'live', 'https://api.paystack.co', ARRAY['wallet_topup', 'card_checkout']),
    ('monnify', 'Monnify Virtual Accounts', 'payment', false, false, 'sandbox', 'https://sandbox.monnify.com/api', ARRAY['virtual_accounts']),
    ('flutterwave', 'Flutterwave API', 'payment', false, false, 'sandbox', 'https://api.flutterwave.com/v3', ARRAY['wallet_topup', 'virtual_accounts'])
ON CONFLICT (id) DO NOTHING;

-- Non-secret routing projection readable by all clients for live provider toggles
CREATE TABLE IF NOT EXISTS public.provider_routing_status (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    category TEXT NOT NULL,
    environment TEXT NOT NULL DEFAULT 'live',
    is_primary BOOLEAN NOT NULL DEFAULT false,
    is_active BOOLEAN NOT NULL DEFAULT false,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE OR REPLACE FUNCTION public.sync_provider_routing_status()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        DELETE FROM public.provider_routing_status WHERE id = OLD.id;
        RETURN OLD;
    END IF;
    INSERT INTO public.provider_routing_status (
        id, name, category, environment, is_primary, is_active, updated_at
    )
    VALUES (
        NEW.id, NEW.name, NEW.category, COALESCE(NEW.environment, 'live'),
        COALESCE(NEW.is_primary, false), COALESCE(NEW.is_active, false),
        COALESCE(NEW.updated_at, NOW())
    )
    ON CONFLICT (id) DO UPDATE SET
        name = EXCLUDED.name,
        category = EXCLUDED.category,
        environment = EXCLUDED.environment,
        is_primary = EXCLUDED.is_primary,
        is_active = EXCLUDED.is_active,
        updated_at = EXCLUDED.updated_at;
    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.sync_provider_routing_status() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_sync_provider_routing_status ON public.provider_configs;
CREATE TRIGGER trg_sync_provider_routing_status
    AFTER INSERT OR UPDATE OR DELETE ON public.provider_configs
    FOR EACH ROW
    EXECUTE FUNCTION public.sync_provider_routing_status();

-- 1.12 Enterprise Bulk Disbursements Tables
CREATE TABLE IF NOT EXISTS public.bulk_disbursements (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    title TEXT NOT NULL,
    gateway_provider TEXT NOT NULL DEFAULT 'paystack' CHECK (gateway_provider IN ('paystack', 'monnify', 'flutterwave', 'auto')),
    total_count INTEGER NOT NULL CHECK (total_count > 0),
    total_principal_amount NUMERIC(15,2) NOT NULL CHECK (total_principal_amount >= 0),
    total_gateway_fees NUMERIC(15,2) NOT NULL DEFAULT 0.00,
    total_client_fees NUMERIC(15,2) NOT NULL DEFAULT 0.00,
    total_charged_amount NUMERIC(15,2) NOT NULL CHECK (total_charged_amount >= 0),
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'processing', 'completed', 'failed', 'partial')),
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL,
    updated_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_bulk_disbursements_profile_id ON public.bulk_disbursements(profile_id);
CREATE INDEX IF NOT EXISTS idx_bulk_disbursements_status ON public.bulk_disbursements(status);

CREATE TABLE IF NOT EXISTS public.bulk_disbursement_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    disbursement_id UUID REFERENCES public.bulk_disbursements(id) ON DELETE CASCADE NOT NULL,
    batch_number INTEGER NOT NULL DEFAULT 1,
    recipient_name TEXT NOT NULL,
    bank_name TEXT NOT NULL,
    bank_code TEXT NOT NULL,
    account_number TEXT NOT NULL,
    amount NUMERIC(15,2) NOT NULL CHECK (amount > 0),
    gateway_fee NUMERIC(15,2) NOT NULL DEFAULT 0.00,
    client_fee NUMERIC(15,2) NOT NULL DEFAULT 0.00,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'success', 'failed', 'reversed')),
    reference TEXT NOT NULL UNIQUE,
    vendor_reference TEXT,
    failure_reason TEXT,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_bulk_items_disbursement_id ON public.bulk_disbursement_items(disbursement_id);
CREATE INDEX IF NOT EXISTS idx_bulk_items_status ON public.bulk_disbursement_items(status);
CREATE INDEX IF NOT EXISTS idx_bulk_items_bank_code ON public.bulk_disbursement_items(bank_code);

-- ----------------------------------------------------------------------------
-- 2. RBAC HELPER FUNCTIONS
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.get_user_role(user_id UUID)
RETURNS TEXT AS $$
DECLARE
    v_role TEXT;
BEGIN
    SELECT role INTO v_role FROM public.profiles WHERE id = user_id;
    RETURN COALESCE(v_role, 'user');
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

CREATE OR REPLACE FUNCTION public.is_admin(user_id UUID)
RETURNS BOOLEAN AS $$
BEGIN
    RETURN COALESCE((SELECT role = 'admin' FROM public.profiles WHERE id = user_id), FALSE);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

CREATE OR REPLACE FUNCTION public.is_staff(user_id UUID)
RETURNS BOOLEAN AS $$
BEGIN
    RETURN COALESCE((SELECT role IN ('admin', 'accountant', 'support') FROM public.profiles WHERE id = user_id), FALSE);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

CREATE OR REPLACE FUNCTION public.is_accountant(user_id UUID)
RETURNS BOOLEAN AS $$
BEGIN
    RETURN COALESCE((SELECT role IN ('admin', 'accountant') FROM public.profiles WHERE id = user_id), FALSE);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

CREATE OR REPLACE FUNCTION public.is_support(user_id UUID)
RETURNS BOOLEAN AS $$
BEGIN
    RETURN COALESCE((SELECT role IN ('admin', 'support') FROM public.profiles WHERE id = user_id), FALSE);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- ----------------------------------------------------------------------------
-- 3. TRIGGERS & ATOMIC RPC FUNCTIONS
-- ----------------------------------------------------------------------------

-- 3.1 Auto-create profile on signup (supports Phone + Password & optional email)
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

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- 3.2 Prevent non-admin users from self-escalating profiles.role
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

-- 3.3 Admin-only Role Switcher RPC
CREATE OR REPLACE FUNCTION public.update_user_role(
    target_user_id UUID,
    new_role TEXT
)
RETURNS VOID AS $$
BEGIN
    IF NOT public.is_admin(auth.uid()) THEN
        RAISE EXCEPTION 'Access Denied: Only Super Admins can update user roles.';
    END IF;

    IF new_role NOT IN ('admin', 'accountant', 'support', 'user') THEN
        RAISE EXCEPTION 'Invalid role: Must be admin, accountant, support, or user.';
    END IF;

    UPDATE public.profiles
    SET role = new_role,
        updated_at = NOW()
    WHERE id = target_user_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

GRANT EXECUTE ON FUNCTION public.update_user_role(UUID, TEXT) TO authenticated;

-- 3.4 Support Chat Unread Badge Trigger
CREATE OR REPLACE FUNCTION public.handle_support_message_unread()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.is_admin = TRUE THEN
        UPDATE public.support_tickets
        SET user_unread = TRUE,
            admin_unread = FALSE,
            updated_at = NOW()
        WHERE id = NEW.ticket_id;
    ELSE
        UPDATE public.support_tickets
        SET admin_unread = TRUE,
            user_unread = FALSE,
            updated_at = NOW()
        WHERE id = NEW.ticket_id;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

DROP TRIGGER IF EXISTS trg_support_message_unread ON public.support_messages;
CREATE TRIGGER trg_support_message_unread
    AFTER INSERT ON public.support_messages
    FOR EACH ROW EXECUTE FUNCTION public.handle_support_message_unread();

-- 3.5 Loyalty Reward RPC
CREATE OR REPLACE FUNCTION public.reward_loyalty(
    user_id UUID,
    cashback_amount NUMERIC(15, 2),
    points_amount INTEGER,
    tx_id UUID,
    tx_description TEXT
) RETURNS VOID AS $$
BEGIN
    IF auth.uid() IS NOT NULL AND auth.uid() <> user_id AND NOT public.is_admin(auth.uid()) THEN
        RAISE EXCEPTION 'Unauthorized loyalty reward request.';
    END IF;

    UPDATE public.profiles
    SET cashback_balance = cashback_balance + cashback_amount,
        loyalty_points = loyalty_points + points_amount,
        updated_at = NOW()
    WHERE id = user_id;

    IF cashback_amount > 0 THEN
        INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
        VALUES (user_id, tx_id, 0, cashback_amount, 'earn_cashback', tx_description);
    END IF;

    IF points_amount > 0 THEN
        INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
        VALUES (user_id, tx_id, points_amount, 0, 'earn_points', tx_description);
    END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- 3.6 Atomic Wallet Credit RPC (Service Role / Paystack Webhook ONLY)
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

    -- Idempotency check so webhook retries never double-credit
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

-- 3.7 Atomic Admin Wallet Refund RPC
CREATE OR REPLACE FUNCTION public.process_wallet_refund(
    p_transaction_id UUID,
    p_user_id UUID,
    p_amount NUMERIC,
    p_admin_id UUID
) RETURNS JSONB AS $$
DECLARE
    v_current_balance NUMERIC;
    v_new_balance NUMERIC;
    v_tx_ref TEXT;
    v_tx_title TEXT;
BEGIN
    IF auth.uid() IS NOT NULL AND (auth.uid() <> p_admin_id OR NOT public.is_admin(auth.uid())) THEN
        RAISE EXCEPTION 'Unauthorized: Only platform administrators can issue refunds.';
    END IF;

    IF NOT public.is_admin(p_admin_id) THEN
        RAISE EXCEPTION 'Unauthorized: Only platform administrators can issue refunds.';
    END IF;

    IF p_amount <= 0 THEN
        RAISE EXCEPTION 'Invalid refund amount: Amount must be greater than zero.';
    END IF;

    SELECT wallet_balance INTO v_current_balance
    FROM public.profiles
    WHERE id = p_user_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'User profile not found.';
    END IF;

    SELECT reference, title INTO v_tx_ref, v_tx_title
    FROM public.transactions
    WHERE id = p_transaction_id;

    v_new_balance := v_current_balance + p_amount;

    UPDATE public.profiles
    SET wallet_balance = v_new_balance,
        updated_at = NOW()
    WHERE id = p_user_id;

    UPDATE public.transactions
    SET status = 'failed',
        subtitle = COALESCE(subtitle, '') || ' (Refunded ₦' || p_amount || ')'
    WHERE id = p_transaction_id;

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
        p_user_id,
        'Refund: ' || COALESCE(v_tx_title, 'Transaction'),
        'Admin-issued refund for transaction ' || COALESCE(v_tx_ref, p_transaction_id::text),
        p_amount,
        'wallet',
        'success',
        'REFUND-' || extract(epoch from now())::bigint || '-' || floor(random() * 1000)::text,
        'SystemAdmin'
    );

    RETURN jsonb_build_object(
        'success', true,
        'previous_balance', v_current_balance,
        'new_balance', v_new_balance,
        'message', 'Refund processed atomically.'
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- 3.8 Atomic Admin Wallet Credit/Debit RPC
CREATE OR REPLACE FUNCTION public.process_admin_wallet_credit(
    p_user_id UUID,
    p_amount NUMERIC,
    p_admin_id UUID,
    p_reason TEXT
) RETURNS JSONB AS $$
DECLARE
    v_current_balance NUMERIC;
    v_new_balance NUMERIC;
BEGIN
    IF auth.uid() IS NOT NULL AND (auth.uid() <> p_admin_id OR NOT public.is_admin(auth.uid())) THEN
        RAISE EXCEPTION 'Unauthorized: Only platform administrators can adjust user balances.';
    END IF;

    IF NOT public.is_admin(p_admin_id) THEN
        RAISE EXCEPTION 'Unauthorized: Only platform administrators can adjust user balances.';
    END IF;

    SELECT wallet_balance INTO v_current_balance
    FROM public.profiles
    WHERE id = p_user_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Target user profile not found.';
    END IF;

    v_new_balance := v_current_balance + p_amount;
    IF v_new_balance < 0 THEN
        RAISE EXCEPTION 'Insufficient balance: Adjustment would result in negative wallet balance.';
    END IF;

    UPDATE public.profiles
    SET wallet_balance = v_new_balance,
        updated_at = NOW()
    WHERE id = p_user_id;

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
        p_user_id,
        CASE WHEN p_amount >= 0 THEN 'Admin Credit' ELSE 'Admin Debit' END,
        COALESCE(p_reason, 'Manual wallet balance adjustment by administrator'),
        p_amount,
        'wallet',
        'success',
        'ADM-ADJ-' || extract(epoch from now())::bigint || '-' || floor(random() * 1000)::text,
        'SystemAdmin'
    );

    RETURN jsonb_build_object(
        'success', true,
        'previous_balance', v_current_balance,
        'new_balance', v_new_balance
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- 3.9 Atomic Bulk Disbursement Deduction RPC (fixed: uses transactions.profile_id)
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
RETURNS UUID AS $$
DECLARE
    v_current_balance NUMERIC(15,2);
    v_disbursement_id UUID;
BEGIN
    IF auth.uid() IS NOT NULL AND auth.uid() <> p_profile_id AND NOT public.is_admin(auth.uid()) THEN
        RAISE EXCEPTION 'Unauthorized bulk disbursement request.';
    END IF;

    SELECT wallet_balance INTO v_current_balance
    FROM public.profiles
    WHERE id = p_profile_id
    FOR UPDATE;

    IF v_current_balance IS NULL THEN
        RAISE EXCEPTION 'User profile not found.';
    END IF;

    IF v_current_balance < p_total_charged THEN
        RAISE EXCEPTION 'Insufficient wallet balance. Required: ₦%, Available: ₦%',
            to_char(p_total_charged, 'FM999,999,999.00'),
            to_char(v_current_balance, 'FM999,999,999.00');
    END IF;

    UPDATE public.profiles
    SET wallet_balance = wallet_balance - p_total_charged,
        updated_at = NOW()
    WHERE id = p_profile_id;

    INSERT INTO public.bulk_disbursements (
        profile_id,
        title,
        gateway_provider,
        total_count,
        total_principal_amount,
        total_gateway_fees,
        total_client_fees,
        total_charged_amount,
        status
    ) VALUES (
        p_profile_id,
        p_title,
        p_gateway_provider,
        p_total_count,
        p_total_principal,
        p_total_gateway_fees,
        p_total_client_fees,
        p_total_charged,
        'processing'
    ) RETURNING id INTO v_disbursement_id;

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
        p_profile_id,
        p_title,
        'Bulk Grant Payout (' || p_total_count || ' Recipients)',
        -p_total_charged,
        'transfers',
        'success',
        'BULK-' || floor(extract(epoch from now())) || '-' || floor(random() * 8999 + 1000),
        p_gateway_provider
    );

    RETURN v_disbursement_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

GRANT EXECUTE ON FUNCTION public.process_bulk_disbursement(UUID, TEXT, TEXT, INTEGER, NUMERIC, NUMERIC, NUMERIC, NUMERIC) TO authenticated;

-- ----------------------------------------------------------------------------
-- 4. ROW LEVEL SECURITY (RLS) POLICIES — RBAC Based (no JWT email checks)
-- ----------------------------------------------------------------------------

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fees_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.beneficiaries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.support_tickets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.support_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.referrals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.loyalty_ledgers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.settlement_ledger ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vending_routes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.budgets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.marketing_banners ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.provider_configs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bulk_disbursements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bulk_disbursement_items ENABLE ROW LEVEL SECURITY;

-- Profiles
DROP POLICY IF EXISTS "Users can view their own profile" ON public.profiles;
DROP POLICY IF EXISTS "Users can update their own profile" ON public.profiles;
DROP POLICY IF EXISTS "Allow public insert on sign up trigger" ON public.profiles;
DROP POLICY IF EXISTS "Users can insert/upsert their own profile" ON public.profiles;
DROP POLICY IF EXISTS "Admins can view all profiles" ON public.profiles;
DROP POLICY IF EXISTS "Admins and Staff can view all profiles" ON public.profiles;
DROP POLICY IF EXISTS "Admins can update all profiles" ON public.profiles;

CREATE POLICY "Admins and Staff can view all profiles"
    ON public.profiles FOR SELECT
    USING (auth.uid() = id OR public.is_staff(auth.uid()));

CREATE POLICY "Users can insert/upsert their own profile"
    ON public.profiles FOR INSERT
    WITH CHECK (auth.uid() = id AND role = 'user');

CREATE POLICY "Admins can update all profiles"
    ON public.profiles FOR UPDATE
    USING (auth.uid() = id OR public.is_admin(auth.uid()));

-- Fees Config
DROP POLICY IF EXISTS "Public can read fees config" ON public.fees_config;
DROP POLICY IF EXISTS "Admins can manage fees config" ON public.fees_config;

CREATE POLICY "Public can read fees config"
    ON public.fees_config FOR SELECT
    USING (true);

CREATE POLICY "Admins can manage fees config"
    ON public.fees_config FOR ALL
    USING (public.is_admin(auth.uid()));

-- Transactions
DROP POLICY IF EXISTS "Users can view their own transactions" ON public.transactions;
DROP POLICY IF EXISTS "Users can insert their own transactions" ON public.transactions;
DROP POLICY IF EXISTS "Admins can view all transactions" ON public.transactions;
DROP POLICY IF EXISTS "Admins can update all transactions" ON public.transactions;

CREATE POLICY "Users can view their own transactions"
    ON public.transactions FOR SELECT
    USING (auth.uid() = profile_id OR public.is_staff(auth.uid()));

CREATE POLICY "Users can insert their own transactions"
    ON public.transactions FOR INSERT
    WITH CHECK (auth.uid() = profile_id OR public.is_admin(auth.uid()));

CREATE POLICY "Admins can update all transactions"
    ON public.transactions FOR UPDATE
    USING (public.is_admin(auth.uid()));

-- Beneficiaries
DROP POLICY IF EXISTS "Users can view their own beneficiaries" ON public.beneficiaries;
DROP POLICY IF EXISTS "Users can manage their own beneficiaries" ON public.beneficiaries;

CREATE POLICY "Users can manage their own beneficiaries"
    ON public.beneficiaries FOR ALL
    USING (auth.uid() = profile_id)
    WITH CHECK (auth.uid() = profile_id);

-- Support Tickets
DROP POLICY IF EXISTS "Users can view their own support tickets" ON public.support_tickets;
DROP POLICY IF EXISTS "Users can create support tickets" ON public.support_tickets;
DROP POLICY IF EXISTS "Admins/Users can update support tickets" ON public.support_tickets;
DROP POLICY IF EXISTS "Users and Admins can view tickets" ON public.support_tickets;
DROP POLICY IF EXISTS "Users and Admins can update tickets" ON public.support_tickets;

CREATE POLICY "Users and Admins can view tickets"
    ON public.support_tickets FOR SELECT
    USING (auth.uid() = profile_id OR public.is_support(auth.uid()));

CREATE POLICY "Users can create support tickets"
    ON public.support_tickets FOR INSERT
    WITH CHECK (auth.uid() = profile_id OR public.is_support(auth.uid()));

CREATE POLICY "Users and Admins can update tickets"
    ON public.support_tickets FOR UPDATE
    USING (auth.uid() = profile_id OR public.is_support(auth.uid()))
    WITH CHECK (auth.uid() = profile_id OR public.is_support(auth.uid()));

-- Support Messages
DROP POLICY IF EXISTS "Users can view support messages" ON public.support_messages;
DROP POLICY IF EXISTS "Users can insert support messages" ON public.support_messages;
DROP POLICY IF EXISTS "Users can view messages for their tickets" ON public.support_messages;
DROP POLICY IF EXISTS "Users can insert messages into their tickets" ON public.support_messages;

CREATE POLICY "Users can view messages for their tickets"
    ON public.support_messages FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM public.support_tickets
            WHERE id = ticket_id AND (profile_id = auth.uid() OR public.is_support(auth.uid()))
        )
    );

CREATE POLICY "Users can insert messages into their tickets"
    ON public.support_messages FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM public.support_tickets
            WHERE id = ticket_id AND (profile_id = auth.uid() OR public.is_support(auth.uid()))
        )
    );

-- Notifications
DROP POLICY IF EXISTS "Users can view their own notifications" ON public.notifications;
DROP POLICY IF EXISTS "Users can insert their own notifications" ON public.notifications;
DROP POLICY IF EXISTS "Users can update their own notifications" ON public.notifications;

CREATE POLICY "Users can view their own notifications"
    ON public.notifications FOR SELECT
    USING (auth.uid() = profile_id);

CREATE POLICY "Users can insert their own notifications"
    ON public.notifications FOR INSERT
    WITH CHECK (auth.uid() = profile_id OR public.is_staff(auth.uid()));

CREATE POLICY "Users can update their own notifications"
    ON public.notifications FOR UPDATE
    USING (auth.uid() = profile_id);

-- Referrals
DROP POLICY IF EXISTS "Users can view their referrals" ON public.referrals;
CREATE POLICY "Users can view their referrals"
    ON public.referrals FOR SELECT
    USING (auth.uid() = referrer_id OR auth.uid() = referred_id OR public.is_staff(auth.uid()));

-- Loyalty Ledgers
DROP POLICY IF EXISTS "Users can view their loyalty ledger" ON public.loyalty_ledgers;
CREATE POLICY "Users can view their loyalty ledger"
    ON public.loyalty_ledgers FOR SELECT
    USING (auth.uid() = profile_id OR public.is_staff(auth.uid()));

-- Settlement Ledger
DROP POLICY IF EXISTS "Admins can view settlement ledger" ON public.settlement_ledger;
DROP POLICY IF EXISTS "Accountants can view settlement ledger" ON public.settlement_ledger;
DROP POLICY IF EXISTS "Admins can manage settlement ledger" ON public.settlement_ledger;

CREATE POLICY "Accountants can view settlement ledger"
    ON public.settlement_ledger FOR SELECT
    USING (public.is_accountant(auth.uid()));

CREATE POLICY "Admins can manage settlement ledger"
    ON public.settlement_ledger FOR ALL
    USING (public.is_admin(auth.uid()));

-- Vending Routes
DROP POLICY IF EXISTS "Allow authenticated read on vending routes" ON public.vending_routes;
DROP POLICY IF EXISTS "Admins can manage vending routes" ON public.vending_routes;

CREATE POLICY "Allow authenticated read on vending routes"
    ON public.vending_routes FOR SELECT TO authenticated
    USING (true);

CREATE POLICY "Admins can manage vending routes"
    ON public.vending_routes FOR ALL
    USING (public.is_admin(auth.uid()));

-- Budgets
DROP POLICY IF EXISTS "Users can view their own budgets" ON public.budgets;
DROP POLICY IF EXISTS "Users can create their own budgets" ON public.budgets;
DROP POLICY IF EXISTS "Users can update their own budgets" ON public.budgets;
DROP POLICY IF EXISTS "Users can delete their own budgets" ON public.budgets;

CREATE POLICY "Users can view their own budgets"
    ON public.budgets FOR SELECT
    USING (auth.uid() = profile_id);

CREATE POLICY "Users can create their own budgets"
    ON public.budgets FOR INSERT
    WITH CHECK (auth.uid() = profile_id);

CREATE POLICY "Users can update their own budgets"
    ON public.budgets FOR UPDATE
    USING (auth.uid() = profile_id);

CREATE POLICY "Users can delete their own budgets"
    ON public.budgets FOR DELETE
    USING (auth.uid() = profile_id);

-- Marketing Banners
DROP POLICY IF EXISTS "Allow public read access to marketing banners" ON public.marketing_banners;
DROP POLICY IF EXISTS "Allow authenticated users to manage marketing banners" ON public.marketing_banners;
DROP POLICY IF EXISTS "Admins can manage marketing banners" ON public.marketing_banners;

CREATE POLICY "Allow public read access to marketing banners"
    ON public.marketing_banners FOR SELECT
    USING (true);

CREATE POLICY "Admins can manage marketing banners"
    ON public.marketing_banners FOR ALL
    USING (public.is_admin(auth.uid()));

-- Provider Configs (strict admin-only access to protect API keys)
DROP POLICY IF EXISTS "Allow public select on provider_configs" ON public.provider_configs;
DROP POLICY IF EXISTS "Admins can update provider_configs" ON public.provider_configs;
DROP POLICY IF EXISTS "Admins only provider_configs select" ON public.provider_configs;
DROP POLICY IF EXISTS "Admins only provider_configs mutation" ON public.provider_configs;

CREATE POLICY "Admins only provider_configs select"
    ON public.provider_configs FOR SELECT
    USING (public.is_admin(auth.uid()));

CREATE POLICY "Admins only provider_configs mutation"
    ON public.provider_configs FOR ALL
    USING (public.is_admin(auth.uid()));

ALTER TABLE public.provider_routing_status ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public read provider_routing_status" ON public.provider_routing_status;
CREATE POLICY "Public read provider_routing_status"
    ON public.provider_routing_status FOR SELECT
    TO anon, authenticated
    USING (true);

REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.provider_routing_status FROM anon, authenticated;
GRANT SELECT ON public.provider_routing_status TO anon, authenticated;

-- Bulk Disbursements
DROP POLICY IF EXISTS "Users and Staff can view bulk disbursements" ON public.bulk_disbursements;
DROP POLICY IF EXISTS "Users can insert bulk disbursements" ON public.bulk_disbursements;
DROP POLICY IF EXISTS "Users and Staff can view bulk disbursement items" ON public.bulk_disbursement_items;

CREATE POLICY "Users and Staff can view bulk disbursements"
    ON public.bulk_disbursements FOR SELECT
    USING (auth.uid() = profile_id OR public.is_staff(auth.uid()));

CREATE POLICY "Users can insert bulk disbursements"
    ON public.bulk_disbursements FOR INSERT
    WITH CHECK (auth.uid() = profile_id OR public.is_staff(auth.uid()));

CREATE POLICY "Users and Staff can view bulk disbursement items"
    ON public.bulk_disbursement_items FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM public.bulk_disbursements
            WHERE id = disbursement_id AND (profile_id = auth.uid() OR public.is_staff(auth.uid()))
        )
    );

-- ----------------------------------------------------------------------------
-- 5. STORAGE BUCKET ('profile' avatars)
-- ----------------------------------------------------------------------------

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

-- ----------------------------------------------------------------------------
-- 6. SUPABASE REALTIME PUBLICATION
-- ----------------------------------------------------------------------------

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime' AND tablename = 'support_tickets'
    ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.support_tickets;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime' AND tablename = 'support_messages'
    ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.support_messages;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime' AND tablename = 'bulk_disbursements'
    ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.bulk_disbursements;
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 7. BULK SUBSCRIPTIONS (PROVIDER-MATCHED LISTS & SCHEDULED RUNS)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.bulk_receiver_lists (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    service_type TEXT NOT NULL CHECK (service_type IN ('Airtime', 'Data', 'Electricity')),
    provider_code TEXT NOT NULL,
    provider_name TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.bulk_receivers (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    list_id UUID NOT NULL REFERENCES public.bulk_receiver_lists(id) ON DELETE CASCADE,
    profile_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    identifier TEXT NOT NULL,
    label TEXT NOT NULL DEFAULT '',
    meter_type TEXT CHECK (meter_type IS NULL OR meter_type IN ('prepaid', 'postpaid')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (list_id, identifier)
);

CREATE TABLE IF NOT EXISTS public.scheduled_bulk_subscriptions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    list_id UUID NOT NULL REFERENCES public.bulk_receiver_lists(id) ON DELETE CASCADE,
    budget_id UUID REFERENCES public.budgets(id) ON DELETE SET NULL,
    title TEXT NOT NULL,
    service_type TEXT NOT NULL CHECK (service_type IN ('Airtime', 'Data', 'Electricity')),
    provider_code TEXT NOT NULL,
    package_name TEXT,
    variation_code TEXT,
    unit_amount NUMERIC(15,2) NOT NULL CHECK (unit_amount > 0),
    frequency TEXT NOT NULL CHECK (frequency IN ('one_time', 'daily', 'weekly', 'monthly')),
    next_run_date TIMESTAMPTZ NOT NULL,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paused', 'completed', 'cancelled')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.bulk_receiver_lists ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bulk_receivers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.scheduled_bulk_subscriptions ENABLE ROW LEVEL SECURITY;

-- ----------------------------------------------------------------------------
-- 8. PACKAGE PRICING RULES, CASHBACK & BUDGET UNLOCK PENALTY
-- ----------------------------------------------------------------------------
ALTER TABLE public.fees_config
    ADD COLUMN IF NOT EXISTS budget_unlock_fee_pct NUMERIC(5,2) NOT NULL DEFAULT 0.00
    CHECK (budget_unlock_fee_pct >= 0 AND budget_unlock_fee_pct <= 50);

CREATE TABLE IF NOT EXISTS public.package_pricing_rules (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    provider_code TEXT NOT NULL DEFAULT '*',
    service_type TEXT NOT NULL CHECK (
        service_type IN ('Airtime', 'Data', 'Electricity', 'Cable TV', 'Betting', 'Smile', 'WAEC', 'JAMB')
    ),
    service_id TEXT NOT NULL DEFAULT '*',
    package_code TEXT NOT NULL DEFAULT '*',
    package_name TEXT NOT NULL DEFAULT '',
    markup_type TEXT NOT NULL DEFAULT 'none' CHECK (markup_type IN ('none', 'percentage', 'fixed')),
    markup_value NUMERIC(12,2) NOT NULL DEFAULT 0.00 CHECK (markup_value >= 0),
    cashback_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00 CHECK (cashback_amount >= 0),
    is_active BOOLEAN NOT NULL DEFAULT true,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (provider_code, service_type, service_id, package_code)
);

ALTER TABLE public.package_pricing_rules ENABLE ROW LEVEL SECURITY;
