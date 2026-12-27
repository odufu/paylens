-- PayLenze Business (Company Console) schema:
-- Organizations, membership roles, beneficiary links to bulk_receiver_lists & scheduled_bulk_subscriptions,
-- strict RLS policies, indexes, and atomic register_organization RPC.

CREATE TABLE IF NOT EXISTS public.organizations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  company_name text NOT NULL CHECK (char_length(btrim(company_name)) >= 2),
  business_type text NOT NULL DEFAULT 'company' CHECK (
    business_type = ANY (ARRAY[
      'company'::text, 'church'::text, 'school'::text, 'logistics'::text,
      'hospitality'::text, 'estate'::text, 'ngo'::text, 'clinic'::text, 'other'::text
    ])
  ),
  industry text,
  rc_number text,
  tin text,
  company_email text,
  company_phone text,
  address text,
  city text,
  state text,
  staff_size text DEFAULT '1-10',
  website text,
  contact_person_name text,
  monthly_budget_target numeric(15,2) NOT NULL DEFAULT 0.00 CHECK (monthly_budget_target >= 0),
  logo_url text,
  status text NOT NULL DEFAULT 'active' CHECK (
    status = ANY (ARRAY['active'::text, 'pending_review'::text, 'suspended'::text])
  ),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_organizations_owner_id ON public.organizations(owner_id);
CREATE INDEX IF NOT EXISTS idx_organizations_status ON public.organizations(status);

CREATE TABLE IF NOT EXISTS public.organization_members (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  role text NOT NULL DEFAULT 'owner' CHECK (
    role = ANY (ARRAY['owner'::text, 'manager'::text, 'accountant'::text, 'staff'::text])
  ),
  department text,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (organization_id, profile_id)
);

CREATE INDEX IF NOT EXISTS idx_org_members_profile_id ON public.organization_members(profile_id);
CREATE INDEX IF NOT EXISTS idx_org_members_org_id ON public.organization_members(organization_id);

-- Optional link on existing bulk/scheduled tables so personal rows remain 100% compatible
ALTER TABLE public.bulk_receiver_lists
  ADD COLUMN IF NOT EXISTS organization_id uuid REFERENCES public.organizations(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS idx_bulk_receiver_lists_org_id ON public.bulk_receiver_lists(organization_id);

ALTER TABLE public.scheduled_bulk_subscriptions
  ADD COLUMN IF NOT EXISTS organization_id uuid REFERENCES public.organizations(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS idx_scheduled_bulk_subs_org_id ON public.scheduled_bulk_subscriptions(organization_id);

-- Helpers (SECURITY DEFINER to avoid recursive RLS lookups)
CREATE OR REPLACE FUNCTION public.is_org_member(p_org_id uuid, p_user_id uuid DEFAULT auth.uid())
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.organization_members m
    WHERE m.organization_id = p_org_id
      AND m.profile_id = p_user_id
  )
  OR EXISTS (
    SELECT 1
    FROM public.organizations o
    WHERE o.id = p_org_id
      AND o.owner_id = p_user_id
  );
$$;

CREATE OR REPLACE FUNCTION public.is_org_owner(p_org_id uuid, p_user_id uuid DEFAULT auth.uid())
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.organizations o
    WHERE o.id = p_org_id
      AND o.owner_id = p_user_id
  );
$$;

-- RLS
ALTER TABLE public.organizations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.organization_members ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS org_select_member_or_admin ON public.organizations;
CREATE POLICY org_select_member_or_admin ON public.organizations
  FOR SELECT TO authenticated
  USING (
    owner_id = (SELECT auth.uid())
    OR public.is_org_member(id, (SELECT auth.uid()))
    OR public.is_admin((SELECT auth.uid()))
  );

DROP POLICY IF EXISTS org_insert_owner ON public.organizations;
CREATE POLICY org_insert_owner ON public.organizations
  FOR INSERT TO authenticated
  WITH CHECK (owner_id = (SELECT auth.uid()));

DROP POLICY IF EXISTS org_update_owner_or_admin ON public.organizations;
CREATE POLICY org_update_owner_or_admin ON public.organizations
  FOR UPDATE TO authenticated
  USING (
    owner_id = (SELECT auth.uid())
    OR public.is_admin((SELECT auth.uid()))
  )
  WITH CHECK (
    owner_id = (SELECT auth.uid())
    OR public.is_admin((SELECT auth.uid()))
  );

DROP POLICY IF EXISTS org_members_select ON public.organization_members;
CREATE POLICY org_members_select ON public.organization_members
  FOR SELECT TO authenticated
  USING (
    profile_id = (SELECT auth.uid())
    OR public.is_org_member(organization_id, (SELECT auth.uid()))
    OR public.is_admin((SELECT auth.uid()))
  );

DROP POLICY IF EXISTS org_members_insert_owner ON public.organization_members;
CREATE POLICY org_members_insert_owner ON public.organization_members
  FOR INSERT TO authenticated
  WITH CHECK (
    public.is_org_owner(organization_id, (SELECT auth.uid()))
    OR public.is_admin((SELECT auth.uid()))
  );

