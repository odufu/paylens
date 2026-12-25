-- ============================================================================
-- SUPABASE MIGRATION: Enterprise Bulk Grant & Payroll Disbursement Engine
-- Date: 2026-08-31
-- Description: Creates bulk_disbursements, bulk_disbursement_items, 
--              pricing configuration for gateway vs client markup,
--              and atomic wallet deduction RPC for bulk disbursements.
-- ============================================================================

-- 1. BULK DISBURSEMENTS MASTER TABLE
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

-- 2. BULK DISBURSEMENT ITEMS TABLE (INDIVIDUAL RECIPIENT RECORDS)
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

-- 3. ATOMIC PROCESS BULK DISBURSEMENT WALLET DEDUCTION RPC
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
    -- 1. Row-level lock on client profile wallet balance
    SELECT wallet_balance INTO v_current_balance
    FROM public.profiles
    WHERE id = p_profile_id
    FOR UPDATE;

    IF v_current_balance IS NULL THEN
        RAISE EXCEPTION 'User profile not found.';
    END IF;

    -- 2. Verify client wallet has sufficient balance
    IF v_current_balance < p_total_charged THEN
        RAISE EXCEPTION 'Insufficient wallet balance. Required: ₦%, Available: ₦%', 
            to_char(p_total_charged, 'FM999,999,999.00'), 
            to_char(v_current_balance, 'FM999,999,999.00');
    END IF;

    -- 3. Deduct total charged amount from client wallet balance
    UPDATE public.profiles
    SET wallet_balance = wallet_balance - p_total_charged,
        updated_at = NOW()
    WHERE id = p_profile_id;

    -- 4. Create Master Bulk Disbursement Record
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

    -- 5. Record wallet transaction outflow log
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
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Grant execution to authenticated users
GRANT EXECUTE ON FUNCTION public.process_bulk_disbursement(UUID, TEXT, TEXT, INTEGER, NUMERIC, NUMERIC, NUMERIC, NUMERIC) TO authenticated;

-- 4. ROW LEVEL SECURITY (RLS) POLICIES
ALTER TABLE public.bulk_disbursements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bulk_disbursement_items ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users and Staff can view bulk disbursements" ON public.bulk_disbursements;
CREATE POLICY "Users and Staff can view bulk disbursements"
    ON public.bulk_disbursements FOR SELECT
    USING (auth.uid() = profile_id OR public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Users can insert bulk disbursements" ON public.bulk_disbursements;
CREATE POLICY "Users can insert bulk disbursements"
    ON public.bulk_disbursements FOR INSERT
    WITH CHECK (auth.uid() = profile_id OR public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Users and Staff can view bulk disbursement items" ON public.bulk_disbursement_items;
CREATE POLICY "Users and Staff can view bulk disbursement items"
    ON public.bulk_disbursement_items FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM public.bulk_disbursements
            WHERE id = disbursement_id AND (profile_id = auth.uid() OR public.is_staff(auth.uid()))
        )
    );

-- 5. REALTIME PUBLICATION FOR LIVE BULK PAYOUT PROGRESS STREAMS
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables 
        WHERE pubname = 'supabase_realtime' AND tablename = 'bulk_disbursements'
    ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.bulk_disbursements;
    END IF;
END $$;
