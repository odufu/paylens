-- =====================================================================
-- PayLenze:
--   1) Classified Customer Care Issue Lifecycle + Shared Resolution Timeline
--   2) Personalized Paystack Bank Transfer Funding Attempts (Realtime)
-- =====================================================================

-- 1. Upgrade support_tickets status & issue_category constraints
ALTER TABLE public.support_tickets DROP CONSTRAINT IF EXISTS support_tickets_status_check;
ALTER TABLE public.support_tickets
  ADD CONSTRAINT support_tickets_status_check
  CHECK (status IN (
    'escalated',        -- Reported / New
    'in_progress',      -- Investigating (claimed by agent)
    'waiting_customer', -- Waiting on Customer reply/info
    'awaiting_admin',   -- Escalated to Super Admin (Maker-Checker)
    'resolved',         -- Fix applied / Resolved
    'closed'            -- Closed / Archived
  ));

ALTER TABLE public.support_tickets DROP CONSTRAINT IF EXISTS support_tickets_category_check;
ALTER TABLE public.support_tickets
  ADD CONSTRAINT support_tickets_category_check
  CHECK (issue_category IN (
    'pending_bill',
    'failed_debit',
    'missing_token',
    'wallet_funding',
    'p2p_transfer',
    'budget_schedule',
    'pin_security',
    'kyc_tier',
    'account_bug',
    'general'
  ));

-- 2. Shared Ticket Resolution Timeline Table (Client + Support + Admin)
CREATE TABLE IF NOT EXISTS public.support_ticket_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  ticket_id text NOT NULL REFERENCES public.support_tickets(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  actor_id uuid NULL,
  actor_name text NOT NULL DEFAULT 'System',
  actor_role text NOT NULL DEFAULT 'system'
    CHECK (actor_role IN ('user', 'support', 'admin', 'accountant', 'system')),
  event_type text NOT NULL
    CHECK (event_type IN (
      'reported', 'claimed', 'classified', 'stage_changed', 'priority_changed',
      'note', 'requery', 'escalated_admin', 'admin_decision',
      'resolved', 'reopened', 'closed'
    )),
  from_status text NULL,
  to_status text NULL,
  summary text NOT NULL,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  is_internal boolean NOT NULL DEFAULT false
);

CREATE INDEX IF NOT EXISTS idx_ticket_events_ticket_time
  ON public.support_ticket_events (ticket_id, created_at ASC);

ALTER TABLE public.support_ticket_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Ticket participants view timeline events" ON public.support_ticket_events;
CREATE POLICY "Ticket participants view timeline events"
  ON public.support_ticket_events
  FOR SELECT
  TO authenticated
  USING (
    public.is_support((SELECT auth.uid()))
    OR (
      NOT is_internal
      AND EXISTS (
        SELECT 1 FROM public.support_tickets t
        WHERE t.id = support_ticket_events.ticket_id
          AND t.profile_id = (SELECT auth.uid())
      )
    )
  );

-- Strictly append-only from client side; all writes via triggers / SECURITY DEFINER RPCs
REVOKE INSERT, UPDATE, DELETE ON public.support_ticket_events FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.support_ticket_events TO authenticated;

-- Enable Realtime on support_ticket_events
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'support_ticket_events'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.support_ticket_events;
  END IF;
END $$;

