-- Marketing banner storage bucket, rich actionable notifications, campaign log, push tokens,
-- and server-side personalized broadcast RPC.

-- 1. Public Storage bucket for in-app marketing banners (no text URLs needed)
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'marketing',
  'marketing',
  true,
  5242880,
  ARRAY['image/jpeg', 'image/png', 'image/webp']
)
ON CONFLICT (id) DO UPDATE
SET public = true,
    file_size_limit = 5242880,
    allowed_mime_types = ARRAY['image/jpeg', 'image/png', 'image/webp'];

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'Public can view marketing banners'
  ) THEN
    CREATE POLICY "Public can view marketing banners"
      ON storage.objects FOR SELECT
      USING (bucket_id = 'marketing');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'Admins can upload marketing banners'
  ) THEN
    CREATE POLICY "Admins can upload marketing banners"
      ON storage.objects FOR INSERT TO authenticated
      WITH CHECK (bucket_id = 'marketing' AND public.is_admin((SELECT auth.uid())));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'Admins can update marketing banners'
  ) THEN
    CREATE POLICY "Admins can update marketing banners"
      ON storage.objects FOR UPDATE TO authenticated
      USING (bucket_id = 'marketing' AND public.is_admin((SELECT auth.uid())))
      WITH CHECK (bucket_id = 'marketing' AND public.is_admin((SELECT auth.uid())));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'Admins can delete marketing banners'
  ) THEN
    CREATE POLICY "Admins can delete marketing banners"
      ON storage.objects FOR DELETE TO authenticated
      USING (bucket_id = 'marketing' AND public.is_admin((SELECT auth.uid())));
  END IF;
END $$;

-- 2. Extend marketing_banners & notifications with rich deep-link action columns
ALTER TABLE public.marketing_banners
  ADD COLUMN IF NOT EXISTS action_type text,
  ADD COLUMN IF NOT EXISTS action_payload jsonb NOT NULL DEFAULT '{}'::jsonb;

ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS action_type text,
  ADD COLUMN IF NOT EXISTS action_label text,
  ADD COLUMN IF NOT EXISTS action_payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS campaign_id uuid;

CREATE INDEX IF NOT EXISTS idx_notifications_profile_created
  ON public.notifications (profile_id, created_at DESC);

-- 3. Campaign broadcast log
CREATE TABLE IF NOT EXISTS public.marketing_campaigns (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title_template text NOT NULL,
  body_template text NOT NULL,
  category text NOT NULL DEFAULT 'promos',
  audience text NOT NULL DEFAULT 'all',
  action_type text,
  action_label text,
  action_payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  recipient_count integer NOT NULL DEFAULT 0,
  push_sent_count integer NOT NULL DEFAULT 0,
  push_configured boolean NOT NULL DEFAULT false,
  created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.marketing_campaigns ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins can view marketing campaigns" ON public.marketing_campaigns;
CREATE POLICY "Admins can view marketing campaigns"
  ON public.marketing_campaigns FOR SELECT TO authenticated
  USING (public.is_admin((SELECT auth.uid())));

DROP POLICY IF EXISTS "Admins can insert marketing campaigns" ON public.marketing_campaigns;
CREATE POLICY "Admins can insert marketing campaigns"
  ON public.marketing_campaigns FOR INSERT TO authenticated
  WITH CHECK (public.is_admin((SELECT auth.uid())));

-- 4. Device push tokens table (ready for OneSignal / FCM closed-app notifications)
CREATE TABLE IF NOT EXISTS public.device_push_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  provider text NOT NULL DEFAULT 'onesignal',
  token text NOT NULL,
  platform text NOT NULL DEFAULT 'android',
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (provider, token)
);

CREATE INDEX IF NOT EXISTS idx_device_push_tokens_profile
  ON public.device_push_tokens (profile_id);

ALTER TABLE public.device_push_tokens ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can manage own push tokens" ON public.device_push_tokens;
CREATE POLICY "Users can manage own push tokens"
  ON public.device_push_tokens FOR ALL TO authenticated
  USING (profile_id = (SELECT auth.uid()))
  WITH CHECK (profile_id = (SELECT auth.uid()));

DROP POLICY IF EXISTS "Admins can view push tokens" ON public.device_push_tokens;
CREATE POLICY "Admins can view push tokens"
  ON public.device_push_tokens FOR SELECT TO authenticated
  USING (public.is_admin((SELECT auth.uid())));

-- 5. Server-side personalized broadcast RPC
CREATE OR REPLACE FUNCTION public.admin_broadcast_notification(
  p_title_template text,
  p_body_template text,
  p_category text DEFAULT 'promos',
  p_audience text DEFAULT 'all',
  p_target_profile_ids uuid[] DEFAULT NULL,
  p_action_type text DEFAULT NULL,
  p_action_label text DEFAULT NULL,
  p_action_payload jsonb DEFAULT '{}'::jsonb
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

  IF v_action_type = 'none' THEN
    v_action_type := NULL;
  END IF;

  INSERT INTO public.marketing_campaigns (
    id, title_template, body_template, category, audience,
    action_type, action_label, action_payload, created_by
  ) VALUES (
    v_campaign_id,
    trim(p_title_template),
    trim(p_body_template),
    v_category,
    v_audience,
    v_action_type,
    v_action_label,
    v_base_payload,
    v_uid
  );

  FOR r IN
    SELECT p.id, p.full_name, p.phone, p.wallet_balance, p.cashback_balance, p.kyc_verified
    FROM public.profiles p
    WHERE (
      (v_audience = 'selected' AND p_target_profile_ids IS NOT NULL AND p.id = ANY(p_target_profile_ids))
      OR v_audience = 'all'
      OR (v_audience = 'tier1' AND COALESCE(p.kyc_verified, false) = false)
      OR (v_audience = 'tier2' AND COALESCE(p.kyc_verified, false) = true)
      OR (v_audience = 'funded' AND COALESCE(p.wallet_balance, 0) > 0)
      OR (v_audience = 'unfunded' AND COALESCE(p.wallet_balance, 0) <= 0)
      OR (v_audience = 'has_cashback' AND COALESCE(p.cashback_balance, 0) > 0)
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
    'recipients', v_recipients
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_broadcast_notification(text, text, text, text, uuid[], text, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_broadcast_notification(text, text, text, text, uuid[], text, text, jsonb) TO authenticated, service_role;
