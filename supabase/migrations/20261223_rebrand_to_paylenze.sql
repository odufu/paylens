-- Rebrand default profile names, synthetic email exclusion, and wallet provider strings to PayLenze (paylenze.com)
-- Target project: PayLense (fefreohwplsslphubodq)

ALTER TABLE public.profiles ALTER COLUMN full_name SET DEFAULT 'PayLenze User';

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_full_name text;
  v_phone text;
  v_email text;
BEGIN
  v_full_name := COALESCE(
    NULLIF(TRIM(NEW.raw_user_meta_data->>'full_name'), ''),
    NULLIF(TRIM(NEW.raw_user_meta_data->>'name'), ''),
    'PayLenze User'
  );
  v_phone := NULLIF(TRIM(COALESCE(NEW.phone, NEW.raw_user_meta_data->>'phone', '')), '');
  IF v_phone IS NOT NULL THEN
    v_phone := '+' || regexp_replace(v_phone, '\D', '', 'g');
  END IF;
  v_email := NULLIF(TRIM(COALESCE(NEW.email, NEW.raw_user_meta_data->>'email', '')), '');

  INSERT INTO public.profiles (
    id, full_name, phone, email, role, wallet_balance, cashback_balance,
    paystack_account_number, paystack_bank_name, paystack_customer_code,
    loyalty_points, kyc_verified
  ) VALUES (
    NEW.id, v_full_name, v_phone, v_email, 'user', 0.00, 0.00,
    'Verify BVN to activate', 'Not Activated', 'UNVERIFIED', 0, false
  ) ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.credit_user_wallet(
  target_user_id uuid,
  amount_to_credit numeric,
  tx_reference text,
  p_sender_name text DEFAULT NULL,
  p_sender_bank text DEFAULT NULL,
  p_provider text DEFAULT 'Paystack'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_profile record; v_new_balance numeric(15,2); v_match_score numeric(4,2) := NULL;
  v_min_score numeric(4,2) := 0.50; v_is_third_party boolean := false;
  v_email_local text; v_email_mismatch boolean := false; v_kyc_name text;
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

  IF v_profile.email IS NOT NULL
     AND v_profile.email NOT LIKE '%@users.paylenze.com'
     AND v_profile.email NOT LIKE '%@users.paylenses.com' THEN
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
      CASE WHEN v_email_mismatch THEN 'high' ELSE 'low' END, 'allow',
      jsonb_build_object('reference', tx_reference, 'amount', amount_to_credit, 'sender_name', p_sender_name, 'kyc_name', v_kyc_name, 'name_match_score', v_match_score, 'email_name_mismatch', v_email_mismatch)
    );
  END IF;

  INSERT INTO public.transactions (profile_id, title, subtitle, amount, category, status, reference, provider)
  VALUES (target_user_id, 'Wallet Funding', COALESCE(p_provider, 'Paystack') || ' deposit (' || tx_reference || ')', amount_to_credit, 'wallet', 'success', tx_reference, COALESCE(p_provider, 'Paystack'));

  RETURN jsonb_build_object('success', true, 'duplicate', false, 'previous_balance', v_profile.wallet_balance, 'new_balance', v_new_balance, 'is_third_party', v_is_third_party, 'name_match_score', v_match_score);
END;
$$;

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
    IF COALESCE(NEW.provider, '') IN ('PayLenze Wallet', 'PayLenses Wallet', 'SystemAdmin', 'System')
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

