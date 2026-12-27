import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'admin_date_range_picker.dart';
import 'admin_excel_table.dart';
import 'admin_shared_widgets.dart';

/// Transactions Audit Tab — contextual KPI cards above a full-space Excel-style table.
class AdminTransactionsTab extends StatefulWidget {
  final List<Map<String, dynamic>> systemTransactions;
  final List<Map<String, dynamic>> allBudgets;
  final bool isLoadingTransactions;
  final Map<String, dynamic>? selectedUserForTx;
  final Future<void> Function() onRefresh;
  final Future<void> Function(String txId, String newStatus) onUpdateStatus;
  final Future<void> Function(Map<String, dynamic> tx) onRefundTransaction;
  final Future<Map<String, dynamic>?> Function(String vendorRef)? onRequeryTransaction;
  final void Function() onClearUserFilter;

  const AdminTransactionsTab({
    super.key,
    required this.systemTransactions,
    this.allBudgets = const [],
    required this.isLoadingTransactions,
    required this.selectedUserForTx,
    required this.onRefresh,
    required this.onUpdateStatus,
    required this.onRefundTransaction,
    this.onRequeryTransaction,
    required this.onClearUserFilter,
  });

  @override
  State<AdminTransactionsTab> createState() => _AdminTransactionsTabState();
}

class _AdminTransactionsTabState extends State<AdminTransactionsTab> {
  final TextEditingController _searchController = TextEditingController();
  AdminDateRangeSelection _dateRange = AdminDateRangeSelection.forPreset('last_30');
  String _txSelectedCategory = 'All';
  String _txSelectedStatus = 'All';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _formatDate(dynamic raw) {
    final dt = raw != null ? DateTime.tryParse(raw.toString()) : null;
    if (dt == null) return 'N/A';
    final l = dt.toLocal();
    final mm = l.month.toString().padLeft(2, '0');
    final dd = l.day.toString().padLeft(2, '0');
    final hh = l.hour.toString().padLeft(2, '0');
    final min = l.minute.toString().padLeft(2, '0');
    return '${l.year}-$mm-$dd $hh:$min';
  }

  String _formatDateTimeReadable(dynamic raw) {
    final dt = raw != null ? DateTime.tryParse(raw.toString()) : null;
    if (dt == null) return 'Not scheduled';
    final l = dt.toLocal();
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final h12 = l.hour % 12 == 0 ? 12 : l.hour % 12;
    final amPm = l.hour >= 12 ? 'PM' : 'AM';
    final min = l.minute.toString().padLeft(2, '0');
    return '${l.day} ${months[l.month - 1]} ${l.year} • $h12:$min $amPm';
  }

  bool _isAlreadyRefunded(Map<String, dynamic> tx) {
    final subtitle = (tx['subtitle'] ?? '').toString().toLowerCase();
    if (subtitle.contains('(refunded')) return true;
    final ref = (tx['reference'] ?? '').toString().trim();
    if (ref.isEmpty) return false;
    return widget.systemTransactions.any((other) {
      final otherRef = (other['reference'] ?? '').toString();
      final otherVendorRef = (other['vendor_reference'] ?? '').toString().trim();
      return otherRef.startsWith('REFUND-') && otherVendorRef == ref;
    });
  }

