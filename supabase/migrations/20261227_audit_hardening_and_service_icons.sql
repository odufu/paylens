-- 1) Defense-in-depth: revoke excessive non-RLS privileges from anon & authenticated
REVOKE TRUNCATE, TRIGGER, REFERENCES ON TABLE
  public.bonus_unlock_rules,
  public.device_push_tokens,
  public.marketing_campaigns,
  public.organizations,
  public.bulk_receiver_lists,
  public.bulk_receivers,
  public.fees_config,
  public.referrals
FROM anon, authenticated;

-- 2) Consolidate 4 duplicate permissive RLS policy pairs (eliminates perf advisor warnings)
DROP POLICY IF EXISTS "Staff can view all budgets" ON public.budgets;
DROP POLICY IF EXISTS "Users can view their own budgets" ON public.budgets;
DROP POLICY IF EXISTS "Users and staff can view budgets" ON public.budgets;
CREATE POLICY "Users and staff can view budgets"
  ON public.budgets
  FOR SELECT
  TO authenticated
  USING (
    (SELECT auth.uid()) = profile_id
    OR public.is_admin((SELECT auth.uid()))
    OR public.is_accountant((SELECT auth.uid()))
    OR public.is_support((SELECT auth.uid()))
  );

DROP POLICY IF EXISTS "Staff can read all organization members" ON public.organization_members;
DROP POLICY IF EXISTS "org_members_select" ON public.organization_members;
DROP POLICY IF EXISTS "Members and staff can view organization members" ON public.organization_members;
CREATE POLICY "Members and staff can view organization members"
  ON public.organization_members
  FOR SELECT
  TO authenticated
  USING (
    profile_id = (SELECT auth.uid())
    OR public.is_org_member(organization_id, (SELECT auth.uid()))
    OR public.is_staff((SELECT auth.uid()))
  );

DROP POLICY IF EXISTS "Staff can read all organizations" ON public.organizations;
DROP POLICY IF EXISTS "org_select_member_or_admin" ON public.organizations;
DROP POLICY IF EXISTS "Members and staff can view organizations" ON public.organizations;
CREATE POLICY "Members and staff can view organizations"
  ON public.organizations
  FOR SELECT
  TO authenticated
  USING (
    owner_id = (SELECT auth.uid())
    OR public.is_org_member(id, (SELECT auth.uid()))
    OR public.is_staff((SELECT auth.uid()))
  );

DROP POLICY IF EXISTS "Admins can update all organizations" ON public.organizations;
DROP POLICY IF EXISTS "org_update_owner_or_admin" ON public.organizations;
DROP POLICY IF EXISTS "Owners and admins can update organizations" ON public.organizations;
CREATE POLICY "Owners and admins can update organizations"
  ON public.organizations
  FOR UPDATE
  TO authenticated
  USING (
    owner_id = (SELECT auth.uid())
    OR public.is_admin((SELECT auth.uid()))
  )
  WITH CHECK (
    owner_id = (SELECT auth.uid())
    OR public.is_admin((SELECT auth.uid()))
  );

-- 3) Allow animated GIF uploads in the public marketing storage bucket
UPDATE storage.buckets
SET allowed_mime_types = ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/gif']
WHERE id = 'marketing';

-- 4) Admin-configurable animated GIF / custom icon overrides for the 8 Home services
CREATE TABLE IF NOT EXISTS public.service_icon_configs (
  service_key text PRIMARY KEY CHECK (
    service_key IN (
      'budgeting',
      'bulk_sub',
      'airtime',
      'data',
      'electricity',
      'cable_tv',
      'betting',
      'academic'
    )
  ),
  icon_url text,
  is_active boolean NOT NULL DEFAULT true,
  updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_service_icon_configs_updated_by
  ON public.service_icon_configs (updated_by);

INSERT INTO public.service_icon_configs (service_key, icon_url, is_active) VALUES
  ('budgeting', NULL, true),
  ('bulk_sub', NULL, true),
  ('airtime', NULL, true),
  ('data', NULL, true),
  ('electricity', NULL, true),
  ('cable_tv', NULL, true),
  ('betting', NULL, true),
  ('academic', NULL, true)
ON CONFLICT (service_key) DO NOTHING;

ALTER TABLE public.service_icon_configs ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.service_icon_configs FROM anon, authenticated;
GRANT SELECT ON TABLE public.service_icon_configs TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON TABLE public.service_icon_configs TO authenticated;

DROP POLICY IF EXISTS "Public can view service icons" ON public.service_icon_configs;
CREATE POLICY "Public can view service icons"
  ON public.service_icon_configs
  FOR SELECT
  TO anon, authenticated
  USING (true);

DROP POLICY IF EXISTS "Admins can insert service icons" ON public.service_icon_configs;
CREATE POLICY "Admins can insert service icons"
  ON public.service_icon_configs
  FOR INSERT
  TO authenticated
  WITH CHECK (public.is_admin((SELECT auth.uid())));

DROP POLICY IF EXISTS "Admins can update service icons" ON public.service_icon_configs;
CREATE POLICY "Admins can update service icons"
  ON public.service_icon_configs
  FOR UPDATE
  TO authenticated
  USING (public.is_admin((SELECT auth.uid())))
  WITH CHECK (public.is_admin((SELECT auth.uid())));

DROP POLICY IF EXISTS "Admins can delete service icons" ON public.service_icon_configs;
CREATE POLICY "Admins can delete service icons"
  ON public.service_icon_configs
  FOR DELETE
  TO authenticated
  USING (public.is_admin((SELECT auth.uid())));
