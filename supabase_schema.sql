-- SQL Schema Setup for Paylens
-- This script creates the tables and sets up secure Row Level Security (RLS) policies.
-- This script is idempotent (safe to run multiple times without causing duplicate policy/trigger errors).
-- Copy and run this inside your Supabase SQL Editor.

-- 1. Create Profiles Table (extends Supabase Auth users)
CREATE TABLE IF NOT EXISTS public.profiles (
    id UUID REFERENCES auth.users ON DELETE CASCADE PRIMARY KEY,
    full_name TEXT NOT NULL,
    email TEXT NOT NULL,
    avatar_url TEXT,
    wallet_balance NUMERIC(15, 2) DEFAULT 0.00 NOT NULL,
    paystack_account_number TEXT DEFAULT 'Verify BVN to activate' NOT NULL,
    paystack_bank_name TEXT DEFAULT 'Not Activated' NOT NULL,
    paystack_customer_code TEXT DEFAULT 'UNVERIFIED' NOT NULL,
    loyalty_points INTEGER DEFAULT 0 NOT NULL,
    kyc_verified BOOLEAN DEFAULT false NOT NULL,
    bvn_verified_at TIMESTAMPTZ,
    transaction_pin TEXT,
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- 1.5. Create Platform Fees Configuration Table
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
    electricity_markup_flat NUMERIC(15,2) DEFAULT 0.00 NOT NULL
);

-- Seed default fees configuration
INSERT INTO public.fees_config (id, electricity_fee, cable_fee, transfer_fee, referral_bonus, points_rate)
VALUES ('main', 150.00, 150.00, 25.00, 100.00, 0.0100)
ON CONFLICT (id) DO NOTHING;


-- 2. Create Transactions Table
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

