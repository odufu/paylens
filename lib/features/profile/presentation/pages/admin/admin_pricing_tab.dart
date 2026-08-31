import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';
import 'package:provider/provider.dart';

/// Pricing Tab — fee configuration, markup rules, and commission splits.
class AdminPricingTab extends StatefulWidget {
  final TextEditingController electricityFeeController;
  final TextEditingController cableFeeController;
  final TextEditingController transferFeeController;
  final TextEditingController pointsRateController;
  final TextEditingController airtimeMarkupPercentController;
  final TextEditingController airtimeMarkupFlatController;
  final TextEditingController dataMarkupPercentController;
  final TextEditingController dataMarkupFlatController;
  final TextEditingController cableMarkupPercentController;
  final TextEditingController cableMarkupFlatController;
  final TextEditingController electricityMarkupPercentController;
  final TextEditingController electricityMarkupFlatController;
  final TextEditingController airtimeMtnAdminController;
  final TextEditingController airtimeGloAdminController;
  final TextEditingController airtime9mobileAdminController;
  final TextEditingController airtimeAirtelAdminController;
  final TextEditingController dataMtnAdminController;
  final TextEditingController dataGloAdminController;
  final TextEditingController data9mobileAdminController;
  final TextEditingController dataAirtelAdminController;
  final TextEditingController electricityAdminController;
  final TextEditingController cableAdminController;
  final TextEditingController disbursementProviderFeeController;
  final TextEditingController disbursementBusinessFeeController;
  final TextEditingController disbursementAccountHolderFeeController;

  const AdminPricingTab({
    super.key,
    required this.electricityFeeController,
    required this.cableFeeController,
    required this.transferFeeController,
    required this.pointsRateController,
    required this.airtimeMarkupPercentController,
    required this.airtimeMarkupFlatController,
    required this.dataMarkupPercentController,
    required this.dataMarkupFlatController,
    required this.cableMarkupPercentController,
    required this.cableMarkupFlatController,
    required this.electricityMarkupPercentController,
    required this.electricityMarkupFlatController,
    required this.airtimeMtnAdminController,
    required this.airtimeGloAdminController,
    required this.airtime9mobileAdminController,
    required this.airtimeAirtelAdminController,
    required this.dataMtnAdminController,
    required this.dataGloAdminController,
    required this.data9mobileAdminController,
    required this.dataAirtelAdminController,
    required this.electricityAdminController,
    required this.cableAdminController,
    required this.disbursementProviderFeeController,
    required this.disbursementBusinessFeeController,
    required this.disbursementAccountHolderFeeController,
  });

  @override
  State<AdminPricingTab> createState() => _AdminPricingTabState();
}

class _AdminPricingTabState extends State<AdminPricingTab> {
  bool _isSavingPricing = false;
  bool _isInitialized = false;