  Map<String, dynamic>? _findLinkedBudget(Map<String, dynamic> tx) {
    final vendorRef = (tx['vendor_reference'] ?? '').toString().trim();
    if (vendorRef.isEmpty) return null;
    for (final b in widget.allBudgets) {
      if (b['id']?.toString() == vendorRef) return b;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminTablePalette.of(context);
    final isDark = p.isDark;

    // Filter all transactions by the Lagos-time Date-Range Picker first so KPIs & table match!
    final periodTxs = widget.systemTransactions
        .where((tx) => _dateRange.contains(tx['created_at']))
        .toList();

    // Separate real completed flows from failed attempts and internal budget escrow holds
    final billTxs = periodTxs
        .where((tx) => (tx['category'] ?? '').toString().toLowerCase() == 'bills')
        .toList();
    final billSuccessCount = billTxs
        .where((tx) => (tx['status'] ?? '').toString().toLowerCase() == 'success')
        .length;
    final billFailedCount = billTxs
        .where((tx) => (tx['status'] ?? '').toString().toLowerCase() == 'failed')
        .length;
    final pendingCount = periodTxs
        .where((tx) => (tx['status'] ?? '').toString().toLowerCase() == 'pending')
        .length;
    final lockedCount = periodTxs
        .where((tx) => (tx['status'] ?? '').toString().toLowerCase() == 'locked')
        .length;

    final totalTransactionsCount = periodTxs.length;
    final completedVolume = periodTxs.fold<double>(0.0, (sum, tx) {
      final status = (tx['status'] ?? '').toString().toLowerCase();
      final category = (tx['category'] ?? '').toString().toLowerCase();
      final ref = (tx['reference'] ?? '').toString();
      if (status != 'success' || category == 'budget') return sum;
      if (ref.endsWith('-IN') || ref.startsWith('REFUND-')) return sum;
      return sum + ((tx['amount'] as num?)?.abs().toDouble() ?? 0.0);
    });
    final totalNetProfit = periodTxs.fold<double>(0.0, (sum, tx) {
      final List<dynamic> settleList = tx['settlement_ledger'] is List ? tx['settlement_ledger'] : [];
      double txProfit = 0.0;
      for (final entry in settleList) {
        if (entry is Map && entry['net_profit'] != null) {
          txProfit += (entry['net_profit'] as num).toDouble();
        }
      }
      return sum + txProfit;
    });
    final successRate = billTxs.isNotEmpty ? (billSuccessCount / billTxs.length) * 100.0 : 0.0;
    final pendingFailedCount = pendingCount + billFailedCount;

    final query = _searchController.text.trim().toLowerCase();
    final filteredTx = periodTxs.where((tx) {
      if (widget.selectedUserForTx != null) {
        final profileId = tx['user_id'] ?? tx['profile_id'] ?? tx['profiles']?['id'];
        final profileEmail = (tx['profiles']?['email'] ?? '').toString().toLowerCase();
        final selectedEmail = (widget.selectedUserForTx!['email'] ?? '').toString().toLowerCase();
        final selectedId = (widget.selectedUserForTx!['id'] ?? '').toString();
        final matchesUser = (profileId != null && profileId.toString() == selectedId) ||
            (profileEmail.isNotEmpty && profileEmail == selectedEmail);
        if (!matchesUser) return false;
      }

      final title = (tx['title'] ?? '').toString().toLowerCase();
      final subtitle = (tx['subtitle'] ?? '').toString().toLowerCase();
      final ref = (tx['reference'] ?? '').toString().toLowerCase();
      final fullName = (tx['profiles']?['full_name'] ?? '').toString().toLowerCase();
      final email = (tx['profiles']?['email'] ?? '').toString().toLowerCase();
      final phone = (tx['profiles']?['phone'] ?? '').toString().toLowerCase();
      final matchesQuery = query.isEmpty ||
          title.contains(query) ||
          subtitle.contains(query) ||
          ref.contains(query) ||
          fullName.contains(query) ||
          email.contains(query) ||
          phone.contains(query);

      final category = (tx['category'] ?? '').toString().toLowerCase();
      final matchesCategory = _txSelectedCategory == 'All' || category == _txSelectedCategory.toLowerCase();

      final status = (tx['status'] ?? '').toString().toLowerCase();
      final matchesStatus = _txSelectedStatus == 'All' || status == _txSelectedStatus.toLowerCase();

      return matchesQuery && matchesCategory && matchesStatus;
    }).toList();

    final columns = <AdminExcelColumn<Map<String, dynamic>>>[
      AdminExcelColumn(
        key: 'idx',
        label: '#',
        defaultWidth: 50,
        minWidth: 44,
        align: TextAlign.center,
        cellBuilder: (_, __, i, pal) => adminExcelText('${i + 1}', color: pal.mutedColor, fontSize: 11.5, align: TextAlign.center),
      ),
      AdminExcelColumn(
        key: 'user',
        label: 'User',
        defaultWidth: 180,
        minWidth: 110,
        comparator: (a, b) => (a['profiles']?['full_name'] ?? '').toString().compareTo((b['profiles']?['full_name'] ?? '').toString()),
        cellBuilder: (_, tx, __, pal) => adminExcelText((tx['profiles']?['full_name'] ?? 'Guest User').toString(), color: pal.titleColor, weight: FontWeight.w600),
      ),
      AdminExcelColumn(
        key: 'contact',
        label: 'Phone / Email',
        defaultWidth: 170,
        minWidth: 110,
        cellBuilder: (_, tx, __, pal) {
          final ph = tx['profiles']?['phone']?.toString() ?? '';
          final em = tx['profiles']?['email']?.toString() ?? '';
          return adminExcelText(ph.isNotEmpty ? ph : (em.isNotEmpty ? em : 'N/A'), color: pal.mutedColor);
        },
      ),
      AdminExcelColumn(
        key: 'title',
        label: 'Service / Title',
        defaultWidth: 230,
        minWidth: 130,
        comparator: (a, b) => (a['title'] ?? '').toString().compareTo((b['title'] ?? '').toString()),
        cellBuilder: (_, tx, __, pal) => adminExcelText((tx['title'] ?? 'Transaction').toString(), color: pal.titleColor),
      ),
      AdminExcelColumn(
        key: 'reference',
        label: 'Reference',
        defaultWidth: 160,
        minWidth: 100,
        comparator: (a, b) => (a['reference'] ?? '').toString().compareTo((b['reference'] ?? '').toString()),
        cellBuilder: (_, tx, __, pal) => adminExcelText((tx['reference'] ?? 'N/A').toString(), color: pal.mutedColor, monospace: true, fontSize: 11.5),
      ),
      AdminExcelColumn(
        key: 'provider',
        label: 'Provider',
        defaultWidth: 120,
        minWidth: 85,
        comparator: (a, b) => (a['provider'] ?? '').toString().compareTo((b['provider'] ?? '').toString()),
        cellBuilder: (_, tx, __, pal) => adminExcelText((tx['provider'] ?? 'System').toString(), color: pal.mutedColor),
      ),
      AdminExcelColumn(
        key: 'category',
        label: 'Category',
        defaultWidth: 100,
        minWidth: 78,
        comparator: (a, b) => (a['category'] ?? '').toString().compareTo((b['category'] ?? '').toString()),
        cellBuilder: (_, tx, __, pal) => adminExcelText((tx['category'] ?? 'bills').toString().toUpperCase(), color: pal.mutedColor, fontSize: 11),
      ),
      AdminExcelColumn(
        key: 'amount',
        label: 'Amount',
        defaultWidth: 135,
        minWidth: 96,
        align: TextAlign.right,
        comparator: (a, b) => ((a['amount'] as num?)?.toDouble() ?? 0).compareTo((b['amount'] as num?)?.toDouble() ?? 0),
        cellBuilder: (_, tx, __, pal) {
          final amt = (tx['amount'] as num?)?.toDouble() ?? 0.0;
          final status = (tx['status'] ?? '').toString().toLowerCase();
          final isCredit = amt > 0;
          final textColor = (status == 'failed' || status == 'cancelled')
              ? pal.mutedColor
              : (status == 'locked' ? pal.blueMuted : (isCredit ? pal.emerald : pal.redMuted));
          return adminExcelText(
            '${isCredit ? '+' : '-'}${CurrencyFormatter.format(amt.abs())}',
            color: textColor,
            weight: FontWeight.w700,
            tabular: true,
            align: TextAlign.right,
          );
        },
      ),
      AdminExcelColumn(
        key: 'status',
        label: 'Status',
        defaultWidth: 112,
        minWidth: 86,
        align: TextAlign.center,
        comparator: (a, b) => (a['status'] ?? '').toString().compareTo((b['status'] ?? '').toString()),
        cellBuilder: (_, tx, __, pal) {
          final s = (tx['status'] ?? 'pending').toString().toLowerCase();
          final refunded = _isAlreadyRefunded(tx);
          final isCredit = ((tx['amount'] as num?)?.toDouble() ?? 0.0) > 0;
          final isBudget = (tx['category'] ?? '').toString().toLowerCase() == 'budget';
          final isRefundTx = (tx['reference'] ?? '').toString().startsWith('REFUND-');
          if (refunded) {
            return adminExcelPill('REFUNDED', pal.blueMuted);
          }
          if (s == 'failed' && !isCredit && !isBudget && !isRefundTx) {
            return adminExcelPill('FAILED • REFUND', pal.redMuted);
          }
          final color = s == 'success'
              ? pal.emerald
              : (s == 'pending'
                  ? pal.amberMuted
                  : (s == 'locked'
                      ? pal.blueMuted
                      : (s == 'cancelled' ? pal.mutedColor : pal.redMuted)));
          return adminExcelPill(s.toUpperCase(), color);
        },
      ),
      AdminExcelColumn(
        key: 'date',
        label: 'Date',
        defaultWidth: 142,
        minWidth: 110,
        comparator: (a, b) => (a['created_at'] ?? '').toString().compareTo((b['created_at'] ?? '').toString()),
        cellBuilder: (_, tx, __, pal) => adminExcelText(_formatDate(tx['created_at']), color: pal.mutedColor, fontSize: 11.5, tabular: true),
      ),
    ];

    return Container(
      color: p.bg,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Contextual KPI Cards Row
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 720;
              final cards = [
                AdminMetricCard(
                  title: 'COMPLETED VOLUME',
                  value: CurrencyFormatter.format(completedVolume),
                  subtitle: 'Excl. failed & locked escrow',
                  icon: LucideIcons.dollarSign,
                  accentColor: p.mutedColor,
                  isDark: isDark,
                ),
                AdminMetricCard(
                  title: 'NET ADMIN PROFIT',
                  value: CurrencyFormatter.format(totalNetProfit),
                  subtitle: 'Realized ledger margin',
                  icon: LucideIcons.trendingUp,
                  accentColor: p.emerald,
                  isDark: isDark,
                ),
                AdminMetricCard(
                  title: 'BILL SUCCESS RATE',
                  value: billTxs.isNotEmpty ? '${successRate.toStringAsFixed(1)}%' : '—',
                  subtitle: '$billSuccessCount/${billTxs.length} bill attempts',
                  icon: LucideIcons.checkCircle2,
                  accentColor: p.purpleMuted,
                  isDark: isDark,
                ),
                AdminMetricCard(
                  title: 'ISSUES & ESCROW',
                  value: '$pendingFailedCount issues',
                  subtitle: '$lockedCount locked • $pendingCount pending',
                  icon: LucideIcons.alertTriangle,
                  accentColor: p.amberMuted,
                  isDark: isDark,
                ),
              ];
              if (narrow) {
                return GridView.count(
                  crossAxisCount: 2,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  childAspectRatio: 2.3,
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

          if (widget.selectedUserForTx != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: p.headerBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.gridColor),
              ),
              child: Row(
                children: [
                  Icon(LucideIcons.userCheck, size: 16, color: p.emerald),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Filtered by user: ${widget.selectedUserForTx!['full_name'] ?? 'User'} (${widget.selectedUserForTx!['phone'] ?? widget.selectedUserForTx!['email'] ?? ''})',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.titleColor),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: widget.onClearUserFilter,
                    icon: Icon(LucideIcons.x, size: 14, color: p.redMuted),
                    label: Text('Clear', style: TextStyle(color: p.redMuted, fontSize: 12)),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 10),

          // Compact Filter Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.gridColor),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AdminDateRangeButton(
                  selection: _dateRange,
                  palette: p,
                  onChanged: (next) => setState(() => _dateRange = next),
                ),
                adminTableSearchField(
                  controller: _searchController,
                  hint: 'Search user, ref ID, service...',
                  p: p,
                  width: 260,
                  onChanged: () => setState(() {}),
                ),
                adminFilterDropdown<String>(
                  label: 'Category',
                  value: _txSelectedCategory,
                  width: 140,
                  p: p,
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All Categories')),
                    DropdownMenuItem(value: 'bills', child: Text('Bills')),
                    DropdownMenuItem(value: 'wallet', child: Text('Wallet')),
                    DropdownMenuItem(value: 'transfers', child: Text('Transfers')),
                    DropdownMenuItem(value: 'budget', child: Text('Budget Escrow')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _txSelectedCategory = v);
                  },
                ),
                adminFilterDropdown<String>(
                  label: 'Status',
                  value: _txSelectedStatus,
                  width: 132,
                  p: p,
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All Statuses')),
                    DropdownMenuItem(value: 'success', child: Text('Success')),
                    DropdownMenuItem(value: 'pending', child: Text('Pending')),
                    DropdownMenuItem(value: 'locked', child: Text('Locked')),
                    DropdownMenuItem(value: 'cancelled', child: Text('Cancelled')),
                    DropdownMenuItem(value: 'failed', child: Text('Failed')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _txSelectedStatus = v);
                  },
                ),
                ElevatedButton.icon(
                  onPressed: widget.isLoadingTransactions ? null : widget.onRefresh,
                  icon: const Icon(LucideIcons.refreshCw, size: 14),
                  label: const Text('Refresh', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    minimumSize: const Size(0, 38),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // Full-space Excel Table
          Expanded(
            child: AdminExcelTable<Map<String, dynamic>>(
              columns: columns,
              rows: filteredTx,
              isLoading: widget.isLoadingTransactions,
              loadingText: 'Loading system transactions...',
              emptyText: 'No transactions match the selected filters.',
              initialSortKey: 'date',
              initialSortAsc: false,
              onRowTap: (tx) => _showTransactionDetailsModal(context, tx, p),
              footerSummary: '${filteredTx.length} of $totalTransactionsCount transactions (${_dateRange.displayLabel})  •  $pendingFailedCount pending/failed',
              footerHint: 'Tap any row to inspect/refund • Drag column edges to resize',
            ),
          ),
        ],
      ),
    );
  }

