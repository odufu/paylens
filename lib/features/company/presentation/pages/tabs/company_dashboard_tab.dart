import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/features/company/data/models/organization_model.dart';
import 'package:mspay/features/profile/presentation/pages/admin/admin_shared_widgets.dart';

class CompanyDashboardTab extends StatelessWidget {
  final OrganizationModel org;
  final double walletBalance;
  final double lockedBudgetAmount;
  final List<Map<String, dynamic>> transactions;
  final List<Map<String, dynamic>> lists;
  final int totalBeneficiaries;
  final List<Map<String, dynamic>> scheduledSubs;
  final bool isDark;
  final VoidCallback onFundWallet;
  final VoidCallback onOpenBulkSub;
  final VoidCallback onOpenBeneficiaries;
  final VoidCallback onCreateBeneficiaryList;
  final VoidCallback onOpenElectricity;
  final VoidCallback onOpenCable;
  final VoidCallback onOpenBudgets;
  final VoidCallback onOpenExpenditures;
  final void Function(Map<String, dynamic> tx) onTapTransaction;

  const CompanyDashboardTab({
    super.key,
    required this.org,
    required this.walletBalance,
    required this.lockedBudgetAmount,
    required this.transactions,
    required this.lists,
    required this.totalBeneficiaries,
    required this.scheduledSubs,
    required this.isDark,
    required this.onFundWallet,
    required this.onOpenBulkSub,
    required this.onOpenBeneficiaries,
    required this.onCreateBeneficiaryList,
    required this.onOpenElectricity,
    required this.onOpenCable,
    required this.onOpenBudgets,
    required this.onOpenExpenditures,
    required this.onTapTransaction,
  });

  String _classifyService(Map<String, dynamic> tx) {
    final text = '${tx['title'] ?? ''} ${tx['subtitle'] ?? ''}'.toLowerCase();
    if (text.contains('airtime')) return 'Airtime';
    if (text.contains('data') || text.contains('smile')) return 'Data';
    if (text.contains('electric') || text.contains('meter') || text.contains('aedc') || text.contains('ikedc') || text.contains('ekedc')) {
      return 'Electricity';
    }
    if (text.contains('dstv') || text.contains('gotv') || text.contains('startimes') || text.contains('cable')) {
      return 'Cable TV';
    }
    return 'Other Bills';
  }

  @override
  Widget build(BuildContext context) {
    final surface = isDark ? const Color(0xFF161920) : Colors.white;
    final border = isDark ? const Color(0xFF262B36) : Colors.grey.shade200;
    final titleColor = isDark ? const Color(0xFFE6EAF0) : AppColors.textDark;
    final muted = isDark ? const Color(0xFF949DAA) : AppColors.textGrey;

    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);

    final billTxsThisMonth = transactions.where((tx) {
      final cat = (tx['category'] ?? '').toString().toLowerCase();
      final status = (tx['status'] ?? '').toString().toLowerCase();
      final amt = (tx['amount'] as num?)?.toDouble() ?? 0.0;
      final dt = DateTime.tryParse(tx['created_at']?.toString() ?? '')?.toLocal();
      return cat == 'bills' && status == 'success' && amt < 0 && dt != null && !dt.isBefore(monthStart);
    }).toList();

    final monthSpend = billTxsThisMonth.fold<double>(
      0.0,
      (sum, tx) => sum + ((tx['amount'] as num?)?.abs().toDouble() ?? 0.0),
    );

    final totalAllTimeBills = transactions.where((tx) {
      return (tx['category'] ?? '').toString().toLowerCase() == 'bills' &&
          (tx['status'] ?? '').toString().toLowerCase() == 'success' &&
          ((tx['amount'] as num?)?.toDouble() ?? 0.0) < 0;
    }).fold<double>(0.0, (sum, tx) => sum + ((tx['amount'] as num?)?.abs().toDouble() ?? 0.0));

    final Map<String, double> byService = {
      'Data': 0,
      'Airtime': 0,
      'Electricity': 0,
      'Cable TV': 0,
      'Other Bills': 0,
    };
    for (final tx in billTxsThisMonth) {
      final key = _classifyService(tx);
      byService[key] = (byService[key] ?? 0) + ((tx['amount'] as num?)?.abs().toDouble() ?? 0.0);
    }

    final commsSpend = (byService['Data'] ?? 0) + (byService['Airtime'] ?? 0);
    final utilSpend = (byService['Electricity'] ?? 0) + (byService['Cable TV'] ?? 0);
    final activeSchedules = scheduledSubs.where((s) => (s['status'] ?? '').toString().toLowerCase() == 'active').toList();

