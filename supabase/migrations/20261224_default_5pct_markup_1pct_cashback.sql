-- Add cashback_type ('fixed' | 'percentage') to package_pricing_rules
-- and set platform-wide defaults to 5% interest (markup) + 1% cashback across all services.

ALTER TABLE public.package_pricing_rules
  ADD COLUMN IF NOT EXISTS cashback_type text NOT NULL DEFAULT 'fixed';

ALTER TABLE public.package_pricing_rules
  DROP CONSTRAINT IF EXISTS package_pricing_rules_cashback_type_check;
ALTER TABLE public.package_pricing_rules
  ADD CONSTRAINT package_pricing_rules_cashback_type_check
  CHECK (cashback_type = ANY (ARRAY['fixed'::text, 'percentage'::text]));

INSERT INTO public.package_pricing_rules (
  provider_code, service_type, service_id, package_code, package_name,
  markup_type, markup_value, cashback_type, cashback_amount, is_active, updated_at
)
VALUES
  ('*', 'Airtime',     '*', '*', 'All Airtime Packages',     'percentage', 5.00, 'percentage', 1.00, true, NOW()),
  ('*', 'Data',        '*', '*', 'All Data Packages',        'percentage', 5.00, 'percentage', 1.00, true, NOW()),
  ('*', 'Electricity', '*', '*', 'All Electricity Packages', 'percentage', 5.00, 'percentage', 1.00, true, NOW()),
  ('*', 'Cable TV',    '*', '*', 'All Cable TV Packages',    'percentage', 5.00, 'percentage', 1.00, true, NOW()),
  ('*', 'Betting',     '*', '*', 'All Betting Packages',     'percentage', 5.00, 'percentage', 1.00, true, NOW()),
  ('*', 'Smile',       '*', '*', 'All Smile Packages',       'percentage', 5.00, 'percentage', 1.00, true, NOW()),
  ('*', 'WAEC',        '*', '*', 'All WAEC Packages',        'percentage', 5.00, 'percentage', 1.00, true, NOW()),
  ('*', 'JAMB',        '*', '*', 'All JAMB Packages',        'percentage', 5.00, 'percentage', 1.00, true, NOW())
ON CONFLICT (provider_code, service_type, service_id, package_code)
DO UPDATE SET
  package_name    = EXCLUDED.package_name,
  markup_type     = EXCLUDED.markup_type,
  markup_value    = EXCLUDED.markup_value,
  cashback_type   = EXCLUDED.cashback_type,
  cashback_amount = EXCLUDED.cashback_amount,
  is_active       = true,
  updated_at      = NOW();
