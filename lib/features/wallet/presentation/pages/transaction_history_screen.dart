import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';
import 'package:mspay/features/wallet/data/models/transaction_model.dart';
import 'package:mspay/features/wallet/presentation/pages/transaction_receipt_screen.dart';

class TransactionHistoryScreen extends StatefulWidget {
  const TransactionHistoryScreen({super.key});

  @override
  State<TransactionHistoryScreen> createState() =>
      _TransactionHistoryScreenState();
}

class _TransactionHistoryScreenState extends State<TransactionHistoryScreen> {
  String _activeCategoryFilter = 'All';
  String _activeStatusFilter = 'All';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  final List<String> _categoryFilters = ['All', 'Transfers', 'Bills', 'Wallet', 'Budget'];
  final List<String> _statusFilters = ['All', 'Success', 'Pending', 'Scheduled', 'Cancelled', 'Failed'];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<TransactionModel> _getFilteredTransactions(List<TransactionModel> allTxs) {
    return allTxs.where((tx) {
      // 1. Category filter
      bool matchesCategory = true;
      if (_activeCategoryFilter == 'Transfers') {
        matchesCategory = tx.category == TransactionCategory.transfers;
      } else if (_activeCategoryFilter == 'Bills') {
        matchesCategory = tx.category == TransactionCategory.bills;
      } else if (_activeCategoryFilter == 'Wallet') {
        matchesCategory = tx.category == TransactionCategory.wallet;
      } else if (_activeCategoryFilter == 'Budget') {
        matchesCategory = tx.category == TransactionCategory.budget;
      }

      // 2. Status filter
      bool matchesStatus = true;
      if (_activeStatusFilter == 'Success') {
        matchesStatus = tx.status == TransactionStatus.success;
      } else if (_activeStatusFilter == 'Pending') {
        matchesStatus = tx.status == TransactionStatus.pending;
      } else if (_activeStatusFilter == 'Scheduled' || _activeStatusFilter == 'Locked') {
        matchesStatus = tx.status == TransactionStatus.locked;
      } else if (_activeStatusFilter == 'Cancelled') {
        matchesStatus = tx.status == TransactionStatus.cancelled;
      } else if (_activeStatusFilter == 'Failed') {
        matchesStatus = tx.status == TransactionStatus.failed;
      }

      // 3. Search query filter
      bool matchesSearch = true;
      if (_searchQuery.isNotEmpty) {
        final query = _searchQuery.toLowerCase();
        final title = tx.title.toLowerCase();
        final subtitle = tx.subtitle.toLowerCase();
        final ref = tx.reference.toLowerCase();
        final vendorRef = (tx.vendorReference ?? '').toLowerCase();

        matchesSearch = title.contains(query) ||
            subtitle.contains(query) ||
            ref.contains(query) ||
            vendorRef.contains(query);
      }

      return matchesCategory && matchesStatus && matchesSearch;
    }).toList();
  }