    final budgetTarget = org.monthlyBudgetTarget;
    final budgetPct = budgetTarget > 0 ? (monthSpend / budgetTarget).clamp(0.0, 1.0) : 0.0;
    final overBudget = budgetTarget > 0 && monthSpend > budgetTarget;

    final recentBills = transactions
        .where((tx) => (tx['category'] ?? '').toString().toLowerCase() != 'budget')
        .take(6)
        .toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Organization Hero Strip
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF003522), AppColors.primaryForest, Color(0xFF086342)],
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: LayoutBuilder(
              builder: (_, c) {
                final narrow = c.maxWidth < 580;
                final info = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.accentLime.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: AppColors.accentLime.withValues(alpha: 0.5)),
                          ),
                          child: Text(
                            org.businessTypeLabel.toUpperCase(),
                            style: const TextStyle(color: AppColors.accentLime, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.7),
                          ),
                        ),
                        if (org.rcNumber != null && org.rcNumber!.isNotEmpty)
                          Text(
                            org.rcNumber!,
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                        if (org.locationLabel.isNotEmpty)
                          Text(
                            '• ${org.locationLabel}',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 11.5),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      org.companyName,
                      style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'All-time utility & comms spend: ${CurrencyFormatter.format(totalAllTimeBills)}  •  Team size: ${org.staffSize}',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12.2),
                    ),
                  ],
                );
                final actions = Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      onPressed: onFundWallet,
                      icon: const Icon(LucideIcons.plus, size: 16),
                      label: const Text('Fund Wallet', style: TextStyle(fontWeight: FontWeight.w900)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.accentLime,
                        foregroundColor: const Color(0xFF003522),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: onOpenBulkSub,
                      icon: const Icon(LucideIcons.layers, size: 16),
                      label: const Text('Run Bulk Sub', style: TextStyle(fontWeight: FontWeight.w700)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(color: Colors.white.withValues(alpha: 0.4)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      ),
                    ),
                  ],
                );
                if (narrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [info, const SizedBox(height: 14), actions],
                  );
                }
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [Expanded(child: info), const SizedBox(width: 16), actions],
                );
              },
            ),
          ),

          const SizedBox(height: 14),

          // 4 KPI Cards
          LayoutBuilder(
            builder: (_, c) {
              final cols = c.maxWidth >= 900 ? 4 : 2;
              final cards = [
                AdminMetricCard(
                  title: 'COMPANY WALLET',
                  value: CurrencyFormatter.format(walletBalance),
                  subtitle: '${CurrencyFormatter.format(lockedBudgetAmount)} locked in budgets',
                  icon: LucideIcons.wallet,
                  accentColor: const Color(0xFF16A34A),
                  isDark: isDark,
                ),
                AdminMetricCard(
                  title: 'THIS MONTH SPEND',
                  value: CurrencyFormatter.format(monthSpend),
                  subtitle: '${billTxsThisMonth.length} settled bill txns',
                  icon: LucideIcons.trendingUp,
                  accentColor: overBudget ? Colors.redAccent : const Color(0xFF2563EB),
                  isDark: isDark,
                ),
                AdminMetricCard(
                  title: 'BENEFICIARIES',
                  value: '$totalBeneficiaries',
                  subtitle: '${lists.length} saved list${lists.length == 1 ? '' : 's'}',
                  icon: LucideIcons.users,
                  accentColor: const Color(0xFF7C3AED),
                  isDark: isDark,
                ),
                AdminMetricCard(
                  title: 'ACTIVE SCHEDULES',
                  value: '${activeSchedules.length}',
                  subtitle: '${scheduledSubs.length} total automated',
                  icon: LucideIcons.calendarClock,
                  accentColor: const Color(0xFFD97706),
                  isDark: isDark,
                ),
              ];
              return GridView.count(
                crossAxisCount: cols,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: cols == 4 ? 2.45 : 2.15,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: cards,
              );
            },
          ),

          const SizedBox(height: 14),

          // Quick Actions Row
          Text('QUICK ACTIONS', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: muted, letterSpacing: 0.8)),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (_, c) {
              final cols = c.maxWidth >= 900 ? 6 : (c.maxWidth >= 560 ? 3 : 2);
              final items = [
                _QuickActionTile('Add List', 'CSV / paste / type', LucideIcons.listPlus, const Color(0xFF004B30), onCreateBeneficiaryList, surface, border, titleColor, muted),
                _QuickActionTile('Bulk Airtime/Data', 'Send to saved list', LucideIcons.layers, const Color(0xFF2563EB), onOpenBulkSub, surface, border, titleColor, muted),
                _QuickActionTile('Electricity', 'Meters from ₦1,000', LucideIcons.zap, const Color(0xFFD97706), onOpenElectricity, surface, border, titleColor, muted),
                _QuickActionTile('Cable TV', 'DStv, GOtv & more', LucideIcons.tv, const Color(0xFFDC2626), onOpenCable, surface, border, titleColor, muted),
                _QuickActionTile('Smart Budgets', 'Lock monthly bills', LucideIcons.piggyBank, const Color(0xFF7C3AED), onOpenBudgets, surface, border, titleColor, muted),
                _QuickActionTile('Fund Wallet', 'Paystack transfer', LucideIcons.plusCircle, const Color(0xFF16A34A), onFundWallet, surface, border, titleColor, muted),
              ];
              return GridView.count(
                crossAxisCount: cols,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: cols >= 6 ? 1.55 : 2.1,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: items,
              );
            },
          ),

          const SizedBox(height: 16),

          // Expenditure Highlights + Upcoming Schedules
          LayoutBuilder(
            builder: (_, c) {
              final wide = c.maxWidth >= 860;
              final expCard = _buildExpenditureCard(
                surface: surface,
                border: border,
                titleColor: titleColor,
                muted: muted,
                monthSpend: monthSpend,
                commsSpend: commsSpend,
                utilSpend: utilSpend,
                byService: byService,
                budgetTarget: budgetTarget,
                budgetPct: budgetPct,
                overBudget: overBudget,
              );
              final schedCard = _buildSchedulesCard(
                surface: surface,
                border: border,
                titleColor: titleColor,
                muted: muted,
                activeSchedules: activeSchedules,
              );
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: expCard),
                    const SizedBox(width: 14),
                    Expanded(flex: 2, child: schedCard),
                  ],
                );
              }
              return Column(children: [expCard, const SizedBox(height: 14), schedCard]);
            },
          ),

          const SizedBox(height: 16),

          // Recent Company Transactions
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      LucideIcons.receipt,
                      size: 17,
                      color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Recent Expenditures & Wallet Activity',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: titleColor),
                      ),
                    ),
                    TextButton(
                      onPressed: onOpenExpenditures,
                      child: const Text('View All →'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (recentBills.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Text(
                        'No transactions yet. Fund your company wallet or add a beneficiary list to get started.',
                        style: TextStyle(color: muted, fontSize: 12.5),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                else
                  ...recentBills.map((tx) {
                    final amt = (tx['amount'] as num?)?.toDouble() ?? 0.0;
                    final isCredit = amt > 0;
                    final status = (tx['status'] ?? 'pending').toString().toLowerCase();
                    final statusColor = status == 'success'
                        ? AppColors.successGreen
                        : (status == 'pending' ? Colors.orange : AppColors.errorRed);
                    final dt = DateTime.tryParse(tx['created_at']?.toString() ?? '')?.toLocal();
                    return InkWell(
                      onTap: () => onTapTransaction(tx),
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: (isCredit ? AppColors.successGreen : AppColors.primaryForest).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Icon(
                                isCredit ? LucideIcons.arrowDownLeft : LucideIcons.arrowUpRight,
                                size: 16,
                                color: isCredit ? AppColors.successGreen : (isDark ? AppColors.accentLime : AppColors.primaryForest),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tx['title']?.toString() ?? 'Transaction',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: titleColor),
                                  ),
                                  Text(
                                    '${tx['reference'] ?? ''}${dt != null ? ' • ${DateFormat('MMM dd, HH:mm').format(dt)}' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 11, color: muted),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '${isCredit ? '+' : '-'}${CurrencyFormatter.format(amt.abs())}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: isCredit ? AppColors.successGreen : titleColor,
                                  ),
                                ),
                                Text(
                                  status.toUpperCase(),
                                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: statusColor),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExpenditureCard({
    required Color surface,
    required Color border,
    required Color titleColor,
    required Color muted,
    required double monthSpend,
    required double commsSpend,
    required double utilSpend,
    required Map<String, double> byService,
    required double budgetTarget,
    required double budgetPct,
    required bool overBudget,
  }) {
    final palette = {
      'Data': const Color(0xFF2563EB),
      'Airtime': const Color(0xFF16A34A),
      'Electricity': const Color(0xFFD97706),
      'Cable TV': const Color(0xFFDC2626),
      'Other Bills': const Color(0xFF7C3AED),
    };
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.pieChart,
                size: 17,
                color: isDark ? AppColors.accentLime : AppColors.primaryForest,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Monthly Expenditure Breakdown',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: titleColor),
                ),
              ),
              Text(
                DateFormat('MMM yyyy').format(DateTime.now()),
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: muted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _miniSum('COMMUNICATION', CurrencyFormatter.format(commsSpend), 'Data & Airtime', const Color(0xFF2563EB), isDark),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _miniSum('UTILITIES', CurrencyFormatter.format(utilSpend), 'Electricity & TV', const Color(0xFFD97706), isDark),
              ),
            ],
          ),
          if (budgetTarget > 0) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Monthly Budget Target', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: muted)),
                Text(
                  '${CurrencyFormatter.format(monthSpend)} / ${CurrencyFormatter.format(budgetTarget)}',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: overBudget ? Colors.redAccent : titleColor),
                ),
              ],
            ),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: budgetPct,
                minHeight: 8,
                backgroundColor: isDark ? const Color(0xFF252B36) : Colors.grey.shade200,
                valueColor: AlwaysStoppedAnimation(overBudget ? Colors.redAccent : AppColors.primaryForest),
              ),
            ),
          ],
          const SizedBox(height: 12),
          ...byService.entries.map((e) {
            final pct = monthSpend > 0 ? (e.value / monthSpend).clamp(0.0, 1.0) : 0.0;
            final col = palette[e.key] ?? AppColors.primaryForest;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(e.key, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: titleColor)),
                      Text(
                        '${CurrencyFormatter.format(e.value)} (${(pct * 100).toStringAsFixed(0)}%)',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: LinearProgressIndicator(
                      value: pct,
                      minHeight: 6,
                      backgroundColor: isDark ? const Color(0xFF232833) : Colors.grey.shade200,
                      valueColor: AlwaysStoppedAnimation(col),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _miniSum(String label, String value, String sub, Color accent, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: accent, letterSpacing: 0.5)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: isDark ? Colors.white : AppColors.textDark)),
          Text(sub, style: TextStyle(fontSize: 10.5, color: isDark ? const Color(0xFF949DAA) : AppColors.textGrey)),
        ],
      ),
    );
  }

  Widget _buildSchedulesCard({
    required Color surface,
    required Color border,
    required Color titleColor,
    required Color muted,
    required List<Map<String, dynamic>> activeSchedules,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.calendarClock, size: 17, color: Color(0xFFD97706)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Upcoming Auto-Runs',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: titleColor),
                ),
              ),
              TextButton(
                onPressed: onOpenBeneficiaries,
                child: const Text('Lists →'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (activeSchedules.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Column(
                children: [
                  Icon(LucideIcons.calendarPlus, size: 28, color: muted.withValues(alpha: 0.6)),
                  const SizedBox(height: 8),
                  Text('No active scheduled runs yet.', style: TextStyle(color: muted, fontSize: 12.5)),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: onOpenBulkSub,
                    icon: const Icon(LucideIcons.plus, size: 14),
                    label: const Text('Schedule a Bulk Run'),
                  ),
                ],
              ),
            )
          else
            ...activeSchedules.take(5).map((s) {
              final dt = DateTime.tryParse(s['next_run_date']?.toString() ?? '')?.toLocal();
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1D222B) : const Color(0xFFF6F8F7),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s['title']?.toString() ?? 'Scheduled Sub',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: titleColor),
                          ),
                          Text(
                            '${s['service_type']} • ${(s['frequency'] ?? '').toString().toUpperCase()}${dt != null ? ' • ${DateFormat('MMM dd, HH:mm').format(dt)}' : ''}',
                            style: TextStyle(fontSize: 10.8, color: muted),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      CurrencyFormatter.format((s['unit_amount'] as num?)?.toDouble() ?? 0),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: isDark ? AppColors.accentLime : AppColors.primaryForest),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final Color surface;
  final Color border;
  final Color titleColor;
  final Color muted;

  const _QuickActionTile(
    this.title,
    this.subtitle,
    this.icon,
    this.color,
    this.onTap,
    this.surface,
    this.border,
    this.titleColor,
    this.muted,
  );

  @override
  Widget build(BuildContext context) {
    return Material(
      color: surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 17, color: color),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: titleColor),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10, color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
