-- PayLenze Security Hardening + Admin Companies Policies + Bonus Balance Vault
-- Target project: PayLense (fefreohwplsslphubodq)

-- ---------------------------------------------------------------------------
-- 1. Column additions & CHECK constraint updates
-- ---------------------------------------------------------------------------
ALTER TABLE public.transactions
  ADD COLUMN IF NOT EXISTS server_debited boolean NOT NULL DEFAULT false;

CREATE INDEX IF NOT EXISTS idx_transactions_server_debited_lookup
  ON public.transactions (profile_id, vendor_reference, created_at DESC)
  WHERE server_debited = true;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS bonus_balance numeric(15,2) NOT NULL DEFAULT 0.00;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.profiles'::regclass
      AND conname = 'profiles_bonus_balance_nonneg'
  ) THEN
    ALTER TABLE public.profiles
      ADD CONSTRAINT profiles_bonus_balance_nonneg CHECK (bonus_balance >= 0);
  END IF;
END $$;

-- Expand loyalty_ledgers.type CHECK to allow bonus_unlock & clawback_cashback
ALTER TABLE public.loyalty_ledgers
  DROP CONSTRAINT IF EXISTS loyalty_ledgers_type_check;

ALTER TABLE public.loyalty_ledgers
  ADD CONSTRAINT loyalty_ledgers_type_check
  CHECK (type = ANY (ARRAY[
    'earn_cashback'::text,
    'earn_points'::text,
    'redeem_points'::text,
    'spend_cashback'::text,
    'bonus_unlock'::text,
    'clawback_cashback'::text
  ]));

-- ---------------------------------------------------------------------------
-- 2. Protect bonus_balance inside protect_sensitive_profile_columns()
-- ---------------------------------------------------------------------------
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
       OR NEW.bonus_balance IS DISTINCT FROM OLD.bonus_balance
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

-- ---------------------------------------------------------------------------
-- 3. Security Advisor Fixes: search_path + REVOKE PUBLIC/anon EXECUTE
-- ---------------------------------------------------------------------------
ALTER FUNCTION public._scrub_log_metadata(jsonb) SET search_path TO 'public';

REVOKE EXECUTE ON FUNCTION public._trg_guard_support_ticket_insert() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._trg_guard_support_ticket_update() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._trg_log_budgets() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._trg_log_bulk_schedules() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._trg_log_fees_config() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._trg_log_pricing_rules() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._trg_log_profiles_sensitive() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._trg_log_provider_configs() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._trg_log_risk_events() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._trg_log_support_tickets() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._trg_log_transactions() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._trg_support_message_counter() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._trg_ticket_event_on_insert() FROM PUBLIC, anon, authenticated;

REVOKE EXECUTE ON FUNCTION public.is_org_member(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid, uuid) TO authenticated, service_role;

