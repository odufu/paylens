-- Package-level pricing/markup rules, outright Cashback awards,
-- Budget unlock deduction percentage, and expanded Bulk Subscription services.

-- 1. Add budget unlock fee percentage to public.fees_config
ALTER TABLE public.fees_config
    ADD COLUMN IF NOT EXISTS budget_unlock_fee_pct NUMERIC(5,2) NOT NULL DEFAULT 0.00
    CHECK (budget_unlock_fee_pct >= 0 AND budget_unlock_fee_pct <= 50);

-- 2. Expand bulk subscriptions to support all provider services
ALTER TABLE public.bulk_receiver_lists
    DROP CONSTRAINT IF EXISTS bulk_receiver_lists_service_type_check;
ALTER TABLE public.bulk_receiver_lists
    ADD CONSTRAINT bulk_receiver_lists_service_type_check
    CHECK (service_type IN ('Airtime', 'Data', 'Electricity', 'Cable TV', 'Betting', 'Smile', 'WAEC', 'JAMB'));

ALTER TABLE public.scheduled_bulk_subscriptions
    DROP CONSTRAINT IF EXISTS scheduled_bulk_subscriptions_service_type_check;
ALTER TABLE public.scheduled_bulk_subscriptions
    ADD CONSTRAINT scheduled_bulk_subscriptions_service_type_check
    CHECK (service_type IN ('Airtime', 'Data', 'Electricity', 'Cable TV', 'Betting', 'Smile', 'WAEC', 'JAMB'));

-- 3. Package-level markup (interest) & outright cashback rules
CREATE TABLE IF NOT EXISTS public.package_pricing_rules (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    provider_code TEXT NOT NULL DEFAULT '*', -- 'clubkonnect', 'vtpass', or '*'
    service_type TEXT NOT NULL CHECK (
        service_type IN ('Airtime', 'Data', 'Electricity', 'Cable TV', 'Betting', 'Smile', 'WAEC', 'JAMB')
    ),
    service_id TEXT NOT NULL DEFAULT '*',    -- 'mtn', 'airtel', 'dstv', 'abuja-electric', or '*'
    package_code TEXT NOT NULL DEFAULT '*',  -- exact variation_code or '*'
    package_name TEXT NOT NULL DEFAULT '',
    markup_type TEXT NOT NULL DEFAULT 'none' CHECK (markup_type IN ('none', 'percentage', 'fixed')),
    markup_value NUMERIC(12,2) NOT NULL DEFAULT 0.00 CHECK (markup_value >= 0),
    cashback_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00 CHECK (cashback_amount >= 0),
    is_active BOOLEAN NOT NULL DEFAULT true,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (provider_code, service_type, service_id, package_code)
);

CREATE INDEX IF NOT EXISTS idx_package_pricing_rules_lookup
    ON public.package_pricing_rules(service_type, provider_code, service_id, package_code)
    WHERE is_active = true;

ALTER TABLE public.package_pricing_rules ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public read package_pricing_rules" ON public.package_pricing_rules;
CREATE POLICY "Public read package_pricing_rules"
    ON public.package_pricing_rules
    FOR SELECT
    TO anon, authenticated
    USING (true);

DROP POLICY IF EXISTS "Admins insert package_pricing_rules" ON public.package_pricing_rules;
CREATE POLICY "Admins insert package_pricing_rules"
    ON public.package_pricing_rules
    FOR INSERT
    TO authenticated
    WITH CHECK (public.is_admin((SELECT auth.uid())));

DROP POLICY IF EXISTS "Admins update package_pricing_rules" ON public.package_pricing_rules;
CREATE POLICY "Admins update package_pricing_rules"
    ON public.package_pricing_rules
    FOR UPDATE
    TO authenticated
    USING (public.is_admin((SELECT auth.uid())))
    WITH CHECK (public.is_admin((SELECT auth.uid())));

DROP POLICY IF EXISTS "Admins delete package_pricing_rules" ON public.package_pricing_rules;
CREATE POLICY "Admins delete package_pricing_rules"
    ON public.package_pricing_rules
    FOR DELETE
    TO authenticated
    USING (public.is_admin((SELECT auth.uid())));

