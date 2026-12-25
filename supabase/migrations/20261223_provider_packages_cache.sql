-- Shared server-side package catalog cache for all vending providers
-- (ClubKonnect, VTPass). Enables instant table/picker loads, diff-only updates,
-- and real-time change notifications to clients & Admin Console.

CREATE TABLE IF NOT EXISTS public.provider_packages_cache (
    id TEXT PRIMARY KEY,
    provider_code TEXT NOT NULL CHECK (provider_code IN ('clubkonnect', 'vtpass')),
    service_type TEXT NOT NULL CHECK (service_type IN ('Airtime', 'Data', 'Electricity', 'Cable TV', 'Betting', 'Smile', 'WAEC', 'JAMB')),
    service_id TEXT NOT NULL,
    package_code TEXT NOT NULL,
    package_name TEXT NOT NULL,
    base_amount NUMERIC(12, 2) NOT NULL DEFAULT 0.00,
    data_type TEXT NOT NULL DEFAULT '',
    is_available BOOLEAN NOT NULL DEFAULT true,
    payload_hash TEXT NOT NULL,
    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_provider_packages_lookup
    ON public.provider_packages_cache (service_type, service_id, provider_code)
    WHERE is_available = true;

CREATE INDEX IF NOT EXISTS idx_provider_packages_provider_updated
    ON public.provider_packages_cache (provider_code, updated_at DESC);

ALTER TABLE public.provider_packages_cache ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public read provider_packages_cache" ON public.provider_packages_cache;
CREATE POLICY "Public read provider_packages_cache"
    ON public.provider_packages_cache
    FOR SELECT
    TO anon, authenticated
    USING (true);

REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.provider_packages_cache FROM anon, authenticated;
GRANT SELECT ON public.provider_packages_cache TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.provider_packages_cache TO service_role;

-- Publish to Supabase Realtime so clients watch server package/price changes live.
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime'
          AND schemaname = 'public'
          AND tablename = 'provider_packages_cache'
    ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.provider_packages_cache;
    END IF;
END;
$$;
