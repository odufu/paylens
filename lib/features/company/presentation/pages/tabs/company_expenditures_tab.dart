import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/utils/currency_formatter.dart';

class CompanyExpendituresTab extends StatefulWidget {
  final List<Map<String, dynamic>> transactions;
  final bool isDark;
  final void Function(Map<String, dynamic> tx) onTapTransaction;

  const CompanyExpendituresTab({
    super.key,
    required this.transactions,
    required this.isDark,
    required this.onTapTransaction,
  });

  @override
  State<CompanyExpendituresTab> createState() => _CompanyExpendituresTabState();
}

class _CompanyExpendituresTabState extends State<CompanyExpendituresTab> {
  final _searchCtrl = TextEditingController();
  String _range = '30d';
  String _category = 'All';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  DateTime? _rangeCutoff() {
    final now = DateTime.now();
    switch (_range) {
      case 'today':
        return DateTime(now.year, now.month, now.day);
      case '7d':
        return now.subtract(const Duration(days: 7));
      case '30d':
        return now.subtract(const Duration(days: 30));
      case 'month':
        return DateTime(now.year, now.month, 1);
      default:
        return null;
    }
  }

  String _serviceTag(Map<String, dynamic> tx) {
    final text = '${tx['title'] ?? ''} ${tx['subtitle'] ?? ''}'.toLowerCase();
    final cat = (tx['category'] ?? '').toString().toLowerCase();
    if (cat == 'wallet') return 'Wallet';
    if (cat == 'budget') return 'Budget';
    if (text.contains('airtime')) return 'Airtime';
    if (text.contains('data') || text.contains('smile')) return 'Data';
    if (text.contains('electric') || text.contains('meter')) return 'Electricity';
    if (text.contains('dstv') || text.contains('gotv') || text.contains('startimes') || text.contains('cable')) return 'Cable TV';
    return 'Other';
  }

  void _copyCsv(List<Map<String, dynamic>> rows) {
    final buf = StringBuffer('Date,Reference,Title,Category,Status,Amount\n');
    for (final tx in rows) {
      final title = (tx['title'] ?? '').toString().replaceAll(',', ' ');
      buf.writeln('${tx['created_at']},${tx['reference']},$title,${_serviceTag(tx)},${tx['status']},${tx['amount']}');
    }
    Clipboard.setData(ClipboardData(text: buf.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied ${rows.length} rows as CSV!'), backgroundColor: AppColors.primaryForest),
    );
  }

  @override
  Widget build(BuildContext context) {
    final surface = widget.isDark ? const Color(0xFF161920) : Colors.white;
    final border = widget.isDark ? const Color(0xFF262B36) : Colors.grey.shade200;
    final titleColor = widget.isDark ? const Color(0xFFE6EAF0) : AppColors.textDark;
    final muted = widget.isDark ? const Color(0xFF949DAA) : AppColors.textGrey;

    final cutoff = _rangeCutoff();
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = widget.transactions.where((tx) {
      if (cutoff != null) {
        final dt = DateTime.tryParse(tx['created_at']?.toString() ?? '')?.toLocal();
        if (dt == null || dt.isBefore(cutoff)) return false;
      }
      if (_category != 'All' && _serviceTag(tx) != _category) return false;
      if (q.isNotEmpty) {
        final hay = '${tx['title'] ?? ''} ${tx['subtitle'] ?? ''} ${tx['reference'] ?? ''}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    final totalSpent = filtered.where((t) {
      return (t['status'] ?? '').toString().toLowerCase() == 'success' &&
          (t['category'] ?? '').toString().toLowerCase() != 'budget' &&
          ((t['amount'] as num?)?.toDouble() ?? 0) < 0;
    }).fold<double>(0.0, (s, t) => s + ((t['amount'] as num?)?.abs().toDouble() ?? 0));

    final totalFunded = filtered.where((t) {
      return (t['status'] ?? '').toString().toLowerCase() == 'success' &&
          ((t['amount'] as num?)?.toDouble() ?? 0) > 0;
    }).fold<double>(0.0, (s, t) => s + ((t['amount'] as num?)?.toDouble() ?? 0));

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Expenditures & Receipts', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: titleColor)),
                  Text('Tap any transaction to open, download, or share its branded PDF receipt.', style: TextStyle(fontSize: 12, color: muted)),
                ],
              ),
              OutlinedButton.icon(
                onPressed: filtered.isEmpty ? null : () => _copyCsv(filtered),
                icon: const Icon(LucideIcons.download, size: 15),
                label: const Text('Copy CSV'),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Summary Strip
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _summaryChip('Total Spent', CurrencyFormatter.format(totalSpent), Colors.redAccent, surface, border, muted),
              _summaryChip('Total Funded / Credits', CurrencyFormatter.format(totalFunded), AppColors.successGreen, surface, border, muted),
              _summaryChip('Entries', '${filtered.length}', AppColors.primaryForest, surface, border, muted),
            ],
          ),
          const SizedBox(height: 12),

