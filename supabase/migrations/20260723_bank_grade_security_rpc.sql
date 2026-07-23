-- Bank-Grade Security & Atomic Wallet Transaction Migration
-- File: supabase/migrations/20260723_bank_grade_security_rpc.sql

-- 1. Create Helper Function to Verify Admin Authorization
CREATE OR REPLACE FUNCTION public.is_admin(user_id UUID)
RETURNS BOOLEAN AS $$
DECLARE
    user_role TEXT;
BEGIN
    SELECT role INTO user_role
    FROM public.profiles
    WHERE id = user_id;
    
    RETURN COALESCE(user_role = 'admin', false);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 2. Atomic Wallet Refund RPC Function with Row Locking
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
    -- Authorization check: Ensure caller is an admin
    IF NOT public.is_admin(p_admin_id) THEN
        RAISE EXCEPTION 'Unauthorized: Only platform administrators can issue refunds.';
    END IF;

    IF p_amount <= 0 THEN
        RAISE EXCEPTION 'Invalid refund amount: Amount must be greater than zero.';
    END IF;

    -- 1. Lock user profile row to prevent race conditions (Double Spend Prevention)
    SELECT wallet_balance INTO v_current_balance
    FROM public.profiles
    WHERE id = p_user_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'User profile not found.';
    END IF;

    -- 2. Fetch target transaction details
    SELECT reference, title INTO v_tx_ref, v_tx_title
    FROM public.transactions
    WHERE id = p_transaction_id;

    -- 3. Calculate updated balance
    v_new_balance := v_current_balance + p_amount;

    -- 4. Atomic Balance Update
    UPDATE public.profiles
    SET wallet_balance = v_new_balance,
        updated_at = NOW()
    WHERE id = p_user_id;

    -- 5. Update original transaction status to failed/refunded
    UPDATE public.transactions
    SET status = 'failed',
        subtitle = COALESCE(subtitle, '') || ' (Refunded ₦' || p_amount || ')'
    WHERE id = p_transaction_id;

    -- 6. Insert formal audit transaction log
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
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 3. Atomic Admin User Wallet Credit/Debit RPC Function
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
    IF NOT public.is_admin(p_admin_id) THEN
        RAISE EXCEPTION 'Unauthorized: Only platform administrators can adjust user balances.';
    END IF;

    -- Lock profile row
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

    -- Record credit transaction log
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
        'ADM-ADJ-' || extract(epoch from now())::bigint,
        'SystemAdmin'
    );

    RETURN jsonb_build_object(
        'success', true,
        'previous_balance', v_current_balance,
        'new_balance', v_new_balance
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 4. Provider Configs Table RLS Hardening (Strict Admin Access Only)
ALTER TABLE IF EXISTS public.provider_configs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins only provider_configs select" ON public.provider_configs;
DROP POLICY IF EXISTS "Admins only provider_configs mutation" ON public.provider_configs;

CREATE POLICY "Admins only provider_configs select"
    ON public.provider_configs FOR SELECT
    USING (public.is_admin(auth.uid()));

CREATE POLICY "Admins only provider_configs mutation"
    ON public.provider_configs FOR ALL
    USING (public.is_admin(auth.uid()));
