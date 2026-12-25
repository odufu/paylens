-- Deduct Paystack processing fee on deposit so wallet balance = gross funded - Paystack fee
-- Drops old 6-arg signature to prevent PostgREST overload ambiguity.
DROP FUNCTION IF EXISTS public.credit_user_wallet(uuid, numeric, text, text, text, text);

CREATE OR REPLACE FUNCTION public.credit_user_wallet(
  target_user_id uuid,
  amount_to_credit numeric,
  tx_reference text,
  p_sender_name text DEFAULT NULL::text,
  p_sender_bank text DEFAULT NULL::text,
  p_provider text DEFAULT 'Paystack'::text,
  p_gateway_fee numeric DEFAULT NULL::numeric
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_profile record;
  v_gross numeric(15,2);
  v_fee numeric(15,2) := 0.00;
  v_net_credit numeric(15,2);
  v_fee_source text;
  v_new_balance numeric(15,2);
  v_match_score numeric(4,2) := NULL;
  v_min_score numeric(4,2) := 0.50;
  v_is_third_party boolean := false;
  v_email_local text;
  v_email_mismatch boolean := false;
  v_kyc_name text;
  v_tx_id uuid;
BEGIN
  IF amount_to_credit IS NULL OR amount_to_credit = 'NaN'::numeric OR amount_to_credit <= 0 THEN
    RAISE EXCEPTION 'Amount to credit must be greater than zero.';
  END IF;

  IF EXISTS (SELECT 1 FROM public.transactions WHERE reference = tx_reference) THEN
    SELECT wallet_balance INTO v_new_balance FROM public.profiles WHERE id = target_user_id;
    RETURN jsonb_build_object('success', true, 'duplicate', true, 'balance', v_new_balance);
  END IF;

  v_gross := round(amount_to_credit, 2);

  -- Prefer exact fee returned by Paystack /transaction/verify; fallback to Paystack NG tariff
  IF p_gateway_fee IS NOT NULL AND p_gateway_fee <> 'NaN'::numeric AND p_gateway_fee >= 0 THEN
    v_fee := round(LEAST(p_gateway_fee, GREATEST(v_gross - 0.01, 0.00)), 2);
    v_fee_source := 'actual';
  ELSE
    v_fee := LEAST(
      ROUND(v_gross * 0.015, 2) + CASE WHEN v_gross >= 2500 THEN 100.00 ELSE 0.00 END,
      2000.00
    );
    v_fee := LEAST(v_fee, GREATEST(v_gross - 0.01, 0.00));
    v_fee_source := 'estimated';
  END IF;

  v_net_credit := round(v_gross - v_fee, 2);
  IF v_net_credit <= 0 THEN
    RAISE EXCEPTION 'Net deposit amount after gateway fee must be greater than zero.';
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

  v_new_balance := round(v_profile.wallet_balance + v_net_credit, 2);
  UPDATE public.profiles
  SET wallet_balance = v_new_balance,
      first_funded_at = COALESCE(first_funded_at, NOW()),
      last_deposit_at = NOW(),
      risk_score = LEAST(100, risk_score + (CASE WHEN v_is_third_party THEN 15 ELSE 0 END) + (CASE WHEN v_is_third_party AND v_email_mismatch THEN 10 ELSE 0 END)),
      updated_at = NOW()
  WHERE id = target_user_id;

  -- Fraud signal records the true gross inflow sent by the payer
  INSERT INTO public.deposit_signals (profile_id, reference, amount, sender_name, sender_bank, provider, name_match_score, is_third_party, email_name_mismatch)
  VALUES (target_user_id, tx_reference, v_gross, p_sender_name, p_sender_bank, p_provider, v_match_score, v_is_third_party, v_email_mismatch)
  ON CONFLICT (reference) DO NOTHING;

  IF v_is_third_party THEN
    INSERT INTO public.risk_events (profile_id, rule_code, severity, decision, details)
    VALUES (
      target_user_id,
      CASE WHEN v_email_mismatch THEN 'THIRD_PARTY_INFLOW_EMAIL_MISMATCH' ELSE 'THIRD_PARTY_INFLOW' END,
      CASE WHEN v_email_mismatch THEN 'high' ELSE 'low' END,
      'allow',
      jsonb_build_object('reference', tx_reference, 'gross_amount', v_gross, 'gateway_fee', v_fee, 'net_credited', v_net_credit, 'sender_name', p_sender_name, 'kyc_name', v_kyc_name, 'name_match_score', v_match_score, 'email_name_mismatch', v_email_mismatch)
    );
  END IF;

  -- Transaction amount equals net wallet credit so sum(transactions) == wallet_balance
  INSERT INTO public.transactions (profile_id, title, subtitle, amount, category, status, reference, provider)
  VALUES (
    target_user_id,
    'Wallet Funding',
    COALESCE(p_provider, 'Paystack') || ' deposit: ₦' || to_char(v_gross, 'FM999,999,990.00')
      || ' − ₦' || to_char(v_fee, 'FM999,999,990.00') || ' fee (' || tx_reference || ')',
    v_net_credit,
    'wallet',
    'success',
    tx_reference,
    COALESCE(p_provider, 'Paystack')
  )
  RETURNING id INTO v_tx_id;

  INSERT INTO public.settlement_ledger (
    transaction_id, user_id, entry_type, provider_code,
    intake_amount, expected_paystack_settlement, vtpass_cost,
    markup_amount, cashback_cost, gateway_fee, net_profit,
    reconciliation_status, notes
  )
  VALUES (
    v_tx_id, target_user_id, 'deposit', lower(COALESCE(p_provider, 'paystack')),
    v_gross, v_net_credit, NULL,
    0.00, 0.00, v_fee, 0.00,
    CASE WHEN v_fee_source = 'actual' THEN 'matched' ELSE 'pending' END,
    'Gross ₦' || to_char(v_gross, 'FM999,999,990.00')
      || ' − ' || v_fee_source || ' Paystack fee ₦' || to_char(v_fee, 'FM999,999,990.00')
      || ' = Net ₦' || to_char(v_net_credit, 'FM999,999,990.00') || ' credited'
  )
  ON CONFLICT (transaction_id, entry_type) DO NOTHING;

  RETURN jsonb_build_object(
    'success', true,
    'duplicate', false,
    'gross_amount', v_gross,
    'gateway_fee', v_fee,
    'fee_source', v_fee_source,
    'net_credited', v_net_credit,
    'previous_balance', v_profile.wallet_balance,
    'new_balance', v_new_balance,
    'is_third_party', v_is_third_party,
    'name_match_score', v_match_score
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.credit_user_wallet(uuid, numeric, text, text, text, text, numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.credit_user_wallet(uuid, numeric, text, text, text, text, numeric) TO service_role;

-- Avoid double-charging Paystack's 1.5% on bills now that it is deducted on deposit.
-- Keep 1.00% markup to cover the 1.00% cashback cost.
UPDATE public.package_pricing_rules
SET markup_type = 'percentage',
    markup_value = 1.00,
    cashback_type = 'percentage',
    cashback_amount = 1.00,
    is_active = true,
    updated_at = NOW();

UPDATE public.provider_configs
SET admin_profit_margin_pct = 0.00,
    cashback_lensepoints_pct = 1.00,
    updated_at = NOW();
