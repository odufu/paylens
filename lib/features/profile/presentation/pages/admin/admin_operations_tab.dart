import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'admin_chat_dialog.dart';
import 'admin_shared_widgets.dart';

/// Support Desk Tab — Dedicated customer ticket management & real-time chat desk.
class AdminOperationsTab extends StatefulWidget {
  final List<Map<String, dynamic>> tickets;
  final List<Map<String, dynamic>> systemTransactions;
  final bool isLoadingTickets;
  final bool isLoadingTransactions;
  final Future<void> Function() onRefresh;
  final Future<void> Function(String ticketId) onResolveTicket;

  const AdminOperationsTab({
    super.key,
    required this.tickets,
    required this.systemTransactions,
    required this.isLoadingTickets,
    required this.isLoadingTransactions,
    required this.onRefresh,
    required this.onResolveTicket,
  });

  @override
  State<AdminOperationsTab> createState() => _AdminOperationsTabState();
}

class _AdminOperationsTabState extends State<AdminOperationsTab> {
  String _selectedStatusFilter = 'escalated'; // 'all', 'escalated', 'resolved'

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final escalatedTickets = widget.tickets.where((t) => t['status'] == 'escalated').toList();
    final resolvedTickets = widget.tickets.where((t) => t['status'] == 'resolved').toList();
    final unreadTickets = widget.tickets.where((t) => t['admin_unread'] == true).toList();

