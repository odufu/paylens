import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/features/wallet/data/models/bonus_unlock_rule_model.dart';
import 'admin_excel_table.dart';
import 'admin_shared_widgets.dart';

/// Dedicated full-screen admin view for inspecting & managing a single customer account:
/// profile details, KYC & document checks, balances, bonus vault + unlock terms,
/// role/wallet actions, total transaction volume, and recent transaction history.
class AdminUserDetailScreen extends StatefulWidget {
  final Map<String, dynamic> user;
  final List<Map<String, dynamic>> allTransactions;
  final Future<void> Function() onRefresh;
  final void Function(Map<String, dynamic> user) onViewAllTransactions;

  const AdminUserDetailScreen({
    super.key,
    required this.user,
    required this.allTransactions,
    required this.onRefresh,
    required this.onViewAllTransactions,
  });

  @override
  State<AdminUserDetailScreen> createState() => _AdminUserDetailScreenState();
}

class _AdminUserDetailScreenState extends State<AdminUserDetailScreen> {
  late Map<String, dynamic> _user;
  late String _selectedRole;
  final TextEditingController _creditCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();

  bool _isSavingRole = false;
  bool _isCrediting = false;
  bool _isLoadingData = true;
  List<BonusUnlockRuleModel> _bonusRules = [];
  List<Map<String, dynamic>> _recentTxns = [];
  double _totalSuccessVolume = 0.0;
  double _totalInterest = 0.0;
  int _totalTxCount = 0;
  int _successTxCount = 0;
  int _failedTxCount = 0;
  int _pendingTxCount = 0;
  String? _expandedRuleId;

  @override
  void initState() {
    super.initState();
    _user = Map<String, dynamic>.from(widget.user);
    _selectedRole = (_user['role'] ?? 'user').toString().toLowerCase();
    _hydrateFromParentTransactions();
    _loadFreshUserData();
  }

  @override
  void dispose() {
    _creditCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _hydrateFromParentTransactions() {
    final uid = _user['id']?.toString() ?? '';
    final list = widget.allTransactions
        .where((tx) => tx['profile_id']?.toString() == uid)
        .toList();
    _computeTxStats(list);
  }

  double _extractTxProfit(Map<String, dynamic> tx) {
    final sl = tx['settlement_ledger'];
    if (sl is List) {
      double sum = 0.0;
      for (final item in sl) {
        if (item is Map) sum += (item['net_profit'] as num?)?.toDouble() ?? 0.0;
      }
      return sum;
    }
    if (sl is Map) {
      return (sl['net_profit'] as num?)?.toDouble() ?? 0.0;
    }
    return 0.0;
  }

  void _computeTxStats(List<Map<String, dynamic>> list) {
    double vol = 0.0;
    double profit = 0.0;
    int succ = 0;
    int fail = 0;
    int pend = 0;
    for (final tx in list) {
      final st = (tx['status'] ?? '').toString().toLowerCase();
      final amt = ((tx['amount'] as num?)?.toDouble() ?? 0.0).abs();
      if (st == 'success') {
        succ++;
        vol += amt;
      } else if (st == 'failed') {
        fail++;
      } else if (st == 'pending') {
        pend++;
      }
      profit += _extractTxProfit(tx);
    }
    _recentTxns = list.take(12).toList();
    _totalTxCount = list.length;
    _successTxCount = succ;
    _failedTxCount = fail;
    _pendingTxCount = pend;
    _totalSuccessVolume = vol;
    _totalInterest = profit;
  }

  Future<void> _loadFreshUserData() async {
    final uid = _user['id']?.toString();
    if (uid == null || uid.isEmpty) {
      if (mounted) setState(() => _isLoadingData = false);
      return;
    }
    setState(() => _isLoadingData = true);
    try {
      final profileFuture = SupabaseService.client
          .from('profiles')
          .select('*')
          .eq('id', uid)
          .maybeSingle();
      final rulesFuture = SupabaseService.client
          .from('bonus_unlock_rules')
          .select('*')
          .eq('profile_id', uid)
          .order('created_at', ascending: false);
      final txFuture = SupabaseService.client
          .from('transactions')
          .select('*, settlement_ledger(net_profit)')
          .eq('profile_id', uid)
          .order('created_at', ascending: false)
          .limit(200);

      final profileRes = await profileFuture;
      final rulesRes = await rulesFuture;
      final txRes = await txFuture;

      if (!mounted) return;
      setState(() {
        if (profileRes != null) {
          _user = Map<String, dynamic>.from(profileRes);
          _selectedRole = (_user['role'] ?? 'user').toString().toLowerCase();
        }
        _bonusRules = List<Map<String, dynamic>>.from(rulesRes)
            .map(BonusUnlockRuleModel.fromJson)
            .toList();
        _computeTxStats(List<Map<String, dynamic>>.from(txRes));
      });
    } catch (e) {
      debugPrint('AdminUserDetailScreen load failed: $e');
    } finally {
      if (mounted) setState(() => _isLoadingData = false);
    }
  }

  String _formatDateTime(dynamic raw) {
    final dt = raw != null ? DateTime.tryParse(raw.toString()) : null;
    if (dt == null) return '—';
    final wat = dt.toUtc().add(const Duration(hours: 1));
    return DateFormat('d MMM yyyy, HH:mm').format(wat);
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'success':
      case 'active':
      case 'completed':
        return AppColors.successGreen;
      case 'pending':
      case 'locked':
      case 'under_review':
        return AppColors.warningOrange;
      case 'failed':
      case 'frozen':
      case 'restricted':
      case 'cancelled':
        return AppColors.errorRed;
      default:
        return Colors.blueGrey;
    }
  }

