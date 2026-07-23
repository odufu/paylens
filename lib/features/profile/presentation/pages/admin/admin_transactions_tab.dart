import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'admin_shared_widgets.dart';

/// Transactions Tab — full audit ledger with search/filter/refund actions.
class AdminTransactionsTab extends StatefulWidget {
  final List<Map<String, dynamic>> systemTransactions;
  final bool isLoadingTransactions;
  final Map<String, dynamic>? selectedUserForTx;
  final Future<void> Function() onRefresh;
  final Future<void> Function(String txId, String newStatus) onUpdateStatus;
  final Future<void> Function(Map<String, dynamic> tx) onRefundTransaction;
  final void Function() onClearUserFilter;

  const AdminTransactionsTab({
    super.key,
    required this.systemTransactions,
    required this.isLoadingTransactions,
    required this.selectedUserForTx,
    required this.onRefresh,
    required this.onUpdateStatus,
    required this.onRefundTransaction,
    required this.onClearUserFilter,
  });

  @override
  State<AdminTransactionsTab> createState() => _AdminTransactionsTabState();
}

class _AdminTransactionsTabState extends State<AdminTransactionsTab> {
  String _txSearchQuery = '';
  String _txSelectedCategory = 'All';
  String _txSelectedStatus = 'All';

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Business KPI Computations
    final totalTransactionsCount = widget.systemTransactions.length;
    final totalGrossVolume = widget.systemTransactions.fold<double>(
      0.0,
      (sum, tx) => sum + ((tx['amount'] as num?)?.abs().toDouble() ?? 0.0),
    );

    final totalNetProfit = widget.systemTransactions.fold<double>(0.0, (sum, tx) {
      final List<dynamic> settleList = tx['settlement_ledger'] is List ? tx['settlement_ledger'] : [];
      final Map<String, dynamic>? settle = settleList.isNotEmpty ? settleList.first : null;
      final double? profit = settle?['net_profit'] != null ? (settle!['net_profit'] as num).toDouble() : null;
      return sum + (profit ?? 0.0);
    });

    final successCount = widget.systemTransactions
        .where((tx) => (tx['status'] ?? '').toString().toLowerCase() == 'success')
        .length;
    final successRate = totalTransactionsCount > 0 ? (successCount / totalTransactionsCount) * 100.0 : 0.0;
    final pendingFailedCount = widget.systemTransactions.where((tx) {
      final s = (tx['status'] ?? '').toString().toLowerCase();
      return s == 'pending' || s == 'failed';
    }).length;

