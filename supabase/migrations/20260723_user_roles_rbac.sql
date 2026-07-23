-- ============================================================================
-- SUPABASE MIGRATION: Role-Based Access Control (RBAC) & Role Switcher RPC
-- Date: 2026-07-23
-- Description: Adds 'role' column to profiles (admin, accountant, support, user),
--              creates security helper functions, role management RPCs, and RLS policies.
-- ============================================================================

-- 1. ADD ROLE COLUMN TO PROFILES TABLE
ALTER TABLE public.profiles 
ADD COLUMN IF NOT EXISTS role TEXT NOT NULL DEFAULT 'user' 
CHECK (role IN ('admin', 'accountant', 'support', 'user'));

-- Create index for high-speed role queries
CREATE INDEX IF NOT EXISTS idx_profiles_role ON public.profiles(role);

-- 2. HELPER FUNCTIONS FOR ROLE-BASED ACCESS CONTROL
CREATE OR REPLACE FUNCTION public.get_user_role(p_user_id UUID)
RETURNS TEXT AS $$
DECLARE
    v_role TEXT;
BEGIN
    SELECT role INTO v_role FROM public.profiles WHERE id = p_user_id;
    RETURN COALESCE(v_role, 'user');
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.is_admin(p_user_id UUID)
RETURNS BOOLEAN AS $$
BEGIN
    RETURN (SELECT role = 'admin' FROM public.profiles WHERE id = p_user_id);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.is_staff(p_user_id UUID)
RETURNS BOOLEAN AS $$
BEGIN
    RETURN (SELECT role IN ('admin', 'accountant', 'support') FROM public.profiles WHERE id = p_user_id);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.is_accountant(p_user_id UUID)
RETURNS BOOLEAN AS $$
BEGIN
    RETURN (SELECT role IN ('admin', 'accountant') FROM public.profiles WHERE id = p_user_id);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.is_support(p_user_id UUID)
RETURNS BOOLEAN AS $$
BEGIN
    RETURN (SELECT role IN ('admin', 'support') FROM public.profiles WHERE id = p_user_id);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 3. SECURE RPC TO UPDATE USER ROLE (Admin Only)
CREATE OR REPLACE FUNCTION public.update_user_role(
    target_user_id UUID,
    new_role TEXT
)
RETURNS VOID AS $$
BEGIN
    -- Security Check: Ensure caller is an admin
    IF NOT public.is_admin(auth.uid()) THEN
        RAISE EXCEPTION 'Access Denied: Only Super Admins can update user roles.';
    END IF;

    -- Validate role value
    IF new_role NOT IN ('admin', 'accountant', 'support', 'user') THEN
        RAISE EXCEPTION 'Invalid role: Must be admin, accountant, support, or user.';
    END IF;

    -- Update target profile role
    UPDATE public.profiles
    SET role = new_role,
        updated_at = NOW()
    WHERE id = target_user_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Grant execution to authenticated users (security logic inside RPC enforces admin check)
GRANT EXECUTE ON FUNCTION public.update_user_role(UUID, TEXT) TO authenticated;

-- 4. RLS POLICIES FOR USER MANAGEMENT
DROP POLICY IF EXISTS "Admins and Staff can view all profiles" ON public.profiles;
CREATE POLICY "Admins and Staff can view all profiles"
    ON public.profiles FOR SELECT
    USING (auth.uid() = id OR public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Admins can update all profiles" ON public.profiles;
CREATE POLICY "Admins can update all profiles"
    ON public.profiles FOR UPDATE
    USING (auth.uid() = id OR public.is_admin(auth.uid()));
