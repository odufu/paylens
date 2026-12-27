import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'admin_excel_table.dart';

/// Compact Admin Console card for configuring PayLenze's viral Referral Program
/// (`public.referral_config`) and monitoring referral signups / commission payouts.
class AdminReferralSettingsDialog {
  static Future<void> show(BuildContext context) {
    return showDialog(
      context: context,
      builder: (_) => const _AdminReferralSettingsDialogBody(),
    );
  }
}

class _AdminReferralSettingsDialogBody extends StatefulWidget {
  const _AdminReferralSettingsDialogBody();

  @override
  State<_AdminReferralSettingsDialogBody> createState() =>
      _AdminReferralSettingsDialogBodyState();
}

class _AdminReferralSettingsDialogBodyState
    extends State<_AdminReferralSettingsDialogBody> {
  final _bonusCtrl = TextEditingController(text: '1000');
  final _pctCtrl = TextEditingController(text: '0.1');
  final _maxFundingsCtrl = TextEditingController(text: '100');
  final _minFundingCtrl = TextEditingController(text: '1000');
  final _maxCommCtrl = TextEditingController(text: '500');
  bool _isEnabled = true;
  bool _loading = true;
  bool _saving = false;
  int _totalReferrals = 0;
  int _qualifiedReferrals = 0;
  double _totalCommPaid = 0.0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _bonusCtrl.dispose();
    _pctCtrl.dispose();
    _maxFundingsCtrl.dispose();
    _minFundingCtrl.dispose();
    _maxCommCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final cfgFuture = SupabaseService.client
          .from('referral_config')
          .select('*')
          .eq('id', 'main')
          .maybeSingle();
      final refsFuture = SupabaseService.client
          .from('referrals')
          .select('status, commission_earned');

      final cfg = await cfgFuture;
      final refs = List<Map<String, dynamic>>.from(await refsFuture);

      if (!mounted) return;
      setState(() {
        if (cfg != null) {
          _isEnabled = cfg['is_enabled'] != false;
          _bonusCtrl.text = ((cfg['bonus_per_referral'] as num?)?.toDouble() ?? 1000).toStringAsFixed(0);
          _pctCtrl.text = ((cfg['funding_commission_pct'] as num?)?.toDouble() ?? 0.1).toString();
          _maxFundingsCtrl.text = ((cfg['max_rewarded_fundings'] as num?)?.toInt() ?? 100).toString();
          _minFundingCtrl.text = ((cfg['min_qualifying_funding'] as num?)?.toDouble() ?? 1000).toStringAsFixed(0);
          _maxCommCtrl.text = ((cfg['max_single_commission'] as num?)?.toDouble() ?? 500).toStringAsFixed(0);
        }
        _totalReferrals = refs.length;
        _qualifiedReferrals = refs.where((r) => r['status'] == 'qualified').length;
        _totalCommPaid = refs.fold<double>(
          0.0,
          (s, r) => s + ((r['commission_earned'] as num?)?.toDouble() ?? 0.0),
        );
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final bonus = double.tryParse(_bonusCtrl.text.trim()) ?? 0.0;
    final pct = double.tryParse(_pctCtrl.text.trim()) ?? 0.0;
    final maxF = int.tryParse(_maxFundingsCtrl.text.trim()) ?? 100;
    final minF = double.tryParse(_minFundingCtrl.text.trim()) ?? 1000.0;
    final maxC = double.tryParse(_maxCommCtrl.text.trim()) ?? 500.0;

    if (pct < 0 || pct > 5) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Funding commission % must be between 0% and 5% to protect profit margins.'),
          backgroundColor: AppColors.errorRed,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await SupabaseService.client.from('referral_config').update({
        'is_enabled': _isEnabled,
        'bonus_per_referral': bonus,
        'funding_commission_pct': pct,
        'max_rewarded_fundings': maxF,
        'min_qualifying_funding': minF,
        'max_single_commission': maxC,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', 'main');

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Referral program settings saved!'),
          backgroundColor: AppColors.primaryForest,
        ),
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save: $e'), backgroundColor: AppColors.errorRed),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminTablePalette.of(context);
    return Dialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: p.gridColor)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: _loading
              ? const SizedBox(
                  height: 180,
                  child: Center(child: CircularProgressIndicator(color: AppColors.primaryForest)),
                )
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: AppColors.primaryForest,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(LucideIcons.userPlus, color: AppColors.accentLime, size: 18),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Referral Program Settings',
                                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.titleColor)),
                                Text('Locked Bonus Vault + Cashback % on first N fundings',
                                    style: TextStyle(fontSize: 11, color: p.mutedColor)),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: Icon(LucideIcons.x, size: 18, color: p.mutedColor),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(child: _kpi(p, 'REFERRALS', '$_totalReferrals')),
                          const SizedBox(width: 8),
                          Expanded(child: _kpi(p, 'QUALIFIED', '$_qualifiedReferrals')),
                          const SizedBox(width: 8),
                          Expanded(child: _kpi(p, 'COMM. PAID', CurrencyFormatter.format(_totalCommPaid))),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('Referral Program Active', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.titleColor)),
                        subtitle: Text('When paused, new referrals won\'t earn payouts.', style: TextStyle(fontSize: 11, color: p.mutedColor)),
                        value: _isEnabled,
                        activeTrackColor: AppColors.primaryForest,
                        onChanged: (v) => setState(() => _isEnabled = v),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _bonusCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: TextStyle(color: p.titleColor),
                        decoration: const InputDecoration(
                          labelText: 'Bonus per Qualified Referral (₦ → Bonus Vault)',
                          helperText: 'Unlocks as bills (excl. betting) are paid — zero cash loss',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _pctCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              style: TextStyle(color: p.titleColor),
                              decoration: const InputDecoration(
                                labelText: 'Funding Commission (%)',
                                helperText: 'e.g. 0.1 = ₦10 per ₦10k',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _maxFundingsCtrl,
                              keyboardType: TextInputType.number,
                              style: TextStyle(color: p.titleColor),
                              decoration: const InputDecoration(
                                labelText: 'First N Fundings',
                                helperText: 'e.g. 100 deposits',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _minFundingCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              style: TextStyle(color: p.titleColor),
                              decoration: const InputDecoration(
                                labelText: 'Min Qualifying Deposit (₦)',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _maxCommCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              style: TextStyle(color: p.titleColor),
                              decoration: const InputDecoration(
                                labelText: 'Cap per Deposit (₦)',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      ElevatedButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: _saving
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(LucideIcons.check, size: 16),
                        label: const Text('Save Referral Settings'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryForest,
                          foregroundColor: AppColors.accentLime,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _kpi(AdminTablePalette p, String label, String value) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.headerBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.gridColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: p.mutedColor)),
          const SizedBox(height: 3),
          Text(value, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: p.titleColor)),
        ],
      ),
    );
  }
}
