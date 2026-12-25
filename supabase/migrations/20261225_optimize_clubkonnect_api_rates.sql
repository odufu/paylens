-- Optimize PayLenze pricing for ClubKonnect (Nellobyte Systems) Standard API Commission Rates.
-- API purchases earn higher commissions than VIP membership on Airtime (+0.5%), Direct/Awoof Data (+0.5%),
-- Cable TV/WAEC/JAMB (+0.1%), Electricity (+0.1%), Smile (+0.1%), Betting (+0.01%),
-- while SME Data earns 0.00% post-success benefit (with slightly lower API wallet debits).

UPDATE public.fees_config
SET
  -- Standard API commission rates & PayLenze net share (75:25 split across telcos)
  airtime_mtn_total_comm = 3.00,
  airtime_mtn_admin_share = 2.25,
  airtime_airtel_total_comm = 3.00,
  airtime_airtel_admin_share = 2.25,
  airtime_glo_total_comm = 8.00,
  airtime_glo_admin_share = 6.00,
  airtime_9mobile_total_comm = 7.00,
  airtime_9mobile_admin_share = 5.25,
  data_mtn_total_comm = 3.00,
  data_mtn_admin_share = 2.25,
  data_airtel_total_comm = 3.00,
  data_airtel_admin_share = 2.25,
  data_glo_total_comm = 4.00,
  data_glo_admin_share = 3.00,
  data_9mobile_total_comm = 7.00,
  data_9mobile_admin_share = 5.25,
  electricity_total_comm = 0.50,
  electricity_admin_share = 0.30,
  cable_total_comm = 1.00,
  cable_admin_share = 0.70,
  -- Competitive flat convenience fees (half of typical ₦100 bank/app fees)
  electricity_fee = 50.00,
  cable_fee = 50.00,
  -- Avoid double-charging alongside package_pricing_rules
  airtime_markup_percent = 0.00,
  airtime_markup_flat = 0.00,
  data_markup_percent = 0.00,
  data_markup_flat = 0.00,
  cable_markup_percent = 0.00,
  cable_markup_flat = 0.00,
  electricity_markup_percent = 0.00,
  electricity_markup_flat = 0.00,
  -- Internal wallet-to-wallet transfer fee (100% pure margin)
  p2p_transfer_fee_mode = 'flat',
  p2p_transfer_fee_value = 10.00,
  -- Fair early budget unlock fee
  budget_unlock_fee_pct = 5.00,
  -- Baseline cashback reference rate
  points_rate = 0.0075
WHERE id = 'main';

UPDATE public.provider_configs
SET
  admin_profit_margin_pct = 0.00,
  cashback_lensepoints_pct = 0.75;

-- Update wildcards & network-specific rules to optimal 75:25 API-rate splits
INSERT INTO public.package_pricing_rules (
  provider_code, service_type, service_id, package_code, package_name,
  markup_type, markup_value, cashback_type, cashback_amount, is_active
) VALUES
  -- Fallback wildcards
  ('*', 'Airtime', '*', '*', 'All Airtime Packages (API Rate)', 'none', 0.00, 'percentage', 0.75, true),
  ('*', 'Data', '*', '*', 'All Data Packages (API Rate)', 'none', 0.00, 'percentage', 0.75, true),
  ('*', 'Smile', '*', '*', 'All Smile Packages (3.0% API comm)', 'none', 0.00, 'percentage', 0.75, true),
  ('*', 'Cable TV', '*', '*', 'All Cable TV Packages (1.0% API comm + ₦50 fee)', 'none', 0.00, 'percentage', 0.30, true),
  ('*', 'Electricity', '*', '*', 'All Electricity Packages (0.5% API comm + ₦50 fee)', 'none', 0.00, 'percentage', 0.20, true),
  ('*', 'Betting', '*', '*', 'All Betting Top-Ups (0.05% API comm + ₦50 fee)', 'none', 0.00, 'fixed', 0.00, true),
  ('*', 'WAEC', '*', '*', 'All WAEC e-PINs (1.0% API comm + ₦50 fee + ₦100)', 'fixed', 100.00, 'fixed', 20.00, true),
  ('*', 'JAMB', '*', '*', 'All JAMB e-PINs (1.0% API comm + ₦50 fee + ₦100)', 'fixed', 100.00, 'fixed', 25.00, true),

  -- ClubKonnect Airtime network rules (0% markup; 75% biz / 25% customer cashback)
  ('clubkonnect', 'Airtime', 'mtn', '*', 'MTN Airtime (3.0% API comm)', 'none', 0.00, 'percentage', 0.75, true),
  ('clubkonnect', 'Airtime', 'airtel', '*', 'Airtel Airtime (3.0% API comm)', 'none', 0.00, 'percentage', 0.75, true),
  ('clubkonnect', 'Airtime', 'glo', '*', 'Glo Airtime (8.0% API comm)', 'none', 0.00, 'percentage', 2.00, true),
  ('clubkonnect', 'Airtime', '9mobile', '*', '9mobile Airtime (7.0% API comm)', 'none', 0.00, 'percentage', 1.75, true),

  -- ClubKonnect Direct / Awoof Data network rules (0% markup; 75% biz / 25% customer cashback)
  ('clubkonnect', 'Data', 'mtn', '*', 'MTN Direct/Awoof Data (3.0% API comm)', 'none', 0.00, 'percentage', 0.75, true),
  ('clubkonnect', 'Data', 'airtel', '*', 'Airtel Direct/Awoof Data (3.0% API comm)', 'none', 0.00, 'percentage', 0.75, true),
  ('clubkonnect', 'Data', 'glo', '*', 'Glo Direct/Awoof Data (4.0% API comm)', 'none', 0.00, 'percentage', 1.00, true),
  ('clubkonnect', 'Data', '9mobile', '*', '9mobile Direct/Awoof Data (7.0% API comm)', 'none', 0.00, 'percentage', 1.75, true)
ON CONFLICT (provider_code, service_type, service_id, package_code)
DO UPDATE SET
  package_name = EXCLUDED.package_name,
  markup_type = EXCLUDED.markup_type,
  markup_value = EXCLUDED.markup_value,
  cashback_type = EXCLUDED.cashback_type,
  cashback_amount = EXCLUDED.cashback_amount,
  is_active = EXCLUDED.is_active,
  updated_at = NOW();

-- Ensure ALL 48 ClubKonnect SME Data plans stay protected (0.00% API benefit -> +1.50% markup, 0.33% cashback = 1.17% net!)
INSERT INTO public.package_pricing_rules (
  provider_code, service_type, service_id, package_code, package_name,
  markup_type, markup_value, cashback_type, cashback_amount, is_active
)
SELECT
  'clubkonnect',
  'Data',
  lower(service_id),
  package_code,
  package_name || ' [SME - 0% API comm]',
  'percentage',
  1.50,
  'percentage',
  0.33,
  true
FROM public.provider_packages_cache
WHERE provider_code = 'clubkonnect'
  AND service_type = 'Data'
  AND package_name ILIKE '%SME%'
ON CONFLICT (provider_code, service_type, service_id, package_code)
DO UPDATE SET
  package_name = EXCLUDED.package_name,
  markup_type = EXCLUDED.markup_type,
  markup_value = EXCLUDED.markup_value,
  cashback_type = EXCLUDED.cashback_type,
  cashback_amount = EXCLUDED.cashback_amount,
  is_active = EXCLUDED.is_active,
  updated_at = NOW();
