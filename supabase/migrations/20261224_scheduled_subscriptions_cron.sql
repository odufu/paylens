-- Server-side automated execution for scheduled budgets & bulk subscriptions
-- Uses pg_cron + pg_net + supabase_vault + run-scheduled-subscriptions Edge Function.
-- Zero secrets hardcoded in SQL or repo.

CREATE EXTENSION IF NOT EXISTS pg_cron;
CREATE EXTENSION IF NOT EXISTS pg_net;

-- 1. Execution tracking & lease columns (idempotent, additive)
ALTER TABLE public.budgets
  ADD COLUMN IF NOT EXISTS last_run_at timestamp with time zone,
  ADD COLUMN IF NOT EXISTS last_error text,
  ADD COLUMN IF NOT EXISTS attempt_count integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS processing_until timestamp with time zone;

ALTER TABLE public.scheduled_bulk_subscriptions
  ADD COLUMN IF NOT EXISTS last_run_at timestamp with time zone,
  ADD COLUMN IF NOT EXISTS last_error text,
  ADD COLUMN IF NOT EXISTS attempt_count integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS processing_until timestamp with time zone;

CREATE INDEX IF NOT EXISTS idx_budgets_due_auto
  ON public.budgets (next_run_date)
  WHERE is_automatic = true AND status = 'active' AND next_run_date IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_sched_bulk_due
  ON public.scheduled_bulk_subscriptions (next_run_date)
  WHERE status = 'active';

-- 2. Generate & persist shared internal cron secret in Supabase Vault (never printed)
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM vault.secrets WHERE name = 'scheduler_cron_secret') THEN
    PERFORM vault.create_secret(
      encode(extensions.gen_random_bytes(32), 'hex'),
      'scheduler_cron_secret',
      'Shared internal secret for pg_cron -> run-scheduled-subscriptions'
    );
  END IF;
END $$;

-- 3. Constant-time SHA-256 verification RPC (service_role only)
CREATE OR REPLACE FUNCTION public.verify_cron_secret(p_token text)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_expected text;
  v_expected_hash text;
  v_given_hash text;
  v_diff integer := 0;
  v_i integer;
BEGIN
  IF p_token IS NULL OR length(btrim(p_token)) < 16 THEN
    RETURN false;
  END IF;

  SELECT decrypted_secret INTO v_expected
  FROM vault.decrypted_secrets
  WHERE name = 'scheduler_cron_secret'
  LIMIT 1;

  IF v_expected IS NULL OR length(v_expected) < 16 THEN
    RETURN false;
  END IF;

  v_expected_hash := encode(extensions.digest(v_expected, 'sha256'), 'hex');
  v_given_hash := encode(extensions.digest(btrim(p_token), 'sha256'), 'hex');

  IF length(v_expected_hash) <> length(v_given_hash) THEN
    RETURN false;
  END IF;

  FOR v_i IN 1..length(v_expected_hash) LOOP
    v_diff := v_diff | (ascii(substr(v_expected_hash, v_i, 1)) # ascii(substr(v_given_hash, v_i, 1)));
  END LOOP;

  RETURN v_diff = 0;
END;
$function$;

REVOKE ALL ON FUNCTION public.verify_cron_secret(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_cron_secret(text) TO service_role;

-- 4. Atomic claim RPC for due automatic budgets (prevents double execution)
CREATE OR REPLACE FUNCTION public.claim_due_budgets(p_limit integer DEFAULT 10)
RETURNS SETOF public.budgets
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  RETURN QUERY
  WITH due AS (
    SELECT b.id
    FROM public.budgets b
    WHERE b.is_automatic = true
      AND b.status = 'active'
      AND b.next_run_date IS NOT NULL
      AND b.next_run_date <= NOW()
      AND (b.processing_until IS NULL OR b.processing_until < NOW())
    ORDER BY b.next_run_date ASC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 10), 1), 25)
    FOR UPDATE SKIP LOCKED
  )
  UPDATE public.budgets b
  SET processing_until = NOW() + interval '5 minutes',
      attempt_count = b.attempt_count + 1
  FROM due
  WHERE b.id = due.id
  RETURNING b.*;
