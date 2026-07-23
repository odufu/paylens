import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/features/utilities/data/datasources/vtpass_service.dart';

/// Accounting Tab — financial performance, VTPass float, and settlement ledger.
class AdminAccountingTab extends StatefulWidget {
  final List<Map<String, dynamic>> systemTransactions;
  final List<Map<String, dynamic>> settlementLedgers;
  final bool isLoadingSettlements;
  final double? vtpassBalance;
  final bool isLoadingVTPassBalance;
  final void Function(double balance) onVTPassBalanceFetched;

  const AdminAccountingTab({
    super.key,
    required this.systemTransactions,
    required this.settlementLedgers,
    required this.isLoadingSettlements,
    required this.vtpassBalance,
    required this.isLoadingVTPassBalance,
    required this.onVTPassBalanceFetched,
  });

  @override
  State<AdminAccountingTab> createState() => _AdminAccountingTabState();
}

class _AdminAccountingTabState extends State<AdminAccountingTab> {
  bool _isSyncing = false;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    double totalInflow = 0;
    double totalOutflow = 0;

    for (final tx in widget.systemTransactions) {
      final amt = (tx['amount'] as num).toDouble();
      if (amt > 0) {
        totalInflow += amt;
      } else {
        totalOutflow += amt.abs();
      }
    }