-- Publish package_pricing_rules to Supabase Realtime (idempotent)
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime'
          AND schemaname = 'public'
          AND tablename = 'package_pricing_rules'
    ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.package_pricing_rules;
    END IF;
END;
$$;

-- 4. Update cancel_locked_budget to apply admin-configured unlock deduction %
CREATE OR REPLACE FUNCTION public.cancel_locked_budget(p_budget_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
    v_uid UUID := auth.uid();
    v_budget RECORD;
    v_fee_pct NUMERIC(5,2) := 0.00;
    v_fee_amount NUMERIC(15,2) := 0.00;
    v_refund NUMERIC(15,2) := 0.00;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required.';
    END IF;

    SELECT * INTO v_budget
    FROM public.budgets
    WHERE id = p_budget_id AND profile_id = v_uid
    FOR UPDATE;

    IF NOT FOUND OR v_budget.status <> 'active' THEN
        RETURN jsonb_build_object('success', false, 'message', 'Active budget not found.');
    END IF;

    SELECT COALESCE(budget_unlock_fee_pct, 0.00)
    INTO v_fee_pct
    FROM public.fees_config
    LIMIT 1;

    v_fee_pct := LEAST(GREATEST(COALESCE(v_fee_pct, 0.00), 0.00), 50.00);
    v_fee_amount := ROUND(v_budget.amount * v_fee_pct / 100.0, 2);
    v_refund := GREATEST(v_budget.amount - v_fee_amount, 0.00);

    UPDATE public.budgets SET status = 'cancelled' WHERE id = p_budget_id;
    UPDATE public.profiles
    SET wallet_balance = wallet_balance + v_refund,
        updated_at = NOW()
    WHERE id = v_uid;

    INSERT INTO public.transactions (profile_id, title, subtitle, amount, category, status, reference, provider)
    VALUES (
        v_uid,
        'Budget Unlocked: ' || v_budget.title,
        CASE
            WHEN v_fee_amount > 0 THEN
                'Refunded ₦' || v_refund::text || ' (' || v_fee_pct::text || '% unlock fee: ₦' || v_fee_amount::text || ')'
            ELSE
                'Refunded locked budget sum'
        END,
        v_refund,
        'wallet',
        'success',
        'BGT-RFD-' || floor(extract(epoch from now()))::bigint || '-' || floor(random() * 8999 + 1000)::text,
        'System'
    );

    RETURN jsonb_build_object(
        'success', true,
        'refunded_amount', v_refund,
        'fee_amount', v_fee_amount,
        'fee_pct', v_fee_pct
    );
END;
$function$;

-- 5. Update debit_wallet_for_bill to award server-side outright Cashback from package_pricing_rules
CREATE OR REPLACE FUNCTION public.debit_wallet_for_bill(
    p_amount numeric,
    p_service_name text,
    p_bill_details text,
    p_category text,
    p_gateway text,
    p_reference text,
    p_vendor_reference text DEFAULT NULL::text,
    p_status text DEFAULT 'success'::text,
    p_cashback_applied numeric DEFAULT 0,
    p_base_amount numeric DEFAULT NULL::numeric,
    p_service_type text DEFAULT NULL::text,
    p_provider_name text DEFAULT NULL::text,
    p_is_budget_execution boolean DEFAULT false,
    p_package_code text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
    v_uid UUID := auth.uid();
    v_profile RECORD;
    v_cashback_used NUMERIC(15, 2) := 0;
    v_wallet_debit NUMERIC(15, 2);
    v_tx_id UUID;
    v_earned_cashback NUMERIC(15, 2) := 0;
    v_gateway_norm TEXT;
    v_service_norm TEXT;
    v_pkg_norm TEXT;
    v_rule_cashback NUMERIC(15, 2);
BEGIN
    IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
    IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('success', false, 'message', 'Invalid amount.'); END IF;
    IF p_status NOT IN ('success', 'pending') THEN RETURN jsonb_build_object('success', false, 'message', 'Invalid status.'); END IF;

    SELECT * INTO v_profile FROM public.profiles WHERE id = v_uid FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('success', false, 'message', 'Profile not found.'); END IF;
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

    INSERT INTO public.transactions (profile_id, title, subtitle, amount, category, status, reference, provider, vendor_reference)
    VALUES (
        v_uid,
        p_service_name,
        p_bill_details,
        -p_amount,
        CASE WHEN p_category IN ('transfers', 'bills', 'wallet') THEN p_category ELSE 'bills' END,
        p_status,
        p_reference,
        p_gateway,
        p_vendor_reference
    )
    RETURNING id INTO v_tx_id;

    IF v_cashback_used > 0 THEN
        INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
        VALUES (v_uid, v_tx_id, 0, -v_cashback_used, 'spend_cashback', 'Applied cashback on ' || p_service_name);
    END IF;

    IF p_status = 'success' AND p_service_type IS NOT NULL THEN
        v_gateway_norm := lower(COALESCE(p_gateway, 'clubkonnect'));
        v_service_norm := lower(COALESCE(p_provider_name, '*'));
        v_pkg_norm := COALESCE(NULLIF(trim(p_package_code), ''), '*');

        -- Match most specific active cashback rule from package_pricing_rules
        SELECT r.cashback_amount
        INTO v_rule_cashback
        FROM public.package_pricing_rules r
        WHERE r.is_active = true
          AND lower(r.service_type) = lower(p_service_type)
          AND (lower(r.provider_code) = v_gateway_norm OR r.provider_code = '*')
          AND (lower(r.service_id) = v_service_norm OR r.service_id = '*')
          AND (r.package_code = v_pkg_norm OR r.package_code = '*')
        ORDER BY
            (CASE WHEN lower(r.provider_code) = v_gateway_norm THEN 4 ELSE 0 END) +
            (CASE WHEN lower(r.service_id) = v_service_norm THEN 2 ELSE 0 END) +
            (CASE WHEN r.package_code = v_pkg_norm AND r.package_code <> '*' THEN 1 ELSE 0 END) DESC
        LIMIT 1;

        v_earned_cashback := GREATEST(COALESCE(v_rule_cashback, 0.00), 0.00);

        IF v_earned_cashback > 0 THEN
            UPDATE public.profiles
            SET cashback_balance = cashback_balance + v_earned_cashback,
                updated_at = NOW()
            WHERE id = v_uid;

            INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
            VALUES (v_uid, v_tx_id, 0, v_earned_cashback, 'earn_cashback', 'Cashback earned on ' || p_service_name);
        END IF;
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'transaction_id', v_tx_id,
        'cashback_earned', v_earned_cashback
    );
END;
$function$;

-- 6. Rename LensPoints wording inside redeem_loyalty_points ledger messages
CREATE OR REPLACE FUNCTION public.redeem_loyalty_points(p_points integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
    v_uid UUID := auth.uid();
    v_current_points INTEGER;
    v_cash NUMERIC(15, 2);
BEGIN
    IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
    IF p_points IS NULL OR p_points <= 0 THEN
        RETURN jsonb_build_object('success', false, 'message', 'Amount must be positive.');
    END IF;
    SELECT loyalty_points INTO v_current_points FROM public.profiles WHERE id = v_uid FOR UPDATE;
    IF v_current_points IS NULL OR v_current_points < p_points THEN
        RETURN jsonb_build_object('success', false, 'message', 'Insufficient cashback balance.');
    END IF;
    v_cash := p_points::numeric(15, 2);
    UPDATE public.profiles
    SET loyalty_points = loyalty_points - p_points,
        wallet_balance = wallet_balance + v_cash,
        updated_at = NOW()
    WHERE id = v_uid;
    INSERT INTO public.transactions (profile_id, title, subtitle, amount, category, status, reference, provider)
    VALUES (
        v_uid,
        'Cashback Redemption',
        'Converted ₦' || v_cash::text || ' Cashback to Wallet',
        v_cash,
        'wallet',
        'success',
        'REDEEM-' || floor(extract(epoch from now()))::bigint || '-' || floor(random() * 8999 + 1000)::text,
        'System'
    );
    INSERT INTO public.loyalty_ledgers (profile_id, points_change, cashback_change, type, description)
    VALUES (v_uid, -p_points, 0, 'redeem_points', 'Redeemed ₦' || v_cash::text || ' Cashback');
    RETURN jsonb_build_object('success', true, 'redeemed_amount', v_cash);
END;
$function$;
