-- Phone-as-Wallet-ID P2P transfers & instant recipient lookup
-- Target project: PayLense (fefreohwplsslphubodq)

CREATE OR REPLACE FUNCTION public.normalize_wallet_phone(p_input text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
  v_trimmed text;
  v_digits text;
  v_has_plus boolean;
BEGIN
  IF p_input IS NULL THEN
    RETURN '';
  END IF;
  v_trimmed := btrim(p_input);
  IF v_trimmed = '' THEN
    RETURN '';
  END IF;

  v_has_plus := left(v_trimmed, 1) = '+';
  v_digits := regexp_replace(v_trimmed, '\D', '', 'g');
  IF v_digits = '' THEN
    RETURN '';
  END IF;

  IF v_has_plus THEN
    IF left(v_digits, 4) = '2340' AND length(v_digits) = 14 THEN
      v_digits := '234' || substr(v_digits, 5);
    END IF;
    RETURN '+' || v_digits;
  END IF;

  IF left(v_digits, 2) = '00' AND length(v_digits) > 4 THEN
    RETURN '+' || substr(v_digits, 3);
  END IF;

  IF left(v_digits, 3) = '234' THEN
    IF left(v_digits, 4) = '2340' AND length(v_digits) = 14 THEN
      v_digits := '234' || substr(v_digits, 5);
    END IF;
    RETURN '+' || v_digits;
  END IF;

  IF left(v_digits, 1) = '0' AND length(v_digits) = 11 THEN
    RETURN '+234' || substr(v_digits, 2);
  END IF;

  IF left(v_digits, 1) <> '0' AND length(v_digits) = 10 THEN
    RETURN '+234' || v_digits;
  END IF;

  RETURN '+' || v_digits;
END;
$$;

CREATE OR REPLACE FUNCTION public.format_wallet_id_local(p_e164 text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT CASE
    WHEN p_e164 ~ '^\+234\d{10}$' THEN '0' || substr(p_e164, 5)
    ELSE COALESCE(p_e164, '')
  END;
$$;

-- Safe exact-match lookup by phone number (Wallet ID). Never exposes balance, email, BVN, PIN, or role.
CREATE OR REPLACE FUNCTION public.lookup_wallet_recipient(p_phone text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_norm text;
  v_local text;
  v_rec record;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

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

-- Atomic Wallet-to-Wallet P2P transfer using recipient phone number (Wallet ID).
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
  v_amount numeric(15, 2);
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
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  IF p_amount IS NULL OR p_amount <= 0 THEN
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
        'amount', abs(v_existing_tx.amount),
        'new_balance', v_sender.wallet_balance
      );
    END IF;
  END IF;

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

  IF v_sender.wallet_balance < v_amount THEN
    RETURN jsonb_build_object('success', false, 'message', 'Insufficient wallet balance.');
  END IF;

  v_recipient_wallet_id := public.format_wallet_id_local(public.normalize_wallet_phone(v_recipient.phone));
  v_sender_wallet_id := public.format_wallet_id_local(public.normalize_wallet_phone(v_sender.phone));

  -- Reuse existing anti-fraud / KYC tier / velocity checks
  v_risk := public.evaluate_outbound_risk(v_uid, v_amount, v_recipient_wallet_id, p_device_hash);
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

  v_sender_tx_subtitle := v_recipient_wallet_id || CASE WHEN v_note IS NOT NULL THEN ' • ' || v_note ELSE ' • Wallet Transfer' END;
  v_recipient_tx_subtitle := v_sender_wallet_id || CASE WHEN v_note IS NOT NULL THEN ' • ' || v_note ELSE ' • Wallet Transfer' END;

  -- Atomic debit & credit
  UPDATE public.profiles
     SET wallet_balance = wallet_balance - v_amount,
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
    -v_amount,
    'transfers',
    'success',
    v_ref || '-OUT',
    'PayLenses Wallet',
    COALESCE(v_idem, v_ref)
  );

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

  -- Save recipient as recent beneficiary for fast repeat transfers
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
    'new_balance', v_sender.wallet_balance - v_amount,
    'recipient_name', COALESCE(NULLIF(btrim(v_recipient.full_name), ''), 'Pay Lenses User'),
    'recipient_wallet_id', v_recipient_wallet_id,
    'recipient_avatar_url', NULLIF(btrim(COALESCE(v_recipient.avatar_url, '')), '')
  );
END;
$$;

REVOKE ALL ON FUNCTION public.normalize_wallet_phone(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.format_wallet_id_local(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.lookup_wallet_recipient(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.transfer_wallet_by_phone(text, numeric, text, text, text) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.normalize_wallet_phone(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.format_wallet_id_local(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.lookup_wallet_recipient(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.transfer_wallet_by_phone(text, numeric, text, text, text) TO authenticated, service_role;