-- 3. Internal helper to write a ticket timeline event
CREATE OR REPLACE FUNCTION public._write_ticket_event(
  p_ticket_id text,
  p_actor_id uuid,
  p_event_type text,
  p_summary text,
  p_from_status text DEFAULT NULL,
  p_to_status text DEFAULT NULL,
  p_details jsonb DEFAULT '{}'::jsonb,
  p_is_internal boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_name text := 'System';
  v_role text := 'system';
  v_actor uuid := COALESCE(p_actor_id, auth.uid());
BEGIN
  IF v_actor IS NOT NULL THEN
    SELECT COALESCE(NULLIF(trim(full_name), ''), phone, email, 'User'),
           COALESCE(NULLIF(lower(role), ''), 'user')
      INTO v_name, v_role
    FROM public.profiles
    WHERE id = v_actor;
    IF v_role NOT IN ('user', 'support', 'admin', 'accountant', 'system') THEN
      v_role := 'user';
    END IF;
  END IF;

  INSERT INTO public.support_ticket_events (
    ticket_id, actor_id, actor_name, actor_role, event_type,
    from_status, to_status, summary, details, is_internal
  ) VALUES (
    p_ticket_id, v_actor, COALESCE(v_name, 'System'), v_role, p_event_type,
    p_from_status, p_to_status, left(COALESCE(p_summary, p_event_type), 500),
    public._scrub_log_metadata(COALESCE(p_details, '{}'::jsonb)),
    COALESCE(p_is_internal, false)
  );
END;
$$;

REVOKE ALL ON FUNCTION public._write_ticket_event(text, uuid, text, text, text, text, jsonb, boolean) FROM PUBLIC, anon, authenticated;

-- 4. Guard support_tickets INSERT / UPDATE so customers cannot spoof staff fields
CREATE OR REPLACE FUNCTION public._trg_guard_support_ticket_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_support(auth.uid()) THEN
    NEW.status := 'escalated';
    NEW.assigned_to := NULL;
    NEW.resolved_by := NULL;
    NEW.resolved_at := NULL;
    NEW.resolution_note := NULL;
    NEW.escalation_request := NULL;
    IF NEW.priority NOT IN ('low', 'normal') THEN
      NEW.priority := 'normal';
    END IF;
  END IF;
  IF NEW.issue_category IS NULL OR NEW.issue_category NOT IN (
    'pending_bill','failed_debit','missing_token','wallet_funding',
    'p2p_transfer','budget_schedule','pin_security','kyc_tier','account_bug','general'
  ) THEN
    NEW.issue_category := 'general';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_guard_support_ticket_insert ON public.support_tickets;
CREATE TRIGGER trg_guard_support_ticket_insert
  BEFORE INSERT ON public.support_tickets
  FOR EACH ROW EXECUTE FUNCTION public._trg_guard_support_ticket_insert();

CREATE OR REPLACE FUNCTION public._trg_guard_support_ticket_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  -- Bypass for server-side service role / SECURITY DEFINER functions owned by postgres
  IF auth.uid() IS NOT NULL AND NOT public.is_support(auth.uid()) THEN
    -- Customers may only flip read flags and updated_at via direct table updates
    IF NEW.status IS DISTINCT FROM OLD.status
       OR NEW.priority IS DISTINCT FROM OLD.priority
       OR NEW.issue_category IS DISTINCT FROM OLD.issue_category
       OR NEW.assigned_to IS DISTINCT FROM OLD.assigned_to
       OR NEW.resolution_note IS DISTINCT FROM OLD.resolution_note
       OR NEW.resolved_by IS DISTINCT FROM OLD.resolved_by
       OR NEW.resolved_at IS DISTINCT FROM OLD.resolved_at
       OR NEW.escalation_request IS DISTINCT FROM OLD.escalation_request THEN
      RAISE EXCEPTION 'Only Customer Care staff can modify ticket status, classification, or ownership.';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_guard_support_ticket_update ON public.support_tickets;
CREATE TRIGGER trg_guard_support_ticket_update
  BEFORE UPDATE ON public.support_tickets
  FOR EACH ROW EXECUTE FUNCTION public._trg_guard_support_ticket_update();

-- Automatically write initial 'reported' event when a ticket is created
CREATE OR REPLACE FUNCTION public._trg_ticket_event_on_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  PERFORM public._write_ticket_event(
    NEW.id,
    NEW.profile_id,
    'reported',
    format('Issue reported under "%s" (%s priority).', replace(NEW.issue_category, '_', ' '), upper(NEW.priority)),
    NULL,
    NEW.status,
    jsonb_build_object('title', NEW.title, 'issue_category', NEW.issue_category, 'priority', NEW.priority, 'transaction_id', NEW.transaction_id),
    false
  );
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_ticket_event_on_insert ON public.support_tickets;
CREATE TRIGGER trg_ticket_event_on_insert
  AFTER INSERT ON public.support_tickets
  FOR EACH ROW EXECUTE FUNCTION public._trg_ticket_event_on_insert();

-- 5. Backfill smart classifications & initial timeline events for existing tickets
UPDATE public.support_tickets
SET issue_category = CASE
  WHEN lower(title) LIKE '%pending%' THEN 'pending_bill'
  WHEN lower(title) LIKE '%failed%' THEN 'failed_debit'
  WHEN lower(title) LIKE '%token%' OR lower(title) LIKE '%pin%' THEN 'missing_token'
  WHEN lower(title) LIKE '%fund%' OR lower(title) LIKE '%deposit%' THEN 'wallet_funding'
  WHEN lower(title) LIKE '%transfer%' THEN 'p2p_transfer'
  WHEN lower(title) LIKE '%budget%' OR lower(title) LIKE '%schedule%' THEN 'budget_schedule'
  WHEN lower(title) LIKE '%kyc%' OR lower(title) LIKE '%bvn%' THEN 'kyc_tier'
  ELSE issue_category
END
WHERE issue_category = 'general';

INSERT INTO public.support_ticket_events (ticket_id, actor_id, actor_name, actor_role, event_type, to_status, summary, created_at)
SELECT t.id, t.profile_id, COALESCE(NULLIF(trim(p.full_name), ''), p.phone, 'Customer'), 'user',
       'reported', 'escalated',
       format('Issue reported under "%s".', replace(t.issue_category, '_', ' ')),
       t.created_at
FROM public.support_tickets t
LEFT JOIN public.profiles p ON p.id = t.profile_id
WHERE NOT EXISTS (
  SELECT 1 FROM public.support_ticket_events e WHERE e.ticket_id = t.id AND e.event_type = 'reported'
);

INSERT INTO public.support_ticket_events (ticket_id, actor_id, actor_name, actor_role, event_type, from_status, to_status, summary, created_at)
SELECT t.id, t.resolved_by, 'Customer Care', 'support',
       'resolved', 'escalated', 'resolved',
       COALESCE(NULLIF(trim(t.resolution_note), ''), 'Issue marked resolved by Customer Care.'),
       COALESCE(t.resolved_at, t.updated_at, t.created_at)
FROM public.support_tickets t
WHERE t.status = 'resolved'
  AND NOT EXISTS (
    SELECT 1 FROM public.support_ticket_events e WHERE e.ticket_id = t.id AND e.event_type = 'resolved'
  );

-- 6. Upgrade Customer Care RPCs to write rich timeline events
CREATE OR REPLACE FUNCTION public.support_claim_ticket(p_ticket_id text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_old_status text;
  v_new_status text;
BEGIN
  IF NOT public.is_support(v_uid) THEN
    RAISE EXCEPTION 'Unauthorized: Customer Care access required.';
  END IF;

  SELECT status INTO v_old_status FROM public.support_tickets WHERE id = p_ticket_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Ticket not found.');
  END IF;

  v_new_status := CASE WHEN v_old_status = 'escalated' THEN 'in_progress' ELSE v_old_status END;

  UPDATE public.support_tickets
  SET assigned_to = v_uid,
      status = v_new_status,
      admin_unread = false,
      updated_at = now()
  WHERE id = p_ticket_id;

  PERFORM public._write_ticket_event(
    p_ticket_id, v_uid, 'claimed',
    CASE WHEN v_new_status <> v_old_status
      THEN 'Agent claimed ticket and began investigation.'
      ELSE 'Agent took ownership of ticket.' END,
    v_old_status, v_new_status, '{}'::jsonb, false
  );

  RETURN jsonb_build_object('success', true, 'assigned_to', v_uid, 'status', v_new_status);
END;
$$;

DROP FUNCTION IF EXISTS public.support_update_ticket(text, text, text, text, text);
CREATE OR REPLACE FUNCTION public.support_update_ticket(
  p_ticket_id text,
  p_status text DEFAULT NULL,
  p_priority text DEFAULT NULL,
  p_issue_category text DEFAULT NULL,
  p_resolution_note text DEFAULT NULL,
  p_is_internal boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_ticket record;
  v_status text := NULLIF(trim(COALESCE(p_status, '')), '');
  v_priority text := NULLIF(trim(COALESCE(p_priority, '')), '');
  v_category text := NULLIF(trim(COALESCE(p_issue_category, '')), '');
  v_note text := NULLIF(trim(COALESCE(p_resolution_note, '')), '');
  v_stage_label text;
BEGIN
  IF NOT public.is_support(v_uid) THEN
    RAISE EXCEPTION 'Unauthorized: Customer Care access required.';
  END IF;

  SELECT * INTO v_ticket FROM public.support_tickets WHERE id = p_ticket_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Ticket not found.');
  END IF;

  IF v_status IS NOT NULL AND v_status NOT IN ('escalated','in_progress','waiting_customer','awaiting_admin','resolved','closed') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid ticket status.');
  END IF;
  IF v_priority IS NOT NULL AND v_priority NOT IN ('low','normal','high','urgent') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid priority.');
  END IF;
  IF v_category IS NOT NULL AND v_category NOT IN (
    'pending_bill','failed_debit','missing_token','wallet_funding',
    'p2p_transfer','budget_schedule','pin_security','kyc_tier','account_bug','general'
  ) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid issue category.');
  END IF;

  UPDATE public.support_tickets
  SET status = COALESCE(v_status, status),
      priority = COALESCE(v_priority, priority),
      issue_category = COALESCE(v_category, issue_category),
      resolution_note = COALESCE(v_note, resolution_note),
      assigned_to = COALESCE(assigned_to, v_uid),
      resolved_by = CASE WHEN v_status IN ('resolved', 'closed') THEN v_uid ELSE resolved_by END,
      resolved_at = CASE WHEN v_status IN ('resolved', 'closed') THEN now() ELSE resolved_at END,
      admin_unread = false,
      user_unread = CASE WHEN v_status IN ('resolved', 'waiting_customer', 'awaiting_admin') THEN true ELSE user_unread END,
      updated_at = now()
  WHERE id = p_ticket_id;

  -- Record timeline events for each meaningful change
  IF v_category IS NOT NULL AND v_category IS DISTINCT FROM v_ticket.issue_category THEN
    PERFORM public._write_ticket_event(
      p_ticket_id, v_uid, 'classified',
      format('Issue classified as %s (was %s).', replace(v_category, '_', ' '), replace(v_ticket.issue_category, '_', ' ')),
      v_ticket.status, COALESCE(v_status, v_ticket.status),
      jsonb_build_object('old_category', v_ticket.issue_category, 'new_category', v_category),
      false
    );
  END IF;

  IF v_priority IS NOT NULL AND v_priority IS DISTINCT FROM v_ticket.priority THEN
    PERFORM public._write_ticket_event(
      p_ticket_id, v_uid, 'priority_changed',
      format('Priority updated: %s → %s.', upper(v_ticket.priority), upper(v_priority)),
      v_ticket.status, COALESCE(v_status, v_ticket.status),
      jsonb_build_object('old_priority', v_ticket.priority, 'new_priority', v_priority),
      true
    );
  END IF;

  IF v_status IS NOT NULL AND v_status IS DISTINCT FROM v_ticket.status THEN
    v_stage_label := CASE v_status
      WHEN 'escalated' THEN 'Reported / Reopened'
      WHEN 'in_progress' THEN 'Investigating'
      WHEN 'waiting_customer' THEN 'Waiting on Customer'
      WHEN 'awaiting_admin' THEN 'Escalated to Admin'
      WHEN 'resolved' THEN 'Resolved'
      WHEN 'closed' THEN 'Closed'
      ELSE v_status
    END;
    PERFORM public._write_ticket_event(
      p_ticket_id, v_uid,
      CASE v_status
        WHEN 'resolved' THEN 'resolved'
        WHEN 'closed' THEN 'closed'
        WHEN 'escalated' THEN 'reopened'
        WHEN 'awaiting_admin' THEN 'escalated_admin'
        ELSE 'stage_changed'
      END,
      COALESCE(v_note, format('Stage updated to %s.', v_stage_label)),
      v_ticket.status, v_status,
      '{}'::jsonb,
      CASE WHEN v_status IN ('resolved', 'closed', 'waiting_customer', 'awaiting_admin', 'in_progress') THEN false ELSE COALESCE(p_is_internal, false) END
    );
  ELSIF v_note IS NOT NULL THEN
    PERFORM public._write_ticket_event(
      p_ticket_id, v_uid, 'note', v_note,
      v_ticket.status, v_ticket.status, '{}'::jsonb, COALESCE(p_is_internal, false)
    );
  END IF;

  IF v_status IN ('resolved', 'waiting_customer', 'awaiting_admin') AND v_status IS DISTINCT FROM v_ticket.status THEN
    INSERT INTO public.notifications (profile_id, title, body, category, is_read, action_type)
    VALUES (
      v_ticket.profile_id,
      CASE v_status
        WHEN 'resolved' THEN 'Support Ticket Resolved (' || p_ticket_id || ')'
        WHEN 'waiting_customer' THEN 'Reply Needed on Ticket ' || p_ticket_id
        ELSE 'Ticket Escalated for Review (' || p_ticket_id || ')'
      END,
      COALESCE(v_note,
        CASE v_status
          WHEN 'resolved' THEN 'Your support request has been resolved by PayLenze Customer Care.'
          WHEN 'waiting_customer' THEN 'Customer Care asked for more information on your issue. Tap to reply.'
          ELSE 'Your issue has been escalated to a Senior Admin for final approval.'
        END),
      'support',
      false,
      'support'
    );
  END IF;

  RETURN jsonb_build_object('success', true);
END;
$$;

CREATE OR REPLACE FUNCTION public.support_add_ticket_event(
  p_ticket_id text,
  p_summary text,
  p_event_type text DEFAULT 'note',
  p_is_internal boolean DEFAULT false,
  p_details jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_status text;
  v_etype text := CASE
    WHEN p_event_type IN ('note','requery','stage_changed','classified','claimed','escalated_admin') THEN p_event_type
    ELSE 'note'
  END;
BEGIN
  IF NOT public.is_support(v_uid) THEN
    RAISE EXCEPTION 'Unauthorized: Customer Care access required.';
  END IF;
  IF trim(COALESCE(p_summary, '')) = '' THEN
    RETURN jsonb_build_object('success', false, 'message', 'Note cannot be empty.');
  END IF;

  SELECT status INTO v_status FROM public.support_tickets WHERE id = p_ticket_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Ticket not found.');
  END IF;

  PERFORM public._write_ticket_event(
    p_ticket_id, v_uid, v_etype, trim(p_summary),
    v_status, v_status, COALESCE(p_details, '{}'::jsonb), COALESCE(p_is_internal, false)
  );

  UPDATE public.support_tickets SET updated_at = now() WHERE id = p_ticket_id;
  RETURN jsonb_build_object('success', true);
END;
$$;

-- Customer reopen ticket safely
CREATE OR REPLACE FUNCTION public.customer_reopen_ticket(p_ticket_id text, p_reason text DEFAULT '')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_ticket record;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;
  SELECT * INTO v_ticket FROM public.support_tickets WHERE id = p_ticket_id AND profile_id = v_uid FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Ticket not found.');
  END IF;

  UPDATE public.support_tickets
  SET status = 'escalated',
      admin_unread = true,
      user_unread = false,
      updated_at = now()
  WHERE id = p_ticket_id;

  PERFORM public._write_ticket_event(
    p_ticket_id, v_uid, 'reopened',
    COALESCE(NULLIF(trim(COALESCE(p_reason, '')), ''), 'Customer reopened this issue for further help.'),
    v_ticket.status, 'escalated', '{}'::jsonb, false
  );
  RETURN jsonb_build_object('success', true);
END;
$$;

-- Update Maker-Checker escalation RPC to move ticket stage to awaiting_admin + log event
CREATE OR REPLACE FUNCTION public.support_request_admin_action(
  p_ticket_id text,
  p_action_type text,
  p_tx_id uuid DEFAULT NULL,
  p_budget_id uuid DEFAULT NULL,
  p_amount numeric DEFAULT NULL,
  p_reason text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_ticket record;
  v_req jsonb;
  v_admin record;
BEGIN
  IF NOT public.is_support(v_uid) THEN
    RAISE EXCEPTION 'Unauthorized: Customer Care access required.';
  END IF;
  IF p_action_type NOT IN ('refund_tx', 'release_budget_waive_fee', 'manual_credit_review', 'unfreeze_account') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid escalation action type.');
  END IF;

  SELECT * INTO v_ticket FROM public.support_tickets WHERE id = p_ticket_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Ticket not found.');
  END IF;

  v_req := jsonb_build_object(
    'action_type', p_action_type,
    'tx_id', p_tx_id,
    'budget_id', p_budget_id,
    'amount', p_amount,
    'reason', left(trim(COALESCE(p_reason, '')), 400),
    'requested_by', v_uid,
    'requested_at', now(),
    'status', 'pending_admin'
  );

  UPDATE public.support_tickets
  SET escalation_request = v_req,
      status = 'awaiting_admin',
      priority = 'high',
      assigned_to = COALESCE(assigned_to, v_uid),
      user_unread = true,
      updated_at = now()
  WHERE id = p_ticket_id;

  PERFORM public._write_ticket_event(
    p_ticket_id, v_uid, 'escalated_admin',
    format('Escalated to Admin (%s): %s', replace(p_action_type, '_', ' '), left(COALESCE(NULLIF(trim(p_reason), ''), 'Pending review'), 200)),
    v_ticket.status, 'awaiting_admin', v_req, false
  );

  FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'admin' LOOP
    INSERT INTO public.notifications (profile_id, title, body, category, is_read, action_type)
    VALUES (
      v_admin.id,
      'Admin Approval Needed: ' || replace(upper(p_action_type), '_', ' '),
      format('Ticket %s escalated by Customer Care. Reason: %s', p_ticket_id, left(COALESCE(p_reason, 'See ticket'), 180)),
      'system',
      false,
      'support'
    );
  END LOOP;

  RETURN jsonb_build_object('success', true, 'escalation_request', v_req);
END;
$$;

-- Super Admin approves/declines escalation request (Maker-Checker)
CREATE OR REPLACE FUNCTION public.admin_resolve_escalation(
  p_ticket_id text,
  p_decision text,
  p_note text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_ticket record;
  v_updated_req jsonb;
  v_new_status text;
  v_clean_note text := left(trim(COALESCE(p_note, '')), 400);
BEGIN
  IF NOT public.is_admin(v_uid) THEN
    RAISE EXCEPTION 'Unauthorized: Super Admin access required.';
  END IF;
  IF p_decision NOT IN ('approved', 'declined') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Decision must be approved or declined.');
  END IF;

  SELECT * INTO v_ticket FROM public.support_tickets WHERE id = p_ticket_id FOR UPDATE;
  IF NOT FOUND OR v_ticket.escalation_request IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'No escalation request found on this ticket.');
  END IF;

  v_updated_req := v_ticket.escalation_request || jsonb_build_object(
    'status', p_decision,
    'decided_by', v_uid,
    'decided_at', now(),
    'decision_note', v_clean_note
  );
  v_new_status := CASE WHEN p_decision = 'approved' THEN 'resolved' ELSE 'in_progress' END;

  UPDATE public.support_tickets
  SET escalation_request = v_updated_req,
      status = v_new_status,
      resolution_note = CASE WHEN v_clean_note <> '' THEN v_clean_note ELSE resolution_note END,
      resolved_by = CASE WHEN v_new_status = 'resolved' THEN v_uid ELSE resolved_by END,
      resolved_at = CASE WHEN v_new_status = 'resolved' THEN now() ELSE resolved_at END,
      user_unread = true,
      updated_at = now()
  WHERE id = p_ticket_id;

  PERFORM public._write_ticket_event(
    p_ticket_id, v_uid, 'admin_decision',
    format('Admin %s escalation request. %s', p_decision, v_clean_note),
    v_ticket.status, v_new_status, v_updated_req, false
  );

  INSERT INTO public.notifications (profile_id, title, body, category, is_read, action_type)
  VALUES (
    v_ticket.profile_id,
    format('Admin Review %s (%s)', upper(p_decision), p_ticket_id),
    COALESCE(NULLIF(v_clean_note, ''), format('Your escalated request has been %s by a PayLenze Admin.', p_decision)),
    'support',
    false,
    'support'
  );

  IF v_ticket.assigned_to IS NOT NULL AND v_ticket.assigned_to <> v_uid THEN
    INSERT INTO public.notifications (profile_id, title, body, category, is_read, action_type)
    VALUES (
      v_ticket.assigned_to,
      format('Escalation %s: %s', upper(p_decision), p_ticket_id),
      COALESCE(NULLIF(v_clean_note, ''), format('Admin %s your escalation request.', p_decision)),
      'system',
      false,
      'support'
    );
  END IF;

  RETURN jsonb_build_object('success', true, 'status', v_new_status, 'escalation_request', v_updated_req);
END;
$$;

REVOKE ALL ON FUNCTION public.support_update_ticket(text, text, text, text, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.support_add_ticket_event(text, text, text, boolean, jsonb) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_reopen_ticket(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_resolve_escalation(text, text, text) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.support_update_ticket(text, text, text, text, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.support_add_ticket_event(text, text, text, boolean, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.customer_reopen_ticket(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_resolve_escalation(text, text, text) TO authenticated;

-- 7. Personalized Paystack Bank Transfer Funding Attempts Table (Realtime)
CREATE TABLE IF NOT EXISTS public.wallet_funding_attempts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  reference text NOT NULL UNIQUE,
  gross_amount numeric(15,2) NOT NULL CHECK (gross_amount >= 100),
  estimated_fee numeric(15,2) NOT NULL DEFAULT 0,
  estimated_net numeric(15,2) NOT NULL DEFAULT 0,
  gateway_fee numeric(15,2) NULL,
  net_credited numeric(15,2) NULL,
  account_number text NULL,
  account_name text NULL,
  bank_name text NULL,
  display_text text NULL,
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'success', 'failed', 'expired')),
  failure_reason text NULL,
  expires_at timestamptz NOT NULL,
  paid_at timestamptz NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_funding_attempts_profile_created
  ON public.wallet_funding_attempts (profile_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_funding_attempts_status_expires
  ON public.wallet_funding_attempts (status, expires_at);

ALTER TABLE public.wallet_funding_attempts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users and support view funding attempts" ON public.wallet_funding_attempts;
CREATE POLICY "Users and support view funding attempts"
  ON public.wallet_funding_attempts
  FOR SELECT
  TO authenticated
  USING (
    profile_id = (SELECT auth.uid())
    OR public.is_support((SELECT auth.uid()))
  );

-- Managed strictly by Edge Functions (service_role)
REVOKE INSERT, UPDATE, DELETE ON public.wallet_funding_attempts FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.wallet_funding_attempts TO authenticated;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'wallet_funding_attempts'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.wallet_funding_attempts;
  END IF;
END $$;
