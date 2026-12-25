-- =====================================================================
-- PayLenze Fix:
--   1) Allow 'support', 'security', 'system' in notifications_category_check
--      (fixes ticket resolution, PIN unlock, customer update & escalation RPCs!)
--   2) Add unread_user_count on support_tickets + trigger on support_messages
--      so Customer Care & Admin see exact unread message counts like WhatsApp
-- =====================================================================

-- 1. Fix notifications category check constraint
ALTER TABLE public.notifications DROP CONSTRAINT IF EXISTS notifications_category_check;
ALTER TABLE public.notifications
  ADD CONSTRAINT notifications_category_check
  CHECK (category = ANY (ARRAY[
    'transactions'::text,
    'alerts'::text,
    'promos'::text,
    'support'::text,
    'security'::text,
    'system'::text
  ]));

-- 2. Add exact unread customer message counter to support_tickets
ALTER TABLE public.support_tickets
  ADD COLUMN IF NOT EXISTS unread_user_count integer NOT NULL DEFAULT 0;

-- Guard unread_user_count in customer update trigger (only staff/trigger may reset)
-- (Already allowed to update only read flags by staff; let's backfill accurately now!)

-- Backfill unread_user_count for currently unread tickets:
-- Count customer messages sent after the latest admin message (or 1 if admin_unread=true and 0 msgs)
WITH last_admin AS (
  SELECT ticket_id, max(created_at) AS last_admin_at
  FROM public.support_messages
  WHERE is_admin = true
  GROUP BY ticket_id
),
counts AS (
  SELECT m.ticket_id, count(*)::integer AS cnt
  FROM public.support_messages m
  LEFT JOIN last_admin la ON la.ticket_id = m.ticket_id
  WHERE m.is_admin = false
    AND (la.last_admin_at IS NULL OR m.created_at > la.last_admin_at)
  GROUP BY m.ticket_id
)
UPDATE public.support_tickets t
SET unread_user_count = CASE
  WHEN t.admin_unread = true THEN GREATEST(COALESCE(c.cnt, 0), 0)
  ELSE 0
END
FROM (SELECT id FROM public.support_tickets) s
LEFT JOIN counts c ON c.ticket_id = s.id
WHERE t.id = s.id;

-- Maintain unread_user_count & admin_unread automatically when messages are inserted
CREATE OR REPLACE FUNCTION public._trg_support_message_counter()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF NEW.is_admin = false THEN
    UPDATE public.support_tickets
    SET unread_user_count = unread_user_count + 1,
        admin_unread = true,
        user_unread = false,
        updated_at = now()
    WHERE id = NEW.ticket_id;
  ELSE
    UPDATE public.support_tickets
    SET unread_user_count = 0,
        admin_unread = false,
        user_unread = true,
        updated_at = now()
    WHERE id = NEW.ticket_id;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_support_message_counter ON public.support_messages;
CREATE TRIGGER trg_support_message_counter
  AFTER INSERT ON public.support_messages
  FOR EACH ROW EXECUTE FUNCTION public._trg_support_message_counter();