          // Filters
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 240,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search ref, meter, phone...',
                    prefixIcon: const Icon(LucideIcons.search, size: 16),
                    filled: true,
                    fillColor: surface,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: border)),
                  ),
                ),
              ),
              DropdownButton<String>(
                value: _range,
                onChanged: (v) => setState(() => _range = v ?? '30d'),
                items: const [
                  DropdownMenuItem(value: 'today', child: Text('Today')),
                  DropdownMenuItem(value: '7d', child: Text('Last 7 days')),
                  DropdownMenuItem(value: '30d', child: Text('Last 30 days')),
                  DropdownMenuItem(value: 'month', child: Text('This month')),
                  DropdownMenuItem(value: 'all', child: Text('All time')),
                ],
              ),
              DropdownButton<String>(
                value: _category,
                onChanged: (v) => setState(() => _category = v ?? 'All'),
                items: const [
                  DropdownMenuItem(value: 'All', child: Text('All Services')),
                  DropdownMenuItem(value: 'Airtime', child: Text('Airtime')),
                  DropdownMenuItem(value: 'Data', child: Text('Data')),
                  DropdownMenuItem(value: 'Electricity', child: Text('Electricity')),
                  DropdownMenuItem(value: 'Cable TV', child: Text('Cable TV')),
                  DropdownMenuItem(value: 'Wallet', child: Text('Wallet / Deposits')),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),

          Expanded(
            child: filtered.isEmpty
                ? Center(child: Text('No transactions match these filters.', style: TextStyle(color: muted)))
                : Container(
                    decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
                    child: ListView.separated(
                      padding: const EdgeInsets.all(8),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => Divider(height: 1, color: border),
                      itemBuilder: (_, i) {
                        final tx = filtered[i];
                        final amt = (tx['amount'] as num?)?.toDouble() ?? 0.0;
                        final isCredit = amt > 0;
                        final st = (tx['status'] ?? 'pending').toString().toLowerCase();
                        final stColor = st == 'success'
                            ? AppColors.successGreen
                            : (st == 'pending' ? Colors.orange : (st == 'locked' ? Colors.blue : AppColors.errorRed));
                        final dt = DateTime.tryParse(tx['created_at']?.toString() ?? '')?.toLocal();
                        return ListTile(
                          onTap: () => widget.onTapTransaction(tx),
                          leading: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: (isCredit ? AppColors.successGreen : AppColors.primaryForest).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Icon(
                              isCredit ? LucideIcons.arrowDownLeft : LucideIcons.receipt,
                              size: 16,
                              color: isCredit ? AppColors.successGreen : (widget.isDark ? AppColors.accentLime : AppColors.primaryForest),
                            ),
                          ),
                          title: Text(tx['title']?.toString() ?? 'Transaction', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: titleColor)),
                          subtitle: Text(
                            '${_serviceTag(tx)} • ${tx['reference'] ?? ''}${dt != null ? ' • ${DateFormat('MMM dd, yyyy HH:mm').format(dt)}' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: muted),
                          ),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text('${isCredit ? '+' : '-'}${CurrencyFormatter.format(amt.abs())}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: isCredit ? AppColors.successGreen : titleColor)),
                              Text(st.toUpperCase(), style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: stColor)),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _summaryChip(String label, String value, Color accent, Color surface, Color border, Color muted) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(11), border: Border.all(color: border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: muted)),
          Text(value, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900, color: accent)),
        ],
      ),
    );
  }
}
