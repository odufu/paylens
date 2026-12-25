-- Language-targeted marketing banners & broadcast push notifications.
-- Adds preferred_language on profiles, target_language ('all'|'en'|'ha'|'ig'|'yo')
-- on marketing_banners & marketing_campaigns, safe set_preferred_language RPC,
-- and updates admin_broadcast_notification to filter by user language.

-- 1. User preferred language column + safe self-update RPC
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS preferred_language text NOT NULL DEFAULT 'en';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'profiles_preferred_language_check'
  ) THEN
    ALTER TABLE public.profiles
      ADD CONSTRAINT profiles_preferred_language_check
      CHECK (preferred_language IN ('en', 'ha', 'ig', 'yo'));
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.set_preferred_language(p_language text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_lang text := lower(trim(COALESCE(p_language, 'en')));
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Authentication required.');
  END IF;
  IF v_lang NOT IN ('en', 'ha', 'ig', 'yo') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Unsupported language code.');
  END IF;

  UPDATE public.profiles
  SET preferred_language = v_lang,
      updated_at = NOW()
  WHERE id = v_uid;

  RETURN jsonb_build_object('success', true, 'preferred_language', v_lang);
END;
$function$;

REVOKE ALL ON FUNCTION public.set_preferred_language(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_preferred_language(text) TO authenticated, service_role;

-- 2. Target language on marketing_banners & marketing_campaigns
ALTER TABLE public.marketing_banners
  ADD COLUMN IF NOT EXISTS target_language text NOT NULL DEFAULT 'all';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'marketing_banners_target_language_check'
  ) THEN
    ALTER TABLE public.marketing_banners
      ADD CONSTRAINT marketing_banners_target_language_check
      CHECK (target_language IN ('all', 'en', 'ha', 'ig', 'yo'));
  END IF;
END $$;

ALTER TABLE public.marketing_campaigns
  ADD COLUMN IF NOT EXISTS target_language text NOT NULL DEFAULT 'all';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'marketing_campaigns_target_language_check'
  ) THEN
    ALTER TABLE public.marketing_campaigns
      ADD CONSTRAINT marketing_campaigns_target_language_check
      CHECK (target_language IN ('all', 'en', 'ha', 'ig', 'yo'));
  END IF;
END $$;

-- 3. Replace 8-arg broadcast RPC with 9-arg version supporting p_target_language
DROP FUNCTION IF EXISTS public.admin_broadcast_notification(text, text, text, text, uuid[], text, text, jsonb);

