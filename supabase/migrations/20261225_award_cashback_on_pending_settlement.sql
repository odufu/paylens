-- Idempotently award cashback when a previously-pending bill settles as 'success'
-- (e.g. via ClubKonnect/VTPass requery or webhook).
CREATE OR REPLACE FUNCTION public.award_pending_bill_cashback(p_tx_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_tx record;
  v_ledger record;
  v_service_type text;
  v_gateway_norm text;
  v_service_norm text;
  v_base_cost numeric(15,2);
  v_rule_cb_val numeric(15,2);
  v_rule_cb_type text := 'fixed';
  v_earned_cashback numeric(15,2) := 0.00;
  v_title_lower text;
BEGIN
  IF auth.role() <> 'service_role' AND current_user NOT IN ('postgres', 'supabase_admin') THEN
    RAISE EXCEPTION 'Unauthorized: service_role only.';
  END IF;

  SELECT * INTO v_tx
  FROM public.transactions
  WHERE id = p_tx_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Transaction not found.');
  END IF;

  IF v_tx.status <> 'success' OR v_tx.category <> 'bills' OR v_tx.amount >= 0 THEN
    RETURN jsonb_build_object('success', false, 'skipped', true, 'reason', 'not_successful_bill');
  END IF;

  -- Strict idempotency: never award twice for the same transaction
  IF EXISTS (
    SELECT 1 FROM public.loyalty_ledgers
    WHERE transaction_id = p_tx_id AND type = 'earn_cashback'
  ) THEN
    RETURN jsonb_build_object('success', true, 'duplicate', true, 'cashback_earned', 0);
  END IF;

  v_title_lower := lower(COALESCE(v_tx.title, ''));
  v_service_type := CASE
    WHEN v_title_lower LIKE '%airtime%' THEN 'Airtime'
    WHEN v_title_lower LIKE '%smile%' THEN 'Smile'
    WHEN v_title_lower LIKE '%data%' THEN 'Data'
    WHEN v_title_lower LIKE '%electric%' OR v_title_lower LIKE '%meter%' OR v_title_lower LIKE '%disco%' THEN 'Electricity'
    WHEN v_title_lower LIKE '%dstv%' OR v_title_lower LIKE '%gotv%' OR v_title_lower LIKE '%startimes%' OR v_title_lower LIKE '%cable%' THEN 'Cable TV'
    WHEN v_title_lower LIKE '%bet%' OR v_title_lower LIKE '%sporty%' THEN 'Betting'
    WHEN v_title_lower LIKE '%waec%' THEN 'WAEC'
    WHEN v_title_lower LIKE '%jamb%' THEN 'JAMB'
    ELSE NULL
  END;

  IF v_service_type IS NULL THEN
    RETURN jsonb_build_object('success', false, 'skipped', true, 'reason', 'unknown_service_type');
  END IF;

  v_service_norm := CASE
    WHEN v_title_lower LIKE '%mtn%' THEN 'mtn'
    WHEN v_title_lower LIKE '%airtel%' THEN 'airtel'
    WHEN v_title_lower LIKE '%glo%' THEN 'glo'
    WHEN v_title_lower LIKE '%9mobile%' OR v_title_lower LIKE '%etisalat%' THEN '9mobile'
    WHEN v_title_lower LIKE '%smile%' THEN 'smile-direct'
    WHEN v_title_lower LIKE '%dstv%' THEN 'dstv'
    WHEN v_title_lower LIKE '%gotv%' THEN 'gotv'
    WHEN v_title_lower LIKE '%startimes%' THEN 'startimes'
    ELSE '*'
  END;

  SELECT * INTO v_ledger
  FROM public.settlement_ledger
  WHERE transaction_id = p_tx_id AND entry_type = 'bill_sale'
  LIMIT 1
  FOR UPDATE;

  v_gateway_norm := lower(COALESCE(v_ledger.provider_code, v_tx.provider, 'clubkonnect'));
  v_base_cost := COALESCE(NULLIF(v_ledger.vtpass_cost, 0), abs(v_tx.amount));

  SELECT r.cashback_amount, COALESCE(r.cashback_type, 'fixed')
    INTO v_rule_cb_val, v_rule_cb_type
  FROM public.package_pricing_rules r
  WHERE r.is_active = true
    AND lower(r.service_type) = lower(v_service_type)
    AND (lower(r.provider_code) = v_gateway_norm OR r.provider_code = '*')
    AND (lower(r.service_id) = v_service_norm OR r.service_id = '*')
    AND r.package_code = '*'
  ORDER BY
    (CASE WHEN lower(r.provider_code) = v_gateway_norm THEN 4 ELSE 0 END) +
    (CASE WHEN lower(r.service_id) = v_service_norm THEN 2 ELSE 0 END) DESC
  LIMIT 1;

  IF v_rule_cb_type = 'percentage' THEN
    v_earned_cashback := ROUND(v_base_cost * LEAST(GREATEST(COALESCE(v_rule_cb_val, 0.00), 0.00), 50.00) / 100.0, 2);
  ELSE
    v_earned_cashback := GREATEST(COALESCE(v_rule_cb_val, 0.00), 0.00);
  END IF;
  v_earned_cashback := LEAST(v_earned_cashback, abs(v_tx.amount));

  IF v_earned_cashback <= 0 THEN
    RETURN jsonb_build_object('success', true, 'cashback_earned', 0);
  END IF;

  UPDATE public.profiles
  SET cashback_balance = cashback_balance + v_earned_cashback,
      updated_at = NOW()
  WHERE id = v_tx.profile_id;

  INSERT INTO public.loyalty_ledgers (
    profile_id, transaction_id, points_change, cashback_change, type, description
  ) VALUES (
    v_tx.profile_id, p_tx_id, 0, v_earned_cashback, 'earn_cashback',
    'Cashback earned on ' || COALESCE(v_tx.title, v_service_type)
  );

  IF v_ledger.id IS NOT NULL THEN
    UPDATE public.settlement_ledger
    SET cashback_cost = v_earned_cashback,
        net_profit = round(COALESCE(markup_amount, 0.00) - v_earned_cashback, 2)
    WHERE id = v_ledger.id;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'duplicate', false,
    'transaction_id', p_tx_id,
    'cashback_earned', v_earned_cashback,
    'base_cost', v_base_cost
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.award_pending_bill_cashback(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.award_pending_bill_cashback(uuid) TO service_role;