DROP POLICY IF EXISTS org_members_delete_owner ON public.organization_members;
CREATE POLICY org_members_delete_owner ON public.organization_members
  FOR DELETE TO authenticated
  USING (
    public.is_org_owner(organization_id, (SELECT auth.uid()))
    OR public.is_admin((SELECT auth.uid()))
  );

-- Grants
GRANT SELECT, INSERT, UPDATE ON public.organizations TO authenticated;
GRANT SELECT, INSERT, DELETE ON public.organization_members TO authenticated;

-- Atomic RPC for onboarding / registering an organization
CREATE OR REPLACE FUNCTION public.register_organization(
  p_company_name text,
  p_business_type text DEFAULT 'company',
  p_industry text DEFAULT NULL,
  p_rc_number text DEFAULT NULL,
  p_tin text DEFAULT NULL,
  p_company_email text DEFAULT NULL,
  p_company_phone text DEFAULT NULL,
  p_address text DEFAULT NULL,
  p_city text DEFAULT NULL,
  p_state text DEFAULT NULL,
  p_staff_size text DEFAULT '1-10',
  p_website text DEFAULT NULL,
  p_contact_person_name text DEFAULT NULL,
  p_monthly_budget_target numeric DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_clean_name text := btrim(COALESCE(p_company_name, ''));
  v_btype text := lower(btrim(COALESCE(p_business_type, 'company')));
  v_existing public.organizations%ROWTYPE;
  v_org public.organizations%ROWTYPE;
  v_budget numeric(15,2) := GREATEST(COALESCE(p_monthly_budget_target, 0), 0);
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Unauthorized: Please sign in first.';
  END IF;
  IF char_length(v_clean_name) < 2 THEN
    RAISE EXCEPTION 'Company or organization name must be at least 2 characters.';
  END IF;
  IF v_btype NOT IN ('company','church','school','logistics','hospitality','estate','ngo','clinic','other') THEN
    v_btype := 'other';
  END IF;

  -- Prevent duplicate primary org accidentally created on double-tap
  SELECT * INTO v_existing
  FROM public.organizations
  WHERE owner_id = v_uid
  ORDER BY created_at ASC
  LIMIT 1;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'success', true,
      'already_exists', true,
      'organization', to_jsonb(v_existing)
    );
  END IF;

  INSERT INTO public.organizations (
    owner_id, company_name, business_type, industry, rc_number, tin,
    company_email, company_phone, address, city, state, staff_size,
    website, contact_person_name, monthly_budget_target
  )
  VALUES (
    v_uid,
    left(v_clean_name, 140),
    v_btype,
    NULLIF(left(btrim(COALESCE(p_industry, '')), 100), ''),
    NULLIF(left(btrim(COALESCE(p_rc_number, '')), 60), ''),
    NULLIF(left(btrim(COALESCE(p_tin, '')), 60), ''),
    NULLIF(left(btrim(COALESCE(p_company_email, '')), 160), ''),
    NULLIF(left(btrim(COALESCE(p_company_phone, '')), 30), ''),
    NULLIF(left(btrim(COALESCE(p_address, '')), 260), ''),
    NULLIF(left(btrim(COALESCE(p_city, '')), 80), ''),
    NULLIF(left(btrim(COALESCE(p_state, '')), 80), ''),
    COALESCE(NULLIF(left(btrim(COALESCE(p_staff_size, '')), 30), ''), '1-10'),
    NULLIF(left(btrim(COALESCE(p_website, '')), 160), ''),
    NULLIF(left(btrim(COALESCE(p_contact_person_name, '')), 120), ''),
    round(v_budget, 2)
  )
  RETURNING * INTO v_org;

  INSERT INTO public.organization_members (organization_id, profile_id, role, department)
  VALUES (v_org.id, v_uid, 'owner', 'Executive')
  ON CONFLICT (organization_id, profile_id) DO NOTHING;

  -- Link any existing personal bulk lists to the newly registered org so nothing is lost
  UPDATE public.bulk_receiver_lists
  SET organization_id = v_org.id
  WHERE profile_id = v_uid AND organization_id IS NULL;

  UPDATE public.scheduled_bulk_subscriptions
  SET organization_id = v_org.id
  WHERE profile_id = v_uid AND organization_id IS NULL;

  INSERT INTO public.activity_logs (
    actor_id, actor_role, category, action, severity,
    target_type, target_id, summary, metadata, source
  )
  VALUES (
    v_uid, 'user', 'auth', 'organization_registered', 'success',
    'organization', v_org.id::text,
    'Registered organization: ' || v_org.company_name,
    jsonb_build_object('business_type', v_org.business_type, 'city', v_org.city, 'state', v_org.state),
    'rpc'
  );

  RETURN jsonb_build_object(
    'success', true,
    'already_exists', false,
    'organization', to_jsonb(v_org)
  );
END;
$function$;

GRANT EXECUTE ON FUNCTION public.register_organization(
  text, text, text, text, text, text, text, text, text, text, text, text, text, numeric
) TO authenticated;