  void _showTransactionDetail(BuildContext context, TransactionModel tx) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TransactionReceiptScreen(transaction: tx),
      ),
    );
  }


  String _categoryLabel(BuildContext context, String cat) {
    switch (cat) {
      case 'Transfers':
        return context.tr('cat_transfers');
      case 'Bills':
        return context.tr('cat_bills');
      case 'Wallet':
        return context.tr('cat_wallet');
      case 'Budget':
        return context.tr('cat_budget');
      default:
        return context.tr('all');
    }
  }

  String _statusChipLabel(BuildContext context, String st) {
    switch (st) {
      case 'Success':
        return context.tr('status_chip_success');
      case 'Pending':
        return context.tr('status_chip_pending');
      case 'Scheduled':
        return context.tr('status_chip_scheduled');
      case 'Cancelled':
        return context.tr('status_chip_cancelled');
      case 'Failed':
        return context.tr('status_chip_failed');
      default:
        return context.tr('status_chip_all');
    }
  }

  String _txStatusBadge(BuildContext context, TransactionStatus status) {
    switch (status) {
      case TransactionStatus.success:
        return context.tr('status_chip_success');
      case TransactionStatus.pending:
        return context.tr('status_chip_pending');
      case TransactionStatus.locked:
        return context.tr('status_chip_scheduled');
      case TransactionStatus.cancelled:
        return context.tr('status_chip_cancelled');
      case TransactionStatus.failed:
        return context.tr('status_chip_failed');
    }
  }

  @override
  Widget build(BuildContext context) {
    final walletProvider = Provider.of<WalletProvider>(context);
    final allTxs = walletProvider.transactions;
    final filteredTxs = _getFilteredTransactions(allTxs);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Calculate Inflow and Outflow metrics for filtered set
    final totalInflow = filteredTxs.where((t) => t.amount > 0).fold<double>(
      0.0,
      (sum, t) => sum + t.amount,
    );
    final totalOutflow = filteredTxs.where((t) => t.amount < 0).fold<double>(
      0.0,
      (sum, t) => sum + t.amount.abs(),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('transaction_history')),
        backgroundColor: AppColors.primaryForest,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.refreshCw, size: 20),
            onPressed: () => walletProvider.loadState(),
            tooltip: context.tr('refresh'),
          ),
        ],
      ),
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            children: [
              // Header Summary & Search Container
              Container(
                color: AppColors.primaryForest,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  children: [
                    // Financial Overview Mini Cards
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 14,
                                  backgroundColor: AppColors.successGreen.withValues(alpha: 0.2),
                                  child: const Icon(
                                    LucideIcons.arrowDownLeft,
                                    color: AppColors.accentLime,
                                    size: 16,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        context.tr('total_inflow'),
                                        style: const TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white70,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        CurrencyFormatter.format(totalInflow),
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 14,
                                  backgroundColor: AppColors.errorRed.withValues(alpha: 0.2),
                                  child: const Icon(
                                    LucideIcons.arrowUpRight,
                                    color: Colors.orangeAccent,
                                    size: 16,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        context.tr('total_outflow'),
                                        style: const TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white70,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        CurrencyFormatter.format(totalOutflow),
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Live Search Bar
                    TextField(
                      controller: _searchController,
                      onChanged: (val) {
                        setState(() {
                          _searchQuery = val;
                        });
                      },
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: context.tr('search_history_hint'),
                        hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.5)),
                        prefixIcon: const Icon(LucideIcons.search, color: Colors.white54, size: 18),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(LucideIcons.x, color: Colors.white54, size: 16),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() {
                                    _searchQuery = '';
                                  });
                                },
                              )
                            : null,
                        fillColor: Colors.white.withValues(alpha: 0.1),
                        filled: true,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Category Filters Horizontal Scroll
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _categoryFilters.map((filter) {
                          final bool isActive = _activeCategoryFilter == filter;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8.0),
                            child: InkWell(
                              onTap: () {
                                setState(() {
                                  _activeCategoryFilter = filter;
                                });
                              },
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: isActive
                                      ? AppColors.accentLime
                                      : Colors.white.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Text(
                                  _categoryLabel(context, filter),
                                  style: TextStyle(
                                    color: isActive ? AppColors.textDark : Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Status Filters Horizontal Scroll
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _statusFilters.map((st) {
                          final bool isActive = _activeStatusFilter == st;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8.0),
                            child: InkWell(
                              onTap: () {
                                setState(() {
                                  _activeStatusFilter = st;
                                });
                              },
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: isActive
                                      ? Colors.white
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isActive
                                        ? Colors.white
                                        : Colors.white30,
                                  ),
                                ),
                                child: Text(
                                  _statusChipLabel(context, st),
                                  style: TextStyle(
                                    color: isActive
                                        ? AppColors.primaryForest
                                        : Colors.white70,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 9,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),

              // Chronological Transactions Feed
              Expanded(
                child: RefreshIndicator(
                  color: AppColors.primaryForest,
                  onRefresh: () => walletProvider.loadState(),
                  child: filteredTxs.isEmpty
                      ? ListView(
                          children: [
                            SizedBox(
                              height: MediaQuery.of(context).size.height * 0.2,
                            ),
                            Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  LucideIcons.fileSearch,
                                  color: Colors.grey.shade400,
                                  size: 48,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  context.tr('no_matching_tx'),
                                  style: TextStyle(
                                    color: isDark
                                        ? Colors.white70
                                        : Colors.grey.shade600,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  context.tr('no_matching_tx_sub'),
                                  style: const TextStyle(
                                    color: AppColors.textGrey,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: filteredTxs.length,
                          itemBuilder: (context, index) {
                            final tx = filteredTxs[index];

                            bool showDateHeader = false;
                            if (index == 0) {
                              showDateHeader = true;
                            } else {
                              final prevTx = filteredTxs[index - 1];
                              if (tx.date.day != prevTx.date.day ||
                                  tx.date.month != prevTx.date.month ||
                                  tx.date.year != prevTx.date.year) {
                                showDateHeader = true;
                              }
                            }

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (showDateHeader) _buildDateHeader(tx.date),
                                _buildTransactionTile(context, tx, isDark),
                              ],
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDateHeader(DateTime date) {
    final now = DateTime.now();
    String formattedDate = '';

    if (date.day == now.day &&
        date.month == now.month &&
        date.year == now.year) {
      formattedDate = context.tr('today');
    } else if (date.day == now.day - 1 &&
        date.month == now.month &&
        date.year == now.year) {
      formattedDate = context.tr('yesterday');
    } else {
      formattedDate = DateFormat('MMMM dd, yyyy').format(date).toUpperCase();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 16.0, bottom: 8.0, left: 4.0),
      child: Row(
        children: [
          Text(
            formattedDate,
            style: const TextStyle(
              color: AppColors.textGrey,
              fontWeight: FontWeight.bold,
              fontSize: 11,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Divider(
              color: Colors.grey.withValues(alpha: 0.2),
              thickness: 1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTransactionTile(
    BuildContext context,
    TransactionModel tx,
    bool isDark,
  ) {
    final isCredit = tx.amount > 0;

    IconData itemIcon = LucideIcons.receipt;
    Color iconBgColor = AppColors.primaryForest.withValues(alpha: 0.1);
    Color iconColor = AppColors.primaryForest;

    final lowerTitle = tx.title.toLowerCase();
    if (lowerTitle.contains('dstv') ||
        lowerTitle.contains('gotv') ||
        lowerTitle.contains('startimes') ||
        lowerTitle.contains('cable')) {
      itemIcon = LucideIcons.tv;
      iconBgColor = Colors.purple.withValues(alpha: 0.1);
      iconColor = Colors.purple;
    } else if (lowerTitle.contains('airtime') ||
        lowerTitle.contains('data') ||
        lowerTitle.contains('sme')) {
      itemIcon = LucideIcons.smartphone;
      iconBgColor = Colors.blue.withValues(alpha: 0.1);
      iconColor = Colors.blue;
    } else if (lowerTitle.contains('electricity') || lowerTitle.contains('meter')) {
      itemIcon = LucideIcons.zap;
      iconBgColor = Colors.orange.withValues(alpha: 0.1);
      iconColor = Colors.orange;
    } else if (lowerTitle.contains('funding') || isCredit) {
      itemIcon = LucideIcons.wallet;
      iconBgColor = AppColors.successGreen.withValues(alpha: 0.1);
      iconColor = AppColors.successGreen;
    } else if (tx.category == TransactionCategory.budget || lowerTitle.contains('budget')) {
      itemIcon = tx.status == TransactionStatus.locked ? LucideIcons.calendarClock : LucideIcons.walletCards;
      iconBgColor = const Color(0xFF3B82F6).withValues(alpha: 0.12);
      iconColor = isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
    } else if (lowerTitle.contains('transfer')) {
      itemIcon = LucideIcons.send;
      iconBgColor = Colors.indigo.withValues(alpha: 0.1);
      iconColor = Colors.indigo;
    }

    Color statusColor = AppColors.successGreen;
    if (tx.status == TransactionStatus.pending) statusColor = Colors.orange;
    if (tx.status == TransactionStatus.locked) {
      statusColor = isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
    }
    if (tx.status == TransactionStatus.cancelled) statusColor = AppColors.textGrey;
    if (tx.status == TransactionStatus.failed) statusColor = AppColors.errorRed;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161E1A) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.06)
              : Colors.grey.shade200,
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        onTap: () => _showTransactionDetail(context, tx),
        leading: CircleAvatar(
          radius: 20,
          backgroundColor: iconBgColor,
          child: Icon(itemIcon, color: iconColor, size: 18),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                tx.title,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: isDark ? Colors.white : AppColors.textDark,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                _txStatusBadge(context, tx.status),
                style: TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.bold,
                  color: statusColor,
                ),
              ),
            ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4.0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tx.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
                ),
              ),
              Text(
                DateFormat('hh:mm a').format(tx.date),
                style: const TextStyle(fontSize: 10, color: AppColors.textGrey),
              ),
            ],
          ),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '${isCredit ? '+' : '-'}${CurrencyFormatter.format(tx.amount.abs())}',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: isCredit
                    ? AppColors.successGreen
                    : (isDark ? Colors.white : AppColors.textDark),
              ),
            ),
            const SizedBox(height: 2),
            InkWell(
              onTap: () {
                Clipboard.setData(ClipboardData(text: tx.reference));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(context.trRead('ref_copied')),
                    backgroundColor: AppColors.primaryForest,
                    duration: const Duration(seconds: 2),
                  ),
                );
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    context.tr('copy_ref'),
                    style: const TextStyle(
                      fontSize: 9,
                      color: AppColors.primaryForest,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 2),
                  const Icon(
                    LucideIcons.copy,
                    size: 10,
                    color: AppColors.primaryForest,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
