-- Allow admins to refund failed/unfulfilled debit transactions (e.g. after requery returns
-- ORDER_NOT_FOUND or ORDER_FAILED) while strictly preventing double refunds.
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

  -- Strictly block double refunds without blocking refunds of failed/unfulfilled orders.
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

  SELECT wallet_balance INTO v_current_balance
  FROM public.profiles
  WHERE id = p_user_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'User profile not found.';
  END IF;
  v_new_balance := v_current_balance + v_amount;

  UPDATE public.profiles
  SET wallet_balance = v_new_balance, updated_at = NOW()
  WHERE id = p_user_id;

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

  -- Notify the customer immediately about the wallet refund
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
    'refund_transaction_id', v_refund_tx_id
  );
END;
$function$;