CREATE OR REPLACE FUNCTION public.lookup_wallet_recipient(p_phone text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE v_uid uuid := auth.uid(); v_recent_count integer := 0; v_norm text; v_local text; v_rec record;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
  DELETE FROM public.wallet_lookup_logs WHERE caller_id = v_uid AND created_at < NOW() - INTERVAL '5 minutes';
  SELECT count(*)::integer INTO v_recent_count FROM public.wallet_lookup_logs WHERE caller_id = v_uid AND created_at > NOW() - INTERVAL '1 minute';
  IF v_recent_count >= 20 THEN
    RETURN jsonb_build_object('found', false, 'rate_limited', true, 'message', 'Too many Wallet ID lookups. Please wait a minute and try again.');
  END IF;
  INSERT INTO public.wallet_lookup_logs (caller_id) VALUES (v_uid);
  v_norm := public.normalize_wallet_phone(p_phone);
  IF length(regexp_replace(v_norm, '\D', '', 'g')) < 10 THEN
    RETURN jsonb_build_object('found', false, 'message', 'Enter a valid phone number Wallet ID.');
  END IF;
  v_local := CASE WHEN v_norm ~ '^\+234\d{10}$' THEN '0' || substr(v_norm, 5) ELSE NULL END;
  SELECT id, full_name, phone, avatar_url, kyc_verified, account_status INTO v_rec
  FROM public.profiles WHERE phone = v_norm OR (v_local IS NOT NULL AND phone = v_local) LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('found', false, 'message', 'No PayLenze wallet found for this phone number.'); END IF;
  RETURN jsonb_build_object(
    'found', true, 'id', v_rec.id,
    'full_name', COALESCE(NULLIF(btrim(v_rec.full_name), ''), 'PayLenze User'),
    'avatar_url', NULLIF(btrim(COALESCE(v_rec.avatar_url, '')), ''),
    'wallet_id', public.format_wallet_id_local(public.normalize_wallet_phone(v_rec.phone)),
    'phone_e164', public.normalize_wallet_phone(v_rec.phone),
    'kyc_verified', COALESCE(v_rec.kyc_verified, false),
    'account_active', COALESCE(v_rec.account_status, 'active') = 'active',
    'is_self', v_rec.id = v_uid
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.transfer_wallet_by_phone(
  p_recipient_phone text, p_amount numeric, p_narrative text DEFAULT NULL,
  p_device_hash text DEFAULT NULL, p_idempotency_key text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid(); v_amount numeric(15,2); v_fee_mode text := 'flat'; v_fee_val numeric(10,4) := 0;
  v_fee numeric(15,2) := 0; v_total_debit numeric(15,2); v_norm_phone text; v_local_phone text;
  v_recipient_id uuid; v_first_lock uuid; v_second_lock uuid; v_sender public.profiles%ROWTYPE;
  v_recipient public.profiles%ROWTYPE; v_idem text; v_existing_tx record; v_risk jsonb;
  v_decision text; v_ref text; v_note text; v_sender_wallet_id text; v_recipient_wallet_id text;
  v_initials text; v_sender_tx_subtitle text; v_recipient_tx_subtitle text; v_sender_tx_id uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
  IF p_amount IS NULL OR p_amount = 'NaN'::numeric OR p_amount <= 0 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Enter a valid transfer amount.');
  END IF;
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
  v_fee := CASE
    WHEN v_fee_mode = 'percent' THEN round(v_amount * LEAST(GREATEST(COALESCE(v_fee_val, 0), 0), 50) / 100.0, 2)
    WHEN v_fee_mode = 'flat' THEN round(LEAST(GREATEST(COALESCE(v_fee_val, 0), 0), 50000), 2)
    ELSE 0.00
  END;
  v_total_debit := v_amount + v_fee;

  v_norm_phone := public.normalize_wallet_phone(p_recipient_phone);
  IF length(regexp_replace(v_norm_phone, '\D', '', 'g')) < 10 THEN RETURN jsonb_build_object('success', false, 'message', 'Enter a valid recipient Wallet ID (phone number).'); END IF;
  v_local_phone := CASE WHEN v_norm_phone ~ '^\+234\d{10}$' THEN '0' || substr(v_norm_phone, 5) ELSE NULL END;
  SELECT id INTO v_recipient_id FROM public.profiles WHERE phone = v_norm_phone OR (v_local_phone IS NOT NULL AND phone = v_local_phone) LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('success', false, 'message', 'Recipient wallet not found for that phone number.'); END IF;
  IF v_recipient_id = v_uid THEN RETURN jsonb_build_object('success', false, 'message', 'You cannot transfer funds to your own wallet.'); END IF;

  IF v_uid::text < v_recipient_id::text THEN v_first_lock := v_uid; v_second_lock := v_recipient_id;
  ELSE v_first_lock := v_recipient_id; v_second_lock := v_uid; END IF;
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
  VALUES (v_uid, 'Transfer to ' || COALESCE(NULLIF(btrim(v_recipient.full_name), ''), 'PayLenze User'), v_sender_tx_subtitle, -v_total_debit, 'transfers', 'success', v_ref || '-OUT', 'PayLenze Wallet', COALESCE(v_idem, v_ref))
  RETURNING id INTO v_sender_tx_id;

  INSERT INTO public.transactions (profile_id, title, subtitle, amount, category, status, reference, provider, vendor_reference)
  VALUES (v_recipient_id, 'Transfer from ' || COALESCE(NULLIF(btrim(v_sender.full_name), ''), 'PayLenze User'), v_recipient_tx_subtitle, v_amount, 'transfers', 'success', v_ref || '-IN', 'PayLenze Wallet', v_ref);

  IF v_fee > 0 THEN
    INSERT INTO public.settlement_ledger (transaction_id, user_id, intake_amount, expected_paystack_settlement, vtpass_cost, net_profit, reconciliation_status)
    VALUES (v_sender_tx_id, v_uid, v_total_debit, v_total_debit, v_amount, v_fee, 'matched');
  END IF;

  INSERT INTO public.notifications (profile_id, title, body, category, is_read)
  VALUES (v_recipient_id, 'Money Received', 'You received ₦' || to_char(v_amount, 'FM999,999,990.00') || ' from ' || COALESCE(NULLIF(btrim(v_sender.full_name), ''), 'PayLenze User') || ' (' || v_sender_wallet_id || ')' || CASE WHEN v_note IS NOT NULL THEN ': ' || v_note ELSE '.' END, 'transactions', false);

  IF NOT EXISTS (SELECT 1 FROM public.beneficiaries WHERE profile_id = v_uid AND account_number = v_recipient_wallet_id AND bank_name IN ('PayLenze Wallet', 'PayLenses Wallet')) THEN
    v_initials := upper(left(regexp_replace(COALESCE(v_recipient.full_name, 'PL'), '[^A-Za-z]', '', 'g'), 2));
    INSERT INTO public.beneficiaries (profile_id, name, account_number, bank_name, initials)
    VALUES (v_uid, COALESCE(NULLIF(btrim(v_recipient.full_name), ''), 'PayLenze User'), v_recipient_wallet_id, 'PayLenze Wallet', COALESCE(NULLIF(v_initials, ''), 'PL'));
  END IF;

  RETURN jsonb_build_object(
    'success', true, 'decision', v_decision, 'reference', v_ref, 'amount', v_amount, 'fee', v_fee,
    'fee_mode', v_fee_mode, 'fee_value', v_fee_val, 'total_debited', v_total_debit,
    'new_balance', v_sender.wallet_balance - v_total_debit,
    'recipient_name', COALESCE(NULLIF(btrim(v_recipient.full_name), ''), 'PayLenze User'),
    'recipient_wallet_id', v_recipient_wallet_id,
    'recipient_avatar_url', NULLIF(btrim(COALESCE(v_recipient.avatar_url, '')), '')
  );
END;
$$;