CREATE OR REPLACE FUNCTION public.admin_broadcast_notification(
  p_title_template text,
  p_body_template text,
  p_category text DEFAULT 'promos',
  p_audience text DEFAULT 'all',
  p_target_profile_ids uuid[] DEFAULT NULL,
  p_action_type text DEFAULT NULL,
  p_action_label text DEFAULT NULL,
  p_action_payload jsonb DEFAULT '{}'::jsonb,
  p_target_language text DEFAULT 'all'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_role text := COALESCE(auth.role(), '');
  v_campaign_id uuid := gen_random_uuid();
  v_category text := lower(COALESCE(NULLIF(trim(p_category), ''), 'promos'));
  v_audience text := lower(COALESCE(NULLIF(trim(p_audience), ''), 'all'));
  v_target_lang text := lower(COALESCE(NULLIF(trim(p_target_language), ''), 'all'));
  v_action_type text := NULLIF(lower(trim(COALESCE(p_action_type, ''))), '');
  v_action_label text := NULLIF(trim(COALESCE(p_action_label, '')), '');
  v_base_payload jsonb := COALESCE(p_action_payload, '{}'::jsonb);
  v_use_recipient_phone boolean := COALESCE((v_base_payload->>'use_recipient_phone')::boolean, false);
  v_count integer := 0;
  v_recipients jsonb := '[]'::jsonb;
  r record;
  v_first_name text;
  v_full_name text;
  v_local_phone text;
  v_wallet_fmt text;
  v_cashback_fmt text;
  v_tier_label text;
  v_status_label text;
  v_title text;
  v_body text;
  v_row_payload jsonb;
BEGIN
  IF v_role <> 'service_role' AND (v_uid IS NULL OR NOT public.is_admin(v_uid)) THEN
    RAISE EXCEPTION 'Unauthorized: Admin access required.';
  END IF;

  IF NULLIF(trim(COALESCE(p_title_template, '')), '') IS NULL
     OR NULLIF(trim(COALESCE(p_body_template, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Both title and message body are required.';
  END IF;

  IF v_category NOT IN ('promos', 'alerts', 'transactions') THEN
    v_category := 'promos';
  END IF;

  IF v_target_lang NOT IN ('all', 'en', 'ha', 'ig', 'yo') THEN
    v_target_lang := 'all';
  END IF;

  IF v_action_type = 'none' THEN
    v_action_type := NULL;
  END IF;

  INSERT INTO public.marketing_campaigns (
    id, title_template, body_template, category, audience, target_language,
    action_type, action_label, action_payload, created_by
  ) VALUES (
    v_campaign_id,
    trim(p_title_template),
    trim(p_body_template),
    v_category,
    v_audience,
    v_target_lang,
    v_action_type,
    v_action_label,
    v_base_payload,
    v_uid
  );

  FOR r IN
    SELECT p.id, p.full_name, p.phone, p.wallet_balance, p.cashback_balance, p.kyc_verified, p.preferred_language
    FROM public.profiles p
    WHERE (
      (v_audience = 'selected' AND p_target_profile_ids IS NOT NULL AND p.id = ANY(p_target_profile_ids))
      OR (
        v_audience <> 'selected'
        AND (v_target_lang = 'all' OR COALESCE(p.preferred_language, 'en') = v_target_lang)
        AND (
          v_audience = 'all'
          OR (v_audience = 'tier1' AND COALESCE(p.kyc_verified, false) = false)
          OR (v_audience = 'tier2' AND COALESCE(p.kyc_verified, false) = true)
          OR (v_audience = 'funded' AND COALESCE(p.wallet_balance, 0) > 0)
          OR (v_audience = 'unfunded' AND COALESCE(p.wallet_balance, 0) <= 0)
          OR (v_audience = 'has_cashback' AND COALESCE(p.cashback_balance, 0) > 0)
        )
      )
    )
    ORDER BY p.created_at DESC
    LIMIT 5000
  LOOP
    v_full_name := COALESCE(NULLIF(trim(r.full_name), ''), 'PayLenze User');
    v_first_name := COALESCE(NULLIF(split_part(v_full_name, ' ', 1), ''), 'Friend');
    v_local_phone := COALESCE(trim(r.phone), '');
    IF v_local_phone LIKE '+234%' AND length(v_local_phone) = 14 THEN
      v_local_phone := '0' || substring(v_local_phone from 5);
    END IF;
    v_wallet_fmt := '₦' || to_char(COALESCE(r.wallet_balance, 0), 'FM999,999,990.00');
    v_cashback_fmt := '₦' || to_char(COALESCE(r.cashback_balance, 0), 'FM999,999,990.00');
    v_tier_label := CASE WHEN COALESCE(r.kyc_verified, false) THEN 'Tier 2' ELSE 'Tier 1' END;
    v_status_label := CASE WHEN COALESCE(r.kyc_verified, false) THEN 'Verified' ELSE 'Unverified' END;

    v_title := p_title_template;
    v_title := replace(v_title, '{{first_name}}', v_first_name);
    v_title := replace(v_title, '{{full_name}}', v_full_name);
    v_title := replace(v_title, '{{phone}}', v_local_phone);
    v_title := replace(v_title, '{{wallet_balance}}', v_wallet_fmt);
    v_title := replace(v_title, '{{cashback_balance}}', v_cashback_fmt);
    v_title := replace(v_title, '{{kyc_tier}}', v_tier_label);
    v_title := replace(v_title, '{{account_status}}', v_status_label);

    v_body := p_body_template;
    v_body := replace(v_body, '{{first_name}}', v_first_name);
    v_body := replace(v_body, '{{full_name}}', v_full_name);
    v_body := replace(v_body, '{{phone}}', v_local_phone);
    v_body := replace(v_body, '{{wallet_balance}}', v_wallet_fmt);
    v_body := replace(v_body, '{{cashback_balance}}', v_cashback_fmt);
    v_body := replace(v_body, '{{kyc_tier}}', v_tier_label);
    v_body := replace(v_body, '{{account_status}}', v_status_label);

    v_row_payload := v_base_payload;
    IF v_use_recipient_phone AND v_local_phone <> '' THEN
      v_row_payload := v_row_payload || jsonb_build_object('phone', v_local_phone);
    END IF;

    INSERT INTO public.notifications (
      profile_id, title, body, category, is_read,
      action_type, action_label, action_payload, campaign_id
    ) VALUES (
      r.id, v_title, v_body, v_category, false,
      v_action_type, v_action_label, v_row_payload, v_campaign_id
    );

    v_count := v_count + 1;
    IF v_count <= 200 THEN
      v_recipients := v_recipients || jsonb_build_object(
        'profile_id', r.id,
        'title', v_title,
        'body', v_body,
        'action_payload', v_row_payload
      );
    END IF;
  END LOOP;

  UPDATE public.marketing_campaigns
  SET recipient_count = v_count
  WHERE id = v_campaign_id;

  RETURN jsonb_build_object(
    'success', true,
    'campaign_id', v_campaign_id,
    'recipient_count', v_count,
    'target_language', v_target_lang,
    'recipients', v_recipients
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_broadcast_notification(text, text, text, text, uuid[], text, text, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_broadcast_notification(text, text, text, text, uuid[], text, text, jsonb, text) TO authenticated, service_role;