REVOKE EXECUTE ON FUNCTION public.is_org_owner(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_org_owner(uuid, uuid) TO authenticated, service_role;

REVOKE EXECUTE ON FUNCTION public.register_organization(
  text, text, text, text, text, text, text, text, text, text, text, text, text, numeric
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.register_organization(
  text, text, text, text, text, text, text, text, text, text, text, text, text, numeric
) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. Hide internal fees_config commission/share columns from non-staff
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Public can read fees config" ON public.fees_config;
DROP POLICY IF EXISTS "Staff can read fees config" ON public.fees_config;

CREATE POLICY "Staff can read fees config"
  ON public.fees_config
  FOR SELECT
  TO authenticated
  USING (public.is_staff((SELECT auth.uid())));

CREATE OR REPLACE FUNCTION public.get_public_fees_config()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_row public.fees_config%ROWTYPE;
BEGIN
  SELECT * INTO v_row FROM public.fees_config WHERE id = 'main' LIMIT 1;
  IF NOT FOUND THEN
    RETURN '{}'::jsonb;
  END IF;
  RETURN jsonb_build_object(
    'id', v_row.id,
    'electricity_fee', v_row.electricity_fee,
    'cable_fee', v_row.cable_fee,
    'transfer_fee', v_row.transfer_fee,
    'points_rate', v_row.points_rate,
    'referral_bonus', v_row.referral_bonus,
    'airtime_markup_percent', v_row.airtime_markup_percent,
    'airtime_markup_flat', v_row.airtime_markup_flat,
    'data_markup_percent', v_row.data_markup_percent,
    'data_markup_flat', v_row.data_markup_flat,
    'cable_markup_percent', v_row.cable_markup_percent,
    'cable_markup_flat', v_row.cable_markup_flat,
    'electricity_markup_percent', v_row.electricity_markup_percent,
    'electricity_markup_flat', v_row.electricity_markup_flat,
    'disbursement_account_holder_fee', v_row.disbursement_account_holder_fee,
    'disbursement_business_fee', v_row.disbursement_business_fee,
    'budget_unlock_fee_pct', v_row.budget_unlock_fee_pct,
    'p2p_transfer_fee_mode', v_row.p2p_transfer_fee_mode,
    'p2p_transfer_fee_value', v_row.p2p_transfer_fee_value
  );
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.get_public_fees_config() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_fees_config() TO anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 5. Tighten transactions INSERT policy (non-admins can only log failed debits)
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Users can insert their own transactions" ON public.transactions;
CREATE POLICY "Users can insert failed own transactions"
  ON public.transactions
  FOR INSERT
  TO authenticated
  WITH CHECK (
    public.is_admin((SELECT auth.uid()))
    OR (
      (SELECT auth.uid()) = profile_id
      AND status = 'failed'
      AND amount <= 0
      AND server_debited = false
    )
  );

-- ---------------------------------------------------------------------------
-- 6. Admin Console Companies Tab policies on organizations & members
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Staff can read all organizations" ON public.organizations;
CREATE POLICY "Staff can read all organizations"
  ON public.organizations
  FOR SELECT
  TO authenticated
  USING (public.is_staff((SELECT auth.uid())));

DROP POLICY IF EXISTS "Admins can update all organizations" ON public.organizations;
CREATE POLICY "Admins can update all organizations"
  ON public.organizations
  FOR UPDATE
  TO authenticated
  USING (public.is_admin((SELECT auth.uid())))
  WITH CHECK (public.is_admin((SELECT auth.uid())));

DROP POLICY IF EXISTS "Staff can read all organization members" ON public.organization_members;
CREATE POLICY "Staff can read all organization members"
  ON public.organization_members
  FOR SELECT
  TO authenticated
  USING (public.is_staff((SELECT auth.uid())));

-- ---------------------------------------------------------------------------
-- 7. Harden debit_wallet_for_bill (idempotent w/ server_debited + cap cashback)
-- ---------------------------------------------------------------------------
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
  v_existing record;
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
  v_rule_cb_val numeric(15,2);
  v_rule_cb_type text := 'fixed';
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

  -- Idempotency for older clients (e.g., 1.0.7 during rollout) calling debit_wallet_for_bill
  -- right after vtpass Edge Function already performed authoritative server-side debit.
  IF p_vendor_reference IS NOT NULL AND btrim(p_vendor_reference) <> '' THEN
    SELECT id, status INTO v_existing
    FROM public.transactions
    WHERE profile_id = v_uid
      AND server_debited = true
      AND (vendor_reference = btrim(p_vendor_reference) OR reference = btrim(p_vendor_reference))
      AND created_at >= NOW() - interval '15 minutes'
    ORDER BY created_at DESC
    LIMIT 1;
    IF FOUND THEN
      RETURN jsonb_build_object(
        'success', true,
        'already_debited', true,
        'transaction_id', v_existing.id,
        'status', v_existing.status,
        'cashback_earned', 0
      );
    END IF;
  END IF;

  IF EXISTS (SELECT 1 FROM public.transactions WHERE reference = p_reference) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Duplicate transaction reference.');
  END IF;

  v_amount := round(p_amount, 2);
  IF p_base_amount IS NOT NULL AND p_base_amount <> 'NaN'::numeric AND p_base_amount >= 0 THEN
    -- Security cap: never compute cashback from a base cost larger than the billed amount
    v_base_cost := LEAST(round(p_base_amount, 2), v_amount);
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
    SELECT r.cashback_amount, COALESCE(r.cashback_type, 'fixed')
      INTO v_rule_cb_val, v_rule_cb_type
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

    IF v_rule_cb_type = 'percentage' THEN
      v_earned_cashback := ROUND(v_base_cost * LEAST(GREATEST(COALESCE(v_rule_cb_val, 0.00), 0.00), 50.00) / 100.0, 2);
    ELSE
      v_earned_cashback := GREATEST(COALESCE(v_rule_cb_val, 0.00), 0.00);
    END IF;
    v_earned_cashback := LEAST(v_earned_cashback, v_amount);

    IF v_earned_cashback > 0 THEN
      UPDATE public.profiles SET cashback_balance = cashback_balance + v_earned_cashback, updated_at = NOW() WHERE id = v_uid;
      INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
      VALUES (v_uid, v_tx_id, 0, v_earned_cashback, 'earn_cashback', 'Cashback earned on ' || p_service_name);
    END IF;
  END IF;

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

-- ---------------------------------------------------------------------------
-- 8. Harden process_wallet_refund (claw back earned cashback on refunded tx)
-- ---------------------------------------------------------------------------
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
  v_current_cashback numeric(15,2) := 0.00;
  v_new_balance numeric(15,2);
  v_tx record;
  v_amount numeric(15,2);
  v_refund_tx_id uuid;
  v_orig_profit numeric(15,2) := 0.00;
  v_earned_cb numeric(15,2) := 0.00;
  v_clawback numeric(15,2) := 0.00;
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

  SELECT * INTO v_tx
  FROM public.transactions
  WHERE id = p_transaction_id AND profile_id = p_user_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Transaction not found for target user.';
  END IF;
  IF v_tx.category = 'budget' THEN
    RAISE EXCEPTION 'Locked budget entries cannot be refunded here; user must unlock the budget.';
  END IF;

  IF COALESCE(v_tx.subtitle, '') ILIKE '%(Refunded%'
     OR EXISTS (
       SELECT 1
       FROM public.transactions
       WHERE reference LIKE 'REFUND-%'
         AND vendor_reference = v_tx.reference
     ) THEN
    RAISE EXCEPTION 'This transaction has already been refunded.';
  END IF;

  IF v_tx.amount >= 0 THEN
    RAISE EXCEPTION 'Only debit transactions can be refunded.';
  END IF;
  IF v_amount > abs(v_tx.amount) THEN
    RAISE EXCEPTION 'Refund amount cannot exceed original transaction debit.';
  END IF;

  SELECT wallet_balance, COALESCE(cashback_balance, 0.00)
    INTO v_current_balance, v_current_cashback
  FROM public.profiles
  WHERE id = p_user_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'User profile not found.';
  END IF;
  v_new_balance := v_current_balance + v_amount;

  -- Compute earned cashback to claw back (bounded by user's current cashback balance)
  SELECT COALESCE(SUM(cashback_change), 0.00) INTO v_earned_cb
  FROM public.loyalty_ledgers
  WHERE transaction_id = p_transaction_id
    AND type = 'earn_cashback'
    AND cashback_change > 0;

  IF v_earned_cb > 0 AND NOT EXISTS (
    SELECT 1 FROM public.loyalty_ledgers
    WHERE transaction_id = p_transaction_id AND type = 'clawback_cashback'
  ) THEN
    v_clawback := LEAST(v_earned_cb, v_current_cashback);
  END IF;

  UPDATE public.profiles
  SET wallet_balance = v_new_balance,
      cashback_balance = GREATEST(v_current_cashback - v_clawback, 0.00),
      updated_at = NOW()
  WHERE id = p_user_id;

  IF v_clawback > 0 THEN
    INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
    VALUES (p_user_id, p_transaction_id, 0, -v_clawback, 'clawback_cashback', 'Cashback reversed on refunded transaction ' || v_tx.reference);
  END IF;

  UPDATE public.transactions
  SET status = 'failed',
      subtitle = COALESCE(subtitle, '') || ' (Refunded ₦' || v_amount::text || ')'
  WHERE id = p_transaction_id;

  INSERT INTO public.transactions (
    profile_id, title, subtitle, amount, category, status, reference, provider, vendor_reference
  )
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
      notes = COALESCE(notes || '; ', '') || 'Reversed by admin refund' ||
        CASE WHEN v_clawback > 0 THEN ' (cashback clawed back: ₦' || v_clawback::text || ')' ELSE '' END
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
    0.00, -v_clawback, 0.00, 0.00,
    'matched', 'Refund reversal for ' || v_tx.reference || ' (reversed profit: ₦' || COALESCE(v_orig_profit, 0.00)::text || ')'
  )
  ON CONFLICT (transaction_id, entry_type) DO NOTHING;

  INSERT INTO public.notifications (profile_id, title, body, category, is_read)
  VALUES (
    p_user_id,
    'Refund Issued',
    '₦' || to_char(v_amount, 'FM999,999,990.00') || ' has been refunded to your wallet for ' ||
      COALESCE(v_tx.title, 'transaction') || ' (' || v_tx.reference || ').',
    'transactions',
    false
  );

  RETURN jsonb_build_object(
    'success', true,
    'previous_balance', v_current_balance,
    'new_balance', v_new_balance,
    'cashback_clawed_back', v_clawback,
    'refund_transaction_id', v_refund_tx_id
  );
END;
$function$;

-- ---------------------------------------------------------------------------
-- 9. Service-role-only RPCs for vtpass Edge Function debit-then-vend
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.server_debit_and_log_bill(
  p_user_id uuid,
  p_amount numeric,
  p_base_amount numeric,
  p_service_name text,
  p_bill_details text,
  p_gateway text,
  p_reference text,
  p_cashback_applied numeric DEFAULT 0,
  p_service_type text DEFAULT NULL::text,
  p_provider_name text DEFAULT NULL::text,
  p_package_code text DEFAULT NULL::text
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_profile record;
  v_amount numeric(15,2);
  v_base_cost numeric(15,2);
  v_markup numeric(15,2);
  v_cb_used numeric(15,2) := 0;
  v_wallet_debit numeric(15,2);
  v_tx_id uuid;
BEGIN
  IF p_user_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Target user required.');
  END IF;
  IF p_amount IS NULL OR p_amount = 'NaN'::numeric OR p_amount <= 0 OR p_amount > 50000000 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid amount.');
  END IF;
  IF p_reference IS NULL OR btrim(p_reference) = '' THEN
    RETURN jsonb_build_object('success', false, 'message', 'Reference is required.');
  END IF;
  IF EXISTS (SELECT 1 FROM public.transactions WHERE reference = btrim(p_reference)) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Duplicate request reference.');
  END IF;

  v_amount := round(p_amount, 2);
  v_base_cost := LEAST(GREATEST(round(COALESCE(p_base_amount, v_amount), 2), 0.00), v_amount);
  v_markup := round(v_amount - v_base_cost, 2);

  SELECT * INTO v_profile FROM public.profiles WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Profile not found.');
  END IF;
  IF v_profile.account_status IN ('frozen', 'restricted', 'under_review') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Account is restricted for security review.');
  END IF;

  v_cb_used := LEAST(GREATEST(round(COALESCE(p_cashback_applied, 0), 2), 0.00), COALESCE(v_profile.cashback_balance, 0.00), v_amount);
  v_wallet_debit := v_amount - v_cb_used;

  IF v_profile.wallet_balance < v_wallet_debit THEN
    RETURN jsonb_build_object('success', false, 'message', 'Insufficient wallet balance.');
  END IF;

  UPDATE public.profiles
  SET wallet_balance = wallet_balance - v_wallet_debit,
      cashback_balance = cashback_balance - v_cb_used,
      updated_at = NOW()
  WHERE id = p_user_id;

  INSERT INTO public.transactions (
    profile_id, title, subtitle, amount, category, status,
    reference, provider, vendor_reference, server_debited
  )
  VALUES (
    p_user_id, p_service_name, p_bill_details, -v_amount, 'bills', 'pending',
    btrim(p_reference), p_gateway, btrim(p_reference), true
  )
  RETURNING id INTO v_tx_id;

  IF v_cb_used > 0 THEN
    INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
    VALUES (p_user_id, v_tx_id, 0, -v_cb_used, 'spend_cashback', 'Applied cashback on ' || p_service_name);
  END IF;

  INSERT INTO public.settlement_ledger (
    transaction_id, user_id, entry_type, provider_code,
    intake_amount, expected_paystack_settlement, vtpass_cost,
    markup_amount, cashback_cost, gateway_fee, net_profit,
    reconciliation_status, notes
  )
  VALUES (
    v_tx_id, p_user_id, 'bill_sale', lower(COALESCE(p_gateway, 'clubkonnect')),
    v_amount, v_amount, v_base_cost,
    v_markup, 0.00, 0.00, v_markup,
    'pending', 'Server-side atomic pre-vend debit'
  )
  ON CONFLICT (transaction_id, entry_type) DO NOTHING;

  RETURN jsonb_build_object(
    'success', true,
    'transaction_id', v_tx_id,
    'wallet_debited', v_wallet_debit,
    'cashback_used', v_cb_used,
    'amount', v_amount,
    'base_cost', v_base_cost
  );
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.server_debit_and_log_bill(
  uuid, numeric, numeric, text, text, text, text, numeric, text, text, text
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.server_debit_and_log_bill(
  uuid, numeric, numeric, text, text, text, text, numeric, text, text, text
) TO service_role;

CREATE OR REPLACE FUNCTION public.server_finalize_bill(
  p_transaction_id uuid,
  p_vendor_reference text,
  p_gateway text,
  p_service_type text,
  p_provider_name text,
  p_package_code text,
  p_base_amount numeric,
  p_token text DEFAULT NULL::text
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_tx record;
  v_amount numeric(15,2);
  v_base_cost numeric(15,2);
  v_rule_cb_val numeric(15,2);
  v_rule_cb_type text := 'fixed';
  v_earned_cb numeric(15,2) := 0;
  v_gateway_norm text;
  v_service_norm text;
  v_pkg_norm text;
BEGIN
  SELECT * INTO v_tx FROM public.transactions WHERE id = p_transaction_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Transaction not found.');
  END IF;
  IF v_tx.status = 'success' THEN
    RETURN jsonb_build_object('success', true, 'already_finalized', true, 'cashback_earned', 0);
  END IF;

  v_amount := abs(v_tx.amount);
  v_base_cost := LEAST(GREATEST(round(COALESCE(p_base_amount, v_amount), 2), 0.00), v_amount);

  UPDATE public.transactions
  SET status = 'success',
      vendor_reference = COALESCE(NULLIF(btrim(p_vendor_reference), ''), vendor_reference),
      subtitle = CASE
        WHEN p_token IS NOT NULL AND btrim(p_token) <> ''
          THEN COALESCE(subtitle, '') || ' • Token: ' || btrim(p_token)
        ELSE subtitle
      END
  WHERE id = p_transaction_id;

  IF p_service_type IS NOT NULL AND v_amount >= 1.00 THEN
    v_gateway_norm := lower(COALESCE(p_gateway, 'clubkonnect'));
    v_service_norm := lower(COALESCE(p_provider_name, '*'));
    v_pkg_norm := COALESCE(NULLIF(trim(p_package_code), ''), '*');
    SELECT r.cashback_amount, COALESCE(r.cashback_type, 'fixed')
      INTO v_rule_cb_val, v_rule_cb_type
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

    IF v_rule_cb_type = 'percentage' THEN
      v_earned_cb := ROUND(v_base_cost * LEAST(GREATEST(COALESCE(v_rule_cb_val, 0.00), 0.00), 50.00) / 100.0, 2);
    ELSE
      v_earned_cb := GREATEST(COALESCE(v_rule_cb_val, 0.00), 0.00);
    END IF;
    v_earned_cb := LEAST(v_earned_cb, v_amount);

    IF v_earned_cb > 0 THEN
      UPDATE public.profiles
      SET cashback_balance = cashback_balance + v_earned_cb, updated_at = NOW()
      WHERE id = v_tx.profile_id;
      INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
      VALUES (v_tx.profile_id, p_transaction_id, 0, v_earned_cb, 'earn_cashback', 'Cashback earned on ' || v_tx.title);
    END IF;
  END IF;

  UPDATE public.settlement_ledger
  SET cashback_cost = v_earned_cb,
      net_profit = round((v_amount - v_base_cost) - v_earned_cb, 2),
      reconciliation_status = 'matched'
  WHERE transaction_id = p_transaction_id AND entry_type = 'bill_sale';

  RETURN jsonb_build_object('success', true, 'cashback_earned', v_earned_cb);
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.server_finalize_bill(
  uuid, text, text, text, text, text, numeric, text
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.server_finalize_bill(
  uuid, text, text, text, text, text, numeric, text
) TO service_role;

CREATE OR REPLACE FUNCTION public.server_refund_failed_bill(
  p_transaction_id uuid,
  p_reason text
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_tx record;
  v_cb_used numeric(15,2) := 0;
  v_wallet_refund numeric(15,2);
  v_refund_tx_id uuid;
BEGIN
  SELECT * INTO v_tx FROM public.transactions WHERE id = p_transaction_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Transaction not found.');
  END IF;
  IF NOT v_tx.server_debited OR v_tx.status <> 'pending' THEN
    RETURN jsonb_build_object('success', false, 'message', 'Transaction not eligible for auto-reversal.');
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.transactions
    WHERE reference LIKE 'AUTOREV-%' AND vendor_reference = v_tx.reference
  ) THEN
    RETURN jsonb_build_object('success', true, 'already_refunded', true);
  END IF;

  SELECT COALESCE(ABS(SUM(cashback_change)), 0.00) INTO v_cb_used
  FROM public.loyalty_ledgers
  WHERE transaction_id = p_transaction_id AND type = 'spend_cashback';

  v_wallet_refund := GREATEST(abs(v_tx.amount) - v_cb_used, 0.00);

  UPDATE public.profiles
  SET wallet_balance = wallet_balance + v_wallet_refund,
      cashback_balance = cashback_balance + v_cb_used,
      updated_at = NOW()
  WHERE id = v_tx.profile_id;

  UPDATE public.transactions
  SET status = 'failed',
      subtitle = COALESCE(subtitle, '') || ' (Auto-reversed: ' || left(COALESCE(p_reason, 'Provider declined'), 120) || ')'
  WHERE id = p_transaction_id;

  INSERT INTO public.transactions (
    profile_id, title, subtitle, amount, category, status, reference, provider, vendor_reference
  )
  VALUES (
    v_tx.profile_id,
    'Auto-Reversal: ' || COALESCE(v_tx.title, 'Bill'),
    'Instant reversal for failed bill ' || v_tx.reference,
    v_wallet_refund, 'wallet', 'success',
    'AUTOREV-' || extract(epoch from now())::bigint || '-' || floor(random() * 8999 + 1000)::text,
    'System', v_tx.reference
  )
  RETURNING id INTO v_refund_tx_id;

  UPDATE public.settlement_ledger
  SET net_profit = 0.00,
      reconciliation_status = 'matched',
      notes = COALESCE(notes || '; ', '') || 'Auto-reversed on definitive provider failure'
  WHERE transaction_id = p_transaction_id;

  RETURN jsonb_build_object('success', true, 'wallet_refunded', v_wallet_refund, 'cashback_refunded', v_cb_used, 'refund_tx_id', v_refund_tx_id);
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.server_refund_failed_bill(uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.server_refund_failed_bill(uuid, text) TO service_role;

-- ---------------------------------------------------------------------------
-- 10. Bonus Balance & Unlock Rules Vault
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.bonus_unlock_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  title text NOT NULL,
  bonus_granted numeric(15,2) NOT NULL DEFAULT 0.00 CHECK (bonus_granted >= 0),
  rule_type text NOT NULL CHECK (rule_type IN ('aggregation', 'one_time')),
  action_type text NOT NULL CHECK (action_type IN ('funding', 'airtime', 'data', 'electricity', 'cable', 'any_bill')),
  target_amount numeric(15,2) NOT NULL CHECK (target_amount > 0),
  current_amount numeric(15,2) NOT NULL DEFAULT 0.00 CHECK (current_amount >= 0),
  unlock_amount numeric(15,2) NOT NULL CHECK (unlock_amount > 0),
  unlocked_actual numeric(15,2) NOT NULL DEFAULT 0.00 CHECK (unlocked_actual >= 0),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'completed', 'cancelled')),
  notes text,
  completed_at timestamptz,
  celebrated_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_bonus_unlock_rules_profile_status
  ON public.bonus_unlock_rules (profile_id, status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_bonus_unlock_rules_uncelebrated
  ON public.bonus_unlock_rules (profile_id)
  WHERE status = 'completed' AND celebrated_at IS NULL;

CREATE TABLE IF NOT EXISTS public.bonus_rule_progress_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  rule_id uuid NOT NULL REFERENCES public.bonus_unlock_rules(id) ON DELETE CASCADE,
  transaction_id uuid NOT NULL REFERENCES public.transactions(id) ON DELETE CASCADE,
  counted_amount numeric(15,2) NOT NULL CHECK (counted_amount >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (rule_id, transaction_id)
);

CREATE INDEX IF NOT EXISTS idx_bonus_progress_events_rule
  ON public.bonus_rule_progress_events (rule_id);

ALTER TABLE public.bonus_unlock_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bonus_rule_progress_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view own bonus rules" ON public.bonus_unlock_rules;
CREATE POLICY "Users can view own bonus rules"
  ON public.bonus_unlock_rules
  FOR SELECT
  TO authenticated
  USING (profile_id = (SELECT auth.uid()) OR public.is_staff((SELECT auth.uid())));

DROP POLICY IF EXISTS "Admins can manage bonus rules" ON public.bonus_unlock_rules;
CREATE POLICY "Admins can manage bonus rules"
  ON public.bonus_unlock_rules
  FOR ALL
  TO authenticated
  USING (public.is_admin((SELECT auth.uid())))
  WITH CHECK (public.is_admin((SELECT auth.uid())));

DROP POLICY IF EXISTS "Users can view own bonus progress events" ON public.bonus_rule_progress_events;
CREATE POLICY "Users can view own bonus progress events"
  ON public.bonus_rule_progress_events
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.bonus_unlock_rules r
      WHERE r.id = rule_id
        AND (r.profile_id = (SELECT auth.uid()) OR public.is_staff((SELECT auth.uid())))
    )
  );

-- Enable Realtime on bonus_unlock_rules so dashboard updates & confetti modal pop instantaneously
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'bonus_unlock_rules'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.bonus_unlock_rules;
  END IF;
END $$;

-- Classify a transaction into a bonus action bucket
CREATE OR REPLACE FUNCTION public._classify_tx_bonus_action(
  p_title text,
  p_category text,
  p_amount numeric,
  p_reference text
)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
DECLARE
  v_title text := lower(COALESCE(p_title, ''));
  v_ref text := upper(COALESCE(p_reference, ''));
BEGIN
  IF p_amount > 0 AND p_category = 'wallet' THEN
    IF v_ref LIKE 'REFUND-%'
       OR v_ref LIKE 'AUTOREV-%'
       OR v_title LIKE 'refund:%'
       OR v_title LIKE 'auto-reversal:%'
       OR v_title LIKE 'bonus%'
       OR v_title LIKE 'admin credit%' THEN
      RETURN NULL;
    END IF;
    RETURN 'funding';
  END IF;

  IF p_amount < 0 AND p_category = 'bills' THEN
    IF v_title LIKE '%airtime%' THEN
      RETURN 'airtime';
    ELSIF v_title LIKE '%data%' OR v_title LIKE '%smile%' OR v_title LIKE '%bundle%' THEN
      RETURN 'data';
    ELSIF v_title LIKE '%electric%'
       OR v_title LIKE '%power%'
       OR v_title LIKE '%meter%'
       OR v_title LIKE '%disco%'
       OR v_title LIKE '%ikedc%'
       OR v_title LIKE '%ekedc%'
       OR v_title LIKE '%aedc%'
       OR v_title LIKE '%kedc%'
       OR v_title LIKE '%phed%'
       OR v_title LIKE '%jed%'
       OR v_title LIKE '%ibedc%'
       OR v_title LIKE '%eedc%'
       OR v_title LIKE '%bedc%'
       OR v_title LIKE '%yedc%'
       OR v_title LIKE '%aba%' THEN
      RETURN 'electricity';
    ELSIF v_title LIKE '%dstv%'
       OR v_title LIKE '%gotv%'
       OR v_title LIKE '%startimes%'
       OR v_title LIKE '%cable%'
       OR v_title LIKE '% tv%' THEN
      RETURN 'cable';
    ELSE
      RETURN 'other_bill';
    END IF;
  END IF;

  RETURN NULL;
END;
$function$;

-- Trigger evaluating active unlock rules whenever a transaction becomes 'success'
CREATE OR REPLACE FUNCTION public._trg_evaluate_bonus_rules()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_action text;
  v_abs_amt numeric(15,2);
  v_rule record;
  v_inserted_id uuid;
  v_new_current numeric(15,2);
  v_bonus_bal numeric(15,2);
  v_unlock numeric(15,2);
  v_rule_total_unlocked numeric(15,2) := 0;
BEGIN
  IF NEW.status <> 'success' THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'UPDATE' AND OLD.status = 'success' THEN
    RETURN NEW;
  END IF;

  v_action := public._classify_tx_bonus_action(NEW.title, NEW.category, NEW.amount, NEW.reference);
  IF v_action IS NULL THEN
    RETURN NEW;
  END IF;
  v_abs_amt := round(abs(NEW.amount), 2);
  IF v_abs_amt <= 0 THEN
    RETURN NEW;
  END IF;

  -- Fast exit if user has no active matching rules
  IF NOT EXISTS (
    SELECT 1 FROM public.bonus_unlock_rules
    WHERE profile_id = NEW.profile_id
      AND status = 'active'
      AND (action_type = v_action OR (action_type = 'any_bill' AND v_action <> 'funding'))
  ) THEN
    RETURN NEW;
  END IF;

  FOR v_rule IN
    SELECT * FROM public.bonus_unlock_rules
    WHERE profile_id = NEW.profile_id
      AND status = 'active'
      AND (action_type = v_action OR (action_type = 'any_bill' AND v_action <> 'funding'))
    ORDER BY created_at ASC
    FOR UPDATE
  LOOP
    -- One-time rules only count when a single transaction hits target_amount
    IF v_rule.rule_type = 'one_time' AND v_abs_amt < v_rule.target_amount THEN
      CONTINUE;
    END IF;

    -- Idempotency check: never count the same transaction twice against a rule
    v_inserted_id := NULL;
    INSERT INTO public.bonus_rule_progress_events (rule_id, transaction_id, counted_amount)
    VALUES (v_rule.id, NEW.id, v_abs_amt)
    ON CONFLICT (rule_id, transaction_id) DO NOTHING
    RETURNING id INTO v_inserted_id;

    IF v_inserted_id IS NULL THEN
      CONTINUE;
    END IF;

    IF v_rule.rule_type = 'one_time' THEN
      v_new_current := v_rule.target_amount;
    ELSE
      v_new_current := LEAST(v_rule.target_amount, round(v_rule.current_amount + v_abs_amt, 2));
    END IF;

    IF v_new_current >= v_rule.target_amount THEN
      SELECT COALESCE(bonus_balance, 0.00) INTO v_bonus_bal
      FROM public.profiles
      WHERE id = NEW.profile_id
      FOR UPDATE;

      v_unlock := LEAST(v_rule.unlock_amount, GREATEST(v_bonus_bal, 0.00));

      IF v_unlock > 0 THEN
        UPDATE public.profiles
        SET bonus_balance = GREATEST(bonus_balance - v_unlock, 0.00),
            cashback_balance = cashback_balance + v_unlock,
            updated_at = NOW()
        WHERE id = NEW.profile_id;

        INSERT INTO public.loyalty_ledgers (
          profile_id, transaction_id, points_change, cashback_change, type, description
        )
        VALUES (
          NEW.profile_id,
          NEW.id,
          0,
          v_unlock,
          'bonus_unlock',
          'Bonus unlocked to cashback: ' || v_rule.title
        );
      END IF;

      UPDATE public.bonus_unlock_rules
      SET current_amount = v_rule.target_amount,
          unlocked_actual = v_unlock,
          status = 'completed',
          completed_at = NOW(),
          celebrated_at = NULL,
          updated_at = NOW()
      WHERE id = v_rule.id;

      INSERT INTO public.notifications (profile_id, title, body, category, is_read)
      VALUES (
        NEW.profile_id,
        'Bonus Unlocked!',
        'Congrats! You unlocked ₦' || to_char(v_unlock, 'FM999,999,990.00') ||
          ' into your Cashback Balance for completing "' || v_rule.title || '".',
        'rewards',
        false
      );

      v_rule_total_unlocked := v_rule_total_unlocked + v_unlock;
    ELSE
      UPDATE public.bonus_unlock_rules
      SET current_amount = v_new_current,
          updated_at = NOW()
      WHERE id = v_rule.id;
    END IF;
  END LOOP;

  RETURN NEW;
END;
$function$;

REVOKE EXECUTE ON FUNCTION public._trg_evaluate_bonus_rules() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_evaluate_bonus_rules ON public.transactions;
CREATE TRIGGER trg_evaluate_bonus_rules
  AFTER INSERT OR UPDATE OF status ON public.transactions
  FOR EACH ROW
  EXECUTE FUNCTION public._trg_evaluate_bonus_rules();

-- Admin RPC: grant bonus balance + 1 or more unlock rules atomically
CREATE OR REPLACE FUNCTION public.admin_grant_bonus(
  p_user_id uuid,
  p_bonus_amount numeric,
  p_reason text DEFAULT NULL::text,
  p_rules jsonb DEFAULT '[]'::jsonb
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_admin_id uuid := auth.uid();
  v_bonus numeric(15,2);
  v_rule jsonb;
  v_rule_type text;
  v_action_type text;
  v_target numeric(15,2);
  v_unlock numeric(15,2);
  v_title text;
  v_rules_created int := 0;
  v_new_bonus_bal numeric(15,2);
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin(v_admin_id) THEN
    RAISE EXCEPTION 'Unauthorized: Only administrators can grant bonuses.';
  END IF;
  IF p_user_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Target user ID required.');
  END IF;
  v_bonus := round(GREATEST(COALESCE(p_bonus_amount, 0), 0), 2);
  IF v_bonus <= 0 AND (p_rules IS NULL OR jsonb_typeof(p_rules) <> 'array' OR jsonb_array_length(p_rules) = 0) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Provide a bonus amount or at least one unlock rule.');
  END IF;

  SELECT bonus_balance INTO v_new_bonus_bal
  FROM public.profiles
  WHERE id = p_user_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Target user profile not found.');
  END IF;

  IF v_bonus > 0 THEN
    UPDATE public.profiles
    SET bonus_balance = bonus_balance + v_bonus,
        updated_at = NOW()
    WHERE id = p_user_id
    RETURNING bonus_balance INTO v_new_bonus_bal;
  END IF;

  IF p_rules IS NOT NULL AND jsonb_typeof(p_rules) = 'array' THEN
    FOR v_rule IN SELECT * FROM jsonb_array_elements(p_rules) LOOP
      v_rule_type := lower(btrim(COALESCE(v_rule->>'rule_type', 'aggregation')));
      v_action_type := lower(btrim(COALESCE(v_rule->>'action_type', 'funding')));
      v_target := round(COALESCE((v_rule->>'target_amount')::numeric, 0), 2);
      v_unlock := round(COALESCE((v_rule->>'unlock_amount')::numeric, 0), 2);
      v_title := NULLIF(btrim(COALESCE(v_rule->>'title', '')), '');

      IF v_rule_type NOT IN ('aggregation', 'one_time') THEN
        RAISE EXCEPTION 'Invalid rule_type: %', v_rule_type;
      END IF;
      IF v_action_type NOT IN ('funding', 'airtime', 'data', 'electricity', 'cable', 'any_bill') THEN
        RAISE EXCEPTION 'Invalid action_type: %', v_action_type;
      END IF;
      IF v_target <= 0 OR v_unlock <= 0 THEN
        RAISE EXCEPTION 'Rule target_amount and unlock_amount must be greater than zero.';
      END IF;

      IF v_title IS NULL THEN
        v_title := initcap(replace(v_action_type, '_', ' ')) ||
          CASE WHEN v_rule_type = 'one_time' THEN ' (One-Time)' ELSE ' (Cumulative)' END ||
          ' ₦' || to_char(v_target, 'FM999,999,990');
      END IF;

      INSERT INTO public.bonus_unlock_rules (
        profile_id, created_by, title, bonus_granted, rule_type,
        action_type, target_amount, unlock_amount, notes
      )
      VALUES (
        p_user_id, v_admin_id, v_title, v_bonus, v_rule_type,
        v_action_type, v_target, v_unlock, NULLIF(btrim(COALESCE(p_reason, '')), '')
      );
      v_rules_created := v_rules_created + 1;
    END LOOP;
  END IF;

  INSERT INTO public.notifications (profile_id, title, body, category, is_read)
  VALUES (
    p_user_id,
    'Bonus Balance Added!',
    CASE
      WHEN v_bonus > 0 AND v_rules_created > 0
        THEN '₦' || to_char(v_bonus, 'FM999,999,990.00') || ' was added to your Bonus Balance with ' || v_rules_created || ' unlock rule(s). Tap Bonus Balance to track progress!'
      WHEN v_bonus > 0
        THEN '₦' || to_char(v_bonus, 'FM999,999,990.00') || ' was added to your Bonus Balance.'
      ELSE v_rules_created || ' new bonus unlock rule(s) added to your Bonus Balance!'
    END,
    'promotions',
    false
  );

  RETURN jsonb_build_object(
    'success', true,
    'bonus_added', v_bonus,
    'new_bonus_balance', v_new_bonus_bal,
    'rules_created', v_rules_created
  );
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.admin_grant_bonus(uuid, numeric, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_grant_bonus(uuid, numeric, text, jsonb) TO authenticated, service_role;

-- Customer RPC: mark completed bonus rules as celebrated after confetti modal closes
CREATE OR REPLACE FUNCTION public.mark_bonus_rules_celebrated(p_rule_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_count int := 0;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;
  UPDATE public.bonus_unlock_rules
  SET celebrated_at = NOW(), updated_at = NOW()
  WHERE profile_id = v_uid
    AND status = 'completed'
    AND celebrated_at IS NULL
    AND id = ANY(COALESCE(p_rule_ids, ARRAY[]::uuid[]));
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN jsonb_build_object('success', true, 'updated', v_count);
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.mark_bonus_rules_celebrated(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_bonus_rules_celebrated(uuid[]) TO authenticated, service_role;

-- Admin RPC: cancel an active bonus rule
CREATE OR REPLACE FUNCTION public.admin_cancel_bonus_rule(p_rule_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_admin_id uuid := auth.uid();
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin(v_admin_id) THEN
    RAISE EXCEPTION 'Unauthorized: Only administrators can cancel bonus rules.';
  END IF;
  UPDATE public.bonus_unlock_rules
  SET status = 'cancelled', updated_at = NOW()
  WHERE id = p_rule_id AND status = 'active';
  RETURN jsonb_build_object('success', FOUND);
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.admin_cancel_bonus_rule(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_cancel_bonus_rule(uuid) TO authenticated, service_role;
