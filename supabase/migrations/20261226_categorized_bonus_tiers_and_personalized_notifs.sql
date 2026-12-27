-- 1) Add category & tier_order columns to bonus_unlock_rules for motivating tiered presentation
ALTER TABLE public.bonus_unlock_rules
  ADD COLUMN IF NOT EXISTS category text NOT NULL DEFAULT 'growth',
  ADD COLUMN IF NOT EXISTS tier_order integer NOT NULL DEFAULT 50;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'bonus_unlock_rules_category_check'
  ) THEN
    ALTER TABLE public.bonus_unlock_rules
      ADD CONSTRAINT bonus_unlock_rules_category_check
      CHECK (category IN ('starter', 'first_time', 'growth', 'referral', 'custom'));
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_bonus_unlock_rules_profile_order
  ON public.bonus_unlock_rules (profile_id, tier_order, created_at);

-- 2) Private helpers for personalized & localized bonus notifications
CREATE OR REPLACE FUNCTION public._profile_first_name(p_profile_id uuid)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT COALESCE(
    NULLIF(split_part(btrim(COALESCE(full_name, '')), ' ', 1), ''),
    'Friend'
  )
  FROM public.profiles
  WHERE id = p_profile_id
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public._profile_lang(p_profile_id uuid)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT CASE lower(btrim(COALESCE(preferred_language, 'en')))
    WHEN 'ha' THEN 'ha'
    WHEN 'ig' THEN 'ig'
    WHEN 'yo' THEN 'yo'
    ELSE 'en'
  END
  FROM public.profiles
  WHERE id = p_profile_id
  LIMIT 1;
$$;

REVOKE EXECUTE ON FUNCTION public._profile_first_name(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public._profile_lang(uuid) FROM PUBLIC, anon;

-- 3) Update welcome & business bonus program templates into Starter -> First-Time -> Growth categories
UPDATE public.bonus_program_templates
SET
  description = 'Every new PayLenze user starts with ₦1,000 in their Bonus Vault split into Quick Start, First-Time Milestones, and Everyday Growth tasks so you see rewards from your very first transaction.',
  rules = '[
    {"category":"starter","tier_order":10,"title":"First Wallet Funding (₦2,500+)","rule_type":"one_time","action_type":"funding","target_amount":2500,"unlock_amount":25},
    {"category":"starter","tier_order":20,"title":"Account Upgrade (Tier 2 KYC)","rule_type":"one_time","action_type":"account_upgrade","target_amount":1,"unlock_amount":25},
    {"category":"first_time","tier_order":30,"title":"First Airtime Purchase (₦200+)","rule_type":"one_time","action_type":"airtime","target_amount":200,"unlock_amount":10},
    {"category":"first_time","tier_order":40,"title":"First Data Purchase (₦500+)","rule_type":"one_time","action_type":"data","target_amount":500,"unlock_amount":15},
    {"category":"first_time","tier_order":50,"title":"First Electricity Bill (₦1,000+)","rule_type":"one_time","action_type":"electricity","target_amount":1000,"unlock_amount":10},
    {"category":"first_time","tier_order":60,"title":"First Cable TV Payment (₦1,000+)","rule_type":"one_time","action_type":"cable","target_amount":1000,"unlock_amount":15},
    {"category":"first_time","tier_order":70,"title":"First Betting Top-Up (₦500+)","rule_type":"one_time","action_type":"betting","target_amount":500,"unlock_amount":10},
    {"category":"growth","tier_order":100,"title":"Airtime Starter (₦1,000)","rule_type":"aggregation","action_type":"airtime","target_amount":1000,"unlock_amount":20},
    {"category":"growth","tier_order":110,"title":"Data Starter (₦2,000)","rule_type":"aggregation","action_type":"data","target_amount":2000,"unlock_amount":25},
    {"category":"growth","tier_order":120,"title":"Wallet Funding Milestone (₦10,000)","rule_type":"aggregation","action_type":"funding","target_amount":10000,"unlock_amount":50},
    {"category":"growth","tier_order":130,"title":"Airtime Regular (₦5,000)","rule_type":"aggregation","action_type":"airtime","target_amount":5000,"unlock_amount":75},
    {"category":"growth","tier_order":140,"title":"Data Regular (₦10,000)","rule_type":"aggregation","action_type":"data","target_amount":10000,"unlock_amount":115},
    {"category":"growth","tier_order":150,"title":"Cable TV Milestone (₦15,000)","rule_type":"aggregation","action_type":"cable","target_amount":15000,"unlock_amount":75},
    {"category":"growth","tier_order":160,"title":"Electricity Milestone (₦20,000)","rule_type":"aggregation","action_type":"electricity","target_amount":20000,"unlock_amount":50},
    {"category":"growth","tier_order":170,"title":"All-Bills Milestone (₦25,000 excl. betting)","rule_type":"aggregation","action_type":"any_bill","target_amount":25000,"unlock_amount":150},
    {"category":"growth","tier_order":180,"title":"Consistent Funding Milestone (₦50,000)","rule_type":"aggregation","action_type":"funding","target_amount":50000,"unlock_amount":130},
    {"category":"growth","tier_order":190,"title":"Super Data Milestone (₦25,000)","rule_type":"aggregation","action_type":"data","target_amount":25000,"unlock_amount":200}
  ]'::jsonb,
  updated_at = NOW()