  void _initFromProvider(WalletProvider wp) {
    if (_isInitialized) return;
    widget.electricityFeeController.text = wp.electricityFee.toStringAsFixed(2);
    widget.cableFeeController.text = wp.cableFee.toStringAsFixed(2);
    widget.transferFeeController.text = wp.transferFee.toStringAsFixed(2);
    widget.pointsRateController.text = (wp.pointsRate * 100).toStringAsFixed(1);
    widget.airtimeMarkupPercentController.text = wp.airtimeMarkupPercent.toStringAsFixed(2);
    widget.airtimeMarkupFlatController.text = wp.airtimeMarkupFlat.toStringAsFixed(2);
    widget.dataMarkupPercentController.text = wp.dataMarkupPercent.toStringAsFixed(2);
    widget.dataMarkupFlatController.text = wp.dataMarkupFlat.toStringAsFixed(2);
    widget.cableMarkupPercentController.text = wp.cableMarkupPercent.toStringAsFixed(2);
    widget.cableMarkupFlatController.text = wp.cableMarkupFlat.toStringAsFixed(2);
    widget.electricityMarkupPercentController.text = wp.electricityMarkupPercent.toStringAsFixed(2);
    widget.electricityMarkupFlatController.text = wp.electricityMarkupFlat.toStringAsFixed(2);
    widget.airtimeMtnAdminController.text = wp.airtimeMtnAdminShare.toStringAsFixed(2);
    widget.airtimeGloAdminController.text = wp.airtimeGloAdminShare.toStringAsFixed(2);
    widget.airtime9mobileAdminController.text = wp.airtime9mobileAdminShare.toStringAsFixed(2);
    widget.airtimeAirtelAdminController.text = wp.airtimeAirtelAdminShare.toStringAsFixed(2);
    widget.dataMtnAdminController.text = wp.dataMtnAdminShare.toStringAsFixed(2);
    widget.dataGloAdminController.text = wp.dataGloAdminShare.toStringAsFixed(2);
    widget.data9mobileAdminController.text = wp.data9mobileAdminShare.toStringAsFixed(2);
    widget.dataAirtelAdminController.text = wp.dataAirtelAdminShare.toStringAsFixed(2);
    widget.electricityAdminController.text = wp.electricityAdminShare.toStringAsFixed(4);
    widget.cableAdminController.text = wp.cableAdminShare.toStringAsFixed(2);
    widget.disbursementProviderFeeController.text = wp.disbursementProviderFee.toStringAsFixed(2);
    widget.disbursementBusinessFeeController.text = wp.disbursementBusinessFee.toStringAsFixed(2);
    widget.disbursementAccountHolderFeeController.text = wp.disbursementAccountHolderFee.toStringAsFixed(2);
    _isInitialized = true;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final walletProvider = Provider.of<WalletProvider>(context);
    _initFromProvider(walletProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.sliders, color: AppColors.primaryForest, size: 20),
              const SizedBox(width: 8),
              Text('Fee & Surcharge Configurations', style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, color: isDark ? Colors.white : AppColors.textDark)),
            ],
          ),
          const SizedBox(height: 16),

          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Platform Convenience Fees surcharges charged to users during bills vending:', style: TextStyle(color: AppColors.textGrey, fontSize: 12)),
                const SizedBox(height: 16),
                _inputField(widget.electricityFeeController, 'Electricity Vending Fee (₦)', LucideIcons.zap),
                const SizedBox(height: 16),
                _inputField(widget.cableFeeController, 'Cable TV Vending Fee (₦)', LucideIcons.tv),
                const SizedBox(height: 16),
                _inputField(widget.transferFeeController, 'Outbound Transfer Fee (₦)', LucideIcons.send),
                const SizedBox(height: 24),
                const Text('Loyalty Points Engine configuration multipliers:', style: TextStyle(color: AppColors.textGrey, fontSize: 12)),
                const SizedBox(height: 16),
                _inputField(widget.pointsRateController, 'Cashback Rate (%) - e.g. 1.0% is 1 point per ₦100 spent', LucideIcons.sparkles),
                const Divider(height: 32),

                Row(children: [
                  const Icon(LucideIcons.percent, color: AppColors.primaryForest, size: 16),
                  const SizedBox(width: 8),
                  Text('Business Addition Markups (Markup per Vending Plan)', style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold)),
                ]),
                const SizedBox(height: 8),
                const Text('Set percentages or flat Naira additions. Both can be combined (e.g. 2% + ₦50).', style: TextStyle(color: AppColors.textGrey, fontSize: 12)),
                const SizedBox(height: 16),

                _markupRow(widget.airtimeMarkupPercentController, 'Airtime Markup (%)', LucideIcons.phone,
                    widget.airtimeMarkupFlatController, 'Airtime Markup (₦)', LucideIcons.coins),
                const SizedBox(height: 16),
                _markupRow(widget.dataMarkupPercentController, 'Data Markup (%)', LucideIcons.globe,
                    widget.dataMarkupFlatController, 'Data Markup (₦)', LucideIcons.coins),
                const SizedBox(height: 16),
                _markupRow(widget.cableMarkupPercentController, 'Cable TV Markup (%)', LucideIcons.tv,
                    widget.cableMarkupFlatController, 'Cable TV Markup (₦)', LucideIcons.coins),
                const SizedBox(height: 16),
                _markupRow(widget.electricityMarkupPercentController, 'Electricity Markup (%)', LucideIcons.zap,
                    widget.electricityMarkupFlatController, 'Electricity Markup (₦)', LucideIcons.coins),
                const SizedBox(height: 24),

                const Divider(height: 32),
                Row(children: [
                  const Icon(LucideIcons.gitFork, color: AppColors.primaryForest, size: 16),
                  const SizedBox(width: 8),
                  Text('Dynamic Provider Commission Splits', style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold)),
                ]),
                const SizedBox(height: 8),
                const Text('Distribute provider-side reseller discounts between Admin profit and user reward points (User Cashback).', style: TextStyle(color: AppColors.textGrey, fontSize: 12)),
                const SizedBox(height: 16),

                Text('Airtime Commissions', style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.bold, color: AppColors.primaryForest)),
                const SizedBox(height: 12),
                _commRow('MTN Airtime', walletProvider.airtimeMtnTotalComm, widget.airtimeMtnAdminController),
                _commRow('Glo Airtime', walletProvider.airtimeGloTotalComm, widget.airtimeGloAdminController),
                _commRow('9mobile Airtime', walletProvider.airtime9mobileTotalComm, widget.airtime9mobileAdminController),
                _commRow('Airtel Airtime', walletProvider.airtimeAirtelTotalComm, widget.airtimeAirtelAdminController),

                const SizedBox(height: 16),
                Text('Data Bundle Commissions', style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.bold, color: AppColors.primaryForest)),
                const SizedBox(height: 12),
                _commRow('MTN Data', walletProvider.dataMtnTotalComm, widget.dataMtnAdminController),
                _commRow('Glo Data', walletProvider.dataGloTotalComm, widget.dataGloAdminController),
                _commRow('9mobile Data', walletProvider.data9mobileTotalComm, widget.data9mobileAdminController),
                _commRow('Airtel Data', walletProvider.dataAirtelTotalComm, widget.dataAirtelAdminController),

                const SizedBox(height: 16),
                Text('Utilities Commissions', style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.bold, color: AppColors.primaryForest)),
                const SizedBox(height: 12),
                _commRow('Electricity Vending', walletProvider.electricityTotalComm, widget.electricityAdminController),
                _commRow('Cable TV Vending', walletProvider.cableTotalComm, widget.cableAdminController),

                const Divider(height: 32),
                Row(children: [
                  const Icon(LucideIcons.send, color: AppColors.primaryForest, size: 16),
                  const SizedBox(width: 8),
                  Text('Bulk Grant & Payroll Payout Gateway & Margin Settings', style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold)),
                ]),
                const SizedBox(height: 8),
                const Text('Choose backend payment rail and review client markup fees for corporate & grant disbursements.', style: TextStyle(color: AppColors.textGrey, fontSize: 12)),
                const SizedBox(height: 16),

                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white10 : Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: isDark ? Colors.white12 : Colors.grey.shade200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '3-Tier Transaction Fee Configuration (Per Transfer)',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryForest),
                      ),
                      const SizedBox(height: 12),
                      _inputField(widget.disbursementProviderFeeController, '1. Provider Service Charge (₦) - Default ₦100', LucideIcons.server),
                      const SizedBox(height: 12),
                      _inputField(widget.disbursementBusinessFeeController, '2. Business Interest Charge (₦) - Default ₦10 (Pay Lenses Profit)', LucideIcons.trendingUp),
                      const SizedBox(height: 12),
                      _inputField(widget.disbursementAccountHolderFeeController, '3. Account Holder Charge (₦) - Default ₦10 (Host Profit)', LucideIcons.userCheck),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: AppColors.primaryForest.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Total Transaction Surcharge:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            Text(
                              'Total: ₦' + ((double.tryParse(widget.disbursementProviderFeeController.text) ?? 100.0) + (double.tryParse(widget.disbursementBusinessFeeController.text) ?? 10.0) + (double.tryParse(widget.disbursementAccountHolderFeeController.text) ?? 10.0)).toStringAsFixed(2) + ' / txn',
                              style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryForest, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _isSavingPricing ? null : () => _savePricingConfig(walletProvider, context),
                    icon: _isSavingPricing
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const Icon(LucideIcons.save, size: 16),
                    label: const Text('Update Pricing Settings'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryForest,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _inputField(TextEditingController controller, String label, IconData icon) {
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Widget _markupRow(TextEditingController c1, String l1, IconData i1, TextEditingController c2, String l2, IconData i2) {
    return Row(children: [
      Expanded(child: _inputField(c1, l1, i1)),
      const SizedBox(width: 16),
      Expanded(child: _inputField(c2, l2, i2)),
    ]);
  }

  Widget _commRow(String label, double totalComm, TextEditingController controller) {
    final double adminShare = double.tryParse(controller.text) ?? 0.0;
    final double userCashback = (totalComm - adminShare) < 0.0 ? 0.0 : totalComm - adminShare;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            Text('Provider discount: ${totalComm.toStringAsFixed(totalComm == 0.01 ? 4 : 2)}%', style: const TextStyle(color: AppColors.textGrey, fontSize: 11)),
          ])),
          const SizedBox(width: 16),
          Expanded(flex: 2, child: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Admin Share %',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
          )),
          const SizedBox(width: 16),
          Expanded(flex: 2, child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              color: userCashback > 0 ? AppColors.successGreen.withValues(alpha: 0.08) : Colors.grey.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'User: ${userCashback.toStringAsFixed(totalComm == 0.01 ? 4 : 2)}%',
              textAlign: TextAlign.center,
              style: TextStyle(color: userCashback > 0 ? AppColors.successGreen : AppColors.textGrey, fontWeight: FontWeight.bold, fontSize: 12),
            ),
          )),
        ],
      ),
    );
  }

  Future<void> _savePricingConfig(WalletProvider walletProvider, BuildContext context) async {
    setState(() => _isSavingPricing = true);
    try {
      final elect = double.tryParse(widget.electricityFeeController.text) ?? 150.0;
      final cable = double.tryParse(widget.cableFeeController.text) ?? 150.0;
      final trans = double.tryParse(widget.transferFeeController.text) ?? 25.0;
      final rate = (double.tryParse(widget.pointsRateController.text) ?? 1.0) / 100.0;

      await SupabaseService.client.from('fees_config').upsert({
        'id': 'main',
        'electricity_fee': elect,
        'cable_fee': cable,
        'transfer_fee': trans,
        'points_rate': rate,
        'airtime_markup_percent': double.tryParse(widget.airtimeMarkupPercentController.text) ?? 0.0,
        'airtime_markup_flat': double.tryParse(widget.airtimeMarkupFlatController.text) ?? 0.0,
        'data_markup_percent': double.tryParse(widget.dataMarkupPercentController.text) ?? 0.0,
        'data_markup_flat': double.tryParse(widget.dataMarkupFlatController.text) ?? 0.0,
        'cable_markup_percent': double.tryParse(widget.cableMarkupPercentController.text) ?? 0.0,
        'cable_markup_flat': double.tryParse(widget.cableMarkupFlatController.text) ?? 0.0,
        'electricity_markup_percent': double.tryParse(widget.electricityMarkupPercentController.text) ?? 0.0,
        'electricity_markup_flat': double.tryParse(widget.electricityMarkupFlatController.text) ?? 0.0,
        'airtime_mtn_admin_share': double.tryParse(widget.airtimeMtnAdminController.text) ?? 2.0,
        'airtime_glo_admin_share': double.tryParse(widget.airtimeGloAdminController.text) ?? 5.0,
        'airtime_9mobile_admin_share': double.tryParse(widget.airtime9mobileAdminController.text) ?? 4.0,
        'airtime_airtel_admin_share': double.tryParse(widget.airtimeAirtelAdminController.text) ?? 2.0,
        'data_mtn_admin_share': double.tryParse(widget.dataMtnAdminController.text) ?? 2.0,
        'data_glo_admin_share': double.tryParse(widget.dataGloAdminController.text) ?? 3.0,
        'data_9mobile_admin_share': double.tryParse(widget.data9mobileAdminController.text) ?? 4.0,
        'data_airtel_admin_share': double.tryParse(widget.dataAirtelAdminController.text) ?? 2.0,
        'electricity_admin_share': double.tryParse(widget.electricityAdminController.text) ?? 0.005,
        'cable_admin_share': double.tryParse(widget.cableAdminController.text) ?? 0.0,
        'disbursement_provider_fee': double.tryParse(widget.disbursementProviderFeeController.text) ?? 100.0,
        'disbursement_business_fee': double.tryParse(widget.disbursementBusinessFeeController.text) ?? 10.0,
        'disbursement_account_holder_fee': double.tryParse(widget.disbursementAccountHolderFeeController.text) ?? 10.0,
      });
      await walletProvider.fetchFeesConfig();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pricing configuration updated!'), backgroundColor: AppColors.successGreen),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    } finally {
      if (mounted) setState(() => _isSavingPricing = false);
    }
  }
}
