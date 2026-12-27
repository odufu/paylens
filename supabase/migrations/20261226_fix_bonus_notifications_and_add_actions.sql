-- Fix notifications category CHECK constraint ('promos') & add 'betting' + 'account_upgrade' bonus actions
ALTER TABLE public.bonus_unlock_rules
  DROP CONSTRAINT IF EXISTS bonus_unlock_rules_action_type_check;

ALTER TABLE public.bonus_unlock_rules
  ADD CONSTRAINT bonus_unlock_rules_action_type_check
  CHECK (action_type = ANY (ARRAY[
    'funding'::text,
    'airtime'::text,
    'data'::text,
    'electricity'::text,
    'cable'::text,
    'betting'::text,
    'account_upgrade'::text,
    'any_bill'::text
  ]));

ALTER TABLE public.bonus_unlock_rules
  DROP CONSTRAINT IF EXISTS bonus_unlock_rules_target_amount_check;

ALTER TABLE public.bonus_unlock_rules
  ADD CONSTRAINT bonus_unlock_rules_target_amount_check
  CHECK (
    (action_type = 'account_upgrade' AND target_amount >= 0)
    OR (action_type <> 'account_upgrade' AND target_amount > 0)
  );
-- See live applied migration 'fix_bonus_notifications_and_add_actions' for full trigger & RPC SQL.
