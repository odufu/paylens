import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';

class CompanySchedulesTab extends StatelessWidget {
  final List<Map<String, dynamic>> scheduledSubs;
  final List<Map<String, dynamic>> lists;
  final bool isDark;
  final Future<void> Function() onRefresh;
  final VoidCallback onNewBulkSub;
  final VoidCallback onNewScheduledSub;

  const CompanySchedulesTab({
    super.key,
    required this.scheduledSubs,
    required this.lists,
    required this.isDark,
    required this.onRefresh,
    required this.onNewBulkSub,
    required this.onNewScheduledSub,
  });

  int _listCount(String listId) {
    for (final l in lists) {
      if (l['id']?.toString() == listId) {
        return (l['receivers'] as List<dynamic>? ?? []).length;
      }
    }
    return 0;
  }

  String _listName(String listId) {
    for (final l in lists) {
      if (l['id']?.toString() == listId) {
        return l['name']?.toString() ?? 'Saved List';
      }
    }
    return 'Saved List';
  }

  Future<void> _updateStatus(BuildContext context, String id, String newStatus) async {
    try {
      await SupabaseService.client
          .from('scheduled_bulk_subscriptions')
          .update({'status': newStatus})
          .eq('id', id);
      await onRefresh();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Schedule updated to ${newStatus.toUpperCase()}'),
            backgroundColor: AppColors.primaryForest,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Update failed: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final surface = isDark ? const Color(0xFF161920) : Colors.white;
    final border = isDark ? const Color(0xFF262B36) : Colors.grey.shade200;
    final titleColor = isDark ? const Color(0xFFE6EAF0) : AppColors.textDark;
    final muted = isDark ? const Color(0xFF949DAA) : AppColors.textGrey;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Bulk & Scheduled Subscriptions', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: titleColor)),
                  Text(
                    'Run immediate bulk disbursements or manage automated recurring airtime, data & bill runs.',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: onNewScheduledSub,
                    icon: const Icon(LucideIcons.calendarPlus, size: 15),
                    label: const Text('Schedule Run', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  ElevatedButton.icon(
                    onPressed: onNewBulkSub,
                    icon: const Icon(LucideIcons.layers, size: 15),
                    label: const Text('New Bulk Sub', style: TextStyle(fontWeight: FontWeight.w800)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryForest,
                      foregroundColor: AppColors.accentLime,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),

          Expanded(
            child: scheduledSubs.isEmpty
                ? Center(
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 440),
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: border)),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(LucideIcons.calendarClock, size: 40, color: Color(0xFFD97706)),
                          const SizedBox(height: 10),
                          Text('No Scheduled Bulk Runs Yet', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: titleColor)),
                          const SizedBox(height: 6),
                          Text(
                            'Create a beneficiary list first, then schedule automatic daily, weekly, or monthly airtime, data, or electricity runs.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12.5, color: muted, height: 1.4),
                          ),
                          const SizedBox(height: 14),
                          ElevatedButton.icon(
                            onPressed: onNewScheduledSub,
                            icon: const Icon(LucideIcons.plus, size: 15),
                            label: const Text('Create First Schedule'),
                            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: AppColors.accentLime),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: scheduledSubs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final s = scheduledSubs[i];
                      final st = (s['status'] ?? 'active').toString().toLowerCase();
                      final statusColor = st == 'active'
                          ? AppColors.successGreen
                          : (st == 'paused' ? Colors.orange : (st == 'completed' ? const Color(0xFF2563EB) : Colors.grey));
                      final listId = s['list_id']?.toString() ?? '';
                      final count = _listCount(listId);
                      final unitAmt = (s['unit_amount'] as num?)?.toDouble() ?? 0.0;
                      final estTotal = count > 0 ? unitAmt * count : unitAmt;
                      final nextDt = DateTime.tryParse(s['next_run_date']?.toString() ?? '')?.toLocal();
                      final lastErr = (s['last_error'] ?? '').toString().trim();

                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(s['title']?.toString() ?? 'Scheduled Sub', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: titleColor)),
                                      Text(
                                        '${s['service_type']} • ${s['provider_code']?.toString().toUpperCase()} • List: ${_listName(listId)} ($count)',
                                        style: TextStyle(fontSize: 11.5, color: muted),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(6)),
                                  child: Text(st.toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: statusColor)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 14,
                              runSpacing: 6,
                              children: [
                                _kv('Unit', CurrencyFormatter.format(unitAmt), titleColor, muted),
                                _kv('Est. Run Total', CurrencyFormatter.format(estTotal), isDark ? AppColors.accentLime : AppColors.primaryForest, muted),
                                _kv('Frequency', (s['frequency'] ?? '').toString().replaceAll('_', ' ').toUpperCase(), titleColor, muted),
                                _kv('Next Run (WAT)', nextDt != null ? DateFormat('MMM dd, yyyy • hh:mm a').format(nextDt) : 'N/A', titleColor, muted),
                              ],
                            ),
                            if (lastErr.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text('Last error: $lastErr', style: const TextStyle(fontSize: 11, color: AppColors.errorRed)),
                            ],
                            if (st == 'active' || st == 'paused') ...[
                              const Divider(height: 18),
                              Wrap(
                                spacing: 8,
                                children: [
                                  if (st == 'active')
                                    OutlinedButton.icon(
                                      onPressed: () => _updateStatus(context, s['id'].toString(), 'paused'),
                                      icon: const Icon(LucideIcons.pause, size: 13),
                                      label: const Text('Pause', style: TextStyle(fontSize: 12)),
                                    )
                                  else
                                    ElevatedButton.icon(
                                      onPressed: () => _updateStatus(context, s['id'].toString(), 'active'),
                                      icon: const Icon(LucideIcons.play, size: 13),
                                      label: const Text('Resume', style: TextStyle(fontSize: 12)),
                                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
                                    ),
                                  TextButton.icon(
                                    onPressed: () => _updateStatus(context, s['id'].toString(), 'cancelled'),
                                    icon: const Icon(LucideIcons.xCircle, size: 13, color: AppColors.errorRed),
                                    label: const Text('Cancel', style: TextStyle(fontSize: 12, color: AppColors.errorRed)),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _kv(String label, String value, Color valColor, Color muted) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 9.8, fontWeight: FontWeight.w700, color: muted)),
        Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: valColor)),
      ],
    );
  }
}
