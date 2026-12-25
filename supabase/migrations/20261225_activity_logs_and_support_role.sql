-- =====================================================================
-- PayLenze: App-Wide Immutable Activity Logs + Customer Care (support) Role
-- =====================================================================

-- 1. Immutable Append-Only Activity Logs Table
CREATE TABLE IF NOT EXISTS public.activity_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  created_at timestamptz NOT NULL DEFAULT now(),
  actor_id uuid NULL,
  actor_name text NULL,
  actor_role text NOT NULL DEFAULT 'system'
    CHECK (actor_role IN ('user', 'admin', 'support', 'accountant', 'system')),
  category text NOT NULL
    CHECK (category IN (
      'auth', 'wallet', 'bills', 'transfers', 'budgets', 'bulk_sub',
      'support', 'kyc', 'admin', 'pricing', 'security', 'system'
    )),
  action text NOT NULL,
  severity text NOT NULL DEFAULT 'info'
    CHECK (severity IN ('info', 'success', 'warning', 'error', 'critical')),
  target_type text NULL,
  target_id text NULL,
  summary text NOT NULL,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  source text NOT NULL DEFAULT 'db_trigger'
    CHECK (source IN ('db_trigger', 'client_app', 'edge_fn', 'rpc'))
);

CREATE INDEX IF NOT EXISTS idx_activity_logs_created_at ON public.activity_logs (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_activity_logs_category_created ON public.activity_logs (category, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_activity_logs_severity_created ON public.activity_logs (severity, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_activity_logs_actor_created ON public.activity_logs (actor_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_activity_logs_target ON public.activity_logs (target_type, target_id);

ALTER TABLE public.activity_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins can read activity logs" ON public.activity_logs;
CREATE POLICY "Admins can read activity logs"
  ON public.activity_logs
  FOR SELECT
  TO authenticated
  USING (public.is_admin((SELECT auth.uid())));

-- Strictly append-only: revoke direct client mutations
REVOKE INSERT, UPDATE, DELETE ON public.activity_logs FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.activity_logs TO authenticated;

-- 2. Internal helper to scrub sensitive keys before storing metadata
CREATE OR REPLACE FUNCTION public._scrub_log_metadata(p_data jsonb)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_result jsonb := '{}'::jsonb;
  v_key text;
  v_val jsonb;
BEGIN
  IF p_data IS NULL OR jsonb_typeof(p_data) <> 'object' THEN
    RETURN '{}'::jsonb;
  END IF;
  FOR v_key, v_val IN SELECT * FROM jsonb_each(p_data) LOOP
    IF lower(v_key) ~ '(password|pin|bvn|otp|secret|api_key|public_key|webhook|token|authorization|card_num|cvv|hash)' THEN
      v_result := v_result || jsonb_build_object(v_key, '[REDACTED]');
    ELSIF jsonb_typeof(v_val) = 'object' THEN
      v_result := v_result || jsonb_build_object(v_key, public._scrub_log_metadata(v_val));
    ELSE
      v_result := v_result || jsonb_build_object(v_key, v_val);
    END IF;
  END LOOP;
  RETURN v_result;
END;
$$;

-- 3. Internal helper to write logs safely from triggers & SECURITY DEFINER RPCs
CREATE OR REPLACE FUNCTION public._write_activity_log(
  p_actor_id uuid,
  p_actor_role text,
  p_category text,
  p_action text,
  p_severity text,
  p_summary text,
  p_target_type text DEFAULT NULL,
  p_target_id text DEFAULT NULL,
  p_metadata jsonb DEFAULT '{}'::jsonb,
  p_source text DEFAULT 'db_trigger'
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_actor_name text := NULL;
  v_resolved_role text := COALESCE(NULLIF(lower(p_actor_role), ''), 'system');
  v_resolved_actor uuid := COALESCE(p_actor_id, auth.uid());
BEGIN
  IF v_resolved_actor IS NOT NULL THEN
    SELECT COALESCE(NULLIF(trim(full_name), ''), phone, email, 'User'),
           COALESCE(NULLIF(lower(role), ''), 'user')
      INTO v_actor_name, v_resolved_role
    FROM public.profiles
    WHERE id = v_resolved_actor;
  END IF;

  IF v_resolved_role NOT IN ('user', 'admin', 'support', 'accountant', 'system') THEN
    v_resolved_role := 'system';
  END IF;

  INSERT INTO public.activity_logs (
    actor_id, actor_name, actor_role, category, action, severity,
    target_type, target_id, summary, metadata, source
  ) VALUES (
    v_resolved_actor,
    COALESCE(v_actor_name, 'System'),
    v_resolved_role,
    CASE WHEN p_category IN (
      'auth','wallet','bills','transfers','budgets','bulk_sub',
      'support','kyc','admin','pricing','security','system'
    ) THEN p_category ELSE 'system' END,
    left(COALESCE(NULLIF(trim(p_action), ''), 'event'), 80),
    CASE WHEN p_severity IN ('info','success','warning','error','critical')
         THEN p_severity ELSE 'info' END,
    left(p_target_type, 50),
    left(p_target_id, 120),
    left(COALESCE(p_summary, p_action), 500),
    public._scrub_log_metadata(p_metadata),
    CASE WHEN p_source IN ('db_trigger','client_app','edge_fn','rpc')
         THEN p_source ELSE 'db_trigger' END
  );
EXCEPTION WHEN OTHERS THEN
  -- Never break business transactions if logging fails unexpectedly
  RAISE WARNING 'Activity log write skipped: %', SQLERRM;
END;
$$;

REVOKE ALL ON FUNCTION public._write_activity_log(uuid, text, text, text, text, text, text, text, jsonb, text) FROM PUBLIC, anon, authenticated;

-- 4. Safe client-facing activity logging RPC (cannot spoof actor or role)
CREATE OR REPLACE FUNCTION public.log_app_activity(
  p_category text,
  p_action text,
  p_severity text DEFAULT 'info',
  p_summary text DEFAULT '',
  p_target_type text DEFAULT NULL,
  p_target_id text DEFAULT NULL,
  p_metadata jsonb DEFAULT '{}'::jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_role text := 'user';
BEGIN
  IF v_uid IS NULL THEN
    RETURN;
  END IF;
  SELECT COALESCE(role, 'user') INTO v_role FROM public.profiles WHERE id = v_uid;
  PERFORM public._write_activity_log(
    v_uid,
    v_role,
    p_category,
    p_action,
    p_severity,
    COALESCE(NULLIF(trim(p_summary), ''), p_action),
    p_target_type,
    p_target_id,
    COALESCE(p_metadata, '{}'::jsonb),
    'client_app'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.log_app_activity(text, text, text, text, text, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.log_app_activity(text, text, text, text, text, text, jsonb) TO authenticated;

-- 5. Server-side Paginated & Filterable Log Query RPC (Admin only)
CREATE OR REPLACE FUNCTION public.get_activity_logs(
  p_search text DEFAULT NULL,
  p_category text DEFAULT NULL,
  p_severity text DEFAULT NULL,
  p_actor_role text DEFAULT NULL,
  p_date_from timestamptz DEFAULT NULL,
  p_date_to timestamptz DEFAULT NULL,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_limit integer := LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200);
  v_offset integer := GREATEST(COALESCE(p_offset, 0), 0);
  v_search text := NULLIF(trim(COALESCE(p_search, '')), '');
  v_cat text := NULLIF(lower(trim(COALESCE(p_category, ''))), '');
  v_sev text := NULLIF(lower(trim(COALESCE(p_severity, ''))), '');
  v_role text := NULLIF(lower(trim(COALESCE(p_actor_role, ''))), '');
  v_rows jsonb;
  v_total bigint;
  v_errors bigint;
  v_security bigint;
  v_support bigint;
BEGIN
  IF NOT public.is_admin(auth.uid()) THEN
    RAISE EXCEPTION 'Unauthorized: Admin access required.';
  END IF;

  WITH filtered AS (
    SELECT *
    FROM public.activity_logs l
    WHERE (v_cat IS NULL OR v_cat = 'all' OR l.category = v_cat)
      AND (v_sev IS NULL OR v_sev = 'all' OR l.severity = v_sev)
      AND (v_role IS NULL OR v_role = 'all' OR l.actor_role = v_role)
      AND (p_date_from IS NULL OR l.created_at >= p_date_from)
      AND (p_date_to IS NULL OR l.created_at <= p_date_to)
      AND (
        v_search IS NULL
        OR l.summary ILIKE '%' || v_search || '%'
        OR l.action ILIKE '%' || v_search || '%'
        OR COALESCE(l.actor_name, '') ILIKE '%' || v_search || '%'
        OR COALESCE(l.target_id, '') ILIKE '%' || v_search || '%'
        OR COALESCE(l.target_type, '') ILIKE '%' || v_search || '%'
        OR l.metadata::text ILIKE '%' || v_search || '%'
      )
  )
  SELECT
    count(*),
    count(*) FILTER (WHERE severity IN ('error', 'critical')),
    count(*) FILTER (WHERE category = 'security'),
    count(*) FILTER (WHERE category = 'support')
    INTO v_total, v_errors, v_security, v_support
  FROM filtered;

  SELECT COALESCE(jsonb_agg(r), '[]'::jsonb)
    INTO v_rows
  FROM (
    SELECT l.*
    FROM public.activity_logs l
    WHERE (v_cat IS NULL OR v_cat = 'all' OR l.category = v_cat)
      AND (v_sev IS NULL OR v_sev = 'all' OR l.severity = v_sev)
      AND (v_role IS NULL OR v_role = 'all' OR l.actor_role = v_role)
      AND (p_date_from IS NULL OR l.created_at >= p_date_from)
      AND (p_date_to IS NULL OR l.created_at <= p_date_to)
      AND (
        v_search IS NULL
        OR l.summary ILIKE '%' || v_search || '%'
        OR l.action ILIKE '%' || v_search || '%'
        OR COALESCE(l.actor_name, '') ILIKE '%' || v_search || '%'
        OR COALESCE(l.target_id, '') ILIKE '%' || v_search || '%'
        OR COALESCE(l.target_type, '') ILIKE '%' || v_search || '%'
        OR l.metadata::text ILIKE '%' || v_search || '%'
      )
    ORDER BY l.created_at DESC
    LIMIT v_limit OFFSET v_offset
  ) r;

  RETURN jsonb_build_object(
    'rows', v_rows,
    'total_count', v_total,
    'error_count', v_errors,
    'security_count', v_security,
    'support_count', v_support
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_activity_logs(text, text, text, text, timestamptz, timestamptz, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_activity_logs(text, text, text, text, timestamptz, timestamptz, integer, integer) TO authenticated;

-- 6. Automatic Server-Side Audit Triggers
CREATE OR REPLACE FUNCTION public._trg_log_transactions()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_cat text;
  v_sev text;
BEGIN
  v_cat := CASE NEW.category
    WHEN 'transfers' THEN 'transfers'
    WHEN 'wallet' THEN 'wallet'
    WHEN 'budget' THEN 'budgets'
    ELSE 'bills'
  END;
  v_sev := CASE NEW.status
    WHEN 'success' THEN 'success'
    WHEN 'failed' THEN 'error'
    WHEN 'pending' THEN 'warning'
    WHEN 'locked' THEN 'info'
    ELSE 'info'
  END;

  IF TG_OP = 'INSERT' THEN
    PERFORM public._write_activity_log(
      COALESCE(auth.uid(), NEW.profile_id), NULL, v_cat,
      'tx_' || NEW.status, v_sev,
      format('%s (₦%s) — %s', NEW.title, abs(NEW.amount), upper(NEW.status)),
      'transaction', NEW.id::text,
      jsonb_build_object(
        'reference', NEW.reference,
        'vendor_reference', NEW.vendor_reference,
        'provider', NEW.provider,
        'amount', NEW.amount,
        'status', NEW.status,
        'profile_id', NEW.profile_id
      ),
      'db_trigger'
    );
  ELSIF TG_OP = 'UPDATE' AND OLD.status IS DISTINCT FROM NEW.status THEN
    PERFORM public._write_activity_log(
      auth.uid(), NULL, v_cat,
      'tx_status_' || OLD.status || '_to_' || NEW.status, v_sev,
      format('Tx %s status: %s → %s (%s)', NEW.reference, OLD.status, NEW.status, NEW.title),
      'transaction', NEW.id::text,
      jsonb_build_object(
        'reference', NEW.reference,
        'old_status', OLD.status,
        'new_status', NEW.status,
        'amount', NEW.amount,
        'provider', NEW.provider,
        'profile_id', NEW.profile_id
      ),
      'db_trigger'
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_log_transactions ON public.transactions;
CREATE TRIGGER trg_log_transactions
  AFTER INSERT OR UPDATE ON public.transactions
  FOR EACH ROW EXECUTE FUNCTION public._trg_log_transactions();

CREATE OR REPLACE FUNCTION public._trg_log_budgets()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    PERFORM public._write_activity_log(
      COALESCE(auth.uid(), NEW.profile_id), NULL, 'budgets',
      'budget_created', 'info',
      format('Budget created: %s (%s • ₦%s)', NEW.title, NEW.service_type, NEW.amount),
      'budget', NEW.id::text,
      jsonb_build_object('service_type', NEW.service_type, 'amount', NEW.amount, 'is_automatic', NEW.is_automatic, 'frequency', NEW.frequency, 'next_run_date', NEW.next_run_date),
      'db_trigger'
    );
  ELSIF TG_OP = 'UPDATE' AND (OLD.status IS DISTINCT FROM NEW.status OR OLD.next_run_date IS DISTINCT FROM NEW.next_run_date) THEN
    PERFORM public._write_activity_log(
      auth.uid(), NULL, 'budgets',
      'budget_' || COALESCE(NEW.status, 'updated'),
      CASE WHEN NEW.status = 'cancelled' THEN 'warning' ELSE 'info' END,
      format('Budget "%s" updated: status %s → %s', NEW.title, OLD.status, NEW.status),
      'budget', NEW.id::text,
      jsonb_build_object('old_status', OLD.status, 'new_status', NEW.status, 'old_next_run', OLD.next_run_date, 'new_next_run', NEW.next_run_date, 'amount', NEW.amount),
      'db_trigger'
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_log_budgets ON public.budgets;
CREATE TRIGGER trg_log_budgets
  AFTER INSERT OR UPDATE ON public.budgets
  FOR EACH ROW EXECUTE FUNCTION public._trg_log_budgets();

CREATE OR REPLACE FUNCTION public._trg_log_bulk_schedules()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    PERFORM public._write_activity_log(
      COALESCE(auth.uid(), NEW.profile_id), NULL, 'bulk_sub',
      'bulk_schedule_created', 'info',
      format('Bulk schedule created: %s (%s)', NEW.title, NEW.service_type),
      'bulk_schedule', NEW.id::text,
      jsonb_build_object('service_type', NEW.service_type, 'provider_code', NEW.provider_code, 'frequency', NEW.frequency, 'next_run_date', NEW.next_run_date),
      'db_trigger'
    );
  ELSIF TG_OP = 'UPDATE' AND OLD.status IS DISTINCT FROM NEW.status THEN
    PERFORM public._write_activity_log(
      auth.uid(), NULL, 'bulk_sub',
      'bulk_schedule_' || NEW.status,
      CASE WHEN NEW.status IN ('cancelled', 'failed') THEN 'warning' ELSE 'info' END,
      format('Bulk schedule "%s" status: %s → %s', NEW.title, OLD.status, NEW.status),
      'bulk_schedule', NEW.id::text,
      jsonb_build_object('old_status', OLD.status, 'new_status', NEW.status),
      'db_trigger'
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_log_bulk_schedules ON public.scheduled_bulk_subscriptions;
CREATE TRIGGER trg_log_bulk_schedules
  AFTER INSERT OR UPDATE ON public.scheduled_bulk_subscriptions
  FOR EACH ROW EXECUTE FUNCTION public._trg_log_bulk_schedules();

CREATE OR REPLACE FUNCTION public._trg_log_profiles_sensitive()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF OLD.role IS DISTINCT FROM NEW.role THEN
    PERFORM public._write_activity_log(
      auth.uid(), NULL, 'admin',
      'role_updated', 'warning',
      format('Role changed for %s: %s → %s', COALESCE(NEW.full_name, NEW.phone), OLD.role, NEW.role),
      'profile', NEW.id::text,
      jsonb_build_object('old_role', OLD.role, 'new_role', NEW.role),
      'db_trigger'
    );
  END IF;

  IF OLD.account_status IS DISTINCT FROM NEW.account_status THEN
    PERFORM public._write_activity_log(
      auth.uid(), NULL, 'security',
      'account_status_' || NEW.account_status,
      CASE WHEN NEW.account_status IN ('frozen','restricted') THEN 'critical'
           WHEN NEW.account_status = 'under_review' THEN 'warning'
           ELSE 'success' END,
      format('Account status for %s: %s → %s', COALESCE(NEW.full_name, NEW.phone), OLD.account_status, NEW.account_status),
      'profile', NEW.id::text,
      jsonb_build_object('old_status', OLD.account_status, 'new_status', NEW.account_status, 'reason', NEW.freeze_reason),
      'db_trigger'
    );
  END IF;

  IF OLD.kyc_verified IS DISTINCT FROM NEW.kyc_verified OR OLD.kyc_tier IS DISTINCT FROM NEW.kyc_tier THEN
    PERFORM public._write_activity_log(
      auth.uid(), NULL, 'kyc',
      'kyc_tier_updated', 'success',
      format('KYC updated for %s: Tier %s → Tier %s', COALESCE(NEW.full_name, NEW.phone), OLD.kyc_tier, NEW.kyc_tier),
      'profile', NEW.id::text,
      jsonb_build_object('old_verified', OLD.kyc_verified, 'new_verified', NEW.kyc_verified, 'old_tier', OLD.kyc_tier, 'new_tier', NEW.kyc_tier),
      'db_trigger'
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_log_profiles_sensitive ON public.profiles;
CREATE TRIGGER trg_log_profiles_sensitive
  AFTER UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public._trg_log_profiles_sensitive();

CREATE OR REPLACE FUNCTION public._trg_log_pricing_rules()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_row record := COALESCE(NEW, OLD);
BEGIN
  PERFORM public._write_activity_log(
    auth.uid(), NULL, 'pricing',
    'pricing_rule_' || lower(TG_OP), 'warning',
    format('Pricing rule %s: %s / %s / %s (%s)', lower(TG_OP), v_row.service_type, v_row.service_id, v_row.package_code, v_row.provider_code),
    'pricing_rule', v_row.id::text,
    CASE WHEN TG_OP = 'DELETE'
      THEN jsonb_build_object('markup_type', OLD.markup_type, 'markup_value', OLD.markup_value, 'cashback_amount', OLD.cashback_amount)
      ELSE jsonb_build_object('markup_type', NEW.markup_type, 'markup_value', NEW.markup_value, 'cashback_type', NEW.cashback_type, 'cashback_amount', NEW.cashback_amount, 'is_active', NEW.is_active)
    END,
    'db_trigger'
  );
  RETURN COALESCE(NEW, OLD);
END;
$$;

DROP TRIGGER IF EXISTS trg_log_pricing_rules ON public.package_pricing_rules;
CREATE TRIGGER trg_log_pricing_rules
  AFTER INSERT OR UPDATE OR DELETE ON public.package_pricing_rules
  FOR EACH ROW EXECUTE FUNCTION public._trg_log_pricing_rules();

CREATE OR REPLACE FUNCTION public._trg_log_provider_configs()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  PERFORM public._write_activity_log(
    auth.uid(), NULL, 'admin',
    'provider_config_updated', 'warning',
    format('Provider %s updated (active=%s, primary=%s, env=%s)', NEW.id, NEW.is_active, NEW.is_primary, NEW.environment),
    'provider', NEW.id,
    jsonb_build_object(
      'is_active', NEW.is_active,
      'is_primary', NEW.is_primary,
      'environment', NEW.environment,
      'cashback_pct', NEW.cashback_lensepoints_pct,
      'margin_pct', NEW.admin_profit_margin_pct
    ),
    'db_trigger'
  );
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_log_provider_configs ON public.provider_configs;
CREATE TRIGGER trg_log_provider_configs
  AFTER UPDATE ON public.provider_configs
  FOR EACH ROW EXECUTE FUNCTION public._trg_log_provider_configs();

CREATE OR REPLACE FUNCTION public._trg_log_fees_config()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  PERFORM public._write_activity_log(
    auth.uid(), NULL, 'pricing',
    'fees_config_updated', 'warning',
    format('Fees config updated (elec=₦%s, cable=₦%s, p2p=₦%s %s, unlock=%s%%)', NEW.electricity_fee, NEW.cable_fee, NEW.p2p_transfer_fee_value, NEW.p2p_transfer_fee_mode, NEW.budget_unlock_fee_pct),
    'fees_config', NEW.id,
    jsonb_build_object(
      'electricity_fee', NEW.electricity_fee,
      'cable_fee', NEW.cable_fee,
      'p2p_mode', NEW.p2p_transfer_fee_mode,
      'p2p_value', NEW.p2p_transfer_fee_value,
      'budget_unlock_fee_pct', NEW.budget_unlock_fee_pct,
      'points_rate', NEW.points_rate
    ),
    'db_trigger'
  );
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_log_fees_config ON public.fees_config;
CREATE TRIGGER trg_log_fees_config
  AFTER UPDATE ON public.fees_config
  FOR EACH ROW EXECUTE FUNCTION public._trg_log_fees_config();

CREATE OR REPLACE FUNCTION public._trg_log_risk_events()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  PERFORM public._write_activity_log(
    NEW.profile_id, NULL, 'security',
    'risk_' || lower(NEW.rule_code),
    CASE lower(NEW.severity)
      WHEN 'critical' THEN 'critical'
      WHEN 'high' THEN 'error'
      WHEN 'medium' THEN 'warning'
      ELSE 'info'
    END,
    format('Risk alert [%s]: %s → %s', upper(NEW.severity), NEW.rule_code, NEW.decision),
    'risk_event', NEW.id::text,
    COALESCE(NEW.details, '{}'::jsonb) || jsonb_build_object('decision', NEW.decision, 'profile_id', NEW.profile_id),
    'db_trigger'
  );
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_log_risk_events ON public.risk_events;
CREATE TRIGGER trg_log_risk_events
  AFTER INSERT ON public.risk_events
  FOR EACH ROW EXECUTE FUNCTION public._trg_log_risk_events();

-- 7. Upgrade Support Tickets for Customer Care Operations
ALTER TABLE public.support_tickets
  ADD COLUMN IF NOT EXISTS assigned_to uuid NULL REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS priority text NOT NULL DEFAULT 'normal',
  ADD COLUMN IF NOT EXISTS issue_category text NOT NULL DEFAULT 'general',
  ADD COLUMN IF NOT EXISTS resolution_note text NULL,
  ADD COLUMN IF NOT EXISTS resolved_by uuid NULL REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS resolved_at timestamptz NULL,
  ADD COLUMN IF NOT EXISTS escalation_request jsonb NULL;

ALTER TABLE public.support_tickets DROP CONSTRAINT IF EXISTS support_tickets_status_check;
ALTER TABLE public.support_tickets
  ADD CONSTRAINT support_tickets_status_check
  CHECK (status IN ('escalated', 'in_progress', 'waiting_customer', 'resolved', 'closed'));

ALTER TABLE public.support_tickets DROP CONSTRAINT IF EXISTS support_tickets_priority_check;
ALTER TABLE public.support_tickets
  ADD CONSTRAINT support_tickets_priority_check
  CHECK (priority IN ('low', 'normal', 'high', 'urgent'));

CREATE INDEX IF NOT EXISTS idx_support_tickets_assigned ON public.support_tickets (assigned_to, status);

CREATE OR REPLACE FUNCTION public._trg_log_support_tickets()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    PERFORM public._write_activity_log(
      COALESCE(auth.uid(), NEW.profile_id), NULL, 'support',
      'ticket_created', 'info',
      format('Support ticket opened: %s (%s)', NEW.id, left(NEW.title, 80)),
      'ticket', NEW.id,
      jsonb_build_object('category', NEW.issue_category, 'priority', NEW.priority, 'transaction_id', NEW.transaction_id),
      'db_trigger'
    );
  ELSIF TG_OP = 'UPDATE' AND (
    OLD.status IS DISTINCT FROM NEW.status
    OR OLD.assigned_to IS DISTINCT FROM NEW.assigned_to
    OR OLD.escalation_request IS DISTINCT FROM NEW.escalation_request
  ) THEN
    PERFORM public._write_activity_log(
      auth.uid(), NULL, 'support',
      CASE
        WHEN OLD.escalation_request IS DISTINCT FROM NEW.escalation_request AND NEW.escalation_request IS NOT NULL
          THEN 'ticket_escalated_to_admin'
        WHEN OLD.status IS DISTINCT FROM NEW.status
          THEN 'ticket_' || NEW.status
        ELSE 'ticket_assigned'
      END,
      CASE
        WHEN OLD.escalation_request IS DISTINCT FROM NEW.escalation_request AND NEW.escalation_request IS NOT NULL
          THEN 'warning'
        WHEN NEW.status = 'resolved' THEN 'success'
        ELSE 'info'
      END,
      format('Ticket %s updated (status: %s → %s)', NEW.id, OLD.status, NEW.status),
      'ticket', NEW.id,
      jsonb_build_object(
        'old_status', OLD.status,
        'new_status', NEW.status,
        'assigned_to', NEW.assigned_to,
        'priority', NEW.priority,
        'issue_category', NEW.issue_category,
        'has_escalation', NEW.escalation_request IS NOT NULL
      ),
      'db_trigger'
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_log_support_tickets ON public.support_tickets;
CREATE TRIGGER trg_log_support_tickets
  AFTER INSERT OR UPDATE ON public.support_tickets
  FOR EACH ROW EXECUTE FUNCTION public._trg_log_support_tickets();

-- 8. Allow Support agents read-only inspection of budgets & bulk schedules
DROP POLICY IF EXISTS "Staff can view all budgets" ON public.budgets;
CREATE POLICY "Staff can view all budgets"
  ON public.budgets
  FOR SELECT
  TO authenticated
  USING (
    public.is_admin((SELECT auth.uid()))
    OR public.is_accountant((SELECT auth.uid()))
    OR public.is_support((SELECT auth.uid()))
  );

DROP POLICY IF EXISTS "Staff can view all scheduled bulk subscriptions" ON public.scheduled_bulk_subscriptions;
CREATE POLICY "Staff can view all scheduled bulk subscriptions"
  ON public.scheduled_bulk_subscriptions
  FOR SELECT
  TO authenticated
  USING (
    public.is_admin((SELECT auth.uid()))
    OR public.is_accountant((SELECT auth.uid()))
    OR public.is_support((SELECT auth.uid()))
  );

-- 9. Audited Customer Care Operational RPCs (is_support required)
CREATE OR REPLACE FUNCTION public.support_claim_ticket(p_ticket_id text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF NOT public.is_support(v_uid) THEN
    RAISE EXCEPTION 'Unauthorized: Customer Care access required.';
  END IF;

  UPDATE public.support_tickets
  SET assigned_to = v_uid,
      status = CASE WHEN status = 'escalated' THEN 'in_progress' ELSE status END,
      admin_unread = false,
      updated_at = now()
  WHERE id = p_ticket_id;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Ticket not found.');
  END IF;

  RETURN jsonb_build_object('success', true, 'assigned_to', v_uid);
END;
$$;

CREATE OR REPLACE FUNCTION public.support_update_ticket(
  p_ticket_id text,
  p_status text DEFAULT NULL,
  p_priority text DEFAULT NULL,
  p_issue_category text DEFAULT NULL,
  p_resolution_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_ticket record;
BEGIN
  IF NOT public.is_support(v_uid) THEN
    RAISE EXCEPTION 'Unauthorized: Customer Care access required.';
  END IF;

  SELECT * INTO v_ticket FROM public.support_tickets WHERE id = p_ticket_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Ticket not found.');
  END IF;

  UPDATE public.support_tickets
  SET status = COALESCE(NULLIF(p_status, ''), status),
      priority = COALESCE(NULLIF(p_priority, ''), priority),
      issue_category = COALESCE(NULLIF(p_issue_category, ''), issue_category),
      resolution_note = COALESCE(NULLIF(trim(COALESCE(p_resolution_note, '')), ''), resolution_note),
      assigned_to = COALESCE(assigned_to, v_uid),
      resolved_by = CASE WHEN p_status IN ('resolved', 'closed') THEN v_uid ELSE resolved_by END,
      resolved_at = CASE WHEN p_status IN ('resolved', 'closed') THEN now() ELSE resolved_at END,
      admin_unread = false,
      user_unread = CASE WHEN p_status IN ('resolved', 'waiting_customer') THEN true ELSE user_unread END,
      updated_at = now()
  WHERE id = p_ticket_id;

  IF p_status = 'resolved' THEN
    INSERT INTO public.notifications (profile_id, title, body, category, is_read)
    VALUES (
      v_ticket.profile_id,
      'Support Ticket Resolved (' || p_ticket_id || ')',
      COALESCE(NULLIF(trim(COALESCE(p_resolution_note, '')), ''), 'Your support request has been resolved by PayLenze Customer Care.'),
      'support',
      false
    );
  END IF;

  RETURN jsonb_build_object('success', true);
END;
$$;

CREATE OR REPLACE FUNCTION public.support_unlock_pin(p_profile_id uuid, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_name text;
BEGIN
  IF NOT public.is_support(v_uid) THEN
    RAISE EXCEPTION 'Unauthorized: Customer Care access required.';
  END IF;

  UPDATE public.profiles
  SET pin_failed_attempts = 0,
      pin_locked_until = NULL,
      updated_at = now()
  WHERE id = p_profile_id
  RETURNING COALESCE(full_name, phone, 'Customer') INTO v_name;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Customer not found.');
  END IF;

  PERFORM public._write_activity_log(
    v_uid, NULL, 'support',
    'support_pin_unlocked', 'success',
    format('Customer Care unlocked transaction PIN lockout for %s', v_name),
    'profile', p_profile_id::text,
    jsonb_build_object('reason', left(COALESCE(p_reason, 'Customer verified identity'), 300)),
    'rpc'
  );

  INSERT INTO public.notifications (profile_id, title, body, category, is_read)
  VALUES (
    p_profile_id,
    'Transaction PIN Lock Cleared',
    'Your transaction PIN lockout has been lifted by PayLenze Customer Care. You can now retry securely.',
    'security',
    false
  );

  RETURN jsonb_build_object('success', true);
END;
$$;

CREATE OR REPLACE FUNCTION public.support_flag_account_review(p_profile_id uuid, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_status text;
  v_name text;
BEGIN
  IF NOT public.is_support(v_uid) THEN
    RAISE EXCEPTION 'Unauthorized: Customer Care access required.';
  END IF;

  SELECT account_status, COALESCE(full_name, phone, 'Customer')
    INTO v_status, v_name
  FROM public.profiles
  WHERE id = p_profile_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Customer not found.');
  END IF;

  IF v_status = 'frozen' THEN
    RETURN jsonb_build_object('success', false, 'message', 'Account is already frozen (only Admin can modify frozen accounts).');
  END IF;

  UPDATE public.profiles
  SET account_status = 'under_review',
      freeze_reason = left(COALESCE(NULLIF(trim(p_reason), ''), 'Flagged by Customer Care'), 300),
      updated_at = now()
  WHERE id = p_profile_id;

  INSERT INTO public.risk_events (profile_id, rule_code, severity, decision, details, status)
  VALUES (
    p_profile_id,
    'SUPPORT_FLAG_REVIEW',
    'medium',
    'review',
    jsonb_build_object('flagged_by', v_uid, 'reason', left(COALESCE(p_reason, ''), 300)),
    'open'
  );

  RETURN jsonb_build_object('success', true);
END;
$$;

CREATE OR REPLACE FUNCTION public.support_send_customer_update(
  p_profile_id uuid,
  p_title text,
  p_body text,
  p_action_type text DEFAULT 'none'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF NOT public.is_support(v_uid) THEN
    RAISE EXCEPTION 'Unauthorized: Customer Care access required.';
  END IF;
  IF trim(COALESCE(p_title, '')) = '' OR trim(COALESCE(p_body, '')) = '' THEN
    RETURN jsonb_build_object('success', false, 'message', 'Title and message body are required.');
  END IF;

  INSERT INTO public.notifications (profile_id, title, body, category, is_read, action_type)
  VALUES (
    p_profile_id,
    left(trim(p_title), 120),
    left(trim(p_body), 600),
    'support',
    false,
    CASE WHEN p_action_type IN ('none','kyc','support','history','data','airtime','electricity','cable_tv','budget','bulk_sub')
         THEN p_action_type ELSE 'none' END
  );

  PERFORM public._write_activity_log(
    v_uid, NULL, 'support',
    'support_customer_notified', 'info',
    format('Customer Care sent update: %s', left(trim(p_title), 80)),
    'profile', p_profile_id::text,
    jsonb_build_object('action_type', p_action_type),
    'rpc'
  );

  RETURN jsonb_build_object('success', true);
END;
$$;

-- Maker-Checker escalation: Support requests refund / budget release, Admin executes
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
  v_req jsonb;
  v_admin record;
BEGIN
  IF NOT public.is_support(v_uid) THEN
    RAISE EXCEPTION 'Unauthorized: Customer Care access required.';
  END IF;
  IF p_action_type NOT IN ('refund_tx', 'release_budget_waive_fee', 'manual_credit_review', 'unfreeze_account') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid escalation action type.');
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
      priority = 'high',
      updated_at = now()
  WHERE id = p_ticket_id;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Ticket not found.');
  END IF;

  FOR v_admin IN SELECT id FROM public.profiles WHERE role = 'admin' LOOP
    INSERT INTO public.notifications (profile_id, title, body, category, is_read)
    VALUES (
      v_admin.id,
      'Admin Approval Needed: ' || replace(upper(p_action_type), '_', ' '),
      format('Ticket %s escalated by Customer Care. Reason: %s', p_ticket_id, left(COALESCE(p_reason, 'See ticket'), 180)),
      'system',
      false
    );
  END LOOP;

  RETURN jsonb_build_object('success', true, 'escalation_request', v_req);
END;
$$;

REVOKE ALL ON FUNCTION public.support_claim_ticket(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.support_update_ticket(text, text, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.support_unlock_pin(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.support_flag_account_review(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.support_send_customer_update(uuid, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.support_request_admin_action(text, text, uuid, uuid, numeric, text) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.support_claim_ticket(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.support_update_ticket(text, text, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.support_unlock_pin(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.support_flag_account_review(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.support_send_customer_update(uuid, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.support_request_admin_action(text, text, uuid, uuid, numeric, text) TO authenticated;