    final double netLiquidity = totalInflow - totalOutflow;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.barChart, color: AppColors.primaryForest, size: 20),
              const SizedBox(width: 8),
              Text(
                'Financial Performance Monitor',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : AppColors.textDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Paystack Reserves + VTPass Float
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.primaryForest,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [BoxShadow(color: AppColors.primaryForest.withValues(alpha: 0.2), blurRadius: 8, offset: const Offset(0, 4))],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('PAYSTACK RESERVES', style: TextStyle(color: AppColors.accentLime, fontSize: 9, fontWeight: FontWeight.bold, letterSpacing: 0.5)),
                      const SizedBox(height: 6),
                      Text(CurrencyFormatter.format(netLiquidity), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
                      const SizedBox(height: 8),
                      Row(children: [
                        const Icon(LucideIcons.shieldCheck, color: AppColors.accentLime, size: 12),
                        const SizedBox(width: 4),
                        Expanded(child: Text(netLiquidity >= 0 ? 'Reserve Healthy' : 'Deficit Warning', style: const TextStyle(color: Colors.white70, fontSize: 10), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      ]),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.teal.shade900 : Colors.teal.shade50,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: isDark ? Colors.teal.shade800 : Colors.teal.shade200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('VTPASS VENDING FLOAT', style: TextStyle(color: isDark ? AppColors.accentLime : AppColors.primaryForest, fontSize: 9, fontWeight: FontWeight.bold, letterSpacing: 0.5)),
                      const SizedBox(height: 6),
                      widget.isLoadingVTPassBalance || _isSyncing
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primaryForest))
                          : Text(
                              widget.vtpassBalance != null ? CurrencyFormatter.format(widget.vtpassBalance!) : '₦0.00',
                              style: TextStyle(color: isDark ? Colors.white : AppColors.textDark, fontWeight: FontWeight.w900, fontSize: 18),
                            ),
                      const SizedBox(height: 8),
                      Row(children: [
                        Icon(LucideIcons.refreshCw, color: isDark ? AppColors.accentLime : AppColors.primaryForest, size: 12),
                        const SizedBox(width: 4),
                        Expanded(child: InkWell(
                          onTap: () async {
                            setState(() => _isSyncing = true);
                            final bal = await VtPassService.fetchBalance();
                            if (bal != null) widget.onVTPassBalanceFetched(bal);
                            if (mounted) setState(() => _isSyncing = false);
                          },
                          child: Text(
                            _isSyncing ? 'Syncing...' : 'Sync Balance',
                            style: TextStyle(
                              color: isDark ? Colors.white70 : AppColors.textDark.withValues(alpha: 0.7),
                              fontSize: 10, decoration: TextDecoration.underline,
                            ),
                          ),
                        )),
                      ]),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Inflow / Outflow
          Row(
            children: [
              Expanded(child: _buildAccountingStatCard('Platform Inflow', totalInflow, LucideIcons.trendingUp, AppColors.successGreen, isDark)),
              const SizedBox(width: 12),
              Expanded(child: _buildAccountingStatCard('Platform Outflow', totalOutflow, LucideIcons.trendingDown, AppColors.errorRed, isDark)),
            ],
          ),
          const SizedBox(height: 24),

          Text('Product Vending Breakdown', style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, color: isDark ? Colors.white : AppColors.textDark)),
          const SizedBox(height: 12),
          _buildVendingProgressRow('Funds Transfers (Send)', 0.65, totalOutflow * 0.65, Colors.blue, isDark),
          const SizedBox(height: 12),
          _buildVendingProgressRow('Utility Airtime & Data', 0.25, totalOutflow * 0.25, Colors.green, isDark),
          const SizedBox(height: 12),
          _buildVendingProgressRow('Electricity & Cable TV', 0.10, totalOutflow * 0.10, Colors.orange, isDark),

          const SizedBox(height: 24),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Settlement Reconciliation Ledger', style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, color: isDark ? Colors.white : AppColors.textDark)),
              if (widget.isLoadingSettlements)
                const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primaryForest)),
            ],
          ),
          const SizedBox(height: 12),
          if (widget.settlementLedgers.isEmpty)
            Card(
              color: isDark ? Colors.white10 : Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              child: const Padding(
                padding: EdgeInsets.all(20.0),
                child: Center(child: Text('No settlement ledger entries recorded yet.', style: TextStyle(color: AppColors.textGrey, fontSize: 13))),
              ),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: widget.settlementLedgers.length,
              itemBuilder: (context, index) {
                final ledger = widget.settlementLedgers[index];
                final tx = ledger['transactions'] ?? {};
                final status = ledger['reconciliation_status'] ?? 'pending';
                final intake = (ledger['intake_amount'] as num?)?.toDouble() ?? 0.0;
                final cost = (ledger['vtpass_cost'] as num?)?.toDouble();
                final profit = (ledger['net_profit'] as num?)?.toDouble() ?? 0.0;

                Color statusColor = Colors.orange;
                if (status == 'matched') statusColor = AppColors.successGreen;
                if (status == 'discrepancy') statusColor = AppColors.errorRed;

                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  color: isDark ? Colors.white.withValues(alpha: 0.02) : Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(child: Text(tx['title'] ?? 'Platform Transaction', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13), maxLines: 1, overflow: TextOverflow.ellipsis)),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                              child: Text(status.toUpperCase(), style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 10)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text('Ref: ${tx['reference'] ?? 'N/A'} • Provider: ${tx['provider'] ?? 'N/A'}', style: const TextStyle(color: AppColors.textGrey, fontSize: 11)),
                        const Divider(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _ledgerCell('INTAKE', CurrencyFormatter.format(intake)),
                            _ledgerCell('VTPASS COST', cost != null ? CurrencyFormatter.format(cost) : 'N/A'),
                            _ledgerCell('NET PROFIT', CurrencyFormatter.format(profit), color: profit >= 0 ? AppColors.successGreen : AppColors.errorRed),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _ledgerCell(String label, String value, {Color? color}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: AppColors.textGrey, fontSize: 9)),
        const SizedBox(height: 2),
        Text(value, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: color)),
      ],
    );
  }

  Widget _buildAccountingStatCard(String title, double amount, IconData icon, Color color, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title.toUpperCase(), style: const TextStyle(color: AppColors.textGrey, fontWeight: FontWeight.bold, fontSize: 9)),
              Icon(icon, color: color, size: 16),
            ],
          ),
          const SizedBox(height: 10),
          Text(CurrencyFormatter.format(amount), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: isDark ? Colors.white : AppColors.textDark)),
        ],
      ),
    );
  }

  Widget _buildVendingProgressRow(String label, double percentage, double amount, Color color, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withValues(alpha: 0.02) : Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              Text('${(percentage * 100).toInt()}% (${CurrencyFormatter.format(amount)})', style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 11)),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: percentage, color: color, backgroundColor: isDark ? Colors.white12 : Colors.grey.shade200, minHeight: 6),
          ),
        ],
      ),
    );
  }
}