  Future<void> _updateRole() async {
    setState(() => _isSavingRole = true);
    try {
      await SupabaseService.client.rpc('update_user_role', params: {
        'target_user_id': _user['id'],
        'new_role': _selectedRole,
      });
      await widget.onRefresh();
      await _loadFreshUserData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Role updated to ${_selectedRole.toUpperCase()}.'),
          backgroundColor: AppColors.primaryForest,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update role: $e'), backgroundColor: AppColors.errorRed),
      );
    } finally {
      if (mounted) setState(() => _isSavingRole = false);
    }
  }

  Future<void> _executeWalletCredit() async {
    final amt = double.tryParse(_creditCtrl.text.trim());
    if (amt == null || amt <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid credit amount.'), backgroundColor: AppColors.errorRed),
      );
      return;
    }
    setState(() => _isCrediting = true);
    try {
      final adminId = SupabaseService.client.auth.currentUser?.id;
      if (adminId == null) throw Exception('Admin session expired.');
      final note = _noteCtrl.text.trim().isNotEmpty ? _noteCtrl.text.trim() : 'Manual admin credit';
      await SupabaseService.client.rpc('process_admin_wallet_credit', params: {
        'p_user_id': _user['id'],
        'p_amount': amt,
        'p_admin_id': adminId,
        'p_reason': note,
      });
      _creditCtrl.clear();
      _noteCtrl.clear();
      await widget.onRefresh();
      await _loadFreshUserData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Credited ${CurrencyFormatter.format(amt)} to wallet.'),
          backgroundColor: AppColors.primaryForest,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Credit failed: $e'), backgroundColor: AppColors.errorRed),
      );
    } finally {
      if (mounted) setState(() => _isCrediting = false);
    }
  }

  Future<void> _openGrantBonusDialog() async {
    final p = AdminTablePalette.of(context);
    await showAdminGrantBonusDialog(
      context,
      user: _user,
      p: p,
      onSuccess: () async {
        await widget.onRefresh();
        await _loadFreshUserData();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminTablePalette.of(context);
    final isDark = p.isDark;
    final fullName = (_user['full_name'] ?? 'PayLenze User').toString();
    final email = (_user['email'] ?? '').toString().trim();
    final phone = (_user['phone'] ?? 'N/A').toString();
    final role = (_user['role'] ?? 'user').toString().toLowerCase();
    final accountStatus = (_user['account_status'] ?? 'active').toString().toLowerCase();
    final kycVerified = _user['kyc_verified'] == true;
    final kycTier = (_user['kyc_tier'] ?? 1).toString();
    final kycName = (_user['kyc_verified_name'] ?? '').toString().trim();
    final hasBvnHash = (_user['bvn_hash'] ?? '').toString().trim().isNotEmpty;
    final phoneVerified = _user['phone_verified'] == true;
    final hasPin = (_user['transaction_pin_hash'] ?? _user['transaction_pin'] ?? '').toString().trim().isNotEmpty;
    final riskScore = (_user['risk_score'] as num?)?.toInt() ?? 0;
    final freezeReason = (_user['freeze_reason'] ?? '').toString().trim();
    final paystackBank = (_user['paystack_bank_name'] ?? 'Not Provisioned').toString();
    final paystackAcct = (_user['paystack_account_number'] ?? '—').toString();
    final paystackCode = (_user['paystack_customer_code'] ?? '—').toString();

    final walletBal = (_user['wallet_balance'] as num?)?.toDouble() ?? 0.0;
    final cashbackBal = (_user['cashback_balance'] as num?)?.toDouble() ?? 0.0;
    final bonusBal = (_user['bonus_balance'] as num?)?.toDouble() ?? 0.0;
    final lang = (_user['preferred_language'] ?? 'en').toString().toUpperCase();

    final isWide = MediaQuery.of(context).size.width >= 960;

    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF161920) : AppColors.primaryForest,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(fullName, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
            Text(
              'User Account Details • $phone',
              style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.78)),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Navigator.pop(context);
              widget.onViewAllTransactions(_user);
            },
            icon: const Icon(LucideIcons.listOrdered, size: 15, color: AppColors.accentLime),
            label: const Text('All Txns', style: TextStyle(color: AppColors.accentLime, fontWeight: FontWeight.w700, fontSize: 12.5)),
          ),
          IconButton(
            icon: const Icon(LucideIcons.refreshCw, size: 18),
            tooltip: 'Refresh user details',
            onPressed: _loadFreshUserData,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1260),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Identity banner
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.gridColor),
                  ),
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      CircleAvatar(
                        radius: 28,
                        backgroundColor: AppColors.primaryForest,
                        child: Text(
                          fullName.isNotEmpty ? fullName[0].toUpperCase() : 'U',
                          style: const TextStyle(color: AppColors.accentLime, fontWeight: FontWeight.w900, fontSize: 22),
                        ),
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 220),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(fullName, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: p.titleColor)),
                                _pill(role.toUpperCase(), role == 'admin' ? p.purpleMuted : (role == 'support' ? p.amberMuted : p.emerald)),
                                _pill(accountStatus.toUpperCase(), _statusColor(accountStatus)),
                                _pill(kycVerified ? 'TIER 2 VERIFIED' : 'TIER $kycTier', kycVerified ? AppColors.successGreen : AppColors.warningOrange),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Phone: $phone  •  Email: ${email.isEmpty ? "Not provided" : email}  •  Lang: $lang',
                              style: TextStyle(fontSize: 12.5, color: p.mutedColor),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Joined: ${_formatDateTime(_user['created_at'])}  •  User ID: ${_user['id']}',
                              style: TextStyle(fontSize: 11, color: p.mutedColor),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Top KPIs row
                LayoutBuilder(
                  builder: (context, c) {
                    final narrow = c.maxWidth < 740;
                    final cards = [
                      AdminMetricCard(title: 'WALLET BALANCE', value: CurrencyFormatter.format(walletBal), icon: LucideIcons.wallet, accentColor: p.emerald, isDark: isDark),
                      AdminMetricCard(title: 'CASHBACK BALANCE', value: CurrencyFormatter.format(cashbackBal), icon: LucideIcons.coins, accentColor: isDark ? AppColors.accentLime : AppColors.primaryForest, isDark: isDark),
                      AdminMetricCard(title: 'BONUS BALANCE', value: CurrencyFormatter.format(bonusBal), subtitle: '${_bonusRules.where((r) => r.status == 'active').length} active rule(s)', icon: LucideIcons.gift, accentColor: isDark ? AppColors.accentLime : AppColors.primaryForest, isDark: isDark),
                      AdminMetricCard(title: 'TOTAL TX VOLUME', value: CurrencyFormatter.format(_totalSuccessVolume), subtitle: '$_successTxCount success • $_failedTxCount fail • $_pendingTxCount pend', icon: LucideIcons.activity, accentColor: p.blueMuted, isDark: isDark),
                      AdminMetricCard(title: 'INTEREST EARNED', value: CurrencyFormatter.format(_totalInterest), subtitle: 'Net profit from user', icon: LucideIcons.trendingUp, accentColor: _totalInterest < 0 ? p.redMuted : p.emerald, isDark: isDark),
                    ];
                    if (narrow) {
                      return GridView.count(
                        crossAxisCount: 2,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        childAspectRatio: 2.15,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        children: cards,
                      );
                    }
                    return Row(
                      children: [
                        for (int i = 0; i < cards.length; i++) ...[
                          if (i > 0) const SizedBox(width: 10),
                          Expanded(child: cards[i]),
                        ],
                      ],
                    );
                  },
                ),
                const SizedBox(height: 14),

                // Body: 2 columns on desktop, stacked on mobile
                if (isWide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 5,
                        child: Column(
                          children: [
                            _buildVerificationCard(
                              p,
                              kycVerified: kycVerified,
                              kycTier: kycTier,
                              kycName: kycName,
                              hasBvnHash: hasBvnHash,
                              phoneVerified: phoneVerified,
                              hasEmail: email.isNotEmpty,
                              hasPin: hasPin,
                              riskScore: riskScore,
                              freezeReason: freezeReason,
                              paystackBank: paystackBank,
                              paystackAcct: paystackAcct,
                              paystackCode: paystackCode,
                            ),
                            const SizedBox(height: 14),
                            _buildRoleAndWalletCard(p),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        flex: 7,
                        child: Column(
                          children: [
                            _buildBonusCard(p, bonusBal),
                            const SizedBox(height: 14),
                            _buildRecentTransactionsCard(p),
                          ],
                        ),
                      ),
                    ],
                  )
                else ...[
                  _buildBonusCard(p, bonusBal),
                  const SizedBox(height: 14),
                  _buildVerificationCard(
                    p,
                    kycVerified: kycVerified,
                    kycTier: kycTier,
                    kycName: kycName,
                    hasBvnHash: hasBvnHash,
                    phoneVerified: phoneVerified,
                    hasEmail: email.isNotEmpty,
                    hasPin: hasPin,
                    riskScore: riskScore,
                    freezeReason: freezeReason,
                    paystackBank: paystackBank,
                    paystackAcct: paystackAcct,
                    paystackCode: paystackCode,
                  ),
                  const SizedBox(height: 14),
                  _buildRoleAndWalletCard(p),
                  const SizedBox(height: 14),
                  _buildRecentTransactionsCard(p),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVerificationCard(
    AdminTablePalette p, {
    required bool kycVerified,
    required String kycTier,
    required String kycName,
    required bool hasBvnHash,
    required bool phoneVerified,
    required bool hasEmail,
    required bool hasPin,
    required int riskScore,
    required String freezeReason,
    required String paystackBank,
    required String paystackAcct,
    required String paystackCode,
  }) {
    return _sectionCard(
      p,
      title: 'Verification Status & Document Checks',
      icon: LucideIcons.shieldCheck,
      child: Column(
        children: [
          _checkRow(p, 'BVN Identity Verification', hasBvnHash || kycVerified, kycVerified ? 'Verified (Tier $kycTier)' : (hasBvnHash ? 'Submitted' : 'Not submitted')),
          _checkRow(p, 'Verified Legal Name', kycName.isNotEmpty, kycName.isNotEmpty ? kycName : 'Pending BVN match'),
          _checkRow(p, 'Phone Number (Wallet ID)', phoneVerified, phoneVerified ? 'Verified' : 'Unverified'),
          _checkRow(p, 'Email Address', hasEmail, hasEmail ? (_user['email'] ?? '').toString() : 'Not provided'),
          _checkRow(p, 'Transaction PIN Configured', hasPin, hasPin ? 'Active' : 'Not set yet'),
          const Divider(height: 22),
          _kvRow(p, 'Paystack Bank', paystackBank),
          _kvRow(p, 'Virtual Account No.', paystackAcct),
          _kvRow(p, 'Customer Code', paystackCode),
          _kvRow(p, 'Risk Score', '$riskScore / 100'),
          if (freezeReason.isNotEmpty) _kvRow(p, 'Freeze Reason', freezeReason, valueColor: AppColors.errorRed),
        ],
      ),
    );
  }

  Widget _buildRoleAndWalletCard(AdminTablePalette p) {
    return _sectionCard(
      p,
      title: 'Access Role & Manual Wallet Credit',
      icon: LucideIcons.sliders,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            key: ValueKey('role_$_selectedRole'),
            initialValue: _selectedRole,
            dropdownColor: p.surface,
            style: TextStyle(color: p.titleColor, fontSize: 13),
            decoration: const InputDecoration(labelText: 'System Access Role', isDense: true),
            items: const [
              DropdownMenuItem(value: 'admin', child: Text('Super Admin')),
              DropdownMenuItem(value: 'accountant', child: Text('Accountant')),
              DropdownMenuItem(value: 'support', child: Text('Support Agent')),
              DropdownMenuItem(value: 'user', child: Text('Standard User')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _selectedRole = v);
            },
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            onPressed: _isSavingRole ? null : _updateRole,
            icon: _isSavingRole
                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(LucideIcons.shieldCheck, size: 15),
            label: const Text('Update Access Role'),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
          ),
          const Divider(height: 24),
          TextField(
            controller: _creditCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: TextStyle(color: p.titleColor),
            decoration: const InputDecoration(labelText: 'Manual Credit Amount (₦)', isDense: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _noteCtrl,
            style: TextStyle(color: p.titleColor),
            decoration: const InputDecoration(labelText: 'Adjustment Reason / Note', isDense: true),
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            onPressed: _isCrediting ? null : _executeWalletCredit,
            icon: _isCrediting
                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(LucideIcons.plusCircle, size: 15),
            label: const Text('Execute Wallet Credit'),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _buildBonusCard(AdminTablePalette p, double bonusBal) {
    final activeCount = _bonusRules.where((r) => r.status == 'active').length;
    final doneCount = _bonusRules.where((r) => r.isCompleted).length;

    return _sectionCard(
      p,
      title: 'Bonus Balance & Unlock Terms',
      icon: LucideIcons.gift,
      trailing: ElevatedButton.icon(
        onPressed: _openGrantBonusDialog,
        icon: const Icon(LucideIcons.plus, size: 14),
        label: const Text('Grant Bonus / Term', style: TextStyle(fontSize: 12)),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primaryForest,
          foregroundColor: AppColors.accentLime,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.primaryForest, Color(0xFF0A3D2C)],
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'LOCKED BONUS BALANCE',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white.withValues(alpha: 0.72), letterSpacing: 0.5),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        CurrencyFormatter.format(bonusBal),
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.accentLime),
                      ),
                    ],
                  ),
                ),
                Text(
                  '$activeCount Active • $doneCount Unlocked',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_isLoadingData && _bonusRules.isEmpty)
            const Padding(
              padding: EdgeInsets.all(18),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primaryForest)),
            )
          else if (_bonusRules.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'No bonus unlock rules assigned yet. Tap "Grant Bonus / Term" above to add rules.',
                style: TextStyle(fontSize: 12.5, color: p.mutedColor),
              ),
            )
          else
            ..._bonusRules.map((rule) {
              final done = rule.isCompleted;
              final cancelled = rule.status == 'cancelled';
              final isExpanded = _expandedRuleId == rule.id;
              final color = done
                  ? AppColors.successGreen
                  : (cancelled ? AppColors.errorRed : (p.isDark ? AppColors.accentLime : AppColors.primaryForest));

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: p.headerBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: done ? AppColors.successGreen.withValues(alpha: 0.5) : p.gridColor,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() => _expandedRuleId = isExpanded ? null : rule.id),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              done ? LucideIcons.checkCircle2 : (cancelled ? LucideIcons.ban : LucideIcons.target),
                              size: 16,
                              color: color,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(rule.title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: p.titleColor)),
                                  Text('${rule.typeLabel} • ${rule.actionLabel} • Unlock ${CurrencyFormatter.format(rule.unlockAmount)}',
                                      style: TextStyle(fontSize: 11, color: p.mutedColor)),
                                ],
                              ),
                            ),
                            if (!done && !cancelled)
                              TextButton(
                                onPressed: () async {
                                  await SupabaseService.client.rpc('admin_cancel_bonus_rule', params: {'p_rule_id': rule.id});
                                  await _loadFreshUserData();
                                },
                                child: const Text('Cancel', style: TextStyle(color: AppColors.errorRed, fontSize: 11)),
                              )
                            else
                              _pill(done ? 'UNLOCKED' : 'CANCELLED', color),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: done ? 1.0 : rule.progress,
                            minHeight: 7,
                            backgroundColor: p.gridColor,
                            valueColor: AlwaysStoppedAnimation<Color>(color),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              rule.actionType == 'account_upgrade'
                                  ? (done ? 'Tier 2 KYC Completed' : 'Waiting for Tier 2 BVN KYC')
                                  : '${CurrencyFormatter.format(rule.currentAmount)} / ${CurrencyFormatter.format(rule.targetAmount)}',
                              style: TextStyle(fontSize: 10.5, color: p.mutedColor),
                            ),
                            Text('${(done ? 100 : (rule.progress * 100)).round()}%',
                                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
                          ],
                        ),
                        if (isExpanded) ...[
                          const SizedBox(height: 6),
                          Text(
                            rule.explainHowToUnlock(CurrencyFormatter.format),
                            style: TextStyle(fontSize: 11, color: p.titleColor, height: 1.35),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildRecentTransactionsCard(AdminTablePalette p) {
    return _sectionCard(
      p,
      title: 'Recent Transaction History ($_totalTxCount total)',
      icon: LucideIcons.receipt,
      trailing: TextButton(
        onPressed: () {
          Navigator.pop(context);
          widget.onViewAllTransactions(_user);
        },
        child: const Text('View All →', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
      ),
      child: _recentTxns.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text('No transactions yet for this user.', style: TextStyle(color: p.mutedColor, fontSize: 12.5)),
            )
          : Column(
              children: _recentTxns.map((tx) {
                final amt = (tx['amount'] as num?)?.toDouble() ?? 0.0;
                final profit = _extractTxProfit(tx);
                final status = (tx['status'] ?? 'pending').toString().toLowerCase();
                final isCredit = amt >= 0;
                return Container(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: p.gridColor.withValues(alpha: 0.6))),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (tx['title'] ?? 'Transaction').toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: p.titleColor),
                            ),
                            Text(
                              '${_formatDateTime(tx['created_at'])} • ${tx['reference'] ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10.5, color: p.mutedColor),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${isCredit ? "+" : "-"}${CurrencyFormatter.format(amt.abs())}',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                              color: isCredit ? AppColors.successGreen : p.titleColor,
                            ),
                          ),
                          if (profit != 0.0)
                            Text(
                              'Int: ${profit > 0 ? "+" : ""}${CurrencyFormatter.format(profit)}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: profit > 0 ? AppColors.successGreen : AppColors.errorRed,
                              ),
                            ),
                          _pill(status.toUpperCase(), _statusColor(status)),
                        ],
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
    );
  }

  Widget _sectionCard(AdminTablePalette p, {required String title, required IconData icon, Widget? trailing, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.gridColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: p.isDark ? AppColors.accentLime : AppColors.primaryForest),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: p.titleColor)),
              ),
              ?trailing,
            ],
          ),
          const Divider(height: 22),
          child,
        ],
      ),
    );
  }

  Widget _checkRow(AdminTablePalette p, String label, bool ok, String note) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(ok ? LucideIcons.checkCircle2 : LucideIcons.circleAlert, size: 16, color: ok ? AppColors.successGreen : AppColors.warningOrange),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.titleColor))),
          Flexible(child: Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: ok ? AppColors.successGreen : p.mutedColor))),
        ],
      ),
    );
  }

  Widget _kvRow(AdminTablePalette p, String k, String v, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(width: 132, child: Text(k, style: TextStyle(fontSize: 11.5, color: p.mutedColor, fontWeight: FontWeight.w600))),
          Expanded(child: Text(v, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: valueColor ?? p.titleColor))),
        ],
      ),
    );
  }

  Widget _pill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(text, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: color)),
    );
  }
}
