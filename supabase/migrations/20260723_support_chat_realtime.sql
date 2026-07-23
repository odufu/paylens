-- ============================================================================
-- SUPABASE MIGRATION: Support Chat & Realtime Ticket System
-- Date: 2026-07-23
-- Description: Creates tables, RLS policies, trigger functions, and Supabase Realtime 
--              publications for the WhatsApp-style Live Customer Support System.
-- ============================================================================

-- 1. SUPPORT TICKETS TABLE
CREATE TABLE IF NOT EXISTS public.support_tickets (
    id TEXT PRIMARY KEY, -- e.g. #TKT-12934
    profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
    transaction_id UUID REFERENCES public.transactions(id) ON DELETE SET NULL,
    title TEXT NOT NULL,
    description TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'escalated' CHECK (status IN ('escalated', 'resolved', 'closed')),
    admin_unread BOOLEAN NOT NULL DEFAULT false,
    user_unread BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL,
    updated_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

-- Indexes for lightning fast lookups
CREATE INDEX IF NOT EXISTS idx_support_tickets_profile_id ON public.support_tickets(profile_id);
CREATE INDEX IF NOT EXISTS idx_support_tickets_status ON public.support_tickets(status);
CREATE INDEX IF NOT EXISTS idx_support_tickets_admin_unread ON public.support_tickets(admin_unread);

-- 2. SUPPORT MESSAGES TABLE
CREATE TABLE IF NOT EXISTS public.support_messages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    ticket_id TEXT REFERENCES public.support_tickets(id) ON DELETE CASCADE NOT NULL,
    sender_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    message TEXT NOT NULL,
    is_admin BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_support_messages_ticket_id ON public.support_messages(ticket_id);
CREATE INDEX IF NOT EXISTS idx_support_messages_created_at ON public.support_messages(created_at);

-- 3. TRIGGER FUNCTION: AUTOMATIC UNREAD BADGE DISPATCHER
CREATE OR REPLACE FUNCTION public.handle_support_message_unread()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.is_admin = TRUE THEN
        -- Admin replied: set user_unread = true, admin_unread = false
        UPDATE public.support_tickets
        SET user_unread = TRUE,
            admin_unread = FALSE,
            updated_at = NOW()
        WHERE id = NEW.ticket_id;
    ELSE
        -- Customer sent message: set admin_unread = true, user_unread = false
        UPDATE public.support_tickets
        SET admin_unread = TRUE,
            user_unread = FALSE,
            updated_at = NOW()
        WHERE id = NEW.ticket_id;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Drop trigger if exists and recreate
DROP TRIGGER IF EXISTS trg_support_message_unread ON public.support_messages;
CREATE TRIGGER trg_support_message_unread
    AFTER INSERT ON public.support_messages
    FOR EACH ROW
    EXECUTE FUNCTION public.handle_support_message_unread();

-- 4. ROW LEVEL SECURITY (RLS) POLICIES
ALTER TABLE public.support_tickets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.support_messages ENABLE ROW LEVEL SECURITY;

-- Support Tickets Policies
DROP POLICY IF EXISTS "Users can view their own support tickets" ON public.support_tickets;
CREATE POLICY "Users can view their own support tickets"
    ON public.support_tickets FOR SELECT
    USING (auth.uid() = profile_id OR public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Users can create support tickets" ON public.support_tickets;
CREATE POLICY "Users can create support tickets"
    ON public.support_tickets FOR INSERT
    WITH CHECK (auth.uid() = profile_id OR public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Users and Admins can update support tickets" ON public.support_tickets;
CREATE POLICY "Users and Admins can update support tickets"
    ON public.support_tickets FOR UPDATE
    USING (auth.uid() = profile_id OR public.is_admin(auth.uid()));

-- Support Messages Policies
DROP POLICY IF EXISTS "Users can view messages for their tickets" ON public.support_messages;
CREATE POLICY "Users can view messages for their tickets"
    ON public.support_messages FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM public.support_tickets
            WHERE id = ticket_id AND (profile_id = auth.uid() OR public.is_admin(auth.uid()))
        )
    );

DROP POLICY IF EXISTS "Users can insert messages into their tickets" ON public.support_messages;
CREATE POLICY "Users can insert messages into their tickets"
    ON public.support_messages FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM public.support_tickets
            WHERE id = ticket_id AND (profile_id = auth.uid() OR public.is_admin(auth.uid()))
        )
    );

-- 5. ENABLE SUPABASE REALTIME FOR LIVE CHAT STREAMS
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables 
        WHERE pubname = 'supabase_realtime' AND tablename = 'support_tickets'
    ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.support_tickets;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables 
        WHERE pubname = 'supabase_realtime' AND tablename = 'support_messages'
    ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.support_messages;
    END IF;
END $$;
