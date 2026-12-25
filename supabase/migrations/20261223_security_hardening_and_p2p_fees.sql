-- Security hardening audit fixes + server-authoritative P2P Wallet Transfer Fee
-- Target project: PayLense (fefreohwplsslphubodq)

-- 1. Add configurable P2P Wallet Transfer Fee (none | flat | percent) to fees_config
ALTER TABLE public.fees_config
  ADD COLUMN IF NOT EXISTS p2p_transfer_fee_mode text NOT NULL DEFAULT 'flat',
  ADD COLUMN IF NOT EXISTS p2p_transfer_fee_value numeric(10,4) NOT NULL DEFAULT 0.00;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'fees_config_p2p_fee_mode_check'
  ) THEN
    ALTER TABLE public.fees_config
      ADD CONSTRAINT fees_config_p2p_fee_mode_check
      CHECK (p2p_transfer_fee_mode IN ('none', 'flat', 'percent'));
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'fees_config_p2p_fee_value_check'
  ) THEN
    ALTER TABLE public.fees_config
      ADD CONSTRAINT fees_config_p2p_fee_value_check
      CHECK (p2p_transfer_fee_value >= 0 AND p2p_transfer_fee_value <= 50000);
  END IF;
END $$;

-- 2. Close critical budgets direct-write exploit (users could inflate budgets.amount then refund)
DROP POLICY IF EXISTS "Users can create their own budgets" ON public.budgets;
DROP POLICY IF EXISTS "Users can update their own budgets" ON public.budgets;
DROP POLICY IF EXISTS "Users can delete their own budgets" ON public.budgets;
REVOKE INSERT, UPDATE, DELETE ON public.budgets FROM anon, authenticated;

-- 3. Harden transactions insert trigger against NaN and forged server references
CREATE OR REPLACE FUNCTION public.prevent_forged_credit_transactions()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF current_user IN ('authenticated', 'anon') THEN
    IF NEW.amount IS NULL OR NEW.amount = 'NaN'::numeric OR NEW.amount > 0 THEN
      RAISE EXCEPTION 'Forbidden: credit or invalid transactions can only be created by verified server functions.';
    END IF;
    IF COALESCE(NEW.provider, '') IN ('PayLenses Wallet', 'SystemAdmin', 'System')
       OR COALESCE(NEW.reference, '') LIKE 'REFUND-%'
       OR COALESCE(NEW.reference, '') LIKE 'ADM-ADJ-%'
       OR COALESCE(NEW.reference, '') LIKE 'PL-W2W-%'
       OR COALESCE(NEW.reference, '') LIKE 'BGT-RFD-%' THEN
      RAISE EXCEPTION 'Forbidden: reserved server transaction reference or provider.';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

-- 4. Lock verified phone (Wallet ID) against direct client tampering once set
CREATE OR REPLACE FUNCTION public.protect_sensitive_profile_columns()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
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
       OR (OLD.phone IS NOT NULL AND NEW.phone IS DISTINCT FROM OLD.phone) THEN
      RAISE EXCEPTION 'Forbidden: financial, KYC, PIN, Wallet ID, and risk columns must be modified via authorized server RPCs.';
    END IF;
  END IF;
  NEW.updated_at := NOW();
  RETURN NEW;
END;
$$;

