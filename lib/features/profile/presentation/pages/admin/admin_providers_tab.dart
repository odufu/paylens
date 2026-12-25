import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/features/profile/data/models/provider_config_model.dart';
import 'admin_shared_widgets.dart';

/// Providers Tab — gateway integrations, API credentials, and incentive splits.
class AdminProvidersTab extends StatelessWidget {
  final List<ProviderConfigModel> providerConfigs;
  final bool isLoadingProviders;
  final bool isSavingProvider;
  final Map<String, Map<String, TextEditingController>> providerControllers;
  final Map<String, bool> obscureKeys;
  final Future<void> Function() onRefresh;
  final void Function(ProviderConfigModel provider, bool value) onToggleProvider;
  final void Function(ProviderConfigModel provider) onSetPrimary;
  final void Function(ProviderConfigModel provider) onSaveProvider;
  final void Function(String providerId, bool isObscured) onToggleObscure;

  const AdminProvidersTab({
    super.key,
    required this.providerConfigs,
    required this.isLoadingProviders,
    required this.isSavingProvider,
    required this.providerControllers,
    required this.obscureKeys,
    required this.onRefresh,
    required this.onToggleProvider,
    required this.onSetPrimary,
    required this.onSaveProvider,
    required this.onToggleObscure,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? const Color(0xFF949DAA) : AppColors.primaryForest;
    final emeraldAccent = isDark ? const Color(0xFF34D399) : AppColors.successGreen;
    final titleColor = isDark ? const Color(0xFFE6EAF0) : AppColors.textDark;
    final mutedColor = isDark ? const Color(0xFF949DAA) : AppColors.textGrey;

    if (providerConfigs.isEmpty) {
      return Center(child: Padding(padding: const EdgeInsets.all(48.0), child: CircularProgressIndicator(color: accent)));
    }

    final activeProvidersCount = providerConfigs.where((p) => p.isActive).length;
    final primaryVending = providerConfigs.firstWhere(
      (p) => p.category == 'vending' && p.isPrimary,
      orElse: () => providerConfigs.firstWhere((p) => p.category == 'vending', orElse: () => providerConfigs.first),
    );
    final primaryPayment = providerConfigs.firstWhere(
      (p) => p.category == 'payment' && p.isPrimary,
      orElse: () => providerConfigs.firstWhere((p) => p.category == 'payment', orElse: () => providerConfigs.first),
    );

    return RefreshIndicator(
      onRefresh: onRefresh,
      color: accent,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Third-Party Provider Gateways & Integrations',
                  style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, color: titleColor),
                ),
                Text('${providerConfigs.length} Gateways Configured', style: TextStyle(fontSize: 12, color: mutedColor, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 16),

            Row(
              children: [
                Expanded(child: AdminMetricCard(title: 'ACTIVE PROVIDERS', value: '$activeProvidersCount Active', icon: LucideIcons.power, accentColor: accent, isDark: isDark)),
                const SizedBox(width: 12),
                Expanded(child: AdminMetricCard(title: 'PRIMARY VENDING', value: primaryVending.name, icon: LucideIcons.cpu, accentColor: emeraldAccent, isDark: isDark)),
                const SizedBox(width: 12),
                Expanded(child: AdminMetricCard(title: 'PRIMARY PAYMENT', value: primaryPayment.name, icon: LucideIcons.creditCard, accentColor: isDark ? const Color(0xFFA78BFA) : Colors.purple, isDark: isDark)),
              ],
            ),
            const SizedBox(height: 20),

            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF161920) : AppColors.primaryForest.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: isDark ? const Color(0xFF262B36) : AppColors.primaryForest.withValues(alpha: 0.15)),
              ),
              child: Row(
                children: [
                  Icon(LucideIcons.layers, color: accent, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Dynamic Multi-Provider Routing Engine. Toggle ON/OFF, choose Primary, or switch Live/Sandbox for Vending (ClubKonnect REST v1, VTPass) and Payments (Paystack, Monnify, Flutterwave) — changes broadcast in real time to all apps without exposing secrets. Live API keys are enforced server-side from Supabase Edge Function Secrets.',
                      style: TextStyle(fontSize: 12, color: isDark ? const Color(0xFFC7D5CE) : AppColors.textGrey),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            if (isLoadingProviders)
              Center(child: Padding(padding: const EdgeInsets.all(48.0), child: CircularProgressIndicator(color: accent)))
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: providerConfigs.length,
                separatorBuilder: (_, __) => const SizedBox(height: 16),
                itemBuilder: (context, index) {
                  final provider = providerConfigs[index];
                  final controllers = providerControllers[provider.id];
                  final isObscured = obscureKeys[provider.id] ?? true;

                  IconData providerIcon = LucideIcons.cpu;
                  Color categoryColor = accent;

                  if (provider.id == 'vtpass') { providerIcon = LucideIcons.zap; categoryColor = isDark ? const Color(0xFFD1A054) : Colors.orange; }
                  else if (provider.id == 'paystack') { providerIcon = LucideIcons.creditCard; categoryColor = isDark ? const Color(0xFF60A5FA) : Colors.blue; }
                  else if (provider.id == 'monnify') { providerIcon = LucideIcons.building; categoryColor = isDark ? const Color(0xFF2DD4BF) : Colors.teal; }
                  else if (provider.id == 'flutterwave') { providerIcon = LucideIcons.globe; categoryColor = isDark ? const Color(0xFF93A5CF) : Colors.amber; }

                  return Container(
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF161920) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: provider.isPrimary
                            ? (isDark ? const Color(0xFF3B8C6C) : AppColors.primaryForest)
                            : (isDark ? const Color(0xFF262B36) : Colors.grey.shade200),
                        width: provider.isPrimary ? 1.5 : 1,
                      ),
                    ),
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 20,
                              backgroundColor: categoryColor.withValues(alpha: 0.14),
                              child: Icon(providerIcon, color: categoryColor, size: 20),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(children: [
                                    Text(provider.name, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: titleColor)),
                                    const SizedBox(width: 8),
                                    if (provider.isPrimary)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: AppColors.primaryForest,
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        child: const Text(
                                          'PRIMARY GATEWAY',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                  ]),
                                  const SizedBox(height: 2),
                                  Text('${provider.category.toUpperCase()} PROVIDER • VERTICALS: ${provider.serviceVerticals.join(', ').toUpperCase()}', style: TextStyle(fontSize: 10, color: mutedColor)),
                                ],
                              ),
                            ),
                            if (!provider.isPrimary)
                              OutlinedButton.icon(
                                onPressed: () => onSetPrimary(provider),
                                icon: const Icon(LucideIcons.star, size: 14),
                                label: const Text('Make Primary'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: accent,
                                  side: BorderSide(color: accent.withValues(alpha: 0.6)),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                ),
                              ),
                            const SizedBox(width: 12),
                            Switch(
                              value: provider.isActive,
                              onChanged: (val) => onToggleProvider(provider, val),
                            ),
                          ],
                        ),
                        const Divider(height: 24),

                        // Environment Selector
                        Row(
                          children: [
                            Text('Environment Mode:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: mutedColor)),
                            const SizedBox(width: 12),
                            ChoiceChip(
                              showCheckmark: false,
                              label: const Text('LIVE'),
                              selected: provider.environment == 'live',
                              onSelected: (val) {
                                if (val) onSaveProvider(provider.copyWith(environment: 'live'));
                              },
                              backgroundColor: isDark ? const Color(0xFF1C2029) : Colors.grey.shade100,
                              selectedColor: AppColors.successGreen.withValues(alpha: isDark ? 0.2 : 0.15),
                              side: BorderSide(
                                color: provider.environment == 'live'
                                    ? emeraldAccent
                                    : (isDark ? const Color(0xFF2D3340) : Colors.grey.shade300),
                              ),
                              labelStyle: TextStyle(
                                color: provider.environment == 'live' ? emeraldAccent : mutedColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                              ),
                            ),
                            const SizedBox(width: 8),
                            ChoiceChip(
                              showCheckmark: false,
                              label: const Text('SANDBOX / TEST'),
                              selected: provider.environment == 'sandbox',
                              onSelected: (val) {
                                if (val) onSaveProvider(provider.copyWith(environment: 'sandbox'));
                              },
                              backgroundColor: isDark ? const Color(0xFF1C2029) : Colors.grey.shade100,
                              selectedColor: (isDark ? const Color(0xFFD1A054) : Colors.orange).withValues(alpha: 0.18),
                              side: BorderSide(
                                color: provider.environment == 'sandbox'
                                    ? (isDark ? const Color(0xFFD1A054) : Colors.orange)
                                    : (isDark ? const Color(0xFF2D3340) : Colors.grey.shade300),
                              ),
                              labelStyle: TextStyle(
                                color: provider.environment == 'sandbox'
                                    ? (isDark ? const Color(0xFFD1A054) : Colors.orange)
                                    : mutedColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        if (controllers != null) ...[
                          Row(
                            children: [
                              Expanded(child: TextField(
                                controller: controllers['apiKey'],
                                obscureText: isObscured,
                                decoration: InputDecoration(
                                  labelText: 'API Secret / Private Key',
                                  isDense: true,
                                  border: const OutlineInputBorder(),
                                  suffixIcon: IconButton(
                                    icon: Icon(isObscured ? LucideIcons.eyeOff : LucideIcons.eye, size: 16),
                                    onPressed: () => onToggleObscure(provider.id, isObscured),
                                  ),
                                ),
                              )),
                              const SizedBox(width: 12),
                              Expanded(child: TextField(
                                controller: controllers['publicKey'],
                                decoration: InputDecoration(
                                  labelText: provider.id == 'clubkonnect' || provider.id == 'vtpass' ? 'User ID / Account Code' : 'Public Key',
                                  isDense: true,
                                  border: const OutlineInputBorder(),
                                ),
                              )),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(child: TextField(controller: controllers['baseUrl'], decoration: const InputDecoration(labelText: 'Base API Endpoint URL', isDense: true, border: OutlineInputBorder()))),
                              const SizedBox(width: 12),
                              Expanded(child: TextField(controller: controllers['webhookSecret'], decoration: const InputDecoration(labelText: 'Webhook Secret Hash (Optional)', isDense: true, border: OutlineInputBorder()))),
                            ],
                          ),
                          const Divider(height: 28),

                          Row(children: [
                            Icon(LucideIcons.percent, size: 16, color: accent),
                            const SizedBox(width: 8),
                            Text('${provider.name} Incentive Split & Profit Margin Rules', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: titleColor)),
                          ]),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(child: TextField(controller: controllers['adminMargin'], keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Admin Profit Margin (%)', hintText: '0.0', isDense: true, border: OutlineInputBorder(), suffixText: '%'))),
                              const SizedBox(width: 12),
                              Expanded(child: TextField(controller: controllers['cashbackPct'], keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'User Cashback (%)', hintText: '1.0', isDense: true, border: OutlineInputBorder(), suffixText: '%'))),
                              const SizedBox(width: 12),
                              Expanded(child: TextField(controller: controllers['referralPct'], keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Referral Bonus (%)', hintText: '0.2', isDense: true, border: OutlineInputBorder(), suffixText: '%'))),
                            ],
                          ),
                          const SizedBox(height: 12),

                          // Live breakdown preview
                          Builder(builder: (context) {
                            final adminM = double.tryParse(controllers['adminMargin']?.text ?? '') ?? provider.adminProfitMarginPct;
                            final cashP = double.tryParse(controllers['cashbackPct']?.text ?? '') ?? provider.cashbackLensePointsPct;
                            final refP = double.tryParse(controllers['referralPct']?.text ?? '') ?? provider.referralBonusPct;
                            final adminShare = 1000.0 * adminM / 100.0;
                            final userPoints = (1000.0 * cashP / 100.0).round();
                            final refShare = 1000.0 * refP / 100.0;

                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.grey.shade100,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: isDark ? Colors.white10 : Colors.grey.shade300),
                              ),
                              child: Row(children: [
                                const Icon(LucideIcons.sparkles, size: 16, color: Colors.amber),
                                const SizedBox(width: 8),
                                Expanded(child: Text(
                                  'Sample ₦1,000 Tx: Platform Reserve = ₦${adminShare.toStringAsFixed(1)} • User Cashback = ₦$userPoints • Referrer = ₦${refShare.toStringAsFixed(1)}',
                                  style: const TextStyle(fontSize: 11, color: AppColors.textGrey, fontWeight: FontWeight.w600),
                                )),
                              ]),
                            );
                          }),
                          const SizedBox(height: 16),

                          Align(
                            alignment: Alignment.centerRight,
                            child: ElevatedButton.icon(
                              onPressed: isSavingProvider ? null : () => onSaveProvider(provider),
                              icon: const Icon(LucideIcons.save, size: 16),
                              label: Text('Save ${provider.name} Credentials'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryForest,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
