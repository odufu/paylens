-- Align PayLenze pricing, flat convenience fees, P2P fee, early unlock penalty,
-- and per-network / per-tier (Direct vs SME) cashback rules with ClubKonnect VIP rates.
-- Funding fees (Paystack) are already deducted on deposit, so all figures below are net bill margins.

UPDATE public.fees_config
SET
  -- Real ClubKonnect VIP commission rates
  airtime_mtn_total_comm = 2.50,
  airtime_mtn_admin_share = 2.00,
  airtime_airtel_total_comm = 2.50,
  airtime_airtel_admin_share = 2.00,
  airtime_glo_total_comm = 7.50,
  airtime_glo_admin_share = 6.00,
  airtime_9mobile_total_comm = 6.50,
  airtime_9mobile_admin_share = 5.25,
  data_mtn_total_comm = 2.50,
  data_mtn_admin_share = 2.00,
  data_airtel_total_comm = 2.50,
  data_airtel_admin_share = 2.00,
  data_glo_total_comm = 3.50,
  data_glo_admin_share = 2.50,
  data_9mobile_total_comm = 6.50,
  data_9mobile_admin_share = 5.00,
  electricity_total_comm = 0.40,
  electricity_admin_share = 0.20,
  cable_total_comm = 0.90,
  cable_admin_share = 0.65,
  -- Sustainable convenience fees (competitive vs ₦100 bank/OPay charges)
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
  -- Fair early budget unlock fee (down from 20%)
  budget_unlock_fee_pct = 5.00,
  -- Default points/cashback reference rate
  points_rate = 0.0050
WHERE id = 'main';

UPDATE public.provider_configs
SET
  admin_profit_margin_pct = 0.00,
  cashback_lensepoints_pct = 0.50;

-- Reset wildcard rules to clean ClubKonnect-backed baseline
INSERT INTO public.package_pricing_rules (
  provider_code, service_type, service_id, package_code, package_name,
  markup_type, markup_value, cashback_type, cashback_amount, is_active
) VALUES
  -- Fallback wildcards (keep user-facing prices sharp)
  ('*', 'Airtime', '*', '*', 'All Airtime Packages', 'none', 0.00, 'percentage', 0.50, true),
  ('*', 'Data', '*', '*', 'All Data Packages', 'none', 0.00, 'percentage', 0.50, true),
  ('*', 'Smile', '*', '*', 'All Smile Packages (2.9% CK comm)', 'none', 0.00, 'percentage', 0.50, true),
  ('*', 'Cable TV', '*', '*', 'All Cable TV Packages (0.9% comm + ₦50 fee)', 'none', 0.00, 'percentage', 0.25, true),
  ('*', 'Electricity', '*', '*', 'All Electricity Packages (0.4% comm + ₦50 fee)', 'none', 0.00, 'percentage', 0.20, true),
  ('*', 'Betting', '*', '*', 'All Betting Top-Ups (0.04% comm + ₦50 fee)', 'none', 0.00, 'fixed', 0.00, true),
  ('*', 'WAEC', '*', '*', 'All WAEC e-PINs (0.9% comm + ₦50 fee + ₦100)', 'fixed', 100.00, 'fixed', 20.00, true),
  ('*', 'JAMB', '*', '*', 'All JAMB e-PINs (0.9% comm + ₦50 fee + ₦100)', 'fixed', 100.00, 'fixed', 25.00, true),

  -- ClubKonnect Airtime network-specific rules (0% markup; generous retention cashback funded by CK discount)
  ('clubkonnect', 'Airtime', 'mtn', '*', 'MTN Airtime (2.5% CK comm)', 'none', 0.00, 'percentage', 0.50, true),
  ('clubkonnect', 'Airtime', 'airtel', '*', 'Airtel Airtime (2.5% CK comm)', 'none', 0.00, 'percentage', 0.50, true),
  ('clubkonnect', 'Airtime', 'glo', '*', 'Glo Airtime (7.5% CK comm)', 'none', 0.00, 'percentage', 1.50, true),
  ('clubkonnect', 'Airtime', '9mobile', '*', '9mobile Airtime (6.5% CK comm)', 'none', 0.00, 'percentage', 1.25, true),

  -- ClubKonnect Direct / Awoof Data network-specific rules (0% markup; high profit + strong cashback)
  ('clubkonnect', 'Data', 'mtn', '*', 'MTN Direct/Awoof Data (2.5% CK comm)', 'none', 0.00, 'percentage', 0.50, true),
  ('clubkonnect', 'Data', 'airtel', '*', 'Airtel Direct/Awoof Data (2.5% CK comm)', 'none', 0.00, 'percentage', 0.50, true),
  ('clubkonnect', 'Data', 'glo', '*', 'Glo Direct/Awoof Data (3.5% CK comm)', 'none', 0.00, 'percentage', 1.00, true),
  ('clubkonnect', 'Data', '9mobile', '*', '9mobile Direct/Awoof Data (6.5% CK comm)', 'none', 0.00, 'percentage', 1.50, true)
ON CONFLICT (provider_code, service_type, service_id, package_code)
DO UPDATE SET
  package_name = EXCLUDED.package_name,
  markup_type = EXCLUDED.markup_type,
  markup_value = EXCLUDED.markup_value,
  cashback_type = EXCLUDED.cashback_type,
  cashback_amount = EXCLUDED.cashback_amount,
  is_active = EXCLUDED.is_active,
  updated_at = NOW();

-- Surgical per-package overrides for ALL ClubKonnect SME Data plans
-- (SME only earns 0.10% CK benefit, so +1.50% markup & 0.33% cashback yields ~1.27% net profit!)
INSERT INTO public.package_pricing_rules (
  provider_code, service_type, service_id, package_code, package_name,
  markup_type, markup_value, cashback_type, cashback_amount, is_active
)
SELECT
  'clubkonnect',
  'Data',
  lower(service_id),
  package_code,
  package_name || ' [SME]',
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