WHERE program_key = 'individual_welcome';

UPDATE public.bonus_program_templates
SET
  description = 'Every newly registered PayLenze Business company receives a ₦5,000 Bonus Vault split into Quick Start, First-Time Team Bills, and Business Scale Milestones.',
  rules = '[
    {"category":"starter","tier_order":10,"title":"First Business Funding (₦5,000+)","rule_type":"one_time","action_type":"funding","target_amount":5000,"unlock_amount":100},
    {"category":"starter","tier_order":20,"title":"Verify Business Owner (Tier 2 KYC)","rule_type":"one_time","action_type":"account_upgrade","target_amount":1,"unlock_amount":100},
    {"category":"first_time","tier_order":30,"title":"First Team Airtime (₦1,000+)","rule_type":"one_time","action_type":"airtime","target_amount":1000,"unlock_amount":25},
    {"category":"first_time","tier_order":40,"title":"First Team Data (₦2,000+)","rule_type":"one_time","action_type":"data","target_amount":2000,"unlock_amount":25},
    {"category":"first_time","tier_order":50,"title":"First Office Electricity (₦5,000+)","rule_type":"one_time","action_type":"electricity","target_amount":5000,"unlock_amount":25},
    {"category":"first_time","tier_order":60,"title":"First Office Cable TV (₦3,000+)","rule_type":"one_time","action_type":"cable","target_amount":3000,"unlock_amount":25},
    {"category":"growth","tier_order":100,"title":"Team Airtime Starter (₦10,000)","rule_type":"aggregation","action_type":"airtime","target_amount":10000,"unlock_amount":150},
    {"category":"growth","tier_order":110,"title":"Team Data Starter (₦20,000)","rule_type":"aggregation","action_type":"data","target_amount":20000,"unlock_amount":200},
    {"category":"growth","tier_order":120,"title":"Corporate Funding Starter (₦50,000)","rule_type":"aggregation","action_type":"funding","target_amount":50000,"unlock_amount":200},
    {"category":"growth","tier_order":130,"title":"Team Airtime Rollout (₦50,000)","rule_type":"aggregation","action_type":"airtime","target_amount":50000,"unlock_amount":550},
    {"category":"growth","tier_order":140,"title":"Team Data Supply (₦100,000)","rule_type":"aggregation","action_type":"data","target_amount":100000,"unlock_amount":900},
    {"category":"growth","tier_order":150,"title":"Office Electricity Bills (₦200,000)","rule_type":"aggregation","action_type":"electricity","target_amount":200000,"unlock_amount":400},
    {"category":"growth","tier_order":160,"title":"Office Cable TV Bills (₦100,000)","rule_type":"aggregation","action_type":"cable","target_amount":100000,"unlock_amount":500},
    {"category":"growth","tier_order":170,"title":"Enterprise All-Bills (₦200,000 excl. betting)","rule_type":"aggregation","action_type":"any_bill","target_amount":200000,"unlock_amount":900},
    {"category":"growth","tier_order":180,"title":"Corporate Funding Scale (₦250,000)","rule_type":"aggregation","action_type":"funding","target_amount":250000,"unlock_amount":900}
  ]'::jsonb,
  updated_at = NOW()
WHERE program_key = 'company_welcome';

-- See live migration categorized_bonus_tiers_and_personalized_notifs for full function bodies.
