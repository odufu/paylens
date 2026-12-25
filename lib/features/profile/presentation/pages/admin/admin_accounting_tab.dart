import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/features/utilities/data/datasources/vtpass_service.dart';
import 'admin_date_range_picker.dart';
import 'admin_excel_table.dart';

/// Expanded Financial Accounting, Profit/Interest Intelligence & Settlement Console.
/// Includes Lagos-time (WAT) dual-calendar date-range filtering with optional Compare mode,
/// full P&L waterfall, categorized service margins, provider comparison, negative-margin
/// alerts, daily trend chart, balance-sheet reconciliation, settlement ledger & CSV export.
class AdminAccountingTab extends StatefulWidget {
  final List<Map<String, dynamic>> systemTransactions;
  final List<Map<String, dynamic>> settlementLedgers;
  final List<Map<String, dynamic>> allProfiles;
  final List<Map<String, dynamic>> activeBudgets;
  final bool isLoadingSettlements;
  final Map<String, Map<String, dynamic>> vendingBalances;
  final bool isLoadingVendingBalances;
  final void Function(Map<String, Map<String, dynamic>> balances) onVendingBalancesFetched;
  final Future<void> Function(String ledgerId, String newStatus) onUpdateReconciliation;
  final Future<void> Function() onRefresh;

  const AdminAccountingTab({
    super.key,
    required this.systemTransactions,
    required this.settlementLedgers,
    required this.allProfiles,
    required this.activeBudgets,
    required this.isLoadingSettlements,
    required this.vendingBalances,
    required this.isLoadingVendingBalances,
    required this.onVendingBalancesFetched,
    required this.onUpdateReconciliation,
    required this.onRefresh,
  });

  @override
  State<AdminAccountingTab> createState() => _AdminAccountingTabState();
}

class _CategoryPnL {
  final String category;
  int count = 0;
  double sales = 0.0;
  double providerCost = 0.0;
  double grossInterest = 0.0;
  double cashbackCost = 0.0;
  double netProfit = 0.0;

  _CategoryPnL(this.category);

  double get marginPct => sales > 0 ? (netProfit / sales) * 100.0 : 0.0;
  double get avgTicket => count > 0 ? sales / count : 0.0;
}

class _ProviderPnL {
  final String provider;
  int entries = 0;
  int matched = 0;
  int pending = 0;
  int discrepancies = 0;
  double intake = 0.0;
  double cost = 0.0;
  double feesAndCashback = 0.0;
  double netProfit = 0.0;

  _ProviderPnL(this.provider);

  double get matchedRate => entries > 0 ? (matched / entries) * 100.0 : 0.0;
}

class _DailyPoint {
  final DateTime day;
  double sales = 0.0;
  double profit = 0.0;
  _DailyPoint(this.day);
}

class _PeriodMetrics {
  final double grossDeposits;
  final double depositFees;
  final double netExpectedPaystack;
  final double completedBillSales;
  final int completedBillCount;
  final double billProviderCost;
  final double pendingBillAmount;
  final int pendingBillCount;
  final double failedAttemptsAmount;
  final int failedAttemptsCount;
  final double billMarkupInterest;
  final double p2pFees;
  final double unlockFees;
  final double adminAdjNet;
  final double cashbackAwarded;
  final double grossInterest; // billMarkup + p2pFees + unlockFees
  final double netOperatingProfit;
  final double p2pInternalVolume;
  final List<_CategoryPnL> categoryRows;
  final List<_ProviderPnL> providerRows;
  final List<Map<String, dynamic>> lossEntries;
  final List<_DailyPoint> dailySeries;
  final int matchedCount;
  final int pendingReconCount;
  final int discrepancyCount;
  final double matchedAmt;
  final double pendingReconAmt;
  final double discrepancyAmt;

  const _PeriodMetrics({
    required this.grossDeposits,
    required this.depositFees,
    required this.netExpectedPaystack,
    required this.completedBillSales,
    required this.completedBillCount,
    required this.billProviderCost,
    required this.pendingBillAmount,
    required this.pendingBillCount,
    required this.failedAttemptsAmount,
    required this.failedAttemptsCount,
    required this.billMarkupInterest,
    required this.p2pFees,
    required this.unlockFees,
    required this.adminAdjNet,
    required this.cashbackAwarded,
    required this.grossInterest,
    required this.netOperatingProfit,
    required this.p2pInternalVolume,
    required this.categoryRows,
    required this.providerRows,
    required this.lossEntries,
    required this.dailySeries,
    required this.matchedCount,
    required this.pendingReconCount,
    required this.discrepancyCount,
    required this.matchedAmt,
    required this.pendingReconAmt,
    required this.discrepancyAmt,
  });

  double get netMarginPct => completedBillSales > 0 ? (netOperatingProfit / completedBillSales) * 100.0 : 0.0;
  double get cashbackRatePct => completedBillSales > 0 ? (cashbackAwarded / completedBillSales) * 100.0 : 0.0;
}

class _AdminAccountingTabState extends State<AdminAccountingTab> with SingleTickerProviderStateMixin {
  late TabController _subTabController;
  final TextEditingController _searchController = TextEditingController();
  AdminDateRangeSelection _dateRange = AdminDateRangeSelection.forPreset('last_30');
  String _statusFilter = 'All';
  String _entryTypeFilter = 'All';
  bool _isSyncing = false;

