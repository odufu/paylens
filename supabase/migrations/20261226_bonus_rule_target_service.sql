-- Add optional target_service column to bonus_unlock_rules so admins can choose
-- which in-app service screen a bonus term's CTA button opens (while keeping
-- full backward compatibility with older app builds and existing rules).

ALTER TABLE public.bonus_unlock_rules
  ADD COLUMN IF NOT EXISTS target_service text;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'bonus_unlock_rules_target_service_check'
      AND conrelid = 'public.bonus_unlock_rules'::regclass
  ) THEN
    ALTER TABLE public.bonus_unlock_rules
      ADD CONSTRAINT bonus_unlock_rules_target_service_check
      CHECK (
        target_service IS NULL
        OR target_service IN (
          'fund_wallet',
          'airtime',
          'data',
          'electricity',
          'cable',
          'betting',
          'waec',
          'jamb',
          'budget',
          'bulk_sub',
          'transfer',
          'kyc',
          'referral',
          'profile'
        )
      );
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.admin_grant_bonus(
  p_user_id uuid,
  p_bonus_amount numeric,
  p_reason text DEFAULT NULL::text,
  p_rules jsonb DEFAULT '[]'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_admin_id uuid := auth.uid();
  v_bonus numeric(15,2);
  v_rule jsonb;
  v_rule_type text;
  v_action_type text;
  v_target_service text;
  v_category text;
  v_target numeric(15,2);
  v_unlock numeric(15,2);
  v_title text;
  v_rules_created int := 0;
  v_new_bonus_bal numeric(15,2);
  v_name text;
  v_lang text;
  v_bstr text;
  v_ntitle text;
  v_nbody text;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin(v_admin_id) THEN
    RAISE EXCEPTION 'Unauthorized: Only administrators can grant bonuses.';
  END IF;
  IF p_user_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Target user ID required.');
  END IF;
  v_bonus := round(GREATEST(COALESCE(p_bonus_amount, 0), 0), 2);
  IF v_bonus <= 0 AND (p_rules IS NULL OR jsonb_typeof(p_rules) <> 'array' OR jsonb_array_length(p_rules) = 0) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Provide a bonus amount or at least one unlock rule.');
  END IF;

  SELECT bonus_balance INTO v_new_bonus_bal
  FROM public.profiles WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Target user profile not found.');
  END IF;

  IF v_bonus > 0 THEN
    UPDATE public.profiles
    SET bonus_balance = bonus_balance + v_bonus, updated_at = NOW()
    WHERE id = p_user_id
    RETURNING bonus_balance INTO v_new_bonus_bal;
  END IF;

  IF p_rules IS NOT NULL AND jsonb_typeof(p_rules) = 'array' THEN
    FOR v_rule IN SELECT * FROM jsonb_array_elements(p_rules) LOOP
      v_rule_type := lower(btrim(COALESCE(v_rule->>'rule_type', 'aggregation')));
      v_action_type := lower(btrim(COALESCE(v_rule->>'action_type', 'funding')));
      v_category := lower(btrim(COALESCE(v_rule->>'category', CASE WHEN v_action_type = 'referral' THEN 'referral' ELSE 'custom' END)));
      IF v_category NOT IN ('starter', 'first_time', 'growth', 'referral', 'custom') THEN
        v_category := 'custom';
      END IF;
      v_target := round(COALESCE((v_rule->>'target_amount')::numeric, 0), 2);
      v_unlock := round(COALESCE((v_rule->>'unlock_amount')::numeric, 0), 2);
      v_title := NULLIF(btrim(COALESCE(v_rule->>'title', '')), '');
      v_target_service := NULLIF(lower(btrim(COALESCE(v_rule->>'target_service', ''))), '');

      IF v_rule_type NOT IN ('aggregation', 'one_time') THEN
        RAISE EXCEPTION 'Invalid rule_type: %', v_rule_type;
      END IF;
      IF v_action_type NOT IN ('funding', 'airtime', 'data', 'electricity', 'cable', 'betting', 'account_upgrade', 'referral', 'any_bill') THEN
        RAISE EXCEPTION 'Invalid action_type: %', v_action_type;
      END IF;

      IF v_target_service IS NULL THEN
        v_target_service := CASE v_action_type
          WHEN 'funding' THEN 'fund_wallet'
          WHEN 'airtime' THEN 'airtime'
          WHEN 'data' THEN 'data'
          WHEN 'electricity' THEN 'electricity'
          WHEN 'cable' THEN 'cable'
          WHEN 'betting' THEN 'betting'
          WHEN 'account_upgrade' THEN 'kyc'
          WHEN 'referral' THEN 'referral'
          ELSE NULL
        END;
      ELSIF v_target_service NOT IN (
        'fund_wallet', 'airtime', 'data', 'electricity', 'cable', 'betting',
        'waec', 'jamb', 'budget', 'bulk_sub', 'transfer', 'kyc', 'referral', 'profile'
      ) THEN
        RAISE EXCEPTION 'Invalid target_service: %', v_target_service;
      END IF;

      IF v_action_type = 'account_upgrade' THEN
        v_rule_type := 'one_time';
        v_target := 1;
      ELSIF v_action_type = 'referral' THEN
        v_target := GREATEST(v_target, 1);
      ELSIF v_target <= 0 THEN
        RAISE EXCEPTION 'Rule target_amount must be greater than zero.';
      END IF;
      IF v_unlock <= 0 THEN
        RAISE EXCEPTION 'Rule unlock_amount must be greater than zero.';
      END IF;

      IF v_title IS NULL THEN
        IF v_action_type = 'account_upgrade' THEN
          v_title := 'Account Upgrade (Tier 2 KYC)';
        ELSIF v_action_type = 'referral' THEN
          v_title := 'Refer ' || v_target::int || ' Friend(s)';
        ELSE
          v_title := initcap(replace(v_action_type, '_', ' ')) ||
            CASE WHEN v_rule_type = 'one_time' THEN ' (One-Time)' ELSE ' (Cumulative)' END ||
            ' ₦' || to_char(v_target, 'FM999,999,990');
        END IF;
      END IF;

      INSERT INTO public.bonus_unlock_rules (
        profile_id, created_by, title, bonus_granted, rule_type,
        action_type, target_service, category, tier_order, target_amount, unlock_amount, notes
      )
      VALUES (
        p_user_id, v_admin_id, v_title, v_bonus, v_rule_type,
        v_action_type, v_target_service, v_category,
        CASE WHEN v_category = 'referral' THEN 200 ELSE 250 END,
        v_target, v_unlock, NULLIF(btrim(COALESCE(p_reason, '')), '')
      );
      v_rules_created := v_rules_created + 1;
    END LOOP;
  END IF;

  v_name := COALESCE(public._profile_first_name(p_user_id), 'Friend');
  v_lang := COALESCE(public._profile_lang(p_user_id), 'en');
  v_bstr := to_char(v_bonus, 'FM999,999,990.00');

  CASE v_lang
    WHEN 'ha' THEN
      v_ntitle := v_name || ', an ƙara Kuɗin Bonus!';
      v_nbody := CASE
        WHEN v_bonus > 0 AND v_rules_created > 0 THEN 'An ƙara ₦' || v_bstr || ' a Kuɗin Bonus naka tare da sharuɗɗa ' || v_rules_created || '. Taɓa Kuɗin Bonus don ganin ci gaba!'
        WHEN v_bonus > 0 THEN 'An ƙara ₦' || v_bstr || ' a Kuɗin Bonus naka.'
        ELSE 'An ƙara sabbin sharuɗɗan buɗe bonus ' || v_rules_created || ' a asusunka!'
      END;
    WHEN 'ig' THEN
      v_ntitle := v_name || ', etinyela Bonus Balance!';
      v_nbody := CASE
        WHEN v_bonus > 0 AND v_rules_created > 0 THEN 'Etinyela ₦' || v_bstr || ' na Bonus Balance gị nwere ọrụ ' || v_rules_created || '. Pịa Bonus Balance iji soro ọganihu!'
        WHEN v_bonus > 0 THEN 'Etinyela ₦' || v_bstr || ' na Bonus Balance gị.'
        ELSE 'Etinyela ọrụ ọhụrụ ' || v_rules_created || ' iji mepee bonus gị!'
      END;
    WHEN 'yo' THEN
      v_ntitle := v_name || ', a ti fi Bonus Balance sí i!';
      v_nbody := CASE
        WHEN v_bonus > 0 AND v_rules_created > 0 THEN 'A ti fi ₦' || v_bstr || ' sí Bonus Balance rẹ pẹ̀lú iṣẹ́ ' || v_rules_created || '. Tẹ Bonus Balance láti wo ìlọsíwájú!'
        WHEN v_bonus > 0 THEN 'A ti fi ₦' || v_bstr || ' sí Bonus Balance rẹ.'
        ELSE 'A ti fi iṣẹ́ tuntun ' || v_rules_created || ' kún Bonus Balance rẹ!'
      END;
    ELSE
      v_ntitle := v_name || ', Bonus Balance Added!';
      v_nbody := CASE
        WHEN v_bonus > 0 AND v_rules_created > 0 THEN '₦' || v_bstr || ' was added to your Bonus Balance with ' || v_rules_created || ' unlock task(s). Tap Bonus Balance to track progress!'
        WHEN v_bonus > 0 THEN '₦' || v_bstr || ' was added to your Bonus Balance.'
        ELSE v_rules_created || ' new bonus unlock task(s) added to your Bonus Balance!'
      END;
  END CASE;

  INSERT INTO public.notifications (profile_id, title, body, category, is_read)
  VALUES (p_user_id, v_ntitle, v_nbody, 'promos', false);

  RETURN jsonb_build_object(
    'success', true,
    'bonus_added', v_bonus,
    'new_bonus_balance', v_new_bonus_bal,
    'rules_created', v_rules_created
  );
END;
$function$;