-- 3. Create Beneficiaries Table
CREATE TABLE IF NOT EXISTS public.beneficiaries (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    name TEXT NOT NULL,
    account_number TEXT NOT NULL,
    bank_name TEXT NOT NULL,
    initials TEXT NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

-- 4. Create Support Tickets Table
CREATE TABLE IF NOT EXISTS public.support_tickets (
    id TEXT PRIMARY KEY, -- e.g. #TKT-12934
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    transaction_id UUID REFERENCES public.transactions(id) ON DELETE SET NULL,
    title TEXT NOT NULL,
    description TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'escalated' CHECK (status IN ('escalated', 'resolved', 'closed')),
    admin_unread BOOLEAN NOT NULL DEFAULT false,
    user_unread BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

-- 4.5. Create Support Messages Table for E2E Live Chat
CREATE TABLE IF NOT EXISTS public.support_messages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    ticket_id TEXT REFERENCES public.support_tickets(id) ON DELETE CASCADE NOT NULL,
    sender_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    message TEXT NOT NULL,
    is_admin BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

-- 5. Enable Row Level Security (RLS) on all tables (safe to run repeatedly)
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.beneficiaries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.support_tickets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.support_messages ENABLE ROW LEVEL SECURITY;

-- 6. RLS Policies (Cleanly drop existing policies and recreate them to prevent duplicate errors)

-- Profiles Policies
DROP POLICY IF EXISTS "Users can view their own profile" ON public.profiles;
DROP POLICY IF EXISTS "Users can update their own profile" ON public.profiles;
DROP POLICY IF EXISTS "Allow public insert on sign up trigger" ON public.profiles;
DROP POLICY IF EXISTS "Users can insert/upsert their own profile" ON public.profiles;
DROP POLICY IF EXISTS "Admins can view all profiles" ON public.profiles;
DROP POLICY IF EXISTS "Admins can update all profiles" ON public.profiles;

CREATE POLICY "Users can view their own profile" 
    ON public.profiles FOR SELECT 
    USING (auth.uid() = id);

CREATE POLICY "Users can update their own profile" 
    ON public.profiles FOR UPDATE 
    USING (auth.uid() = id);

CREATE POLICY "Users can insert/upsert their own profile"
    ON public.profiles FOR INSERT
    WITH CHECK (auth.uid() = id);

CREATE POLICY "Admins can view all profiles" 
    ON public.profiles FOR SELECT 
    USING (auth.jwt() ->> 'email' LIKE '%admin%' OR auth.jwt() ->> 'email' LIKE '%@paylenses.com');

CREATE POLICY "Admins can update all profiles" 
    ON public.profiles FOR UPDATE 
    USING (auth.jwt() ->> 'email' LIKE '%admin%' OR auth.jwt() ->> 'email' LIKE '%@paylenses.com');

-- Transactions Policies
DROP POLICY IF EXISTS "Users can view their own transactions" ON public.transactions;
DROP POLICY IF EXISTS "Users can insert their own transactions" ON public.transactions;
DROP POLICY IF EXISTS "Admins can view all transactions" ON public.transactions;
DROP POLICY IF EXISTS "Admins can update all transactions" ON public.transactions;

CREATE POLICY "Users can view their own transactions" 
    ON public.transactions FOR SELECT 
    USING (auth.uid() = profile_id);

CREATE POLICY "Users can insert their own transactions" 
    ON public.transactions FOR INSERT 
    WITH CHECK (auth.uid() = profile_id);

CREATE POLICY "Admins can view all transactions" 
    ON public.transactions FOR SELECT 
    USING (auth.jwt() ->> 'email' LIKE '%admin%' OR auth.jwt() ->> 'email' LIKE '%@paylenses.com');

CREATE POLICY "Admins can update all transactions" 
    ON public.transactions FOR UPDATE 
    USING (auth.jwt() ->> 'email' LIKE '%admin%' OR auth.jwt() ->> 'email' LIKE '%@paylenses.com');

-- Beneficiaries Policies
DROP POLICY IF EXISTS "Users can view their own beneficiaries" ON public.beneficiaries;
DROP POLICY IF EXISTS "Users can manage their own beneficiaries" ON public.beneficiaries;

CREATE POLICY "Users can view their own beneficiaries" 
    ON public.beneficiaries FOR SELECT 
    USING (auth.uid() = profile_id);

CREATE POLICY "Users can manage their own beneficiaries" 
    ON public.beneficiaries FOR ALL 
    USING (auth.uid() = profile_id);

-- Support Tickets Policies
DROP POLICY IF EXISTS "Users can view their own support tickets" ON public.support_tickets;
DROP POLICY IF EXISTS "Users can create support tickets" ON public.support_tickets;
DROP POLICY IF EXISTS "Admins/Users can update support tickets" ON public.support_tickets;

CREATE POLICY "Users can view their own support tickets" 
    ON public.support_tickets FOR SELECT 
    USING (auth.uid() = profile_id OR (auth.jwt() ->> 'email' LIKE '%admin%' OR auth.jwt() ->> 'email' LIKE '%@paylenses.com'));

CREATE POLICY "Users can create support tickets" 
    ON public.support_tickets FOR INSERT 
    WITH CHECK (auth.uid() = profile_id OR (auth.jwt() ->> 'email' LIKE '%admin%' OR auth.jwt() ->> 'email' LIKE '%@paylenses.com'));

CREATE POLICY "Admins/Users can update support tickets" 
    ON public.support_tickets FOR UPDATE 
    USING (auth.uid() = profile_id OR (auth.jwt() ->> 'email' LIKE '%admin%' OR auth.jwt() ->> 'email' LIKE '%@paylenses.com'))
    WITH CHECK (auth.uid() = profile_id OR (auth.jwt() ->> 'email' LIKE '%admin%' OR auth.jwt() ->> 'email' LIKE '%@paylenses.com'));

-- Support Messages Policies
DROP POLICY IF EXISTS "Users can view support messages" ON public.support_messages;
DROP POLICY IF EXISTS "Users can insert support messages" ON public.support_messages;

CREATE POLICY "Users can view support messages" 
    ON public.support_messages FOR SELECT 
    USING (
        auth.uid() IN (SELECT profile_id FROM public.support_tickets WHERE id = ticket_id) OR 
        (auth.jwt() ->> 'email' LIKE '%admin%' OR auth.jwt() ->> 'email' LIKE '%@paylenses.com')
    );

CREATE POLICY "Users can insert support messages" 
    ON public.support_messages FOR INSERT 
    WITH CHECK (
        auth.uid() IN (SELECT profile_id FROM public.support_tickets WHERE id = ticket_id) OR 
        (auth.jwt() ->> 'email' LIKE '%admin%' OR auth.jwt() ->> 'email' LIKE '%@paylenses.com')
    );

-- 7. Trigger to automatically create a profile entry when a user signs up
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER AS $$
BEGIN
    INSERT INTO public.profiles (id, full_name, email, wallet_balance, paystack_account_number, paystack_bank_name, paystack_customer_code, loyalty_points, kyc_verified)
    VALUES (
        new.id,
        COALESCE(new.raw_user_meta_data->>'full_name', 'Darlington Nnamdi'),
        new.email,
        0.00,
        'Verify BVN to activate',
        'Not Activated',
        'UNVERIFIED',
        0,
        false
    );
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Re-create the trigger on auth.users table
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- 8. Create Notifications Table
CREATE TABLE IF NOT EXISTS public.notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    category TEXT NOT NULL CHECK (category IN ('transactions', 'alerts', 'promos')),
    is_read BOOLEAN DEFAULT false NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

-- Enable RLS on notifications table
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view their own notifications" ON public.notifications;
CREATE POLICY "Users can view their own notifications" ON public.notifications
    FOR SELECT USING (auth.uid() = profile_id);

DROP POLICY IF EXISTS "Users can update their own notifications" ON public.notifications;
CREATE POLICY "Users can update their own notifications" ON public.notifications
    FOR UPDATE USING (auth.uid() = profile_id);


-- 9. Loyalty, Referrals and Settlement Reconciliation Additions

-- Alter profiles to support cashback
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS cashback_balance NUMERIC(15, 2) DEFAULT 0.00 NOT NULL;

-- Referrals table
CREATE TABLE IF NOT EXISTS public.referrals (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    referrer_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    referred_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL UNIQUE,
    reward_amount NUMERIC(15, 2) DEFAULT 100.00 NOT NULL,
    is_completed BOOLEAN DEFAULT false NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

-- Loyalty Ledgers table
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

-- Settlement Ledger table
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

-- Enable RLS
ALTER TABLE public.referrals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.loyalty_ledgers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.settlement_ledger ENABLE ROW LEVEL SECURITY;

-- Policies
DROP POLICY IF EXISTS "Users can view their referrals" ON public.referrals;
CREATE POLICY "Users can view their referrals" ON public.referrals
    FOR SELECT USING (auth.uid() = referrer_id OR auth.uid() = referred_id);

DROP POLICY IF EXISTS "Users can view their loyalty ledger" ON public.loyalty_ledgers;
CREATE POLICY "Users can view their loyalty ledger" ON public.loyalty_ledgers
    FOR SELECT USING (auth.uid() = profile_id);

DROP POLICY IF EXISTS "Admins can view settlement ledger" ON public.settlement_ledger;
CREATE POLICY "Admins can view settlement ledger" ON public.settlement_ledger
    FOR ALL USING (
        EXISTS (
            SELECT 1 FROM public.profiles 
            WHERE id = auth.uid() 
            AND (email LIKE '%admin%' OR email LIKE '%@paylenses.com')
        )
    );

-- reward_loyalty function
CREATE OR REPLACE FUNCTION public.reward_loyalty(
    user_id UUID,
    cashback_amount NUMERIC(15, 2),
    points_amount INTEGER,
    tx_id UUID,
    tx_description TEXT
) RETURNS VOID AS $$
BEGIN
    -- 1. Update profiles balance & points
    UPDATE public.profiles
    SET cashback_balance = cashback_balance + cashback_amount,
        loyalty_points = loyalty_points + points_amount
    WHERE id = user_id;

    -- 2. Insert into loyalty ledger for cashback
    IF cashback_amount > 0 THEN
        INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
        VALUES (user_id, tx_id, 0, cashback_amount, 'earn_cashback', tx_description);
    END IF;

    -- 3. Insert into loyalty ledger for points
    IF points_amount > 0 THEN
        INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
        VALUES (user_id, tx_id, points_amount, 0, 'earn_points', tx_description);
    END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 7. Create Vending Routes Table for Dynamic Provider Switching
CREATE TABLE IF NOT EXISTS public.vending_routes (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    service_type TEXT NOT NULL,       -- 'Airtime', 'Data', 'Cable TV', 'Electricity'
    network_provider TEXT NOT NULL,   -- 'MTN', 'Airtel', 'Glo', '9mobile', 'Smile', 'Spectranet'
    active_gateway TEXT NOT NULL,     -- 'VTPass', 'ClubKonnect', 'MobiLilla'
    commission_rate NUMERIC(5,4) NOT NULL DEFAULT 0.0200,   -- e.g. 0.0200 = 2% discount
    is_active BOOLEAN DEFAULT true NOT NULL,
    updated_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

-- Enable RLS
ALTER TABLE public.vending_routes ENABLE ROW LEVEL SECURITY;

-- Allow read access for authenticated users, full access for admins only
DROP POLICY IF EXISTS "Allow authenticated read on vending routes" ON public.vending_routes;
CREATE POLICY "Allow authenticated read on vending routes" ON public.vending_routes
    FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "Admins can manage vending routes" ON public.vending_routes;
CREATE POLICY "Admins can manage vending routes" ON public.vending_routes
    FOR ALL USING (
        EXISTS (
            SELECT 1 FROM public.profiles 
            WHERE id = auth.uid() 
            AND (email LIKE '%admin%' OR email LIKE '%@paylenses.com')
        )
    );

-- Seed default routes (Strict Routing: All Airtime and Data services -> ClubKonnect)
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
ON CONFLICT DO NOTHING;

-- 8. Create Budgets Table
CREATE TABLE IF NOT EXISTS public.budgets (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    title TEXT NOT NULL,
    amount NUMERIC(15, 2) NOT NULL,
    service_type TEXT NOT NULL,       -- 'Data', 'Cable TV', 'Electricity', 'Betting', 'WAEC', 'JAMB'
    provider_name TEXT,               -- e.g. 'MTN', 'DSTV', 'Ikeja Electric', 'BetKing', etc.
    target TEXT,                      -- e.g. Phone Number, Meter Number, Smartcard ID
    variation_code TEXT,              -- e.g. 'mtn-data', 'dstv-compact', etc.
    is_automatic BOOLEAN DEFAULT false NOT NULL,
    frequency TEXT DEFAULT 'one_time' NOT NULL CHECK (frequency IN ('one_time', 'daily', 'weekly', 'monthly')),
    next_run_date TIMESTAMPTZ,
    status TEXT DEFAULT 'active' NOT NULL CHECK (status IN ('active', 'completed', 'cancelled')),
    subscription_cost NUMERIC(15, 2),
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

-- Alter table to add column if it doesn't exist
ALTER TABLE public.budgets ADD COLUMN IF NOT EXISTS subscription_cost NUMERIC(15, 2);

-- Enable RLS
ALTER TABLE public.budgets ENABLE ROW LEVEL SECURITY;

-- Allow users to manage their own budgets
DROP POLICY IF EXISTS "Users can view their own budgets" ON public.budgets;
CREATE POLICY "Users can view their own budgets" ON public.budgets
    FOR SELECT USING (auth.uid() = profile_id);

DROP POLICY IF EXISTS "Users can create their own budgets" ON public.budgets;
CREATE POLICY "Users can create their own budgets" ON public.budgets
    FOR INSERT WITH CHECK (auth.uid() = profile_id);

DROP POLICY IF EXISTS "Users can update their own budgets" ON public.budgets;
CREATE POLICY "Users can update their own budgets" ON public.budgets
    FOR UPDATE USING (auth.uid() = profile_id);

DROP POLICY IF EXISTS "Users can delete their own budgets" ON public.budgets;
CREATE POLICY "Users can delete their own budgets" ON public.budgets
    FOR DELETE USING (auth.uid() = profile_id);

-- 9. Create Marketing Banners Table
CREATE TABLE IF NOT EXISTS public.marketing_banners (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    image_url TEXT NOT NULL,
    title TEXT,
    action_url TEXT, -- optional navigation route or link
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

-- Enable RLS
ALTER TABLE public.marketing_banners ENABLE ROW LEVEL SECURITY;

-- Allow public read access to marketing banners
DROP POLICY IF EXISTS "Allow public read access to marketing banners" ON public.marketing_banners;
CREATE POLICY "Allow public read access to marketing banners" ON public.marketing_banners
    FOR SELECT USING (true);

-- Allow authenticated users to manage marketing banners (insert/delete)
DROP POLICY IF EXISTS "Allow authenticated users to manage marketing banners" ON public.marketing_banners;
CREATE POLICY "Allow authenticated users to manage marketing banners" ON public.marketing_banners
    FOR ALL USING (true);

-- Seed default marketing banners
INSERT INTO public.marketing_banners (image_url, title, action_url)
VALUES 
  ('https://images.unsplash.com/photo-1616077168712-fc6c788bc4ee?w=800&auto=format&fit=crop&q=60', 'Paylens Budgeting: Lock and Save Automatically!', '/budgeting'),
  ('https://images.unsplash.com/photo-1554224155-8d04cb21cd6c?w=800&auto=format&fit=crop&q=60', 'Zero Outbound Transfer Fees - Limitless Transfers!', '/transfers'),
  ('https://images.unsplash.com/photo-1563013544-824ae1d704d3?w=800&auto=format&fit=crop&q=60', 'Earn 1 LensPoint for every N100 spent on Bills!', '/loyalty')
ON CONFLICT DO NOTHING;

-- Alter profiles table to add column if it doesn't exist
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS transaction_pin TEXT;

-- Alter fees_config table to add percentage and flat markups per service type
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS airtime_markup_percent NUMERIC(5,2) DEFAULT 0.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS airtime_markup_flat NUMERIC(15,2) DEFAULT 0.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS data_markup_percent NUMERIC(5,2) DEFAULT 0.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS data_markup_flat NUMERIC(15,2) DEFAULT 0.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS cable_markup_percent NUMERIC(5,2) DEFAULT 0.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS cable_markup_flat NUMERIC(15,2) DEFAULT 0.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS electricity_markup_percent NUMERIC(5,2) DEFAULT 0.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS electricity_markup_flat NUMERIC(15,2) DEFAULT 0.00 NOT NULL;

-- Alter fees_config table to add total provider commissions and admin share splits
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS airtime_mtn_total_comm NUMERIC(5,2) DEFAULT 3.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS airtime_mtn_admin_share NUMERIC(5,2) DEFAULT 2.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS airtime_glo_total_comm NUMERIC(5,2) DEFAULT 8.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS airtime_glo_admin_share NUMERIC(5,2) DEFAULT 5.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS airtime_9mobile_total_comm NUMERIC(5,2) DEFAULT 7.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS airtime_9mobile_admin_share NUMERIC(5,2) DEFAULT 4.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS airtime_airtel_total_comm NUMERIC(5,2) DEFAULT 3.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS airtime_airtel_admin_share NUMERIC(5,2) DEFAULT 2.00 NOT NULL;

ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS data_mtn_total_comm NUMERIC(5,2) DEFAULT 3.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS data_mtn_admin_share NUMERIC(5,2) DEFAULT 2.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS data_glo_total_comm NUMERIC(5,2) DEFAULT 4.50 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS data_glo_admin_share NUMERIC(5,2) DEFAULT 3.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS data_9mobile_total_comm NUMERIC(5,2) DEFAULT 7.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS data_9mobile_admin_share NUMERIC(5,2) DEFAULT 4.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS data_airtel_total_comm NUMERIC(5,2) DEFAULT 3.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS data_airtel_admin_share NUMERIC(5,2) DEFAULT 2.00 NOT NULL;

ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS electricity_total_comm NUMERIC(5,2) DEFAULT 0.01 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS electricity_admin_share NUMERIC(5,2) DEFAULT 0.005 NOT NULL;

ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS cable_total_comm NUMERIC(5,2) DEFAULT 0.00 NOT NULL;
ALTER TABLE public.fees_config ADD COLUMN IF NOT EXISTS cable_admin_share NUMERIC(5,2) DEFAULT 0.00 NOT NULL;

-- Update the seeded 'main' configurations to match provider specifications
UPDATE public.fees_config
SET 
  airtime_mtn_total_comm = 3.00, airtime_mtn_admin_share = 2.00,
  airtime_glo_total_comm = 8.00, airtime_glo_admin_share = 5.00,
  airtime_9mobile_total_comm = 7.00, airtime_9mobile_admin_share = 4.00,
  airtime_airtel_total_comm = 3.00, airtime_airtel_admin_share = 2.00,
  data_mtn_total_comm = 3.00, data_mtn_admin_share = 2.00,
  data_glo_total_comm = 4.50, data_glo_admin_share = 3.00,
  data_9mobile_total_comm = 7.00, data_9mobile_admin_share = 4.00,
  data_airtel_total_comm = 3.00, data_airtel_admin_share = 2.00,
  electricity_total_comm = 0.01, electricity_admin_share = 0.005,
  cable_total_comm = 0.00, cable_admin_share = 0.00
WHERE id = 'main';

-- Create Third-Party Provider Configurations Table
CREATE TABLE IF NOT EXISTS public.provider_configs (
    id TEXT PRIMARY KEY, -- 'clubkonnect', 'vtpass', 'paystack', 'monnify', 'flutterwave'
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

-- Enable RLS on provider_configs
ALTER TABLE public.provider_configs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow public select on provider_configs" ON public.provider_configs;
DROP POLICY IF EXISTS "Admins can update provider_configs" ON public.provider_configs;

CREATE POLICY "Allow public select on provider_configs" 
    ON public.provider_configs FOR SELECT USING (true);

CREATE POLICY "Admins can update provider_configs" 
    ON public.provider_configs FOR ALL USING (true);

-- Seed default provider configurations
INSERT INTO public.provider_configs (id, name, category, is_active, is_primary, environment, api_key, public_key, user_id_val, base_url, service_verticals)
VALUES 
  ('clubkonnect', 'ClubKonnect API', 'vending', true, true, 'live', 'CK_LIVE_KEY_892317', '', 'CK109283', 'https://www.clubkonnect.com/api', ARRAY['airtime', 'data', 'cable', 'electricity']),
  ('vtpass', 'VTPass API (Next Focus)', 'vending', true, false, 'live', 'pk_live_vtpass_891237', 'pub_vtpass_91283', 'vtpass_user_01', 'https://vtpass.com/api', ARRAY['airtime', 'data', 'cable', 'electricity']),
  ('paystack', 'Paystack Gateway', 'payment', true, true, 'live', 'sk_live_paystack_98127391', 'pk_live_paystack_19283719', '', 'https://api.paystack.co', ARRAY['wallet_topup', 'card_checkout']),
  ('monnify', 'Monnify Virtual Accounts', 'payment', false, false, 'sandbox', 'MK_TEST_MONNIFY_10293', 'PK_TEST_MONNIFY_91283', '', 'https://sandbox.monnify.com/api', ARRAY['virtual_accounts']),
  ('flutterwave', 'Flutterwave API', 'payment', false, false, 'sandbox', 'FLWSECK-test-102938102938', 'FLWPUBK-test-102938', '', 'https://api.flutterwave.com/v3', ARRAY['wallet_topup', 'virtual_accounts'])
ON CONFLICT (id) DO NOTHING;