  @override
  void initState() {
    super.initState();
    _subTabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _subTabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  String _classifyService(String? rawTitle) {
    final t = (rawTitle ?? '').toLowerCase();
    if (t.contains('airtime')) return 'Airtime';
    if (t.contains('data') || t.contains('mb ') || t.contains('gb ') || t.contains('awoof') || t.contains('sme')) {
      return 'Data';
    }
    if (t.contains('electric') || t.contains('power') || t.contains('meter') || t.contains('ikedc') || t.contains('ekedc') || t.contains('aedc') || t.contains('ibedc') || t.contains('kedco')) {
      return 'Electricity';
    }
    if (t.contains('dstv') || t.contains('gotv') || t.contains('startimes') || t.contains('showmax') || t.contains('cable') || t.contains('tv')) {
      return 'Cable TV';
    }
    if (t.contains('bet') || t.contains('sporty') || t.contains('1xbet') || t.contains('bet9ja')) {
      return 'Betting';
    }
    if (t.contains('waec') || t.contains('jamb') || t.contains('neco') || t.contains('exam')) {
      return 'Exams / e-PIN';
    }
    return 'Other Bills';
  }

  String _entryTypeLabel(String raw) {
    switch (raw.toLowerCase()) {
      case 'deposit':
        return 'DEPOSIT';
      case 'bill_sale':
        return 'BILL SALE';
      case 'p2p_fee':
        return 'P2P FEE';
      case 'budget_unlock_fee':
        return 'UNLOCK FEE';
      case 'refund_reversal':
        return 'REFUND';
      case 'cashback_award':
        return 'CASHBACK';
      case 'admin_adjustment':
        return 'ADJUSTMENT';
      default:
        return raw.toUpperCase();
    }
  }

  Color _entryTypeColor(String raw, AdminTablePalette p) {
    switch (raw.toLowerCase()) {
      case 'deposit':
        return p.blueMuted;
      case 'bill_sale':
        return p.emerald;
      case 'p2p_fee':
      case 'budget_unlock_fee':
        return p.purpleMuted;
      case 'refund_reversal':
        return p.redMuted;
      default:
        return p.amberMuted;
    }
  }

  String _formatDate(dynamic raw) {
    final dt = raw != null ? DateTime.tryParse(raw.toString()) : null;
    if (dt == null) return 'N/A';
    final wat = dt.toUtc().add(const Duration(hours: 1));
    return '${wat.year}-${wat.month.toString().padLeft(2, '0')}-${wat.day.toString().padLeft(2, '0')} '
        '${wat.hour.toString().padLeft(2, '0')}:${wat.minute.toString().padLeft(2, '0')}';
  }

  _PeriodMetrics _computePeriod(bool Function(dynamic rawTs) matcher) {
    final catMap = <String, _CategoryPnL>{};
    final provMap = <String, _ProviderPnL>{};
    final dailyMap = <String, _DailyPoint>{};
    final lossEntries = <Map<String, dynamic>>[];

    double grossDeposits = 0.0;
    double depositFees = 0.0;
    double netExpectedPaystack = 0.0;
    double completedBillSales = 0.0;
    int completedBillCount = 0;
    double billProviderCost = 0.0;
    double pendingBillAmount = 0.0;
    int pendingBillCount = 0;
    double failedAttemptsAmount = 0.0;
    int failedAttemptsCount = 0;
    double billMarkupInterest = 0.0;
    double p2pFees = 0.0;
    double unlockFees = 0.0;
    double adminAdjNet = 0.0;
    double cashbackAwarded = 0.0;
    double netOperatingProfit = 0.0;
    double p2pInternalVolume = 0.0;

    int matchedCount = 0;
    int pendingReconCount = 0;
    int discrepancyCount = 0;
    double matchedAmt = 0.0;
    double pendingReconAmt = 0.0;
    double discrepancyAmt = 0.0;

    for (final tx in widget.systemTransactions) {
      if (!matcher(tx['created_at'])) continue;
      final status = (tx['status'] ?? '').toString().toLowerCase();
      final category = (tx['category'] ?? '').toString().toLowerCase();
      final ref = (tx['reference'] ?? '').toString();
      final amt = (tx['amount'] as num?)?.toDouble() ?? 0.0;
      if (category == 'budget') continue;

      if (category == 'bills') {
        if (status == 'success') {
          completedBillSales += amt.abs();
          completedBillCount++;
        } else if (status == 'pending') {
          pendingBillAmount += amt.abs();
          pendingBillCount++;
        } else if (status == 'failed') {
          failedAttemptsAmount += amt.abs();
          failedAttemptsCount++;
        }
      } else if (category == 'wallet' && status == 'success') {
        if (ref.startsWith('ADM-ADJ-')) {
          adminAdjNet += amt;
        } else if (amt > 0 && !ref.startsWith('REFUND-')) {
          grossDeposits += amt;
        }
      } else if (category == 'transfers' && status == 'success' && ref.endsWith('-IN')) {
        p2pInternalVolume += amt.abs();
      }
    }

    for (final l in widget.settlementLedgers) {
      if (!matcher(l['created_at'])) continue;
      final tx = l['transactions'] ?? {};
      final entryType = (l['entry_type'] ?? 'bill_sale').toString().toLowerCase();
      final provName = (tx['provider'] ?? l['provider_code'] ?? 'System').toString().trim();
      final intake = (l['intake_amount'] as num?)?.toDouble() ?? 0.0;
      final cost = (l['vtpass_cost'] as num?)?.toDouble() ?? 0.0;
      final markup = (l['markup_amount'] as num?)?.toDouble() ?? 0.0;
      final cb = (l['cashback_cost'] as num?)?.toDouble() ?? 0.0;
      final gwFee = (l['gateway_fee'] as num?)?.toDouble() ?? 0.0;
      final expectedSettle = (l['expected_paystack_settlement'] as num?)?.toDouble() ?? 0.0;
      final profit = (l['net_profit'] as num?)?.toDouble() ?? 0.0;
      final recon = (l['reconciliation_status'] ?? 'pending').toString().toLowerCase();

      netOperatingProfit += profit;

      if (recon == 'matched') {
        matchedCount++;
        matchedAmt += intake;
      } else if (recon == 'discrepancy') {
        discrepancyCount++;
        discrepancyAmt += intake;
      } else {
        pendingReconCount++;
        pendingReconAmt += intake;
      }

      final pRow = provMap.putIfAbsent(provName.isEmpty ? 'System' : provName, () => _ProviderPnL(provName.isEmpty ? 'System' : provName));
      pRow.entries++;
      pRow.intake += intake;
      pRow.cost += cost;
      pRow.feesAndCashback += gwFee + cb;
      pRow.netProfit += profit;
      if (recon == 'matched') {
        pRow.matched++;
      } else if (recon == 'discrepancy') {
        pRow.discrepancies++;
      } else {
        pRow.pending++;
      }

      if (profit < 0) {
        lossEntries.add(l);
      }

      final d = AdminDateRangeSelection.toLagosDate(l['created_at']);
      if (d != null) {
        final dKey = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        final dp = dailyMap.putIfAbsent(dKey, () => _DailyPoint(d));
        if (entryType == 'bill_sale') dp.sales += intake;
        dp.profit += profit;
      }

      if (entryType == 'deposit') {
        depositFees += gwFee;
        netExpectedPaystack += expectedSettle;
      } else if (entryType == 'bill_sale') {
        final catName = _classifyService(tx['title']?.toString());
        final cRow = catMap.putIfAbsent(catName, () => _CategoryPnL(catName));
        cRow.count++;
        cRow.sales += intake;
        cRow.providerCost += cost;
        cRow.grossInterest += markup;
        cRow.cashbackCost += cb;
        cRow.netProfit += profit;

        billProviderCost += cost;
        billMarkupInterest += markup;
        cashbackAwarded += cb;
      } else if (entryType == 'p2p_fee') {
        final cRow = catMap.putIfAbsent('P2P Transfer Fees', () => _CategoryPnL('P2P Transfer Fees'));
        cRow.count++;
        cRow.sales += intake;
        cRow.grossInterest += profit;
        cRow.netProfit += profit;
        p2pFees += profit;
      } else if (entryType == 'budget_unlock_fee') {
        final cRow = catMap.putIfAbsent('Budget Unlock Fees', () => _CategoryPnL('Budget Unlock Fees'));
        cRow.count++;
        cRow.sales += intake;
        cRow.grossInterest += profit;
        cRow.netProfit += profit;
        unlockFees += profit;
      }
    }

    final categoryRows = catMap.values.toList()..sort((a, b) => b.netProfit.compareTo(a.netProfit));
    final providerRows = provMap.values.toList()..sort((a, b) => b.intake.compareTo(a.intake));
    final dailySeries = dailyMap.values.toList()..sort((a, b) => a.day.compareTo(b.day));

    return _PeriodMetrics(
      grossDeposits: grossDeposits,
      depositFees: depositFees,
      netExpectedPaystack: netExpectedPaystack,
      completedBillSales: completedBillSales,
      completedBillCount: completedBillCount,
      billProviderCost: billProviderCost,
      pendingBillAmount: pendingBillAmount,
      pendingBillCount: pendingBillCount,
      failedAttemptsAmount: failedAttemptsAmount,
      failedAttemptsCount: failedAttemptsCount,
      billMarkupInterest: billMarkupInterest,
      p2pFees: p2pFees,
      unlockFees: unlockFees,
      adminAdjNet: adminAdjNet,
      cashbackAwarded: cashbackAwarded,
      grossInterest: billMarkupInterest + p2pFees + unlockFees,
      netOperatingProfit: netOperatingProfit,
      p2pInternalVolume: p2pInternalVolume,
      categoryRows: categoryRows,
      providerRows: providerRows,
      lossEntries: lossEntries,
      dailySeries: dailySeries,
      matchedCount: matchedCount,
      pendingReconCount: pendingReconCount,
      discrepancyCount: discrepancyCount,
      matchedAmt: matchedAmt,
      pendingReconAmt: pendingReconAmt,
      discrepancyAmt: discrepancyAmt,
    );
  }

  double _pctDelta(double curr, double prev) {
    if (prev == 0) return curr == 0 ? 0.0 : 100.0;
    return ((curr - prev) / prev.abs()) * 100.0;
  }

  Widget _deltaBadge(double curr, double prev, AdminTablePalette p, {bool invertGood = false}) {
    if (!_dateRange.compare || _dateRange.isAllTime) return const SizedBox.shrink();
    final delta = _pctDelta(curr, prev);
    final up = delta >= 0;
    final good = invertGood ? !up : up;
    final c = delta == 0 ? p.mutedColor : (good ? p.emerald : p.redMuted);
    return Container(
      margin: const EdgeInsets.only(top: 3),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(5)),
      child: Text(
        '${up ? '▲' : '▼'} ${delta.abs().toStringAsFixed(1)}% vs prev',
        style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: c),
      ),
    );
  }

  Future<void> _syncAllFloats() async {
    setState(() => _isSyncing = true);
    final results = await Future.wait([
      VtPassService.fetchProviderBalance(provider: 'clubkonnect'),
      VtPassService.fetchProviderBalance(provider: 'vtpass'),
    ]);
    final next = <String, Map<String, dynamic>>{...widget.vendingBalances};
    for (final item in results) {
      if (item != null) {
        next[(item['provider'] ?? '').toString().toLowerCase()] = item;
      }
    }
    widget.onVendingBalancesFetched(next);
    if (mounted) setState(() => _isSyncing = false);
  }

  void _copyCsvReport(_PeriodMetrics period, List<Map<String, dynamic>> filteredLedger) {
    final buf = StringBuffer();
    buf.writeln('PayLenze Accounting Report (${_dateRange.displayLabel} - ${_dateRange.formattedSpan}) [Lagos Time WAT]');
    buf.writeln('Gross Interest / Revenue,${period.grossInterest.toStringAsFixed(2)}');
    buf.writeln('Cashback Awarded,${period.cashbackAwarded.toStringAsFixed(2)}');
    buf.writeln('Net Operating Profit,${period.netOperatingProfit.toStringAsFixed(2)}');
    buf.writeln('Delivered Bill Sales,${period.completedBillSales.toStringAsFixed(2)}');
    buf.writeln('Paystack Deposits (Gross),${period.grossDeposits.toStringAsFixed(2)}');
    buf.writeln('Paystack Fees Deducted,${period.depositFees.toStringAsFixed(2)}');
    buf.writeln('');
    buf.writeln('CATEGORY P&L');
    buf.writeln('Category,Txns,Sales,Provider Cost,Gross Interest,Cashback,Net Profit,Margin %');
    for (final c in period.categoryRows) {
      buf.writeln('${c.category},${c.count},${c.sales.toStringAsFixed(2)},${c.providerCost.toStringAsFixed(2)},${c.grossInterest.toStringAsFixed(2)},${c.cashbackCost.toStringAsFixed(2)},${c.netProfit.toStringAsFixed(2)},${c.marginPct.toStringAsFixed(2)}');
    }
    buf.writeln('');
    buf.writeln('SETTLEMENT LEDGER');
    buf.writeln('Type,Title,Reference,Provider,Intake,Provider Cost,Fee/Cashback,Net Profit,Status,Date (WAT)');
    for (final l in filteredLedger) {
      final tx = l['transactions'] ?? {};
      final title = (tx['title'] ?? '').toString().replaceAll(',', ' ');
      final cbFee = ((l['gateway_fee'] as num?)?.toDouble() ?? 0) + ((l['cashback_cost'] as num?)?.toDouble() ?? 0);
      buf.writeln(
        '${l['entry_type']},"$title",${tx['reference'] ?? ''},${tx['provider'] ?? l['provider_code'] ?? ''},'
        '${l['intake_amount'] ?? 0},${l['vtpass_cost'] ?? 0},${cbFee.toStringAsFixed(2)},${l['net_profit'] ?? 0},'
        '${l['reconciliation_status'] ?? 'pending'},${_formatDate(l['created_at'])}',
      );
    }
    Clipboard.setData(ClipboardData(text: buf.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Accounting CSV report copied to clipboard!'), backgroundColor: AppColors.successGreen),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminTablePalette.of(context);
    final isDark = p.isDark;

    // Live Balance-Sheet Snapshot (point-in-time liabilities & floats)
    final availableWallets = widget.allProfiles.fold<double>(
      0.0,
      (sum, u) => sum + ((u['wallet_balance'] as num?)?.toDouble() ?? 0.0),
    );
    final cashbackLiability = widget.allProfiles.fold<double>(
      0.0,
      (sum, u) => sum + ((u['cashback_balance'] as num?)?.toDouble() ?? 0.0),
    );
    final lockedBudgets = widget.activeBudgets.fold<double>(
      0.0,
      (sum, b) => sum + ((b['amount'] as num?)?.toDouble() ?? 0.0),
    );
    final totalUserLiability = availableWallets + lockedBudgets;

    // All-time treasury check (balance sheet identity MUST use all-time records!)
    final allTime = _computePeriod((_) => true);
    final expectedLiability = allTime.grossDeposits -
        allTime.completedBillSales -
        allTime.pendingBillAmount -
        (allTime.p2pFees + allTime.unlockFees) +
        allTime.adminAdjNet;
    final liabilityVariance = totalUserLiability - expectedLiability;
    final isBalanced = liabilityVariance.abs() < 0.05;

    // Selected Period + Optional Previous Period comparison
    final period = _computePeriod(_dateRange.contains);
    final prev = (_dateRange.compare && !_dateRange.isAllTime)
        ? _computePeriod(_dateRange.containsInPreviousPeriod)
        : null;

    // Filtered Ledger rows for Settlement Ledger sub-tab & CSV export
    final q = _searchController.text.trim().toLowerCase();
    final filteredLedger = widget.settlementLedgers.where((l) {
      if (!_dateRange.contains(l['created_at'])) return false;
      final tx = l['transactions'] ?? {};
      final status = (l['reconciliation_status'] ?? 'pending').toString().toLowerCase();
      final entryType = (l['entry_type'] ?? 'bill_sale').toString().toLowerCase();
      final matchesStatus = _statusFilter == 'All' || status == _statusFilter.toLowerCase();
      final matchesType = _entryTypeFilter == 'All' || entryType == _entryTypeFilter.toLowerCase();
      final title = (tx['title'] ?? '').toString().toLowerCase();
      final ref = (tx['reference'] ?? '').toString().toLowerCase();
      final prov = (tx['provider'] ?? l['provider_code'] ?? '').toString().toLowerCase();
      final matchesQ = q.isEmpty || title.contains(q) || ref.contains(q) || prov.contains(q) || entryType.contains(q);
      return matchesStatus && matchesType && matchesQ;
    }).toList();

    return Container(
      color: p.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Persistent Global Controls Bar: Date-Range Picker + Compare + CSV + Sync Floats
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border(bottom: BorderSide(color: p.gridColor)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AdminDateRangeButton(
                      selection: _dateRange,
                      palette: p,
                      onChanged: (next) => setState(() => _dateRange = next),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _copyCsvReport(period, filteredLedger),
                      icon: Icon(LucideIcons.download, size: 14, color: p.titleColor),
                      label: Text('Export CSV', style: TextStyle(fontSize: 12, color: p.titleColor)),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: p.gridColor),
                        minimumSize: const Size(0, 38),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: _isSyncing || widget.isLoadingVendingBalances
                          ? null
                          : () async {
                              await _syncAllFloats();
                              await widget.onRefresh();
                            },
                      icon: _isSyncing
                          ? const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(LucideIcons.refreshCw, size: 14),
                      label: const Text('Sync Floats', style: TextStyle(fontSize: 12)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryForest,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 38),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TabBar(
                  controller: _subTabController,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  labelColor: isDark ? Colors.white : AppColors.primaryForest,
                  unselectedLabelColor: p.mutedColor,
                  indicatorColor: isDark ? const Color(0xFF34D399) : AppColors.primaryForest,
                  indicatorWeight: 2.5,
                  labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                  tabs: const [
                    Tab(text: 'Overview & P&L'),
                    Tab(text: 'By Category & Provider'),
                    Tab(text: 'Settlement Ledger'),
                    Tab(text: 'Balance Sheet & Treasury'),
                  ],
                ),
              ],
            ),
          ),

          // 4 Sub-Tab Views
          Expanded(
            child: TabBarView(
              controller: _subTabController,
              children: [
                _buildOverviewPnL(
                  period: period,
                  prev: prev,
                  availableWallets: availableWallets,
                  lockedBudgets: lockedBudgets,
                  cashbackLiability: cashbackLiability,
                  totalUserLiability: totalUserLiability,
                  liabilityVariance: liabilityVariance,
                  isBalanced: isBalanced,
                  p: p,
                ),
                _buildCategoryProviderView(period, p),
                _buildSettlementLedgerView(filteredLedger, period, cashbackLiability, p),
                _buildBalanceSheetView(
                  allTime: allTime,
                  period: period,
                  availableWallets: availableWallets,
                  lockedBudgets: lockedBudgets,
                  cashbackLiability: cashbackLiability,
                  totalUserLiability: totalUserLiability,
                  expectedLiability: expectedLiability,
                  liabilityVariance: liabilityVariance,
                  isBalanced: isBalanced,
                  p: p,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==================== SUB-TAB 1: OVERVIEW & P&L ====================
  Widget _buildOverviewPnL({
    required _PeriodMetrics period,
    required _PeriodMetrics? prev,
    required double availableWallets,
    required double lockedBudgets,
    required double cashbackLiability,
    required double totalUserLiability,
    required double liabilityVariance,
    required bool isBalanced,
    required AdminTablePalette p,
  }) {
    final isDark = p.isDark;
    final ckBal = (widget.vendingBalances['clubkonnect']?['balance'] as num?)?.toDouble();
    final vtpBal = (widget.vendingBalances['vtpass']?['balance'] as num?)?.toDouble();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Top 4 Financial KPI Cards
        LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 760;
            final cards = [
              _kpiBox(
                title: 'GROSS INTEREST / REVENUE',
                value: CurrencyFormatter.format(period.grossInterest),
                sub: 'Markup ${CurrencyFormatter.format(period.billMarkupInterest)} • Fees ${CurrencyFormatter.format(period.p2pFees + period.unlockFees)}',
                icon: LucideIcons.banknote,
                accent: p.blueMuted,
                p: p,
                delta: prev != null ? _deltaBadge(period.grossInterest, prev.grossInterest, p) : null,
              ),
              _kpiBox(
                title: 'CASHBACK COST',
                value: CurrencyFormatter.format(period.cashbackAwarded),
                sub: '${period.cashbackRatePct.toStringAsFixed(2)}% of delivered bill sales',
                icon: LucideIcons.gift,
                accent: p.amberMuted,
                p: p,
                delta: prev != null ? _deltaBadge(period.cashbackAwarded, prev.cashbackAwarded, p, invertGood: true) : null,
              ),
              _kpiBox(
                title: 'NET OPERATING PROFIT',
                value: CurrencyFormatter.format(period.netOperatingProfit),
                sub: 'Net margin: ${period.netMarginPct.toStringAsFixed(2)}% • ${period.completedBillCount} delivered',
                icon: LucideIcons.trendingUp,
                accent: period.netOperatingProfit >= 0 ? p.emerald : p.redMuted,
                p: p,
                delta: prev != null ? _deltaBadge(period.netOperatingProfit, prev.netOperatingProfit, p) : null,
              ),
              _kpiBox(
                title: 'USER LIABILITY (LIVE)',
                value: CurrencyFormatter.format(totalUserLiability),
                sub: '${CurrencyFormatter.format(availableWallets)} avail • ${CurrencyFormatter.format(lockedBudgets)} locked',
                icon: LucideIcons.landmark,
                accent: p.purpleMuted,
                p: p,
              ),
            ];
            if (narrow) {
              return GridView.count(
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 1.85,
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
        const SizedBox(height: 10),

        // Live Treasury & Health Strip
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _miniChip('CLUBKONNECT FLOAT', widget.isLoadingVendingBalances ? 'Syncing...' : (ckBal != null ? CurrencyFormatter.format(ckBal) : 'Unavailable'), p.emerald, LucideIcons.wallet, p),
            _miniChip('VTPASS FLOAT', widget.isLoadingVendingBalances ? 'Syncing...' : (vtpBal != null ? CurrencyFormatter.format(vtpBal) : 'Unavailable'), p.blueMuted, LucideIcons.walletCards, p),
            _miniChip('DEPOSITS (PERIOD)', '${CurrencyFormatter.format(period.grossDeposits)} (Fee ${CurrencyFormatter.format(period.depositFees)})', p.blueMuted, LucideIcons.arrowDownLeft, p),
            _miniChip('PENDING (${period.pendingBillCount})', CurrencyFormatter.format(period.pendingBillAmount), p.amberMuted, LucideIcons.clock, p),
            _miniChip('FAILED EXCL. (${period.failedAttemptsCount})', CurrencyFormatter.format(period.failedAttemptsAmount), p.redMuted, LucideIcons.circleX, p),
            _miniChip(
              isBalanced ? 'TREASURY • BALANCED' : 'TREASURY • VARIANCE',
              isBalanced ? '₦0.00 diff' : CurrencyFormatter.format(liabilityVariance),
              isBalanced ? p.emerald : p.redMuted,
              isBalanced ? LucideIcons.shieldCheck : LucideIcons.alertTriangle,
              p,
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Loss-Making / Negative-Margin Pricing Alert Card
        if (period.lossEntries.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.redMuted.withValues(alpha: isDark ? 0.14 : 0.07),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.redMuted.withValues(alpha: 0.4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(LucideIcons.alertTriangle, size: 17, color: p.redMuted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${period.lossEntries.length} Negative-Margin Transaction(s) Detected — Review Pricing or Cost!',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.redMuted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'These settled entries recorded Net Profit < ₦0.00 (usually because wholesale provider discount was not logged on a budget-locked plan, or cashback exceeded markup). Adjust pricing rules or reconcile actual wholesale cost:',
                  style: TextStyle(fontSize: 11.5, color: p.titleColor),
                ),
                const SizedBox(height: 8),
                ...period.lossEntries.take(5).map((l) {
                  final tx = l['transactions'] ?? {};
                  final loss = (l['net_profit'] as num?)?.toDouble() ?? 0.0;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '• ${tx['title'] ?? 'Item'} (${tx['reference'] ?? ''}) — Cost ${CurrencyFormatter.format((l['vtpass_cost'] as num?)?.toDouble() ?? 0)}, Cashback ${CurrencyFormatter.format((l['cashback_cost'] as num?)?.toDouble() ?? 0)}',
                            style: TextStyle(fontSize: 11.5, color: p.titleColor, fontWeight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(CurrencyFormatter.format(loss), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: p.redMuted)),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],

        // P&L Waterfall + Daily Trend Chart (side-by-side on desktop)
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final pnlCard = _buildPnLWaterfallCard(period, p);
            final chartCard = _buildDailyTrendCard(period, p);
            if (wide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: pnlCard),
                  const SizedBox(width: 12),
                  Expanded(flex: 6, child: chartCard),
                ],
              );
            }
            return Column(children: [pnlCard, const SizedBox(height: 12), chartCard]);
          },
        ),
        const SizedBox(height: 14),

        // Categorized Service Revenue & Profit Bars
        Container(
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
                  Icon(LucideIcons.pieChart, size: 16, color: p.emerald),
                  const SizedBox(width: 8),
                  Text('PROFIT & INTEREST BY CATEGORY', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: p.titleColor, letterSpacing: 0.5)),
                  const Spacer(),
                  Text(_dateRange.formattedSpan, style: TextStyle(fontSize: 11, color: p.mutedColor)),
                ],
              ),
              const SizedBox(height: 12),
              if (period.categoryRows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Center(child: Text('No settled revenue entries in this date range.', style: TextStyle(fontSize: 12.5, color: p.mutedColor))),
                )
              else
                ...period.categoryRows.map((c) {
                  final maxProfit = period.categoryRows
                      .map((e) => e.netProfit.abs())
                      .fold<double>(1.0, (a, b) => a > b ? a : b);
                  final ratio = (c.netProfit.abs() / maxProfit).clamp(0.0, 1.0);
                  final col = c.netProfit >= 0 ? p.emerald : p.redMuted;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${c.category}  (${c.count} txn${c.count == 1 ? '' : 's'} • Sales ${CurrencyFormatter.format(c.sales)})',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.titleColor),
                              ),
                            ),
                            Text(
                              '${CurrencyFormatter.format(c.netProfit)}  (${c.marginPct.toStringAsFixed(1)}%)',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: col),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(5),
                          child: LinearProgressIndicator(value: ratio, minHeight: 7, color: col, backgroundColor: p.gridColor),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Markup/Interest: ${CurrencyFormatter.format(c.grossInterest)}  •  Cashback Cost: −${CurrencyFormatter.format(c.cashbackCost)}  •  Provider Cost: ${CurrencyFormatter.format(c.providerCost)}',
                          style: TextStyle(fontSize: 10.5, color: p.mutedColor),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPnLWaterfallCard(_PeriodMetrics m, AdminTablePalette p) {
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
              Icon(LucideIcons.fileSpreadsheet, size: 16, color: p.blueMuted),
              const SizedBox(width: 8),
              Text('PROFIT & LOSS STATEMENT (P&L)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: p.titleColor, letterSpacing: 0.5)),
            ],
          ),
          const SizedBox(height: 12),
          _pnlRow('Delivered Bill Sales (Intake)', CurrencyFormatter.format(m.completedBillSales), p.titleColor, p),
          _pnlRow('Less: Provider Wholesale Cost', '−${CurrencyFormatter.format(m.billProviderCost)}', p.mutedColor, p),
          Divider(height: 14, color: p.gridColor),
          _pnlRow('Gross Bill Markup / Interest', CurrencyFormatter.format(m.billMarkupInterest), p.blueMuted, p, bold: true),
          _pnlRow('Plus: P2P Transfer Fees', '+${CurrencyFormatter.format(m.p2pFees)}', p.emerald, p),
          _pnlRow('Plus: Budget Unlock Fees', '+${CurrencyFormatter.format(m.unlockFees)}', p.emerald, p),
          _pnlRow('Less: Cashback Awarded', '−${CurrencyFormatter.format(m.cashbackAwarded)}', p.amberMuted, p),
          Divider(height: 16, thickness: 1.5, color: p.gridColor),
          _pnlRow(
            'NET OPERATING PROFIT',
            CurrencyFormatter.format(m.netOperatingProfit),
            m.netOperatingProfit >= 0 ? p.emerald : p.redMuted,
            p,
            bold: true,
            large: true,
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: p.inputFill,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: p.gridColor),
            ),
            child: Text(
              'Note: Paystack deposit fees (${CurrencyFormatter.format(m.depositFees)}) are deducted directly from gross deposits before crediting wallets (pass-through). Net customer deposits received: ${CurrencyFormatter.format(m.netExpectedPaystack)}.',
              style: TextStyle(fontSize: 10.5, color: p.mutedColor, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDailyTrendCard(_PeriodMetrics m, AdminTablePalette p) {
    final series = m.dailySeries;
    final maxSales = series.map((e) => e.sales).fold<double>(1.0, (a, b) => a > b ? a : b);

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
              Icon(LucideIcons.barChart3, size: 16, color: p.emerald),
              const SizedBox(width: 8),
              Text('DAILY SALES & PROFIT TREND (WAT)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: p.titleColor, letterSpacing: 0.5)),
            ],
          ),
          const SizedBox(height: 14),
          if (series.isEmpty)
            SizedBox(
              height: 180,
              child: Center(child: Text('No daily activity in selected date range.', style: TextStyle(fontSize: 12, color: p.mutedColor))),
            )
          else
            SizedBox(
              height: 195,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: series.map((pt) {
                  final salesH = ((pt.sales / maxSales) * 140).clamp(4.0, 140.0);
                  final profitCol = pt.profit >= 0 ? p.emerald : p.redMuted;
                  final label = DateFormat('d/M').format(pt.day);
                  return Expanded(
                    child: Tooltip(
                      message: '${DateFormat('d MMM yyyy').format(pt.day)}\nSales: ${CurrencyFormatter.format(pt.sales)}\nProfit: ${CurrencyFormatter.format(pt.profit)}',
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              pt.profit == 0 ? '' : '${pt.profit >= 0 ? '+' : ''}₦${pt.profit.toStringAsFixed(0)}',
                              style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w700, color: profitCol),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Container(
                              height: salesH,
                              width: double.infinity,
                              constraints: const BoxConstraints(maxWidth: 38),
                              decoration: BoxDecoration(
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                                gradient: LinearGradient(
                                  colors: [profitCol, p.blueMuted],
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(label, style: TextStyle(fontSize: 9.5, color: p.mutedColor), maxLines: 1),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }

  // ==================== SUB-TAB 2: BY CATEGORY & PROVIDER ====================
  Widget _buildCategoryProviderView(_PeriodMetrics m, AdminTablePalette p) {
    final totalProfitPos = m.categoryRows.fold<double>(0.0, (s, e) => s + (e.netProfit > 0 ? e.netProfit : 0.0));

    final catCols = <AdminExcelColumn<_CategoryPnL>>[
      AdminExcelColumn(key: 'cat', label: 'Category', defaultWidth: 155, cellBuilder: (_, c, _, pal) => adminExcelText(c.category, color: pal.titleColor, weight: FontWeight.w700)),
      AdminExcelColumn(key: 'txns', label: 'Txns', defaultWidth: 68, align: TextAlign.center, comparator: (a, b) => a.count.compareTo(b.count), cellBuilder: (_, c, _, pal) => adminExcelText('${c.count}', color: pal.mutedColor, align: TextAlign.center, tabular: true)),
      AdminExcelColumn(key: 'sales', label: 'Gross Sales', defaultWidth: 120, align: TextAlign.right, comparator: (a, b) => a.sales.compareTo(b.sales), cellBuilder: (_, c, _, pal) => adminExcelText(CurrencyFormatter.format(c.sales), color: pal.titleColor, align: TextAlign.right, tabular: true)),
      AdminExcelColumn(key: 'cost', label: 'Provider Cost', defaultWidth: 120, align: TextAlign.right, comparator: (a, b) => a.providerCost.compareTo(b.providerCost), cellBuilder: (_, c, _, pal) => adminExcelText(CurrencyFormatter.format(c.providerCost), color: pal.mutedColor, align: TextAlign.right, tabular: true)),
      AdminExcelColumn(key: 'markup', label: 'Gross Interest', defaultWidth: 120, align: TextAlign.right, comparator: (a, b) => a.grossInterest.compareTo(b.grossInterest), cellBuilder: (_, c, _, pal) => adminExcelText(CurrencyFormatter.format(c.grossInterest), color: pal.blueMuted, align: TextAlign.right, tabular: true)),
      AdminExcelColumn(key: 'cb', label: 'Cashback', defaultWidth: 105, align: TextAlign.right, comparator: (a, b) => a.cashbackCost.compareTo(b.cashbackCost), cellBuilder: (_, c, _, pal) => adminExcelText(c.cashbackCost > 0 ? '−${CurrencyFormatter.format(c.cashbackCost)}' : '—', color: pal.amberMuted, align: TextAlign.right, tabular: true)),
      AdminExcelColumn(key: 'profit', label: 'Net Profit', defaultWidth: 115, align: TextAlign.right, comparator: (a, b) => a.netProfit.compareTo(b.netProfit), cellBuilder: (_, c, _, pal) => adminExcelText(CurrencyFormatter.format(c.netProfit), color: c.netProfit >= 0 ? pal.emerald : pal.redMuted, weight: FontWeight.w800, align: TextAlign.right, tabular: true)),
      AdminExcelColumn(key: 'margin', label: 'Margin %', defaultWidth: 92, align: TextAlign.right, comparator: (a, b) => a.marginPct.compareTo(b.marginPct), cellBuilder: (_, c, _, pal) => adminExcelText('${c.marginPct.toStringAsFixed(2)}%', color: c.marginPct >= 0 ? pal.emerald : pal.redMuted, align: TextAlign.right, tabular: true)),
      AdminExcelColumn(key: 'avg', label: 'Avg Ticket', defaultWidth: 110, align: TextAlign.right, comparator: (a, b) => a.avgTicket.compareTo(b.avgTicket), cellBuilder: (_, c, _, pal) => adminExcelText(CurrencyFormatter.format(c.avgTicket), color: pal.mutedColor, align: TextAlign.right, tabular: true)),
      AdminExcelColumn(key: 'share', label: '% of Profit', defaultWidth: 95, align: TextAlign.right, cellBuilder: (_, c, _, pal) => adminExcelText(totalProfitPos > 0 && c.netProfit > 0 ? '${((c.netProfit / totalProfitPos) * 100).toStringAsFixed(1)}%' : '—', color: pal.titleColor, align: TextAlign.right, tabular: true)),
    ];

    final provCols = <AdminExcelColumn<_ProviderPnL>>[
      AdminExcelColumn(key: 'prov', label: 'Provider', defaultWidth: 150, cellBuilder: (_, r, _, pal) => adminExcelText(r.provider, color: pal.titleColor, weight: FontWeight.w700)),
      AdminExcelColumn(key: 'entries', label: 'Entries', defaultWidth: 78, align: TextAlign.center, comparator: (a, b) => a.entries.compareTo(b.entries), cellBuilder: (_, r, _, pal) => adminExcelText('${r.entries}', color: pal.mutedColor, align: TextAlign.center, tabular: true)),
      AdminExcelColumn(key: 'intake', label: 'Gross Intake', defaultWidth: 128, align: TextAlign.right, comparator: (a, b) => a.intake.compareTo(b.intake), cellBuilder: (_, r, _, pal) => adminExcelText(CurrencyFormatter.format(r.intake), color: pal.titleColor, align: TextAlign.right, tabular: true)),
      AdminExcelColumn(key: 'cost', label: 'Wholesale Cost', defaultWidth: 128, align: TextAlign.right, comparator: (a, b) => a.cost.compareTo(b.cost), cellBuilder: (_, r, _, pal) => adminExcelText(CurrencyFormatter.format(r.cost), color: pal.mutedColor, align: TextAlign.right, tabular: true)),
      AdminExcelColumn(key: 'fees', label: 'Fee / Cashback', defaultWidth: 124, align: TextAlign.right, cellBuilder: (_, r, _, pal) => adminExcelText(CurrencyFormatter.format(r.feesAndCashback), color: pal.amberMuted, align: TextAlign.right, tabular: true)),
      AdminExcelColumn(key: 'profit', label: 'Net Profit', defaultWidth: 120, align: TextAlign.right, comparator: (a, b) => a.netProfit.compareTo(b.netProfit), cellBuilder: (_, r, _, pal) => adminExcelText(CurrencyFormatter.format(r.netProfit), color: r.netProfit >= 0 ? pal.emerald : pal.redMuted, weight: FontWeight.w800, align: TextAlign.right, tabular: true)),
      AdminExcelColumn(key: 'match', label: 'Matched %', defaultWidth: 96, align: TextAlign.center, cellBuilder: (_, r, _, pal) => adminExcelPill('${r.matchedRate.toStringAsFixed(0)}%', r.discrepancies > 0 ? pal.redMuted : pal.emerald)),
      AdminExcelColumn(key: 'disc', label: 'Discrepancies', defaultWidth: 112, align: TextAlign.center, cellBuilder: (_, r, _, pal) => adminExcelText('${r.discrepancies}', color: r.discrepancies > 0 ? pal.redMuted : pal.mutedColor, weight: FontWeight.w700, align: TextAlign.center)),
    ];

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('CATEGORIZED P&L BY SERVICE (${_dateRange.displayLabel})', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: p.mutedColor, letterSpacing: 0.4)),
          const SizedBox(height: 6),
          Expanded(
            flex: 3,
            child: AdminExcelTable<_CategoryPnL>(
              columns: catCols,
              rows: m.categoryRows,
              isLoading: widget.isLoadingSettlements,
              emptyText: 'No categorized entries in this period.',
              footerSummary: '${m.categoryRows.length} category line(s) • Net Profit ${CurrencyFormatter.format(m.netOperatingProfit)}',
              footerHint: 'Sort any column to identify top-earning & low-margin services',
            ),
          ),
          const SizedBox(height: 14),
          Text('PROVIDER COMPARISON (${_dateRange.displayLabel})', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: p.mutedColor, letterSpacing: 0.4)),
          const SizedBox(height: 6),
          Expanded(
            flex: 2,
            child: AdminExcelTable<_ProviderPnL>(
              columns: provCols,
              rows: m.providerRows,
              isLoading: widget.isLoadingSettlements,
              emptyText: 'No provider entries in this period.',
              footerSummary: '${m.providerRows.length} provider(s)',
              footerHint: 'Compare ClubKonnect vs VTPass vs Paystack reconciliation health',
            ),
          ),
        ],
      ),
    );
  }

  // ==================== SUB-TAB 3: SETTLEMENT LEDGER ====================
  Widget _buildSettlementLedgerView(
    List<Map<String, dynamic>> filtered,
    _PeriodMetrics period,
    double cashbackLiability,
    AdminTablePalette p,
  ) {
    final columns = <AdminExcelColumn<Map<String, dynamic>>>[
      AdminExcelColumn(key: 'idx', label: '#', defaultWidth: 46, minWidth: 42, align: TextAlign.center, cellBuilder: (_, _, i, pal) => adminExcelText('${i + 1}', color: pal.mutedColor, fontSize: 11.5, align: TextAlign.center)),
      AdminExcelColumn(
        key: 'entry_type',
        label: 'Type',
        defaultWidth: 110,
        minWidth: 88,
        align: TextAlign.center,
        comparator: (a, b) => (a['entry_type'] ?? '').toString().compareTo((b['entry_type'] ?? '').toString()),
        cellBuilder: (_, l, _, pal) {
          final t = (l['entry_type'] ?? 'bill_sale').toString();
          return adminExcelPill(_entryTypeLabel(t), _entryTypeColor(t, pal));
        },
      ),
      AdminExcelColumn(key: 'title', label: 'Transaction Title', defaultWidth: 220, minWidth: 130, comparator: (a, b) => ((a['transactions']?['title'] ?? '').toString()).compareTo((b['transactions']?['title'] ?? '').toString()), cellBuilder: (_, l, _, pal) => adminExcelText((l['transactions']?['title'] ?? 'Platform Transaction').toString(), color: pal.titleColor, weight: FontWeight.w500)),
      AdminExcelColumn(key: 'reference', label: 'Reference', defaultWidth: 160, minWidth: 100, comparator: (a, b) => ((a['transactions']?['reference'] ?? '').toString()).compareTo((b['transactions']?['reference'] ?? '').toString()), cellBuilder: (_, l, _, pal) => adminExcelText((l['transactions']?['reference'] ?? 'N/A').toString(), color: pal.mutedColor, monospace: true, fontSize: 11.2)),
      AdminExcelColumn(key: 'provider', label: 'Provider', defaultWidth: 110, minWidth: 85, cellBuilder: (_, l, _, pal) => adminExcelText((l['transactions']?['provider'] ?? l['provider_code'] ?? 'N/A').toString(), color: pal.mutedColor)),
      AdminExcelColumn(key: 'intake', label: 'Intake', defaultWidth: 116, align: TextAlign.right, comparator: (a, b) => ((a['intake_amount'] as num?)?.toDouble() ?? 0).compareTo((b['intake_amount'] as num?)?.toDouble() ?? 0), cellBuilder: (_, l, _, pal) => adminExcelText(CurrencyFormatter.format((l['intake_amount'] as num?)?.toDouble() ?? 0), color: pal.titleColor, tabular: true, align: TextAlign.right)),
      AdminExcelColumn(key: 'cost', label: 'Provider Cost', defaultWidth: 116, align: TextAlign.right, cellBuilder: (_, l, _, pal) {
        final c = (l['vtpass_cost'] as num?)?.toDouble();
        return adminExcelText(c != null ? CurrencyFormatter.format(c) : '—', color: pal.mutedColor, tabular: true, align: TextAlign.right);
      }),
      AdminExcelColumn(key: 'gateway_fee', label: 'Fee / Cashback', defaultWidth: 120, align: TextAlign.right, cellBuilder: (_, l, _, pal) {
        final fee = ((l['gateway_fee'] as num?)?.toDouble() ?? 0) + ((l['cashback_cost'] as num?)?.toDouble() ?? 0);
        return adminExcelText(fee > 0 ? CurrencyFormatter.format(fee) : '—', color: fee > 0 ? pal.amberMuted : pal.mutedColor, tabular: true, align: TextAlign.right);
      }),
      AdminExcelColumn(key: 'profit', label: 'Net Profit', defaultWidth: 116, align: TextAlign.right, comparator: (a, b) => ((a['net_profit'] as num?)?.toDouble() ?? 0).compareTo((b['net_profit'] as num?)?.toDouble() ?? 0), cellBuilder: (_, l, _, pal) {
        final pf = (l['net_profit'] as num?)?.toDouble() ?? 0;
        return adminExcelText(CurrencyFormatter.format(pf), color: pf > 0 ? pal.emerald : (pf < 0 ? pal.redMuted : pal.mutedColor), weight: FontWeight.w700, tabular: true, align: TextAlign.right);
      }),
      AdminExcelColumn(key: 'status', label: 'Status', defaultWidth: 110, align: TextAlign.center, cellBuilder: (_, l, _, pal) {
        final s = (l['reconciliation_status'] ?? 'pending').toString().toLowerCase();
        return adminExcelPill(s.toUpperCase(), s == 'matched' ? pal.emerald : (s == 'discrepancy' ? pal.redMuted : pal.amberMuted));
      }),
      AdminExcelColumn(key: 'date', label: 'Date (WAT)', defaultWidth: 138, comparator: (a, b) => (a['created_at'] ?? '').toString().compareTo((b['created_at'] ?? '').toString()), cellBuilder: (_, l, _, pal) => adminExcelText(_formatDate(l['created_at']), color: pal.mutedColor, fontSize: 11.2, tabular: true)),
    ];

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: p.gridColor)),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                adminTableSearchField(controller: _searchController, hint: 'Search title, reference, provider...', p: p, width: 240, onChanged: () => setState(() {})),
                adminFilterDropdown<String>(
                  label: 'Entry Type',
                  value: _entryTypeFilter,
                  width: 145,
                  p: p,
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All Types')),
                    DropdownMenuItem(value: 'deposit', child: Text('Deposits')),
                    DropdownMenuItem(value: 'bill_sale', child: Text('Bill Sales')),
                    DropdownMenuItem(value: 'p2p_fee', child: Text('P2P Fees')),
                    DropdownMenuItem(value: 'budget_unlock_fee', child: Text('Unlock Fees')),
                    DropdownMenuItem(value: 'refund_reversal', child: Text('Refunds')),
                    DropdownMenuItem(value: 'admin_adjustment', child: Text('Adjustments')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _entryTypeFilter = v);
                  },
                ),
                adminFilterDropdown<String>(
                  label: 'Reconciliation',
                  value: _statusFilter,
                  width: 148,
                  p: p,
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All Statuses')),
                    DropdownMenuItem(value: 'matched', child: Text('Matched')),
                    DropdownMenuItem(value: 'pending', child: Text('Pending')),
                    DropdownMenuItem(value: 'discrepancy', child: Text('Discrepancy')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _statusFilter = v);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: AdminExcelTable<Map<String, dynamic>>(
              columns: columns,
              rows: filtered,
              isLoading: widget.isLoadingSettlements,
              loadingText: 'Loading settlement ledger...',
              emptyText: 'No settlement ledger entries match the selected date range & filters.',
              initialSortKey: 'date',
              initialSortAsc: false,
              onRowTap: (ledger) => _showLedgerModal(ledger, p),
              footerSummary: '${filtered.length} entries • Period Profit: ${CurrencyFormatter.format(period.netOperatingProfit)} • Cashback Liability: ${CurrencyFormatter.format(cashbackLiability)}',
              footerHint: 'Tap any row to audit & reconcile • Drag column edges to resize',
            ),
          ),
        ],
      ),
    );
  }

  // ==================== SUB-TAB 4: BALANCE SHEET & TREASURY ====================
  Widget _buildBalanceSheetView({
    required _PeriodMetrics allTime,
    required _PeriodMetrics period,
    required double availableWallets,
    required double lockedBudgets,
    required double cashbackLiability,
    required double totalUserLiability,
    required double expectedLiability,
    required double liabilityVariance,
    required bool isBalanced,
    required AdminTablePalette p,
  }) {
    final ckBal = (widget.vendingBalances['clubkonnect']?['balance'] as num?)?.toDouble() ?? 0.0;
    final vtpBal = (widget.vendingBalances['vtpass']?['balance'] as num?)?.toDouble() ?? 0.0;
    final totalFloatAssets = ckBal + vtpBal;
    final totalLiabilitiesWithCb = totalUserLiability + cashbackLiability;
    final floatCoverageRatio = totalLiabilitiesWithCb > 0 ? (totalFloatAssets / totalLiabilitiesWithCb) * 100.0 : 100.0;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 820;
            final assetsCard = Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.gridColor)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('LIQUID ASSETS & FLOATS (LIVE)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: p.emerald, letterSpacing: 0.5)),
                  const Divider(height: 18),
                  _pnlRow('ClubKonnect API Float', CurrencyFormatter.format(ckBal), p.titleColor, p),
                  _pnlRow('VTPass API Float', CurrencyFormatter.format(vtpBal), p.titleColor, p),
                  _pnlRow('Expected Paystack Settlement (All Time)', CurrencyFormatter.format(allTime.netExpectedPaystack), p.blueMuted, p),
                  Divider(height: 14, color: p.gridColor),
                  _pnlRow('Total Live Vending Floats', CurrencyFormatter.format(totalFloatAssets), p.emerald, p, bold: true, large: true),
                  const SizedBox(height: 6),
                  Text('Liability coverage by vending floats: ${floatCoverageRatio.toStringAsFixed(0)}%', style: TextStyle(fontSize: 11, color: p.mutedColor)),
                ],
              ),
            );
            final liabCard = Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.gridColor)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('CUSTOMER LIABILITIES (LIVE)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: p.purpleMuted, letterSpacing: 0.5)),
                  const Divider(height: 18),
                  _pnlRow('Available User Wallets', CurrencyFormatter.format(availableWallets), p.titleColor, p),
                  _pnlRow('Locked Budget Escrow (${widget.activeBudgets.length} active)', CurrencyFormatter.format(lockedBudgets), p.blueMuted, p),
                  _pnlRow('Unredeemed Cashback Points', CurrencyFormatter.format(cashbackLiability), p.amberMuted, p),
                  _pnlRow('Pending Bills Held (All Time)', CurrencyFormatter.format(allTime.pendingBillAmount), p.mutedColor, p),
                  Divider(height: 14, color: p.gridColor),
                  _pnlRow('Total Obligation (incl. Cashback)', CurrencyFormatter.format(totalLiabilitiesWithCb), p.purpleMuted, p, bold: true, large: true),
                ],
              ),
            );
            if (wide) {
              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: assetsCard), const SizedBox(width: 12), Expanded(child: liabCard)]);
            }
            return Column(children: [assetsCard, const SizedBox(height: 12), liabCard]);
          },
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: (isBalanced ? p.emerald : p.redMuted).withValues(alpha: p.isDark ? 0.14 : 0.07),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: (isBalanced ? p.emerald : p.redMuted).withValues(alpha: 0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(isBalanced ? LucideIcons.shieldCheck : LucideIcons.alertTriangle, size: 18, color: isBalanced ? p.emerald : p.redMuted),
                  const SizedBox(width: 8),
                  Text(
                    isBalanced ? 'DOUBLE-ENTRY WALLET CHECK: BALANCED' : 'DOUBLE-ENTRY WALLET CHECK: VARIANCE DETECTED',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: isBalanced ? p.emerald : p.redMuted),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _pnlRow('Expected Wallet Liability (All Time)', CurrencyFormatter.format(expectedLiability), p.titleColor, p),
              _pnlRow('Actual Wallet Liability (Avail + Locked)', CurrencyFormatter.format(totalUserLiability), p.titleColor, p),
              _pnlRow('Variance (Actual − Expected)', CurrencyFormatter.format(liabilityVariance), isBalanced ? p.emerald : p.redMuted, p, bold: true),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.gridColor)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('RECONCILIATION HEALTH (${_dateRange.displayLabel.toUpperCase()})', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: p.titleColor, letterSpacing: 0.5)),
              const Divider(height: 18),
              _pnlRow('Matched Entries (${period.matchedCount})', CurrencyFormatter.format(period.matchedAmt), p.emerald, p),
              _pnlRow('Pending Verification (${period.pendingReconCount})', CurrencyFormatter.format(period.pendingReconAmt), p.amberMuted, p),
              _pnlRow('Discrepancies (${period.discrepancyCount})', CurrencyFormatter.format(period.discrepancyAmt), p.redMuted, p),
              const Divider(height: 14),
              _pnlRow('Internal P2P Transfer Volume (non-revenue)', CurrencyFormatter.format(period.p2pInternalVolume), p.mutedColor, p),
            ],
          ),
        ),
      ],
    );
  }

  void _showLedgerModal(Map<String, dynamic> ledger, AdminTablePalette p) {
    final tx = ledger['transactions'] ?? {};
    final ledgerId = ledger['id'].toString();
    final entryType = (ledger['entry_type'] ?? 'bill_sale').toString();
    final status = (ledger['reconciliation_status'] ?? 'pending').toString().toLowerCase();
    final intake = (ledger['intake_amount'] as num?)?.toDouble() ?? 0.0;
    final cost = (ledger['vtpass_cost'] as num?)?.toDouble();
    final markup = (ledger['markup_amount'] as num?)?.toDouble() ?? 0.0;
    final cashback = (ledger['cashback_cost'] as num?)?.toDouble() ?? 0.0;
    final gatewayFee = (ledger['gateway_fee'] as num?)?.toDouble() ?? 0.0;
    final expectedSettlement = (ledger['expected_paystack_settlement'] as num?)?.toDouble() ?? 0.0;
    final profit = (ledger['net_profit'] as num?)?.toDouble() ?? 0.0;
    final notes = (ledger['notes'] ?? '').toString();

    showDialog(
      context: context,
      builder: (ctx) {
        String selectedStatus = status;
        return StatefulBuilder(
          builder: (ctx, setModalState) => Dialog(
            backgroundColor: p.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.gridColor)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(tx['title'] ?? 'Settlement Entry', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: p.titleColor)),
                              const SizedBox(height: 4),
                              adminExcelPill(_entryTypeLabel(entryType), _entryTypeColor(entryType, p)),
                            ],
                          ),
                        ),
                        IconButton(onPressed: () => Navigator.pop(ctx), icon: Icon(LucideIcons.x, size: 18, color: p.mutedColor)),
                      ],
                    ),
                    const Divider(height: 20),
                    _kv('Reference', (tx['reference'] ?? 'N/A').toString(), p),
                    _kv('Provider', (tx['provider'] ?? ledger['provider_code'] ?? 'N/A').toString(), p),
                    _kv('Intake Amount', CurrencyFormatter.format(intake), p),
                    if (entryType == 'deposit') ...[
                      _kv('Gateway Fee', CurrencyFormatter.format(gatewayFee), p, color: p.amberMuted),
                      _kv('Expected Settlement', CurrencyFormatter.format(expectedSettlement), p, color: p.blueMuted),
                    ] else ...[
                      _kv('Provider Cost', cost != null ? CurrencyFormatter.format(cost) : 'N/A', p),
                      _kv('Markup Margin', CurrencyFormatter.format(markup), p),
                      _kv('Cashback Cost', cashback > 0 ? '−${CurrencyFormatter.format(cashback)}' : CurrencyFormatter.format(0), p),
                    ],
                    _kv('Net Profit', CurrencyFormatter.format(profit), p, color: profit >= 0 ? p.emerald : p.redMuted),
                    _kv('Recorded (WAT)', _formatDate(ledger['created_at']), p),
                    if (notes.isNotEmpty) _kv('Notes', notes, p),
                    const Divider(height: 20),
                    Text('RECONCILIATION STATUS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: p.mutedColor, letterSpacing: 0.4)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: ['matched', 'pending', 'discrepancy'].map((opt) {
                        final isSelected = selectedStatus == opt;
                        final c = opt == 'matched' ? p.emerald : (opt == 'discrepancy' ? p.redMuted : p.amberMuted);
                        return ChoiceChip(
                          label: Text(opt.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: isSelected ? Colors.white : c)),
                          selected: isSelected,
                          selectedColor: AppColors.primaryForest,
                          backgroundColor: c.withValues(alpha: 0.12),
                          side: BorderSide(color: isSelected ? AppColors.primaryForest : c.withValues(alpha: 0.3)),
                          onSelected: (_) => setModalState(() => selectedStatus = opt),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Close', style: TextStyle(color: p.mutedColor))),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: selectedStatus == status
                              ? null
                              : () async {
                                  Navigator.pop(ctx);
                                  await widget.onUpdateReconciliation(ledgerId, selectedStatus);
                                },
                          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
                          child: const Text('Save Status'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _kpiBox({
    required String title,
    required String value,
    required String sub,
    required IconData icon,
    required Color accent,
    required AdminTablePalette p,
    Widget? delta,
  }) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: p.gridColor)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 17, color: accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: p.mutedColor, letterSpacing: 0.3), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(value, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: p.titleColor), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 1),
                Text(sub, style: TextStyle(fontSize: 10.2, color: p.mutedColor), maxLines: 1, overflow: TextOverflow.ellipsis),
                ?delta,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniChip(String label, String value, Color accent, IconData icon, AdminTablePalette p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(9), border: Border.all(color: accent.withValues(alpha: 0.3))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.5, color: accent),
          const SizedBox(width: 7),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: p.mutedColor)),
              Text(value, style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w700, color: p.titleColor)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pnlRow(String label, String value, Color color, AdminTablePalette p, {bool bold = false, bool large = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        children: [
          Expanded(child: Text(label, style: TextStyle(fontSize: large ? 13 : 12, fontWeight: bold ? FontWeight.w800 : FontWeight.w500, color: p.titleColor))),
          Text(value, style: TextStyle(fontSize: large ? 15.5 : 12.5, fontWeight: bold ? FontWeight.w900 : FontWeight.w700, color: color, fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }

  Widget _kv(String k, String v, AdminTablePalette p, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 140, child: Text(k, style: TextStyle(fontSize: 12, color: p.mutedColor))),
          Expanded(child: Text(v, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color ?? p.titleColor))),
        ],
      ),
    );
  }
}
