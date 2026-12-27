-- 1) Fix legacy referrals table missing 7 columns required by referral RPC/trigger & UI
ALTER TABLE public.referrals
  ADD COLUMN IF NOT EXISTS referral_code_used text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS status text NOT NULL DEFAULT 'pending',
  ADD COLUMN IF NOT EXISTS bonus_granted numeric(15,2) NOT NULL DEFAULT 0.00,
  ADD COLUMN IF NOT EXISTS funded_count integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS commission_earned numeric(15,2) NOT NULL DEFAULT 0.00,
  ADD COLUMN IF NOT EXISTS qualified_at timestamptz,
  ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'referrals_status_check'
  ) THEN
    ALTER TABLE public.referrals
      ADD CONSTRAINT referrals_status_check
      CHECK (status IN ('pending', 'qualified', 'blocked'));
  END IF;
END $$;

DROP POLICY IF EXISTS "Users can view their referrals" ON public.referrals;
DROP INDEX IF EXISTS public.idx_referrals_referrer_id;

-- 2) Fix missing table-level GRANTs causing live 42501 permission denied errors
GRANT SELECT, INSERT ON public.marketing_campaigns TO authenticated;
GRANT ALL ON public.marketing_campaigns TO service_role;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.device_push_tokens TO authenticated;
GRANT ALL ON public.device_push_tokens TO service_role;

REVOKE SELECT ON public.fees_config FROM anon;

-- 3) Drop ambiguous 2-arg overload of server_refund_failed_bill (3-arg has DEFAULT NULL)
DROP FUNCTION IF EXISTS public.server_refund_failed_bill(uuid, text);
REVOKE EXECUTE ON FUNCTION public.server_refund_failed_bill(uuid, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.server_refund_failed_bill(uuid, text, uuid) TO service_role;

-- 4) Covering indexes for 6 unindexed foreign keys
CREATE INDEX IF NOT EXISTS idx_bonus_rule_progress_tx_id
  ON public.bonus_rule_progress_events (transaction_id);
CREATE INDEX IF NOT EXISTS idx_bonus_unlock_rules_created_by
  ON public.bonus_unlock_rules (created_by);
CREATE INDEX IF NOT EXISTS idx_marketing_campaigns_created_by
  ON public.marketing_campaigns (created_by);
CREATE INDEX IF NOT EXISTS idx_profiles_referred_by
  ON public.profiles (referred_by);
CREATE INDEX IF NOT EXISTS idx_sms_otp_codes_user_id
  ON public.sms_otp_codes (user_id);
CREATE INDEX IF NOT EXISTS idx_support_tickets_resolved_by
  ON public.support_tickets (resolved_by);
-- See live migration holistic_audit_fixes_referrals_grants_overload for apply_referral_code update.
