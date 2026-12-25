-- Bulk Subscriptions: reusable provider-matched receiver lists, receivers, and scheduled bulk runs.

CREATE TABLE IF NOT EXISTS public.bulk_receiver_lists (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    service_type TEXT NOT NULL CHECK (service_type IN ('Airtime', 'Data', 'Electricity')),
    provider_code TEXT NOT NULL,
    provider_name TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_bulk_receiver_lists_profile_id
    ON public.bulk_receiver_lists(profile_id);
CREATE INDEX IF NOT EXISTS idx_bulk_receiver_lists_match
    ON public.bulk_receiver_lists(profile_id, service_type, provider_code);

CREATE TABLE IF NOT EXISTS public.bulk_receivers (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    list_id UUID NOT NULL REFERENCES public.bulk_receiver_lists(id) ON DELETE CASCADE,
    profile_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    identifier TEXT NOT NULL,
    label TEXT NOT NULL DEFAULT '',
    meter_type TEXT CHECK (meter_type IS NULL OR meter_type IN ('prepaid', 'postpaid')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (list_id, identifier)
);

CREATE INDEX IF NOT EXISTS idx_bulk_receivers_list_id
    ON public.bulk_receivers(list_id);
CREATE INDEX IF NOT EXISTS idx_bulk_receivers_profile_id
    ON public.bulk_receivers(profile_id);

CREATE TABLE IF NOT EXISTS public.scheduled_bulk_subscriptions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    profile_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    list_id UUID NOT NULL REFERENCES public.bulk_receiver_lists(id) ON DELETE CASCADE,
    budget_id UUID REFERENCES public.budgets(id) ON DELETE SET NULL,
    title TEXT NOT NULL,
    service_type TEXT NOT NULL CHECK (service_type IN ('Airtime', 'Data', 'Electricity')),
    provider_code TEXT NOT NULL,
    package_name TEXT,
    variation_code TEXT,
    unit_amount NUMERIC(15,2) NOT NULL CHECK (unit_amount > 0),
    frequency TEXT NOT NULL CHECK (frequency IN ('one_time', 'daily', 'weekly', 'monthly')),
    next_run_date TIMESTAMPTZ NOT NULL,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paused', 'completed', 'cancelled')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_scheduled_bulk_subs_profile_id
    ON public.scheduled_bulk_subscriptions(profile_id);
CREATE INDEX IF NOT EXISTS idx_scheduled_bulk_subs_list_id
    ON public.scheduled_bulk_subscriptions(list_id);
CREATE INDEX IF NOT EXISTS idx_scheduled_bulk_subs_budget_id
    ON public.scheduled_bulk_subscriptions(budget_id);

ALTER TABLE public.bulk_receiver_lists ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bulk_receivers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.scheduled_bulk_subscriptions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users manage own bulk receiver lists" ON public.bulk_receiver_lists;
CREATE POLICY "Users manage own bulk receiver lists"
    ON public.bulk_receiver_lists
    FOR ALL
    TO authenticated
    USING ((SELECT auth.uid()) = profile_id)
    WITH CHECK ((SELECT auth.uid()) = profile_id);

DROP POLICY IF EXISTS "Users manage own bulk receivers" ON public.bulk_receivers;
CREATE POLICY "Users manage own bulk receivers"
    ON public.bulk_receivers
    FOR ALL
    TO authenticated
    USING ((SELECT auth.uid()) = profile_id)
    WITH CHECK (
        (SELECT auth.uid()) = profile_id
        AND EXISTS (
            SELECT 1 FROM public.bulk_receiver_lists l
            WHERE l.id = list_id AND l.profile_id = (SELECT auth.uid())
        )
    );

DROP POLICY IF EXISTS "Users manage own scheduled bulk subscriptions" ON public.scheduled_bulk_subscriptions;
CREATE POLICY "Users manage own scheduled bulk subscriptions"
    ON public.scheduled_bulk_subscriptions
    FOR ALL
    TO authenticated
    USING ((SELECT auth.uid()) = profile_id)
    WITH CHECK (
        (SELECT auth.uid()) = profile_id
        AND EXISTS (
            SELECT 1 FROM public.bulk_receiver_lists l
            WHERE l.id = list_id AND l.profile_id = (SELECT auth.uid())
        )
    );
