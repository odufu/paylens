-- Fix unfulfilled budget transaction status/category and populate proper
-- double-entry-style settlement_ledger records across all financial RPCs.

-- 1. Expand transactions category/status CHECK constraints
ALTER TABLE public.transactions
  DROP CONSTRAINT IF EXISTS transactions_category_check;
ALTER TABLE public.transactions
  ADD CONSTRAINT transactions_category_check
  CHECK (category = ANY (ARRAY['transfers'::text, 'bills'::text, 'wallet'::text, 'budget'::text]));

ALTER TABLE public.transactions
  DROP CONSTRAINT IF EXISTS transactions_status_check;
ALTER TABLE public.transactions
  ADD CONSTRAINT transactions_status_check
  CHECK (status = ANY (ARRAY['success'::text, 'pending'::text, 'failed'::text, 'locked'::text, 'cancelled'::text]));

-- 2. Add structured accounting columns to settlement_ledger (additive & idempotent)
ALTER TABLE public.settlement_ledger
  ADD COLUMN IF NOT EXISTS entry_type text NOT NULL DEFAULT 'bill_sale';

ALTER TABLE public.settlement_ledger
  DROP CONSTRAINT IF EXISTS settlement_ledger_entry_type_check;
ALTER TABLE public.settlement_ledger
  ADD CONSTRAINT settlement_ledger_entry_type_check
  CHECK (entry_type = ANY (ARRAY[
    'deposit'::text,
    'bill_sale'::text,
    'p2p_fee'::text,
    'budget_unlock_fee'::text,
    'refund_reversal'::text,
    'cashback_award'::text,
    'admin_adjustment'::text
  ]));

ALTER TABLE public.settlement_ledger
  ADD COLUMN IF NOT EXISTS provider_code text,
  ADD COLUMN IF NOT EXISTS markup_amount numeric(15,2) NOT NULL DEFAULT 0.00,
  ADD COLUMN IF NOT EXISTS cashback_cost numeric(15,2) NOT NULL DEFAULT 0.00,
  ADD COLUMN IF NOT EXISTS gateway_fee numeric(15,2) NOT NULL DEFAULT 0.00,
  ADD COLUMN IF NOT EXISTS notes text;

CREATE UNIQUE INDEX IF NOT EXISTS idx_settlement_ledger_tx_entry_type
  ON public.settlement_ledger (transaction_id, entry_type);

-- 3. Allow admins and accountants to inspect all locked budgets for liability reconciliation
DROP POLICY IF EXISTS "Staff can view all budgets" ON public.budgets;
CREATE POLICY "Staff can view all budgets"
  ON public.budgets
  FOR SELECT
  TO authenticated
  USING (
    public.is_admin((SELECT auth.uid()))
    OR public.is_accountant((SELECT auth.uid()))
  );