  void _showTransactionDetailsModal(BuildContext context, Map<String, dynamic> tx, AdminTablePalette p) {
    final amt = (tx['amount'] as num?)?.toDouble() ?? 0.0;
    final isCredit = amt > 0;
    final categoryStr = (tx['category'] ?? '').toString().toLowerCase();
    final isBudgetRow = categoryStr == 'budget';
    final linkedBudget = isBudgetRow ? _findLinkedBudget(tx) : null;
    final vendorRef = (tx['vendor_reference'] ?? '').toString().trim();
    final isRefunded = _isAlreadyRefunded(tx);
    final isRefundTx = (tx['reference'] ?? '').toString().startsWith('REFUND-');
    final statusStr = (tx['status'] ?? 'pending').toString().toLowerCase();
    final canRefund = !isBudgetRow && !isCredit && !isRefundTx && !isRefunded && statusStr != 'cancelled';
    final statusColor = isRefunded
        ? p.blueMuted
        : (statusStr == 'success'
            ? p.emerald
            : (statusStr == 'pending'
                ? p.amberMuted
                : (statusStr == 'locked'
                    ? p.blueMuted
                    : (statusStr == 'cancelled' ? p.mutedColor : p.redMuted))));

    showDialog(
      context: context,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.gridColor)),
        backgroundColor: p.surface,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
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
                          Text(tx['title'] ?? 'Transaction Details',
                              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: p.titleColor)),
                          const SizedBox(height: 2),
                          Text('Ref: ${tx['reference'] ?? 'N/A'}', style: TextStyle(color: p.mutedColor, fontSize: 12)),
                        ],
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(context), icon: Icon(LucideIcons.x, size: 18, color: p.mutedColor)),
                  ],
                ),
                const Divider(height: 24),
                _modalRow('User Name', tx['profiles']?['full_name'] ?? 'N/A', LucideIcons.user, p),
                _modalRow('User Phone', tx['profiles']?['phone'] ?? 'N/A', LucideIcons.phone, p),
                _modalRow('User Email', tx['profiles']?['email'] ?? 'N/A', LucideIcons.mail, p),
                _modalRow('Description', tx['subtitle'] ?? 'N/A', LucideIcons.fileText, p),
                _modalRow('Provider', tx['provider'] ?? 'ClubKonnect', LucideIcons.server, p),
                _modalRow(
                  'Amount',
                  '${isCredit ? '+' : '-'}${CurrencyFormatter.format(amt.abs())}',
                  LucideIcons.wallet,
                  p,
                  valueColor: isCredit ? p.emerald : p.redMuted,
                  bold: true,
                ),
                _modalRow(
                  'Status',
                  isRefunded
                      ? '${statusStr.toUpperCase()} (REFUNDED)'
                      : (canRefund && statusStr == 'failed'
                          ? 'FAILED (NOT REFUNDED)'
                          : statusStr.toUpperCase()),
                  LucideIcons.info,
                  p,
                  valueColor: statusColor,
                  bold: true,
                ),
                _modalRow('Created At', _formatDate(tx['created_at']), LucideIcons.clock, p),
                if (isBudgetRow) ...[
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.blueMuted.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.blueMuted.withValues(alpha: 0.25)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (linkedBudget != null) ...[
                          _modalRow(
                            'Scheduled Run',
                            linkedBudget['next_run_date'] != null
                                ? _formatDateTimeReadable(linkedBudget['next_run_date'])
                                : 'Manual Reservation (no schedule)',
                            LucideIcons.calendarClock,
                            p,
                            valueColor: p.blueMuted,
                            bold: true,
                          ),
                          _modalRow(
                            'Frequency',
                            (linkedBudget['frequency'] ?? 'one_time').toString().replaceAll('_', ' ').toUpperCase(),
                            LucideIcons.repeat,
                            p,
                          ),
                          if ((linkedBudget['target'] ?? '').toString().isNotEmpty)
                            _modalRow(
                              'Destination',
                              '${(linkedBudget['provider_name'] ?? '').toString().toUpperCase()} (${linkedBudget['target']})',
                              LucideIcons.target,
                              p,
                            ),
                          _modalRow(
                            'Budget Status',
                            '${(linkedBudget['status'] ?? 'active').toString().toUpperCase()} • Remaining: ${CurrencyFormatter.format((linkedBudget['amount'] as num?)?.toDouble() ?? 0.0)}',
                            LucideIcons.lock,
                            p,
                          ),
                          const SizedBox(height: 4),
                        ],
                        Text(
                          statusStr == 'locked'
                              ? 'Unfulfilled escrow hold: funds stay in user liability until the subscription executes or the user unlocks the budget.'
                              : 'Budget escrow record. Excluded from completed sales volume and vending success rate.',
                          style: TextStyle(fontSize: 11.5, color: p.titleColor),
                        ),
                      ],
                    ),
                  ),
                ],
                const Divider(height: 24),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    if (!isBudgetRow && statusStr == 'pending' && vendorRef.isNotEmpty && widget.onRequeryTransaction != null)
                      ElevatedButton.icon(
                        onPressed: () async {
                          Navigator.pop(context);
                          final res = await widget.onRequeryTransaction!(vendorRef);
                          await widget.onRefresh();
                          if (mounted) {
                            final st = (res?['status'] ?? 'checked').toString().toUpperCase();
                            final remark = (res?['remark'] ?? '').toString();
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: Text(remark.isNotEmpty ? 'Requery: $st — $remark' : 'Requery completed: $st'),
                                backgroundColor: st == 'SUCCESS' ? AppColors.successGreen : AppColors.primaryForest,
                              ),
                            );
                          }
                        },
                        icon: const Icon(LucideIcons.refreshCw, size: 14),
                        label: const Text('Requery Now'),
                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
                      ),
                    if (canRefund) ...[
                      ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                          showDialog(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Confirm Refund'),
                              content: Text('Refund ${CurrencyFormatter.format(amt.abs())} to this user?'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                                ElevatedButton(
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    widget.onRefundTransaction(tx);
                                  },
                                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.errorRed, foregroundColor: Colors.white),
                                  child: const Text('Confirm Refund'),
                                ),
                              ],
                            ),
                          );
                        },
                        icon: const Icon(LucideIcons.undo, size: 14),
                        label: const Text('Issue Refund'),
                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.errorRed, foregroundColor: Colors.white),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (!isBudgetRow && statusStr == 'pending') ...[
                      ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                          widget.onUpdateStatus(tx['id'].toString(), 'success');
                        },
                        icon: const Icon(LucideIcons.checkCircle, size: 14),
                        label: const Text('Mark Success'),
                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
                      ),
                      const SizedBox(width: 8),
                    ],
                    TextButton(onPressed: () => Navigator.pop(context), child: Text('Close', style: TextStyle(color: p.mutedColor))),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _modalRow(String label, String value, IconData icon, AdminTablePalette p,
      {Color? valueColor, bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, size: 14, color: p.mutedColor),
          const SizedBox(width: 8),
          SizedBox(width: 110, child: Text(label, style: TextStyle(fontSize: 12, color: p.mutedColor))),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                color: valueColor ?? p.titleColor,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