-- 5. Atomic budget RPCs replacing direct client table writes
CREATE OR REPLACE FUNCTION public.deduct_locked_budget(
  p_budget_id uuid,
  p_amount numeric
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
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
  SELECT * INTO v_budget
  FROM public.budgets
  WHERE id = p_budget_id AND profile_id = v_uid AND status = 'active'
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Active budget not found.');
  END IF;
  IF v_budget.amount < round(p_amount, 2) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Insufficient locked budget balance.');
  END IF;
  v_new_amount := GREATEST(v_budget.amount - round(p_amount, 2), 0.00);
  v_new_status := CASE WHEN v_new_amount <= 0.00 THEN 'completed' ELSE 'active' END;
  UPDATE public.budgets
     SET amount = v_new_amount,
         status = v_new_status
   WHERE id = p_budget_id;
  RETURN jsonb_build_object('success', true, 'remaining_amount', v_new_amount, 'status', v_new_status);
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_locked_budget(p_budget_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
  UPDATE public.budgets
     SET status = 'completed'
   WHERE id = p_budget_id AND profile_id = v_uid AND status = 'active';
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Active budget not found.');
  END IF;
  RETURN jsonb_build_object('success', true);
END;
$$;

-- 6. Harden create_locked_budget against NaN / absurd values
CREATE OR REPLACE FUNCTION public.create_locked_budget(
  p_title text,
  p_amount numeric,
  p_service_type text,
  p_provider_name text DEFAULT NULL,
  p_target text DEFAULT NULL,
  p_variation_code text DEFAULT NULL,
  p_is_automatic boolean DEFAULT false,
  p_frequency text DEFAULT 'one_time',
  p_next_run_date timestamptz DEFAULT NULL,
  p_subscription_cost numeric DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_balance numeric(15,2);
  v_budget_id uuid;
  v_amount numeric(15,2);
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
  IF p_amount IS NULL OR p_amount = 'NaN'::numeric OR p_amount <= 0 OR p_amount > 50000000 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid budget amount.');
  END IF;
  v_amount := round(p_amount, 2);
  SELECT wallet_balance INTO v_balance FROM public.profiles WHERE id = v_uid FOR UPDATE;
  IF v_balance IS NULL OR v_balance < v_amount THEN
    RETURN jsonb_build_object('success', false, 'message', 'Insufficient wallet balance.');
  END IF;
  UPDATE public.profiles SET wallet_balance = wallet_balance - v_amount, updated_at = NOW() WHERE id = v_uid;
  INSERT INTO public.budgets (profile_id, title, amount, service_type, provider_name, target, variation_code, is_automatic, frequency, next_run_date, status, subscription_cost)
  VALUES (v_uid, left(btrim(COALESCE(p_title, 'Locked Budget')), 120), v_amount, p_service_type, p_provider_name, p_target, p_variation_code, COALESCE(p_is_automatic, false), COALESCE(NULLIF(p_frequency, ''), 'one_time'), p_next_run_date, 'active', p_subscription_cost)
  RETURNING id INTO v_budget_id;
  INSERT INTO public.transactions (profile_id, title, subtitle, amount, category, status, reference, provider)
  VALUES (v_uid, 'Budget Locked: ' || left(btrim(COALESCE(p_title, 'Locked Budget')), 120), 'Locked sum for ' || COALESCE(p_service_type, 'Service'), -v_amount, 'wallet', 'success', 'BGT-LOCK-' || floor(extract(epoch from now()))::bigint || '-' || floor(random() * 8999 + 1000)::text, 'System');
  RETURN jsonb_build_object('success', true, 'budget_id', v_budget_id);
END;
$$;

-- 7. Close debit_wallet_for_bill free-cashback exploit & add NaN/replay guards
DROP FUNCTION IF EXISTS public.debit_wallet_for_bill(numeric,text,text,text,text,text,text,text,numeric,numeric,text,text,boolean,text);

CREATE OR REPLACE FUNCTION public.debit_wallet_for_bill(
  p_amount numeric,
  p_service_name text,
  p_bill_details text,
  p_category text,
  p_gateway text,
  p_reference text,
  p_vendor_reference text DEFAULT NULL,
  p_status text DEFAULT 'success',
  p_cashback_applied numeric DEFAULT 0,
  p_base_amount numeric DEFAULT NULL,
  p_service_type text DEFAULT NULL,
  p_provider_name text DEFAULT NULL,
  p_is_budget_execution boolean DEFAULT false,
  p_package_code text DEFAULT NULL,
  p_budget_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_profile record;
  v_budget record;
  v_amount numeric(15,2);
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
  v_cashback_req := round(COALESCE(p_cashback_applied, 0), 2);

  SELECT * INTO v_profile FROM public.profiles WHERE id = v_uid FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('success', false, 'message', 'Profile not found.'); END IF;
  IF v_profile.account_status IN ('frozen', 'restricted', 'under_review') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Account is restricted for security review.');
  END IF;

  IF p_is_budget_execution THEN
    -- Require a verified active budget row and atomically deduct it (blocks free cashback farming)
    IF p_budget_id IS NULL THEN
      RETURN jsonb_build_object('success', false, 'message', 'Valid active budget ID is required for budget execution.');
    END IF;
    SELECT * INTO v_budget
    FROM public.budgets
    WHERE id = p_budget_id AND profile_id = v_uid AND status = 'active'
    FOR UPDATE;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('success', false, 'message', 'Active budget not found.');
    END IF;
    IF v_budget.amount < v_amount THEN
      RETURN jsonb_build_object('success', false, 'message', 'Insufficient locked budget balance.');
    END IF;
    v_new_budget_amt := GREATEST(v_budget.amount - v_amount, 0.00);
    UPDATE public.budgets
       SET amount = v_new_budget_amt,
           status = CASE WHEN v_new_budget_amt <= 0.00 THEN 'completed' ELSE 'active' END
     WHERE id = p_budget_id;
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
    v_uid, p_service_name, p_bill_details, -v_amount,
    CASE WHEN p_category IN ('transfers', 'bills', 'wallet') THEN p_category ELSE 'bills' END,
    p_status, p_reference, p_gateway, p_vendor_reference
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

    -- Cap cashback reward so it can never exceed the amount actually spent
    v_earned_cashback := LEAST(GREATEST(COALESCE(v_rule_cashback, 0.00), 0.00), v_amount);
    IF v_earned_cashback > 0 THEN
      UPDATE public.profiles SET cashback_balance = cashback_balance + v_earned_cashback, updated_at = NOW() WHERE id = v_uid;
      INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
      VALUES (v_uid, v_tx_id, 0, v_earned_cashback, 'earn_cashback', 'Cashback earned on ' || p_service_name);
    END IF;
  END IF;

  RETURN jsonb_build_object('success', true, 'transaction_id', v_tx_id, 'cashback_earned', v_earned_cashback);
END;
$$;

-- 8. Harden process_bulk_disbursement against negative/NaN minting exploit
CREATE OR REPLACE FUNCTION public.process_bulk_disbursement(
  p_profile_id uuid,
  p_title text,
  p_gateway_provider text,
  p_total_count integer,
  p_total_principal numeric,
  p_total_gateway_fees numeric,
  p_total_client_fees numeric,
  p_total_charged numeric
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_current_balance numeric(15,2);
  v_account_status text;
  v_disbursement_id uuid;
  v_risk jsonb;
  v_expected_total numeric(15,2);
BEGIN
  IF v_uid IS NULL AND current_user <> 'service_role' THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;
  IF v_uid IS NOT NULL AND v_uid <> p_profile_id AND NOT public.is_admin(v_uid) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Unauthorized bulk disbursement request.');
  END IF;
  IF p_total_count IS NULL OR p_total_count <= 0
     OR p_total_principal IS NULL OR p_total_principal = 'NaN'::numeric OR p_total_principal <= 0
     OR p_total_gateway_fees IS NULL OR p_total_gateway_fees = 'NaN'::numeric OR p_total_gateway_fees < 0
     OR p_total_client_fees IS NULL OR p_total_client_fees = 'NaN'::numeric OR p_total_client_fees < 0
     OR p_total_charged IS NULL OR p_total_charged = 'NaN'::numeric OR p_total_charged <= 0 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid bulk disbursement amounts.');
  END IF;

  v_expected_total := round(p_total_principal + p_total_gateway_fees + p_total_client_fees, 2);
  IF round(p_total_charged, 2) < v_expected_total THEN
    RETURN jsonb_build_object('success', false, 'message', 'Total charged must cover principal plus fees.');
  END IF;

  SELECT wallet_balance, account_status INTO v_current_balance, v_account_status
  FROM public.profiles WHERE id = p_profile_id FOR UPDATE;
  IF v_current_balance IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'User profile not found.');
  END IF;
  IF COALESCE(v_account_status, 'active') IN ('frozen', 'restricted', 'under_review') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Account is restricted for security review.');
  END IF;
  IF v_current_balance < round(p_total_charged, 2) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Insufficient wallet balance.');
  END IF;

  IF NOT public.is_admin(COALESCE(v_uid, p_profile_id)) THEN
    v_risk := public.evaluate_outbound_risk(p_profile_id, round(p_total_charged, 2), NULL, NULL);
    IF (v_risk->>'decision') IN ('hold', 'block') THEN
      RETURN jsonb_build_object('success', false, 'decision', v_risk->>'decision', 'reasons', v_risk->'reasons', 'message', 'Bulk disbursement held/blocked by security policy.');
    END IF;
  END IF;

  UPDATE public.profiles
     SET wallet_balance = wallet_balance - round(p_total_charged, 2),
         last_payout_at = NOW(),
         updated_at = NOW()
   WHERE id = p_profile_id;

  INSERT INTO public.bulk_disbursements (profile_id, title, gateway_provider, total_count, total_principal_amount, total_gateway_fees, total_client_fees, total_charged_amount, status)
  VALUES (p_profile_id, p_title, p_gateway_provider, p_total_count, round(p_total_principal, 2), round(p_total_gateway_fees, 2), round(p_total_client_fees, 2), round(p_total_charged, 2), 'processing')
  RETURNING id INTO v_disbursement_id;

  INSERT INTO public.transactions (profile_id, title, subtitle, amount, category, status, reference, provider)
  VALUES (p_profile_id, p_title, 'Bulk Grant Payout (' || p_total_count || ' Recipients)', -round(p_total_charged, 2), 'transfers', 'success', 'BULK-' || floor(extract(epoch from now())) || '-' || floor(random() * 8999 + 1000), p_gateway_provider);

  RETURN jsonb_build_object('success', true, 'disbursement_id', v_disbursement_id);
END;
$$;

-- 9. Harden process_wallet_refund (prevent double refunds & over-refunding)
CREATE OR REPLACE FUNCTION public.process_wallet_refund(
  p_transaction_id uuid,
  p_user_id uuid,
  p_amount numeric,
  p_admin_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_current_balance numeric(15,2);
  v_new_balance numeric(15,2);
  v_tx record;
  v_amount numeric(15,2);
BEGIN
  IF v_uid IS NULL AND current_user <> 'service_role' THEN
    RAISE EXCEPTION 'Unauthorized: Authentication required.';
  END IF;
  IF v_uid IS NOT NULL AND (v_uid <> p_admin_id OR NOT public.is_admin(v_uid)) THEN
    RAISE EXCEPTION 'Unauthorized: Only platform administrators can issue refunds.';
  END IF;
  IF NOT public.is_admin(p_admin_id) THEN
    RAISE EXCEPTION 'Unauthorized: Only platform administrators can issue refunds.';
  END IF;
  IF p_amount IS NULL OR p_amount = 'NaN'::numeric OR p_amount <= 0 OR p_amount > 50000000 THEN
    RAISE EXCEPTION 'Invalid refund amount.';
  END IF;
  v_amount := round(p_amount, 2);

  SELECT * INTO v_tx FROM public.transactions WHERE id = p_transaction_id AND profile_id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Transaction not found for target user.'; END IF;
  IF v_tx.status = 'failed' OR COALESCE(v_tx.subtitle, '') ILIKE '%(Refunded%'
     OR EXISTS (SELECT 1 FROM public.transactions WHERE reference LIKE 'REFUND-%' AND vendor_reference = v_tx.reference) THEN
    RAISE EXCEPTION 'This transaction has already been refunded or marked failed.';
  END IF;
  IF v_tx.amount >= 0 THEN
    RAISE EXCEPTION 'Only debit transactions can be refunded.';
  END IF;
  IF v_amount > abs(v_tx.amount) THEN
    RAISE EXCEPTION 'Refund amount cannot exceed original transaction debit.';
  END IF;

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
    p_user_id, 'Refund: ' || COALESCE(v_tx.title, 'Transaction'),
    'Admin-issued refund for transaction ' || v_tx.reference,
    v_amount, 'wallet', 'success',
    'REFUND-' || extract(epoch from now())::bigint || '-' || floor(random() * 8999 + 1000)::text,
    'SystemAdmin',
    v_tx.reference
  );
  RETURN jsonb_build_object('success', true, 'previous_balance', v_current_balance, 'new_balance', v_new_balance);
END;
$$;

-- 10. Harden process_admin_wallet_credit (NaN, zero, bounds, non-null auth)
CREATE OR REPLACE FUNCTION public.process_admin_wallet_credit(
  p_user_id uuid,
  p_amount numeric,
  p_admin_id uuid,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_current_balance numeric(15,2);
  v_new_balance numeric(15,2);
  v_amount numeric(15,2);
BEGIN
  IF v_uid IS NULL AND current_user <> 'service_role' THEN
    RAISE EXCEPTION 'Unauthorized: Authentication required.';
  END IF;
  IF v_uid IS NOT NULL AND (v_uid <> p_admin_id OR NOT public.is_admin(v_uid)) THEN
    RAISE EXCEPTION 'Unauthorized: Only platform administrators can adjust user balances.';
  END IF;
  IF NOT public.is_admin(p_admin_id) THEN
    RAISE EXCEPTION 'Unauthorized: Only platform administrators can adjust user balances.';
  END IF;
  IF p_amount IS NULL OR p_amount = 'NaN'::numeric OR p_amount = 0 OR abs(p_amount) > 50000000 THEN
    RAISE EXCEPTION 'Invalid adjustment amount.';
  END IF;
  v_amount := round(p_amount, 2);

  SELECT wallet_balance INTO v_current_balance FROM public.profiles WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Target user profile not found.'; END IF;
  v_new_balance := v_current_balance + v_amount;
  IF v_new_balance < 0 THEN RAISE EXCEPTION 'Insufficient balance.'; END IF;

  UPDATE public.profiles SET wallet_balance = v_new_balance, updated_at = NOW() WHERE id = p_user_id;
  INSERT INTO public.transactions (profile_id, title, subtitle, amount, category, status, reference, provider)
  VALUES (
    p_user_id, CASE WHEN v_amount >= 0 THEN 'Admin Credit' ELSE 'Admin Debit' END,
    COALESCE(NULLIF(left(btrim(COALESCE(p_reason, '')), 140), ''), 'Manual wallet balance adjustment by administrator'),
    v_amount, 'wallet', 'success',
    'ADM-ADJ-' || extract(epoch from now())::bigint || '-' || floor(random() * 8999 + 1000)::text,
    'SystemAdmin'
  );
  RETURN jsonb_build_object('success', true, 'previous_balance', v_current_balance, 'new_balance', v_new_balance);
END;
$$;

-- 11. Harden execute_wallet_transfer against NaN / bounds
CREATE OR REPLACE FUNCTION public.execute_wallet_transfer(
  p_amount numeric,
  p_beneficiary_name text,
  p_bank_name text,
  p_account_number text,
  p_narrative text DEFAULT NULL,
  p_device_hash text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_balance numeric(15,2);
  v_amount numeric(15,2);
  v_risk jsonb;
  v_decision text;
  v_ref text;
  v_initials text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
  IF p_amount IS NULL OR p_amount = 'NaN'::numeric OR p_amount < 10 OR p_amount > 5000000 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Transfer amount must be between ₦10.00 and ₦5,000,000.00.');
  END IF;
  v_amount := round(p_amount, 2);
  SELECT wallet_balance INTO v_balance FROM public.profiles WHERE id = v_uid FOR UPDATE;
  IF v_balance IS NULL THEN RETURN jsonb_build_object('success', false, 'message', 'Profile not found.'); END IF;
  IF v_balance < v_amount THEN RETURN jsonb_build_object('success', false, 'message', 'Insufficient wallet balance.'); END IF;

  v_risk := public.evaluate_outbound_risk(v_uid, v_amount, p_account_number, p_device_hash);
  v_decision := v_risk->>'decision';
  IF v_decision IN ('hold', 'block') THEN
    RETURN jsonb_build_object('success', false, 'decision', v_decision, 'reasons', v_risk->'reasons', 'risk_score', v_risk->'risk_score',
      'message', CASE WHEN v_decision = 'hold' THEN 'Transfer temporarily held for security review.' ELSE 'Transfer blocked by security policy or account tier limit.' END);
  END IF;

  v_ref := 'PL-TRF-' || floor(extract(epoch from now()))::bigint || '-' || floor(random() * 8999 + 1000)::text;
  UPDATE public.profiles SET wallet_balance = wallet_balance - v_amount, last_payout_at = NOW(), updated_at = NOW() WHERE id = v_uid;
  INSERT INTO public.transactions (profile_id, title, subtitle, amount, category, status, reference, provider)
  VALUES (v_uid, 'Transfer to ' || p_beneficiary_name, COALESCE(NULLIF(trim(p_narrative), ''), 'P2P Transfer'), -v_amount, 'transfers', 'success', v_ref, p_bank_name);

  IF NOT EXISTS (SELECT 1 FROM public.beneficiaries WHERE profile_id = v_uid AND account_number = p_account_number) THEN
    v_initials := upper(left(regexp_replace(p_beneficiary_name, '[^A-Za-z]', '', 'g'), 2));
    INSERT INTO public.beneficiaries (profile_id, name, account_number, bank_name, initials)
    VALUES (v_uid, p_beneficiary_name, p_account_number, p_bank_name, COALESCE(NULLIF(v_initials, ''), 'BN'));
  END IF;
  RETURN jsonb_build_object('success', true, 'decision', v_decision, 'reference', v_ref, 'new_balance', v_balance - v_amount);
END;
$$;

-- 12. Rate-limit lookup_wallet_recipient against phone-number scraping
CREATE TABLE IF NOT EXISTS public.wallet_lookup_logs (
  id bigserial PRIMARY KEY,
  caller_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_wallet_lookup_logs_caller_time
  ON public.wallet_lookup_logs (caller_id, created_at DESC);
ALTER TABLE public.wallet_lookup_logs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.wallet_lookup_logs FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.lookup_wallet_recipient(p_phone text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_recent_count integer := 0;
  v_norm text;
  v_local text;
  v_rec record;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  -- Clean stale records & enforce 20 lookups/minute per user
  DELETE FROM public.wallet_lookup_logs WHERE caller_id = v_uid AND created_at < NOW() - INTERVAL '5 minutes';
  SELECT count(*)::integer INTO v_recent_count
  FROM public.wallet_lookup_logs
  WHERE caller_id = v_uid AND created_at > NOW() - INTERVAL '1 minute';
  IF v_recent_count >= 20 THEN
    RETURN jsonb_build_object('found', false, 'rate_limited', true, 'message', 'Too many Wallet ID lookups. Please wait a minute and try again.');
  END IF;
  INSERT INTO public.wallet_lookup_logs (caller_id) VALUES (v_uid);

  v_norm := public.normalize_wallet_phone(p_phone);
  IF length(regexp_replace(v_norm, '\D', '', 'g')) < 10 THEN
    RETURN jsonb_build_object('found', false, 'message', 'Enter a valid phone number Wallet ID.');
  END IF;

  v_local := CASE WHEN v_norm ~ '^\+234\d{10}$' THEN '0' || substr(v_norm, 5) ELSE NULL END;

  SELECT id, full_name, phone, avatar_url, kyc_verified, account_status
    INTO v_rec
  FROM public.profiles
  WHERE phone = v_norm
     OR (v_local IS NOT NULL AND phone = v_local)
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('found', false, 'message', 'No Pay Lenses wallet found for this phone number.');
  END IF;

  RETURN jsonb_build_object(
    'found', true,
    'id', v_rec.id,
    'full_name', COALESCE(NULLIF(btrim(v_rec.full_name), ''), 'Pay Lenses User'),
    'avatar_url', NULLIF(btrim(COALESCE(v_rec.avatar_url, '')), ''),
    'wallet_id', public.format_wallet_id_local(public.normalize_wallet_phone(v_rec.phone)),
    'phone_e164', public.normalize_wallet_phone(v_rec.phone),
    'kyc_verified', COALESCE(v_rec.kyc_verified, false),
    'account_active', COALESCE(v_rec.account_status, 'active') = 'active',
    'is_self', v_rec.id = v_uid
  );
END;
$$;

-- 13. Server-authoritative P2P Wallet Transfer Fee (flat or percent) + NaN guard
CREATE OR REPLACE FUNCTION public.transfer_wallet_by_phone(
  p_recipient_phone text,
  p_amount numeric,
  p_narrative text DEFAULT NULL,
  p_device_hash text DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_amount numeric(15,2);
  v_fee_mode text := 'flat';
  v_fee_val numeric(10,4) := 0;
  v_fee numeric(15,2) := 0;
  v_total_debit numeric(15,2);
  v_norm_phone text;
  v_local_phone text;
  v_recipient_id uuid;
  v_first_lock uuid;
  v_second_lock uuid;
  v_sender public.profiles%ROWTYPE;
  v_recipient public.profiles%ROWTYPE;
  v_idem text;
  v_existing_tx record;
  v_risk jsonb;
  v_decision text;
  v_ref text;
  v_note text;
  v_sender_wallet_id text;
  v_recipient_wallet_id text;
  v_initials text;
  v_sender_tx_subtitle text;
  v_recipient_tx_subtitle text;
  v_sender_tx_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  IF p_amount IS NULL OR p_amount = 'NaN'::numeric OR p_amount <= 0 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Enter a valid transfer amount.');
  END IF;

  v_amount := round(p_amount, 2);
  IF v_amount < 10 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Minimum wallet transfer amount is ₦10.00.');
  END IF;
  IF v_amount > 5000000 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Maximum single wallet transfer is ₦5,000,000.00.');
  END IF;

  v_idem := NULLIF(btrim(COALESCE(p_idempotency_key, '')), '');
  IF v_idem IS NOT NULL THEN
    v_idem := 'W2W-' || left(regexp_replace(v_idem, '[^A-Za-z0-9_-]', '', 'g'), 48);
    SELECT reference, amount INTO v_existing_tx
    FROM public.transactions
    WHERE profile_id = v_uid
      AND vendor_reference = v_idem
      AND category = 'transfers'
    LIMIT 1;
    IF FOUND THEN
      SELECT wallet_balance INTO v_sender.wallet_balance FROM public.profiles WHERE id = v_uid;
      RETURN jsonb_build_object(
        'success', true,
        'duplicate', true,
        'reference', regexp_replace(v_existing_tx.reference, '-OUT$', ''),
        'amount', v_amount,
        'total_debited', abs(v_existing_tx.amount),
        'new_balance', v_sender.wallet_balance
      );
    END IF;
  END IF;

  -- Compute transfer fee strictly server-side from admin fees_config
  SELECT COALESCE(p2p_transfer_fee_mode, 'flat'), COALESCE(p2p_transfer_fee_value, 0)
    INTO v_fee_mode, v_fee_val
  FROM public.fees_config
  WHERE id = 'main'
  LIMIT 1;

  v_fee := CASE
    WHEN v_fee_mode = 'percent' THEN round(v_amount * LEAST(GREATEST(COALESCE(v_fee_val, 0), 0), 50) / 100.0, 2)
    WHEN v_fee_mode = 'flat' THEN round(LEAST(GREATEST(COALESCE(v_fee_val, 0), 0), 50000), 2)
    ELSE 0.00
  END;
  v_total_debit := v_amount + v_fee;

  v_norm_phone := public.normalize_wallet_phone(p_recipient_phone);
  IF length(regexp_replace(v_norm_phone, '\D', '', 'g')) < 10 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Enter a valid recipient Wallet ID (phone number).');
  END IF;

  v_local_phone := CASE WHEN v_norm_phone ~ '^\+234\d{10}$' THEN '0' || substr(v_norm_phone, 5) ELSE NULL END;

  SELECT id INTO v_recipient_id
  FROM public.profiles
  WHERE phone = v_norm_phone
     OR (v_local_phone IS NOT NULL AND phone = v_local_phone)
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Recipient wallet not found for that phone number.');
  END IF;

  IF v_recipient_id = v_uid THEN
    RETURN jsonb_build_object('success', false, 'message', 'You cannot transfer funds to your own wallet.');
  END IF;

  -- Lock both rows in deterministic UUID order to prevent deadlocks
  IF v_uid::text < v_recipient_id::text THEN
    v_first_lock := v_uid;
    v_second_lock := v_recipient_id;
  ELSE
    v_first_lock := v_recipient_id;
    v_second_lock := v_uid;
  END IF;

  PERFORM 1 FROM public.profiles WHERE id = v_first_lock FOR UPDATE;
  PERFORM 1 FROM public.profiles WHERE id = v_second_lock FOR UPDATE;

  SELECT * INTO v_sender FROM public.profiles WHERE id = v_uid;
  SELECT * INTO v_recipient FROM public.profiles WHERE id = v_recipient_id;

  IF v_sender.id IS NULL OR v_recipient.id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Account not found.');
  END IF;

  IF COALESCE(v_recipient.account_status, 'active') IN ('frozen', 'restricted') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Recipient wallet cannot receive transfers right now.');
  END IF;

  IF v_sender.wallet_balance < v_total_debit THEN
    RETURN jsonb_build_object(
      'success', false,
      'message', 'Insufficient balance. Needed: ₦' || to_char(v_total_debit, 'FM999,999,990.00')
        || CASE WHEN v_fee > 0 THEN ' (includes ₦' || to_char(v_fee, 'FM999,999,990.00') || ' fee).' ELSE '.' END
    );
  END IF;

  v_recipient_wallet_id := public.format_wallet_id_local(public.normalize_wallet_phone(v_recipient.phone));
  v_sender_wallet_id := public.format_wallet_id_local(public.normalize_wallet_phone(v_sender.phone));

  -- Anti-fraud / KYC tier / velocity checks evaluated against full debit amount
  v_risk := public.evaluate_outbound_risk(v_uid, v_total_debit, v_recipient_wallet_id, p_device_hash);
  v_decision := COALESCE(v_risk->>'decision', 'allow');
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

  v_ref := 'PL-W2W-' || floor(extract(epoch from now()))::bigint || '-' || floor(random() * 8999 + 1000)::text;
  v_note := NULLIF(left(btrim(COALESCE(p_narrative, '')), 80), '');

  v_sender_tx_subtitle := v_recipient_wallet_id
    || CASE WHEN v_fee > 0 THEN ' • Fee: ₦' || to_char(v_fee, 'FM999,999,990.00') ELSE '' END
    || CASE WHEN v_note IS NOT NULL THEN ' • ' || v_note ELSE ' • Wallet Transfer' END;
  v_recipient_tx_subtitle := v_sender_wallet_id
    || CASE WHEN v_note IS NOT NULL THEN ' • ' || v_note ELSE ' • Wallet Transfer' END;

  -- Atomic debit (amount + fee) and recipient credit (full amount)
  UPDATE public.profiles
     SET wallet_balance = wallet_balance - v_total_debit,
         last_payout_at = NOW(),
         updated_at = NOW()
   WHERE id = v_uid;

  UPDATE public.profiles
     SET wallet_balance = wallet_balance + v_amount,
         last_deposit_at = NOW(),
         updated_at = NOW()
   WHERE id = v_recipient_id;

  -- Sender debit ledger row
  INSERT INTO public.transactions (
    profile_id, title, subtitle, amount, category, status, reference, provider, vendor_reference
  ) VALUES (
    v_uid,
    'Transfer to ' || COALESCE(NULLIF(btrim(v_recipient.full_name), ''), 'Pay Lenses User'),
    v_sender_tx_subtitle,
    -v_total_debit,
    'transfers',
    'success',
    v_ref || '-OUT',
    'PayLenses Wallet',
    COALESCE(v_idem, v_ref)
  ) RETURNING id INTO v_sender_tx_id;

  -- Recipient credit ledger row
  INSERT INTO public.transactions (
    profile_id, title, subtitle, amount, category, status, reference, provider, vendor_reference
  ) VALUES (
    v_recipient_id,
    'Transfer from ' || COALESCE(NULLIF(btrim(v_sender.full_name), ''), 'Pay Lenses User'),
    v_recipient_tx_subtitle,
    v_amount,
    'transfers',
    'success',
    v_ref || '-IN',
    'PayLenses Wallet',
    v_ref
  );

  -- Record fee revenue in settlement_ledger for Admin Accounting
  IF v_fee > 0 THEN
    INSERT INTO public.settlement_ledger (
      transaction_id, user_id, intake_amount, expected_paystack_settlement, vtpass_cost, net_profit, reconciliation_status
    ) VALUES (
      v_sender_tx_id, v_uid, v_total_debit, v_total_debit, v_amount, v_fee, 'matched'
    );
  END IF;

  -- Notify recipient immediately
  INSERT INTO public.notifications (profile_id, title, body, category, is_read)
  VALUES (
    v_recipient_id,
    'Money Received',
    'You received ₦' || to_char(v_amount, 'FM999,999,990.00') || ' from '
      || COALESCE(NULLIF(btrim(v_sender.full_name), ''), 'Pay Lenses User')
      || ' (' || v_sender_wallet_id || ')'
      || CASE WHEN v_note IS NOT NULL THEN ': ' || v_note ELSE '.' END,
    'transactions',
    false
  );

  -- Save recipient as recent beneficiary
  IF NOT EXISTS (
    SELECT 1 FROM public.beneficiaries
    WHERE profile_id = v_uid
      AND account_number = v_recipient_wallet_id
      AND bank_name = 'PayLenses Wallet'
  ) THEN
    v_initials := upper(left(regexp_replace(COALESCE(v_recipient.full_name, 'PL'), '[^A-Za-z]', '', 'g'), 2));
    INSERT INTO public.beneficiaries (profile_id, name, account_number, bank_name, initials)
    VALUES (
      v_uid,
      COALESCE(NULLIF(btrim(v_recipient.full_name), ''), 'Pay Lenses User'),
      v_recipient_wallet_id,
      'PayLenses Wallet',
      COALESCE(NULLIF(v_initials, ''), 'PL')
    );
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'decision', v_decision,
    'reference', v_ref,
    'amount', v_amount,
    'fee', v_fee,
    'fee_mode', v_fee_mode,
    'fee_value', v_fee_val,
    'total_debited', v_total_debit,
    'new_balance', v_sender.wallet_balance - v_total_debit,
    'recipient_name', COALESCE(NULLIF(btrim(v_recipient.full_name), ''), 'Pay Lenses User'),
    'recipient_wallet_id', v_recipient_wallet_id,
    'recipient_avatar_url', NULLIF(btrim(COALESCE(v_recipient.avatar_url, '')), '')
  );
END;
$$;

-- Re-assert strict least-privilege execute grants
REVOKE ALL ON FUNCTION public.deduct_locked_budget(uuid, numeric) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_locked_budget(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.debit_wallet_for_bill(numeric,text,text,text,text,text,text,text,numeric,numeric,text,text,boolean,text,uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.lookup_wallet_recipient(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.transfer_wallet_by_phone(text, numeric, text, text, text) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.deduct_locked_budget(uuid, numeric) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.complete_locked_budget(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.debit_wallet_for_bill(numeric,text,text,text,text,text,text,text,numeric,numeric,text,text,boolean,text,uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.lookup_wallet_recipient(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.transfer_wallet_by_phone(text, numeric, text, text, text) TO authenticated, service_role;