END;
$function$;

REVOKE ALL ON FUNCTION public.claim_due_budgets(integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_due_budgets(integer) TO service_role;

-- 5. Atomic claim RPC for due scheduled bulk subscriptions
CREATE OR REPLACE FUNCTION public.claim_due_bulk_schedules(p_limit integer DEFAULT 5)
RETURNS SETOF public.scheduled_bulk_subscriptions
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  RETURN QUERY
  WITH due AS (
    SELECT s.id
    FROM public.scheduled_bulk_subscriptions s
    WHERE s.status = 'active'
      AND s.next_run_date <= NOW()
      AND (s.processing_until IS NULL OR s.processing_until < NOW())
    ORDER BY s.next_run_date ASC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 5), 1), 10)
    FOR UPDATE SKIP LOCKED
  )
  UPDATE public.scheduled_bulk_subscriptions s
  SET processing_until = NOW() + interval '8 minutes',
      attempt_count = s.attempt_count + 1
  FROM due
  WHERE s.id = due.id
  RETURNING s.*;
END;
$function$;

REVOKE ALL ON FUNCTION public.claim_due_bulk_schedules(integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_due_bulk_schedules(integer) TO service_role;

-- 6. Service-role settlement RPC mirroring debit_wallet_for_bill (exact accounting + cashback)
CREATE OR REPLACE FUNCTION public.settle_scheduled_bill(
  p_profile_id uuid,
  p_amount numeric,
  p_base_amount numeric,
  p_service_name text,
  p_bill_details text,
  p_gateway text,
  p_reference text,
  p_vendor_reference text,
  p_status text,
  p_service_type text,
  p_provider_name text DEFAULT NULL::text,
  p_package_code text DEFAULT NULL::text,
  p_budget_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_profile record;
  v_budget record;
  v_amount numeric(15,2);
  v_base_cost numeric(15,2);
  v_markup numeric(15,2);
  v_tx_id uuid;
  v_earned_cashback numeric(15,2) := 0;
  v_gateway_norm text;
  v_service_norm text;
  v_pkg_norm text;
  v_rule_cb_val numeric(15,2);
  v_rule_cb_type text := 'fixed';
  v_remaining_budget numeric(15,2) := NULL;
  v_budget_status text := NULL;
  v_cost_note text := NULL;
BEGIN
  IF p_profile_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Profile ID required.');
  END IF;
  IF p_amount IS NULL OR p_amount = 'NaN'::numeric OR p_amount <= 0 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid amount.');
  END IF;
  IF p_status NOT IN ('success', 'pending') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid status.');
  END IF;
  IF EXISTS (SELECT 1 FROM public.transactions WHERE reference = p_reference) THEN
    RETURN jsonb_build_object('success', true, 'duplicate', true);
  END IF;

  v_amount := round(p_amount, 2);
  IF p_base_amount IS NOT NULL AND p_base_amount <> 'NaN'::numeric AND p_base_amount >= 0 THEN
    v_base_cost := round(p_base_amount, 2);
  ELSE
    v_base_cost := v_amount;
    v_cost_note := 'Scheduled run: base cost defaulted to intake';
  END IF;
  v_markup := round(v_amount - v_base_cost, 2);

  SELECT * INTO v_profile FROM public.profiles WHERE id = p_profile_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Profile not found.');
  END IF;

  IF p_budget_id IS NOT NULL THEN
    SELECT * INTO v_budget
    FROM public.budgets
    WHERE id = p_budget_id AND profile_id = p_profile_id AND status = 'active'
    FOR UPDATE;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('success', false, 'message', 'Active budget not found.');
    END IF;
    IF v_budget.amount < v_amount THEN
      RETURN jsonb_build_object('success', false, 'message', 'Insufficient locked budget balance.');
    END IF;
    v_remaining_budget := GREATEST(v_budget.amount - v_amount, 0.00);
    v_budget_status := CASE WHEN v_remaining_budget <= 0.00 THEN 'completed' ELSE 'active' END;
    UPDATE public.budgets
    SET amount = v_remaining_budget,
        status = v_budget_status
    WHERE id = p_budget_id;

    IF v_budget_status = 'completed' THEN
      UPDATE public.transactions
      SET status = 'success',
          subtitle = COALESCE(subtitle, '') || ' (Fulfilled automatically)'
      WHERE profile_id = p_profile_id
        AND category = 'budget'
        AND status = 'locked'
        AND vendor_reference = p_budget_id::text;
    END IF;
  ELSE
    IF v_profile.wallet_balance < v_amount THEN
      RETURN jsonb_build_object('success', false, 'message', 'Insufficient wallet balance.');
    END IF;
    UPDATE public.profiles
    SET wallet_balance = wallet_balance - v_amount,
        updated_at = NOW()
    WHERE id = p_profile_id;
  END IF;

  INSERT INTO public.transactions (
    profile_id, title, subtitle, amount, category, status, reference, provider, vendor_reference
  )
  VALUES (
    p_profile_id,
    p_service_name,
    p_bill_details,
    -v_amount,
    'bills',
    p_status,
    p_reference,
    p_gateway,
    p_vendor_reference
  )
  RETURNING id INTO v_tx_id;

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
      UPDATE public.profiles
      SET cashback_balance = cashback_balance + v_earned_cashback,
          updated_at = NOW()
      WHERE id = p_profile_id;
      INSERT INTO public.loyalty_ledgers (profile_id, transaction_id, points_change, cashback_change, type, description)
      VALUES (p_profile_id, v_tx_id, 0, v_earned_cashback, 'earn_cashback', 'Cashback earned on auto ' || p_service_name);
    END IF;
  END IF;

  INSERT INTO public.settlement_ledger (
    transaction_id, user_id, entry_type, provider_code,
    intake_amount, expected_paystack_settlement, vtpass_cost,
    markup_amount, cashback_cost, gateway_fee, net_profit,
    reconciliation_status, notes
  )
  VALUES (
    v_tx_id, p_profile_id, 'bill_sale', lower(COALESCE(p_gateway, 'clubkonnect')),
    v_amount, v_amount, v_base_cost,
    v_markup, v_earned_cashback, 0.00, round(v_markup - v_earned_cashback, 2),
    CASE WHEN p_status = 'success' THEN 'matched' ELSE 'pending' END,
    COALESCE(v_cost_note, 'Scheduled automatic execution')
  )
  ON CONFLICT (transaction_id, entry_type) DO NOTHING;

  RETURN jsonb_build_object(
    'success', true,
    'transaction_id', v_tx_id,
    'cashback_earned', v_earned_cashback,
    'remaining_budget', v_remaining_budget,
    'budget_status', v_budget_status
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.settle_scheduled_bill(uuid, numeric, numeric, text, text, text, text, text, text, text, text, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.settle_scheduled_bill(uuid, numeric, numeric, text, text, text, text, text, text, text, text, text, uuid) TO service_role;

-- 7. Schedule pg_cron job every minute (idempotent)
DO $$
DECLARE
  v_job_id bigint;
BEGIN
  SELECT jobid INTO v_job_id FROM cron.job WHERE jobname = 'run-scheduled-subscriptions-every-min';
  IF v_job_id IS NOT NULL THEN
    PERFORM cron.unschedule(v_job_id);
  END IF;

  PERFORM cron.schedule(
    'run-scheduled-subscriptions-every-min',
    '* * * * *',
    $cron$
    SELECT net.http_post(
      url := 'https://fefreohwplsslphubodq.supabase.co/functions/v1/run-scheduled-subscriptions',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-cron-secret', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'scheduler_cron_secret' LIMIT 1)
      ),
      body := '{}'::jsonb,
      timeout_milliseconds := 25000
    );
    $cron$
  );
END $$;
