-- Customer-safe receipt breakdown RPC.
-- Strictly verifies ownership (auth.uid() = profile_id OR is_staff(auth.uid())).
-- Never exposes internal vendor cost, markup, or business net profit.

CREATE OR REPLACE FUNCTION public.get_receipt_breakdown(p_tx_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_tx record;
  v_profile record;
  v_cb_applied numeric(15,2) := 0.00;
  v_cb_earned numeric(15,2) := 0.00;
  v_gateway_fee numeric(15,2) := 0.00;
  v_gross_deposit numeric(15,2) := NULL;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Authentication required.');
  END IF;

  SELECT * INTO v_tx
  FROM public.transactions
  WHERE id = p_tx_id;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Transaction not found.');
  END IF;

  IF v_tx.profile_id <> v_uid AND NOT public.is_staff(v_uid) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Unauthorized.');
  END IF;

  SELECT full_name, phone_number, email, kyc_verified
    INTO v_profile
  FROM public.profiles
  WHERE id = v_tx.profile_id;

  SELECT
    COALESCE(SUM(ABS(cashback_change)) FILTER (WHERE type = 'spend_cashback'), 0.00),
    COALESCE(SUM(cashback_change) FILTER (WHERE type = 'earn_cashback'), 0.00)
    INTO v_cb_applied, v_cb_earned
  FROM public.loyalty_ledgers
  WHERE transaction_id = p_tx_id;

  IF v_tx.category = 'wallet' AND v_tx.amount > 0 THEN
    SELECT COALESCE(gateway_fee, 0.00), intake_amount
      INTO v_gateway_fee, v_gross_deposit
    FROM public.settlement_ledger
    WHERE transaction_id = p_tx_id AND entry_type = 'deposit'
    LIMIT 1;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'account_holder_name', COALESCE(NULLIF(trim(v_profile.full_name), ''), 'PayLenze Customer'),
    'wallet_id', COALESCE(v_profile.phone_number, ''),
    'email', COALESCE(v_profile.email, ''),
    'kyc_verified', COALESCE(v_profile.kyc_verified, false),
    'cashback_applied', ROUND(v_cb_applied, 2),
    'cashback_earned', ROUND(v_cb_earned, 2),
    'gateway_fee', ROUND(COALESCE(v_gateway_fee, 0.00), 2),
    'gross_deposit_amount', CASE WHEN v_gross_deposit IS NOT NULL THEN ROUND(v_gross_deposit, 2) ELSE NULL END
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_receipt_breakdown(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_receipt_breakdown(uuid) TO authenticated;
