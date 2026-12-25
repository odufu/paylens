-- Restore explicit least-privilege DML grants on public schema tables.
-- On this Postgres 17 project, default privileges for tables created by the
-- `postgres` role only grant REFERENCES, TRIGGER, TRUNCATE (not SELECT/INSERT/
-- UPDATE/DELETE) to anon, authenticated, and service_role. Without table-level
-- DML grants, PostgREST returns 42501 permission denied even when RLS policies
-- allow access, causing profile loads, admin role checks, wallet syncs, and
-- service_role Edge Functions to fail.

-- Ensure future tables created by `postgres` remain accessible to service_role
-- (client roles stay explicit per migration for least privilege).
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
    GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO service_role;

-- Service role: full DML on all public tables (RLS is bypassed by service_role).
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
    public.beneficiaries,
    public.budgets,
    public.bulk_disbursement_items,
    public.bulk_disbursements,
    public.bulk_receiver_lists,
    public.bulk_receivers,
    public.deposit_signals,
    public.device_fingerprints,
    public.fees_config,
    public.kyc_verifications,
    public.loyalty_ledgers,
    public.marketing_banners,
    public.notifications,
    public.package_pricing_rules,
    public.profiles,
    public.provider_configs,
    public.provider_routing_status,
    public.referrals,
    public.risk_config,
    public.risk_events,
    public.scheduled_bulk_subscriptions,
    public.settlement_ledger,
    public.support_messages,
    public.support_tickets,
    public.transactions,
    public.vending_routes
TO service_role;

-- Anon: read-only access strictly on public non-secret configuration/content tables.
GRANT SELECT ON TABLE
    public.fees_config,
    public.marketing_banners,
    public.package_pricing_rules,
    public.provider_routing_status
TO anon;

-- Authenticated: exact DML operations matching existing RLS policies per table.
-- Read-only tables for authenticated clients (writes happen via server RPC/service_role):
GRANT SELECT ON TABLE
    public.bulk_disbursement_items,
    public.deposit_signals,
    public.device_fingerprints,
    public.kyc_verifications,
    public.loyalty_ledgers,
    public.provider_routing_status,
    public.referrals
TO authenticated;

-- Append + read tables:
GRANT SELECT, INSERT ON TABLE
    public.bulk_disbursements,
    public.support_messages
TO authenticated;

-- Read + update tables (inserts/deletes happen server-side):
GRANT SELECT, UPDATE ON TABLE
    public.risk_events
TO authenticated;

-- Read + insert + update tables (no client delete policy):
GRANT SELECT, INSERT, UPDATE ON TABLE
    public.notifications,
    public.profiles,
    public.support_tickets,
    public.transactions
TO authenticated;

-- Full DML tables (all strictly gated by owner-only or admin-only RLS policies):
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
    public.beneficiaries,
    public.budgets,
    public.bulk_receiver_lists,
    public.bulk_receivers,
    public.fees_config,
    public.marketing_banners,
    public.package_pricing_rules,
    public.provider_configs,
    public.risk_config,
    public.scheduled_bulk_subscriptions,
    public.settlement_ledger,
    public.vending_routes
TO authenticated;

-- Defense in depth: client roles should never TRUNCATE public tables.
REVOKE TRUNCATE ON ALL TABLES IN SCHEMA public FROM anon, authenticated;

-- Allow authenticated users to delete their own avatar object in the `profile` bucket
-- (matches existing INSERT/UPDATE policies).
DROP POLICY IF EXISTS "Users can delete their own avatar" ON storage.objects;
CREATE POLICY "Users can delete their own avatar"
    ON storage.objects
    FOR DELETE
    TO authenticated
    USING (
        bucket_id = 'profile'
        AND split_part(name, '.', 1) = (SELECT auth.uid())::text
    );

-- Keep bucket settings bounded for safe profile image uploads.
UPDATE storage.buckets
SET file_size_limit = 5242880,
    allowed_mime_types = ARRAY['image/jpeg', 'image/png', 'image/webp']
WHERE id = 'profile';