-- 4. create_locked_budget: record escrow hold as category='budget', status='locked'
CREATE OR REPLACE FUNCTION public.create_locked_budget(
  p_title text,
  p_amount numeric,
  p_service_type text,
  p_provider_name text DEFAULT NULL::text,
  p_target text DEFAULT NULL::text,
  p_variation_code text DEFAULT NULL::text,
  p_is_automatic boolean DEFAULT false,
  p_frequency text DEFAULT 'one_time'::text,
  p_next_run_date timestamp with time zone DEFAULT NULL::timestamp with time zone,
  p_subscription_cost numeric DEFAULT NULL::numeric
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_balance numeric(15,2);
  v_budget_id uuid;
  v_amount numeric(15,2);
  v_clean_title text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
  IF p_amount IS NULL OR p_amount = 'NaN'::numeric OR p_amount <= 0 OR p_amount > 50000000 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid budget amount.');
  END IF;
  v_amount := round(p_amount, 2);
  v_clean_title := left(btrim(COALESCE(p_title, 'Locked Budget')), 120);

  SELECT wallet_balance INTO v_balance FROM public.profiles WHERE id = v_uid FOR UPDATE;
  IF v_balance IS NULL OR v_balance < v_amount THEN
    RETURN jsonb_build_object('success', false, 'message', 'Insufficient wallet balance.');
  END IF;

  UPDATE public.profiles
  SET wallet_balance = wallet_balance - v_amount,
      updated_at = NOW()
  WHERE id = v_uid;

  INSERT INTO public.budgets (
    profile_id, title, amount, service_type, provider_name, target,
    variation_code, is_automatic, frequency, next_run_date, status, subscription_cost
  )
  VALUES (
    v_uid, v_clean_title, v_amount, p_service_type, p_provider_name, p_target,
    p_variation_code, COALESCE(p_is_automatic, false),
    COALESCE(NULLIF(p_frequency, ''), 'one_time'),
    p_next_run_date, 'active', p_subscription_cost
  )
  RETURNING id INTO v_budget_id;

  -- Escrow hold: NOT a completed purchase/outflow — mark category='budget', status='locked'
  INSERT INTO public.transactions (
    profile_id, title, subtitle, amount, category, status, reference, provider, vendor_reference
  )
  VALUES (
    v_uid,
    'Budget Locked: ' || v_clean_title,
    'Escrow hold reserved for ' || COALESCE(p_service_type, 'Service') || ' (awaiting execution)',
    -v_amount,
    'budget',
    'locked',
    'BGT-LOCK-' || floor(extract(epoch from now()))::bigint || '-' || floor(random() * 8999 + 1000)::text,
    'System',
    v_budget_id::text
  );

  RETURN jsonb_build_object('success', true, 'budget_id', v_budget_id);
END;
$function$;

-- 5. cancel_locked_budget: cancel original lock row & record unlock fee profit in settlement_ledger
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
  v_rfd_tx_id UUID;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
  SELECT * INTO v_budget FROM public.budgets WHERE id = p_budget_id AND profile_id = v_uid FOR UPDATE;
  IF NOT FOUND OR v_budget.status <> 'active' THEN
    RETURN jsonb_build_object('success', false, 'message', 'Active budget not found.');
  END IF;

  SELECT COALESCE(budget_unlock_fee_pct, 0.00) INTO v_fee_pct FROM public.fees_config WHERE id = 'main' LIMIT 1;
  v_fee_pct := LEAST(GREATEST(COALESCE(v_fee_pct, 0.00), 0.00), 50.00);
  v_fee_amount := ROUND(v_budget.amount * v_fee_pct / 100.0, 2);
  v_refund := GREATEST(v_budget.amount - v_fee_amount, 0.00);

  UPDATE public.budgets SET status = 'cancelled' WHERE id = p_budget_id;
  UPDATE public.profiles SET wallet_balance = wallet_balance + v_refund, updated_at = NOW() WHERE id = v_uid;

  UPDATE public.transactions
  SET status = 'cancelled',
      subtitle = COALESCE(subtitle, '') || ' (Unlocked by user)'
  WHERE profile_id = v_uid
    AND category = 'budget'
    AND status = 'locked'
    AND vendor_reference = p_budget_id::text;

  INSERT INTO public.transactions (
    profile_id, title, subtitle, amount, category, status, reference, provider, vendor_reference
  )
  VALUES (
    v_uid,
    'Budget Unlocked: ' || v_budget.title,
    CASE
      WHEN v_fee_amount > 0 THEN 'Refunded ₦' || to_char(v_refund, 'FM999,999,990.00') || ' (' || v_fee_pct::text || '% unlock fee: ₦' || to_char(v_fee_amount, 'FM999,999,990.00') || ')'
      ELSE 'Released locked budget reserve back to wallet'
    END,
    v_refund,
    'budget',
    'success',
    'BGT-RFD-' || floor(extract(epoch from now()))::bigint || '-' || floor(random() * 8999 + 1000)::text,
    'System',
    p_budget_id::text
  )
  RETURNING id INTO v_rfd_tx_id;

  IF v_fee_amount > 0 THEN
    INSERT INTO public.settlement_ledger (
      transaction_id, user_id, entry_type, provider_code,
      intake_amount, expected_paystack_settlement, vtpass_cost,
      markup_amount, cashback_cost, gateway_fee, net_profit,
      reconciliation_status, notes
    )
    VALUES (
      v_rfd_tx_id, v_uid, 'budget_unlock_fee', 'system',
      v_budget.amount, v_budget.amount, v_refund,
      v_fee_amount, 0.00, 0.00, v_fee_amount,
      'matched', 'Early budget unlock fee (' || v_fee_pct::text || '%)'
    )
    ON CONFLICT (transaction_id, entry_type) DO NOTHING;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'refunded_amount', v_refund,
    'fee_amount', v_fee_amount,
    'fee_pct', v_fee_pct
  );
END;
$function$;