    // Filter Logic
    final filteredTx = widget.systemTransactions.where((tx) {
      if (widget.selectedUserForTx != null) {
        final profileId = tx['user_id'] ?? tx['profile_id'] ?? tx['profiles']?['id'];
        final profileEmail = (tx['profiles']?['email'] ?? '').toString().toLowerCase();
        final selectedEmail = (widget.selectedUserForTx!['email'] ?? '').toString().toLowerCase();
        final selectedId = (widget.selectedUserForTx!['id'] ?? '').toString();
        final matchesUser = (profileId != null && profileId.toString() == selectedId) ||
            (profileEmail.isNotEmpty && profileEmail == selectedEmail);
        if (!matchesUser) return false;
      }

      final query = _txSearchQuery.toLowerCase();
      final title = (tx['title'] ?? '').toString().toLowerCase();
      final subtitle = (tx['subtitle'] ?? '').toString().toLowerCase();
      final ref = (tx['reference'] ?? '').toString().toLowerCase();
      final fullName = (tx['profiles']?['full_name'] ?? '').toString().toLowerCase();
      final email = (tx['profiles']?['email'] ?? '').toString().toLowerCase();
      final matchesQuery = query.isEmpty ||
          title.contains(query) || subtitle.contains(query) || ref.contains(query) ||
          fullName.contains(query) || email.contains(query);

      final category = (tx['category'] ?? '').toString().toLowerCase();
      final matchesCategory = _txSelectedCategory == 'All' || category == _txSelectedCategory.toLowerCase();

      final status = (tx['status'] ?? '').toString().toLowerCase();
      final matchesStatus = _txSelectedStatus == 'All' || status == _txSelectedStatus.toLowerCase();

      return matchesQuery && matchesCategory && matchesStatus;
    }).toList();

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      color: AppColors.primaryForest,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Active User Filter Banner
            if (widget.selectedUserForTx != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.primaryForest.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.primaryForest.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(LucideIcons.userCheck, size: 18, color: AppColors.primaryForest),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Filtered by User: ${widget.selectedUserForTx!['full_name'] ?? 'User'}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryForest,
                            ),
                          ),
                          Text(
                            widget.selectedUserForTx!['email'] ?? '',
                            style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
                          ),
                        ],
                      ),
                    ),
                    InkWell(
                      onTap: widget.onClearUserFilter,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: AppColors.errorRed.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(LucideIcons.x, size: 16, color: AppColors.errorRed),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],

            // Title & Count
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'All System Transactions & Financial Ledger',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : AppColors.textDark,
                  ),
                ),
                Text(
                  '${filteredTx.length} Items Filtered',
                  style: const TextStyle(fontSize: 12, color: AppColors.textGrey, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Business KPI Cards
            Row(
              children: [
                Expanded(child: AdminMetricCard(title: 'GROSS VOLUME', value: CurrencyFormatter.format(totalGrossVolume), icon: LucideIcons.dollarSign, accentColor: AppColors.primaryForest, isDark: isDark)),
                const SizedBox(width: 12),
                Expanded(child: AdminMetricCard(title: 'NET ADMIN PROFIT', value: CurrencyFormatter.format(totalNetProfit), icon: LucideIcons.trendingUp, accentColor: AppColors.successGreen, isDark: isDark)),
                const SizedBox(width: 12),
                Expanded(child: AdminMetricCard(title: 'HEALTH RATE', value: '${successRate.toStringAsFixed(1)}%', icon: LucideIcons.checkCircle2, accentColor: Colors.purple, isDark: isDark)),
                const SizedBox(width: 12),
                Expanded(child: AdminMetricCard(title: 'PENDING / ISSUES', value: '$pendingFailedCount items', icon: LucideIcons.alertTriangle, accentColor: Colors.orange, isDark: isDark)),
              ],
            ),
            const SizedBox(height: 16),

            // Search Bar
            TextField(
              onChanged: (val) => setState(() => _txSearchQuery = val),
              decoration: InputDecoration(
                hintText: 'Search by user name, email, ref ID, service title...',
                prefixIcon: const Icon(LucideIcons.search, size: 20),
                filled: true,
                fillColor: isDark ? Colors.white.withValues(alpha: 0.03) : Colors.black.withValues(alpha: 0.02),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 16),
              ),
            ),
            const SizedBox(height: 16),

            // Category Filter Chips
            Row(
              children: [
                const Text('Category:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textGrey)),
                const SizedBox(width: 8),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: ['All', 'bills', 'wallet', 'transfer', 'budget'].map((cat) {
                        final isSelected = _txSelectedCategory == cat;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6.0),
                          child: ChoiceChip(
                            label: Text(cat == 'All' ? 'ALL' : cat.toUpperCase()),
                            selected: isSelected,
                            onSelected: (_) => setState(() => _txSelectedCategory = cat),
                            selectedColor: AppColors.primaryForest.withValues(alpha: 0.15),
                            labelStyle: TextStyle(
                              color: isSelected ? AppColors.primaryForest : (isDark ? Colors.white70 : AppColors.textDark),
                              fontSize: 11, fontWeight: FontWeight.bold,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Status Filter Chips
            Row(
              children: [
                const Text('Status:     ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textGrey)),
                const SizedBox(width: 8),
                ...['All', 'success', 'pending', 'failed'].map((status) {
                  final isSelected = _txSelectedStatus == status;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6.0),
                    child: ChoiceChip(
                      label: Text(status.toUpperCase()),
                      selected: isSelected,
                      onSelected: (_) => setState(() => _txSelectedStatus = status),
                      selectedColor: AppColors.primaryForest.withValues(alpha: 0.15),
                      labelStyle: TextStyle(
                        color: isSelected ? AppColors.primaryForest : (isDark ? Colors.white70 : AppColors.textDark),
                        fontSize: 11, fontWeight: FontWeight.bold,
                      ),
                    ),
                  );
                }),
              ],
            ),
            const SizedBox(height: 16),

            // Transactions Table
            if (widget.isLoadingTransactions)
              const Center(child: Padding(padding: EdgeInsets.all(48.0), child: CircularProgressIndicator(color: AppColors.primaryForest)))
            else if (filteredTx.isEmpty)
              const Center(child: Padding(padding: EdgeInsets.all(48.0), child: Text('No transactions matching search criteria found.', style: TextStyle(color: AppColors.textGrey))))
            else
              Container(
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF161E1A) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: isDark ? Colors.white10 : Colors.grey.shade200),
                ),
                child: Column(
                  children: [
                    // Header Row
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.03),
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                      ),
                      child: Row(
                        children: [
                          _headerText('USER', isDark, flex: 3),
                          _headerText('SERVICE / DETAILS', isDark, flex: 3),
                          _headerText('AMOUNT', isDark, flex: 2),
                          _headerText('STATUS', isDark, flex: 2),
                          _headerText('ACTIONS', isDark, flex: 1),
                        ],
                      ),
                    ),
                    // Table Rows
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: filteredTx.length,
                      separatorBuilder: (context, index) => Divider(height: 1, color: isDark ? Colors.white10 : Colors.grey.shade200),
                      itemBuilder: (context, index) {
                        final tx = filteredTx[index];
                        final isCredit = (tx['amount'] as num) > 0;
                        final statusStr = (tx['status'] ?? 'pending').toString().toLowerCase();
                        Color statusColor = AppColors.successGreen;
                        if (statusStr == 'pending') statusColor = Colors.orange;
                        if (statusStr == 'failed') statusColor = AppColors.errorRed;

                        return InkWell(
                          onTap: () => _showTransactionDetailsModal(context, tx, isDark),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            child: Row(
                              children: [
                                Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(tx['profiles']?['full_name'] ?? 'Guest User', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: isDark ? Colors.white : AppColors.textDark), maxLines: 1, overflow: TextOverflow.ellipsis),
                                  const SizedBox(height: 2),
                                  Text(tx['profiles']?['email'] ?? 'N/A', style: const TextStyle(fontSize: 10, color: AppColors.textGrey), maxLines: 1, overflow: TextOverflow.ellipsis),
                                ])),
                                Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(tx['title'] ?? 'Transaction', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: isDark ? Colors.white : AppColors.textDark), maxLines: 1, overflow: TextOverflow.ellipsis),
                                  const SizedBox(height: 2),
                                  Text('Ref: ${tx['reference'] ?? 'N/A'}', style: const TextStyle(fontSize: 10, color: AppColors.textGrey), maxLines: 1, overflow: TextOverflow.ellipsis),
                                ])),
                                Expanded(flex: 2, child: Text(
                                  '${isCredit ? '+' : '-'}${CurrencyFormatter.format((tx['amount'] as num).abs().toDouble())}',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: isCredit ? AppColors.successGreen : AppColors.errorRed),
                                )),
                                Expanded(flex: 2, child: Row(children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
                                    child: Text(statusStr.toUpperCase(), style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: statusColor)),
                                  ),
                                ])),
                                Expanded(flex: 1, child: IconButton(
                                  icon: const Icon(LucideIcons.fileText, size: 16),
                                  color: AppColors.primaryForest,
                                  tooltip: 'View Financial Breakdown',
                                  onPressed: () => _showTransactionDetailsModal(context, tx, isDark),
                                )),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _headerText(String text, bool isDark, {int flex = 1}) {
    return Expanded(
      flex: flex,
      child: Text(
        text,
        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: isDark ? Colors.white70 : AppColors.textGrey),
      ),
    );
  }

  void _showTransactionDetailsModal(BuildContext context, Map<String, dynamic> tx, bool isDark) {
    final isCredit = (tx['amount'] as num) > 0;
    final statusStr = (tx['status'] ?? 'pending').toString().toLowerCase();
    Color statusColor = AppColors.successGreen;
    if (statusStr == 'pending') statusColor = Colors.orange;
    if (statusStr == 'failed') statusColor = AppColors.errorRed;

    showDialog(
      context: context,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        backgroundColor: isDark ? const Color(0xFF161E1A) : Colors.white,
        child: Container(
          width: MediaQuery.of(context).size.width * 0.9,
          height: MediaQuery.of(context).size.height * 0.85,
          padding: const EdgeInsets.all(24.0),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tx['title'] ?? 'Transaction Details', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                      const SizedBox(height: 4),
                      Text('Ref: ${tx['reference'] ?? 'N/A'}', style: const TextStyle(color: AppColors.textGrey, fontSize: 12)),
                    ])),
                    IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(LucideIcons.x)),
                  ],
                ),
                const Divider(height: 24),
                _buildModalSectionTitle('GENERAL INFORMATION'),
                const SizedBox(height: 8),
                _buildModalInfoRow('User Name', tx['profiles']?['full_name'] ?? 'N/A', LucideIcons.user),
                _buildModalInfoRow('User Email', tx['profiles']?['email'] ?? 'N/A', LucideIcons.mail),
                _buildModalInfoRow('Description', tx['subtitle'] ?? 'N/A', LucideIcons.fileText),
                _buildModalInfoRow('Gateway Provider', tx['provider'] ?? 'ClubKonnect', LucideIcons.server),
                _buildModalInfoRow(
                  'Amount',
                  (isCredit ? '+' : '-') + CurrencyFormatter.format((tx['amount'] as num).abs().toDouble()),
                  LucideIcons.wallet,
                  valueColor: isCredit ? AppColors.successGreen : AppColors.errorRed,
                  valueFontWeight: FontWeight.bold,
                ),
                _buildModalInfoRow('Current Status', statusStr.toUpperCase(), LucideIcons.info, valueColor: statusColor, valueFontWeight: FontWeight.bold),
                const Divider(height: 24),
                _buildModalSectionTitle('ADMIN MANAGEMENT ACTIONS'),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  if (!isCredit && statusStr != 'failed')
                    ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        showDialog(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Confirm Refund'),
                            content: Text('Refund ₦${(tx['amount'] as num).abs()} to this user?'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                              ElevatedButton(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  widget.onRefundTransaction(tx);
                                },
                                style: ElevatedButton.styleFrom(backgroundColor: AppColors.errorRed),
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
                  if (statusStr == 'pending')
                    ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onUpdateStatus(tx['id'].toString(), 'success');
                      },
                      icon: const Icon(LucideIcons.checkCircle, size: 14),
                      label: const Text('Mark Success'),
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.successGreen, foregroundColor: Colors.white),
                    ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildModalSectionTitle(String title) => Text(
        title,
        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textGrey, letterSpacing: 0.5),
      );

  Widget _buildModalInfoRow(String label, String value, IconData icon,
      {Color? valueColor, FontWeight? valueFontWeight}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, size: 14, color: AppColors.textGrey),
          const SizedBox(width: 8),
          SizedBox(width: 110, child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textGrey))),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 13, fontWeight: valueFontWeight ?? FontWeight.normal, color: valueColor),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