    final filteredTickets = widget.tickets.where((t) {
      if (_selectedStatusFilter == 'escalated') return t['status'] == 'escalated';
      if (_selectedStatusFilter == 'resolved') return t['status'] == 'resolved';
      return true;
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Customer Support Desk',
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : AppColors.textDark,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Manage escalated user tickets and respond to live support chats',
                    style: TextStyle(fontSize: 12, color: AppColors.textGrey),
                  ),
                ],
              ),
              IconButton(
                icon: const Icon(LucideIcons.refreshCw, size: 18),
                onPressed: widget.onRefresh,
                tooltip: 'Refresh Support Tickets',
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Support KPI Summary Cards
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 700;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: isWide ? (constraints.maxWidth - 36) / 4 : (constraints.maxWidth - 12) / 2,
                    child: AdminMetricCard(
                      title: 'PENDING ESCALATED',
                      value: '${escalatedTickets.length}',
                      icon: LucideIcons.alertTriangle,
                      accentColor: Colors.orange,
                      isDark: isDark,
                    ),
                  ),
                  SizedBox(
                    width: isWide ? (constraints.maxWidth - 36) / 4 : (constraints.maxWidth - 12) / 2,
                    child: AdminMetricCard(
                      title: 'UNREAD CHATS',
                      value: '${unreadTickets.length}',
                      icon: LucideIcons.messageSquare,
                      accentColor: AppColors.errorRed,
                      isDark: isDark,
                    ),
                  ),
                  SizedBox(
                    width: isWide ? (constraints.maxWidth - 36) / 4 : (constraints.maxWidth - 12) / 2,
                    child: AdminMetricCard(
                      title: 'RESOLVED TICKETS',
                      value: '${resolvedTickets.length}',
                      icon: LucideIcons.checkCircle2,
                      accentColor: AppColors.successGreen,
                      isDark: isDark,
                    ),
                  ),
                  SizedBox(
                    width: isWide ? (constraints.maxWidth - 36) / 4 : (constraints.maxWidth - 12) / 2,
                    child: AdminMetricCard(
                      title: 'TOTAL DISPUTES',
                      value: '${widget.tickets.length}',
                      icon: LucideIcons.headphones,
                      accentColor: AppColors.primaryForest,
                      isDark: isDark,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),

          // Status Filter Selector Chips
          Row(
            children: [
              _buildFilterChip('Needs Action', 'escalated', escalatedTickets.length, isDark),
              const SizedBox(width: 8),
              _buildFilterChip('Resolved', 'resolved', resolvedTickets.length, isDark),
              const SizedBox(width: 8),
              _buildFilterChip('All Tickets', 'all', widget.tickets.length, isDark),
            ],
          ),
          const SizedBox(height: 16),

          // Tickets List View
          if (widget.isLoadingTickets)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(48.0),
                child: CircularProgressIndicator(color: AppColors.primaryForest),
              ),
            )
          else if (filteredTickets.isEmpty)
            Card(
              color: isDark ? const Color(0xFF161E1A) : Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.all(40.0),
                child: Center(
                  child: Column(
                    children: [
                      Icon(LucideIcons.checkCheck, size: 44, color: AppColors.successGreen.withValues(alpha: 0.8)),
                      const SizedBox(height: 12),
                      Text(
                        _selectedStatusFilter == 'escalated'
                            ? 'All caught up! No pending escalated tickets.'
                            : 'No tickets matching selected filter.',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Customer support channels are running smoothly.',
                        style: TextStyle(color: AppColors.textGrey, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filteredTickets.length,
              itemBuilder: (context, index) {
                final ticket = filteredTickets[index];
                final isEscalated = ticket['status'] == 'escalated';
                final hasUnread = ticket['admin_unread'] == true;
                final profile = ticket['profiles'];

                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  color: isDark ? const Color(0xFF161E1A) : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: hasUnread
                          ? AppColors.errorRed.withValues(alpha: 0.5)
                          : (isDark ? Colors.white10 : Colors.grey.shade200),
                      width: hasUnread ? 1.5 : 1,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Ticket Header Row
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: isEscalated
                                        ? Colors.orange.withValues(alpha: 0.12)
                                        : AppColors.successGreen.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    ticket['id'] ?? '#TKT-XXXXX',
                                    style: TextStyle(
                                      color: isEscalated ? Colors.orange : AppColors.successGreen,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                                if (hasUnread) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: AppColors.errorRed,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      'NEW MESSAGE',
                                      style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            Text(
                              profile?['full_name'] ?? profile?['email'] ?? 'User Ticket',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          ticket['title'] ?? 'Support Ticket Title',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          ticket['description'] ?? 'No problem details specified.',
                          style: TextStyle(
                            color: isDark ? Colors.white70 : AppColors.textDark.withValues(alpha: 0.8),
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 16),
                        // Actions Bar
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Created: ${ticket['created_at'] != null ? ticket['created_at'].toString().split('T').first : 'Recent'}',
                              style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
                            ),
                            Row(
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () {
                                    showDialog(
                                      context: context,
                                      builder: (context) => AdminChatDialog(ticket: ticket),
                                    ).then((_) => widget.onRefresh());
                                  },
                                  icon: const Icon(LucideIcons.messageSquare, size: 14),
                                  label: const Text('Open Live Chat'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.primaryForest,
                                    side: const BorderSide(color: AppColors.primaryForest),
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  ),
                                ),
                                if (isEscalated) ...[
                                  const SizedBox(width: 10),
                                  ElevatedButton.icon(
                                    onPressed: () => widget.onResolveTicket(ticket['id']),
                                    icon: const Icon(LucideIcons.checkCircle, size: 14),
                                    label: const Text('Mark Resolved'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.successGreen,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    ),
                                  ),
                                ],
                              ],
                            ),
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

  Widget _buildFilterChip(String label, String value, int count, bool isDark) {
    final isSelected = _selectedStatusFilter == value;
    return ChoiceChip(
      label: Text('$label ($count)'),
      selected: isSelected,
      onSelected: (selected) {
        if (selected) {
          setState(() {
            _selectedStatusFilter = value;
          });
        }
      },
      selectedColor: AppColors.primaryForest,
      backgroundColor: isDark ? Colors.white10 : Colors.grey.shade200,
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : (isDark ? Colors.white70 : AppColors.textDark),
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    );
  }
}