-- 6. complete_locked_budget: mark lock row fulfilled
CREATE OR REPLACE FUNCTION public.complete_locked_budget(p_budget_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
  UPDATE public.budgets SET status = 'completed'
  WHERE id = p_budget_id AND profile_id = v_uid AND status = 'active';
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Active budget not found.');
  END IF;

  UPDATE public.transactions
  SET status = 'success',
      subtitle = COALESCE(subtitle, '') || ' (Fulfilled)'
  WHERE profile_id = v_uid
    AND category = 'budget'
    AND status = 'locked'
    AND vendor_reference = p_budget_id::text;

  RETURN jsonb_build_object('success', true);
END;
$function$;

-- 7. deduct_locked_budget: mark lock row fulfilled when depleted
CREATE OR REPLACE FUNCTION public.deduct_locked_budget(p_budget_id uuid, p_amount numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_budget record;
  v_new_amount numeric(15,2);
  v_new_status text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
  IF p_amount IS NULL OR p_amount = 'NaN'::numeric OR p_amount <= 0 OR p_amount > 50000000 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid budget deduction amount.');
  END IF;
  SELECT * INTO v_budget FROM public.budgets WHERE id = p_budget_id AND profile_id = v_uid AND status = 'active' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('success', false, 'message', 'Active budget not found.'); END IF;
  IF v_budget.amount < round(p_amount, 2) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Insufficient locked budget balance.');
  END IF;

  v_new_amount := GREATEST(v_budget.amount - round(p_amount, 2), 0.00);
  v_new_status := CASE WHEN v_new_amount <= 0.00 THEN 'completed' ELSE 'active' END;
  UPDATE public.budgets SET amount = v_new_amount, status = v_new_status WHERE id = p_budget_id;

  IF v_new_status = 'completed' THEN
    UPDATE public.transactions
    SET status = 'success',
        subtitle = COALESCE(subtitle, '') || ' (Fulfilled)'
    WHERE profile_id = v_uid
      AND category = 'budget'
      AND status = 'locked'
      AND vendor_reference = p_budget_id::text;
  END IF;

  RETURN jsonb_build_object('success', true, 'remaining_amount', v_new_amount, 'status', v_new_status);
END;
$function$;

-- 8. credit_user_wallet: log deposit liability & estimated Paystack fee to settlement_ledger
CREATE OR REPLACE FUNCTION public.credit_user_wallet(
  target_user_id uuid,
  amount_to_credit numeric,
  tx_reference text,
  p_sender_name text DEFAULT NULL::text,
  p_sender_bank text DEFAULT NULL::text,
  p_provider text DEFAULT 'Paystack'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_profile record;
  v_new_balance numeric(15,2);
  v_match_score numeric(4,2) := NULL;
  v_min_score numeric(4,2) := 0.50;
  v_is_third_party boolean := false;
  v_email_local text;
  v_email_mismatch boolean := false;
  v_kyc_name text;
  v_tx_id uuid;
  v_est_fee numeric(15,2) := 0.00;
BEGIN
  IF amount_to_credit IS NULL OR amount_to_credit = 'NaN'::numeric OR amount_to_credit <= 0 THEN
    RAISE EXCEPTION 'Amount to credit must be greater than zero.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.transactions WHERE reference = tx_reference) THEN
    SELECT wallet_balance INTO v_new_balance FROM public.profiles WHERE id = target_user_id;
    RETURN jsonb_build_object('success', true, 'duplicate', true, 'balance', v_new_balance);
  END IF;
  SELECT * INTO v_profile FROM public.profiles WHERE id = target_user_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'User profile not found.'; END IF;

  SELECT COALESCE(min_name_match_score, 0.50) INTO v_min_score FROM public.risk_config WHERE id = 'main';
  v_kyc_name := COALESCE(NULLIF(TRIM(v_profile.kyc_verified_name), ''), v_profile.full_name);
  IF p_sender_name IS NOT NULL AND trim(p_sender_name) <> '' THEN
    v_match_score := public.compute_name_match_score(p_sender_name, v_kyc_name);
    v_is_third_party := COALESCE(v_match_score, 0) < v_min_score;
  END IF;
  IF v_profile.email IS NOT NULL AND v_profile.email NOT LIKE '%@users.paylenze.com' AND v_profile.email NOT LIKE '%@users.paylenses.com' THEN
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

  INSERT INTO public.deposit_signals (profile_id, reference, amount, sender_name, sender_bank, provider, name_match_score, is_third_party, email_name_mismatch)
  VALUES (target_user_id, tx_reference, amount_to_credit, p_sender_name, p_sender_bank, p_provider, v_match_score, v_is_third_party, v_email_mismatch)
  ON CONFLICT (reference) DO NOTHING;

  IF v_is_third_party THEN
    INSERT INTO public.risk_events (profile_id, rule_code, severity, decision, details)
    VALUES (
      target_user_id,
      CASE WHEN v_email_mismatch THEN 'THIRD_PARTY_INFLOW_EMAIL_MISMATCH' ELSE 'THIRD_PARTY_INFLOW' END,
      CASE WHEN v_email_mismatch THEN 'high' ELSE 'low' END,
      'allow',
      jsonb_build_object('reference', tx_reference, 'amount', amount_to_credit, 'sender_name', p_sender_name, 'kyc_name', v_kyc_name, 'name_match_score', v_match_score, 'email_name_mismatch', v_email_mismatch)
    );
  END IF;

  INSERT INTO public.transactions (profile_id, title, subtitle, amount, category, status, reference, provider)
  VALUES (target_user_id, 'Wallet Funding', COALESCE(p_provider, 'Paystack') || ' deposit (' || tx_reference || ')', amount_to_credit, 'wallet', 'success', tx_reference, COALESCE(p_provider, 'Paystack'))
  RETURNING id INTO v_tx_id;

  -- Paystack NG standard fee estimate: 1.5% (+ ₦100 if >= ₦2,500), capped at ₦2,000.00
  v_est_fee := LEAST(
    ROUND(amount_to_credit * 0.015, 2) + CASE WHEN amount_to_credit >= 2500 THEN 100.00 ELSE 0.00 END,
    2000.00
  );

  INSERT INTO public.settlement_ledger (
    transaction_id, user_id, entry_type, provider_code,
    intake_amount, expected_paystack_settlement, vtpass_cost,
    markup_amount, cashback_cost, gateway_fee, net_profit,
    reconciliation_status, notes
  )
  VALUES (
    v_tx_id, target_user_id, 'deposit', lower(COALESCE(p_provider, 'paystack')),
    amount_to_credit, GREATEST(amount_to_credit - v_est_fee, 0.00), NULL,
    0.00, 0.00, v_est_fee, 0.00,
    'pending', 'Customer deposit (wallet liability; est. Paystack fee tracked)'
  )
  ON CONFLICT (transaction_id, entry_type) DO NOTHING;

  RETURN jsonb_build_object(
    'success', true,
    'duplicate', false,
    'previous_balance', v_profile.wallet_balance,
    'new_balance', v_new_balance,
    'is_third_party', v_is_third_party,
    'name_match_score', v_match_score
  );
END;
$function$;

-- 9. debit_wallet_for_bill: populate settlement_ledger & mark fulfilled budget lock row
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
  p_package_code text DEFAULT NULL::text,
  p_budget_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_profile record;
  v_budget record;
  v_amount numeric(15,2);
  v_base_cost numeric(15,2);
  v_markup numeric(15,2);
  v_cashback_req numeric(15,2) := 0;
  v_cashback_used numeric(15,2) := 0;
  v_wallet_debit numeric(15,2);
  v_tx_id uuid;
  v_earned_cashback numeric(15,2) := 0;
  v_gateway_norm text;
  v_service_norm text;
  v_pkg_norm text;
  v_rule_cashback numeric(15,2);
  v_new_budget_amt numeric(15,2);
  v_cost_note text := NULL;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
  IF p_amount IS NULL OR p_amount = 'NaN'::numeric OR p_amount <= 0 OR p_amount > 50000000 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid amount.');
  END IF;
  IF p_cashback_applied IS NOT NULL AND (p_cashback_applied = 'NaN'::numeric OR p_cashback_applied < 0) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid cashback amount.');
  END IF;
  IF p_status NOT IN ('success', 'pending') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid status.');
  END IF;
  IF p_reference IS NULL OR btrim(p_reference) = '' THEN
    RETURN jsonb_build_object('success', false, 'message', 'Transaction reference is required.');
  END IF;
  IF EXISTS (SELECT 1 FROM public.transactions WHERE reference = p_reference) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Duplicate transaction reference.');
  END IF;

  v_amount := round(p_amount, 2);
  IF p_base_amount IS NOT NULL AND p_base_amount <> 'NaN'::numeric AND p_base_amount >= 0 THEN
    v_base_cost := round(p_base_amount, 2);
  ELSE
    v_base_cost := v_amount;
    v_cost_note := 'Base cost not supplied; defaulted to intake';
  END IF;
  v_markup := round(v_amount - v_base_cost, 2);
  v_cashback_req := round(COALESCE(p_cashback_applied, 0), 2);

  SELECT * INTO v_profile FROM public.profiles WHERE id = v_uid FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('success', false, 'message', 'Profile not found.'); END IF;
  IF v_profile.account_status IN ('frozen', 'restricted', 'under_review') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Account is restricted for security review.');
  END IF;

  IF p_is_budget_execution THEN
    IF p_budget_id IS NULL THEN
      RETURN jsonb_build_object('success', false, 'message', 'Valid active budget ID is required for budget execution.');
    END IF;
    SELECT * INTO v_budget FROM public.budgets WHERE id = p_budget_id AND profile_id = v_uid AND status = 'active' FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('success', false, 'message', 'Active budget not found.'); END IF;
    IF v_budget.amount < v_amount THEN
      RETURN jsonb_build_object('success', false, 'message', 'Insufficient locked budget balance.');
    END IF;
    v_new_budget_amt := GREATEST(v_budget.amount - v_amount, 0.00);
    UPDATE public.budgets
    SET amount = v_new_budget_amt,
        status = CASE WHEN v_new_budget_amt <= 0.00 THEN 'completed' ELSE 'active' END
    WHERE id = p_budget_id;

    IF v_new_budget_amt <= 0.00 THEN
      UPDATE public.transactions
      SET status = 'success',
          subtitle = COALESCE(subtitle, '') || ' (Fulfilled)'
      WHERE profile_id = v_uid
        AND category = 'budget'
        AND status = 'locked'
        AND vendor_reference = p_budget_id::text;
    END IF;
  ELSE
    v_cashback_used := LEAST(v_cashback_req, v_profile.cashback_balance, v_amount);
    v_wallet_debit := v_amount - v_cashback_used;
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
    -v_amount,
    CASE WHEN p_category IN ('transfers', 'bills', 'wallet', 'budget') THEN p_category ELSE 'bills' END,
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

  IF p_status = 'success' AND p_service_type IS NOT NULL AND v_amount >= 1.00 THEN
    v_gateway_norm := lower(COALESCE(p_gateway, 'clubkonnect'));
    v_service_norm := lower(COALESCE(p_provider_name, '*'));
    v_pkg_norm := COALESCE(NULLIF(trim(p_package_code), ''), '*');
    SELECT r.cashback_amount INTO v_rule_cashback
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
    v_earned_cashback := LEAST(GREATEST(COALESCE(v_rule_cashback, 0.00), 0.00), v_amount);
    IF v_earned_cashback > 0 THEN
      UPDATE public.profiles SET cashback_balance = cashback_balance + v_earned_cashback, updated_at = NOW() WHERE id = v_uid;
      INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
      VALUES (v_uid, v_tx_id, 0, v_earned_cashback, 'earn_cashback', 'Cashback earned on ' || p_service_name);
    END IF;
  END IF;

  -- Record bill sale accounting entry (gross profit = markup - cashback awarded)
  INSERT INTO public.settlement_ledger (
    transaction_id, user_id, entry_type, provider_code,
    intake_amount, expected_paystack_settlement, vtpass_cost,
    markup_amount, cashback_cost, gateway_fee, net_profit,
    reconciliation_status, notes
  )
  VALUES (
    v_tx_id, v_uid, 'bill_sale', lower(COALESCE(p_gateway, 'clubkonnect')),
    v_amount, v_amount, v_base_cost,
    v_markup, v_earned_cashback, 0.00, round(v_markup - v_earned_cashback, 2),
    CASE WHEN p_status = 'success' THEN 'matched' ELSE 'pending' END,
    v_cost_note
  )
  ON CONFLICT (transaction_id, entry_type) DO NOTHING;

  RETURN jsonb_build_object(
    'success', true,
    'transaction_id', v_tx_id,
    'cashback_earned', v_earned_cashback
  );
END;
$function$;

-- 10. process_wallet_refund: reverse settlement profit & append refund_reversal row
CREATE OR REPLACE FUNCTION public.process_wallet_refund(
  p_transaction_id uuid,
  p_user_id uuid,
  p_amount numeric,
  p_admin_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_current_balance numeric(15,2);
  v_new_balance numeric(15,2);
  v_tx record;
  v_amount numeric(15,2);
  v_refund_tx_id uuid;
  v_orig_profit numeric(15,2) := 0.00;
BEGIN
  IF v_uid IS NULL AND current_user <> 'service_role' THEN RAISE EXCEPTION 'Unauthorized: Authentication required.'; END IF;
  IF v_uid IS NOT NULL AND (v_uid <> p_admin_id OR NOT public.is_admin(v_uid)) THEN
    RAISE EXCEPTION 'Unauthorized: Only platform administrators can issue refunds.';
  END IF;
  IF NOT public.is_admin(p_admin_id) THEN RAISE EXCEPTION 'Unauthorized: Only platform administrators can issue refunds.'; END IF;
  IF p_amount IS NULL OR p_amount = 'NaN'::numeric OR p_amount <= 0 OR p_amount > 50000000 THEN RAISE EXCEPTION 'Invalid refund amount.'; END IF;
  v_amount := round(p_amount, 2);

  SELECT * INTO v_tx FROM public.transactions WHERE id = p_transaction_id AND profile_id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Transaction not found for target user.'; END IF;
  IF v_tx.category = 'budget' THEN
    RAISE EXCEPTION 'Locked budget entries cannot be refunded here; user must unlock the budget.';
  END IF;
  IF v_tx.status = 'failed' OR COALESCE(v_tx.subtitle, '') ILIKE '%(Refunded%'
     OR EXISTS (SELECT 1 FROM public.transactions WHERE reference LIKE 'REFUND-%' AND vendor_reference = v_tx.reference) THEN
    RAISE EXCEPTION 'This transaction has already been refunded or marked failed.';
  END IF;
  IF v_tx.amount >= 0 THEN RAISE EXCEPTION 'Only debit transactions can be refunded.'; END IF;
  IF v_amount > abs(v_tx.amount) THEN RAISE EXCEPTION 'Refund amount cannot exceed original transaction debit.'; END IF;

  SELECT wallet_balance INTO v_current_balance FROM public.profiles WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'User profile not found.'; END IF;
  v_new_balance := v_current_balance + v_amount;

  UPDATE public.profiles SET wallet_balance = v_new_balance, updated_at = NOW() WHERE id = p_user_id;
  UPDATE public.transactions
  SET status = 'failed',
      subtitle = COALESCE(subtitle, '') || ' (Refunded ₦' || v_amount::text || ')'
  WHERE id = p_transaction_id;

  INSERT INTO public.transactions (profile_id, title, subtitle, amount, category, status, reference, provider, vendor_reference)
  VALUES (
    p_user_id,
    'Refund: ' || COALESCE(v_tx.title, 'Transaction'),
    'Admin-issued refund for transaction ' || v_tx.reference,
    v_amount, 'wallet', 'success',
    'REFUND-' || extract(epoch from now())::bigint || '-' || floor(random() * 8999 + 1000)::text,
    'SystemAdmin', v_tx.reference
  )
  RETURNING id INTO v_refund_tx_id;

  SELECT COALESCE(net_profit, 0.00) INTO v_orig_profit
  FROM public.settlement_ledger
  WHERE transaction_id = p_transaction_id AND entry_type = 'bill_sale'
  LIMIT 1;

  UPDATE public.settlement_ledger
  SET net_profit = 0.00,
      reconciliation_status = 'matched',
      notes = COALESCE(notes || '; ', '') || 'Reversed by admin refund'
  WHERE transaction_id = p_transaction_id;

  INSERT INTO public.settlement_ledger (
    transaction_id, user_id, entry_type, provider_code,
    intake_amount, expected_paystack_settlement, vtpass_cost,
    markup_amount, cashback_cost, gateway_fee, net_profit,
    reconciliation_status, notes
  )
  VALUES (
    v_refund_tx_id, p_user_id, 'refund_reversal', 'system',
    0.00, 0.00, -v_amount,
    0.00, 0.00, 0.00, 0.00,
    'matched', 'Refund reversal for ' || v_tx.reference || ' (reversed profit: ₦' || COALESCE(v_orig_profit, 0.00)::text || ')'
  )
  ON CONFLICT (transaction_id, entry_type) DO NOTHING;

  RETURN jsonb_build_object('success', true, 'previous_balance', v_current_balance, 'new_balance', v_new_balance);
END;
$function$;

-- 11. process_admin_wallet_credit: record admin_adjustment row in settlement_ledger
CREATE OR REPLACE FUNCTION public.process_admin_wallet_credit(
  p_user_id uuid,
  p_amount numeric,
  p_admin_id uuid,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_current_balance numeric(15,2);
  v_new_balance numeric(15,2);
  v_amount numeric(15,2);
  v_tx_id uuid;
  v_reason text;
BEGIN
  IF v_uid IS NULL AND current_user <> 'service_role' THEN RAISE EXCEPTION 'Unauthorized: Authentication required.'; END IF;
  IF v_uid IS NOT NULL AND (v_uid <> p_admin_id OR NOT public.is_admin(v_uid)) THEN
    RAISE EXCEPTION 'Unauthorized: Only platform administrators can adjust user balances.';
  END IF;
  IF NOT public.is_admin(p_admin_id) THEN RAISE EXCEPTION 'Unauthorized: Only platform administrators can adjust user balances.'; END IF;
  IF p_amount IS NULL OR p_amount = 'NaN'::numeric OR p_amount = 0 OR abs(p_amount) > 50000000 THEN RAISE EXCEPTION 'Invalid adjustment amount.'; END IF;
  v_amount := round(p_amount, 2);
  v_reason := COALESCE(NULLIF(left(btrim(COALESCE(p_reason, '')), 140), ''), 'Manual wallet balance adjustment by administrator');

  SELECT wallet_balance INTO v_current_balance FROM public.profiles WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Target user profile not found.'; END IF;
  v_new_balance := v_current_balance + v_amount;
  IF v_new_balance < 0 THEN RAISE EXCEPTION 'Insufficient balance.'; END IF;
  UPDATE public.profiles SET wallet_balance = v_new_balance, updated_at = NOW() WHERE id = p_user_id;

  INSERT INTO public.transactions (profile_id, title, subtitle, amount, category, status, reference, provider)
  VALUES (
    p_user_id,
    CASE WHEN v_amount >= 0 THEN 'Admin Credit' ELSE 'Admin Debit' END,
    v_reason, v_amount, 'wallet', 'success',
    'ADM-ADJ-' || extract(epoch from now())::bigint || '-' || floor(random() * 8999 + 1000)::text,
    'SystemAdmin'
  )
  RETURNING id INTO v_tx_id;

  INSERT INTO public.settlement_ledger (
    transaction_id, user_id, entry_type, provider_code,
    intake_amount, expected_paystack_settlement, vtpass_cost,
    markup_amount, cashback_cost, gateway_fee, net_profit,
    reconciliation_status, notes
  )
  VALUES (
    v_tx_id, p_user_id, 'admin_adjustment', 'system',
    v_amount, 0.00, NULL,
    0.00, 0.00, 0.00, 0.00,
    'matched', v_reason
  )
  ON CONFLICT (transaction_id, entry_type) DO NOTHING;

  RETURN jsonb_build_object('success', true, 'previous_balance', v_current_balance, 'new_balance', v_new_balance);
END;
$function$;

-- 12. transfer_wallet_by_phone: populate entry_type='p2p_fee' when fee > 0
CREATE OR REPLACE FUNCTION public.transfer_wallet_by_phone(
  p_recipient_phone text,
  p_amount numeric,
  p_narrative text DEFAULT NULL::text,
  p_device_hash text DEFAULT NULL::text,
  p_idempotency_key text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid(); v_amount numeric(15,2); v_fee_mode text := 'flat'; v_fee_val numeric(10,4) := 0;
  v_fee numeric(15,2) := 0; v_total_debit numeric(15,2); v_norm_phone text; v_local_phone text;
  v_recipient_id uuid; v_first_lock uuid; v_second_lock uuid; v_sender public.profiles%ROWTYPE;
  v_recipient public.profiles%ROWTYPE; v_idem text; v_existing_tx record; v_risk jsonb;
  v_decision text; v_ref text; v_note text; v_sender_wallet_id text; v_recipient_wallet_id text;
  v_initials text; v_sender_tx_subtitle text; v_recipient_tx_subtitle text; v_sender_tx_id uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
  IF p_amount IS NULL OR p_amount = 'NaN'::numeric OR p_amount <= 0 THEN RETURN jsonb_build_object('success', false, 'message', 'Enter a valid transfer amount.'); END IF;
  v_amount := round(p_amount, 2);
  IF v_amount < 10 THEN RETURN jsonb_build_object('success', false, 'message', 'Minimum wallet transfer amount is ₦10.00.'); END IF;
  IF v_amount > 5000000 THEN RETURN jsonb_build_object('success', false, 'message', 'Maximum single wallet transfer is ₦5,000,000.00.'); END IF;
  v_idem := NULLIF(btrim(COALESCE(p_idempotency_key, '')), '');
  IF v_idem IS NOT NULL THEN
    v_idem := 'W2W-' || left(regexp_replace(v_idem, '[^A-Za-z0-9_-]', '', 'g'), 48);
    SELECT reference, amount INTO v_existing_tx FROM public.transactions WHERE profile_id = v_uid AND vendor_reference = v_idem AND category = 'transfers' LIMIT 1;
    IF FOUND THEN
      SELECT wallet_balance INTO v_sender.wallet_balance FROM public.profiles WHERE id = v_uid;
      RETURN jsonb_build_object('success', true, 'duplicate', true, 'reference', regexp_replace(v_existing_tx.reference, '-OUT$', ''), 'amount', v_amount, 'total_debited', abs(v_existing_tx.amount), 'new_balance', v_sender.wallet_balance);
    END IF;
  END IF;
  SELECT COALESCE(p2p_transfer_fee_mode, 'flat'), COALESCE(p2p_transfer_fee_value, 0) INTO v_fee_mode, v_fee_val FROM public.fees_config WHERE id = 'main' LIMIT 1;
  v_fee := CASE WHEN v_fee_mode = 'percent' THEN round(v_amount * LEAST(GREATEST(COALESCE(v_fee_val, 0), 0), 50) / 100.0, 2)
    WHEN v_fee_mode = 'flat' THEN round(LEAST(GREATEST(COALESCE(v_fee_val, 0), 0), 50000), 2) ELSE 0.00 END;
  v_total_debit := v_amount + v_fee;
  v_norm_phone := public.normalize_wallet_phone(p_recipient_phone);
  IF length(regexp_replace(v_norm_phone, '\D', '', 'g')) < 10 THEN RETURN jsonb_build_object('success', false, 'message', 'Enter a valid recipient Wallet ID (phone number).'); END IF;
  v_local_phone := CASE WHEN v_norm_phone ~ '^\+234\d{10}$' THEN '0' || substr(v_norm_phone, 5) ELSE NULL END;
  SELECT id INTO v_recipient_id FROM public.profiles WHERE phone = v_norm_phone OR (v_local_phone IS NOT NULL AND phone = v_local_phone) LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('success', false, 'message', 'Recipient wallet not found for that phone number.'); END IF;
  IF v_recipient_id = v_uid THEN RETURN jsonb_build_object('success', false, 'message', 'You cannot transfer funds to your own wallet.'); END IF;
  IF v_uid::text < v_recipient_id::text THEN v_first_lock := v_uid; v_second_lock := v_recipient_id; ELSE v_first_lock := v_recipient_id; v_second_lock := v_uid; END IF;
  PERFORM 1 FROM public.profiles WHERE id = v_first_lock FOR UPDATE;
  PERFORM 1 FROM public.profiles WHERE id = v_second_lock FOR UPDATE;
  SELECT * INTO v_sender FROM public.profiles WHERE id = v_uid;
  SELECT * INTO v_recipient FROM public.profiles WHERE id = v_recipient_id;
  IF v_sender.id IS NULL OR v_recipient.id IS NULL THEN RETURN jsonb_build_object('success', false, 'message', 'Account not found.'); END IF;
  IF COALESCE(v_recipient.account_status, 'active') IN ('frozen', 'restricted') THEN RETURN jsonb_build_object('success', false, 'message', 'Recipient wallet cannot receive transfers right now.'); END IF;
  IF v_sender.wallet_balance < v_total_debit THEN
    RETURN jsonb_build_object('success', false, 'message', 'Insufficient balance. Needed: ₦' || to_char(v_total_debit, 'FM999,999,990.00') || CASE WHEN v_fee > 0 THEN ' (includes ₦' || to_char(v_fee, 'FM999,999,990.00') || ' fee).' ELSE '.' END);
  END IF;
  v_recipient_wallet_id := public.format_wallet_id_local(public.normalize_wallet_phone(v_recipient.phone));
  v_sender_wallet_id := public.format_wallet_id_local(public.normalize_wallet_phone(v_sender.phone));
  v_risk := public.evaluate_outbound_risk(v_uid, v_total_debit, v_recipient_wallet_id, p_device_hash);
  v_decision := COALESCE(v_risk->>'decision', 'allow');
  IF v_decision IN ('hold', 'block') THEN
    RETURN jsonb_build_object('success', false, 'decision', v_decision, 'reasons', v_risk->'reasons', 'risk_score', v_risk->'risk_score',
      'message', CASE WHEN v_decision = 'hold' THEN 'Transfer temporarily held for security review.' ELSE 'Transfer blocked by security policy or account tier limit.' END);
  END IF;
  v_ref := 'PL-W2W-' || floor(extract(epoch from now()))::bigint || '-' || floor(random() * 8999 + 1000)::text;
  v_note := NULLIF(left(btrim(COALESCE(p_narrative, '')), 80), '');
  v_sender_tx_subtitle := v_recipient_wallet_id || CASE WHEN v_fee > 0 THEN ' • Fee: ₦' || to_char(v_fee, 'FM999,999,990.00') ELSE '' END || CASE WHEN v_note IS NOT NULL THEN ' • ' || v_note ELSE ' • Wallet Transfer' END;
  v_recipient_tx_subtitle := v_sender_wallet_id || CASE WHEN v_note IS NOT NULL THEN ' • ' || v_note ELSE ' • Wallet Transfer' END;
  UPDATE public.profiles SET wallet_balance = wallet_balance - v_total_debit, last_payout_at = NOW(), updated_at = NOW() WHERE id = v_uid;
  UPDATE public.profiles SET wallet_balance = wallet_balance + v_amount, last_deposit_at = NOW(), updated_at = NOW() WHERE id = v_recipient_id;
  INSERT INTO public.transactions (profile_id, title, subtitle, amount, category, status, reference, provider, vendor_reference)
  VALUES (v_uid, 'Transfer to ' || COALESCE(NULLIF(btrim(v_recipient.full_name), ''), 'PayLenze User'), v_sender_tx_subtitle, -v_total_debit, 'transfers', 'success', v_ref || '-OUT', 'PayLenze Wallet', COALESCE(v_idem, v_ref)) RETURNING id INTO v_sender_tx_id;
  INSERT INTO public.transactions (profile_id, title, subtitle, amount, category, status, reference, provider, vendor_reference)
  VALUES (v_recipient_id, 'Transfer from ' || COALESCE(NULLIF(btrim(v_sender.full_name), ''), 'PayLenze User'), v_recipient_tx_subtitle, v_amount, 'transfers', 'success', v_ref || '-IN', 'PayLenze Wallet', v_ref);
  IF v_fee > 0 THEN
    INSERT INTO public.settlement_ledger (
      transaction_id, user_id, entry_type, provider_code,
      intake_amount, expected_paystack_settlement, vtpass_cost,
      markup_amount, cashback_cost, gateway_fee, net_profit,
      reconciliation_status, notes
    )
    VALUES (
      v_sender_tx_id, v_uid, 'p2p_fee', 'system',
      v_total_debit, v_total_debit, v_amount,
      v_fee, 0.00, 0.00, v_fee,
      'matched', 'Internal wallet transfer fee (' || v_fee_mode || ')'
    )
    ON CONFLICT (transaction_id, entry_type) DO NOTHING;
  END IF;
  INSERT INTO public.notifications (profile_id, title, body, category, is_read)
  VALUES (v_recipient_id, 'Money Received', 'You received ₦' || to_char(v_amount, 'FM999,999,990.00') || ' from ' || COALESCE(NULLIF(btrim(v_sender.full_name), ''), 'PayLenze User') || ' (' || v_sender_wallet_id || ')' || CASE WHEN v_note IS NOT NULL THEN ': ' || v_note ELSE '.' END, 'transactions', false);
  IF NOT EXISTS (SELECT 1 FROM public.beneficiaries WHERE profile_id = v_uid AND account_number = v_recipient_wallet_id AND bank_name IN ('PayLenze Wallet', 'PayLenses Wallet')) THEN
    v_initials := upper(left(regexp_replace(COALESCE(v_recipient.full_name, 'PL'), '[^A-Za-z]', '', 'g'), 2));
    INSERT INTO public.beneficiaries (profile_id, name, account_number, bank_name, initials)
    VALUES (v_uid, COALESCE(NULLIF(btrim(v_recipient.full_name), ''), 'PayLenze User'), v_recipient_wallet_id, 'PayLenze Wallet', COALESCE(NULLIF(v_initials, ''), 'PL'));
  END IF;
  RETURN jsonb_build_object('success', true, 'decision', v_decision, 'reference', v_ref, 'amount', v_amount, 'fee', v_fee, 'fee_mode', v_fee_mode, 'fee_value', v_fee_val,
    'total_debited', v_total_debit, 'new_balance', v_sender.wallet_balance - v_total_debit, 'recipient_name', COALESCE(NULLIF(btrim(v_recipient.full_name), ''), 'PayLenze User'),
    'recipient_wallet_id', v_recipient_wallet_id, 'recipient_avatar_url', NULLIF(btrim(COALESCE(v_recipient.avatar_url, '')), ''));
END;
$function$;

-- 13. Backfill existing live unfulfilled budget lock rows (category='budget', status='locked')
UPDATE public.transactions t
SET category = 'budget',
    status = 'locked',
    subtitle = CASE
      WHEN t.subtitle ILIKE '%awaiting execution%' THEN t.subtitle
      ELSE COALESCE(t.subtitle, 'Escrow hold') || ' (awaiting execution)'
    END,
    vendor_reference = COALESCE(
      t.vendor_reference,
      (
        SELECT b.id::text
        FROM public.budgets b
        WHERE b.profile_id = t.profile_id
          AND b.status = 'active'
          AND b.amount = abs(t.amount)
          AND t.title = 'Budget Locked: ' || b.title
        ORDER BY abs(extract(epoch from (b.created_at - t.created_at))) ASC
        LIMIT 1
      )
    )
WHERE t.reference LIKE 'BGT-LOCK-%'
  AND t.status = 'success';

-- 14. Backfill settlement_ledger for existing verified Paystack deposits
INSERT INTO public.settlement_ledger (
  transaction_id, user_id, entry_type, provider_code,
  intake_amount, expected_paystack_settlement, vtpass_cost,
  markup_amount, cashback_cost, gateway_fee, net_profit,
  reconciliation_status, notes
)
SELECT
  t.id,
  t.profile_id,
  'deposit',
  lower(COALESCE(t.provider, 'paystack')),
  t.amount,
  GREATEST(
    t.amount - LEAST(ROUND(t.amount * 0.015, 2) + CASE WHEN t.amount >= 2500 THEN 100.00 ELSE 0.00 END, 2000.00),
    0.00
  ),
  NULL,
  0.00,
  0.00,
  LEAST(ROUND(t.amount * 0.015, 2) + CASE WHEN t.amount >= 2500 THEN 100.00 ELSE 0.00 END, 2000.00),
  0.00,
  'pending',
  'Backfilled customer deposit (wallet liability; est. Paystack fee tracked)'
FROM public.transactions t
WHERE t.amount > 0
  AND t.category = 'wallet'
  AND t.status = 'success'
  AND t.reference NOT LIKE 'REFUND-%'
  AND t.reference NOT LIKE 'ADM-ADJ-%'
  AND t.reference NOT LIKE 'BGT-RFD-%'
ON CONFLICT (transaction_id, entry_type) DO NOTHING;

-- 15. Backfill settlement_ledger for existing completed bill sales (excludes failed attempts & locked budgets!)
INSERT INTO public.settlement_ledger (
  transaction_id, user_id, entry_type, provider_code,
  intake_amount, expected_paystack_settlement, vtpass_cost,
  markup_amount, cashback_cost, gateway_fee, net_profit,
  reconciliation_status, notes
)
SELECT
  t.id,
  t.profile_id,
  'bill_sale',
  lower(COALESCE(t.provider, 'clubkonnect')),
  abs(t.amount),
  abs(t.amount),
  abs(t.amount),
  0.00,
  0.00,
  0.00,
  0.00,
  'pending',
  'Backfilled historical bill; verify actual wholesale provider cost'
FROM public.transactions t
WHERE t.category = 'bills'
  AND t.status IN ('success', 'pending')
  AND t.amount < 0
ON CONFLICT (transaction_id, entry_type) DO NOTHING;
