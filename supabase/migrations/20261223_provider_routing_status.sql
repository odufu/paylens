-- Public, non-secret routing status projection synced from public.provider_configs.
-- Allows all authenticated/anon clients to observe admin ON/OFF toggles and primary gateway
-- switches in real time via Supabase Realtime without exposing provider API keys/secrets.

CREATE TABLE IF NOT EXISTS public.provider_routing_status (
    id text PRIMARY KEY,
    name text NOT NULL,
    category text NOT NULL,
    environment text NOT NULL DEFAULT 'live',
    is_primary boolean NOT NULL DEFAULT false,
    is_active boolean NOT NULL DEFAULT false,
    updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.provider_routing_status ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public read provider_routing_status" ON public.provider_routing_status;
CREATE POLICY "Public read provider_routing_status"
    ON public.provider_routing_status
    FOR SELECT
    TO anon, authenticated
    USING (true);

REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.provider_routing_status FROM anon, authenticated;
GRANT SELECT ON public.provider_routing_status TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.sync_provider_routing_status()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        DELETE FROM public.provider_routing_status WHERE id = OLD.id;
        RETURN OLD;
    END IF;

    INSERT INTO public.provider_routing_status (
        id, name, category, environment, is_primary, is_active, updated_at
    )
    VALUES (
        NEW.id, NEW.name, NEW.category, COALESCE(NEW.environment, 'live'),
        COALESCE(NEW.is_primary, false), COALESCE(NEW.is_active, false),
        COALESCE(NEW.updated_at, now())
    )
    ON CONFLICT (id) DO UPDATE SET
        name = EXCLUDED.name,
        category = EXCLUDED.category,
        environment = EXCLUDED.environment,
        is_primary = EXCLUDED.is_primary,
        is_active = EXCLUDED.is_active,
        updated_at = EXCLUDED.updated_at;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.sync_provider_routing_status() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_sync_provider_routing_status ON public.provider_configs;
CREATE TRIGGER trg_sync_provider_routing_status
    AFTER INSERT OR UPDATE OR DELETE ON public.provider_configs
    FOR EACH ROW
    EXECUTE FUNCTION public.sync_provider_routing_status();

-- Ensure ClubKonnect uses REST API v1 live URL as primary vending gateway;
-- keep VTPass inactive until credentials are supplied.
UPDATE public.provider_configs
SET base_url = 'https://api.nellobytesystems.com/v1',
    is_active = true,
    is_primary = true,
    environment = 'live',
    updated_at = now()
WHERE id = 'clubkonnect';

UPDATE public.provider_configs
SET is_active = false,
    is_primary = false,
    updated_at = now()
WHERE id = 'vtpass';

UPDATE public.provider_configs
SET is_active = true,
    is_primary = true,
    environment = 'live',
    updated_at = now()
WHERE id = 'paystack';

-- Backfill routing status from current provider_configs.
INSERT INTO public.provider_routing_status (
    id, name, category, environment, is_primary, is_active, updated_at
)
SELECT
    id, name, category, COALESCE(environment, 'live'),
    COALESCE(is_primary, false), COALESCE(is_active, false),
    COALESCE(updated_at, now())
FROM public.provider_configs
ON CONFLICT (id) DO UPDATE SET
    name = EXCLUDED.name,
    category = EXCLUDED.category,
    environment = EXCLUDED.environment,
    is_primary = EXCLUDED.is_primary,
    is_active = EXCLUDED.is_active,
    updated_at = EXCLUDED.updated_at;

-- Publish safe status table to Supabase Realtime (idempotent).
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime'
          AND schemaname = 'public'
          AND tablename = 'provider_routing_status'
    ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.provider_routing_status;
    END IF;
END;
$$;
